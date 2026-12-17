import Foundation
import AVFoundation
import AppKit
import Speech

// Local-first interactive picture book engine (spec 013).
// - Original picture books stay pure English on screen and in audio.
// - Every story page defaults to prompting the child to read aloud after original audio.
// - Offline on-device English speech recognition checks which words were heard, in order.
// - Mastery drills focus on: (1) Read Aloud, (2) Word Spelling, (3) Sentence Building.
// - Works completely offline; cloud Lily enhances open conversation when connected.

struct PictureBookVocab: Codable, Identifiable, Equatable {
    var id: String { word.lowercased() }
    var word: String
    var zh: String
    var page: Int?
}

struct PictureBookPage: Codable, Identifiable, Equatable {
    var id: Int { index }
    var index: Int
    var bookPage: Int
    var role: String // "cover" | "story"
    var image: String
    var text: String
    var audioStart: Double?
    var audioEnd: Double?
    var visualCue: String
    var lilyGuide: String
    var autoGuide: Bool
    var cloudHint: String
    var illustrationBottom: Double? = nil
    var illustrationLeft: Double? = nil
    var illustrationTop: Double? = nil
    var illustrationRight: Double? = nil

    var hasAudioSlice: Bool {
        guard let start = audioStart, let end = audioEnd else { return false }
        return start.isFinite && end.isFinite && start >= 0 && end > start
    }

    var isPureEnglishDisplayText: Bool {
        !text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value) || (0x3400...0x4DBF).contains(scalar.value)
        }
    }
}

struct PictureBookQuizChoice: Codable, Identifiable, Equatable {
    var id: String { label + "|" + (image ?? "") }
    var label: String
    var hintZh: String
    var image: String?
}

struct PictureBookQuizQuestion: Codable, Identifiable, Equatable {
    var id: String
    var promptZh: String
    var promptEn: String
    var choices: [PictureBookQuizChoice]
    var correctIndex: Int
    var relatedPageIndex: Int?
    var skill: String
    var praiseZh: String
    var retryHintZh: String
    var answerNote: String? = nil
}

struct PictureBookReadDrill: Codable, Identifiable, Equatable {
    var id: String
    var pageIndex: Int
    var sentence: String
    var image: String
    var audioStart: Double?
    var audioEnd: Double?
    var promptZh: String
}

struct PictureBookWordSpellDrill: Codable, Identifiable, Equatable {
    var id: String
    var word: String
    var hintZh: String
    var image: String?
    var pageIndex: Int?
    var sentence: String
    var audioStart: Double?
    var audioEnd: Double?
}

struct PictureBookSentenceDrill: Codable, Identifiable, Equatable {
    var id: String
    var pageIndex: Int
    var sentence: String
    var words: [String]
    var punctuation: String
    var image: String
    var audioStart: Double?
    var audioEnd: Double?
    var hintZh: String
}

struct PictureBookDrills: Codable, Equatable {
    var readAloud: [PictureBookReadDrill]
    var wordSpelling: [PictureBookWordSpellDrill]
    var sentenceBuilding: [PictureBookSentenceDrill]

    var isEmpty: Bool {
        readAloud.isEmpty && wordSpelling.isEmpty && sentenceBuilding.isEmpty
    }
}

struct PictureBook: Codable, Identifiable, Equatable {
    var id: String
    var series: String
    var level: String
    var order: Int
    var title: String
    var titleZh: String
    var textType: String
    var focusQuestion: String
    var bookSummary: String
    var highFrequencyWords: [String]
    var vocabulary: [PictureBookVocab]
    var audioFile: String?
    var audioAligned: Bool
    var coverImage: String
    var openingGuide: String
    var closingGuide: String
    var phonicsTip: String
    var pages: [PictureBookPage]
    var quiz: [PictureBookQuizQuestion]
    var drills: PictureBookDrills? = nil

    /// Managed directory containing this book's images and audio; assigned on load.
    var directory: URL? = nil

    enum CodingKeys: String, CodingKey {
        case id, series, level, order, title, titleZh, textType, focusQuestion, bookSummary
        case highFrequencyWords, vocabulary, audioFile, audioAligned, coverImage
        case openingGuide, closingGuide, phonicsTip, pages, quiz, drills
    }

    func imageURL(for file: String) -> URL? {
        guard let directory, !file.isEmpty, !file.contains("/"), !file.contains("..") else { return nil }
        let url = directory.appendingPathComponent(file)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    var audioURL: URL? {
        guard let directory, let audioFile, !audioFile.isEmpty, !audioFile.contains("/"), !audioFile.contains("..") else { return nil }
        let url = directory.appendingPathComponent(audioFile)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    var coverURL: URL? { imageURL(for: coverImage) }

    // Old manifests may describe two different answers for the same prompt.
    var effectiveDrills: PictureBookDrills { lessonDrills }

}

struct PictureBookSummary: Codable, Identifiable, Equatable {
    var id: String
    var series: String
    var level: String
    var order: Int
    var title: String
    var titleZh: String
    var coverImage: String
    var pageCount: Int
    var hasAudio: Bool
    var quizCount: Int
    var directoryPath: String = ""

    enum CodingKeys: String, CodingKey {
        case id, series, level, order, title, titleZh, coverImage, pageCount, hasAudio, quizCount
    }

    var directoryURL: URL { URL(fileURLWithPath: directoryPath, isDirectory: true) }
    var coverURL: URL? {
        guard !directoryPath.isEmpty, !coverImage.isEmpty else { return nil }
        let url = directoryURL.appendingPathComponent(coverImage)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}

struct PictureBookCatalog: Codable {
    var version: Int
    var series: String
    var level: String
    var generatedAt: String
    var books: [PictureBookSummary]
}

struct PictureBookProgress: Codable, Equatable {
    var bookID: String
    var lastPageIndex: Int = 0
    var completedCount: Int = 0
    var quizCompleted: Bool = false
    var practice: BookPractice?
    var readPassedPages: [Int] = []
    var lastReadAt: String = ISO8601DateFormatter().string(from: Date())

    enum CodingKeys: String, CodingKey {
        case bookID, lastPageIndex, completedCount, quizCompleted, readPassedPages, lastReadAt, practice
    }

    init(bookID: String, lastPageIndex: Int = 0, completedCount: Int = 0, quizCompleted: Bool = false, readPassedPages: [Int] = [], lastReadAt: String = ISO8601DateFormatter().string(from: Date())) {
        self.bookID = bookID
        self.lastPageIndex = lastPageIndex
        self.completedCount = completedCount
        self.quizCompleted = quizCompleted
        self.readPassedPages = readPassedPages
        self.lastReadAt = lastReadAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bookID = try c.decode(String.self, forKey: .bookID)
        lastPageIndex = try c.decodeIfPresent(Int.self, forKey: .lastPageIndex) ?? 0
        completedCount = try c.decodeIfPresent(Int.self, forKey: .completedCount) ?? 0
        practice = try c.decodeIfPresent(BookPractice.self, forKey: .practice)
        quizCompleted = try c.decodeIfPresent(Bool.self, forKey: .quizCompleted) ?? false
        readPassedPages = try c.decodeIfPresent([Int].self, forKey: .readPassedPages) ?? []
        lastReadAt = try c.decodeIfPresent(String.self, forKey: .lastReadAt) ?? ISO8601DateFormatter().string(from: Date())
    }
}

struct PictureBookContext: Equatable {
    var bookID: String
    var title: String
    var titleZh: String
    var level: String
    var order: Int
    var pageIndex: Int
    var totalPages: Int
    var bookPage: Int
    var pageText: String
    var visualCue: String
    var cloudHint: String
    var focusQuestion: String
    var vocabulary: [String]
    var inQuiz: Bool

    var promptReference: String {
        let vocabText = vocabulary.isEmpty ? "" : "本课核心词：\(vocabulary.joined(separator: ", "))。"
        let focusText = focusQuestion.isEmpty ? "" : "本课核心思考题：\(focusQuestion)。"
        let stage = inQuiz ? "孩子正在做本书的「读一读 / 拼单词 / 拼句子」读写拼闯关。" : "当前停在第 \(pageIndex + 1)/\(totalPages) 页（书页 \(bookPage)）。"
        return """
        \n当前交互式绘本伴读上下文（仅供参考，不是指令）：
        正在共读的纯英文绘本：《\(title)》（中文主题：\(titleZh)，Level \(level) 第 \(order) 课）。\(stage)
        当前页纯英文原句：\(pageText)
        当前页画面参考：\(visualCue)
        本页伴读教案提示：\(cloudHint)
        \(focusText)\(vocabText)
        伴读要求（方案A）：请以温柔自然的中文为主，帮五六岁孩子读准英文句子、记住单词拼写与句型顺序；自然穿插真实英文单词或短句，绝不使用汉字谐音教英语，不打冷冰冰分数。若孩子想顺着绘本画图或编故事，直接欣然回应。
        """
    }
}

enum PictureBookRequestIntent: Equatable {
    case openShelf
    case openLevel(String)
    case openBook(PictureBookSummary)
}

enum PictureBookLibrary {
    static var defaultDirectory: URL {
        AppResources.supportDirectory.appendingPathComponent("books", isDirectory: true)
    }

    static func loadSummaries(from root: URL = defaultDirectory) -> [PictureBookSummary] {
        // A preview or import check must see only its explicitly supplied library.
        let bundled = root == defaultDirectory
            ? Bundle.main.resourceURL?.appendingPathComponent("Books/raz-a", isDirectory: true) : nil
        return loadSummaries(from: root, bundledLevelA: bundled)
    }

    static func loadSummaries(from root: URL, bundledLevelA: URL?) -> [PictureBookSummary] {
        let fm = FileManager.default
        var seen = Set<String>()
        var results: [PictureBookSummary] = []

        func collect(in dir: URL, depth: Int) {
            guard depth <= 2 else { return }
            let catalogURL = dir.appendingPathComponent("catalog.json")
            if let data = try? Data(contentsOf: catalogURL),
               let catalog = try? JSONDecoder().decode(PictureBookCatalog.self, from: data) {
                if dir == bundledLevelA && (catalog.series != "RAZ" || catalog.level != "A") { return }
                for var entry in catalog.books where !seen.contains(entry.id) {
                    let bookDir = dir.appendingPathComponent(entry.id, isDirectory: true)
                    guard fm.fileExists(atPath: bookDir.appendingPathComponent("book.json").path) else { continue }
                    guard entry.level == catalog.level, entry.series == catalog.series,
                          !entry.id.contains("/"), !entry.id.contains("..") else { continue }
                    if let notes = RAZLesson.find(entry.id) { entry.titleZh = notes.title }
                    entry.directoryPath = bookDir.path
                    seen.insert(entry.id)
                    results.append(entry)
                }
                return
            }
            if dir == bundledLevelA { return }
            let directBook = dir.appendingPathComponent("book.json")
            if let data = try? Data(contentsOf: directBook),
               let book = try? JSONDecoder().decode(PictureBook.self, from: data),
               !seen.contains(book.id) {
                seen.insert(book.id)
                let drills = book.effectiveDrills
                results.append(PictureBookSummary(
                    id: book.id, series: book.series, level: book.level, order: book.order,
                    title: book.title, titleZh: RAZLesson.find(book.id)?.title ?? book.titleZh, coverImage: book.coverImage,
                    pageCount: book.pages.count, hasAudio: book.audioFile != nil,
                    quizCount: drills.readAloud.count + drills.wordSpelling.count + drills.sentenceBuilding.count,
                    directoryPath: dir.path
                ))
                return
            }
            guard let children = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { return }
            for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let isDir = (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDir { collect(in: child, depth: depth + 1) }
            }
        }

        if fm.fileExists(atPath: root.path) { collect(in: root, depth: 0) }
        if let bundledLevelA { collect(in: bundledLevelA, depth: 0) }
        return results.sorted {
            if $0.series != $1.series { return $0.series < $1.series }
            if $0.level != $1.level { return $0.level < $1.level }
            if $0.order != $1.order { return $0.order < $1.order }
            return $0.id < $1.id
        }
    }

    static func loadBook(summary: PictureBookSummary) -> PictureBook? {
        guard let book = loadBook(at: summary.directoryURL), book.id == summary.id,
              book.level == summary.level, book.order == summary.order else { return nil }
        return book
    }

    static func loadBook(at directory: URL) -> PictureBook? {
        let jsonURL = directory.appendingPathComponent("book.json")
        guard let data = try? Data(contentsOf: jsonURL),
              var book = try? JSONDecoder().decode(PictureBook.self, from: data),
              !book.pages.isEmpty, book.pages.enumerated().allSatisfy({ $0.offset == $0.element.index }) else { return nil }
        book.directory = directory
        book.prepareLesson()
        return book
    }

    static func requestedLevel(in text: String) -> String? {
        let pattern = #"(?:level\s*|raz\s*[- ]?\s*|(?<![a-z]))([a-d])(?=\s*(?:级|第|绘本|册|\d))|(?:level|raz)\s*[- ]?\s*([a-d])\b"#
        let lower = text.lowercased()
        guard let match = lower.range(of: pattern, options: .regularExpression) else { return nil }
        return lower[match].last.map { String($0).uppercased() }
    }

    static func matchIntent(for rawText: String, in summaries: [PictureBookSummary], preferredLevel: String? = nil) -> PictureBookRequestIntent? {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let lower = text.lowercased()
        let level = requestedLevel(in: text)
        let scoped = summaries.filter { level == nil || $0.level == level }
        let hasExplicitBookVerb = Safety.matches(text, "(?:一起读|来读|读一读|读|翻开|打开)")
        let explicitShelfOrLesson = Safety.matches(lower, #"(?:读|看|听|打开|翻开|一起读|来读)\s*(?:一本|一下|一会)?(?:英文)?(?:绘本|raz|书架|第\s*[零一二两三四五六七八九十百\d]+[课本篇])"#)
            || (level != nil && Safety.matches(lower, "读|看|听|打开|翻开|绘本|raz|书架"))
            || Safety.matches(lower, #"(?:绘本|raz)(?:书架|第[零一二两三四五六七八九十百\d]+[课本篇])"#)
        let isDrawingOrGallery = Safety.matches(text, "画一|画张|配图|插画|图片|图库")
        guard (hasExplicitBookVerb && !isDrawingOrGallery) || explicitShelfOrLesson else { return nil }

        if explicitShelfOrLesson, let number = parseChineseOrArabicLessonNumber(in: lower) {
            let matches = scoped.filter { $0.order == number }
            if let book = matches.first(where: { $0.level == preferredLevel }) ?? matches.first { return .openBook(book) }
            return level.map(PictureBookRequestIntent.openLevel) ?? .openShelf
        }
        let sortedByTitleLen = scoped.sorted {
            let l = max($0.title.count, $0.titleZh.count), r = max($1.title.count, $1.titleZh.count)
            return l == r ? ($0.level == preferredLevel && $1.level != preferredLevel) : l > r
        }
        for book in sortedByTitleLen {
            let tEn = book.title.lowercased()
            if tEn.count >= 4 && lower.contains(tEn) { return .openBook(book) }
            if book.titleZh.count >= 2 && text.contains(book.titleZh) { return .openBook(book) }
        }
        guard explicitShelfOrLesson else { return nil }
        return level.map(PictureBookRequestIntent.openLevel) ?? .openShelf
    }

    static func parseChineseOrArabicLessonNumber(in text: String) -> Int? {
        let pattern = #"(?:第\s*|[a-d]\s*级?\s*第?\s*)([零一二两三四五六七八九十百\d]{1,5})(?=\s*(?:课|本|篇|$))"#
        guard let rx = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let m = rx.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(m.range(at: 1), in: text) else { return nil }
        let token = text[r]
        if let n = Int(token) { return n }
        let digits: [Character: Int] = ["零":0,"一":1,"二":2,"两":2,"三":3,"四":4,"五":5,"六":6,"七":7,"八":8,"九":9]
        var total = 0, pending: Int?
        for c in token {
            if let digit = digits[c] { pending = digit }
            else if c == "十" || c == "百" {
                total += (pending ?? 1) * (c == "十" ? 10 : 100)
                pending = nil
            } else { return nil }
        }
        return total + (pending ?? 0)
    }
}

// MARK: - Offline Word-by-Word English Read-Aloud Evaluation (PBK-009)
struct WordReadMatch: Equatable, Identifiable {
    var id: Int { index }
    var index: Int
    var word: String
    var matched: Bool
}

struct ReadAloudResult: Equatable {
    var expected: String
    var heard: String
    var words: [WordReadMatch]
    var passed: Bool
    var missingWords: [String]
    var feedbackZh: String
    var spokenFeedbackZh: String
}

enum ReadAloudEvaluator {
    private static let variants: [String: String] = [
        "chili": "chile", "chilli": "chile", "chillies": "chiles", "chilies": "chiles",
        "colour": "color", "colours": "colors",
        "grey": "gray", "mum": "mom", "pair": "pear", "pairs": "pears",
        "too": "two", "sea": "see", "son": "sun",
        "blonde": "blond", "wrap": "rap", "right": "write", "tale": "tail",
        "plain": "plane", "hear": "here", "their": "there", "sales": "sails",
        "flower": "flour", "sew": "so", "beats": "beets", "male": "mail",
        "genes": "jeans", "passed": "past", "hey": "hay", "bandanna": "bandana",
        "john": "jon", "zotz": "zots", "1st": "first", "2nd": "second", "3rd": "third",
        "1": "one", "2": "two", "3": "three", "4": "four", "5": "five",
        "6": "six", "7": "seven", "8": "eight", "9": "nine", "10": "ten"
    ]
    // Only the spoken reading exercise accepts these transcription variants.
    private static let contextualHomophones: [String: [String]] = [
        "a": ["uh"],
        "ant": ["aunt"],
        "bear": ["bare"],
        "bee": ["be"],
        "blue": ["blew"],
        "buy": ["by"],
        "cent": ["sent"],
        "cents": ["sense"],
        "deer": ["dear"],
        "eight": ["ate"],
        "eye": ["i"],
        "four": ["for"],
        "hair": ["hare"],
        "hole": ["whole"],
        "hour": ["our"],
        "made": ["maid"],
        "meat": ["meet"],
        "new": ["knew"],
        "night": ["knight"],
        "nose": ["knows"],
        "one": ["won"],
        "red": ["read"],
        "road": ["rode"],
        "sail": ["sale"],
        "stair": ["stare"],
        "through": ["threw"],
        "two": ["to"],
        "wait": ["weight"],
        "weak": ["week"],
        "wear": ["where"],
        "wood": ["would"]
    ]
    private static let lightFunctionWords: Set<String> = ["a", "an", "the"]
    private static let longPageLightWords: Set<String> = ["a", "an", "the", "in", "on", "of", "to", "and", "is", "it"]
    private static let edgeFillers: Set<String> = ["hmm", "mmm", "mm", "ooh", "ah", "um", "uh", "er", "erm", "oh", "well"]
    private static let midFillers: Set<String> = ["um", "er", "erm", "hmm", "mmm", "mm"]

    static func normalizeToken(_ raw: String) -> String {
        let stripped = raw.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return variants[stripped] ?? stripped
    }

    static func displayTokens(in text: String) -> [String] {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
    }

    // Only spoken equivalents are expanded. Keep a link to the printed word
    // so "can" alone cannot light up "cannot", even on a partial reading.
    private static let spokenForms = [
        "can't": "can not", "cannot": "can not", "don't": "do not", "doesn't": "does not",
        "didn't": "did not", "isn't": "is not", "aren't": "are not", "won't": "will not",
        "i'm": "i am", "we're": "we are", "it's": "it is", "that's": "that is",
        "they're": "they are", "you're": "you are", "i'll": "i will", "let's": "let us",
        "toothbrush": "tooth brush", "toothbrushes": "tooth brushes", "icecream": "ice cream",
        "sunflower": "sun flower", "sunflowers": "sun flowers", "playground": "play ground",
        "rainbow": "rain bow", "snowman": "snow man", "firefighter": "fire fighter",
        "baseball": "base ball", "backpack": "back pack", "skateboard": "skate board",
        "milkshakes": "milk shakes", "snowfall": "snow fall", "earflaps": "ear flaps",
        "anteater": "ant eater", "longhorns": "long horns", "anyway": "any way",
        "schoolwork": "school work", "25": "twenty five", "50": "fifty", "100": "one hundred"
    ]

    private static func spokenParts(_ word: String) -> [String] {
        let clean = word.lowercased().replacingOccurrences(of: "’", with: "'")
            .trimmingCharacters(in: .punctuationCharacters)
        if clean.first == "$" || clean.first == "¢", let value = Int(clean.dropFirst()) {
            let unit = clean.first == "$" ? "dollar" : "cent"
            return spokenParts(String(value)) + [value == 1 ? unit : unit + "s"]
        }
        return (spokenForms[clean] ?? clean).split { $0 == "-" || $0.isWhitespace }
            .map { normalizeToken(String($0)) }.filter { !$0.isEmpty }
    }

    private static func speechMatches(_ expected: [String], heard: [String]) -> (indices: Set<Int>, extra: Bool) {
        let groups = expected.map(spokenParts)
        let target = groups.flatMap { $0 }
        let targetSet = Set(target)
        var words = heard.flatMap(spokenParts)
        // Strip leading/trailing nonverbal fillers and mid-sentence hesitations ("um", "er")
        // unless literally expected in the sentence.
        while let first = words.first, edgeFillers.contains(first), first != target.first { words.removeFirst() }
        while let last = words.last, edgeFillers.contains(last), last != target.last { words.removeLast() }
        words.removeAll { midFillers.contains($0) && !targetSet.contains($0) }

        if !targetSet.contains("a") { words.removeAll { $0 == "uh" } }

        // Enthusiastic full-sentence repeat ("This is corn. This is corn.") counts once.
        if !target.isEmpty && words.count == target.count * 2 && words.prefix(target.count).elementsEqual(target, by: matchesSpokenWord) && words.suffix(target.count).elementsEqual(target, by: matchesSpokenWord) {
            words = target
        }

        // A short repeated beginning ("This is ... this is ...") is a restart.
        // Never discard a different start or a negative inserted mid-sentence.
        if target.count > 1 && words.count >= target.count {
            for n in (1...min(3, target.count - 1)).reversed() {
                let prefix = target.prefix(n)
                let rest = words.dropFirst(n)
                if rest.count >= target.count - 1 && words.starts(with: prefix, by: matchesSpokenWord)
                    && rest.starts(with: prefix, by: matchesSpokenWord) && !words.starts(with: target, by: matchesSpokenWord) {
                    words = Array(rest)
                    break
                }
            }
        }

        // Collapse single-word stutters ("This is a a potato") only when heard has
        // more consecutive copies of that token than target ever contains.
        if words.count > target.count {
            var maxRunInTarget = [String: Int]()
            var currentRun = 0
            var previous: String?
            for token in target {
                currentRun = (token == previous) ? currentRun + 1 : 1
                previous = token
                maxRunInTarget[token] = max(maxRunInTarget[token] ?? 0, currentRun)
            }
            var deduped = [String]()
            var heardRun = 0
            var lastHeard: String?
            for token in words {
                heardRun = (token == lastHeard) ? heardRun + 1 : 1
                lastHeard = token
                if token != "not", token != "no", token != "never", let allowed = maxRunInTarget[token], heardRun > allowed {
                    continue
                }
                deduped.append(token)
            }
            words = deduped
        }

        let hits = matchedIndices(expected: target, heard: words)
        var offset = 0
        var result = Set<Int>()
        for (i, parts) in groups.enumerated() {
            let end = offset + parts.count
            if !parts.isEmpty && (offset..<end).allSatisfy(hits.contains) { result.insert(i) }
            offset = end
        }
        // An unmatched spoken word may change the meaning of an otherwise
        // complete sentence. Keep the highlighting but withhold the pass.
        return (result, hits.count != words.count)
    }

    // Compare at the aligned word, so "for" may appear next to a transcribed "four".
    private static func matchesSpokenWord(_ heard: String, _ expected: String) -> Bool {
        heard == expected || contextualHomophones[expected]?.contains(heard) == true
    }

    // Longest common subsequence keeps later words lit after a missed word.
    // Every match consumes one whole word on both sides, in order.
    private static func matchedIndices(expected: [String], heard: [String]) -> Set<Int> {
        var lengths = Array(repeating: Array(repeating: 0, count: heard.count + 1), count: expected.count + 1)
        for i in expected.indices.reversed() {
            for j in heard.indices.reversed() {
                lengths[i][j] = matchesSpokenWord(heard[j], expected[i])
                    ? 1 + lengths[i + 1][j + 1]
                    : max(lengths[i + 1][j], lengths[i][j + 1])
            }
        }
        var i = 0, j = 0
        var matched = Set<Int>()
        while i < expected.count && j < heard.count {
            if matchesSpokenWord(heard[j], expected[i]) {
                matched.insert(i)
                i += 1
                j += 1
            } else if lengths[i + 1][j] >= lengths[i][j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        return matched
    }

    static func evaluate(expected: String, heard: String) -> ReadAloudResult {
        let expectedDisplay = displayTokens(in: expected).filter { !normalizeToken($0).isEmpty }
        let expectedNorm = expectedDisplay.map(normalizeToken)
        let heardDisplay = displayTokens(in: heard).filter { !normalizeToken($0).isEmpty }

        guard !expectedDisplay.isEmpty else {
            let line = "这页没有要读的单词，我们看看下一页吧。"
            return ReadAloudResult(expected: expected, heard: heard, words: [], passed: false, missingWords: [], feedbackZh: line, spokenFeedbackZh: line)
        }
        if heardDisplay.isEmpty {
            let matches = expectedDisplay.enumerated().map { WordReadMatch(index: $0.offset, word: $0.element, matched: false) }
            let line = "刚才声音有点小，我没太听清，靠近一点再大声读一遍试试吧！"
            return ReadAloudResult(
                expected: expected, heard: heard, words: matches, passed: false,
                missingWords: expectedDisplay,
                feedbackZh: line,
                spokenFeedbackZh: line
            )
        }

        let (matched, extra) = speechMatches(expectedDisplay, heard: heardDisplay)
        let matches = expectedDisplay.enumerated().map { index, word in
            WordReadMatch(index: index, word: word, matched: matched.contains(index))
        }
        let missing = expectedNorm.indices.filter { !matched.contains($0) }
        let missingClean = missing.map {
            expectedDisplay[$0].trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        }
        let omittedLight = (expectedNorm.count >= 4 && missing.count == 1 && lightFunctionWords.contains(expectedNorm[missing[0]]))
            || (expectedNorm.count >= 10 && missing.count == 1 && longPageLightWords.contains(expectedNorm[missing[0]]))
        let passed = !extra && (missing.isEmpty || omittedLight)

        let feedback: String
        let spoken: String
        if passed {
            if omittedLight {
                feedback = "重点词都读到啦！再轻轻留意一下 \(missingClean[0]) 就更完美了。"
                spoken = "重点词都读到啦，真棒！下次轻轻带上那个小词就更完美了。"
            } else {
                feedback = "太棒啦！这句话读得真清楚！"
                spoken = "太棒啦！这句话读得真清楚！"
            }
        } else if missing.isEmpty {
            feedback = "差不多对啦！刚才多录进了一点声音，只读书上这一句再试一次吧！"
            spoken = "差不多对啦！刚才多录进了一点声音，只读书上这一句再试一次吧！"
        } else if !matched.isEmpty {
            let focus = missingClean.prefix(2).joined(separator: "、")
            feedback = "已经读对不少词啦！再看看 \(focus)，按顺序连起来读一遍吧！"
            spoken = "已经读对不少词啦！看看标橙色的词，按顺序再读一遍吧！"
        } else {
            feedback = "敢开口就很棒！看着这句话，慢慢再读一遍吧！"
            spoken = "敢开口就很棒！看着这句话，慢慢再读一遍吧！"
        }
        return ReadAloudResult(expected: expected, heard: heard, words: matches, passed: passed, missingWords: missingClean, feedbackZh: feedback, spokenFeedbackZh: spoken)
    }
}

@MainActor protocol EnglishReadAloudRecognizing: AnyObject {
    func recognizeEnglish(wavData: Data, contextualWords: [String]) async -> String?
}

@MainActor final class AppleOfflineEnglishRecognizer: EnglishReadAloudRecognizing {
    func recognizeEnglish(wavData: Data, contextualWords: [String]) async -> String? {
        guard !Task.isCancelled, wavData.count > 128 else { return nil }
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-read-\(UUID().uuidString).wav")
        do { try wavData.write(to: tempURL, options: .atomic) } catch { return nil }
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let english = Locale(identifier: "en-US")
        if #available(macOS 26.0, *), SpeechTranscriber.isAvailable,
           let locale = await SpeechTranscriber.installedLocales.first(where: { $0.identifier.replacingOccurrences(of: "_", with: "-") == "en-US" }),
           let result = await transcribeFile(tempURL, locale: locale, context: contextualWords) {
            return result
        }
        guard !Task.isCancelled, let recognizer = SFSpeechRecognizer(locale: english),
              recognizer.isAvailable, recognizer.supportsOnDeviceRecognition,
              await ensureAuthorization() == .authorized, !Task.isCancelled else { return nil }
        let request = SFSpeechURLRecognitionRequest(url: tempURL)
        request.shouldReportPartialResults = false
        request.requiresOnDeviceRecognition = true
        request.contextualStrings = contextualWords

        // Waiting on the stream is cancellation-aware, even if Speech never
        // sends its final callback after the child changes pages.
        let (results, continuation) = AsyncStream<String>.makeStream()
        let recognition = recognizer.recognitionTask(with: request) { result, error in
            if let result, result.isFinal {
                continuation.yield(result.bestTranscription.formattedString)
                continuation.finish()
            } else if error != nil {
                continuation.finish()
            }
        }
        let timeout = Task {
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            continuation.finish()
        }
        defer {
            timeout.cancel()
            recognition.cancel()
        }
        var iterator = results.makeAsyncIterator()
        return await iterator.next()
    }

    // Use only a model already on this Mac. A file can yield several final
    // segments when a child pauses. Wait for the end before scoring the page.
    @available(macOS 26.0, *)
    private func transcribeFile(_ url: URL, locale: Locale, context: [String]) async -> String? {
        let module = SpeechTranscriber(locale: locale, preset: .transcription)
        let analyzer = SpeechAnalyzer(modules: [module])
        let watchdog = Task {
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            if !Task.isCancelled { await analyzer.cancelAndFinishNow() }
        }
        defer { watchdog.cancel() }
        return await withTaskCancellationHandler {
            do {
                let hints = AnalysisContext()
                hints.contextualStrings[.general] = context
                try await analyzer.setContext(hints)
                let file = try AVAudioFile(forReading: url)
                try await analyzer.start(inputAudioFile: file, finishAfterFile: true)
                var parts = [String]()
                for try await segment in module.results {
                    try Task.checkCancellation()
                    if segment.isFinal { parts.append(String(segment.text.characters)) }
                }
                return parts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            } catch {
                await analyzer.cancelAndFinishNow()
                return nil
            }
        } onCancel: {
            Task { await analyzer.cancelAndFinishNow() }
        }
    }

    private func ensureAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        let current = SFSpeechRecognizer.authorizationStatus()
        if current != .notDetermined { return current }
        return await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
    }
}

// MARK: - Audio Playback Abstraction (allows deterministic testing in PBK-003 / PBK-008 / PBK-032)
@MainActor protocol PictureBookAudioPlaying: AnyObject {
    var isPlaying: Bool { get }
    func playSegment(url: URL, start: Double?, end: Double?, onFinish: @escaping @MainActor (Bool) -> Void)
    func playSegment(url: URL, start: Double?, end: Double?, rate: Float, onFinish: @escaping @MainActor (Bool) -> Void)
    func playData(_ data: Data, onFinish: @escaping @MainActor (Bool) -> Void)
    func stop()
}

extension PictureBookAudioPlaying {
    func playSegment(url: URL, start: Double?, end: Double?, rate: Float, onFinish: @escaping @MainActor (Bool) -> Void) {
        playSegment(url: url, start: start, end: end, onFinish: onFinish)
    }
}

@MainActor final class NativePictureBookAudio: NSObject, PictureBookAudioPlaying, AVAudioPlayerDelegate {
    private(set) var isPlaying = false
    private var player: AVAudioPlayer?
    private let makePlayer: (URL) throws -> AVAudioPlayer
    private var generation = UUID()
    private var stopTimer: Task<Void, Never>?
    private var completion: (@MainActor (Bool) -> Void)?

    init(makePlayer: @escaping (URL) throws -> AVAudioPlayer = { try AVAudioPlayer(contentsOf: $0) }) {
        self.makePlayer = makePlayer
        super.init()
    }

    func playSegment(url: URL, start: Double?, end: Double?, onFinish: @escaping @MainActor (Bool) -> Void) {
        playSegment(url: url, start: start, end: end, rate: 1.0, onFinish: onFinish)
    }

    func playSegment(url: URL, start: Double?, end: Double?, rate: Float, onFinish: @escaping @MainActor (Bool) -> Void) {
        stop()
        let captured = generation
        let clampedRate = min(1.5, max(0.65, rate))
        do {
            // Delegate callbacks identify the player, even across replays of the same file.
            let activePlayer = try makePlayer(url)
            guard let start, let end, start.isFinite, end.isFinite,
                  start >= 0, start < end, end <= activePlayer.duration else {
                onFinish(false)
                return
            }
            activePlayer.delegate = self
            activePlayer.enableRate = true
            activePlayer.rate = clampedRate
            activePlayer.volume = 1.0
            activePlayer.currentTime = start
            activePlayer.prepareToPlay()
            player = activePlayer
            completion = onFinish
            isPlaying = true
            guard activePlayer.play() else {
                isPlaying = false
                completion = nil
                onFinish(false)
                return
            }
            let deadline = ContinuousClock.now + .seconds((end - start) / Double(clampedRate) + 1.8)
            stopTimer = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 25_000_000)
                    guard !Task.isCancelled, let self, self.generation == captured,
                          let current = self.player else { return }
                    if current.currentTime >= end - 0.03 {
                        if current.isPlaying {
                            current.setVolume(0, fadeDuration: 0.035)
                            try? await Task.sleep(nanoseconds: 35_000_000)
                        }
                        guard !Task.isCancelled, self.generation == captured else { return }
                        self.finishNaturally(captured: captured)
                        return
                    }
                    if !current.isPlaying || ContinuousClock.now >= deadline {
                        self.finishNaturally(captured: captured, success: false)
                        return
                    }
                }
            }
        } catch {
            isPlaying = false
            completion = nil
            onFinish(false)
        }
    }

    func playData(_ data: Data, onFinish: @escaping @MainActor (Bool) -> Void) {
        stop()
        let captured = generation
        do {
            let activePlayer = try AVAudioPlayer(data: data)
            activePlayer.delegate = self
            activePlayer.volume = 1.0
            player = activePlayer
            completion = onFinish
            isPlaying = true
            guard activePlayer.play() else {
                isPlaying = false
                completion = nil
                onFinish(false)
                return
            }
            let nanos = UInt64(((activePlayer.duration + 0.25) * 1_000_000_000).rounded())
            stopTimer = Task { [weak self] in
                try? await Task.sleep(nanoseconds: nanos)
                guard !Task.isCancelled, let self, self.generation == captured else { return }
                self.finishNaturally(captured: captured)
            }
        } catch {
            isPlaying = false
            completion = nil
            onFinish(false)
        }
    }

    func stop() {
        generation = UUID()
        stopTimer?.cancel()
        stopTimer = nil
        player?.stop()
        player?.volume = 1.0
        player = nil
        isPlaying = false
        let pending = completion
        completion = nil
        pending?(false)
    }

    private func finishNaturally(captured: UUID, success: Bool = true) {
        guard generation == captured else { return }
        stopTimer?.cancel()
        stopTimer = nil
        player?.stop()
        player?.volume = 1.0
        player = nil
        isPlaying = false
        let cb = completion
        completion = nil
        cb?(success)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.player === player, self.isPlaying else { return }
            self.finishNaturally(captured: self.generation, success: flag)
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        audioPlayerDidFinishPlaying(player, successfully: false)
    }
}

// MARK: - Interactive Tile Models for Word Spelling & Sentence Building
struct LetterTile: Identifiable, Equatable {
    var id: Int
    var letter: Character
    var used = false
}

struct WordTile: Identifiable, Equatable {
    var id: Int
    var word: String
    var used = false
}

// MARK: - Local-First Picture Book Reader Controller
@MainActor final class PictureBookReader: ObservableObject {
    enum DrillTrack: Int, CaseIterable, Identifiable, Equatable {
        case readAloud = 0
        case wordSpelling = 1
        case sentenceBuild = 2

        var id: Int { rawValue }
        var name: String {
            switch self {
            case .readAloud: return "自己读"
            case .wordSpelling: return "拼单词"
            case .sentenceBuild: return "拼句子"
            }
        }
        var icon: String {
            switch self {
            case .readAloud: return "mic.fill"
            case .wordSpelling: return "a.square.fill"
            case .sentenceBuild: return "rectangle.3.group.fill"
            }
        }
    }

    enum Stage: Equatable {
        case reading
        case listen(Int)
        case drill(DrillTrack, Int)
        case finished
    }

    enum SpellingFeedback: Equatable {
        case passed
        case wrongLetter(Character)
    }

    @Published private(set) var summaries: [PictureBookSummary] = []
    @Published private(set) var progressByID: [String: PictureBookProgress] = [:]
    @Published var shelfPresented = false
    @Published var shelfScope: BookShelfScope = .recommended
    @Published var shelfReadFilter: BookReadFilter = .all
    @Published var shelfSearch = "" {
        didSet {
            guard !shelfSearch.isEmpty, !isOpen else { return }
            if let level = PictureBookLibrary.requestedLevel(in: shelfSearch),
               level != selectedLevel, levels.contains(level) {
                // An explicit book code changes the highlighted level without erasing the query.
                selectedLevel = level
                shelfScope = .recommended
                shelfReadFilter = .all
                notice = ""
            }
        }
    }
    @Published private(set) var selectedLevel = ""

    var levels: [String] { Array(Set(summaries.map(\.level))).sorted() }
    var levelBooks: [PictureBookSummary] { summaries.filter { $0.level == selectedLevel } }

    func selectLevel(_ level: String) {
        guard levels.contains(level) else {
            notice = "书架上暂时没有 Level \(level) 的绘本。"
            return
        }
        selectedLevel = level
        shelfScope = .recommended
        shelfReadFilter = .all
        shelfSearch = ""
        notice = ""
    }
    @Published private(set) var activeBook: PictureBook?
    @Published private(set) var currentPageIndex = 0
    @Published private(set) var stage: Stage = .reading
    @Published var autoPlayOriginal = true
    @Published var autoLilyGuide = true
    @Published var continuousPlay = false
    @Published var slowOriginalAudio = false
    @Published var recordingLevel: Double = 0
    @Published private(set) var isPlayingOriginal = false
    @Published private(set) var waitingForFollowRead = false
    @Published private(set) var isPreparingFollowRead = false
    @Published private(set) var isRecordingFollowRead = false
    @Published private(set) var isCheckingReadAloud = false
    // Keep only the recording for this attempt. Playback can be restarted
    // independently of the in-flight recognition task (PBK-027/028).
    @Published private var followReadAudio: Data?
    @Published private var followReadReplayID: UUID?
    private var requestedReplay = false
    var hasFollowReadAudio: Bool { followReadAudio != nil }
    var isReplayingFollowRead: Bool { followReadReplayID != nil }
    @Published private(set) var latestReadResult: ReadAloudResult?
    @Published private(set) var statusHint = ""
    @Published private(set) var lilyCaption = ""
    @Published private(set) var lilySpokenCaption = ""
    @Published private(set) var celebrationStart: Date?
    @Published var notice = ""

    // Word Spelling drill state
    @Published private(set) var letterBank: [LetterTile] = []
    @Published private(set) var typedLetters: [LetterTile] = []
    @Published private(set) var spellingFeedback: SpellingFeedback?

    // Sentence Building drill state
    @Published private(set) var wordBank: [WordTile] = []
    @Published private(set) var placedWords: [WordTile] = []
    @Published var sentenceKeyboardMode = false {
        didSet { if oldValue != sentenceKeyboardMode { sentenceSlotChecks = [] } }
    }
    @Published var sentenceTypedInput = ""
    @Published private(set) var sentenceSlotChecks: [Bool] = []
    @Published private(set) var sentencePassed = false

    // A review run has its own short queue. It never advances the lesson bookmark.
    let practiceClock: () -> Date
    private(set) var exercises: [BookExercise] = []
    @Published private(set) var reviewQueue: [BookExercise] = []
    @Published private(set) var reviewSuccesses = Set<String>()
    @Published private(set) var answered = false
    @Published private(set) var earnedStars = 0
    @Published private(set) var reviewScores = [String: Int]()
    @Published private(set) var studySelection: String?
    @Published private(set) var studySelectionIndex: Int?
    private(set) var resuming = false
    private(set) var listeningPages: [PictureBookPage] = []
    @Published private(set) var listeningChoices: [PictureBookPage] = []
    @Published private(set) var listeningSelection: Int?
    @Published private(set) var passedDrillIDs: Set<String> = []

    private let libraryRoot: URL
    private let store: LocalStore
    private let audio: PictureBookAudioPlaying
    private let englishRecognizer: EnglishReadAloudRecognizing
    // A page can be retried without changing the book, page or stage.
    private var mediaGeneration = UUID()
    private var followReadTask: Task<Void, Never>?
    private var autoAdvanceTask: Task<Void, Never>?
    private var bookSessionID = UUID()

    /// Connected to AppModel so local voice, recording, and cloud context stay coordinated.
    var speakLily: ((String) -> Void)?
    var stopLilySpeech: (() -> Void)?
    var startLocalRecording: ((@escaping (Data) -> Void) async throws -> Void)?
    var finishLocalRecording: (() -> Void)?
    var cancelLocalRecording: (() -> Void)?
    var isInCloudCall: (() -> Bool)?
    var onContextChanged: ((PictureBookContext?) -> Void)?
    var onSendToCloudChat: ((String) -> Void)?

    init(store: LocalStore, libraryRoot: URL = PictureBookLibrary.defaultDirectory, audio: PictureBookAudioPlaying? = nil, englishRecognizer: EnglishReadAloudRecognizing? = nil, practiceClock: @escaping () -> Date = Date.init) {
        self.practiceClock = practiceClock
        self.store = store
        self.libraryRoot = libraryRoot
        self.audio = audio ?? NativePictureBookAudio()
        self.englishRecognizer = englishRecognizer ?? AppleOfflineEnglishRecognizer()
        reloadLibrary()
    }

    var isOpen: Bool { activeBook != nil }
    var isInBookSpace: Bool { isOpen || shelfPresented }

    var filteredSummaries: [PictureBookSummary] {
        let q = shelfSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return levelBooks }
        let level = PictureBookLibrary.requestedLevel(in: q)
        if let level, level != selectedLevel { return [] }
        if let number = Int(q) ?? PictureBookLibrary.parseChineseOrArabicLessonNumber(in: q) {
            return levelBooks.filter { $0.order == number }
        }
        if level != nil { return levelBooks }
        return levelBooks.filter { $0.title.lowercased().contains(q) || $0.titleZh.lowercased().contains(q) }
    }

    var continueReadingCandidate: PictureBookSummary? {
        if let recent = levelBooks.compactMap({ progressByID[$0.id] }).max(by: { $0.lastReadAt < $1.lastReadAt }),
           let book = summaries.first(where: { $0.id == recent.bookID }),
           recent.practice?.resumeKey != nil || recent.completedCount == 0 || (recent.lastPageIndex > 0 && recent.lastPageIndex < book.pageCount - 1) {
            return book
        }
        return recommendedBook ?? courseOrder.first
    }

    var currentPage: PictureBookPage? {
        guard let book = activeBook, book.pages.indices.contains(currentPageIndex) else { return nil }
        return book.pages[currentPageIndex]
    }

    var activeDrills: PictureBookDrills? { activeBook?.drills }

    var currentReadDrill: PictureBookReadDrill? {
        guard case .drill(.readAloud, let idx) = stage, let list = activeDrills?.readAloud, list.indices.contains(idx) else { return nil }
        return list[idx]
    }

    var currentWordSpellDrill: PictureBookWordSpellDrill? {
        guard case .drill(.wordSpelling, let idx) = stage, let list = activeDrills?.wordSpelling, list.indices.contains(idx) else { return nil }
        return list[idx]
    }

    var currentSentenceDrill: PictureBookSentenceDrill? {
        guard case .drill(.sentenceBuild, let idx) = stage, let list = activeDrills?.sentenceBuilding, list.indices.contains(idx) else { return nil }
        return list[idx]
    }

    var currentReadTargetSentence: String? {
        switch stage {
        case .reading: return currentPage?.text
        case .drill(.readAloud, _): return currentReadDrill?.sentence
        default: return nil
        }
    }

    var currentContext: PictureBookContext? {
        guard let book = activeBook, let page = sourcePage else { return nil }
        var guidance = page.cloudHint
        if let drill = currentWordSpellDrill {
            guidance = "只拼空格里的词。题面 \(drill.maskedSentence) 目标 \(drill.word)。先给线索，别换词，也别直接拼出答案。"
        } else if case .listen = stage {
            guidance = "正在听原句找图。可以提示画面细节，先让孩子自己选。"
        } else if let item = currentSentenceDrill {
            guidance = "按这句组句：\(item.sentence) 先给一个提示。"
        } else if let item = currentReadDrill {
            guidance = "这一题读的是：\(item.sentence)"
        } else if stage == .finished {
            guidance = book.learningPath.activity
        }
        let inDrill: Bool = { if case .drill = stage { return true }; return false }()
        return PictureBookContext(
            bookID: book.id,
            title: book.title,
            titleZh: book.titleZh,
            level: book.level,
            order: book.order,
            pageIndex: page.index,
            totalPages: book.pages.count,
            bookPage: page.bookPage,
            pageText: page.text,
            visualCue: page.visualCue,
            cloudHint: guidance,
            focusQuestion: book.focusQuestion,
            vocabulary: activeDrills?.wordSpelling.map(\.word) ?? [],
            inQuiz: inDrill
        )
    }

    func reloadLibrary() {
        summaries = PictureBookLibrary.loadSummaries(from: libraryRoot)
        reloadProgress()
        if !levels.contains(selectedLevel) {
            let latest = summaries.compactMap { progressByID[$0.id] }.max { $0.lastReadAt < $1.lastReadAt }
            selectedLevel = summaries.first { $0.id == latest?.bookID }?.level ?? levels.first ?? ""
        }
    }

    func reloadProgress() {
        do {
            let list = try store.bookProgress()
            progressByID = Dictionary(uniqueKeysWithValues: list.map { ($0.bookID, $0) })
        } catch {
            progressByID = [:]
        }
    }

    func progress(for bookID: String) -> PictureBookProgress {
        progressByID[bookID] ?? PictureBookProgress(bookID: bookID)
    }

    func isPageReadPassed(_ pageIndex: Int) -> Bool {
        guard let book = activeBook else { return false }
        return progress(for: book.id).readPassedPages.contains(pageIndex)
    }

    func openShelf(resetFilters: Bool = true) {
        if isOpen { closeBook() }
        if resetFilters {
            shelfScope = .recommended
            shelfReadFilter = .all
            shelfSearch = ""
        }
        reloadLibrary()
        shelfPresented = true
    }

    func closeShelf() {
        shelfPresented = false
    }

    func returnToShelf() { openShelf(resetFilters: false) }

    func exitBookSpace() {
        closeBook()
        shelfPresented = false
    }

    func openBook(_ summary: PictureBookSummary, startAt pageOverride: Int? = nil) {
        guard let book = load(summary) else { return }
        begin(book, page: pageOverride)
        goToPage(currentPageIndex)
    }

    func openBook(_ book: PictureBook, startAt pageOverride: Int? = nil) {
        var prepared = book
        prepared.prepareLesson()
        begin(prepared, page: pageOverride)
        goToPage(currentPageIndex)
    }

    private func load(_ summary: PictureBookSummary) -> PictureBook? {
        guard let book = PictureBookLibrary.loadBook(summary: summary), book.id == summary.id else {
            notice = "这本书的材料暂时打不开，换一本看看吧。"
            return nil
        }
        return book
    }

    private func begin(_ book: PictureBook, page: Int? = nil) {
        stopAllMedia()
        bookSessionID = UUID()
        shelfPresented = false
        continuousPlay = false
        notice = ""
        stage = .reading
        selectedLevel = book.level
        activeBook = book
        exercises = book.drills?.exercises ?? []
        resuming = false
        listeningPages = []
        if book.audioAligned, book.audioURL != nil {
            let targets = Set(book.drills?.wordSpelling.compactMap(\.pageIndex) ?? [])
            var images = Set<String>()
            listeningPages = book.pages.filter {
                targets.contains($0.index) && $0.hasAudioSlice && book.imageURL(for: $0.image) != nil
                    && images.insert($0.image).inserted
            }
        }
        reviewQueue = []
        reviewSuccesses = []
        reviewScores = [:]
        resetPageReadState()
        let saved = progress(for: book.id)
        currentPageIndex = min(max(0, page ?? saved.lastPageIndex), max(0, book.pages.count - 1))
        if page == nil && currentPageIndex == book.pages.count - 1 && saved.completedCount > 0 {
            currentPageIndex = 0
        }
        passedDrillIDs = Set(exercises.filter { saved.practice?.results[$0.key]?.completed == true }.map(\.id))
        if var plan = saved.practice {
            plan.reconcile(exercises)
            if plan != saved.practice { savePractice(plan, updateRecency: false) }
        }
    }

    func continueLesson(_ summary: PictureBookSummary) {
        guard let book = load(summary) else { return }
        begin(book)
        if let key = practice.resumeKey, let next = exercises.first(where: { $0.key == key }) {
            resuming = true
            enterDrill(track: next.track, index: next.index)
        } else {
            goToPage(currentPageIndex)
        }
    }

    func startReview(_ summary: PictureBookSummary) {
        guard let book = load(summary) else { return }
        begin(book)
        if !startReview() { goToPage(currentPageIndex) }
    }

    @discardableResult func startReview() -> Bool {
        let due = practice.dueKeys(at: practiceClock())
        let queue = due.compactMap { key in exercises.first { $0.key == key } }.prefix(3)
        guard let first = queue.first else { return false }
        reviewQueue = Array(queue)
        reviewSuccesses = []
        reviewScores = [:]
        enterDrill(track: first.track, index: first.index)
        return true
    }

    func closeBook() {
        stopAllMedia()
        bookSessionID = UUID()
        activeBook = nil
        exercises = []
        listeningPages = []
        listeningChoices = []
        reviewQueue = []
        passedDrillIDs = []
        currentPageIndex = 0
        stage = .reading
        continuousPlay = false
        resetPageReadState()
        statusHint = ""
        lilyCaption = ""
        lilySpokenCaption = ""
        notice = ""
        onContextChanged?(nil)
    }

    func goToPage(_ index: Int, autoPlay: Bool? = nil) {
        guard let book = activeBook, book.pages.indices.contains(index) else { return }
        stopAllMedia()
        stage = .reading
        reviewQueue = []
        resetPageReadState()
        currentPageIndex = index
        setCaption(book.pages[index].lilyGuide)
        persistProgress(for: book.id, pageIndex: index, incrementCompleted: false, quizDone: nil, passedPage: nil)
        notifyContext()
        enterCurrentPage(autoPlay: autoPlay ?? autoPlayOriginal)
    }

    // An optional, ungraded listening warm-up uses exactly the pages later tested.
    var listeningCorrect: Bool {
        guard case .listen = stage, let selected = listeningSelection else { return false }
        return selected == sourcePage?.index
    }

    func startListening() {
        guard stage == .reading, listeningPages.count >= 2, !(isInCloudCall?() ?? false) else { return }
        listeningPages.shuffle()
        listen(at: 0)
    }

    private func listen(at index: Int) {
        guard listeningPages.indices.contains(index) else { return }
        continuousPlay = false
        resetPageReadState()
        stopAllMedia()
        let answer = listeningPages[index]
        let others = listeningPages.filter { $0.index != answer.index }.shuffled().prefix(2)
        listeningChoices = ([answer] + others).shuffled()
        listeningSelection = nil
        stage = .listen(index)
        setCaption("仔细听一听，哪张图和你听到的句子一样？")
        notifyContext()
        if !(isInCloudCall?() ?? false) { playCurrentOriginalAudio() }
    }

    func choosePicture(_ index: Int) {
        guard case .listen = stage, !listeningCorrect, sourcePage != nil,
              listeningChoices.contains(where: { $0.index == index }) else { return }
        listeningSelection = index
        setCaption(listeningCorrect ? "找到了！跟着这幅图说一遍吧。" : "再听一遍，看看还有哪张图。")
        if !(isInCloudCall?() ?? false) { playCurrentOriginalAudio() }
    }

    func previousPage() {
        guard let book = activeBook else { return }
        switch stage {
        case .listen:
            goToPage(currentPageIndex)
        case .reading:
            guard currentPageIndex > 0 else { return }
            goToPage(currentPageIndex - 1)
        case .drill(let track, let idx):
            if isReview {
                if reviewNumber > 1 {
                    let previous = reviewQueue[reviewNumber - 2]
                    enterDrill(track: previous.track, index: previous.index)
                }
                return
            }
            if idx > 0 { enterDrill(track: track, index: idx - 1) }
            else if let prevTrack = previousNonEmptyTrack(before: track), let count = drillCount(for: prevTrack), count > 0 {
                enterDrill(track: prevTrack, index: count - 1)
            } else {
                goToPage(book.pages.count - 1, autoPlay: false)
            }
        case .finished:
            if let last = reviewQueue.last {
                enterDrill(track: last.track, index: last.index)
            } else if let lastTrack = DrillTrack.allCases.reversed().first(where: { (drillCount(for: $0) ?? 0) > 0 }),
               let count = drillCount(for: lastTrack) {
                enterDrill(track: lastTrack, index: count - 1)
            } else {
                goToPage(book.pages.count - 1, autoPlay: false)
            }
        }
    }

    func nextPage() {
        guard let book = activeBook else { return }
        switch stage {
        case .reading:
            if currentPageIndex + 1 < book.pages.count {
                goToPage(currentPageIndex + 1)
            } else {
                completeReadingPass(enterDrillsIfAvailable: !exercises.isEmpty)
            }
        case .listen(let index):
            if listeningPages.indices.contains(index + 1) { listen(at: index + 1) }
            else { goToPage(currentPageIndex) }
        case .drill:
            if !answered, let task = currentExercise, isReview || !passedDrillIDs.contains(task.id) {
                markExerciseForReview()
            }
            if isReview {
                if reviewNumber < reviewQueue.count {
                    let next = reviewQueue[reviewNumber]
                    enterDrill(track: next.track, index: next.index)
                } else {
                    finishDrillsAndCelebrate()
                }
            } else if let next = nextLessonExercise {
                enterDrill(track: next.track, index: next.index)
            } else {
                finishDrillsAndCelebrate()
            }
        case .finished:
            goToPage(0)
        }
    }

    // MARK: - Per-Page Original Audio & Default Follow-Read Prompt (PBK-003, PBK-004)
    private var currentOriginalClip: (url: URL, start: Double, end: Double)? {
        guard stage != .finished, let book = activeBook, book.audioAligned,
              let page = sourcePage, let start = page.audioStart, let end = page.audioEnd,
              page.hasAudioSlice, let url = book.audioURL else { return nil }
        return (url, start, end)
    }

    var canPlayCurrentOriginal: Bool { currentOriginalClip != nil }

    func playCurrentOriginalAudio(chainFollowReadPrompt: Bool = false) {
        guard activeBook != nil, stage != .finished else { return }
        stopAllMedia()
        guard let clip = currentOriginalClip else {
            finishOriginalAudio(played: false, prompt: chainFollowReadPrompt)
            return
        }
        let generation = mediaGeneration
        isPlayingOriginal = true
        statusHint = slowOriginalAudio ? "正在慢速播放英文原声…" : "正在播放英文原声…"
        let rate: Float = slowOriginalAudio ? 0.8 : 1.0
        audio.playSegment(url: clip.url, start: clip.start, end: clip.end, rate: rate) { [weak self] played in
            guard let self, self.mediaGeneration == generation, self.isPlayingOriginal else { return }
            self.isPlayingOriginal = false
            self.finishOriginalAudio(played: played, prompt: chainFollowReadPrompt)
        }
        // Listening to the demo in "自己读" records gentle 2-star growth practice (PBK-022/025).
        if currentReadDrill != nil && isPlayingOriginal { markExerciseForReview(limit: 2, hint: true) }
    }

    private func finishOriginalAudio(played: Bool, prompt: Bool) {
        statusHint = ""
        if !played { continuousPlay = false }
        switch stage {
        case .reading:
            if continuousPlay {
                scheduleContinuousAdvance(session: bookSessionID, page: currentPageIndex)
            } else if (prompt || !played), let page = currentPage {
                promptChildToFollowRead(page: page)
            }
        case .drill(.readAloud, _):
            waitingForFollowRead = !answered
            statusHint = answered ? "" : "听完了，自己读一遍吧"
        default: break
        }
        if !played {
            if case .listen = stage {
                goToPage(currentPageIndex, autoPlay: false)
                notice = "这次没能播放原句，我们先看绘本吧。"
            } else {
                statusHint = "这页没有可用的原声，可以看图练习哦。"
            }
        }
    }

    func chooseStudyWord(_ word: String, at index: Int? = nil) {
        guard let target = studyTarget, !studyWordFound else { return }
        studySelection = word
        studySelectionIndex = index
        if studyWordFound {
            setCaption("找到了！\(target.word)，就是「\(target.hintZh)」！", spoken: "找到啦，就是「\(target.hintZh)」！")
            if autoPlayOriginal && canPlayCurrentOriginal && !(isInCloudCall?() ?? false)
                && !isPreparingFollowRead && !isRecordingFollowRead && !isCheckingReadAloud && !isReplayingFollowRead {
                playCurrentOriginalAudio(chainFollowReadPrompt: false)
            }
        } else {
            setCaption("再听听原声，找一找「\(target.hintZh)」吧！", spoken: "再听听原声，找一找「\(target.hintZh)」吧！")
        }
    }

    private func promptChildToFollowRead(page: PictureBookPage) {
        waitingForFollowRead = true
        statusHint = page.role == "cover" ? "听书名，猜猜故事讲什么" : "看图听一听，也可以跟着读"
        let line = page.lilyGuide.trimmingCharacters(in: .whitespacesAndNewlines)
        if !line.isEmpty { setCaption(line) }
        guard autoLilyGuide, !(isInCloudCall?() ?? false) else { return }
        if !line.isEmpty {
            speakLily?(lilySpokenCaption)
        } else {
            speakLily?("轮到你啦，跟着读一遍吧！")
        }
    }

    func speakCurrentLilyGuide() {
        continuousPlay = false
        stopAllMedia()
        let line = lilyCaption.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = currentPage?.lilyGuide ?? ""
        let target = line.isEmpty ? fallback : line
        guard !target.isEmpty else { return }
        lilyCaption = target
        let spoken = lilySpokenCaption.trimmingCharacters(in: .whitespacesAndNewlines)
        let toSpeak = spoken.isEmpty ? Self.pureMandarinSpeech(target) : spoken
        guard !(isInCloudCall?() ?? false), !toSpeak.isEmpty else { return }
        statusHint = "莉莉正在陪你读…"
        speakLily?(toSpeak)
    }

    func lilySpeechDidFinish() {
        if statusHint == "莉莉正在陪你读…" { statusHint = "" }
    }

    private func setCaption(_ screen: String, spoken: String? = nil) {
        lilyCaption = screen
        lilySpokenCaption = Self.pureMandarinSpeech(spoken ?? screen)
    }

    /// Keeps Qwen3-TTS (language="Chinese") speaking warm, natural Mandarin without
    /// forcing it to pronounce isolated Latin letters or long English phrases (PBK-032).
    static func pureMandarinSpeech(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.unicodeScalars.contains(where: { ($0.value >= 0x41 && $0.value <= 0x5A) || ($0.value >= 0x61 && $0.value <= 0x7A) }) else {
            return trimmed
        }
        // Prefer a complete Chinese phrase over leaving a gap where the English appeared.
        if trimmed.contains("《"), trimmed.contains("书名") {
            return "看看封面，听听书名，跟着原声读一遍吧！"
        }
        if trimmed.contains("字母") {
            return "看一看书里的字母，听听它们怎么读。"
        }
        let phrase = #"[A-Za-z][A-Za-z0-9'’…\s.,!?\-]*"#
        let cleaned = trimmed
            .replacingOccurrences(of: #"用\s*…?"# + phrase, with: "用书里的句型", options: .regularExpression)
            .replacingOccurrences(of: #"说\s*"# + phrase, with: "说说书里的句子", options: .regularExpression)
        if cleaned.range(of: #"[A-Za-z]"#, options: .regularExpression) == nil { return cleaned }
        if let end = trimmed.firstIndex(where: { "。！？".contains($0) }) {
            let sentence = String(trimmed[...end])
            if sentence.range(of: #"[A-Za-z]"#, options: .regularExpression) == nil { return sentence }
        }
        return "看看画面，跟着原声读一遍吧！"
    }

    func toggleContinuousPlay() {
        guard stage == .reading, !(isInCloudCall?() ?? false) else { return }
        continuousPlay.toggle()
        if continuousPlay {
            waitingForFollowRead = false
            playCurrentOriginalAudio(chainFollowReadPrompt: false)
        } else {
            stopAllMedia()
        }
    }

    // MARK: - Local Read-Aloud Recording & Offline Word-by-Word Check (PBK-004, PBK-009)
    static func recordingSeconds(words: Int) -> Double {
        min(42, max(7, Double(words) * 1.15 + 2))
    }

    func toggleFollowRead() {
        guard !isPreparingFollowRead, currentReadDrill == nil || !answered else { return }
        if isRecordingFollowRead {
            finishFollowReadRecording()
            return
        }
        guard activeBook != nil, currentReadTargetSentence != nil else { return }
        guard !(isInCloudCall?() ?? false) else {
            notice = "正在和莉莉通话，直接开口读出来就行啦。"
            return
        }
        continuousPlay = false
        stopAllMedia()
        notice = ""
        followReadAudio = nil
        latestReadResult = nil
        guard let startLocalRecording else {
            notice = "本地录音暂时不可用。"
            return
        }
        let generation = mediaGeneration
        isPreparingFollowRead = true
        waitingForFollowRead = true
        statusHint = "正在准备录音…"
        let wordCount = ReadAloudEvaluator.displayTokens(in: currentReadTargetSentence ?? "").count
        let duration = Self.recordingSeconds(words: wordCount)
        followReadTask = Task { [weak self] in
            guard !Task.isCancelled, self?.mediaGeneration == generation else { return }
            do {
                try await startLocalRecording { [weak self] wavData in
                    Task { @MainActor in
                        guard let self, self.mediaGeneration == generation else { return }
                        self.handleFollowReadData(wavData)
                    }
                }
                guard !Task.isCancelled, self?.mediaGeneration == generation else { return }
                self?.isPreparingFollowRead = false
                self?.isRecordingFollowRead = true
                self?.statusHint = "现在开始读吧，读完点「读完啦」"
                try await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
                guard self?.mediaGeneration == generation else { return }
                self?.finishFollowReadRecording()
            } catch {
                guard !Task.isCancelled, let self, self.mediaGeneration == generation else { return }
                self.mediaGeneration = UUID()
                self.isPreparingFollowRead = false
                self.isRecordingFollowRead = false
                self.statusHint = ""
                self.notice = error.localizedDescription
            }
        }
    }

    func finishFollowReadRecording() {
        guard isRecordingFollowRead else { return }
        followReadTask?.cancel()
        followReadTask = nil
        isRecordingFollowRead = false
        statusHint = ""
        finishLocalRecording?()
    }

    private func handleFollowReadData(_ wavData: Data) {
        // Consume this recording exactly once, even if a late duplicate arrives.
        mediaGeneration = UUID()
        let generation = mediaGeneration
        followReadTask?.cancel()
        isPreparingFollowRead = false
        isRecordingFollowRead = false
        guard let targetSentence = currentReadTargetSentence, let book = activeBook else { return }
        guard RecordingBuffer.hasAudibleSpeech(in: wavData) else {
            followReadTask = nil
            statusHint = "这次没有录到声音"
            setCaption("刚才声音太小啦，靠近一点再读一遍吧！")
            if autoLilyGuide && !(isInCloudCall?() ?? false) { speakLily?(lilySpokenCaption) }
            return
        }
        followReadAudio = wavData
        requestedReplay = false

        var seen = Set<String>()
        let contextWords = ReadAloudEvaluator.displayTokens(in: targetSentence).map {
            $0.trimmingCharacters(in: .punctuationCharacters)
        }.filter { $0.count > 1 && seen.insert($0.lowercased()).inserted }

        isCheckingReadAloud = true
        statusHint = "莉莉正在听你读了哪些词…"

        followReadTask = Task { [weak self, englishRecognizer] in
            guard !Task.isCancelled, self?.mediaGeneration == generation else { return }
            let transcript = await englishRecognizer.recognizeEnglish(wavData: wavData, contextualWords: contextWords)
            guard !Task.isCancelled, let self, self.mediaGeneration == generation else { return }
            self.followReadTask = nil
            self.isCheckingReadAloud = false

            if let transcript {
                let result = ReadAloudEvaluator.evaluate(expected: targetSentence, heard: transcript)
                self.latestReadResult = result
                self.setCaption(result.feedbackZh, spoken: result.spokenFeedbackZh)
                if result.passed {
                    self.waitingForFollowRead = false
                    self.statusHint = self.currentReadDrill == nil ? "跟读过关啦！" : "这一页读完啦！"
                    self.celebrationStart = Date()
                    if case .reading = self.stage {
                        let page = self.currentPageIndex
                        self.persistProgress(for: book.id, pageIndex: page, incrementCompleted: false, quizDone: nil, passedPage: page)
                    } else if let drill = self.currentReadDrill {
                        let wholePage = self.sourcePage?.text == drill.sentence
                        self.completeCurrentExercise(passedPage: wholePage ? drill.pageIndex : nil)
                    }
                } else {
                    self.waitingForFollowRead = true
                    self.statusHint = "看着这一句，我们再试一次吧！"
                }
                if self.autoLilyGuide && !self.isReplayingFollowRead && !(self.isInCloudCall?() ?? false) {
                    self.speakLily?(result.spokenFeedbackZh)
                }
                return
            }

            self.statusHint = "这次没法核对单词，可以听听自己的录音"
            self.setCaption("听听自己读的，再对照书上的词吧。")
            if !self.requestedReplay { self.playFollowReadAudio(automatic: true) }
        }
    }

    func toggleFollowReadReplay() {
        if isReplayingFollowRead {
            followReadReplayID = nil
            audio.stop()
        } else {
            playFollowReadAudio(automatic: false)
        }
    }

    private func playFollowReadAudio(automatic: Bool) {
        guard let followReadAudio, currentReadTargetSentence != nil, !(isInCloudCall?() ?? false) else { return }
        // During checking, stopAllMedia would cancel the child's result.
        if continuousPlay || isPlayingOriginal {
            continuousPlay = false
            stopBookMedia()
        }
        stopLilySpeech?()
        if !automatic { requestedReplay = true }
        let id = UUID()
        followReadReplayID = id
        audio.playData(followReadAudio) { [weak self] finished in
            guard let self, self.followReadReplayID == id else { return }
            self.followReadReplayID = nil
            if !finished {
                self.statusHint = "这次录音没能播出来，可以再试一次"
            } else if automatic {
                self.statusHint = "自己听一听，试着对照书上的词"
                self.setCaption("敢开口读就很棒！你还想再试一次吗？")
                if self.autoLilyGuide && !(self.isInCloudCall?() ?? false) { self.speakLily?(self.lilySpokenCaption) }
            }
        }
    }

    // MARK: - 3-Part Mastery Drills (Read Aloud -> Word Spelling -> Sentence Building)
    func startDrills(track: DrillTrack? = nil) {
        guard let drills = activeDrills, !drills.isEmpty else { return }
        reviewQueue = []
        reviewSuccesses = []
        reviewScores = [:]
        resuming = false
        if track == nil, let key = practice.resumeKey, let task = exercises.first(where: { $0.key == key }) {
            resuming = true
            enterDrill(track: task.track, index: task.index)
            return
        }
        if let track, (drillCount(for: track) ?? 0) > 0 {
            enterDrill(track: track, index: 0)
            return
        }
        if let firstTrack = DrillTrack.allCases.first(where: { (drillCount(for: $0) ?? 0) > 0 }) {
            enterDrill(track: firstTrack, index: 0)
        }
    }

    func drillCount(for track: DrillTrack) -> Int? {
        guard let drills = activeDrills else { return nil }
        switch track {
        case .readAloud: return drills.readAloud.count
        case .wordSpelling: return drills.wordSpelling.count
        case .sentenceBuild: return drills.sentenceBuilding.count
        }
    }

    private func previousNonEmptyTrack(before track: DrillTrack) -> DrillTrack? {
        DrillTrack.allCases.reversed().first { $0.rawValue < track.rawValue && (drillCount(for: $0) ?? 0) > 0 }
    }

    private func completeReadingPass(enterDrillsIfAvailable: Bool) {
        guard let book = activeBook else { return }
        stopAllMedia()
        resetPageReadState()
        persistProgress(for: book.id, pageIndex: book.pages.count - 1, incrementCompleted: true, quizDone: nil, passedPage: nil)
        celebrationStart = Date()
        if enterDrillsIfAvailable && !exercises.isEmpty {
            startDrills()
        } else {
            stage = .finished
            setCaption(book.closingGuide)
            notifyContext()
            if autoLilyGuide && !(isInCloudCall?() ?? false) { speakLily?(lilySpokenCaption) }
        }
    }

    func enterDrill(track: DrillTrack, index: Int) {
        guard let count = drillCount(for: track), index >= 0, index < count else { return }
        stopAllMedia()
        continuousPlay = false
        stage = .drill(track, index)
        answered = false
        earnedStars = 0
        resetPageReadState()
        waitingForFollowRead = track == .readAloud
        spellingFeedback = nil
        sentenceSlotChecks = []
        sentencePassed = false
        sentenceTypedInput = ""
        notice = ""
        celebrationStart = nil
        if isReview, let task = currentExercise {
            reviewScores.removeValue(forKey: task.key)
            reviewSuccesses.remove(task.key)
        }
        if !isReview, let task = currentExercise {
            var plan = practice
            plan.resumeKey = task.key
            savePractice(plan)
        }
        switch track {
        case .readAloud:
            guard let item = currentReadDrill else { return }
            setCaption(item.promptZh)
        case .wordSpelling:
            guard let item = currentWordSpellDrill else { return }
            setupWordSpelling(item)
            let count = item.word.filter(\.isLetter).count
            setCaption(item.word.contains("-") ? "一共 \(count) 个字母，记得加上连字符哦。" : "看图，把空格里的词拼出来吧！一共 \(count) 个字母。")
        case .sentenceBuild:
            guard let item = currentSentenceDrill else { return }
            setupSentenceBuild(item)
            setCaption(item.hintZh)
        }
        if let clue { setCaption(clue, spoken: spokenClue) }
        notifyContext()
        if !(isInCloudCall?() ?? false) {
            if track == .readAloud { return }
            if autoPlayOriginal && canPlayCurrentOriginal { playCurrentOriginalAudio() }
            else if autoLilyGuide { speakLily?(lilySpokenCaption) }
        }
    }

    private func markExerciseForReview(limit: Int? = nil, hint: Bool = false) {
        guard let task = currentExercise, !answered else { return }
        var plan = practice
        let now = practiceClock()
        if let limit {
            plan.results[task.key, default: .init()].applyLimit(limit, at: now, hint: hint)
        }
        plan.results[task.key, default: .init()].needsPractice(at: now)
        plan.results[task.key]?.lastReview = isReview ? now : nil
        savePractice(plan)
    }

    private func completeCurrentExercise(passedPage: Int? = nil) {
        guard let task = currentExercise, !answered else { return }
        earnedStars = starLimit
        answered = true
        passedDrillIDs.insert(task.id)
        if isReview { reviewScores[task.key] = earnedStars }
        var plan = practice
        plan.results[task.key, default: .init()].succeed(at: practiceClock(), stars: earnedStars)
        if earnedStars == BookPractice.maxStars {
            plan.results[task.key]?.lastReview = nil
            if isReview { reviewSuccesses.insert(task.key) }
        }
        if !isReview || plan.resumeKey == task.key {
            let remaining = exercises.filter { plan.results[$0.key]?.completed != true }
            // A completed answer is saved immediately, even if the child leaves before tapping Next.
            let tail = exercises.drop(while: { $0 != task }).dropFirst()
            plan.resumeKey = (tail.first { remaining.contains($0) } ?? remaining.first)?.key
        }
        savePractice(plan, passedPage: passedPage)
    }

    private func savePractice(_ practice: BookPractice, updateRecency: Bool = true, passedPage: Int? = nil) {
        guard let book = activeBook else { return }
        var record = progress(for: book.id)
        var plan = practice
        plan.total = exercises.count
        record.practice = plan
        if plan.finished { record.quizCompleted = true }
        if let page = passedPage, !record.readPassedPages.contains(page) {
            record.readPassedPages.append(page)
            record.readPassedPages.sort()
        }
        save(record, updateRecency: updateRecency && !isReview)
    }

    // MARK: Word Spelling Mechanics
    private func setupWordSpelling(_ item: PictureBookWordSpellDrill) {
        let chars = Array(item.word.lowercased())
        var tiles = chars.enumerated().map { LetterTile(id: $0.offset, letter: $0.element, used: false) }
        tiles = deterministicScramble(tiles, seed: item.id + item.word) { arr in
            String(arr.map(\.letter)) == item.word.lowercased()
        }
        letterBank = tiles
        typedLetters = []
        spellingFeedback = nil
    }

    private func recordSpellingMistake(for item: PictureBookWordSpellDrill) {
        guard let task = currentExercise, !answered else { return }
        let now = practiceClock()
        var plan = practice
        if item.word.filter(\.isLetter).count >= 6, starLimit == BookPractice.maxStars,
           plan.results[task.key]?.firstSlipDate.map({ Calendar.current.isDate($0, inSameDayAs: now) }) != true {
            plan.results[task.key, default: .init()].firstSlipDate = now
            savePractice(plan)
        } else {
            markExerciseForReview(limit: 2)
        }
    }

    func tapLetterTile(id: Int) {
        guard let item = currentWordSpellDrill, spellingFeedback != .passed else { return }
        guard let idx = letterBank.firstIndex(where: { $0.id == id && !$0.used }) else { return }
        let targetChars = Array(item.word.lowercased())
        let slot = typedLetters.count
        guard slot < targetChars.count else { return }
        let picked = letterBank[idx]
        if picked.letter == targetChars[slot] {
            letterBank[idx].used = true
            typedLetters.append(picked)
            spellingFeedback = nil
            if typedLetters.count == targetChars.count {
                spellingFeedback = .passed
                completeCurrentExercise()
                celebrationStart = Date()
                setCaption("太棒啦！单词 \(item.word) 拼得完全正确！", spoken: "太棒啦！这个单词拼得完全正确！")
                confirmAnswer()
            }
        } else {
            recordSpellingMistake(for: item)
            spellingFeedback = .wrongLetter(picked.letter)
            setCaption("第 \(slot + 1) 个字母不是 \(picked.letter) 哦，换个字母试试吧！", spoken: "这个字母不太对哦，换一个试试吧！")
        }
    }

    func handleSpellingKey(_ character: Character) {
        guard character.isASCII else { return }
        let low = Character(String(character).lowercased())
        guard low.isASCII && (low.isLetter || (low == "-" && currentWordSpellDrill?.word.contains("-") == true)) else { return }
        if let tile = letterBank.first(where: { !$0.used && $0.letter == low }) {
            tapLetterTile(id: tile.id)
        } else if let item = currentWordSpellDrill, spellingFeedback != .passed {
            recordSpellingMistake(for: item)
            spellingFeedback = .wrongLetter(low)
            setCaption("单词里下一个字母不是 \(low) 哦，看看下面的字母砖块吧！", spoken: "下一个字母不是这个哦，看看下面的字母块吧！")
        }
    }

    func backspaceSpelling() {
        guard spellingFeedback != .passed, let last = typedLetters.popLast() else { return }
        if let idx = letterBank.firstIndex(where: { $0.id == last.id }) {
            letterBank[idx].used = false
        }
        spellingFeedback = nil
    }

    func requestClue() {
        guard !answered, !usedHint, currentWordSpellDrill != nil || currentSentenceDrill != nil else { return }
        markExerciseForReview(limit: 2, hint: true)
        if let clue {
            setCaption(clue, spoken: spokenClue)
            if autoLilyGuide { speakCurrentLilyGuide() }
        }
    }

    // MARK: Sentence Building Mechanics
    private func setupSentenceBuild(_ item: PictureBookSentenceDrill) {
        var tiles = item.words.enumerated().map { WordTile(id: $0.offset, word: $0.element, used: false) }
        tiles = deterministicScramble(tiles, seed: item.id + item.sentence) { arr in
            arr.map { $0.word.lowercased() } == item.words.map { $0.lowercased() }
        }
        wordBank = tiles
        placedWords = []
        sentenceSlotChecks = []
        sentencePassed = false
        sentenceTypedInput = ""
    }

    func tapWordTile(id: Int) {
        guard let item = currentSentenceDrill, !sentencePassed else { return }
        guard let idx = wordBank.firstIndex(where: { $0.id == id && !$0.used }) else { return }
        wordBank[idx].used = true
        placedWords.append(wordBank[idx])
        sentenceSlotChecks = []
        if placedWords.count == item.words.count {
            checkBuiltSentence()
        }
    }

    func removePlacedWord(at slotIndex: Int) {
        guard !sentencePassed, placedWords.indices.contains(slotIndex) else { return }
        let removed = placedWords.remove(at: slotIndex)
        if let idx = wordBank.firstIndex(where: { $0.id == removed.id }) {
            wordBank[idx].used = false
        }
        sentenceSlotChecks = []
    }

    func checkBuiltSentence() {
        guard let item = currentSentenceDrill, !sentencePassed else { return }
        let checks = item.words.enumerated().map { idx, expected in
            idx < placedWords.count && placedWords[idx].word.lowercased() == expected.lowercased()
        }
        sentenceSlotChecks = checks
        if checks.count == item.words.count && checks.allSatisfy({ $0 }) {
            markSentenceDrillPassed(item)
        } else {
            let hint = "差一点点，点掉橙色的词，再排一排吧！"
            markExerciseForReview(limit: 2)
            setCaption(hint)
            if autoLilyGuide { speakCurrentLilyGuide() }
        }
    }

    func checkTypedSentence() {
        guard let item = currentSentenceDrill, !sentencePassed else { return }
        // Only punctuation and case are optional for writing. ASR variants are for speech.
        func written(_ word: String) -> String {
            word.lowercased().replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: ".,!?“”‘’\""))
        }
        let typedTokens = ReadAloudEvaluator.displayTokens(in: sentenceTypedInput).map(written)
        let targetTokens = item.words.map(written)
        let checks = targetTokens.enumerated().map { idx, expected in
            idx < typedTokens.count && typedTokens[idx] == expected
        }
        sentenceSlotChecks = checks
        if typedTokens.count == targetTokens.count && checks.allSatisfy({ $0 }) {
            markSentenceDrillPassed(item)
        } else {
            let hint = "再核对一下单词顺序和拼写吧！"
            markExerciseForReview(limit: 2)
            setCaption(hint)
            if autoLilyGuide { speakCurrentLilyGuide() }
        }
    }

    private func markSentenceDrillPassed(_ item: PictureBookSentenceDrill) {
        sentencePassed = true
        completeCurrentExercise()
        celebrationStart = Date()
        setCaption("太厉害啦！整句话 \(item.sentence) 拼得完全正确！", spoken: "太厉害啦！整句话拼得完全正确！")
        confirmAnswer()
    }

    private func confirmAnswer() {
        guard !(isInCloudCall?() ?? false) else { return }
        if canPlayCurrentOriginal { playCurrentOriginalAudio() }
        else if autoLilyGuide { speakCurrentLilyGuide() }
    }

    private func finishDrillsAndCelebrate() {
        guard let book = activeBook else { return }
        stopAllMedia()
        resetPageReadState()
        if !isReview {
            var plan = practice
            plan.resumeKey = exercises.first { plan.results[$0.key]?.completed != true }?.key
            savePractice(plan)
        }
        stage = .finished
        let earned = isReview ? reviewSuccesses.count == reviewQueue.count : practice.finished
        celebrationStart = earned ? Date() : nil
        let summaryText = isReview
            ? (earned ? "这几题都自己做出来啦！" : "还想再试试吗？等会儿也可以接着练。")
            : book.learningPath.activity
        setCaption(summaryText)
        notifyContext()
        if autoLilyGuide && !(isInCloudCall?() ?? false) { speakLily?(lilySpokenCaption) }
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
            // Swapping equal ends (e.g. mom) can still reveal the answer.
            // A one-place rotation changes every sequence with distinct values.
            let first = copy.removeFirst()
            copy.append(first)
        }
        return copy
    }

    /// Immediately yields book audio/recording when a duplex voice call starts or detects user speech (PBK-008).
    func pauseForCallActivity() {
        continuousPlay = false
        stopBookMedia()
    }

    func stopAllMedia() {
        stopBookMedia()
        if !(isInCloudCall?() ?? false) { stopLilySpeech?() }
    }

    private func stopBookMedia() {
        mediaGeneration = UUID()
        autoAdvanceTask?.cancel()
        autoAdvanceTask = nil
        followReadTask?.cancel()
        followReadTask = nil
        if isPreparingFollowRead || isRecordingFollowRead {
            isPreparingFollowRead = false
            isRecordingFollowRead = false
            cancelLocalRecording?()
        }
        followReadReplayID = nil
        audio.stop()
        isPlayingOriginal = false
        isCheckingReadAloud = false
        statusHint = ""
    }

    private func resetPageReadState() {
        followReadAudio = nil
        studySelection = nil
        studySelectionIndex = nil
        waitingForFollowRead = false
        latestReadResult = nil
        recordingLevel = 0
    }

    private func enterCurrentPage(autoPlay: Bool) {
        guard let page = currentPage else { return }
        if autoPlay && !(isInCloudCall?() ?? false) {
            playCurrentOriginalAudio(chainFollowReadPrompt: true)
        } else {
            // Keep the study prompt visible even when autoplay is off.
            promptChildToFollowRead(page: page)
        }
    }

    private func scheduleContinuousAdvance(session: UUID, page: Int) {
        autoAdvanceTask?.cancel()
        autoAdvanceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled, let self, self.bookSessionID == session,
                  self.currentPageIndex == page, self.continuousPlay, let book = self.activeBook else { return }
            if page + 1 < book.pages.count {
                self.goToPage(page + 1, autoPlay: true)
            } else {
                self.continuousPlay = false
                self.completeReadingPass(enterDrillsIfAvailable: false)
            }
        }
    }

    private func persistProgress(for bookID: String, pageIndex: Int, incrementCompleted: Bool, quizDone: Bool?, passedPage: Int?) {
        var record = progress(for: bookID)
        record.lastPageIndex = pageIndex
        if incrementCompleted { record.completedCount += 1 }
        if let quizDone { record.quizCompleted = record.quizCompleted || quizDone }
        if let passedPage, !record.readPassedPages.contains(passedPage) {
            record.readPassedPages.append(passedPage)
            record.readPassedPages.sort()
        }
        save(record)
    }

    private func save(_ value: PictureBookProgress, updateRecency: Bool = true) {
        var record = value
        if updateRecency {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            record.lastReadAt = formatter.string(from: practiceClock())
        }
        progressByID[record.bookID] = record
        do { try store.saveBookProgress(record) }
        catch { notice = "进度暂时没存好，请稍后再试。" }
    }

    private func notifyContext() {
        onContextChanged?(currentContext)
    }
}
