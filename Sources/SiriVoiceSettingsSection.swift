import SwiftUI
import AVFoundation
import AppKit

public struct SystemVoiceItem: Identifiable, Hashable {
    public var id: String { tag }
    public let tag: String
    public let label: String
    public let isInstalled: Bool

    public init(tag: String, label: String, isInstalled: Bool = true) {
        self.tag = tag
        self.label = label
        self.isInstalled = isInstalled
    }
}

public enum SiriVoiceCatalog {
    public static func formatVoiceLabel(_ voice: AVSpeechSynthesisVoice) -> String {
        let loc = Locale.current.localizedString(forIdentifier: voice.language) ?? voice.language
        let id = voice.identifier
        if id.contains(".siri.") || id.contains("gryphon") {
            let tier = id.contains("natural") ? "Siri Natural" : (id.contains("neural") ? "Siri Neural" : "Siri")
            let rawName: String
            if let lastDot = id.split(separator: ".").last, !lastDot.contains("_") {
                rawName = String(lastDot)
            } else {
                let parts = id.split(separator: "_")
                rawName = parts.count >= 2 ? String(parts[1]) : voice.name
            }
            let displayName = rawName.capitalized
            if voice.name.lowercased().contains(displayName.lowercased()) {
                return "\(voice.name) (\(tier) • \(loc))"
            }
            return "\(voice.name) — \(displayName) (\(tier) • \(loc))"
        }
        return "\(voice.name) (\(loc))"
    }

    public static func accentName(for locale: String) -> String {
        switch locale {
        case "en-US": return "American"
        case "en-AU": return "Australian"
        case "en-GB": return "British"
        case "en-IN": return "Indian"
        case "en-IE": return "Irish"
        case "en-ZA": return "South African"
        default: return Locale.current.localizedString(forIdentifier: locale) ?? locale
        }
    }

    public static func loadAvailableVoices() -> [SystemVoiceItem] {
        var items: [SystemVoiceItem] = [
            SystemVoiceItem(tag: "default", label: "Default (System Default)", isInstalled: true)
        ]
        var seenIds = Set<String>(["default"])
        var seenNames = Set<String>(["default"])

        var pendingSiriItems: [SystemVoiceItem] = []

        // 1. All Siri voices (installed first, downloadable catalog grouped below)
        let siriScript = Bundle.main.path(forResource: "siri_tts", ofType: "swift")
            ?? "/Volumes/Transecnd/DEV_AREA/agent-speak/Resources/siri_tts.swift"
        if FileManager.default.fileExists(atPath: siriScript) {
            let proc = Process()
            let pipe = Pipe()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/swift")
            proc.arguments = [siriScript, "--list"]
            proc.standardOutput = pipe
            proc.standardError = FileHandle.nullDevice
            try? proc.run()
            proc.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                for entry in list {
                    guard let id = entry["id"] as? String,
                          let name = entry["name"] as? String,
                          let lang = entry["language"] as? String else { continue }
                    let isInstalled = (entry["installed"] as? Bool) ?? false
                    let speakerRaw = (entry["speaker"] as? String) ?? name
                    let speaker = speakerRaw.hasPrefix("en-") ? speakerRaw : speakerRaw.capitalized
                    let accent = accentName(for: lang)
                    let statusTag = isInstalled ? "Siri • Ready" : "Siri • Preview / Download in Settings"
                    let label = speaker.lowercased() == name.lowercased()
                        ? "\(accent) \(name) (\(statusTag))"
                        : "\(accent) \(name) — \(speaker) (\(statusTag))"
                    if !seenIds.contains(id) {
                        seenIds.insert(id)
                        let item = SystemVoiceItem(tag: id, label: label, isInstalled: isInstalled)
                        if isInstalled {
                            seenNames.insert(name.lowercased())
                            items.append(item)
                        } else {
                            pendingSiriItems.append(item)
                        }
                    }
                }
            }
        }

        let avVoices = AVSpeechSynthesisVoice.speechVoices()

        // 2. Premium & Enhanced downloaded voices
        let premiumVoices = avVoices.filter {
            ($0.quality == .premium || $0.quality == .enhanced) &&
            !$0.identifier.contains(".siri.") && !$0.identifier.contains("gryphon")
        }.sorted { $0.quality.rawValue > $1.quality.rawValue || ($0.quality == $1.quality && $0.name < $1.name) }
        for v in premiumVoices {
            if !seenIds.contains(v.identifier) {
                seenIds.insert(v.identifier)
                seenNames.insert(v.name.lowercased())
                items.append(SystemVoiceItem(tag: v.identifier, label: formatVoiceLabel(v)))
            }
        }

        // 3. Curated standard voices
        let curated: [(tag: String, label: String)] = [
            ("Samantha", "Samantha (US English)"), ("Daniel", "Daniel (British English)"),
            ("Karen", "Karen (Australian English)"), ("Moira", "Moira (Irish English)"),
            ("Rishi", "Rishi (Indian English)"), ("Tessa", "Tessa (South African English)"),
            ("Fred", "Fred (Classic macOS)"), ("Piya", "Piya (Bengali)"), ("Alex", "Alex (Natural US)")
        ]
        for c in curated {
            if !seenNames.contains(c.tag.lowercased()) {
                items.append(SystemVoiceItem(tag: c.tag, label: c.label))
                seenNames.insert(c.tag.lowercased())
            }
        }

        // 4. Downloadable Siri voices (with built-in Apple audio preview)
        items.append(contentsOf: pendingSiriItems)

        // 5. Remaining system voices
        for v in avVoices {
            let name = v.name
            if !seenIds.contains(v.identifier) && !seenNames.contains(name.lowercased()) {
                seenIds.insert(v.identifier)
                seenNames.insert(name.lowercased())
                items.append(SystemVoiceItem(tag: v.identifier, label: formatVoiceLabel(v)))
            }
        }
        return items
    }

    private static var activePreviewSound: NSSound?

    public static func previewPendingVoice(_ tag: String) {
        // tag format: siri_pending:<locale>:<speaker>
        let parts = tag.split(separator: ":", maxSplits: 2)
        guard parts.count == 3 else { return }
        let locale = String(parts[1])
        let speaker = String(parts[2])
        let previewPath = "/System/Library/PrivateFrameworks/SiriTTSService.framework/Resources/VoicePreviews/\(locale)_\(speaker).caf"
        activePreviewSound?.stop()
        if FileManager.default.fileExists(atPath: previewPath),
           let sound = NSSound(contentsOfFile: previewPath, byReference: true) {
            activePreviewSound = sound
            sound.play()
        }
    }

    public static func openSiriSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}

public struct SiriPaceExpressivityView: View {
    @Binding public var siriPace: Double
    @Binding public var siriExpressivity: Double
    public var isPendingDownload: Bool
    public var onSave: () -> Void
    public var onRefreshVoices: () -> Void

    public init(
        siriPace: Binding<Double>,
        siriExpressivity: Binding<Double>,
        isPendingDownload: Bool,
        onSave: @escaping () -> Void,
        onRefreshVoices: @escaping () -> Void
    ) {
        self._siriPace = siriPace
        self._siriExpressivity = siriExpressivity
        self.isPendingDownload = isPendingDownload
        self.onSave = onSave
        self.onRefreshVoices = onRefreshVoices
    }

    public var body: some View {
        VStack(spacing: 0) {
            if isPendingDownload {
                Divider().padding(.leading, 54)
                HStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 14))
                        .foregroundColor(.orange)
                    Text("This Siri voice isn't downloaded on your Mac yet. Click it in Siri Settings to download, then tap Refresh.")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    Spacer()
                    Button("Open Siri Settings") {
                        SiriVoiceCatalog.openSiriSystemSettings()
                    }
                    .controlSize(.small)
                    Button("Refresh") {
                        onRefreshVoices()
                    }
                    .controlSize(.small)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }

            Divider().padding(.leading, 54)

            // Pace Slider
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.blue.opacity(0.15))
                        .frame(width: 28, height: 28)
                    Image(systemName: "gauge.with.dots.needle.67percent")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.blue)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Pace")
                            .font(.system(size: 13, weight: .medium))
                        Text(String(format: "%.2fx", siriPace))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                    Text("Adjust speaking speed for Siri & System voices")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Slider(value: $siriPace, in: 0.70...1.45, step: 0.05) { _ in
                    onSave()
                }
                .frame(width: 170)
                Button("Reset") {
                    siriPace = 1.0
                    onSave()
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider().padding(.leading, 54)

            // Expressivity Slider
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.pink.opacity(0.15))
                        .frame(width: 28, height: 28)
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.pink)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Expressivity")
                            .font(.system(size: 13, weight: .medium))
                        Text("\(Int(round(siriExpressivity * 100)))%")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                    Text("Adjust vocal warmth, pitch lift, and tone")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Slider(value: $siriExpressivity, in: 0.0...1.0, step: 0.05) { _ in
                    onSave()
                }
                .frame(width: 170)
                Button("Reset") {
                    siriExpressivity = 0.5
                    onSave()
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }
}
