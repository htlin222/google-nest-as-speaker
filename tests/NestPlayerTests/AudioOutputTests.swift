import AVFoundation
import Foundation
import Testing
@testable import NestPlayer

@Test func outputNameSelectionIsExplicitAndRejectsAmbiguity() throws {
    let speaker = AudioOutputDevice(id: "speaker", name: "soundcore Select 4 Go", isBluetooth: true)
    let headphones = AudioOutputDevice(id: "headphones", name: "External headphones", isBluetooth: false)
    #expect(try AudioOutputDevice.matching(" select 4 go ", in: [speaker, headphones]) == speaker)
    #expect(try AudioOutputDevice.matching("EXTERNAL HEADPHONES", in: [speaker, headphones]) == headphones)
    #expect(throws: AudioOutputSelectionError.self) { try AudioOutputDevice.matching("missing", in: [speaker]) }
    #expect(throws: AudioOutputSelectionError.self) { try AudioOutputDevice.matching("", in: [speaker]) }
    let other = AudioOutputDevice(id: "other", name: "soundcore Select 4 Go", isBluetooth: true)
    #expect(throws: AudioOutputSelectionError.self) { try AudioOutputDevice.matching("Select 4 Go", in: [speaker, other]) }
}

@Test @MainActor func unavailableOutputNeverFallsBackToTheDefaultDevice() throws {
    let device = AudioOutputDevice(id: "test-disconnected", name: "Test Bluetooth", isBluetooth: true)
    let defaultBefore = AudioOutputDevice.defaultOutputUID()
    #expect(throws: DeviceAudioError.self) {
        try DeviceAudioPlayer(url: URL(fileURLWithPath: "/tmp/never-play.mp3"), device: device,
                              volume: 100, available: { [] }, handler: { _ in })
    }
    #expect(AudioOutputDevice.defaultOutputUID() == defaultBefore)
}

@Test @MainActor func disappearingOutputStopsAndMutesInsteadOfRerouting() throws {
    let device = AudioOutputDevice(id: "test-device", name: "Test output", isBluetooth: true)
    var connected = true
    var failures = [String]()
    let player = try DeviceAudioPlayer(url: URL(fileURLWithPath: "/tmp/never-play.mp3"), device: device,
                                      volume: 37, available: { connected ? [device] : [] }) { event in
        if case .failed(let message) = event { failures.append(message) }
    }
    #expect(player.player.audioOutputDeviceUniqueID == device.id)
    #expect(player.player.isMuted)
    #expect(player.player.volume == 0.37)
    connected = false
    #expect(!player.checkDevice())
    #expect(player.player.isMuted)
    #expect(player.player.rate == 0)
    #expect(player.player.currentItem == nil)
    #expect(failures.count == 1)
    player.resume()
    #expect(failures.count == 1)
    #expect(player.player.rate == 0)
}

@Test @MainActor func outputGainOnlyAffectsThePlayer() throws {
    let device = AudioOutputDevice(id: "test-device", name: "Test output", isBluetooth: false)
    let defaultBefore = AudioOutputDevice.defaultOutputUID()
    let player = try DeviceAudioPlayer(url: URL(fileURLWithPath: "/tmp/never-play.mp3"), device: device,
                                      volume: 100, available: { [device] }, handler: { _ in })
    defer { player.stop() }
    player.setVolume(26)
    #expect(player.player.volume == 0.26)
    player.setVolume(150)
    #expect(player.player.volume == 1)
    #expect(player.player.audioOutputDeviceUniqueID == device.id)
    #expect(AudioOutputDevice.defaultOutputUID() == defaultBefore)
}

@Test @MainActor func changingTheDeviceKeepsTheSameMediaItemAndPausedPlayer() throws {
    let first = AudioOutputDevice(id: "first", name: "First", isBluetooth: true)
    let second = AudioOutputDevice(id: "second", name: "Second", isBluetooth: false)
    let player = try DeviceAudioPlayer(url: URL(fileURLWithPath: "/tmp/never-play.mp3"), device: first,
                                      volume: 37, available: { [first, second] }, handler: { _ in })
    defer { player.stop() }
    let originalPlayer = player.player
    let originalItem = player.player.currentItem
    let originalTime = player.player.currentTime()
    try player.selectOutput(second)
    #expect(player.player === originalPlayer)
    #expect(player.player.currentItem === originalItem)
    #expect(player.player.currentTime() == originalTime)
    #expect(player.player.rate == 0)
    #expect(player.player.volume == 0.37)
    #expect(player.player.isMuted)
    #expect(player.device == second)
    let absent = AudioOutputDevice(id: "missing", name: "Disconnected", isBluetooth: true)
    #expect(throws: DeviceAudioError.self) { try player.selectOutput(absent) }
    #expect(player.player.audioOutputDeviceUniqueID == second.id)
    #expect(player.player.currentItem === originalItem)
}

@Test @MainActor func switchingOutputsPreservesAPausedPositionUnderFiveSeconds() {
    let first = AudioOutputDevice(id: "first", name: "First", isBluetooth: true)
    let second = AudioOutputDevice(id: "second", name: "Second", isBluetooth: false)
    let model = PlayerModel(preview: true)
    defer { model.shutdown() }
    model.audioOutputs = [first, second]
    model.audioOutputUID = first.id
    model.currentTime = 2.25
    model.pause()
    let track = model.activeTrack
    model.selectOutput("audio:" + second.id)
    #expect(model.currentTime == 2.25)
    #expect(model.phase == .paused)
    #expect(model.hasSession)
    #expect(model.activeTrack == track)
    #expect(model.audioOutputUID == second.id)
    #expect(model.currentPlaylist.resumePosition == 2.25)
}

@Test @MainActor func switchingFromCastCarriesTheActiveTrackAndPositionIntoPreparation() {
    let device = AudioOutputDevice(id: "target", name: "Target", isBluetooth: true)
    let model = PlayerModel(preview: true)
    defer { model.shutdown() }
    model.audioOutputUID = nil
    model.audioOutputs = [device]
    model.currentTime = 83.625
    let active = model.activeTrack
    model.selectedTrackID = model.playlist[1].id
    model.selectOutput("audio:" + device.id)
    #expect(model.activeTrack == active)
    #expect(model.selectedTrackID == active?.id)
    #expect(model.currentTime == 83.625)
    #expect(model.currentPlaylist.resumePosition == 83.625)
    #expect(model.phase == .connecting)
    #expect(model.hasSession)
}

@Test(.enabled(if: AudioOutputDevice.defaultOutputUID() != nil))
@MainActor func pausedStartupSeeksBeforeBecomingReadyWithoutPlayingAudio() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let source = root.appending(path: "silence.wav")
    let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100 * 5)!
    buffer.frameLength = buffer.frameCapacity
    buffer.floatChannelData![0].update(repeating: 0, count: Int(buffer.frameLength))
    var settings = format.settings
    settings[AVLinearPCMBitDepthKey] = 16
    settings[AVLinearPCMIsFloatKey] = false
    settings[AVLinearPCMIsNonInterleaved] = false
    do { let file = try AVAudioFile(forWriting: source, settings: settings); try file.write(from: buffer) }
    // AVPlayer validates output UIDs even while paused. No call to play is made.
    let device = try #require(AudioOutputDevice.available().first { $0.id == AudioOutputDevice.defaultOutputUID() })
    let served = try await NativeMediaServer.serve(file: source, contentType: "audio/wav")
    defer { served.server.close() }
    for url in [source, served.url] {
        var paused = false
        var failure: String?
        let player = try DeviceAudioPlayer(url: url, device: device, volume: 100, available: { [device] }) { event in
            if case .paused = event { paused = true }
            if case .failed(let message) = event { failure = message }
        }
        defer { player.stop() }
        player.start(at: 3.25, autoplay: false)
        let deadline = Date().addingTimeInterval(5)
        while !paused && failure == nil && Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
        #expect(failure == nil)
        #expect(paused)
        #expect(abs(player.player.currentTime().seconds - 3.25) < 0.05)
        #expect(player.player.rate == 0)
    }
}
