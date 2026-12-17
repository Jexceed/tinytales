import Foundation
import CoreGraphics

// PBK-010. The page is the source of truth for all three exercises, including old imports.
extension PictureBook {
    // The reading view keeps the full original. Hide printed captions in exercises,
    // including the labels inside the photos in the face lesson.
    func illustrationArea(for file: String, width: Int, height: Int) -> CGRect {
        let w = CGFloat(width), h = CGFloat(height)
        let page = pages.first { $0.image == file }
        // Labels in these illustrations sit inside the picture, outside the
        // typeset caption area. Show the depicted object in the exercise.
        switch (id, page?.index) {
        case ("raz-a-12", 1): return CGRect(x: 0.20*w, y: 0.10*h, width: 0.70*w, height: 0.51*h)
        case ("raz-a-12", 3): return CGRect(x: 0.20*w, y: 0.08*h, width: 0.70*w, height: 0.61*h)
        case ("raz-a-12", 5): return CGRect(x: 0.20*w, y: 0.26*h, width: 0.70*w, height: 0.47*h)
        case ("raz-d-51", 3): return CGRect(x: 0.52*w, y: 0.20*h, width: 0.45*w, height: 0.50*h)
        case ("raz-d-51", 4): return CGRect(x: 0.45*w, y: 0.40*h, width: 0.45*w, height: 0.30*h)
        case ("raz-d-51", 5): return CGRect(x: 0.52*w, y: 0.35*h, width: 0.46*w, height: 0.35*h)
        case ("raz-d-87", 1): return CGRect(x: 0.21*w, y: 0.32*h, width: 0.72*w, height: 0.28*h)
        case ("raz-d-87", 2): return CGRect(x: 0.04*w, y: 0.04*h, width: 0.81*w, height: 0.58*h)
        case ("raz-d-87", 7): return CGRect(x: 0.19*w, y: 0.27*h, width: 0.76*w, height: 0.28*h)
        default: break
        }
        let x = max(0, page?.illustrationLeft ?? 0)
        let y = max(0, page?.illustrationTop ?? 0)
        let right = min(1, page?.illustrationRight ?? 1)
        let bottom = min(1, page?.illustrationBottom ?? 0.76)
        guard right > x, bottom > y else { return .zero }
        let area = CGRect(x: x*w, y: y*h, width: (right-x)*w, height: (bottom-y)*h)
        guard let index = page?.index, let trim = Self.labelTrims[id]?[index] else { return area }
        return CGRect(x: area.minX + trim.left * area.width, y: area.minY + trim.top * area.height,
                      width: (trim.right - trim.left) * area.width, height: (trim.bottom - trim.top) * area.height)
    }

    // PBK-015/024. Some illustrations include labels, speech bubbles, packaging
    // or signs that spell out the answer. Fractions are relative to the printed
    // illustration, after the ordinary caption crop. The original page is intact.
    private typealias Trim = (left: CGFloat, top: CGFloat, right: CGFloat, bottom: CGFloat)
    private static let labelTrims: [String: [Int: Trim]] = [
        "raz-a-05": [6: (0, 0, 1, 0.52)],
        "raz-a-12": [2: (0, 0.30, 1, 0.82), 4: (0, 0, 1, 0.82), 6: (0, 0, 1, 0.86), 7: (0, 0, 1, 0.86)],
        "raz-b-37": [2: (0.32, 0, 1, 1)],
        "raz-b-57": [1: (0, 0, 0.73, 1), 2: (0.25, 0, 1, 1), 5: (0, 0, 0.74, 1), 6: (0, 0, 0.67, 1)],
        "raz-b-94": [4: (0, 0.29, 1, 1)],
        "raz-c-18": [2: (0.20, 0, 1, 1), 8: (0, 0, 1, 0.76)],
        "raz-c-71": [4: (0, 0.38, 1, 1), 7: (0, 0, 0.7, 1)],
        "raz-c-95": [2: (0, 0, 1, 0.67), 3: (0, 0, 1, 0.68), 5: (0, 0, 1, 0.68),
                     6: (0, 0.32, 1, 1), 7: (0, 0, 1, 0.69)],
        "raz-d-51": [6: (0.45, 0.37, 1, 1), 7: (0.45, 0.44, 1, 1)],
        "raz-d-52": [7: (0, 0.35, 1, 1)],
        "raz-d-87": [3: (0, 0, 1, 0.5), 6: (0, 0, 1, 0.89)]
    ]

    // A tighter crop would remove the subject itself on these pages. Keep
    // the picture recognisable, and cover just the printed clue in the view.
    private static let printedLabels: [String: [Int: [Trim]]] = [
        "raz-a-06": [5: [(0.47, 0.23, 0.63, 0.30)]],
        "raz-a-11": [5: [(0.12, 0.26, 0.27, 0.38)]],
        "raz-b-03": [4: [(0.08, 0.88, 0.28, 0.96)], 5: [(0.69, 0.35, 0.93, 0.46)],
                     6: [(0.57, 0.24, 0.85, 0.35)], 7: [(0.36, 0.10, 0.54, 0.20)],
                     8: [(0.08, 0.27, 0.31, 0.37)], 9: [(0.70, 0.66, 0.90, 0.74)]],
        "raz-b-13": [4: [(0.27, 0.50, 0.46, 0.58)]],
        "raz-b-27": [2: [(0.40, 0.53, 0.55, 0.60)]],
        "raz-b-30": [7: [(0.41, 0.39, 0.69, 0.48)], 9: [(0.38, 0.31, 0.73, 0.42)]],
        "raz-b-52": [7: [(0.43, 0.17, 0.65, 0.35)]],
        "raz-b-84": [3: [(0.43, 0.68, 0.72, 0.90)], 5: [(0.37, 0.43, 0.63, 0.54)]],
        "raz-c-05": [2: [(0.46, 0.23, 0.70, 0.39)]],
        "raz-d-06": [5: [(0.47, 0.27, 0.55, 0.37), (0.38, 0.60, 0.46, 0.69)],
                     6: [(0.27, 0.58, 0.50, 0.67), (0.74, 0.60, 0.82, 0.69)]],
        "raz-d-24": [4: [(0.24, 0.45, 0.37, 0.52)], 6: [(0, 0.29, 0.31, 0.40)],
                     7: [(0.34, 0.61, 0.70, 0.68)], 8: [(0.47, 0.47, 0.60, 0.54)],
                     9: [(0.15, 0.09, 0.92, 0.29), (0.33, 0.39, 0.57, 0.48)]],
        "raz-d-37": [4: [(0.30, 0.74, 0.56, 0.98)], 6: [(0.27, 0.79, 0.55, 0.94)]],
        "raz-d-67": [2: [(0.25, 0.06, 0.43, 0.26)], 7: [(0.16, 0.68, 0.29, 0.82), (0.63, 0.68, 0.74, 0.80)]]
    ]

    func exerciseIllustration(_ source: CGImage, file: String) -> CGImage? {
        let area = illustrationArea(for: file, width: source.width, height: source.height)
        guard let picture = source.cropping(to: area) else { return nil }
        guard let index = pages.first(where: { $0.image == file })?.index,
              let labels = Self.printedLabels[id]?[index] else { return picture }
        guard let canvas = CGContext(data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8,
                                     bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let w = CGFloat(picture.width), h = CGFloat(picture.height)
        canvas.draw(picture, in: CGRect(x: 0, y: 0, width: w, height: h))
        canvas.setFillColor(red: 1, green: 0.94, blue: 0.71, alpha: 1)
        for label in labels {
            let rect = CGRect(x: w * label.left, y: h * (1 - label.bottom),
                              width: w * (label.right - label.left), height: h * (label.bottom - label.top))
            let radius = min(rect.width, rect.height) * 0.18
            canvas.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            canvas.fillPath()
        }
        return canvas.makeImage()
    }

    mutating func prepareLesson() {
        let notes = RAZLesson.find(id)
        if let notes {
            titleZh = notes.title
            let goal = notes.goal.hasPrefix("我会") ? String(notes.goal.dropFirst(2)) : notes.goal
            openingGuide = "今天读《\(notes.title)》。我们一起学着\(goal)。"
            closingGuide = notes.activity
            if pages.first?.role == "cover" { pages[0].lilyGuide = openingGuide }
        }
        pages = lessonPages
        let built = buildLesson(from: pages)
        drills = built
        let alternateMeanings = levelAPlan == nil ? [:] : LevelA.alternateMeanings[order] ?? [:]
        // Old word lists sometimes cross a book boundary, or link "pen" to "pencil".
        // Keep only entries that belong to this book and repair the printed page number.
        let sentences = pages.filter { $0.role == "story" }.map {
            (page: $0.bookPage, words: LessonText.words($0.text))
        }
        var seen = Set<String>()
        vocabulary = vocabulary.compactMap { item in
            let key = item.word.lowercased()
            let phrase = key.split(separator: " ").map(String.init)
            guard !phrase.isEmpty, seen.insert(key).inserted,
                  let match = sentences.first(where: { $0.words.contains(phrase) }) else { return nil }
            let hint = alternateMeanings[key] ?? built.wordSpelling.first { $0.word == key }?.hintZh ?? item.zh
            return PictureBookVocab(word: item.word, zh: hint == LessonText.fallbackHint ? item.zh : hint, page: match.page)
        }
        for i in pages.indices where pages[i].role == "story" {
            if let notes {
                pages[i].cloudHint = "这本书的目标是「\(notes.goal)」。围绕这一页的图和原句帮助孩子。"
            }
            if let target = built.wordSpelling.first(where: { $0.pageIndex == pages[i].index }),
               target.hintZh != LessonText.fallbackHint {
                let prompts = [
                    "找一找，哪个词是「\(target.hintZh)」？",
                    "看看画面，点一点「\(target.hintZh)」吧！",
                    "这一页里，哪个词表示「\(target.hintZh)」呢？",
                    "听完原声，找出「\(target.hintZh)」试试看！"
                ]
                pages[i].lilyGuide = prompts[(i - 1) % prompts.count]
            } else if levelAPlan != nil || notes != nil {
                pages[i].lilyGuide = ["听一听，图里有什么呀？", "看看这幅图，有什么新发现？", "猜猜接下来会发生什么？"][i % 3]
            }
        }
    }

    private var levelAPlan: [LessonLine.Target]? {
        id == String(format: "raz-a-%02d", order) ? LevelA.targets[order] : nil
    }

    var lessonDrills: PictureBookDrills { buildLesson(from: lessonPages) }

    private var lessonPages: [PictureBookPage] {
        // New editions separate the print area at import. A story can legitimately
        // end in its own title, so only clean running headers on legacy pages.
        if RAZLesson.find(id) != nil { return pages }
        return pages.map { page in
            guard page.role == "story" else { return page }
            let text = LessonText.cleaned(page.text, title: title)
            guard page.text != text else { return page }
            var result = page
            result.text = text
            result.visualCue = page.visualCue.replacingOccurrences(of: page.text, with: text)
            result.cloudHint = page.cloudHint.replacingOccurrences(of: page.text, with: text)
            result.lilyGuide = page.lilyGuide.replacingOccurrences(of: page.text, with: text)
            return result
        }
    }

    var focusTargets: [RAZLesson.Target]? { RAZLesson.find(id)?.targets ?? levelAPlan }

    var spellingTargets: [RAZLesson.Target] {
        (focusTargets ?? []) + RAZSpelling.targets(id: id, order: order)
    }

    private func buildLesson(from pages: [PictureBookPage]) -> PictureBookDrills {
        let plan = spellingTargets
        var lesson = PictureBookDrills(readAloud: [], wordSpelling: [], sentenceBuilding: [])
        var seenPages = Set<Int>()
        var lines = [LessonLine]()
        for page in pages where page.role == "story" && page.isPureEnglishDisplayText {
            // Reading follows the whole page, including recurring refrains. Labels
            // and open blanks cannot be checked against a complete recording.
            let text = page.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.contains("_"), !text.contains(" ."), !LessonText.words(text).isEmpty,
                  text.contains(where: { ".!?".contains($0) }) || text.first?.isUppercase == true,
                  seenPages.insert(page.index).inserted else { continue }
            lesson.readAloud.append(PictureBookReadDrill(
                id: "r\(lesson.readAloud.count + 1)", pageIndex: page.index,
                sentence: page.text, image: page.image, audioStart: page.audioStart, audioEnd: page.audioEnd,
                promptZh: "这次自己读，读完这一页就好"
            ))
            var source = page
            let word = plan.first { $0.page == page.index }?.word
            guard let sentence = LessonText.exerciseSentence(text, word: word)
                ?? LessonText.exerciseSentence(text, word: nil) else { continue }
            source.text = sentence
            if let line = LessonLine(source) { lines.append(line) }
        }
        let frequent = Set(highFrequencyWords.compactMap { LessonText.words($0).first })
        let chosen = LessonLine.targets(in: lines, plan: plan, frequent: frequent, allowFallback: focusTargets == nil)
        let focus = Set(focusTargets?.map(\.page) ?? [])
        var representatives = Set<[String]>()
        // Give the original teaching pages priority when the same line recurs.
        let selected = lines.filter { focus.contains($0.page.index) } + lines.filter { !focus.contains($0.page.index) }
        let sentencePages = Set(selected.filter { $0.words.count >= 2 && representatives.insert($0.tokens).inserted }
            .prefix(3).map { $0.page.index })
        for line in lines {
            let page = line.page
            if let target = chosen[page.index] {
                lesson.wordSpelling.append(PictureBookWordSpellDrill(
                    id: "w\(lesson.wordSpelling.count + 1)", word: target.word, hintZh: target.hint,
                    image: page.image, pageIndex: page.index, sentence: page.text,
                    audioStart: page.audioStart, audioEnd: page.audioEnd
                ))
            }
            guard sentencePages.contains(page.index) else { continue }
            let hint = line.tokens.contains("not") ? "这次要说相反的意思，记得加上否定词哦！"
                : (line.punctuation == "?" ? "这是个问题，哪个词要排在最前面？" : "把单词排成刚才读过的那句话吧！")
            lesson.sentenceBuilding.append(PictureBookSentenceDrill(
                id: "s\(lesson.sentenceBuilding.count + 1)", pageIndex: page.index, sentence: page.text,
                words: line.words, punctuation: line.punctuation, image: page.image,
                audioStart: page.audioStart, audioEnd: page.audioEnd, hintZh: hint
            ))
        }
        return lesson
    }
}

extension PictureBookWordSpellDrill {
    var maskedSentence: String {
        let slots = LessonText.wordRanges(sentence).filter { sentence[$0].lowercased() == word.lowercased() }
        guard let slot = slots.first else { return sentence }
        if slots.count > 1 {
            // One response even when the sentence repeats a word. Stop at
            // the first blank so the rest of the prompt never gives it away.
            return String(sentence[..<slot.lowerBound]) + "____ …"
        }
        return sentence.replacingCharacters(in: slot, with: "____")
    }
}

private struct LessonLine {
    let page: PictureBookPage
    let tokens: [String]
    let words: [String]
    let punctuation: String

    typealias Target = RAZLesson.Target

    static func targets(in lines: [LessonLine], plan: [Target], frequent: Set<String>, allowFallback: Bool) -> [Int: Target] {
        var chosen = [Int: Target]()
        var used = Set<String>()
        var prompts = Set<[String]>()
        func eligible(_ word: String, in line: LessonLine, explicit: Bool = false) -> Bool {
            let count = line.tokens.filter { $0 == word }.count
            return !used.contains(word) && !prompts.contains(line.tokens)
                && (count == 1 || (explicit && count > 1))
        }

        // An explicit page target may be a short direction or a familiar word
        // being taught here (e.g. "fast"). Never auto-pick such a word.
        for target in plan {
            guard let line = lines.first(where: { $0.page.index == target.page }),
                  chosen[target.page] == nil, eligible(target.word, in: line, explicit: true) else { continue }
            chosen[target.page] = target
            used.insert(target.word)
            prompts.insert(line.tokens)
        }
        if !allowFallback { return chosen }

        // Other books and editions use the words that change from page to page.
        // Repetitive sentence frames are practised when the child builds the sentence.
        let distinct = Set(lines.map(\.tokens))
        let frequency = distinct.reduce(into: [String: Int]()) { counts, line in
            for token in Set(line) { counts[token, default: 0] += 1 }
        }
        for line in lines where chosen[line.page.index] == nil {
            let word = line.tokens.reversed().first { word in
                let count = frequency[word, default: 0]
                return (3...12).contains(word.count) && word.allSatisfy { $0.isLetter && $0.isASCII }
                    && !frequent.contains(word) && !LessonText.functionWords.contains(word)
                    && (count == 1 || count * 2 < distinct.count) && eligible(word, in: line)
            }
            guard let word else { continue }
            chosen[line.page.index] = (line.page.index, word, LessonText.fallbackHint)
            used.insert(word)
            prompts.insert(line.tokens)
        }
        return chosen
    }

    init?(_ page: PictureBookPage) {
        // Label-only diagrams and open blanks are for reading together, not dictation.
        guard page.role == "story", page.isPureEnglishDisplayText,
              let last = page.text.last, !page.text.contains("_"), !page.text.contains(" .") else { return nil }
        let punctuated = ".!?".contains(last)
        guard punctuated || page.text.contains(where: { ".!?".contains($0) }) || page.text.first?.isUppercase == true else { return nil }
        punctuation = punctuated ? String(last) : ""
        let body = page.text.dropLast(punctuated ? 1 : 0)
        words = body.split(whereSeparator: \.isWhitespace).map(String.init)
        tokens = LessonText.words(page.text)
        guard !tokens.isEmpty, tokens.count == words.count else { return nil }
        self.page = page
    }
}

private enum LessonText {
    static let fallbackHint = "拼出空格里的词"
    static let functionWords: Set<String> = [
        "a", "an", "the", "and", "but", "this", "these", "that", "those", "here", "there",
        "who", "what", "where", "when", "why", "which", "how", "her", "his", "she", "him",
        "you", "your", "they", "them", "their", "our", "was", "were", "are", "been",
        "have", "has", "had", "does", "did", "can", "could", "will", "would", "should",
        "for", "with", "from", "not", "some", "all", "too", "very", "into", "about", "like"
    ]
    // Retain apostrophes and hyphens so part of a longer word never becomes an answer.
    private static let wordPattern = try! NSRegularExpression(pattern: #"[\p{L}\p{N}]+(?:['’-][\p{L}\p{N}]+)*"#)

    static func wordRanges(_ text: String) -> [Range<String.Index>] {
        wordPattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text) }
    }

    static func words(_ text: String) -> [String] {
        wordRanges(text).map { text[$0].lowercased() }
    }

    // Preserve punctuation and quoted dialogue, and keep a proper noun such
    // as "Mr. Lee" together. Never cut a word out of a different sentence.
    private static let sentenceBreak = try! NSRegularExpression(
        pattern: #"(?<!Mr\.)(?<!Mrs\.)(?<!Ms\.)(?<!Dr\.)(?<=[.!?])\s+(?=[“\"‘'A-Z0-9])|(?<=[.!?][”\"])\s+(?=[“\"‘'A-Z0-9])"#
    )

    static func exerciseSentence(_ text: String, word: String?) -> String? {
        let fullRange = NSRange(text.startIndex..., in: text)
        let parts = sentenceBreak.stringByReplacingMatches(in: text, range: fullRange, withTemplate: "\n")
        return parts.components(separatedBy: "\n").first { sentence in
            let tokens = words(sentence)
            guard tokens.count > 1 || (word != nil && tokens.count == 1) else { return false }
            return word.map { tokens.contains($0) } ?? true
        }
    }

    static func cleaned(_ source: String, title: String) -> String {
        var text = source.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        // OCR sometimes attaches a fleck immediately after the sentence's end mark.
        if let end = text.lastIndex(where: { ".!?".contains($0) }),
           text[text.index(after: end)...].allSatisfy({ "*\"".contains($0) }) {
            text = String(text[...end])
        }
        // A running title may be joined to the sentence on odd PDF pages.
        if let mark = text.firstIndex(where: { ".!?".contains($0) }),
           mark != text.index(before: text.endIndex),
           words(String(text[text.index(after: mark)...])) == words(title) {
            text = String(text[...mark])
        }
        // Small labels from the picture sometimes precede the printed sentence.
        // Only drop these when the exact label words also appear inside it.
        if let start = text.firstIndex(where: \.isUppercase), start > text.startIndex,
           text[text.index(before: start)].isWhitespace {
            let labels = words(String(text[..<start]))
            let body = String(text[start...])
            if !labels.isEmpty && Set(labels).isSubset(of: Set(words(body))) { text = body }
        }
        return text
    }
}

// Teaching choices use the local page index (cover = 0), an exact spelling and a
// short cue. No sentences or media are stored here. Pair opposites and vary the
// sentence pattern where possible. Pronoun Q&A in lesson 62 needs just one noun.
private enum LevelA {
    static let alternateMeanings = [
        31: ["orange": "橙色的"], 35: ["orange": "橙色"], 41: ["fish": "钓鱼"],
        63: ["orange": "橙色的"], 69: ["orange": "橙色的"], 82: ["bike": "骑自行车"]
    ]
    static let targets: [Int: [LessonLine.Target]] = [
        1: [(1, "potato", "土豆"), (4, "corn", "玉米"), (7, "carrots", "胡萝卜（好几根）")],
        2: [(1, "park", "公园"), (4, "zoo", "动物园"), (7, "room", "房间")],
        3: [(1, "tree", "树"), (3, "city", "城市"), (8, "home", "家")],
        4: [(2, "pear", "梨"), (5, "apple", "苹果"), (8, "fruit", "水果")],
        5: [(2, "bed", "床"), (3, "desk", "书桌"), (5, "books", "几本书")],
        6: [(1, "bus", "公交车"), (2, "train", "火车"), (8, "home", "家")],
        7: [(1, "kitten", "小猫"), (2, "puppy", "小狗"), (7, "lamb", "小羊羔")],
        8: [(1, "dogs", "小狗们"), (4, "cats", "小猫们"), (7, "pigs", "小猪们")],
        9: [(1, "curly", "卷卷的"), (6, "short", "短的"), (7, "long", "长的")],
        10: [(1, "run", "跑"), (2, "jump", "跳"), (6, "climb", "攀爬")],
        11: [(3, "boat", "小船"), (4, "car", "小汽车"), (6, "bike", "自行车")],
        12: [(1, "eye", "眼睛"), (3, "ear", "耳朵"), (5, "nose", "鼻子")],
        13: [(1, "foot", "脚"), (2, "leg", "腿"), (5, "hand", "手")],
        14: [(1, "shirt", "衬衫"), (2, "pants", "裤子"), (4, "socks", "袜子")],
        15: [(3, "ruler", "尺子"), (4, "eraser", "橡皮"), (9, "hug", "拥抱")],
        16: [(1, "one", "一"), (2, "two", "二"), (3, "three", "三")],
        17: [(1, "clap", "拍手"), (2, "snap", "打响指"), (4, "tap", "轻敲")],
        18: [(2, "hot", "热的"), (3, "cold", "冷的"), (4, "food", "食物")],
        19: [(1, "jump", "跳"), (3, "swim", "游泳"), (6, "sit", "坐下")],
        20: [(3, "birds", "小鸟们"), (4, "bees", "蜜蜂们"), (7, "dig", "挖土")],
        21: [(1, "fog", "雾"), (4, "rain", "雨"), (6, "sun", "太阳")],
        22: [(1, "eyes", "眼睛"), (4, "hands", "双手"), (7, "frog", "青蛙")],
        23: [(1, "lions", "狮子们"), (5, "bears", "熊"), (6, "apes", "猿")],
        24: [(1, "bugs", "小虫子们"), (3, "frogs", "青蛙们"), (8, "pond", "池塘")],
        25: [(3, "down", "向下"), (6, "open", "打开的"), (7, "closed", "关上的")],
        26: [(1, "happy", "开心的"), (2, "sad", "难过的"), (7, "mad", "生气的")],
        27: [(1, "penny", "一美分硬币"), (5, "dollar", "一美元"), (8, "money", "钱")],
        28: [(2, "pencils", "几支铅笔"), (3, "ruler", "尺子"), (8, "lunch", "午餐")],
        29: [(4, "four", "四"), (5, "five", "五"), (6, "six", "六")],
        30: [(2, "bear", "熊"), (4, "fish", "鱼"), (7, "bee", "蜜蜂")],
        31: [(1, "red", "红色的"), (2, "green", "绿色的"), (3, "yellow", "黄色的")],
        32: [(1, "tree", "树"), (3, "rabbit", "兔子"), (5, "fox", "狐狸")],
        33: [(1, "ball", "球"), (3, "food", "食物"), (4, "water", "水")],
        34: [(2, "soft", "柔软的"), (6, "ears", "耳朵"), (7, "feet", "双脚")],
        35: [(1, "blue", "蓝色"), (5, "pink", "粉色"), (8, "gold", "金色")],
        36: [(3, "wet", "湿的"), (4, "old", "旧的"), (6, "shiny", "亮闪闪的")],
        37: [(3, "eats", "吃东西"), (6, "runs", "奔跑"), (8, "sleeps", "睡觉")],
        38: [(1, "one", "一"), (5, "five", "五"), (7, "seven", "七")],
        39: [(5, "poppies", "罂粟花"), (6, "roses", "玫瑰花"), (8, "flowers", "花朵")],
        40: [(1, "hop", "单脚跳"), (7, "spin", "转圈"), (8, "dance", "跳舞")],
        41: [(1, "float", "漂浮"), (5, "dive", "跳水"), (6, "swim", "游泳")],
        42: [(2, "small", "小的"), (3, "red", "红色的"), (4, "green", "绿色的")],
        43: [(1, "bed", "床"), (2, "hat", "帽子"), (6, "cat", "猫")],
        44: [(1, "sour", "酸的"), (2, "sweet", "甜的"), (8, "good", "好闻的")],
        45: [(1, "ships", "大船"), (5, "gold", "金子"), (8, "sea", "大海")],
        46: [(2, "mix", "搅拌"), (3, "pour", "倒入"), (4, "bake", "烘烤")],
        47: [(1, "mall", "商场"), (6, "bags", "购物袋"), (8, "toys", "玩具")],
        48: [(2, "hungry", "饿了"), (6, "full", "吃饱了"), (7, "sleepy", "困了")],
        49: [(1, "fast", "快"), (2, "slow", "慢"), (7, "fall", "摔倒")],
        50: [(3, "banana", "香蕉"), (5, "nuts", "坚果"), (6, "candy", "糖果")],
        51: [(3, "sunny", "阳光灿烂的"), (4, "stormy", "有暴风雨的"), (5, "starry", "布满星星的")],
        52: [(1, "fish", "鱼"), (4, "bird", "鸟"), (5, "boat", "小船")],
        53: [(1, "run", "跑"), (3, "swim", "游泳"), (8, "win", "获胜")],
        54: [(1, "room", "房间"), (4, "shoe", "鞋子"), (5, "hand", "手")],
        55: [(2, "rain", "雨"), (3, "wind", "风"), (5, "music", "音乐")],
        56: [(1, "dogs", "小狗们"), (2, "cats", "小猫们"), (7, "books", "书本")],
        57: [(2, "hold", "抱着"), (4, "feed", "喂食"), (7, "kiss", "亲一亲")],
        58: [(2, "push", "推"), (4, "lift", "举起"), (6, "pull", "拉")],
        59: [(2, "hat", "帽子"), (5, "dog", "狗"), (7, "candy", "糖果")],
        60: [(1, "street", "街道"), (4, "ice", "冰"), (5, "water", "水")],
        61: [(1, "push", "推一下"), (4, "kick", "踢一下"), (7, "pull", "拉一下")],
        62: [(8, "dog", "小狗")],
        63: [(1, "white", "白色的"), (7, "red", "红色的"), (8, "black", "黑色的")],
        64: [(1, "flags", "旗子"), (3, "hats", "帽子"), (5, "drums", "鼓")],
        65: [(1, "house", "房子"), (2, "door", "门"), (4, "kitchen", "厨房")],
        66: [(2, "trunk", "后备箱"), (4, "wheels", "车轮"), (7, "seats", "座位")],
        67: [(1, "circle", "圆形"), (4, "oval", "椭圆形"), (5, "star", "星形")],
        68: [(2, "nose", "鼻子"), (3, "eyes", "眼睛"), (7, "tail", "尾巴")],
        69: [(1, "green", "绿色的"), (4, "blue", "蓝色的"), (9, "gray", "灰色的")],
        70: [(1, "sun", "太阳"), (4, "rain", "雨"), (7, "rainbow", "彩虹")],
        71: [(1, "big", "大的"), (2, "small", "小的"), (5, "fluffy", "毛茸茸的")],
        72: [(2, "plate", "盘子"), (4, "fork", "叉子"), (6, "spoon", "勺子")],
        73: [(1, "dog", "小狗"), (4, "mom", "妈妈"), (5, "dad", "爸爸")],
        74: [(1, "cook", "做饭"), (2, "swim", "游泳"), (7, "paint", "画画")],
        75: [(1, "leaves", "树叶"), (4, "birds", "小鸟们"), (5, "corn", "玉米")],
        76: [(3, "sour", "酸的"), (4, "sweet", "甜的"), (6, "spicy", "辣的")],
        77: [(1, "house", "房子"), (4, "duck", "鸭子"), (8, "castle", "城堡")],
        78: [(3, "furry", "毛茸茸的"), (5, "shiny", "亮闪闪的"), (7, "striped", "有条纹的")],
        79: [(1, "inside", "在里面"), (2, "outside", "在外面"), (6, "behind", "在后面")],
        80: [(1, "hard", "硬的"), (2, "soft", "软的"), (8, "warm", "暖和的")],
        81: [(1, "draw", "画画"), (2, "cook", "做饭"), (3, "sing", "唱歌")],
        82: [(1, "bake", "烘焙"), (6, "walk", "散步"), (8, "hug", "拥抱")],
        83: [(1, "space", "太空"), (3, "robots", "机器人"), (5, "food", "食物")],
        84: [(2, "pool", "游泳池"), (5, "beach", "海滩"), (8, "bed", "床")],
        85: [(2, "bats", "蝙蝠"), (4, "webs", "蜘蛛网"), (6, "fog", "雾")],
        86: [(1, "turkey", "火鸡"), (2, "stuffing", "馅料"), (7, "pie", "馅饼")],
        87: [(1, "star", "星星"), (2, "bell", "铃铛"), (4, "tree", "树")],
        88: [(4, "brush", "画笔"), (5, "pencil", "铅笔"), (6, "pen", "钢笔")],
        89: [(1, "noisy", "吵闹的"), (2, "quiet", "安静的"), (4, "loud", "大声的")],
        90: [(3, "carry", "搬运"), (4, "count", "数一数"), (7, "cook", "煮熟")],
        91: [(1, "shiny", "亮闪闪的"), (5, "neat", "整齐的"), (6, "dirty", "脏的")],
        92: [(1, "city", "城市"), (2, "street", "街道"), (4, "door", "门")],
        93: [(1, "round", "圆的"), (2, "square", "方的"), (3, "wooden", "木制的")],
        94: [(1, "face", "脸"), (2, "cat", "猫"), (5, "bat", "蝙蝠")],
        95: [(2, "babies", "宝宝们"), (3, "toys", "玩具"), (4, "pets", "宠物")],
        96: [(2, "rolls", "滚动"), (3, "spins", "旋转"), (5, "flies", "飞起来")],
        97: [(2, "onions", "洋葱"), (4, "carrots", "胡萝卜"), (7, "cheese", "奶酪")],
        98: [(1, "house", "房子"), (4, "mask", "面具"), (7, "treat", "小零食")],
        99: [(1, "big", "大的"), (2, "small", "小的"), (5, "bumpy", "凹凸不平的")]
    ]
}
