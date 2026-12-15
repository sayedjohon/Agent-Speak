import AVFoundation
import Foundation

func buildAllSiriVoicesJSON() -> String {
    let installed = AVSpeechSynthesisVoice.speechVoices().filter {
        $0.identifier.contains(".siri.") || $0.identifier.contains("gryphon")
    }

    var results: [[String: Any]] = []
    var matchedInstalledIds = Set<String>()

    let mapPath = "/System/Library/PrivateFrameworks/SiriTTSService.framework/Resources/AssistantVoiceMap.plist"
    if let data = FileManager.default.contents(atPath: mapPath),
       let plist = try? PropertySerializationHelper.loadPlist(data) {
        let targetLocales = ["en-US", "en-GB", "en-AU", "en-IN", "en-IE", "en-ZA"]
        for locale in targetLocales {
            guard let entries = plist[locale] as? [[String: Any]] else { continue }
            let sorted = entries.sorted { ($0["order"] as? Int ?? 99) < ($1["order"] as? Int ?? 99) }
            for entry in sorted {
                let rawName = (entry["name"] as? String) ?? ""
                let order = (entry["order"] as? Int) ?? 0
                let gender = (entry["gender"] as? Int) ?? 0
                let voiceLabel = order > 0 ? "Voice \(order)" : rawName

                // Match against installed AVSpeechSynthesisVoice by speaker name and language
                let match = installed.first { v in
                    v.language == locale &&
                    (v.identifier.lowercased().contains(rawName.lowercased()) ||
                     v.name.caseInsensitiveCompare(voiceLabel) == .orderedSame)
                }

                if let m = match {
                    matchedInstalledIds.insert(m.identifier)
                    results.append([
                        "id": m.identifier,
                        "name": m.name,
                        "speaker": rawName,
                        "language": locale,
                        "order": order,
                        "gender": gender,
                        "installed": true
                    ])
                } else {
                    results.append([
                        "id": "siri_pending:\(locale):\(rawName)",
                        "name": voiceLabel,
                        "speaker": rawName,
                        "language": locale,
                        "order": order,
                        "gender": gender,
                        "installed": false
                    ])
                }
            }
        }
    }

    // Include any other installed Siri voices (e.g. non-English) not already listed
    for v in installed where !matchedInstalledIds.contains(v.identifier) {
        results.append([
            "id": v.identifier,
            "name": v.name,
            "speaker": v.name,
            "language": v.language,
            "order": 0,
            "gender": v.gender.rawValue,
            "installed": true
        ])
    }

    if let jsonData = try? JSONSerialization.data(withJSONObject: results, options: []),
       let jsonStr = String(data: jsonData, encoding: .utf8) {
        return jsonStr
    }
    return "[]"
}

enum PropertySerializationHelper {
    static func loadPlist(_ data: Data) throws -> [String: Any] {
        let obj = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        return obj as? [String: Any] ?? [:]
    }
}

let args = CommandLine.arguments
if args.count >= 2 && args[1] == "--list" {
    print(buildAllSiriVoicesJSON())
    exit(0)
}

guard args.count >= 4 else {
    fputs("Usage: siri_tts.swift <voiceIdOrName> <outputWavPath> <text> [rate] [pitch]\n", stderr)
    exit(1)
}

let voiceSpec = args[1]
let outPath = args[2]
let text = args[3]
let rate: Float = args.count >= 5 ? (Float(args[4]) ?? AVSpeechUtteranceDefaultSpeechRate) : AVSpeechUtteranceDefaultSpeechRate
let pitch: Float = args.count >= 6 ? (Float(args[5]) ?? 1.0) : 1.0

let resolved = AVSpeechSynthesisVoice(identifier: voiceSpec)
    ?? AVSpeechSynthesisVoice.speechVoices().first(where: {
        $0.name.caseInsensitiveCompare(voiceSpec) == .orderedSame
    })

guard let voice = resolved else {
    fputs("NO_VOICE: \(voiceSpec)\n", stderr)
    exit(2)
}

let synth = AVSpeechSynthesizer()
let utterance = AVSpeechUtterance(string: text)
utterance.voice = voice
utterance.rate = min(max(rate, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
utterance.pitchMultiplier = min(max(pitch, 0.5), 2.0)

let sem = DispatchSemaphore(value: 0)
var outFile: AVAudioFile?
var totalFrames: AVAudioFrameCount = 0
var writeFailed = false

DispatchQueue.global(qos: .userInitiated).async {
    let outURL = URL(fileURLWithPath: outPath)
    try? FileManager.default.removeItem(at: outURL)

    synth.write(utterance) { buffer in
        guard let pcm = buffer as? AVAudioPCMBuffer else { return }
        if pcm.frameLength == 0 {
            outFile = nil
            sem.signal()
            return
        }
        if outFile == nil {
            do {
                outFile = try AVAudioFile(
                    forWriting: outURL,
                    settings: pcm.format.settings,
                    commonFormat: pcm.format.commonFormat,
                    interleaved: pcm.format.isInterleaved
                )
            } catch {
                writeFailed = true
                outFile = nil
                sem.signal()
                return
            }
        }
        do {
            try outFile?.write(from: pcm)
            totalFrames += pcm.frameLength
        } catch {
            writeFailed = true
            outFile = nil
            sem.signal()
        }
    }

    let res = sem.wait(timeout: .now() + 20.0)
    if res == .timedOut || writeFailed || totalFrames == 0 {
        try? FileManager.default.removeItem(at: outURL)
        exit(3)
    }
    print("OK:\(totalFrames)")
    exit(0)
}

RunLoop.main.run(until: Date().addingTimeInterval(21.0))
