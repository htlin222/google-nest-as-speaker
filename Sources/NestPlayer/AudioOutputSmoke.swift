#if DEBUG
import Foundation

/// Explicit physical probe. It plays only on the named connected output and
/// requires macOS's default to be a different device before starting.
@MainActor
enum AudioOutputSmoke {
    static func start(arguments: [String]) {
        func argument(_ flag: String) -> String? {
            arguments.firstIndex(of: flag).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        }
        guard let expected = argument("--expected-output"), let source = argument("--source") else {
            finish(ok: false, detail: "Requires --expected-output and --source")
        }
        Task {
            let outputs = AudioOutputDevice.available()
            guard let device = outputs.first(where: { $0.name.localizedCaseInsensitiveContains(expected) }) else {
                finish(ok: false, detail: "Expected output is not connected")
            }
            let systemBefore = AudioOutputDevice.defaultOutputUID()
            guard let systemBefore, systemBefore != device.id else {
                finish(ok: false, detail: "Choose a different macOS default output before testing independent playback")
            }
            let model = PlayerModel()
            let originalLibrary = model.library
            let originalSelection = model.selectedTrackID
            model.library = PlaylistLibrary(playlists: [Playlist(name: "Audio output check")])
            do {
                model.selectOutput("audio:" + device.id)
                if let url = URL(string: source), url.scheme == "https" || url.scheme == "http" {
                    guard model.addLinks(from: source, playFirst: false) else { throw ProbeError.failed("Unsupported source") }
                } else {
                    let url = URL(fileURLWithPath: source)
                    model.addTracks([url])
                    model.selectedTrackID = model.playlist.first { $0.url == url }?.id
                }
                model.playSelected()
                try await wait(model) { $0.phase == .playing && $0.currentTime >= 3 }
                guard model.activeAudioOutputUID == device.id else { throw ProbeError.failed("Player route differs from selected output") }
                if let secondName = argument("--switch-output") {
                    let second = try AudioOutputDevice.matching(secondName, in: model.audioOutputs)
                    let before = model.currentTime
                    model.selectOutput("audio:" + second.id)
                    try await Task.sleep(for: .milliseconds(400))
                    guard model.currentTime >= before - 0.15, model.phase == .playing,
                          model.activeAudioOutputUID == second.id else { throw ProbeError.failed("Playing output switch lost the position or state") }
                    model.pause()
                    model.seek(to: 3.25)
                    try await Task.sleep(for: .milliseconds(300))
                    model.selectOutput("audio:" + device.id)
                    try await Task.sleep(for: .milliseconds(400))
                    guard model.phase == .paused, abs(model.currentTime - 3.25) < 0.2,
                          model.activeAudioOutputUID == device.id else { throw ProbeError.failed("Paused output switch lost its position or resumed unexpectedly") }
                }
                model.pause()
                try await Task.sleep(for: .milliseconds(400))
                guard model.phase == .paused else { throw ProbeError.failed("Pause did not complete") }
                model.seek(to: 6)
                model.resume()
                try await wait(model) { $0.phase == .playing && $0.currentTime >= 7 }
                if arguments.contains("--test-completion") {
                    try await wait(model) { !$0.hasSession && $0.phase == .idle }
                }
                model.stop()
                guard AudioOutputDevice.defaultOutputUID() == systemBefore else { throw ProbeError.failed("macOS default output changed") }
                model.library = originalLibrary
                model.selectedTrackID = originalSelection
                model.shutdown()
                finish(ok: true, detail: "\(device.name): PLAYING, pause, seek, resume and stop passed; \(argument("--switch-output") == nil ? "" : "playing/paused output switches kept their positions; ")macOS default output unchanged")
            } catch {
                model.stop()
                model.library = originalLibrary
                model.selectedTrackID = originalSelection
                model.shutdown()
                finish(ok: false, detail: error.localizedDescription)
            }
        }
    }

    private enum ProbeError: LocalizedError {
        case failed(String)
        var errorDescription: String? { switch self { case .failed(let detail): detail } }
    }

    private static func wait(_ model: PlayerModel, until ready: (PlayerModel) -> Bool) async throws {
        let deadline = Date().addingTimeInterval(40)
        while !ready(model) {
            if case .failed(let message) = model.phase { throw ProbeError.failed(message) }
            guard Date() < deadline else { throw ProbeError.failed("Playback probe timed out: \(model.statusDetail)") }
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    private static func finish(ok: Bool, detail: String) -> Never {
        let data = try! JSONSerialization.data(withJSONObject: ["ok": ok, "detail": detail])
        try? FileHandle.standardOutput.write(contentsOf: data + Data([10]))
        exit(ok ? 0 : 1)
    }
}
#endif
