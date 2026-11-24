import AVFoundation
import Foundation

enum DeviceAudioEvent {
    case playing, paused, waiting, finished
    case progress(time: Double, duration: Double)
    case failed(String)
}

enum DeviceAudioError: LocalizedError {
    case unavailable(String)
    var errorDescription: String? {
        switch self { case .unavailable(let name): "\(name) is disconnected. Reconnect it and press Play." }
    }
}

/// Owns only this player's route and gain. It never sets a system audio property.
@MainActor
final class DeviceAudioPlayer {
    let player: AVPlayer
    private(set) var device: AudioOutputDevice
    private var handler: ((DeviceAudioEvent) -> Void)?
    private let available: () -> [AudioOutputDevice]
    private var observations: [NSKeyValueObservation] = []
    private var notifications: [NSObjectProtocol] = []
    private var timeObserver: Any?
    private var wantsPlayback = false
    private var startup: (id: UUID, seconds: Double)?
    private var startupSeek: UUID?

    init(url: URL, device: AudioOutputDevice, volume: Double,
         available: @escaping () -> [AudioOutputDevice] = AudioOutputDevice.available,
         handler: @escaping (DeviceAudioEvent) -> Void) throws {
        guard available().contains(where: { $0.id == device.id }) else { throw DeviceAudioError.unavailable(device.name) }
        self.device = device
        self.available = available
        self.handler = handler
        player = AVPlayer(url: url)
        player.isMuted = true
        player.allowsExternalPlayback = false
        // A non-nil UID pins this player without changing macOS's default output.
        // https://developer.apple.com/documentation/avfoundation/avplayer/audiooutputdeviceuniqueid
        player.audioOutputDeviceUniqueID = device.id
        player.volume = Float(min(max(volume, 0), 100) / 100)
        observations.append(player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in self?.updateState() }
        })
        if let item = player.currentItem {
            observations.append(item.observe(\.status, options: [.initial, .new]) { [weak self] _, _ in
                Task { @MainActor in self?.updateState() }
            })
            for name in [AVPlayerItem.didPlayToEndTimeNotification, AVPlayerItem.failedToPlayToEndTimeNotification] {
                notifications.append(NotificationCenter.default.addObserver(forName: name, object: item, queue: .main) { [weak self] note in
                    let finished = note.name == AVPlayerItem.didPlayToEndTimeNotification
                    Task { @MainActor in
                        guard let self, self.handler != nil else { return }
                        self.player.pause()
                        self.handler?(finished ? .finished : .failed(self.player.currentItem?.error?.localizedDescription ?? "Audio playback failed."))
                    }
                })
            }
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self, self.handler != nil, self.startup == nil, self.checkDevice() else { return }
                self.reportProgress()
            }
        }
    }

    /// Re-route the existing player; its item, clock, gain and pause state stay intact.
    func selectOutput(_ device: AudioOutputDevice) throws {
        guard available().contains(where: { $0.id == device.id }) else { throw DeviceAudioError.unavailable(device.name) }
        let previous = self.device
        let muted = player.isMuted
        player.isMuted = true
        player.audioOutputDeviceUniqueID = device.id
        guard player.audioOutputDeviceUniqueID == device.id else {
            player.audioOutputDeviceUniqueID = previous.id
            player.isMuted = muted
            throw DeviceAudioError.unavailable(device.name)
        }
        self.device = device
        player.isMuted = muted
    }

    /// Wait for the item and seek while muted, before allowing any audio to start.
    func start(at seconds: Double, autoplay: Bool) {
        guard handler != nil, checkDevice() else { return }
        wantsPlayback = autoplay
        startup = (UUID(), seconds.isFinite ? max(seconds, 0) : 0)
        startupSeek = nil
        player.isMuted = true
        handler?(.waiting)
        updateState()
    }

    func resume() {
        guard handler != nil, checkDevice() else { return }
        wantsPlayback = true
        if startup != nil { return }
        player.isMuted = false
        player.play()
    }

    func pause() { wantsPlayback = false; player.pause() }
    func seek(to seconds: Double) {
        if startup != nil { start(at: seconds, autoplay: wantsPlayback); return }
        player.seek(to: CMTime(seconds: max(seconds, 0), preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
    func setVolume(_ value: Double) { player.volume = Float(min(max(value, 0), 100) / 100) }

    func stop() {
        handler = nil
        startup = nil
        startupSeek = nil
        wantsPlayback = false
        player.isMuted = true
        player.pause()
        if let timeObserver { player.removeTimeObserver(timeObserver); self.timeObserver = nil }
        observations.removeAll()
        for token in notifications { NotificationCenter.default.removeObserver(token) }
        notifications.removeAll()
        player.replaceCurrentItem(with: nil)
    }

    @discardableResult
    func checkDevice() -> Bool {
        guard available().contains(where: { $0.id == device.id }), player.audioOutputDeviceUniqueID == device.id else {
            let callback = handler
            stop()
            callback?(.failed(DeviceAudioError.unavailable(device.name).localizedDescription))
            return false
        }
        return true
    }

    private func updateState() {
        guard handler != nil, checkDevice() else { return }
        if player.currentItem?.status == .failed {
            let callback = handler
            let message = player.currentItem?.error?.localizedDescription ?? "Audio playback failed."
            stop()
            callback?(.failed(message))
            return
        }
        if let startup {
            guard player.currentItem?.status == .readyToPlay, startupSeek != startup.id else { return }
            startupSeek = startup.id
            let duration = player.currentItem?.duration.seconds ?? 0
            let seconds = duration.isFinite && duration > 0 ? min(startup.seconds, max(0, duration - 0.05)) : startup.seconds
            // https://developer.apple.com/documentation/avfoundation/avplayer/seek(to:tolerancebefore:toleranceafter:completionhandler:)
            player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] completed in
                Task { @MainActor in
                    guard let self, self.handler != nil, self.startup?.id == startup.id else { return }
                    guard completed else {
                        let callback = self.handler
                        self.stop()
                        callback?(.failed("Could not restore the playback position."))
                        return
                    }
                    self.startup = nil
                    self.startupSeek = nil
                    self.reportProgress()
                    self.player.isMuted = false
                    if self.wantsPlayback { self.player.play() }
                    else { self.player.pause(); self.handler?(.paused) }
                }
            }
            return
        }
        switch player.timeControlStatus {
        case .playing: handler?(.playing)
        case .waitingToPlayAtSpecifiedRate: if wantsPlayback { handler?(.waiting) }
        case .paused: if !wantsPlayback { handler?(.paused) }
        @unknown default: break
        }
    }

    private func reportProgress() {
        let time = player.currentTime().seconds
        let duration = player.currentItem?.duration.seconds ?? 0
        handler?(.progress(time: time.isFinite ? time : 0, duration: duration.isFinite ? duration : 0))
    }
}
