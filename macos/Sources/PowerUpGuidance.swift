import Foundation
import AVFoundation

// Prefer a normal teaching voice even when macOS lists its character voices first.
enum PowerUpEnglishVoice {
    static func rank(language: String, name: String, identifier: String, quality: Int, special: Bool) -> Int? {
        guard !special, language == "en-GB" || language == "en-US",
              !identifier.hasPrefix("com.apple.eloquence.") else { return nil }
        let standard = language == "en-GB" ? ["Daniel", "Serena", "Kate", "Oliver", "Stephanie"]
                                            : ["Samantha", "Ava", "Tom", "Allison", "Alex", "Zoe"]
        guard let order = standard.firstIndex(of: name) else { return nil }
        return (language == "en-GB" ? 0 : 100) + (3 - quality) * 10 + order
    }

    static func preferred() -> AVSpeechSynthesisVoice? {
        let choices = AVSpeechSynthesisVoice.speechVoices().compactMap { voice -> (Int, AVSpeechSynthesisVoice)? in
            guard let rank = rank(language: voice.language, name: voice.name, identifier: voice.identifier,
                                 quality: voice.quality.rawValue, special: !voice.voiceTraits.isEmpty) else { return nil }
            return (rank, voice)
        }
        return choices.min { $0.0 < $1.0 }?.1
    }
}

// The complete written instructions stay on the card. The portable package carries
// short, locally rendered Mandarin cues alongside the original English material.
struct PowerUpGuidance {
    struct Cue {
        let key: String
        let line: String
        let url: URL
    }
    private let folder: URL
    private let lines: [String: String]

    init(root: URL, courseID: String = "powerup-0") {
        folder = root.appendingPathComponent("\(courseID)/guides", isDirectory: true)
        let data = try? Data(contentsOf: folder.appendingPathComponent("index.json"))
        lines = data.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
    }

    func cue(for text: String, lesson: PowerUpLesson?, card: PowerUpCard?, opening: Bool) -> Cue? {
        guard !lines.isEmpty else { return nil }
        let key: String
        if opening, let lesson {
            key = lesson.id
        } else if let card, text == card.guideText {
            key = card.missionPage?.sourceID ?? card.id
        } else if let feedback = lines.first(where: { $0.value == text }) {
            key = feedback.key
        } else { return nil }
        guard let line = lines[key], !key.contains("/"), !key.contains("..") else { return nil }
        let url = folder.appendingPathComponent(key + ".wav")
        return FileManager.default.fileExists(atPath: url.path) ? Cue(key: key, line: line, url: url) : nil
    }

    static func spoken(_ text: String, cue: Cue?) -> String {
        // Keep ordinary courses unchanged and use the portable transcript for mixed prompts.
        guard let cue else { return text }
        guard text.range(of: #"[a-zA-Z/×→✓✗_·…+]|[0-9][.:-][0-9]"#, options: .regularExpression) != nil else { return text }
        return cue.line
    }
}
