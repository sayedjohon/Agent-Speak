import Cocoa
import InputMethodKit

/// Global IMKServer instance retained for the lifetime of the Input Method process.
/// macOS launches `AgentSpeakIM.app` automatically in the background when the user selects
/// any of its input modes.
final class AgentSpeakIMAppDelegate: NSObject, NSApplicationDelegate {
    private var server: IMKServer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let connectionName = Bundle.main.object(forInfoDictionaryKey: "InputMethodConnectionName") as? String
            ?? InputMethodIPC.imConnectionName
        let bundleID = Bundle.main.bundleIdentifier ?? InputMethodIPC.imBundleID

        server = IMKServer(name: connectionName, bundleIdentifier: bundleID)
        if server == nil {
            NSLog("AgentSpeakIM: Failed to initialize IMKServer for connection %@", connectionName)
        } else {
            NSLog("AgentSpeakIM: IMKServer initialized (%@)", connectionName)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        CandidatePanelController.shared.hide()
        NSLog("AgentSpeakIM: Shutting down.")
    }
}

// Explicit entry point required for reliable `swiftc` compilation without Xcode storyboards.
let application = NSApplication.shared
let delegate = AgentSpeakIMAppDelegate()
application.delegate = delegate
application.setActivationPolicy(.prohibited)
application.run()
