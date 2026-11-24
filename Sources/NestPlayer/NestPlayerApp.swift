import AppKit
import SwiftUI

@main
@MainActor
struct NestPlayerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model: PlayerModel

    init() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--audio-output-smoke") {
            AudioOutputSmoke.start(arguments: ProcessInfo.processInfo.arguments)
            _model = State(initialValue: PlayerModel(preview: true))
            return
        }
        #endif
        #if DEBUG && APP_STORE
        let arguments = ProcessInfo.processInfo.arguments
        let verifyLAN = arguments.contains("--service-network-smoke")
        let playSilence = arguments.contains("--cast-silence-smoke")
        if arguments.contains("--service-smoke") || verifyLAN || playSilence {
            let expected = arguments.firstIndex(of: "--expected-speaker").flatMap { index in
                arguments.indices.contains(index + 1) ? arguments[index + 1] : nil
            }
            BackendSmoke.start(verifyLAN: verifyLAN, expectedSpeaker: expected, playSilence: playSilence)
            _model = State(initialValue: PlayerModel(preview: true))
            return
        }
        #endif
        let player = PlayerModel()
        let launchArguments = ProcessInfo.processInfo.arguments
        if let index = launchArguments.firstIndex(of: "--audio-output"), launchArguments.indices.contains(index + 1) {
            do { try player.selectAudioOutput(named: launchArguments[index + 1]) }
            catch { player.phase = .failed(error.localizedDescription); player.statusDetail = error.localizedDescription }
        }
        _model = State(initialValue: player)
    }

    var body: some Scene {
        WindowGroup("Nest Player") {
            ContentView()
                .environment(model)
                .task {
                    appDelegate.model = model
                    model.refreshDevices()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 980, height: 680)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: PlayerModel?

    /// Single-window app with no menu-bar item: closing the window must not leave
    /// an invisible app still casting, so it quits and stops the speaker.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        model?.shutdown()
    }
}
