import AppKit
import SwiftUI

/// SwiftUI Settings tab ready to plug directly into Agent Speak's `DashboardView.swift`.
/// Provides system input method installation/registration status, language toggles,
/// custom switch shortcut recording, Avro Phonetic preferences, a live test pad,
/// and a collapsible official Avro Phonetic quick reference sheet.
public struct DashboardKeyboardView: View {
    @ObservedObject private var manager = InputMethodManager.shared
    @State private var isRecordingShortcut = false
    @State private var shortcutMonitor: Any?
    @State private var sandboxInput = "ami banglay gan gai. se koreche."
    @State private var showCheatSheet = false
    @State private var newPhraseTrigger = ""
    @State private var newPhraseText = ""
    @State private var customPhrases: [(trigger: String, phrase: String)] = AvroDictionary.shared.allCustomPhrases()

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                statusCard
                languagesSection
                shortcutSection
                avroOptionsSection
                customPhrasesSection
                liveTestPadSection
                cheatSheetSection
            }
            .padding(20)
        }
        .onAppear {
            manager.refreshSystemStatus()
            customPhrases = AvroDictionary.shared.allCustomPhrases()
        }
        .onDisappear {
            stopRecordingShortcut()
        }
    }

    // MARK: - 1. System Input Method Status Card

    private var statusCard: some View {
        HStack(spacing: 14) {
            Image(systemName: manager.isEnabledInSystem ? "keyboard.badge.ellipsis" : "keyboard")
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(manager.isEnabledInSystem ? Color.green : Color.orange)
                .frame(width: 40, height: 40)
                .background(
                    (manager.isEnabledInSystem ? Color.green : Color.orange).opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 10)
                )

            VStack(alignment: .leading, spacing: 3) {
                Text("Agent Speak System Keyboard")
                    .font(.headline)

                Text(statusSubtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                if let msg = manager.statusMessage {
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 6) {
                Button(manager.isEnabledInSystem ? "Re-Register" : "Install & Enable") {
                    _ = manager.installAndRegister()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("System Settings…") {
                    manager.openKeyboardInputSourceSettings()
                }
                .buttonStyle(.link)
                .font(.caption)
            }
        }
        .padding(14)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
    }

    private var statusSubtitle: String {
        if manager.isEnabledInSystem {
            return "Active in macOS Input Sources • Current: \(manager.config.activeLanguage.nativeName)"
        } else if manager.isBundleInstalled {
            return "Installed in ~/Library/Input Methods — click Install & Enable to activate."
        } else {
            return "Not yet installed in ~/Library/Input Methods."
        }
    }

    // MARK: - 2. Languages Section

    private var languagesSection: some View {
        GroupBox("Languages & Layouts") {
            VStack(spacing: 10) {
                ForEach(InputLanguageID.allCases) { language in
                    HStack {
                        Text(language.shortBadge)
                            .font(.system(size: 12, weight: .bold))
                            .frame(width: 28, height: 22)
                            .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 5))

                        VStack(alignment: .leading, spacing: 1) {
                            Text(language.displayName)
                                .font(.body.weight(.medium))
                            Text(language.nativeName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if manager.config.activeLanguage == language {
                            Text("Active")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.green)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Color.green.opacity(0.12), in: Capsule())
                        } else if manager.config.enabledLanguages.contains(language) {
                            Button("Switch") {
                                manager.selectLanguage(language)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        Toggle("", isOn: Binding(
                            get: { manager.config.enabledLanguages.contains(language) },
                            set: { isOn in
                                if isOn {
                                    if !manager.config.enabledLanguages.contains(language) {
                                        manager.config.enabledLanguages.append(language)
                                    }
                                } else if manager.config.enabledLanguages.count > 1 {
                                    manager.config.enabledLanguages.removeAll { $0 == language }
                                }
                                manager.saveConfig()
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                    if language != InputLanguageID.allCases.last {
                        Divider()
                    }
                }
            }
            .padding(6)
        }
    }

    // MARK: - 3. Language Switch Shortcut

    private var shortcutSection: some View {
        GroupBox("Quick Language Switch Shortcut") {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Cycle Enabled Languages")
                        .font(.body.weight(.medium))
                    Text("Works globally in addition to macOS Globe / Ctrl+Space. Press Esc to cancel recording.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    if isRecordingShortcut {
                        stopRecordingShortcut()
                    } else {
                        startRecordingShortcut()
                    }
                } label: {
                    Text(isRecordingShortcut ? "Press keys…" : manager.config.switchShortcutDisplay)
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .frame(minWidth: 96)
                }
                .buttonStyle(.bordered)

                Button("Reset") {
                    stopRecordingShortcut()
                    manager.config.switchShortcutKeyCode = InputMethodConfig.default.switchShortcutKeyCode
                    manager.config.switchShortcutModifiers = InputMethodConfig.default.switchShortcutModifiers
                    manager.config.switchShortcutDisplay = InputMethodConfig.default.switchShortcutDisplay
                    manager.saveConfig()
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }
            .padding(6)
        }
    }

    // MARK: - 4. Avro Phonetic Preferences

    private var avroOptionsSection: some View {
        GroupBox("Avro Phonetic (Bengali) Options") {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Typing Mode", selection: Binding(
                    get: { manager.config.avroTypingMode },
                    set: { manager.config.avroTypingMode = $0; manager.saveConfig() }
                )) {
                    ForEach(PhoneticTypingMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.menu)

                Text(manager.config.avroTypingMode.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Divider()

                Toggle("Show Suggestion Box (Candidate Popup)", isOn: configBinding(\.showCandidateWindow))

                if manager.config.showCandidateWindow {
                    VStack(alignment: .leading, spacing: 6) {
                        Picker("Suggestion Box Position", selection: Binding(
                            get: { manager.config.candidatePositionMode },
                            set: { manager.config.candidatePositionMode = $0; manager.saveConfig() }
                        )) {
                            ForEach(CandidatePositionMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .pickerStyle(.menu)

                        if manager.config.candidatePositionMode == .lockedPosition {
                            HStack {
                                Text("Drag the suggestion box anywhere while typing to lock its position.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                if manager.config.lockedPanelX != nil {
                                    Button("Reset") {
                                        manager.config.lockedPanelX = nil
                                        manager.config.lockedPanelY = nil
                                        manager.saveConfig()
                                    }
                                    .font(.caption)
                                    .buttonStyle(.bordered)
                                }
                            }
                        }
                    }
                    .padding(.leading, 16)
                }

                Toggle("Show Raw Phonetic Preview in Popup", isOn: configBinding(\.showPhoneticPreview))
                Toggle("Enable Dictionary Word Suggestions", isOn: configBinding(\.enableDictionary))
                Toggle("Enable Phonetic Autocorrect (e.g., valo → ভালো, amra → আমরা)", isOn: configBinding(\.enableAutocorrect))
                Toggle("Convert Digits to Bengali Numerals (0–9 → ০–৯)", isOn: configBinding(\.convertNumbersToBengali))
                Toggle("Insert Space After Committing Word on Spacebar", isOn: configBinding(\.autoCommitOnSpace))

                Divider()

                HStack {
                    Text("Candidate Font Size (\(Int(manager.config.candidateFontSize)) pt)")
                        .font(.subheadline)
                    Slider(
                        value: Binding(
                            get: { manager.config.candidateFontSize },
                            set: { manager.config.candidateFontSize = $0; manager.saveConfig() }
                        ),
                        in: 12...22,
                        step: 1
                    )
                }

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Personal Learned Dictionary (\(AvroDictionary.shared.learnedWordCount) custom words)")
                            .font(.subheadline)
                        Text("Automatically learns new words & names you type when pressing Space or Enter.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Clear Learned") {
                        AvroDictionary.shared.clearUserHistory()
                    }
                    .buttonStyle(.bordered)
                    .disabled(AvroDictionary.shared.learnedWordCount == 0)
                }
            }
            .padding(6)
        }
    }

    // MARK: - 4b. Custom Phrases & Snippets

    private var customPhrasesSection: some View {
        GroupBox("Custom Phrases & Snippets") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Add a short trigger (at least 2 letters) and any full Bengali or English line. Type the trigger to get it in the suggestion box.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    TextField("Trigger (e.g., intro)", text: $newPhraseTrigger)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 150)

                    TextField("Full phrase or entire line...", text: $newPhraseText)
                        .textFieldStyle(.roundedBorder)

                    Button("Add") {
                        AvroDictionary.shared.upsertCustomPhrase(
                            trigger: newPhraseTrigger,
                            phrase: newPhraseText
                        )
                        customPhrases = AvroDictionary.shared.allCustomPhrases()
                        newPhraseTrigger = ""
                        newPhraseText = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(
                        newPhraseTrigger.trimmingCharacters(in: .whitespacesAndNewlines).count < 2 ||
                        newPhraseText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                }

                if !customPhrases.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(customPhrases, id: \.trigger) { item in
                            HStack(spacing: 8) {
                                Text(item.trigger)
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))

                                Text(item.phrase)
                                    .font(.subheadline)
                                    .lineLimit(1)
                                    .truncationMode(.tail)

                                Spacer()

                                Button(role: .destructive) {
                                    AvroDictionary.shared.removeCustomPhrase(trigger: item.trigger)
                                    customPhrases = AvroDictionary.shared.allCustomPhrases()
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .padding(6)
        }
    }

    // MARK: - 5. Live Avro Phonetic Test Pad

    private var liveTestPadSection: some View {
        GroupBox("Avro Phonetic Live Preview") {
            VStack(alignment: .leading, spacing: 8) {
                TextField("Type Avro phonetic Latin (e.g., ami banglay gan gai. se koreche.)", text: $sandboxInput)
                    .textFieldStyle(.roundedBorder)

                HStack {
                    Text("Output:")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(AvroPhoneticEngine.transliterate(
                        sandboxInput,
                        convertNumbers: manager.config.convertNumbersToBengali
                    ))
                    .font(.system(size: CGFloat(manager.config.candidateFontSize) + 1))
                    .textSelection(.enabled)
                    Spacer()
                }
                .padding(8)
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
            }
            .padding(6)
        }
    }

    // MARK: - 6. Collapsible Official Avro Phonetic Quick Reference

    private var cheatSheetSection: some View {
        DisclosureGroup("Avro Phonetic Quick Reference (OmicronLab Standard)", isExpanded: $showCheatSheet) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Vowels & Kars: a (আ/া) • i (ই/ি) • I,ee (ঈ/ী) • u,oo (উ/ু) • U (ঊ/ূ) • rri (ঋ/ৃ) • e (এ/ে) • OI (ঐ/ৈ) • O (ও/ো) • OU (ঔ/ৌ) • o (অ / silent)")
                Text("Consonants (Case-Sensitive): c/ch (চ/ছ) • t/T (ত/ট) • d/D (দ/ড) • n/N (ন/ণ) • s/S/Sh (স/শ/ষ) • r/R/Rh (র/ড়/ঢ়) • j/J (জ/জ়) • Ng/NG/ng (ঙ/ঞ/ং)")
                Text("Conjuncts & Accent Key (`): kkh,kx (ক্ষ) • gg,jNG (জ্ঞ) • rr (রেফ র্) • Z (্য) • rZ (র‍্য) • ,, (হসন্ত ্) • t`` (ৎ) • .` (.) • :` (:) • NumPad . (.) • `i (ই) • i` (ি) • ^ (ঁ) • $ (৳)")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.top, 6)
        }
        .padding(12)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Helpers

    private func configBinding(_ keyPath: WritableKeyPath<InputMethodConfig, Bool>) -> Binding<Bool> {
        Binding(
            get: { manager.config[keyPath: keyPath] },
            set: { newValue in
                manager.config[keyPath: keyPath] = newValue
                manager.saveConfig()
            }
        )
    }

    private func startRecordingShortcut() {
        isRecordingShortcut = true
        shortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Escape cancels recording
                stopRecordingShortcut()
                return nil
            }
            let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
            guard !flags.isEmpty else { return event }

            manager.config.switchShortcutKeyCode = event.keyCode
            manager.config.switchShortcutModifiers = flags.rawValue
            manager.config.switchShortcutDisplay = formatShortcut(
                flags: flags,
                keyCode: event.keyCode,
                characters: event.charactersIgnoringModifiers ?? ""
            )
            manager.saveConfig()
            stopRecordingShortcut()
            return nil
        }
    }

    private func stopRecordingShortcut() {
        isRecordingShortcut = false
        if let monitor = shortcutMonitor {
            NSEvent.removeMonitor(monitor)
            shortcutMonitor = nil
        }
    }

    private func formatShortcut(flags: NSEvent.ModifierFlags, keyCode: UInt16, characters: String) -> String {
        var s = ""
        if flags.contains(.control) { s += "⌃" }
        if flags.contains(.option) { s += "⌥" }
        if flags.contains(.shift) { s += "⇧" }
        if flags.contains(.command) { s += "⌘" }

        switch keyCode {
        case 49: s += "Space"
        case 48: s += "⇥"
        case 36, 76: s += "↩"
        case 51: s += "⌫"
        case 123: s += "←"
        case 124: s += "→"
        case 125: s += "↓"
        case 126: s += "↑"
        default: s += characters.uppercased()
        }
        return s
    }
}
