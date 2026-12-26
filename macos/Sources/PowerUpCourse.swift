import Foundation
import AVFoundation
import AppKit

// Local-first interactive Power Up 0–4 course engine (spec 014).
// - Read managed or packaged courses, never the source-material directory.
// - Organized by Unit (Unit 0 Hello + Unit 1 Friends and family ...) -> official lessons -> unified interactive cards.
// - Trims long environmental/music preambles via [audioStart, audioEnd].
// - Uses isolated official slices when available and falls back to crisp offline British English speech
//   for single words/sentences/hotspots (never playing unrelated 45s dialogues or songs).
// - Offline-first; cloud Lily receives active Unit/Lesson/Card context when connected.

// MARK: - Manifest & Curriculum Models

struct PowerUpCourseManifest: Codable, Equatable {
    var courseID: String
    var title: String
    var titleZh: String
    var edition: String
    var units: [PowerUpUnitSummary]

    var level: Int { Int(courseID.split(separator: "-").last ?? "") ?? 0 }
    var availableUnits: [PowerUpUnitSummary] { units.filter(\.available) }
}

struct PowerUpUnitSummary: Codable, Identifiable, Equatable {
    var id: String
    var unitNumber: Int
    var title: String
    var titleZh: String
    var subtitleZh: String
    var literacyStage: String
    var coverImage: String?
    var folder: String?
    var available: Bool
    var lessonCount: Int
    var videoCount: Int
    var vocabPreview: [String]

    var stageLabelZh: String {
        switch literacyStage {
        case "listening_speaking_only", "active_read_spell": return "听说读写 · 主动拼读"
        case "word_recognition": return "词汇认读与拼写"
        case "short_phrases": return "短语朗读与句型"
        default: return "官方启蒙课程"
        }
    }
}

struct PowerUpFlashcard: Codable, Identifiable, Equatable {
    var id: String
    var number: Int
    var group: String
    var word: String
    var zh: String
    var image: String
    var audio: String?
    var audioStart: Double?
    var audioEnd: Double?
}

struct PowerUpHotspot: Codable, Identifiable, Equatable {
    var id: String
    var labelEn: String
    var labelZh: String
    var x: Double
    var y: Double
    var radius: Double
    var isBonus: Bool? = nil
    var spokenEn: String? = nil
    var audio: String? = nil
    var audioStart: Double? = nil
    var audioEnd: Double? = nil

    var effectiveSpokenEn: String {
        let trimmed = spokenEn?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? labelEn : trimmed
    }
}

struct PowerUpAudioTrack: Codable, Identifiable, Equatable {
    var id: String
    var titleEn: String
    var titleZh: String
    var file: String
    var scriptEn: String?
    var audioStart: Double? = nil
    var audioEnd: Double? = nil
}

struct PowerUpActivityItem: Codable, Identifiable, Equatable {
    var id: String
    var promptEn: String
    var reviewEn: String? = nil
    var wordAudio: String? = nil
    var promptZh: String
    var image: String?
    var options: [String]
    var optionImages: [String]?
    var correctIndex: Int
    var feedbackZh: String
    var audioStart: Double? = nil
    var audioEnd: Double? = nil

    func englishPrompt(solved: Bool) -> String {
        solved ? reviewEn ?? promptEn : promptEn
    }

    // Older manifests already identify every worked example in the prompt.
    // Some occur in the middle of an exercise, not at its first position.
    var isExample: Bool { promptZh.hasPrefix("例题") }

    /// Preserve source indexes for answer history and artwork. Arrange number keys numerically
    /// and word banks alphabetically so their positions do not spell out the recording order.
    var optionOrder: [Int] {
        let indexes = Array(options.indices)
        let numbers = options.compactMap { Int($0) }
        if numbers.count == options.count {
            return indexes.sorted { numbers[$0] < numbers[$1] }
        }
        if options.allSatisfy({ $0.first?.isLowercase == true }) {
            return indexes.sorted { options[$0] < options[$1] }
        }
        return indexes
    }
}

struct PowerUpMatchPair: Codable, Identifiable, Equatable {
    var id: String
    var leftEn: String
    var leftImage: String?
    var rightEn: String
    var rightImage: String?
}

struct PowerUpReadItem: Codable, Identifiable, Equatable {
    var id: String
    var kind: String? = nil // "word" | "sentence"
    var sentenceEn: String
    var meaningZh: String
    var image: String?
    var audio: String?
    var audioStart: Double? = nil
    var audioEnd: Double? = nil

    var isWord: Bool { kind == "word" }
}

struct PowerUpSpellItem: Codable, Identifiable, Equatable {
    var id: String
    var word: String
    var hintZh: String
    var sentenceFrameEn: String?
    var image: String?
    var audio: String?
    var audioStart: Double? = nil
    var audioEnd: Double? = nil

    func frame(solved: Bool) -> String? {
        guard solved, let frame = sentenceFrameEn else { return sentenceFrameEn }
        // A numbered first-letter clue includes the first letter of the word.
        // Keep the number, but replace the entire clue (e.g. "1. b _ _ _").
        if let clue = frame.range(of: #"[A-Za-z](?: +_)+$"#, options: .regularExpression) {
            return frame.replacingCharacters(in: clue, with: word)
        }
        guard let blank = frame.range(of: #"_{3,}"#, options: .regularExpression) else { return frame }
        let sentenceStart = blank.lowerBound == frame.startIndex && frame.last.map { ".!?".contains($0) } == true
        let address = frame.hasPrefix("Hello, ") && ["mum", "dad"].contains(word.lowercased())
        let replacement = sentenceStart || address ? word.prefix(1).uppercased() + word.dropFirst() : word
        return frame.replacingCharacters(in: blank, with: replacement)
    }
}

struct PowerUpSentenceItem: Codable, Identifiable, Equatable {
    var id: String
    var sentenceEn: String
    var words: [String]
    var punctuation: String
    var hintZh: String
    var image: String?
    var audio: String?
    var audioStart: Double? = nil
    var audioEnd: Double? = nil
}

struct PowerUpReplyTurn: Codable, Equatable {
    var questionEn: String
    var sampleEn: String
    var audioStart: Double? = nil
    var audioEnd: Double? = nil
}

// Edges are percentages of the original page, measured from the top left.
struct PowerUpPageRegion: Codable, Equatable {
    var image: String
    var top: Double
    var bottom: Double
    var left: Double? = nil
    var right: Double? = nil
    var items: [String]? = nil

    var isValid: Bool {
        0 <= top && top < bottom && bottom <= 100 &&
        0 <= (left ?? 0) && (left ?? 0) < (right ?? 100) && (right ?? 100) <= 100
    }
    var bounds: CGRect {
        CGRect(x: (left ?? 0) / 100, y: top / 100,
               width: ((right ?? 100) - (left ?? 0)) / 100, height: (bottom - top) / 100)
    }

    func project(_ spot: PowerUpHotspot) -> PowerUpHotspot {
        var projected = spot
        projected.x = (spot.x - bounds.minX) / bounds.width
        projected.y = (spot.y - bounds.minY) / bounds.height
        return projected
    }

}

// A task is a section of the original printed page. It can share a picture
// with a neighbouring question, but never carries an assumed correct free reply.
struct PowerUpStudyPart: Codable, Equatable, Identifiable {
    var id: String
    var top: Double
    var bottom: Double
    var actionZh: String
    var trackIDs: [String]
    var autoplay: Bool
    var questionsEn: [String]? = nil
    var listeningCueEn: String? = nil
}

struct PowerUpCard: Codable, Identifiable, Equatable {
    var id: String
    // "videoPlayer" | "pageExplore" | "readAloud" | "wordSpell" | "sentenceBuild" | "officialActivity" | "rolePlayMission"
    // (legacy "flashcardSpeak" also remains decodable for compatibility)
    var type: String
    var titleEn: String
    var titleZh: String
    var lilyGuideZh: String
    var videoFile: String? = nil
    var vttFile: String? = nil
    var altAudioTitleZh: String? = nil
    var altAudioFile: String? = nil
    var pageImages: [String]? = nil
    var audioTracks: [PowerUpAudioTrack]? = nil
    var hotspots: [PowerUpHotspot]? = nil
    var cardIDs: [String]? = nil
    var chantAudio: String? = nil
    var activityMode: String? = nil
    var referenceImage: String? = nil
    var activityAudio: String? = nil
    var activityAudio2: String? = nil
    var items: [PowerUpActivityItem]? = nil
    var pairs: [PowerUpMatchPair]? = nil
    var pictureOnlySide: String? = nil
    var multiPickTargetIDs: [String]? = nil
    var readItems: [PowerUpReadItem]? = nil
    var spellItems: [PowerUpSpellItem]? = nil
    var sentenceItems: [PowerUpSentenceItem]? = nil
    var speakingPromptsEn: [String]? = nil
    var replyTurns: [PowerUpReplyTurn]? = nil
    var missionAudio: String? = nil
    var printablePdf: String? = nil
    var previewImages: [String]? = nil
    var cloudStarterZh: String? = nil
    var paperGuideZh: String? = nil
    var paperImage: String? = nil
    var pageRegions: [PowerUpPageRegion]? = nil
    var wordChoices: [String]? = nil
    var studyParts: [PowerUpStudyPart]? = nil
    var reviewText: String? = nil
    var missionPage: PowerUpMissionPage? = nil
    var examSourcePage: Int? = nil

    // A card can end a short rehearsal with a question of its own.
    // Reply IDs never alias an old, fixed-text pronunciation result.
    var oralCount: Int { (speakingPromptsEn?.count ?? 0) + (replyTurns?.count ?? 0) }

    func oralPrompt(at index: Int) -> (id: String, text: String, reply: PowerUpReplyTurn?)? {
        guard type == "rolePlayMission", index >= 0 else { return nil }
        if let lines = speakingPromptsEn, lines.indices.contains(index) {
            let key = missionPage.flatMap { $0.lineIDs.indices.contains(index) ? $0.lineIDs[index] : nil }
            return (key ?? "\(id)-p\(index)", lines[index], nil)
        }
        let offset = index - (speakingPromptsEn?.count ?? 0)
        guard let replyTurns, replyTurns.indices.contains(offset) else { return nil }
        let turn = replyTurns[offset]
        let key = missionPage != nil && id.hasSuffix("-home") ? id + "-page1" : id
        return ("\(key)-reply-\(offset)", turn.questionEn, turn)
    }

    var usesSpokenChoices: Bool { type == "officialActivity" && activityMode == "listenAndSay" }
    var hasPaperActivity: Bool { printablePdf != nil || paperGuideZh != nil }

    // With a shared page, item.image remains a detail inset (e.g. counting).
    // Without one, the current picture is the whole scene for this question.
    func activityPicture(for item: PowerUpActivityItem?) -> String? {
        referenceImage ?? (activityMode == "pictureMatch" ? item?.image : nil)
    }

    var isPhraseBuild: Bool {
        type == "sentenceBuild" && sentenceItems?.first?.punctuation == ""
    }

    // The optional continuation is pictured separately from the printed task.
    var readingPages: [String] {
        guard type == "officialActivity", activityMode == "chooseNumber",
              let referenceImage, audioTracks?.isEmpty == false else { return [] }
        return [referenceImage] + (previewImages ?? [])
    }

    var stepLabelZh: String {
        switch type {
        case "videoPlayer": return "看动画"
        case "pageExplore": return "点图听读"
        case "studyPage": return titleZh
        case "flashcardSpeak", "readAloud": return "词句朗读"
        case "wordSpell": return "单词拼写"
        case "sentenceBuild": return isPhraseBuild ? "短语组词" : "句型组句"
        case "officialActivity":
            switch activityMode {
            case "listenAndSay": return titleZh == "听词选图" ? "听词选图" : "听句选图"
            case "stickerPlace": return "听音配图"
            case "pictureMatch": return "看图配对"
            case "listenAndFind": return "听音配对"
            case "chooseNumber": return activityAudio == nil ? "选一选" : "听一听，选一选"
            case "tickOrCross": return "判对错"
            case "colourPick": return "选颜色"
            case "matchPairs": return titleZh.contains("首音") ? "首音连线" : "连线配对"
            case "whoIsSpeaking": return "猜谁说的"
            case "multiPick": return id == "u01-l03-c5" ? "找家人" : "多选练习"
            default: return "练习"
            }
        case "rolePlayMission": return "开口任务"
        default: return "活动"
        }
    }

    // Only these Second Edition review pages print a separate self-evaluation
    // below the exercise. The first unit has a shorter exercise (six panels).
    var referenceHeightFraction: CGFloat {
        guard type == "officialActivity" else { return 1 }
        switch referenceImage {
        case "pages/ab-17.jpg": return 0.70
        case "pages/ab-27.jpg", "pages/ab-37.jpg", "pages/ab-49.jpg", "pages/ab-59.jpg",
             "pages/ab-69.jpg", "pages/ab-81.jpg", "pages/ab-91.jpg", "pages/ab-101.jpg":
            return 0.727
        default: return 1
        }
    }

    func pageRegion(for image: String?, itemID: String? = nil) -> PowerUpPageRegion? {
        guard let image else { return nil }
        if let area = pageRegions?.first(where: {
            $0.image == image && $0.isValid && ($0.items == nil || $0.items?.contains(itemID ?? "") == true)
        }) { return area }
        guard image == referenceImage, referenceHeightFraction < 1 else { return nil }
        return PowerUpPageRegion(image: image, top: 0, bottom: referenceHeightFraction * 100)
    }

    var validPageRegions: Bool {
        guard let regions = pageRegions else { return true }
        var assigned = Set<String>()
        for area in regions {
            guard area.isValid else { return false }
            let page = area.image
            let isReference = referenceImage == page
            let isPage = pageImages?.contains(page) == true
            var ids = Set((readItems ?? []).filter { $0.image == page }.map(\.id))
            ids.formUnion((sentenceItems ?? []).filter { $0.image == page }.map(\.id))
            if isReference { ids.formUnion((items ?? []).map(\.id)) }
            guard isReference || isPage || previewImages?.contains(page) == true || !ids.isEmpty else { return false }
            if let subset = area.items {
                guard !subset.isEmpty, !assigned.contains(page), subset.allSatisfy(ids.contains) else { return false }
                for key in subset where !assigned.insert(page + "#" + key).inserted { return false }
            } else {
                guard !assigned.contains(where: { $0.hasPrefix(page + "#") }), assigned.insert(page).inserted else { return false }
            }
            if isPage {
                for spot in hotspots ?? [] {
                    let mapped = area.project(spot)
                    guard (0...1).contains(mapped.x), (0...1).contains(mapped.y) else { return false }
                }
            }
        }
        return true
    }

    // These four printed tests ask the child to supply the word from a picture.
    // The other spelling tasks provide an English pronunciation as the cue.
    var isSpellingTest: Bool {
        type == "wordSpell" && ["u01-l10-c4", "u06-l10-ext2-spell", "u09-l10-ext-write", "u09-l12-c7"].contains(id)
    }

    // Older imports still tell the child to press Play before every question.
    var guideText: String {
        guard type == "officialActivity" || type == "rolePlayMission" else { return lilyGuideZh }
        return lilyGuideZh
            .replacingOccurrences(of: "逐题点播放只听当前这一题的原声", with: "听一听")
            .replacingOccurrences(of: "点播放听当前这一句原版台词", with: "听这句台词")
            .replacingOccurrences(of: "点录音听", with: "听")
            .replacingOccurrences(of: "选六个词开始，点「听原声」。", with: "选六个词，开始宾果。")
    }

    /// Whether this officialActivity uses stepped single-question segmentation.
    var usesSteppedActivityItems: Bool {
        guard type == "officialActivity" else { return false }
        let mode = activityMode ?? "chooseNumber"
        guard mode != "matchPairs" && mode != "multiPick" else { return false }
        return !(items?.isEmpty ?? true)
    }

    /// Preserve saved option indexes and image bindings. Some listening banks were written
    /// in exactly the order the answers are spoken, even after alphabetic sorting.
    func presentationOrder(for item: PowerUpActivityItem) -> [Int] {
        let order = item.optionOrder
        guard let items, items.count >= 3, items.count <= order.count,
              items.allSatisfy({ $0.options == item.options }) else { return order }
        let answers = items.map(\.correctIndex)
        guard answers == Array(order.prefix(items.count)) || answers == Array(order.reversed().prefix(items.count)) else {
            return order
        }
        // Interleave the second half and the first. The bank stays still as the child moves through the questions.
        let middle = order.count / 2
        return order.indices.map { i in i.isMultiple(of: 2) ? order[middle + i / 2] : order[i / 2] }
    }

    /// Deterministic right-column order for matchPairs with no fixed points when count > 1 (PUC-025).
    var derangedPairs: [PowerUpMatchPair] {
        guard let pairs, pairs.count > 1 else { return pairs ?? [] }
        let shift = 1 + Int(PlayfulPalette.fnv1a(id) % UInt64(pairs.count - 1))
        return Array(pairs[shift...]) + Array(pairs[..<shift])
    }
}

struct PowerUpLesson: Codable, Identifiable, Equatable {
    var id: String
    var order: Int
    var kind: String
    var badge: String
    var title: String
    var titleZh: String
    var pbPage: Int
    var abPage: Int
    var outcomeZh: String
    var lilyOpeningZh: String
    var cards: [PowerUpCard]

    // PUC-041: normalize old local exports before building menus, restoring
    // bookmarks or computing completion. Some lessons reused the retired prompt.
    mutating func removeLegacySelfEvaluation() {
        guard cards.contains(where: { $0.activityMode == "selfEval" }) else { return }
        let replaceOpening = cards.contains { $0.activityMode == "selfEval" && $0.lilyGuideZh == lilyOpeningZh }
        cards.removeAll { $0.activityMode == "selfEval" }
        if let first = cards.first, replaceOpening || lilyOpeningZh.contains("自评") {
            lilyOpeningZh = first.guideText
        }
    }

    func menuTitle(in unit: Int, level: Int = 0) -> String {
        let name = level > 0 ? "L\(level) · U\(unit)" : (unit == 0 ? "Hello" : "Unit \(unit)")
        return "\(name) · 第\(order)课 · \(titleZh)"
    }
}

struct PowerUpUnit: Codable, Identifiable, Equatable {
    var id: String
    var courseID: String
    var unitNumber: Int
    var title: String
    var titleZh: String
    var literacyStage: String
    var outcomesZh: [String]
    var keyPatterns: [String]
    var phonicsFocus: String
    var crossCurricularTopic: String
    var vocabulary: [PowerUpFlashcard]
    var lessons: [PowerUpLesson]
    var homeBookletPages: [String]
    var craftPdf: String?
    var craftPreviewImage: String?

    /// Managed directory for this unit; assigned on load, never serialized.
    var directory: URL? = nil

    enum CodingKeys: String, CodingKey {
        case id, courseID, unitNumber, title, titleZh, literacyStage
        case outcomesZh, keyPatterns, phonicsFocus, crossCurricularTopic
        case vocabulary, lessons, homeBookletPages, craftPdf, craftPreviewImage
    }

    func assetURL(for relativePath: String?) -> URL? {
        guard let directory, let rel = relativePath, !rel.isEmpty,
              !rel.hasPrefix("/"), !rel.contains("..") else { return nil }
        let url = directory.appendingPathComponent(rel)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func flashcard(id: String) -> PowerUpFlashcard? {
        vocabulary.first { $0.id == id }
    }

    // A performance may link the whole story as an optional reference. It also
    // appears on the illustrated pages as a sequence of individual panel clips.
    func isStoryRecording(_ file: String) -> Bool {
        lessons.contains { lesson in
            lesson.cards.contains { card in
                guard card.type == "pageExplore", let tracks = card.audioTracks else { return false }
                return tracks.filter {
                    $0.file == file && $0.audioStart != nil && $0.audioEnd != nil
                }.count > 1
            }
        }
    }

    private static func isValidAudioSlice(start: Double?, end: Double?) -> Bool {
        guard let start, let end else { return start == nil && end == nil }
        return start.isFinite && end.isFinite && start >= 0 && end > start
    }

    /// Validates that audio slices have sane bounds and every interactive card has valid non-empty items (PUC-001).
    var validatesCurriculumAssets: Bool {
        for fc in vocabulary {
            if fc.word.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
            if !Self.isValidAudioSlice(start: fc.audioStart, end: fc.audioEnd) { return false }
        }
        guard !lessons.isEmpty else { return false }
        for lesson in lessons {
            guard !lesson.cards.isEmpty else { return false }
            for card in lesson.cards {
                guard card.validPageRegions else { return false }
                if let tracks = card.audioTracks {
                    for t in tracks where !Self.isValidAudioSlice(start: t.audioStart, end: t.audioEnd) {
                        return false
                    }
                }
                if let hotspots = card.hotspots {
                    for h in hotspots where !Self.isValidAudioSlice(start: h.audioStart, end: h.audioEnd) {
                        return false
                    }
                }
                if let words = card.wordChoices {
                    guard card.type == "rolePlayMission", ["bingo", "reviewWords"].contains(card.activityMode ?? ""),
                          (6...12).contains(words.count), Set(words).count == words.count,
                          !words.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return false }
                }
                if let turns = card.replyTurns {
                    guard card.type == "rolePlayMission", !turns.isEmpty, card.wordChoices == nil else { return false }
                    var previousEnd = 0.0
                    for turn in turns {
                        guard !turn.questionEn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                              !turn.sampleEn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                              turn.sampleEn != turn.questionEn,
                              Self.isValidAudioSlice(start: turn.audioStart, end: turn.audioEnd),
                              (turn.audioStart == nil) == (card.missionAudio == nil),
                              (turn.audioStart ?? 0) >= previousEnd else { return false }
                        previousEnd = turn.audioEnd ?? 0
                    }
                }
                switch card.type {
                case "studyPage":
                    guard let parts = card.studyParts, !parts.isEmpty, card.pageImages?.count == 1,
                          Set(parts.map(\.id)).count == parts.count else { return false }
                    let tracks = card.audioTracks ?? []
                    for part in parts {
                        if let cue = part.listeningCueEn {
                            guard !cue.isEmpty, part.trackIDs.count == 1, part.questionsEn == nil else { return false }
                        }
                        if let prompts = part.questionsEn {
                            guard card.isExamSheet, prompts.count == 2,
                                  prompts.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
                            else { return false }
                        }
                    }
                    guard Set(parts.flatMap(\.trackIDs)) == Set(tracks.map(\.id)),
                          parts.allSatisfy({ $0.top >= 0 && $0.bottom <= 100 && $0.top < $0.bottom &&
                              !$0.actionZh.isEmpty && (!$0.autoplay || !$0.trackIDs.isEmpty) }) else { return false }
                case "pageExplore":
                    guard let pages = card.pageImages, !pages.isEmpty,
                          pages.allSatisfy({ !$0.isEmpty }) else { return false }
                    for hotspot in card.hotspots ?? [] {
                        guard (0...1).contains(hotspot.x), (0...1).contains(hotspot.y),
                              !hotspot.effectiveSpokenEn.isEmpty else { return false }
                    }
                case "readAloud":
                    guard let items = card.readItems, !items.isEmpty else { return false }
                    for item in items {
                        if item.sentenceEn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
                        if !Self.isValidAudioSlice(start: item.audioStart, end: item.audioEnd) { return false }
                    }
                case "wordSpell":
                    guard let items = card.spellItems, !items.isEmpty else { return false }
                    for item in items {
                        if item.word.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
                        if !Self.isValidAudioSlice(start: item.audioStart, end: item.audioEnd) { return false }
                    }
                case "sentenceBuild":
                    guard let items = card.sentenceItems, !items.isEmpty else { return false }
                    for item in items {
                        if item.words.count < 2 || item.sentenceEn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
                        if !Self.isValidAudioSlice(start: item.audioStart, end: item.audioEnd) { return false }
                    }
                case "officialActivity":
                    let mode = card.activityMode ?? "chooseNumber"
                    if mode == "matchPairs" {
                        guard let pairs = card.pairs, !pairs.isEmpty else { return false }
                        if let side = card.pictureOnlySide {
                            guard ["left", "right"].contains(side), pairs.allSatisfy({
                                (side == "left" ? $0.leftImage : $0.rightImage)?.isEmpty == false
                            }) else { return false }
                        }
                    } else if mode == "multiPick" {
                        if (card.items ?? []).isEmpty || (card.multiPickTargetIDs ?? []).isEmpty { return false }
                    } else {
                        guard let items = card.items, !items.isEmpty else { return false }
                        for item in items {
                            if let review = item.reviewEn {
                                guard !review.isEmpty, item.promptEn.isEmpty, !item.promptZh.isEmpty else { return false }
                            }
                            if card.usesSpokenChoices {
                                guard !item.promptEn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                      let pictures = item.optionImages, pictures.allSatisfy({ !$0.isEmpty }),
                                      pictures.count == 4, Set(pictures).count == pictures.count else { return false }
                            }
                            guard item.options.indices.contains(item.correctIndex), item.options.count > 1,
                                  item.options.allSatisfy({ !$0.isEmpty && ($0 == "✓" || !$0.contains("✓")) }),
                                  item.optionImages == nil || item.optionImages?.count == item.options.count,
                                  item.audioStart == nil || card.activityAudio != nil else { return false }
                            if !Self.isValidAudioSlice(start: item.audioStart, end: item.audioEnd) { return false }
                        }
                    }
                default:
                    break
                }
            }
        }
        return true
    }
}

// MARK: - Course card layout (PUC-022)

// MARK: - Classroom presentation (keeps the original lesson and step indices)

struct PowerUpCourseOutline {
    struct Section: Identifiable {
        let title: String
        let indices: Range<Int>
        var id: Int { indices.lowerBound }
    }

    // Only group adjacent entries. Two equal topics separated by another task
    // must never move next to one another in the course menu.
    private static func sections(_ titles: [String]) -> [Section] {
        var result: [Section] = []
        var start = 0
        while start < titles.count {
            let end = titles[(start + 1)...].firstIndex { $0 != titles[start] } ?? titles.count
            result.append(Section(title: titles[start], indices: start..<end))
            start = end
        }
        return result
    }

    static func lessons(in unit: PowerUpUnit) -> [Section] {
        sections(unit.lessons.map { lesson in
            if unit.courseID != "powerup-0" && lesson.pbPage >= 120 { return "附录" }
            if lesson.kind.hasPrefix("stageReview") || lesson.titleZh.hasPrefix("阶段复习") {
                return "阶段复习"
            }
            return "单元课程"
        })
    }

    static func steps(in lesson: PowerUpLesson) -> [Section] {
        sections(lesson.cards.map { card in
            if card.missionPage != nil && card.printablePdf == "docs/home.pdf" { return "家庭活动" }
            if card.type == "studyPage" {
                if card.printablePdf == "docs/test.pdf" { return "单元测验" }
                if card.printablePdf == "docs/review.pdf" { return "阶段测验" }
                if card.titleEn.hasPrefix("Worksheet") { return "加练" }
            }
            return "课内活动"
        })
    }

    static func examPages(_ index: Int, in lesson: PowerUpLesson) -> Range<Int>? {
        guard lesson.cards.indices.contains(index), lesson.cards[index].isExamSheet else { return nil }
        return steps(in: lesson).first { $0.indices.contains(index) }?.indices
    }

    static func stepTitle(_ index: Int, in lesson: PowerUpLesson, detailed: Bool = false) -> String {
        guard lesson.cards.indices.contains(index) else { return "" }
        let card = lesson.cards[index]
        if card.missionPage != nil { return card.titleZh }
        if card.type == "studyPage", let file = card.printablePdf,
           ["docs/test.pdf", "docs/review.pdf"].contains(file) || card.titleEn.hasPrefix("Worksheet") {
            let pages = lesson.cards.indices.filter {
                lesson.cards[$0].type == "studyPage" && lesson.cards[$0].printablePdf == file
            }
            let title = file == "docs/test.pdf" ? "单元测验" : (file == "docs/review.pdf" ? "阶段测验" : card.titleZh)
            if pages.count > 1, let page = pages.firstIndex(of: index) {
                return detailed ? "\(title) · \(page + 1)/\(pages.count) 页" : "\(title) \(page + 1)/\(pages.count)页"
            }
            return title
        }
        var label = card.isFillInExercise ? "选词填空" : card.stepLabelZh
        let repeated = lesson.cards.indices.filter {
            let other = lesson.cards[$0]
            return other.type == card.type && other.titleZh == card.titleZh && other.stepLabelZh == card.stepLabelZh
        }
        if repeated.count > 1, let part = repeated.firstIndex(of: index) {
            label += " \(part + 1)/\(repeated.count)"
            if detailed, let words = card.readItems, let first = words.first, let last = words.last, first.isWord && last.isWord {
                return label + " · " + first.sentenceEn + (words.count > 1 ? " → " + last.sentenceEn : "")
            }
        }
        if !detailed || card.titleZh == label || card.titleZh.hasPrefix(label + " ·") {
            return detailed ? card.titleZh : label
        }
        return label + " · " + card.titleZh
    }

    static func recentUnit(in units: [PowerUpUnitSummary], progress: (PowerUpUnitSummary) -> PowerUpProgress) -> String? {
        units.map(progress).filter { $0.lastLessonID != nil }.max { $0.updatedAt < $1.updatedAt }?.unitID
    }
}

extension PowerUpCard {
    var isExamSheet: Bool {
        type == "studyPage" && (printablePdf == "docs/test.pdf" || printablePdf == "docs/review.pdf")
    }

    var isFillInExercise: Bool {
        guard type == "officialActivity", activityMode == "chooseNumber", referenceImage == nil,
              activityAudio == nil, activityAudio2 == nil, let items, !items.isEmpty else { return false }
        return items.allSatisfy { $0.promptEn.contains("____") && $0.options.count == 2 && $0.optionImages == nil && $0.image == nil }
    }
}

struct PowerUpPageReference: Identifiable, Equatable {
    let title: String
    let image: String
    var focus: PowerUpPageRegion? = nil
    var id: String { image }

    // Only point to real source pages in this unit. Supplement sheets can
    // share a lesson number but are not the textbook's previous page.
    static func sources(in unit: PowerUpUnit, lessonIndex: Int, card: PowerUpCard) -> [Self] {
        guard unit.lessons.indices.contains(lessonIndex), card.type == "studyPage",
              let image = card.pageImages?.first else { return [] }
        let lesson = unit.lessons[lessonIndex]
        // A printed exercise can refer back to a chart in the same test.
        // Resolve a page number within this contiguous paper, never a path
        // supplied by the exercise or a page in another book/answer key.
        if card.isExamSheet {
            guard let page = card.examSourcePage, page > 0,
                  let index = lesson.cards.firstIndex(of: card),
                  let pages = PowerUpCourseOutline.examPages(index, in: lesson),
                  page <= index - pages.lowerBound else { return [] }
            let prefix = card.printablePdf == "docs/test.pdf" ? "test" : "review"
            let other = lesson.cards[pages.lowerBound + page - 1]
            let original = "pages/\(prefix)-\(page).jpg"
            guard image == "pages/\(prefix)-\(index - pages.lowerBound + 1).jpg",
                  other.printablePdf == card.printablePdf, other.pageImages == [original],
                  other.reviewText == nil else { return [] }
            return [Self(title: "本卷第\(page)页", image: original)]
        }
        func page(_ lesson: PowerUpLesson, workbook: Bool) -> Self? {
            let number = workbook ? lesson.abPage : lesson.pbPage
            guard number > 0 else { return nil }
            let name = String(format: workbook ? "pages/ab-%03d.jpg" : "pages/pb-%03d.jpg", number)
            guard lesson.cards.contains(where: { $0.type == "studyPage" && $0.pageImages == [name] }) else { return nil }
            return Self(title: (workbook ? "练习册 " : "课本 ") + String(number), image: name)
        }
        let workbook = image.hasPrefix("pages/ab-")
        guard image == page(lesson, workbook: workbook)?.image else { return [] }
        var result = [Self]()
        if workbook, let currentBook = page(lesson, workbook: false) { result.append(currentBook) }
        if lessonIndex > 0 {
            let previous = unit.lessons[lessonIndex-1]
            let adjacent = workbook ? lesson.abPage == previous.abPage + 1 : lesson.pbPage == previous.pbPage + 1
            if adjacent, let prior = page(previous, workbook: workbook) {
                // The second review page frequently refers to a diary, letter or story on the first.
                if lesson.titleZh.hasPrefix("阶段复习") && previous.titleZh.hasPrefix("阶段复习") {
                    var source = prior
                    // In books 3 and 4 the text for the second review page
                    // is in the last activity on the preceding workbook page.
                    if workbook, ["powerup-3", "powerup-4"].contains(unit.courseID),
                       let task = previous.cards.first(where: { $0.pageImages == [prior.image] })?.studyParts?.last,
                       task.top > 0 {
                        source.focus = PowerUpPageRegion(image: prior.image, top: task.top, bottom: task.bottom)
                    }
                    result.insert(source, at: 0)
                } else {
                    result.append(prior)
                }
            }
        }
        return result
    }
}

struct PowerUpShelfGrid {
    let rows: Int
    let gap: CGFloat
    let padding: CGFloat
    let rowHeight: CGFloat

    init(height: CGFloat, units: Int) {
        rows = max(1, (units + 1) / 2)
        gap = height < 630 ? 9 : 13
        padding = height < 630 ? 14 : 20
        let room = height - padding * 2 - CGFloat(rows - 1) * gap
        rowHeight = min(165, max(88, floor(room / CGFloat(rows))))
    }
}

// A practice round is local to its card. Changing the selection is independent of lesson credit.
struct PowerUpWordRound {
    static let goal = 6
    private(set) var chosen: Set<String> = []
    private(set) var marked: Set<String> = []
    private(set) var started = false
    private(set) var remaining: [String] = []
    private(set) var retry = false
    var finished: Bool { marked.count == Self.goal }
    var current: String? { finished ? nil : remaining.last }

    mutating func select(_ word: String) {
        guard !started else { return }
        if chosen.remove(word) == nil && chosen.count < Self.goal { chosen.insert(word) }
    }

    mutating func start(words: [String]) {
        guard !started, chosen.count == Self.goal, chosen.isSubset(of: words) else { return }
        remaining = words.shuffled()
        started = true
    }

    mutating func answer(_ yes: Bool) {
        guard let current else { return }
        retry = chosen.contains(current) != yes
        guard !retry else { return }
        if yes { marked.insert(current) }
        remaining.removeLast()
    }

    mutating func markHeard(_ word: String) {
        guard started, chosen.contains(word) else { return }
        if marked.remove(word) == nil { marked.insert(word) }
    }
}

struct PowerUpStageLayout {
    static let referenceGap: CGFloat = 18
    let size: CGSize
    init(size: CGSize) { self.size = size }
    var compact: Bool { size.height < 590 || size.width < 840 }
    var textExerciseWidth: CGFloat { min(790, max(1, size.width)) }
    var inset: CGFloat { compact ? 12 : 18 }
    var gap: CGFloat { compact ? 8 : 14 }
    var videoHeight: CGFloat { max(1, min(610, (size.width - 2 * inset) * 9 / 16, size.height - 2 * inset - 3 * gap - 126)) }
    var referenceWidth: CGFloat { floor(min(650, size.width * (compact ? 0.45 : 0.51), size.height * 0.81)) }
    var matchingPictureSide: CGFloat {
        // The exercise panel and its question each have padding on both sides.
        let innerWidth = size.width - referenceWidth - Self.referenceGap - 4 * inset
        return floor(max(82, min(300, innerWidth * 0.49, size.height * 0.40)))
    }
    var readingWidth: CGFloat { floor(min(560, max(328, size.width * 0.46))) }
    var pictureTile: CGFloat { floor(max(1, min((size.width * 0.53 - 12) / 2, (size.height - 12) / 2))) }

    // In a short window, keep the list of phrases next to the page and reserve room for recording.
    var promptSize: CGFloat { compact ? 25 : 32 }
}

struct PowerUpSpellingLayout {
    let imageSide: CGFloat
    let letterSide: CGFloat
    let gap: CGFloat
    static let inset: CGFloat = 18
    static let imagePadding: CGFloat = 10
    static let columnGap: CGFloat = 22

    init(stage: CGSize, letters: Int, hasImage: Bool) {
        let n = CGFloat(max(1, letters))
        gap = letters > 7 ? 5 : 8
        let inner = stage.width - Self.inset * 2
        let usable = inner - (hasImage ? Self.columnGap + 2 * Self.imagePadding : 0)
        let preferred = min(390, stage.height * 0.64)
        // Reserve space for the controls as well as the letter row on short words.
        imageSide = hasImage ? min(preferred, max(160, usable - max(338, n * 40 + (n - 1) * gap))) : 0
        letterSide = max(1, min(64, floor((usable - imageSide - (n - 1) * gap) / n)))
    }
}

struct PowerUpFlowRows {
    struct Row {
        var indices: Range<Int>
        var width: CGFloat = 0
        var height: CGFloat = 0
    }
    let rows: [Row]
    let size: CGSize

    init(sizes: [CGSize], width: CGFloat?, gap: CGFloat, balanced: Bool = false) {
        var lines: [Row] = []
        var row = Row(indices: 0..<0)
        // For numbered tabs, use equally sized rows instead of a lone final
        // number. Word tiles and narrative text keep their natural wrapping.
        var columns = sizes.count
        if balanced, let width, width.isFinite, let widest = sizes.map(\.width).max(), widest + gap > 0 {
            let fit = Int(max(1, min(CGFloat(sizes.count), (width + gap) / (widest + gap))))
            let rows = (sizes.count + fit - 1) / fit
            columns = (sizes.count + rows - 1) / rows
        }
        for (index, item) in sizes.enumerated() {
            if !row.indices.isEmpty && (row.indices.count == columns || row.width + gap + item.width > (width ?? .infinity)) {
                lines.append(row)
                row = Row(indices: index..<index)
            }
            row.width += (row.indices.isEmpty ? 0 : gap) + item.width
            row.height = max(row.height, item.height)
            row.indices = row.indices.lowerBound..<(index + 1)
        }
        if !row.indices.isEmpty { lines.append(row) }
        rows = lines
        let naturalWidth = lines.map(\.width).max() ?? 0
        let height = lines.reduce(CGFloat(0)) { $0 + $1.height } + CGFloat(max(0, lines.count - 1)) * gap
        size = CGSize(width: width?.isFinite == true ? (width ?? naturalWidth) : naturalWidth, height: height)
    }
}

// MARK: - Interactive Tile Models

struct PowerUpLetterTile: Identifiable, Equatable {
    let id: Int
    let letter: Character
    var used: Bool
}

struct PowerUpWordTile: Identifiable, Equatable {
    let id: Int
    let word: String
    var used: Bool
}

// MARK: - WebVTT Subtitle Parser

struct PowerUpSubtitleCue: Equatable, Identifiable {
    var id: String { "\(start)-\(end)" }
    var start: Double
    var end: Double
    var text: String
}

enum PowerUpVTTParser {
    static func parse(_ content: String) -> [PowerUpSubtitleCue] {
        let normalized = content.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let blocks = normalized.components(separatedBy: "\n\n")
        var cues: [PowerUpSubtitleCue] = []
        for block in blocks {
            let lines = block.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard let arrowIdx = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let timing = lines[arrowIdx].components(separatedBy: "-->")
            guard timing.count == 2,
                  let start = parseTimestamp(timing[0]),
                  let end = parseTimestamp(timing[1]) else { continue }
            let rawText = lines[(arrowIdx + 1)...].joined(separator: " ")
            let cleaned = stripMarkup(rawText).trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty {
                cues.append(PowerUpSubtitleCue(start: start, end: end, text: cleaned))
            }
        }
        return cues.sorted { $0.start < $1.start }
    }

    static func activeText(at seconds: Double, in cues: [PowerUpSubtitleCue]) -> String {
        cues.first(where: { seconds >= $0.start && seconds <= $0.end })?.text ?? ""
    }

    private static func parseTimestamp(_ raw: String) -> Double? {
        let token = raw.trimmingCharacters(in: .whitespaces).components(separatedBy: .whitespaces).first ?? ""
        let parts = token.components(separatedBy: ":")
        guard parts.count == 2 || parts.count == 3 else { return nil }
        let secStr = parts.last!.replacingOccurrences(of: ",", with: ".")
        guard let sec = Double(secStr) else { return nil }
        if parts.count == 2, let min = Double(parts[0]) { return min * 60 + sec }
        if parts.count == 3, let hr = Double(parts[0]), let min = Double(parts[1]) { return hr * 3600 + min * 60 + sec }
        return nil
    }

    private static func stripMarkup(_ raw: String) -> String {
        raw.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "  +", with: " ", options: .regularExpression)
    }
}

// MARK: - Local Progress Persistence

struct PowerUpProgress: Codable, Equatable {
    var unitID: String
    var courseID: String
    var lastLessonID: String? = nil
    var lastCardIndex: Int = 0
    var lastCardID: String? = nil
    var completedCardIDs: [String] = []
    var completedLessonIDs: [String] = []
    var foundHotspotIDs: [String] = []
    var activityAnswers: [String: Int] = [:]     // itemID -> selected correct option index
    var multiPickDoneIDs: [String] = []          // cardID
    var matchedPairDoneIDs: [String] = []        // cardID
    var spokenWordIDs: [String] = []             // flashcardID, hotspotID, or promptID
    var readSentenceIDs: [String] = []           // readItemID
    var spelledWordIDs: [String] = []            // spellItemID
    var builtSentenceIDs: [String] = []          // sentenceItemID
    var selfEvalChoices: [String: Int] = [:]     // Legacy only. Preserve old choices on save.
    var updatedAt: String = ISO8601DateFormatter().string(from: Date())

    var progressKey: String { "\(courseID):\(unitID)" }

    init(unitID: String, courseID: String) {
        self.unitID = unitID
        self.courseID = courseID
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        unitID = try c.decode(String.self, forKey: .unitID)
        courseID = try c.decode(String.self, forKey: .courseID)
        lastLessonID = try c.decodeIfPresent(String.self, forKey: .lastLessonID)
        lastCardIndex = try c.decodeIfPresent(Int.self, forKey: .lastCardIndex) ?? 0
        lastCardID = try c.decodeIfPresent(String.self, forKey: .lastCardID)
        completedCardIDs = try c.decodeIfPresent([String].self, forKey: .completedCardIDs) ?? []
        completedLessonIDs = try c.decodeIfPresent([String].self, forKey: .completedLessonIDs) ?? []
        foundHotspotIDs = try c.decodeIfPresent([String].self, forKey: .foundHotspotIDs) ?? []
        activityAnswers = try c.decodeIfPresent([String: Int].self, forKey: .activityAnswers) ?? [:]
        multiPickDoneIDs = try c.decodeIfPresent([String].self, forKey: .multiPickDoneIDs) ?? []
        matchedPairDoneIDs = try c.decodeIfPresent([String].self, forKey: .matchedPairDoneIDs) ?? []
        spokenWordIDs = try c.decodeIfPresent([String].self, forKey: .spokenWordIDs) ?? []
        readSentenceIDs = try c.decodeIfPresent([String].self, forKey: .readSentenceIDs) ?? []
        spelledWordIDs = try c.decodeIfPresent([String].self, forKey: .spelledWordIDs) ?? []
        builtSentenceIDs = try c.decodeIfPresent([String].self, forKey: .builtSentenceIDs) ?? []
        selfEvalChoices = try c.decodeIfPresent([String: Int].self, forKey: .selfEvalChoices) ?? [:]
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt) ?? ISO8601DateFormatter().string(from: Date())
    }
}

// MARK: - Cloud Conversation & Realtime Context

struct PowerUpCourseContext: Equatable {
    var courseTitle: String
    var unitNumber: Int
    var unitTitle: String
    var lessonOrder: Int
    var lessonTitle: String
    var cardTitle: String
    var literacyStage: String
    var targetWords: [String]
    var keyPatterns: [String]
    var scriptExcerpt: String

    var promptReference: String {
        let words = targetWords.isEmpty ? "" : "\n本单元核心词汇（纯英）：\(targetWords.joined(separator: ", "))"
        let patterns = keyPatterns.isEmpty ? "" : "\n本单元核心句型：\(keyPatterns.joined(separator: " / "))"
        let script = scriptExcerpt.isEmpty ? "" : "\n当前课节练习参考：\(scriptExcerpt)"
        let unitLabel = "Unit \(unitNumber)"
        let courseKind = (courseTitle.contains("0") || courseTitle.lowercased().contains("starter")) ? "剑桥启蒙英语课" : "剑桥英语课"
        return """

        <powerup_course_context>
        孩子当前正在小小故事屋上\(courseKind)：《\(courseTitle)》\(unitLabel)「\(unitTitle)」第 \(lessonOrder) 课（\(lessonTitle) · \(cardTitle)）。\(words)\(patterns)\(script)
        请用温柔自然的中文引导孩子听说、跟读、拼单词与说整句；英文词句简短清晰、贴合本课内容。
        </powerup_course_context>
        """
    }
}

// MARK: - Audio Playback Protocol & Native Sliced Player

@MainActor protocol PowerUpAudioPlaying: AnyObject {
    var isPlaying: Bool { get }
    var currentFile: String? { get }
    func play(url: URL, fileID: String, start: Double?, end: Double?, rate: Float, onFinish: @escaping @MainActor (Bool) -> Void)
    func playData(_ data: Data, onFinish: @escaping @MainActor (Bool) -> Void)
    func stop()
}

@MainActor final class NativePowerUpAudioPlayer: NSObject, PowerUpAudioPlaying, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?
    private var playbackToken = UUID()
    private var completion: (@MainActor (Bool) -> Void)?
    private var segmentStopTask: Task<Void, Never>?
    private(set) var currentFile: String?
    var isPlaying: Bool { player?.isPlaying == true }

    func play(url: URL, fileID: String, start: Double?, end: Double?, rate: Float, onFinish: @escaping @MainActor (Bool) -> Void) {
        stop()
        let token = UUID()
        playbackToken = token
        currentFile = fileID
        completion = onFinish
        do {
            let p = try AVAudioPlayer(contentsOf: url)
            p.delegate = self
            p.enableRate = true
            let appliedRate = max(0.65, min(1.25, rate))
            p.rate = appliedRate
            p.prepareToPlay()
            let startTime = start.map { max(0, min(p.duration, $0)) } ?? 0
            if startTime > 0 {
                p.currentTime = startTime
            }
            player = p
            if !p.play() {
                finish(token: token, completed: false)
                return
            }
            if let e = end, e > startTime + 0.05, e < p.duration - 0.05 {
                let wallDuration = (e - startTime) / Double(appliedRate)
                let nanos = UInt64(max(0.05, wallDuration) * 1_000_000_000)
                segmentStopTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: nanos)
                    guard !Task.isCancelled, let self, self.playbackToken == token else { return }
                    self.player?.stop()
                    self.finish(token: token, completed: true)
                }
            }
        } catch {
            finish(token: token, completed: false)
        }
    }

    func playData(_ data: Data, onFinish: @escaping @MainActor (Bool) -> Void) {
        stop()
        let token = UUID()
        playbackToken = token
        currentFile = "__recording_replay__"
        completion = onFinish
        do {
            let p = try AVAudioPlayer(data: data)
            p.delegate = self
            p.prepareToPlay()
            player = p
            if !p.play() {
                finish(token: token, completed: false)
            }
        } catch {
            finish(token: token, completed: false)
        }
    }

    func stop() {
        playbackToken = UUID()
        segmentStopTask?.cancel()
        segmentStopTask = nil
        player?.delegate = nil
        player?.stop()
        player = nil
        currentFile = nil
        let pending = completion
        completion = nil
        pending?(false)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.player === player else { return }
            self.finish(token: self.playbackToken, completed: flag)
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor [weak self] in
            guard let self, self.player === player else { return }
            self.finish(token: self.playbackToken, completed: false)
        }
    }

    private func finish(token: UUID, completed: Bool) {
        guard token == playbackToken else { return }
        segmentStopTask?.cancel()
        segmentStopTask = nil
        player?.delegate = nil
        player = nil
        currentFile = nil
        let cb = completion
        completion = nil
        cb?(completed)
    }
}

// MARK: - Offline British English Word/Sentence Speaker (PUC-014)

@MainActor protocol PowerUpEnglishSpeaking: AnyObject {
    var isSpeaking: Bool { get }
    func speak(_ text: String, slow: Bool, onFinish: @escaping @MainActor () -> Void)
    func stop()
}

@MainActor final class NativePowerUpEnglishSpeaker: NSObject, PowerUpEnglishSpeaking, AVSpeechSynthesizerDelegate {
    private let synth = AVSpeechSynthesizer()
    private var activeUtteranceID: ObjectIdentifier?
    private var completion: (@MainActor () -> Void)?
    private(set) var isSpeaking = false

    override init() {
        super.init()
        synth.delegate = self
    }

    func speak(_ text: String, slow: Bool, onFinish: @escaping @MainActor () -> Void) {
        stop()
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, let voice = PowerUpEnglishVoice.preferred() else {
            onFinish()
            return
        }
        completion = onFinish
        isSpeaking = true

        let utt = AVSpeechUtterance(string: cleaned)
        utt.voice = voice
        utt.rate = AVSpeechUtteranceDefaultSpeechRate * 0.90 * (slow ? 0.8 : 1)
        utt.pitchMultiplier = 1
        utt.volume = 0.95
        activeUtteranceID = ObjectIdentifier(utt)
        synth.speak(utt)
    }

    func stop() {
        activeUtteranceID = nil
        if synth.isSpeaking {
            synth.stopSpeaking(at: .immediate)
        }
        isSpeaking = false
        let cb = completion
        completion = nil
        cb?()
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let finishedID = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.finish(utteranceID: finishedID)
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let cancelledID = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.finish(utteranceID: cancelledID)
        }
    }

    func handleSynthesizerCallback(utteranceID: ObjectIdentifier) {
        finish(utteranceID: utteranceID)
    }

    private func finish(utteranceID: ObjectIdentifier) {
        guard activeUtteranceID == utteranceID else { return }
        activeUtteranceID = nil
        isSpeaking = false
        let cb = completion
        completion = nil
        cb?()
    }
}

// MARK: - Course Library Loader

enum PowerUpIntent: Equatable {
    case openCourseShelf
    case openUnit(Int)
}

enum PowerUpLibrary {
    static var defaultDirectory: URL {
        let managed = AppResources.supportDirectory.appendingPathComponent("courses", isDirectory: true)
        return preferredDirectory(managed: managed, resources: Bundle.main.resourceURL)
    }

    // Resolve once for the entire course so unit files and media never cross editions.
    static func preferredDirectory(managed: URL, resources: URL?) -> URL {
        guard let packaged = resources?.appendingPathComponent("Courses", isDirectory: true),
              (0...4).contains(where: { FileManager.default.fileExists(atPath: packaged.appendingPathComponent("powerup-\($0)/course.json").path) })
        else { return managed }
        return packaged
    }

    static func loadCourse(courseID: String = "powerup-0", from root: URL = defaultDirectory) -> PowerUpCourseManifest? {
        guard (0...4).contains(where: { courseID == "powerup-\($0)" }) else { return nil }
        let manifestURL = root.appendingPathComponent(courseID).appendingPathComponent("course.json")
        guard let data = try? Data(contentsOf: manifestURL),
              let manifest = try? JSONDecoder().decode(PowerUpCourseManifest.self, from: data),
              manifest.courseID == courseID else {
            return nil
        }
        return manifest
    }

    static func loadUnit(summary: PowerUpUnitSummary, courseID: String = "powerup-0", from root: URL = defaultDirectory) -> PowerUpUnit? {
        guard summary.available, let folder = summary.folder, !folder.contains("..") else { return nil }
        let unitDir = root.appendingPathComponent(courseID).appendingPathComponent(folder, isDirectory: true)
        let jsonURL = unitDir.appendingPathComponent("unit.json")
        guard let data = try? Data(contentsOf: jsonURL),
              var unit = try? JSONDecoder().decode(PowerUpUnit.self, from: data) else {
            return nil
        }
        guard unit.courseID == courseID else { return nil }
        let level = Int(courseID.split(separator: "-").last ?? "") ?? 0
        let number = unit.unitNumber
        for i in unit.lessons.indices {
            unit.lessons[i].removeLegacySelfEvaluation()
            unit.lessons[i].cards = unit.lessons[i].cards.flatMap {
                $0.speakingSteps(level: level, unit: number)
            }
            guard !unit.lessons[i].cards.isEmpty else { return nil }
        }
        unit.directory = unitDir
        return unit
    }

    static func coverImageURL(for summary: PowerUpUnitSummary, courseID: String = "powerup-0", from root: URL = defaultDirectory) -> URL? {
        guard let rel = summary.coverImage, !rel.isEmpty, !rel.contains("..") else { return nil }
        let url = root.appendingPathComponent(courseID).appendingPathComponent(rel)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private static func hasCourseCue(_ lower: String) -> Bool {
        lower.contains("power up") || lower.contains("powerup")
            || lower.contains("英语课") || lower.contains("上英语") || lower.contains("剑桥英语")
            || lower.contains("friends and family") || lower.contains("hello unit")
    }

    private static func parseChineseOrArabicNumber(_ raw: String) -> Int? {
        if let n = Int(raw) { return n }
        let digits = Array("零一二三四五六七八九")
        if raw.count == 1, let c = raw.first {
            if c == "十" { return 10 }
            return digits.firstIndex(of: c)
        }
        if raw.contains("十") {
            let parts = raw.split(separator: "十", omittingEmptySubsequences: false)
            guard parts.count == 2 else { return nil }
            let tens: Int
            if parts[0].isEmpty { tens = 1 }
            else if parts[0].count == 1, let c = parts[0].first, let idx = digits.firstIndex(of: c) { tens = idx }
            else { return nil }
            let ones: Int
            if parts[1].isEmpty { ones = 0 }
            else if parts[1].count == 1, let c = parts[1].first, let idx = digits.firstIndex(of: c) { ones = idx }
            else { return nil }
            return tens * 10 + ones
        }
        return nil
    }

    static func requestedLevel(_ text: String) -> Int? {
        let lower = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return nil }
        let compact = lower.filter { !$0.isWhitespace }
        if compact.contains("powerupstarter") || compact.contains("powerup启蒙")
            || compact.contains("启蒙英语") || compact.contains("启蒙册") {
            return 0
        }
        // Extract only the level token attached to "powerup" or "册", never a preceding unit number.
        let patterns: [(String, Bool)] = [
            (#"powerup(?:level)?([0-9]+|[零一二三四五六七八九十]+)"#, false),
            (#"第?([0-9]+|[零一二三四五六七八九十]+)册"#, true),
        ]
        for (pattern, needsCue) in patterns {
            if needsCue && !hasCourseCue(lower) { continue }
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let ns = compact as NSString
            if let match = regex.firstMatch(in: compact, range: NSRange(location: 0, length: ns.length)),
               match.numberOfRanges > 1 {
                let token = ns.substring(with: match.range(at: 1))
                if let n = parseChineseOrArabicNumber(token) { return n }
            }
        }
        return nil
    }

    static func matchIntent(for text: String, manifest: PowerUpCourseManifest?) -> PowerUpIntent? {
        let lower = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return nil }
        guard hasCourseCue(lower) else { return nil }
        let compact = lower.filter { !$0.isWhitespace }
        let names = ["零", "一", "二", "三", "四", "五", "六", "七", "八", "九"]
        let units = manifest?.availableUnits ?? []
        // An explicit number takes priority over greetings and title words.
        if let match = compact.range(of: #"unit[0-9]+|第[0-9零一二三四五六七八九十]+单元"#, options: .regularExpression) {
            let token = String(compact[match])
            for unit in units {
                let n = unit.unitNumber
                if token == "unit\(n)" || token == "第\(n)单元" ||
                    (names.indices.contains(n) && token == "第\(names[n])单元") {
                    return .openUnit(n)
                }
            }
            return .openCourseShelf
        }
        if let unit = units.first(where: { !$0.title.isEmpty && lower.contains($0.title.lowercased()) }) {
            return .openUnit(unit.unitNumber)
        }
        if lower.contains("预备单元"), units.contains(where: { $0.unitNumber == 0 }) {
            return .openUnit(0)
        }
        return .openCourseShelf
    }
}

// MARK: - Interactive Course Engine

@MainActor final class PowerUpCourseEngine: ObservableObject {
    @Published private(set) var manifest: PowerUpCourseManifest?
    @Published private(set) var availableLevels: [Int] = []
    var selectedLevel: Int { manifest?.level ?? 0 }
    var selectedCourseID: String { manifest?.courseID ?? "powerup-0" }
    @Published var shelfPresented = false
    @Published private(set) var activeUnit: PowerUpUnit?
    @Published var activeLessonIndex = 0
    @Published var activeCardIndex = 0
    @Published var activeSubItemIndex = 0
    @Published private(set) var progressByUnit: [String: PowerUpProgress] = [:]

    // Playback state
    @Published private(set) var playingAudioID: String?
    @Published private(set) var speakingEnglishID: String?
    @Published var slowSpeed = false
    @Published var quietMode = false {
        didSet {
            guard quietMode && !oldValue else { return }
            stopLilyGuide()
            if playingAudioID != nil || speakingEnglishID != nil { stopAudio() }
        }
    }
    @Published var showSubtitles = true
    @Published private(set) var videoPlayer: AVPlayer?
    @Published private(set) var videoIsPlaying = false
    @Published private(set) var activeSubtitle = ""
    @Published private(set) var subtitleCues: [PowerUpSubtitleCue] = []

    // Lily guidance & local recording / replay state
    @Published private(set) var lilySpeaking = false
    @Published private(set) var recording = false
    @Published private(set) var evaluatingSpeech = false
    @Published var recordingLevel: Double = 0
    @Published private(set) var recordedAudioData: Data?
    @Published private(set) var playingMyRecording = false
    @Published private(set) var speechResult: ReadAloudResult?
    @Published var activeFlashcardIndex = 0
    @Published var activeHotspot: PowerUpHotspot? = nil

    // Interactive activity state
    @Published var statusBanner = ""
    @Published var selectedLeftPairID: String?
    @Published var matchedPairIDs: Set<String> = []
    @Published var multiPickSelected: Set<String> = []
    @Published var multiPickFeedback = ""
    @Published var activityWrongItemID: String?
    @Published private(set) var retryingItemID: String?

    // Active word spelling state
    @Published private(set) var spellLetterBank: [PowerUpLetterTile] = []
    @Published private(set) var spellTypedLetters: [PowerUpLetterTile] = []
    @Published private(set) var spellSolved = false
    @Published private(set) var spellWrongLetter: Character? = nil
    @Published private(set) var spellUsedClue = false
    @Published private(set) var spellClueText = ""

    // Active sentence building state
    @Published private(set) var sentenceWordBank: [PowerUpWordTile] = []
    @Published private(set) var sentencePlacedWords: [PowerUpWordTile] = []
    @Published private(set) var sentenceSlotChecks: [Bool] = []
    @Published private(set) var sentenceSolved = false
    @Published var sentenceKeyboardMode = false
    @Published var sentenceTypedInput = ""
    @Published private(set) var sentenceUsedClue = false
    @Published private(set) var sentenceClueText = ""

    let store: LocalStore
    let coursesRoot: URL
    private var guidance: PowerUpGuidance
    private var playingGuideClip = false
    var useTeacherClips: () -> Bool = { false }
    private let audio: PowerUpAudioPlaying
    private let englishSpeaker: PowerUpEnglishSpeaking
    private let recognizer: EnglishReadAloudRecognizing
    private var videoTimeObserver: Any?
    private var videoRateObserver: NSKeyValueObservation?
    private var videoEndObserver: NSObjectProtocol?
    private var mediaToken = UUID()
    private var replayToken = UUID()
    private var speechToken = UUID()
    private var recordWork: Task<Void, Never>?

    // Host hooks wired by AppModel
    var speakLily: ((String) -> Void)?
    var stopLilySpeech: (() -> Void)?
    var startLocalRecording: ((@escaping (Data) -> Void) async throws -> Void)?
    var finishLocalRecording: (() -> Void)?
    var cancelLocalRecording: (() -> Void)?
    var isInCloudCall: (() -> Bool)?
    var onContextChanged: ((PowerUpCourseContext?) -> Void)?
    var onSendToCloudChat: ((String) -> Void)?
    var onEnterCourseSpace: (() -> Void)?

    var isOpen: Bool { activeUnit != nil }
    var isInCourseSpace: Bool { shelfPresented || activeUnit != nil }

    func isPlayingOrSpeaking(_ id: String) -> Bool {
        playingAudioID == id || speakingEnglishID == id
    }

    var activeLesson: PowerUpLesson? {
        guard let unit = activeUnit, unit.lessons.indices.contains(activeLessonIndex) else { return nil }
        return unit.lessons[activeLessonIndex]
    }

    var activeCard: PowerUpCard? {
        guard let lesson = activeLesson, lesson.cards.indices.contains(activeCardIndex) else { return nil }
        return lesson.cards[activeCardIndex]
    }

    var nextMissionStepTitle: String? {
        guard let page = activeCard?.missionPage, page.index == 0, let lesson = activeLesson,
              lesson.cards.indices.contains(activeCardIndex + 1) else { return nil }
        let next = lesson.cards[activeCardIndex + 1]
        return next.missionPage?.sourceID == page.sourceID ? next.titleZh : nil
    }

    var atUnitEnd: Bool {
        guard let unit = activeUnit, let lesson = activeLesson else { return false }
        return activeLessonIndex == unit.lessons.count - 1 && activeCardIndex == lesson.cards.count - 1
    }

    var currentSubItemCount: Int {
        guard let card = activeCard else { return 0 }
        switch card.type {
        case "studyPage":
            return card.studyParts?.count ?? 0
        case "officialActivity":
            return card.usesSteppedActivityItems ? (card.items?.count ?? 0) : 0
        case "readAloud":
            return card.readItems?.count ?? 0
        case "wordSpell":
            return card.spellItems?.count ?? 0
        case "sentenceBuild":
            return card.sentenceItems?.count ?? 0
        case "rolePlayMission":
            return card.oralCount
        default:
            return 0
        }
    }

    var activeStudyPart: PowerUpStudyPart? {
        guard let parts = activeCard?.studyParts, parts.indices.contains(activeSubItemIndex) else { return nil }
        return parts[activeSubItemIndex]
    }

    var currentInstruction: String { activeStudyPart?.actionZh ?? activeCard?.guideText ?? "" }

    var studyRecordID: String? { activeStudyPart.map { "response:" + $0.id } }

    var activeActivityItem: PowerUpActivityItem? {
        guard let card = activeCard, card.usesSteppedActivityItems, let items = card.items, !items.isEmpty else { return nil }
        return items[min(max(0, activeSubItemIndex), items.count - 1)]
    }

    // Only these two picture sets count objects. Other numeric choices can mean picture numbers.
    var activeCountingAnswer: String? {
        guard let card = activeCard, card.activityMode == "pictureMatch", card.activityAudio == nil,
              let item = activeActivityItem, item.options.indices.contains(item.correctIndex) else { return nil }
        let noun: String
        switch card.id {
        case "hello-cats": noun = "cat"
        case "hello-dots": noun = "dot"
        default: return nil
        }
        let words = ["One", "Two", "Three", "Four", "Five", "Six"]
        guard let count = Int(item.options[item.correctIndex]), (1...words.count).contains(count) else { return nil }
        return "\(words[count - 1]) \(noun)\(count == 1 ? "" : "s")."
    }

    var activeReadItem: PowerUpReadItem? {
        guard let items = activeCard?.readItems, !items.isEmpty else { return nil }
        return items[min(max(0, activeSubItemIndex), items.count - 1)]
    }

    var activeMissionPrompt: (id: String, text: String, reply: PowerUpReplyTurn?)? {
        activeCard?.oralPrompt(at: activeSubItemIndex)
    }

    func toggleReplyAudio(sample: Bool = false) {
        guard !recording, let prompt = activeMissionPrompt, let turn = prompt.reply else { return }
        if sample {
            togglePromptEnglish(turn.sampleEn, id: prompt.id)
        } else {
            playExactEnglish(text: turn.questionEn, audioFile: activeCard?.missionAudio,
                             start: turn.audioStart, end: turn.audioEnd, playbackID: "question:\(prompt.id)")
        }
    }

    var activeFlashcard: PowerUpFlashcard? {
        guard let unit = activeUnit, let ids = activeCard?.cardIDs else { return nil }
        let cards = ids.compactMap { unit.flashcard(id: $0) }
        guard !cards.isEmpty else { return nil }
        return cards[min(max(0, activeFlashcardIndex), cards.count - 1)]
    }

    var activeSpellItem: PowerUpSpellItem? {
        guard let items = activeCard?.spellItems, !items.isEmpty else { return nil }
        return items[min(max(0, activeSubItemIndex), items.count - 1)]
    }

    var activeSentenceItem: PowerUpSentenceItem? {
        guard let items = activeCard?.sentenceItems, !items.isEmpty else { return nil }
        return items[min(max(0, activeSubItemIndex), items.count - 1)]
    }

    var sidebarBadge: String {
        guard let manifest else { return "未导入" }
        let ready = manifest.availableUnits.count
        if let unit = activeUnit {
            if selectedLevel > 0 { return "L\(selectedLevel) · U\(unit.unitNumber)" }
            return unit.unitNumber == 0 ? "Hello" : "U\(unit.unitNumber)"
        }
        if availableLevels.count > 1 { return "\(availableLevels.count) 册" }
        return ready > 0 ? "\(ready) 单元" : "未导入"
    }

    init(
        store: LocalStore,
        coursesRoot: URL = PowerUpLibrary.defaultDirectory,
        audio: PowerUpAudioPlaying? = nil,
        englishRecognizer: EnglishReadAloudRecognizing? = nil,
        englishSpeaker: PowerUpEnglishSpeaking? = nil
    ) {
        self.store = store
        self.coursesRoot = coursesRoot
        self.guidance = PowerUpGuidance(root: coursesRoot)
        self.audio = audio ?? NativePowerUpAudioPlayer()
        self.recognizer = englishRecognizer ?? AppleOfflineEnglishRecognizer()
        self.englishSpeaker = englishSpeaker ?? NativePowerUpEnglishSpeaker()
        reloadProgress()
        reloadLibrary()
    }

    func reloadLibrary() {
        let courses = (0...4).compactMap { PowerUpLibrary.loadCourse(courseID: "powerup-\($0)", from: coursesRoot) }
            .filter { !$0.availableUnits.isEmpty }
        availableLevels = courses.map(\.level)
        let last = progressByUnit.values.max(by: { $0.updatedAt < $1.updatedAt })?.courseID
        manifest = courses.first { $0.courseID == (manifest?.courseID ?? last) } ?? courses.first
        guidance = PowerUpGuidance(root: coursesRoot, courseID: selectedCourseID)
    }

    @discardableResult
    func selectLevel(_ level: Int) -> Bool {
        guard (0...4).contains(level), let next = PowerUpLibrary.loadCourse(courseID: "powerup-\(level)", from: coursesRoot),
              !next.availableUnits.isEmpty else { return false }
        returnToShelf()
        manifest = next
        guidance = PowerUpGuidance(root: coursesRoot, courseID: next.courseID)
        return true
    }

    @discardableResult
    func openRequest(_ text: String) -> Bool {
        let requested = PowerUpLibrary.requestedLevel(text)
        let target = requested.map { PowerUpLibrary.loadCourse(courseID: "powerup-\($0)", from: coursesRoot) } ?? manifest
        guard let intent = PowerUpLibrary.matchIntent(for: text, manifest: target) else { return false }
        if let requested, !selectLevel(requested) { openShelf(); return true }
        if case .openUnit(let number) = intent, openUnit(number: number) { return true }
        // When no level or explicit unit number was given, allow matching a unit title from another imported level.
        let compact = text.lowercased().filter { !$0.isWhitespace }
        let hasExplicitUnitNumber = compact.range(of: #"unit[0-9]+|第[0-9零一二三四五六七八九十]+单元"#, options: .regularExpression) != nil
        if requested == nil, !hasExplicitUnitNumber {
            for level in availableLevels where level != selectedLevel {
                if let candidate = PowerUpLibrary.loadCourse(courseID: "powerup-\(level)", from: coursesRoot),
                   case .openUnit(let number) = PowerUpLibrary.matchIntent(for: text, manifest: candidate),
                   selectLevel(level), openUnit(number: number) {
                    return true
                }
            }
        }
        openShelf()
        return true
    }

    func reloadProgress() {
        let saved = (try? store.courseProgress()) ?? []
        progressByUnit = Dictionary(saved.map { ($0.progressKey, $0) }, uniquingKeysWith: { $1 })
    }

    // MARK: - Navigation

    func openShelf() {
        onEnterCourseSpace?()
        stopAllMedia()
        reloadProgress()
        reloadLibrary()
        activeUnit = nil
        shelfPresented = true
        onContextChanged?(nil)
    }

    func closeShelf() {
        stopAllMedia()
        shelfPresented = false
        activeUnit = nil
        onContextChanged?(nil)
    }

    func exitCourseSpace() {
        guard isInCourseSpace else { return }
        stopAllMedia()
        shelfPresented = false
        activeUnit = nil
        onContextChanged?(nil)
    }

    func returnToShelf() {
        stopAllMedia()
        activeUnit = nil
        shelfPresented = true
        onContextChanged?(nil)
    }

    @discardableResult
    func openUnit(_ summary: PowerUpUnitSummary) -> Bool {
        guard manifest?.availableUnits.contains(summary) == true,
              let unit = PowerUpLibrary.loadUnit(summary: summary, courseID: selectedCourseID, from: coursesRoot) else { return false }
        onEnterCourseSpace?()
        stopAllMedia()
        activeUnit = unit
        shelfPresented = true
        let prog = progress(for: unit)
        if let lastID = prog.lastLessonID, let idx = unit.lessons.firstIndex(where: { $0.id == lastID }) {
            activeLessonIndex = idx
            let cards = unit.lessons[idx].cards
            // The original import used consecutive <lesson>-c1, -c2, … IDs.
            // Only reconstruct this key for bookmarks predating stable card IDs.
            let oldIndex = min(max(0, prog.lastCardIndex), max(0, cards.count - 1))
            let key = prog.lastCardID ?? "\(lastID)-c\(oldIndex + 1)"
            activeCardIndex = cards.firstIndex { $0.id == key } ?? oldIndex
        } else {
            activeLessonIndex = 0
            activeCardIndex = 0
        }
        prepareCurrentCard(autoGuide: !quietMode)
        return true
    }

    @discardableResult
    func openUnit(number: Int) -> Bool {
        if manifest == nil { reloadLibrary() }
        guard let summary = manifest?.units.first(where: { $0.unitNumber == number && $0.available }) else { return false }
        return openUnit(summary)
    }

    func selectLesson(_ index: Int) {
        guard let unit = activeUnit, unit.lessons.indices.contains(index) else { return }
        stopAllMedia()
        activeLessonIndex = index
        activeCardIndex = 0
        saveBookmark()
        prepareCurrentCard(autoGuide: !quietMode)
    }

    func selectCard(_ index: Int) {
        guard let lesson = activeLesson, lesson.cards.indices.contains(index) else { return }
        stopAllMedia()
        activeCardIndex = index
        saveBookmark()
        prepareCurrentCard(autoGuide: !quietMode)
    }

    func selectSubItem(_ index: Int) {
        let count = currentSubItemCount
        guard count > 0, let card = activeCard else { return }
        let clamped = min(max(0, index), count - 1)
        if clamped == activeSubItemIndex {
            // A named word tab is also a replay control. Number tabs only navigate.
            if card.type == "readAloud", !recording, !evaluatingSpeech, !quietMode,
               let item = activeReadItem, !isPlayingOrSpeaking("read:\(item.id)") {
                toggleActiveReadAudio()
            }
            return
        }
        stopLilyGuide()
        stopAudio()
        stopMyRecordingReplay()
        cancelSpeakingPractice()
        recordedAudioData = nil
        speechResult = nil
        activityWrongItemID = nil
        retryingItemID = nil
        statusBanner = ""
        activeSubItemIndex = clamped
        if card.type == "studyPage" { activeHotspot = nil }
        if card.type == "studyPage" || card.type == "officialActivity" { publishContext() }
        prepareActiveSubItemState()
        playOnEntry(card, enteringCard: false)
    }

    func nextSubItem() {
        let count = currentSubItemCount
        guard count > 0 else { return }
        if activeSubItemIndex + 1 < count {
            selectSubItem(activeSubItemIndex + 1)
        } else {
            nextCardOrLesson()
        }
    }

    func previousSubItem() {
        guard activeSubItemIndex > 0 else { return }
        selectSubItem(activeSubItemIndex - 1)
    }

    func nextCardOrLesson() {
        guard let unit = activeUnit, let lesson = activeLesson else { return }
        markCurrentCardVisited()
        if activeCardIndex + 1 < lesson.cards.count {
            selectCard(activeCardIndex + 1)
        } else {
            if activeLessonIndex + 1 < unit.lessons.count {
                selectLesson(activeLessonIndex + 1)
            } else {
                let finished = unit.lessons.filter { isLessonCompleted($0.id) }.count
                let complete = finished == unit.lessons.count
                statusBanner = complete
                    ? "本单元全部 \(finished) 课都看过啦！可以再练练喜欢的题。"
                    : "已看过 \(finished) / \(unit.lessons.count) 课。点顶部课名可以继续学习。"
                if !quietMode { speakLilyGuide(complete ? "太棒啦，这个单元的课都看过啦！" : "到最后一页啦，可以选一课接着学。") }
            }
        }
    }

    func previousCardOrLesson() {
        guard let unit = activeUnit else { return }
        if activeCardIndex > 0 {
            selectCard(activeCardIndex - 1)
        } else if activeLessonIndex > 0 {
            let prevLesson = activeLessonIndex - 1
            let lastCard = max(0, unit.lessons[prevLesson].cards.count - 1)
            stopAllMedia()
            activeLessonIndex = prevLesson
            activeCardIndex = lastCard
            saveBookmark()
            prepareCurrentCard(autoGuide: false)
        }
    }

    // MARK: - Media & Lifecycle

    private func prepareCurrentCard(autoGuide: Bool) {
        resetPerCardTransientState()
        guard let unit = activeUnit, let lesson = activeLesson, let card = activeCard else { return }
        if card.type == "videoPlayer", let videoURL = unit.assetURL(for: card.videoFile) {
            let player = AVPlayer(url: videoURL)
            videoPlayer = player
            if let vttURL = unit.assetURL(for: card.vttFile),
               let raw = try? String(contentsOf: vttURL, encoding: .utf8) {
                subtitleCues = PowerUpVTTParser.parse(raw)
            }
            let interval = CMTime(seconds: 0.12, preferredTimescale: 600)
            videoTimeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self, weak player] time in
                Task { @MainActor [weak self, weak player] in
                    guard let self, let player, self.videoPlayer === player else { return }
                    let secs = CMTimeGetSeconds(time)
                    if secs.isFinite {
                        self.activeSubtitle = PowerUpVTTParser.activeText(at: secs, in: self.subtitleCues)
                    }
                    self.videoIsPlaying = self.videoPlayer?.rate ?? 0 > 0.01
                }
            }
            videoEndObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: player.currentItem,
                queue: .main
            ) { [weak self, weak player] _ in
                Task { @MainActor [weak self, weak player] in
                    guard let self, let player, self.videoPlayer === player else { return }
                    self.videoIsPlaying = false
                    self.markCurrentCardVisited()
                }
            }
            videoRateObserver = player.observe(\.rate, options: [.new]) { [weak self] observed, _ in
                Task { @MainActor [weak self] in
                    guard let self, self.videoPlayer === observed else { return }
                    // A queued play may already have been followed by pause or a new recording.
                    let rate = observed.rate
                    if rate > 0.01 {
                        if self.isInCloudCall?() == true {
                            observed.pause()
                            self.videoIsPlaying = false
                            return
                        }
                        self.stopAudio()
                        self.stopLilyGuide()
                        self.stopMyRecordingReplay()
                        self.videoIsPlaying = true
                        if self.slowSpeed && abs(rate - 0.8) > 0.05 {
                            observed.rate = 0.8
                        }
                    } else {
                        self.videoIsPlaying = false
                    }
                }
            }
        }
        let prog = progress(for: unit)
        if card.activityMode == "matchPairs", prog.matchedPairDoneIDs.contains(card.id) {
            matchedPairIDs = Set((card.pairs ?? []).map(\.id))
        }
        if card.activityMode == "multiPick", prog.multiPickDoneIDs.contains(card.id) {
            multiPickSelected = Set(card.multiPickTargetIDs ?? [])
        }
        prepareActiveSubItemState()
        publishContext()
        if !playOnEntry(card, enteringCard: true), autoGuide {
            let opening = activeCardIndex == 0 && activeStudyPart == nil
            speakLilyGuide(opening ? lesson.lilyOpeningZh : currentInstruction, opening: opening)
        }
    }

    // Navigation has already stopped the previous item. Pick just one cue and use
    // its regular playback ID so the same button can stop and replay it.
    @discardableResult
    private func playOnEntry(_ card: PowerUpCard, enteringCard: Bool) -> Bool {
        guard !quietMode, isInCloudCall?() != true else { return false }
        switch card.type {
        case "studyPage":
            guard let part = activeStudyPart, part.autoplay, let id = part.trackIDs.first,
                  let track = card.audioTracks?.first(where: { $0.id == id }) else { return false }
            toggleAudioTrack(track)
        case "readAloud":
            toggleActiveReadAudio()
        case "flashcardSpeak":
            guard let word = activeFlashcard else { return false }
            toggleFlashcardAudio(word)
        case "wordSpell" where !card.isSpellingTest:
            toggleActiveSpellAudio()
        case "officialActivity":
            if card.usesSpokenChoices || activeCountingAnswer != nil {
                toggleActiveActivityItemAudio()
                return true
            }
            guard activeUnit?.assetURL(for: card.activityAudio) != nil else { return false }
            if let item = activeActivityItem {
                // An unsliced file shared by several questions could give away later items.
                guard currentSubItemCount == 1 || (item.audioStart != nil && item.audioEnd != nil) else { return false }
                toggleActiveActivityItemAudio()
            } else {
                guard card.activityMode == "matchPairs" || card.activityMode == "multiPick" else { return false }
                toggleFullActivityAudio()
            }
        case "rolePlayMission":
            if activeMissionPrompt?.reply != nil {
                toggleReplyAudio()
                return true
            }
            if enteringCard {
                guard card.wordChoices == nil else { return false }
                if let file = card.missionAudio, let unit = activeUnit,
                   unit.assetURL(for: file) != nil, !unit.isStoryRecording(file) {
                    toggleAudio(relativePath: file)
                    return true
                }
            }
            guard let prompt = activeMissionPrompt else { return false }
            togglePromptEnglish(prompt.text, id: prompt.id)
        default:
            return false
        }
        return true
    }

    func playWordRound(_ round: PowerUpWordRound) {
        guard !quietMode, isInCloudCall?() != true, !recording, round.started, !round.retry,
              let current = round.current, let card = activeCard, card.wordChoices != nil else { return }
        if card.activityMode == "bingo", let file = card.missionAudio {
            toggleAudio(relativePath: file)
        } else if card.activityMode == "reviewWords" {
            togglePromptEnglish(current, id: "draw-\(current)")
        }
    }

    private func prepareActiveSubItemState() {
        spellLetterBank = []
        spellTypedLetters = []
        spellSolved = false
        spellWrongLetter = nil
        spellUsedClue = false
        spellClueText = ""

        sentenceWordBank = []
        sentencePlacedWords = []
        sentenceSlotChecks = []
        sentenceSolved = false
        sentenceTypedInput = ""
        sentenceUsedClue = false
        sentenceClueText = ""

        if let spell = activeSpellItem {
            setupWordSpell(for: spell)
        } else if let sent = activeSentenceItem {
            setupSentenceBuild(for: sent)
        }
    }

    private func resetPerCardTransientState() {
        teardownVideo()
        stopAudio()
        stopMyRecordingReplay()
        cancelSpeakingPractice()
        recordedAudioData = nil
        speechResult = nil
        activeFlashcardIndex = 0
        activeSubItemIndex = 0
        activeHotspot = nil
        statusBanner = ""
        selectedLeftPairID = nil
        matchedPairIDs = []
        multiPickSelected = []
        multiPickFeedback = ""
        activityWrongItemID = nil
        retryingItemID = nil
        sentenceKeyboardMode = false
    }

    func stopAllMedia() {
        teardownVideo()
        stopAudio()
        stopMyRecordingReplay()
        cancelSpeakingPractice()
        recordedAudioData = nil
        speechResult = nil
        stopLilyGuide()
    }

    func pauseForCallActivity() {
        videoPlayer?.pause()
        videoIsPlaying = false
        stopAudio()
        stopMyRecordingReplay()
        cancelSpeakingPractice()
        stopLilyGuide()
    }

    private func teardownVideo() {
        if let obs = videoTimeObserver, let player = videoPlayer {
            player.removeTimeObserver(obs)
        }
        videoTimeObserver = nil
        videoRateObserver?.invalidate()
        videoRateObserver = nil
        if let endObs = videoEndObserver {
            NotificationCenter.default.removeObserver(endObs)
        }
        videoEndObserver = nil
        videoPlayer?.pause()
        videoPlayer = nil
        videoIsPlaying = false
        activeSubtitle = ""
        subtitleCues = []
    }

    func toggleVideoPlayPause() {
        guard let player = videoPlayer, isInCloudCall?() != true else { return }
        if player.rate > 0.01 {
            player.pause()
            videoIsPlaying = false
        } else {
            stopAudio()
            stopLilyGuide()
            stopMyRecordingReplay()
            if let dur = player.currentItem?.duration, dur.isNumeric,
               CMTimeGetSeconds(player.currentTime()) >= CMTimeGetSeconds(dur) - 0.15 {
                player.seek(to: .zero)
            }
            player.playImmediately(atRate: slowSpeed ? 0.8 : 1.0)
            videoIsPlaying = true
        }
    }

    func restartVideo() {
        guard let player = videoPlayer, isInCloudCall?() != true else { return }
        stopAudio()
        stopLilyGuide()
        stopMyRecordingReplay()
        player.seek(to: .zero)
        player.playImmediately(atRate: slowSpeed ? 0.8 : 1.0)
        videoIsPlaying = true
    }

    func toggleSpeed() {
        slowSpeed.toggle()
        if let player = videoPlayer, player.rate > 0.01 {
            player.rate = slowSpeed ? 0.8 : 1.0
        }
    }

    /// Plays full audio track (or toggles off if currently playing).
    func toggleAudio(relativePath: String) {
        toggleAudioSegment(relativePath: relativePath, start: nil, end: nil, playbackID: relativePath)
    }

    /// Plays a trimmed PowerUpAudioTrack (skipping environmental/music preambles via audioStart/audioEnd).
    func toggleAudioTrack(_ track: PowerUpAudioTrack) {
        let key = "track:\(track.id)"
        toggleAudioSegment(relativePath: track.file, start: track.audioStart, end: track.audioEnd, playbackID: key)
    }

    /// Plays either a sliced segment `[start, end]` or full track, isolated by `playbackID` (PUC-004 / PUC-011).
    func toggleAudioSegment(relativePath: String, start: Double?, end: Double?, playbackID: String) {
        guard let unit = activeUnit, let url = unit.assetURL(for: relativePath) else { return }
        guard isInCloudCall?() != true else { return }
        if playingAudioID == playbackID && audio.isPlaying {
            stopAudio()
            return
        }
        videoPlayer?.pause()
        videoIsPlaying = false
        stopLilyGuide()
        stopMyRecordingReplay()
        stopAudio()
        let token = mediaToken
        playingAudioID = playbackID
        audio.play(url: url, fileID: playbackID, start: start, end: end, rate: slowSpeed ? 0.8 : 1.0) { [weak self] finished in
            guard let self, self.mediaToken == token, self.playingAudioID == playbackID else { return }
            self.playingAudioID = nil
            if finished, let card = self.activeCard, card.type == "pageExplore" || card.type == "videoPlayer" {
                self.markCurrentCardVisited()
            }
        }
    }

    /// Speaks or plays ONLY the exact English word/sentence — uses isolated official slice `[start, end]` when available,
    /// otherwise speaks ONLY `text` via crisp offline British English TTS (NEVER falling back to unrelated dialogues/songs, PUC-014).
    func playExactEnglish(text: String, audioFile: String?, start: Double?, end: Double?, playbackID: String) {
        guard isInCloudCall?() != true else { return }
        if isPlayingOrSpeaking(playbackID) {
            stopAudio()
            return
        }
        // A labelled word card has its own single-word studio recording.
        // Never extend this fallback to a full dialogue from the class CDs.
        if let file = audioFile, start == nil, end == nil, file.hasPrefix("cards/"),
           activeUnit?.assetURL(for: file) != nil {
            toggleAudioSegment(relativePath: file, start: nil, end: nil, playbackID: playbackID)
            return
        }
        if let file = audioFile, let s = start, let e = end, e > s,
           let unit = activeUnit, unit.assetURL(for: file) != nil {
            toggleAudioSegment(relativePath: file, start: s, end: e, playbackID: playbackID)
            return
        }
        speakEnglish(text, playbackID: playbackID)
    }

    private func speakEnglish(_ text: String, playbackID: String, thenGuide: String? = nil) {
        guard isInCloudCall?() != true else { return }
        videoPlayer?.pause()
        videoIsPlaying = false
        stopLilyGuide()
        stopMyRecordingReplay()
        stopAudio()
        let token = mediaToken
        speakingEnglishID = playbackID
        englishSpeaker.speak(text, slow: slowSpeed) { [weak self] in
            guard let self, self.mediaToken == token, self.speakingEnglishID == playbackID else { return }
            self.speakingEnglishID = nil
            if let thenGuide, !self.quietMode { self.speakLilyGuide(thenGuide) }
        }
    }

    func toggleActiveActivityItemAudio() {
        guard let card = activeCard, let item = activeActivityItem else { return }
        let key = "item:\(item.id)"
        let answer = activeCountingAnswer
        if card.usesSpokenChoices || answer != nil {
            var text = item.promptEn
            if let answer, isActivityItemSolved(item) { text += " \(answer)" }
            playExactEnglish(text: text, audioFile: item.wordAudio, start: nil, end: nil, playbackID: key)
            return
        }
        guard let file = card.activityAudio else { return }
        toggleAudioSegment(relativePath: file, start: item.audioStart, end: item.audioEnd, playbackID: key)
    }

    func toggleFullActivityAudio() {
        guard let file = activeCard?.activityAudio else { return }
        toggleAudio(relativePath: file)
    }

    func toggleFlashcardAudio(_ fc: PowerUpFlashcard) {
        playExactEnglish(text: fc.word, audioFile: fc.audio, start: fc.audioStart, end: fc.audioEnd, playbackID: "fc:\(fc.id)")
    }

    func toggleActiveReadAudio() {
        guard let item = activeReadItem else { return }
        playExactEnglish(text: item.sentenceEn, audioFile: item.audio, start: item.audioStart, end: item.audioEnd, playbackID: "read:\(item.id)")
    }

    func toggleActiveSpellAudio() {
        guard let item = activeSpellItem else { return }
        playExactEnglish(text: item.word, audioFile: item.audio, start: item.audioStart, end: item.audioEnd, playbackID: "spell:\(item.id)")
    }

    func toggleActiveSentenceAudio() {
        guard let item = activeSentenceItem else { return }
        playExactEnglish(text: item.sentenceEn, audioFile: item.audio, start: item.audioStart, end: item.audioEnd, playbackID: "sent:\(item.id)")
    }

    func toggleHotspotAudio(_ hotspot: PowerUpHotspot) {
        playExactEnglish(
            text: hotspot.effectiveSpokenEn,
            audioFile: hotspot.audio,
            start: hotspot.audioStart,
            end: hotspot.audioEnd,
            playbackID: "hs:\(hotspot.id)"
        )
    }

    func togglePromptEnglish(_ sentence: String, id: String) {
        playExactEnglish(text: sentence, audioFile: nil, start: nil, end: nil, playbackID: "prompt:\(id)")
    }

    func toggleStudyQuestion(_ index: Int) {
        guard !recording, !evaluatingSpeech, let part = activeStudyPart,
              let questions = part.questionsEn, questions.indices.contains(index) else { return }
        togglePromptEnglish(questions[index], id: "\(part.id)-q\(index)")
    }

    func leaveWholeStudyPage() {
        guard let part = activeStudyPart, let id = playingAudioID, id.hasPrefix("track:"),
              !part.trackIDs.contains(where: { id == "track:\($0)" }) else { return }
        stopAudio()
    }

    func stopAudio() {
        mediaToken = UUID()
        if playingGuideClip { playingGuideClip = false; lilySpeaking = false }
        audio.stop()
        playingAudioID = nil
        englishSpeaker.stop()
        speakingEnglishID = nil
    }

    func speakLilyGuide(_ text: String, opening: Bool = false) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !recording, isInCloudCall?() != true else { return }
        stopLilyGuide()
        stopAudio()
        videoPlayer?.pause()
        videoIsPlaying = false
        stopMyRecordingReplay()
        lilySpeaking = true
        let cue = guidance.cue(for: text, lesson: activeLesson, card: activeCard, opening: opening)
        if let cue, useTeacherClips() {
            let token = mediaToken
            playingGuideClip = true
            audio.play(url: cue.url, fileID: "guide:" + cue.key, start: nil, end: nil, rate: 1) { [weak self] played in
                guard let self, self.mediaToken == token, self.playingGuideClip else { return }
                self.playingGuideClip = false
                if played { self.lilySpeaking = false }
                else { self.speakLily?(cue.line) }
            }
        } else {
            speakLily?(PowerUpGuidance.spoken(text, cue: cue))
        }
    }

    func stopLilyGuide() {
        if playingGuideClip { stopAudio(); return }
        if lilySpeaking {
            lilySpeaking = false
            stopLilySpeech?()
        }
    }

    func lilySpeechDidFinish() {
        if !playingGuideClip { lilySpeaking = false }
    }

    // MARK: - Interactive Page Exploration (Read-Aloud First, PUC-014)

    func tapHotspot(_ hotspot: PowerUpHotspot) {
        guard let unit = activeUnit else { return }
        stopMyRecordingReplay()
        cancelSpeakingPractice()
        recordedAudioData = nil
        speechResult = nil
        activeHotspot = hotspot
        var prog = progress(for: unit)
        if !prog.foundHotspotIDs.contains(hotspot.id) {
            prog.foundHotspotIDs.append(hotspot.id)
        }
        saveProgress(prog)
        statusBanner = "\(hotspot.effectiveSpokenEn)  ·  \(hotspot.labelZh)"
        // Always read the ENGLISH aloud immediately so the child learns to hear & say it!
        if isInCloudCall?() != true {
            playExactEnglish(
                text: hotspot.effectiveSpokenEn,
                audioFile: hotspot.audio,
                start: hotspot.audioStart,
                end: hotspot.audioEnd,
                playbackID: "hs:\(hotspot.id)"
            )
        }
        if let card = activeCard, card.type != "studyPage", let all = card.hotspots,
           all.allSatisfy({ prog.foundHotspotIDs.contains($0.id) }) {
            markCurrentCardVisited()
        }
    }

    func isHotspotFound(_ id: String) -> Bool {
        guard let unit = activeUnit else { return false }
        return progress(for: unit).foundHotspotIDs.contains(id)
    }

    // MARK: - Official Activities

    @discardableResult
    func answerActivityItem(_ item: PowerUpActivityItem, choiceIndex: Int) -> Bool {
        guard let unit = activeUnit, let card = activeCard, item == activeActivityItem,
              item.options.indices.contains(choiceIndex) else { return false }
        let correct = choiceIndex == item.correctIndex
        let countingAnswer = activeCountingAnswer
        if isActivityItemSolved(item) {
            if correct, let countingAnswer, !quietMode {
                speakEnglish("\(item.promptEn) \(countingAnswer)", playbackID: "item:\(item.id)")
            }
            return correct
        }
        var praise: String?
        if correct {
            activityWrongItemID = nil
            retryingItemID = nil
            var prog = progress(for: unit)
            let previous = prog.activityAnswers[item.id]
            prog.activityAnswers[item.id] = choiceIndex
            saveProgress(prog)
            statusBanner = item.feedbackZh
            if !item.isExample, previous != choiceIndex, let all = card.items,
               all.allSatisfy({ $0.isExample || prog.activityAnswers[$0.id] == $0.correctIndex }) {
                markCurrentCardVisited()
                praise = "太棒啦，这一组练习全部答对啦！"
            }
        } else {
            activityWrongItemID = item.id
            if card.activityAudio != nil || card.usesSpokenChoices {
                statusBanner = "再听一遍，试一次吧！"
            } else if !card.readingPages.isEmpty {
                statusBanner = "再读一读原文，找找线索吧！"
            } else if card.referenceImage == nil && card.activityMode == "chooseNumber" {
                statusBanner = "把词放回句子里，再读一遍吧！"
            } else {
                statusBanner = "再看看图，试一次吧！"
            }
        }
        if !quietMode {
            if let answer = countingAnswer {
                // A quick correction must replace a still-playing question, not toggle it off.
                let text = correct ? "\(item.promptEn) \(answer)" : item.promptEn
                speakEnglish(text, playbackID: "item:\(item.id)", thenGuide: praise)
            } else if let praise {
                speakLilyGuide(praise)
            }
        }
        return correct
    }

    func isActivityItemSolved(_ item: PowerUpActivityItem) -> Bool {
        guard let unit = activeUnit, retryingItemID != item.id else { return false }
        return progress(for: unit).activityAnswers[item.id] == item.correctIndex
    }

    func activityScore(_ items: [PowerUpActivityItem]) -> (solved: Int, total: Int, examples: Int) {
        let independent = items.filter { !$0.isExample }
        return (independent.filter { isActivityItemSolved($0) }.count, independent.count,
                items.count - independent.count)
    }

    // A fresh attempt hides this answer only while practising. Leaving the
    // question must not erase the child's previously earned credit.
    func retryActivityItem() {
        guard let item = activeActivityItem, isActivityItemSolved(item),
              !recording, !evaluatingSpeech, let card = activeCard else { return }
        stopAllMedia()
        retryingItemID = item.id
        activityWrongItemID = nil
        statusBanner = ""
        publishContext()
        playOnEntry(card, enteringCard: false)
    }

    func toggleMultiPick(_ itemID: String) {
        if multiPickSelected.contains(itemID) { multiPickSelected.remove(itemID) }
        else { multiPickSelected.insert(itemID) }
        multiPickFeedback = ""
    }

    @discardableResult
    func submitMultiPick() -> Bool {
        guard let unit = activeUnit, let card = activeCard, let targets = card.multiPickTargetIDs else { return false }
        let expected = Set(targets)
        if multiPickSelected == expected {
            var prog = progress(for: unit)
            if !prog.multiPickDoneIDs.contains(card.id) { prog.multiPickDoneIDs.append(card.id) }
            saveProgress(prog)
            if card.id == "u01-l03-c5" {
                multiPickFeedback = "听全啦！sister、pet、mum 和 dad。"
                if !quietMode { speakLilyGuide("听全啦！姐妹、宠物、妈妈和爸爸。") }
            } else {
                multiPickFeedback = "全部找对啦，真厉害！"
                if !quietMode { speakLilyGuide("全部找对啦，真厉害！") }
            }
            markCurrentCardVisited()
            return true
        } else {
            multiPickFeedback = card.id == "u01-l03-c5"
                ? "再听一听，一共说了四个称呼。"
                : "再听一听录音或仔细看看图，看看有没有漏选或多选哦。"
            return false
        }
    }

    func tapMatchLeft(_ pairID: String) {
        guard !matchedPairIDs.contains(pairID) else { return }
        selectedLeftPairID = pairID
        statusBanner = ""
    }

    @discardableResult
    func tapMatchRight(_ pairID: String) -> Bool {
        guard let left = selectedLeftPairID, let unit = activeUnit, let card = activeCard else { return false }
        let isPhonics = card.titleZh.contains("首音")
        if left == pairID {
            matchedPairIDs.insert(pairID)
            selectedLeftPairID = nil
            statusBanner = isPhonics ? "连对啦！它们的开头声音一模一样！" : "配对成功啦！"
            if let pairs = card.pairs, pairs.allSatisfy({ matchedPairIDs.contains($0.id) }) {
                var prog = progress(for: unit)
                if !prog.matchedPairDoneIDs.contains(card.id) { prog.matchedPairDoneIDs.append(card.id) }
                saveProgress(prog)
                markCurrentCardVisited()
                if !quietMode { speakLilyGuide("太棒啦，全部连对啦！") }
            }
            return true
        } else {
            statusBanner = isPhonics ? "这两个开头声音不太一样，再听听录音试一次吧！" : "这一组还不太对，再仔细看看或听听录音吧！"
            return false
        }
    }

    // MARK: - Active Word Spelling Engine (PUC-012)

    private func setupWordSpell(for item: PowerUpSpellItem) {
        let chars = Array(item.word)
        let tiles = chars.enumerated().map { PowerUpLetterTile(id: $0.offset, letter: $0.element, used: false) }
        spellLetterBank = deterministicScramble(tiles, seed: item.id + ":" + item.word) { arr in
            String(arr.map(\.letter)) == item.word
        }
        spellTypedLetters = []
        spellSolved = false
        spellWrongLetter = nil
        spellUsedClue = false
        spellClueText = ""
    }

    @discardableResult
    func tapSpellTile(id: Int) -> Bool {
        guard let item = activeSpellItem, !spellSolved else { return false }
        guard let idx = spellLetterBank.firstIndex(where: { $0.id == id && !$0.used }) else { return false }
        let targetChars = Array(item.word)
        let slot = spellTypedLetters.count
        guard slot < targetChars.count else { return false }
        let picked = spellLetterBank[idx]
        if picked.letter == targetChars[slot] {
            spellLetterBank[idx].used = true
            spellTypedLetters.append(picked)
            spellWrongLetter = nil
            statusBanner = ""
            if spellTypedLetters.count == targetChars.count {
                markWordSpellSolved(item)
            }
            return true
        } else {
            spellWrongLetter = picked.letter
            statusBanner = "第 \(slot + 1) 个字母不是「\(picked.letter)」哦，换一个字母试试吧！"
            return false
        }
    }

    @discardableResult
    func handleSpellKey(_ character: Character) -> Bool {
        guard character.isASCII, let item = activeSpellItem, !spellSolved else { return false }
        let low = Character(String(character).lowercased())
        guard low.isLetter || (low == "-" && item.word.contains("-")) else { return false }
        let targetChars = Array(item.word)
        let slot = spellTypedLetters.count
        if slot < targetChars.count,
           let exact = spellLetterBank.first(where: { !$0.used && $0.letter == targetChars[slot] && $0.letter.lowercased() == String(low) }) {
            return tapSpellTile(id: exact.id)
        }
        if let tile = spellLetterBank.first(where: { !$0.used && $0.letter.lowercased() == String(low) }) {
            return tapSpellTile(id: tile.id)
        } else {
            spellWrongLetter = low
            let slot = spellTypedLetters.count + 1
            statusBanner = "第 \(slot) 个字母不是「\(low)」哦，看看下面的彩色字母块吧！"
            return false
        }
    }

    func backspaceSpell() {
        guard !spellSolved, let last = spellTypedLetters.popLast() else { return }
        if let idx = spellLetterBank.firstIndex(where: { $0.id == last.id }) {
            spellLetterBank[idx].used = false
        }
        spellWrongLetter = nil
    }

    func resetSpell() {
        guard let item = activeSpellItem else { return }
        setupWordSpell(for: item)
        statusBanner = ""
    }

    func requestSpellClue() {
        guard let item = activeSpellItem, !spellSolved, !spellUsedClue else { return }
        let targetChars = Array(item.word)
        let slot = min(spellTypedLetters.count, max(0, targetChars.count - 1))
        let hintLetter = targetChars[slot]
        spellUsedClue = true
        spellClueText = "小提示：第 \(slot + 1) 个字母是「\(hintLetter)」"
        statusBanner = "\(spellClueText) — \(item.hintZh)"
    }

    private func markWordSpellSolved(_ item: PowerUpSpellItem) {
        spellSolved = true
        guard let unit = activeUnit, let card = activeCard else { return }
        var prog = progress(for: unit)
        if !prog.spelledWordIDs.contains(item.id) { prog.spelledWordIDs.append(item.id) }
        saveProgress(prog)
        statusBanner = "太棒啦！单词「\(item.word)」拼写完全正确，按麦克风大声读一遍吧！"
        if let all = card.spellItems, all.allSatisfy({ prog.spelledWordIDs.contains($0.id) }) {
            markCurrentCardVisited()
        }
        if !quietMode && !isPlayingOrSpeaking("spell:\(item.id)") {
            toggleActiveSpellAudio()
        }
    }

    func isWordSpelled(_ id: String) -> Bool {
        guard let unit = activeUnit else { return false }
        return progress(for: unit).spelledWordIDs.contains(id)
    }

    // MARK: - Active Sentence Building Engine (PUC-012)

    private func setupSentenceBuild(for item: PowerUpSentenceItem) {
        let tiles = item.words.enumerated().map { PowerUpWordTile(id: $0.offset, word: $0.element, used: false) }
        let expectedLower = item.words.map { $0.lowercased() }
        sentenceWordBank = deterministicScramble(tiles, seed: item.id + ":" + item.sentenceEn) { arr in
            arr.map { $0.word.lowercased() } == expectedLower
        }
        sentencePlacedWords = []
        sentenceSlotChecks = []
        sentenceSolved = false
        sentenceTypedInput = ""
        sentenceUsedClue = false
        sentenceClueText = ""
    }

    func tapSentenceTile(id: Int) {
        guard let item = activeSentenceItem, !sentenceSolved else { return }
        guard let idx = sentenceWordBank.firstIndex(where: { $0.id == id && !$0.used }) else { return }
        sentenceWordBank[idx].used = true
        sentencePlacedWords.append(sentenceWordBank[idx])
        sentenceSlotChecks = []
        statusBanner = ""
        if sentencePlacedWords.count == item.words.count {
            _ = checkSentenceBuild()
        }
    }

    func removeSentenceWord(at slotIndex: Int) {
        guard !sentenceSolved, sentencePlacedWords.indices.contains(slotIndex) else { return }
        let removed = sentencePlacedWords.remove(at: slotIndex)
        if let idx = sentenceWordBank.firstIndex(where: { $0.id == removed.id }) {
            sentenceWordBank[idx].used = false
        }
        sentenceSlotChecks = []
    }

    func resetSentenceBuild() {
        guard let item = activeSentenceItem else { return }
        setupSentenceBuild(for: item)
        statusBanner = ""
    }

    @discardableResult
    func checkSentenceBuild() -> Bool {
        guard let item = activeSentenceItem, !sentenceSolved else { return sentenceSolved }
        let checks = item.words.enumerated().map { idx, expected in
            idx < sentencePlacedWords.count && sentencePlacedWords[idx].word == expected
        }
        sentenceSlotChecks = checks
        if checks.count == item.words.count && checks.allSatisfy({ $0 }) {
            markSentenceSolved(item)
            return true
        } else {
            statusBanner = "差一点点，点掉橙色的词块重新排一排吧！"
            return false
        }
    }

    @discardableResult
    func checkTypedSentence() -> Bool {
        guard let item = activeSentenceItem, !sentenceSolved else { return sentenceSolved }
        func normalize(_ token: String) -> String {
            token.lowercased()
                .replacingOccurrences(of: "’", with: "'")
                .trimmingCharacters(in: CharacterSet(charactersIn: ".,!?“”‘’\""))
        }
        let typedTokens = ReadAloudEvaluator.displayTokens(in: sentenceTypedInput).map(normalize).filter { !$0.isEmpty }
        let targetTokens = item.words.map(normalize).filter { !$0.isEmpty }
        let checks = targetTokens.enumerated().map { idx, expected in
            idx < typedTokens.count && typedTokens[idx] == expected
        }
        sentenceSlotChecks = checks
        if typedTokens.count == targetTokens.count && checks.allSatisfy({ $0 }) {
            markSentenceSolved(item)
            return true
        } else {
            statusBanner = "再核对一下每个词的拼写和顺序吧，你可以点小提示！"
            return false
        }
    }

    func requestSentenceClue() {
        guard let item = activeSentenceItem, !sentenceSolved, !sentenceUsedClue else { return }
        let pos: Int = {
            if sentenceKeyboardMode { return 0 }
            for i in 0..<item.words.count {
                if i >= sentencePlacedWords.count || sentencePlacedWords[i].word != item.words[i] {
                    return i
                }
            }
            return 0
        }()
        sentenceUsedClue = true
        sentenceClueText = "小提示：第 \(pos + 1) 个词是「\(item.words[pos])」"
        statusBanner = "\(sentenceClueText)（\(item.hintZh)）"
    }

    private func markSentenceSolved(_ item: PowerUpSentenceItem) {
        sentenceSolved = true
        guard let unit = activeUnit, let card = activeCard else { return }
        var prog = progress(for: unit)
        if !prog.builtSentenceIDs.contains(item.id) { prog.builtSentenceIDs.append(item.id) }
        saveProgress(prog)
        statusBanner = "太厉害啦！整句「\(item.sentenceEn)」完全正确，按麦克风大声读出来吧！"
        if let all = card.sentenceItems, all.allSatisfy({ prog.builtSentenceIDs.contains($0.id) }) {
            markCurrentCardVisited()
        }
        if !quietMode && !isPlayingOrSpeaking("sent:\(item.id)") {
            toggleActiveSentenceAudio()
        }
    }

    func isSentenceBuilt(_ id: String) -> Bool {
        guard let unit = activeUnit else { return false }
        return progress(for: unit).builtSentenceIDs.contains(id)
    }

    private func deterministicScramble<T>(_ items: [T], seed: String, isIdentity: ([T]) -> Bool) -> [T] {
        guard items.count > 1 else { return items }
        var state = PlayfulPalette.fnv1a(seed)
        func nextInt(_ upper: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 33) % UInt64(upper))
        }
        var copy = items
        for i in stride(from: copy.count - 1, through: 1, by: -1) {
            let j = nextInt(i + 1)
            copy.swapAt(i, j)
        }
        if isIdentity(copy) {
            let first = copy.removeFirst()
            copy.append(first)
        }
        return copy
    }

    // MARK: - Local English Speaking Practice + "听我的录音" Replay

    func toggleSpeakingRecording(expectedText: String, trackingID: String) {
        guard isInCloudCall?() != true else { return }
        if recording {
            finishLocalRecording?()
            return
        }
        stopAudio()
        videoPlayer?.pause()
        videoIsPlaying = false
        stopLilyGuide()
        stopMyRecordingReplay()
        speechResult = nil
        recordedAudioData = nil
        recordingLevel = 0
        // A personal reply can contain any name, age, preference or answer.
        // Keep the take for local replay without transcribing it or grading it against the sample.
        let freeReply = (activeMissionPrompt?.reply != nil && activeMissionPrompt?.id == trackingID)
            || studyRecordID == trackingID
        guard let startRec = startLocalRecording else {
            statusBanner = "本机录音暂不可用。"
            return
        }
        let token = UUID()
        speechToken = token
        recording = true
        statusBanner = "正在准备麦克风…"

        recordWork?.cancel()
        recordWork = Task { [weak self] in
            guard let self, !Task.isCancelled, self.speechToken == token else { return }
            do {
                try await startRec { [weak self] wav in
                    Task { @MainActor [weak self] in
                        guard let self, self.speechToken == token else { return }
                        self.handleRecordedSpeech(wav, expectedText: freeReply ? nil : expectedText, trackingID: trackingID, token: token)
                    }
                }
                guard !Task.isCancelled, self.speechToken == token else { return }
                if self.recording {
                    self.statusBanner = freeReply ? "正在听你回答，说完点停止。" : "正在听你读…说完停顿一下或点停止"
                }
            } catch {
                guard self.speechToken == token else { return }
                self.recording = false
                self.evaluatingSpeech = false
                self.statusBanner = error.localizedDescription.isEmpty ? "录音暂不可用，请再试一次。" : error.localizedDescription
            }
        }
    }

    private func handleRecordedSpeech(_ wav: Data, expectedText: String?, trackingID: String, token: UUID) {
        recording = false
        recordingLevel = 0
        guard wav.count > 44 else {
            statusBanner = "好像没有录到声音，再试一次吧。"
            return
        }
        recordedAudioData = wav
        guard let expectedText else {
            statusBanner = "回答录好了，点「听我的录音」听听自己怎么说。"
            recordSpokenPractice(trackingID)
            return
        }
        evaluatingSpeech = true
        statusBanner = "正在核对你的发音…"
        Task { [weak self] in
            guard let self else { return }
            let heard = await self.recognizer.recognizeEnglish(
                wavData: wav,
                contextualWords: ReadAloudEvaluator.displayTokens(in: expectedText)
            )
            guard self.speechToken == token else { return }
            self.evaluatingSpeech = false
            if let heard, !heard.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let evaluated = ReadAloudEvaluator.evaluate(expected: expectedText, heard: heard)
                self.speechResult = evaluated
                self.statusBanner = evaluated.feedbackZh
                if evaluated.passed { self.recordSpokenPractice(trackingID) }
            } else {
                self.statusBanner = "已录好你的发音，点「听我的录音」听一听像不像原声吧！"
                self.recordSpokenPractice(trackingID)
            }
        }
    }

    func cancelSpeakingPractice() {
        speechToken = UUID()
        recordWork?.cancel()
        recordWork = nil
        if recording {
            recording = false
            cancelLocalRecording?()
        }
        evaluatingSpeech = false
        recordingLevel = 0
    }

    func toggleMyRecordingReplay() {
        guard isInCloudCall?() != true else { return }
        if playingMyRecording {
            stopMyRecordingReplay()
            return
        }
        guard let data = recordedAudioData, data.count > 44 else { return }
        stopAudio()
        videoPlayer?.pause()
        videoIsPlaying = false
        stopLilyGuide()
        let token = UUID()
        replayToken = token
        playingMyRecording = true
        audio.playData(data) { [weak self] _ in
            guard let self, self.replayToken == token else { return }
            self.playingMyRecording = false
        }
    }

    func stopMyRecordingReplay() {
        let wasPlaying = playingMyRecording
        replayToken = UUID()
        playingMyRecording = false
        if wasPlaying {
            audio.stop()
        }
    }

    private func recordSpokenPractice(_ id: String) {
        guard let unit = activeUnit else { return }
        var prog = progress(for: unit)
        if !prog.spokenWordIDs.contains(id) { prog.spokenWordIDs.append(id) }
        if activeCard?.type == "readAloud", !prog.readSentenceIDs.contains(id) {
            prog.readSentenceIDs.append(id)
        }
        saveProgress(prog)
        if let card = activeCard {
            if card.type == "flashcardSpeak", let ids = card.cardIDs, ids.allSatisfy({ prog.spokenWordIDs.contains($0) }) {
                markCurrentCardVisited()
            } else if card.type == "readAloud", let items = card.readItems, items.allSatisfy({ prog.readSentenceIDs.contains($0.id) }) {
                markCurrentCardVisited()
            } else if card.type == "rolePlayMission" {
                if card.missionPage == nil || (0..<card.oralCount).allSatisfy({ index in
                    guard let line = card.oralPrompt(at: index) else { return false }
                    return prog.spokenWordIDs.contains(line.id)
                }) {
                    markCurrentCardVisited()
                }
            } else if let parts = card.studyParts, parts.allSatisfy({ prog.spokenWordIDs.contains("response:" + $0.id) }) {
                markCurrentCardVisited()
            }
        }
    }

    func isSpokenCompleted(_ id: String) -> Bool {
        guard let unit = activeUnit else { return false }
        return progress(for: unit).spokenWordIDs.contains(id)
    }

    func isReadSentenceCompleted(_ id: String) -> Bool {
        guard let unit = activeUnit else { return false }
        return progress(for: unit).readSentenceIDs.contains(id)
    }

    var printableURL: URL? {
        guard let unit = activeUnit, let path = activeCard?.printablePdf,
              let url = unit.assetURL(for: path), url.pathExtension.lowercased() == "pdf" else { return nil }
        return url
    }

    func openPrintable() {
        guard let url = printableURL else { return }
        NSWorkspace.shared.open(url)
    }

    func sendRolePlayToCloudLily() {
        guard let starter = activeCard?.cloudStarterZh, !starter.isEmpty else { return }
        onSendToCloudChat?(starter)
        exitCourseSpace()
    }

    // MARK: - Progress Helpers

    func progress(for unit: PowerUpUnit) -> PowerUpProgress {
        progressByUnit["\(unit.courseID):\(unit.id)"] ?? PowerUpProgress(unitID: unit.id, courseID: unit.courseID)
    }

    func progress(for summary: PowerUpUnitSummary) -> PowerUpProgress {
        progressByUnit["\(selectedCourseID):\(summary.id)"] ?? PowerUpProgress(unitID: summary.id, courseID: manifest?.courseID ?? "powerup-0")
    }

    func isLessonCompleted(_ lessonID: String) -> Bool {
        guard let unit = activeUnit else { return false }
        return progress(for: unit).completedLessonIDs.contains(lessonID)
    }

    func isCardCompleted(_ cardID: String) -> Bool {
        guard let unit = activeUnit else { return false }
        return progress(for: unit).completedCardIDs.contains(cardID)
    }

    func completedLessonCount(for summary: PowerUpUnitSummary) -> Int {
        progress(for: summary).completedLessonIDs.count
    }

    private func markCurrentCardVisited() {
        guard let unit = activeUnit, let lesson = activeLesson, let card = activeCard else { return }
        var prog = progress(for: unit)
        if !prog.completedCardIDs.contains(card.id) { prog.completedCardIDs.append(card.id) }
        if lesson.cards.allSatisfy({ prog.completedCardIDs.contains($0.id) }),
           !prog.completedLessonIDs.contains(lesson.id) {
            prog.completedLessonIDs.append(lesson.id)
        }
        saveProgress(prog)
    }

    private func saveBookmark() {
        guard let unit = activeUnit, let lesson = activeLesson else { return }
        var prog = progress(for: unit)
        prog.lastLessonID = lesson.id
        prog.lastCardIndex = activeCardIndex
        prog.lastCardID = activeCard?.id
        saveProgress(prog)
    }

    private func saveProgress(_ updated: PowerUpProgress) {
        var copy = updated
        copy.updatedAt = ISO8601DateFormatter().string(from: Date())
        progressByUnit[copy.progressKey] = copy
        try? store.saveCourseProgress(copy)
    }

    private func publishContext() {
        guard let unit = activeUnit, let lesson = activeLesson, let card = activeCard else {
            onContextChanged?(nil)
            return
        }
        let words = unit.vocabulary.filter { $0.group == "vocab1" || $0.group == "vocab2" || $0.group == "objects" || $0.group == "colours" || $0.group == "numbers" }.map(\.word)
        let lessonWords = lesson.cards.flatMap { step in
            (step.readItems ?? []).filter(\.isWord).map(\.sentenceEn) + (step.spellItems ?? []).map(\.word)
        }
        var seen = Set<String>()
        let targets = (lessonWords + words).filter { seen.insert($0.lowercased()).inserted }
        var excerpts: [String] = []
        if let part = activeStudyPart {
            excerpts.append(part.actionZh)
            excerpts.append(contentsOf: part.questionsEn ?? [])
            let partTracks = (card.audioTracks ?? []).filter { part.trackIDs.contains($0.id) }
            excerpts.append(contentsOf: partTracks.compactMap(\.scriptEn).prefix(2))
            let region = CGRect(x: 0, y: part.top / 100, width: 1, height: (part.bottom - part.top) / 100)
            let visible = (card.hotspots ?? []).filter { region.contains(CGPoint(x: $0.x, y: $0.y)) }
            excerpts.append(contentsOf: visible.map(\.effectiveSpokenEn))
        } else {
            if let item = activeActivityItem {
                excerpts.append(item.promptZh)
                // Do not include the hidden answer of a listening question.
                if !card.usesSpokenChoices { excerpts.append(item.englishPrompt(solved: isActivityItemSolved(item))) }
            }
            excerpts.append(contentsOf: (card.audioTracks ?? []).compactMap(\.scriptEn))
            excerpts.append(contentsOf: (card.hotspots ?? []).map(\.effectiveSpokenEn))
        }
        excerpts.append(contentsOf: card.speakingPromptsEn ?? [])
        if let turns = card.replyTurns {
            excerpts.append("自由回答，示范不作为标准答案。")
            excerpts.append(contentsOf: turns.map(\.questionEn))
        }
        if let reads = card.readItems {
            excerpts.append(contentsOf: reads.map(\.sentenceEn))
        }
        if let spells = card.spellItems {
            excerpts.append("Spell words: " + spells.map(\.word).joined(separator: ", "))
        }
        if let sents = card.sentenceItems {
            excerpts.append(contentsOf: sents.map(\.sentenceEn))
        }
        onContextChanged?(PowerUpCourseContext(
            courseTitle: manifest?.title ?? "Power Up 0 · Start Smart",
            unitNumber: unit.unitNumber,
            unitTitle: unit.title,
            lessonOrder: lesson.order,
            lessonTitle: lesson.title,
            cardTitle: card.titleEn,
            literacyStage: unit.literacyStage,
            targetWords: Array(targets.prefix(24)),
            keyPatterns: unit.keyPatterns,
            scriptExcerpt: excerpts.joined(separator: " | ")
        ))
    }
}
