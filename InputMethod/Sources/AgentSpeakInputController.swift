import Cocoa
import InputMethodKit

/// Process-wide in-memory config cache so `activateServer(_:)` never performs
/// synchronous disk I/O on macOS's mission-critical input activation path.
@MainActor
private final class IMConfigCache {
    static let shared = IMConfigCache()
    private(set) var current: InputMethodConfig

    private init() {
        current = InputMethodIPC.loadConfig()
        DistributedNotificationCenter.default().addObserver(
            forName: InputMethodIPC.configChangedNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                IMConfigCache.shared.reload()
            }
        }
    }

    func reload() {
        current = InputMethodIPC.loadConfig()
    }

    func updateActiveLanguage(_ language: InputLanguageID) {
        guard current.activeLanguage != language else { return }
        current.activeLanguage = language
        let snapshot = current
        DispatchQueue.global(qos: .utility).async {
            _ = InputMethodIPC.saveConfig(snapshot, notify: false)
        }
    }
}

/// Primary `IMKInputController` subclass instantiated by `IMKServer` for each client session.
/// Exposed via `@objc(AgentSpeakInputController)` so `Info.plist`'s
/// `InputMethodServerControllerClass` resolves cleanly under `swiftc` builds.
@objc(AgentSpeakInputController)
final class AgentSpeakInputController: IMKInputController {
    private var config: InputMethodConfig
    private var activeLanguage: InputLanguageID
    private var engine: InputLanguageEngine
    private var configObserver: NSObjectProtocol?
    private lazy var ownerID = ObjectIdentifier(self)

    override init!(server: IMKServer!, delegate: Any!, client inputClient: Any!) {
        let loaded = MainActor.assumeIsolated { IMConfigCache.shared.current }
        self.config = loaded
        self.activeLanguage = loaded.activeLanguage
        self.engine = InputEngineRegistry.shared.makeEngine(for: loaded.activeLanguage, config: loaded)
        super.init(server: server, delegate: delegate, client: inputClient)

        configObserver = DistributedNotificationCenter.default().addObserver(
            forName: InputMethodIPC.configChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.syncCachedConfig()
            }
        }
    }

    deinit {
        if let observer = configObserver {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
    }

    // MARK: - IMKStateSetting Lifecycle

    override func activateServer(_ sender: Any!) {
        super.activateServer(sender)
        MainActor.assumeIsolated {
            syncCachedConfig()
        }
        if let client = (sender as? IMKTextInput) ?? self.client() {
            client.overrideKeyboard(withKeyboardNamed: "com.apple.keylayout.US")
        }
    }

    override func deactivateServer(_ sender: Any!) {
        commitActiveCompositionIfNeeded(client: (sender as? IMKTextInput) ?? self.client())
        MainActor.assumeIsolated {
            CandidatePanelController.shared.hide(for: ownerID)
        }
        super.deactivateServer(sender)
    }

    override func commitComposition(_ sender: Any!) {
        commitActiveCompositionIfNeeded(client: (sender as? IMKTextInput) ?? self.client())
        MainActor.assumeIsolated {
            CandidatePanelController.shared.hide(for: ownerID)
        }
    }

    /// Invoked by macOS when the user switches between modes in `ComponentInputModeDict`.
    override func setValue(_ value: Any!, forTag tag: Int, client sender: Any!) {
        if tag == kTextServiceInputModePropertyTag, let modeID = value as? String {
            let newLang = InputEngineRegistry.shared.languageID(forInputMode: modeID)
            config.activeLanguage = newLang
            MainActor.assumeIsolated {
                IMConfigCache.shared.updateActiveLanguage(newLang)
            }
            switchEngine(to: newLang, client: (sender as? IMKTextInput) ?? self.client())
            InputMethodIPC.postLanguageChanged(newLang)
        }
        super.setValue(value, forTag: tag, client: sender)
    }

    // MARK: - Key Event Handling

    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        // Guard nil NSEvent (macOS Emoji & Symbols picker can deliver nil events)
        guard let event = event, event.type == .keyDown else {
            return false
        }
        guard let client = (sender as? IMKTextInput) ?? self.client() else {
            return false
        }

        if activeLanguage.isPassthrough {
            return false
        }

        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        // Allow Option + 1..9 to pick a candidate directly (even when Caps Lock is on)
        if !engine.state.isEmpty,
           modifiers.contains(.option),
           !modifiers.contains(.command),
           !modifiers.contains(.control),
           let chars = event.charactersIgnoringModifiers,
           let first = chars.first,
           let digit = Int(String(first)),
           (1...9).contains(digit) {
            let result = engine.selectCandidate(at: digit - 1)
            return applyEngineResult(result, client: client)
        }

        // Never swallow Command, Control, or Option shortcuts (Cmd+C, Cmd+V, Ctrl+Space, etc.)
        if modifiers.contains(.command) || modifiers.contains(.control) || modifiers.contains(.option) {
            if !engine.state.isEmpty {
                commitActiveCompositionIfNeeded(client: client)
            }
            return false
        }

        switch event.keyCode {
        case 65: // NumPad Decimal -> always literal "." (OmicronLab PDF Page 8)
            if engine.state.isEmpty {
                insertCommittedText(".", client: client)
                return true
            }
            return applyEngineResult(engine.commitCurrent(appending: "."), client: client)

        case 51: // Backspace / Delete
            if engine.state.isEmpty { return false }
            return applyEngineResult(engine.handleBackspace(), client: client)

        case 53: // Escape
            if engine.state.isEmpty { return false }
            engine.reset()
            clearMarkedText(client: client)
            MainActor.assumeIsolated { CandidatePanelController.shared.hide(for: ownerID) }
            return true

        case 36, 76: // Return / Keypad Enter
            if engine.state.isEmpty { return false }
            let showingPopup = config.showCandidateWindow && config.avroTypingMode != .purePhonetic
            _ = applyEngineResult(engine.commitCurrent(appending: nil), client: client)
            // If popup is open, Enter confirms selection; if no popup, let Enter also insert newline/send
            return showingPopup

        case 48: // Tab -> cycle candidates
            if engine.state.isEmpty { return false }
            let updated = engine.moveSelection(by: modifiers.contains(.shift) ? -1 : 1)
            renderComposition(updated, client: client)
            return true

        case 125: // Down Arrow -> next candidate
            if engine.state.isEmpty { return false }
            let updated = engine.moveSelection(by: 1)
            renderComposition(updated, client: client)
            return true

        case 126: // Up Arrow -> previous candidate
            if engine.state.isEmpty { return false }
            let updated = engine.moveSelection(by: -1)
            renderComposition(updated, client: client)
            return true

        case 123, 124, 115, 116, 117, 119, 121:
            // Left/Right/Home/End/PgUp/PgDn/FwdDel -> commit active word and pass navigation to app
            if !engine.state.isEmpty {
                commitActiveCompositionIfNeeded(client: client)
            }
            return false

        case 49: // Space
            if engine.state.isEmpty { return false }
            let suffix = config.autoCommitOnSpace ? " " : nil
            return applyEngineResult(engine.commitCurrent(appending: suffix), client: client)

        default:
            break
        }

        guard let chars = event.characters, chars.count == 1, let ch = chars.first else {
            return false
        }

        // Non-ASCII function/special keys commit active composition before passing through
        if !ch.isASCII {
            if !engine.state.isEmpty {
                commitActiveCompositionIfNeeded(client: client)
            }
            return false
        }

        let result = engine.handleCharacter(ch)
        return applyEngineResult(result, client: client)
    }

    // MARK: - Rendering & Text Insertion

    private func applyEngineResult(_ result: EngineKeyResult, client: IMKTextInput) -> Bool {
        switch result {
        case .passThrough:
            return false

        case .updateComposition(let state):
            renderComposition(state, client: client)
            return true

        case .commit(let text, let trailingRaw):
            insertCommittedText(text, client: client)
            MainActor.assumeIsolated { CandidatePanelController.shared.hide(for: ownerID) }
            if let trailing = trailingRaw, !trailing.isEmpty {
                for ch in trailing {
                    _ = engine.handleCharacter(ch)
                }
                renderComposition(engine.state, client: client)
            }
            return true

        case .cancel:
            clearMarkedText(client: client)
            MainActor.assumeIsolated { CandidatePanelController.shared.hide(for: ownerID) }
            return true
        }
    }

    private func renderComposition(_ state: InputCompositionState, client: IMKTextInput) {
        let display = state.activeText
        let attributes: [NSAttributedString.Key: Any] = [
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .markedClauseSegment: 0
        ]
        let attributed = NSAttributedString(string: display, attributes: attributes)
        let selectionRange = NSRange(location: (display as NSString).length, length: 0)
        // Per NSTextInputClient contract: no-replacement range is (NSNotFound, 0)
        let replacementRange = NSRange(location: NSNotFound, length: 0)

        client.setMarkedText(attributed, selectionRange: selectionRange, replacementRange: replacementRange)

        let caretRect = MainActor.assumeIsolated {
            CandidatePanelController.shared.isVisible ? .zero : fetchCaretRect(from: client)
        }
        MainActor.assumeIsolated {
            CandidatePanelController.shared.update(
                ownerID: ownerID,
                state: state,
                language: activeLanguage,
                config: config,
                caretRect: caretRect
            ) { [weak self] index in
                guard let self = self, let activeClient = self.client() else { return }
                let result = self.engine.selectCandidate(at: index)
                _ = self.applyEngineResult(result, client: activeClient)
            }
        }
    }

    private func insertCommittedText(_ text: String, client: IMKTextInput) {
        let replacementRange = NSRange(location: NSNotFound, length: 0)
        client.insertText(text, replacementRange: replacementRange)
    }

    private func clearMarkedText(client: IMKTextInput) {
        let empty = NSAttributedString(string: "")
        client.setMarkedText(
            empty,
            selectionRange: NSRange(location: 0, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
    }

    private func commitActiveCompositionIfNeeded(client: IMKTextInput?) {
        guard !engine.state.isEmpty, let client = client else {
            engine.reset()
            return
        }
        let result = engine.commitCurrent(appending: nil)
        _ = applyEngineResult(result, client: client)
    }

    private func fetchCaretRect(from client: IMKTextInput) -> NSRect {
        var actualRange = NSRange(location: 0, length: 0)
        let marked = client.markedRange()
        let selected = client.selectedRange()
        let anchorLocation: Int
        if marked.location != NSNotFound {
            anchorLocation = marked.location
        } else if selected.location != NSNotFound {
            anchorLocation = selected.location
        } else {
            anchorLocation = 0
        }

        let rect = client.firstRect(
            forCharacterRange: NSRange(location: anchorLocation, length: 0),
            actualRange: &actualRange
        )
        if isValidCaretRect(rect) {
            return rect
        }

        // Fast fallback: use current mouse location once when the popup first appears
        let mouse = MainActor.assumeIsolated { NSEvent.mouseLocation }
        return NSRect(x: mouse.x, y: mouse.y, width: 1, height: 18)
    }

    private func isValidCaretRect(_ rect: NSRect) -> Bool {
        // Reject (0,0) or near-zero uninitialized origins that pin popups to bottom-left
        if rect.origin.x <= 2 && rect.origin.y <= 2 { return false }
        return MainActor.assumeIsolated {
            NSScreen.screens.contains { $0.frame.insetBy(dx: -40, dy: -40).contains(rect.origin) }
        }
    }

    // MARK: - Config Sync & Engine Switching

    @MainActor
    private func syncCachedConfig() {
        let latest = IMConfigCache.shared.current
        if latest != config {
            config = latest
            if latest.activeLanguage != activeLanguage {
                switchEngine(to: latest.activeLanguage, client: self.client())
            } else {
                engine.applyConfig(latest)
            }
        }
    }

    private func switchEngine(to language: InputLanguageID, client: IMKTextInput?) {
        guard language != activeLanguage else { return }
        commitActiveCompositionIfNeeded(client: client)
        activeLanguage = language
        engine = InputEngineRegistry.shared.makeEngine(for: language, config: config)
        MainActor.assumeIsolated { CandidatePanelController.shared.hide(for: ownerID) }
    }
}
