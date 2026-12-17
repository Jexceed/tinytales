import Foundation

/// The printed page and answer identify a task even if the lesson is reordered.
/// Display IDs (r1, w1, …) are only meaningful within the open lesson.
struct BookExercise: Equatable {
    var track: PictureBookReader.DrillTrack
    var index: Int
    var id: String
    var pageIndex: Int
    var key: String

    init(_ track: PictureBookReader.DrillTrack, _ index: Int, _ id: String, _ page: Int, _ text: String) {
        self.track = track
        self.index = index
        self.id = id
        pageIndex = page
        key = "\(track.rawValue)/\(page)/\(PlayfulPalette.fnv1a(text.lowercased()))"
    }
}

extension PictureBookDrills {
    var exercises: [BookExercise] {
        var result = readAloud.enumerated().map { i, item in
            BookExercise(.readAloud, i, item.id, item.pageIndex, item.sentence)
        }
        for (i, item) in wordSpelling.enumerated() {
            if let page = item.pageIndex {
                result.append(BookExercise(.wordSpelling, i, item.id, page, item.sentence + "|" + item.word))
            }
        }
        for (i, item) in sentenceBuilding.enumerated() {
            result.append(BookExercise(.sentenceBuild, i, item.id, item.pageIndex, item.sentence))
        }
        return result
    }
}

struct BookPractice: Codable, Equatable {
    static let maxStars = 3

    struct Result: Codable, Equatable {
        var completed = false
        var interval = 0
        var due: Date?
        var lastReview: Date?
        // Optional so records from before PBK-025 decode without invented scores.
        var bestStars: Int?
        var pendingLimit: Int?
        var pendingLimitDate: Date?
        var hintUsed: Bool?
        var firstSlipDate: Date?

        func effectiveLimit(at date: Date) -> Int {
            guard let pendingLimit else { return BookPractice.maxStars }
            if let pendingLimitDate, !Calendar.current.isDate(pendingLimitDate, inSameDayAs: date) {
                return BookPractice.maxStars
            }
            return min(BookPractice.maxStars, max(1, pendingLimit))
        }

        func hasUsedHint(at date: Date) -> Bool {
            guard hintUsed == true else { return false }
            if let pendingLimitDate, !Calendar.current.isDate(pendingLimitDate, inSameDayAs: date) {
                return false
            }
            return true
        }

        mutating func applyLimit(_ limit: Int, at date: Date, hint: Bool = false) {
            hintUsed = hint || hasUsedHint(at: date)
            pendingLimit = min(effectiveLimit(at: date), max(1, limit))
            pendingLimitDate = date
        }

        mutating func needsPractice(at date: Date) {
            interval = 0
            due = date
        }

        mutating func succeed(at date: Date, stars: Int) {
            let earned = min(BookPractice.maxStars, max(1, stars))
            completed = true
            bestStars = max(bestStars ?? 0, earned)
            pendingLimit = nil
            pendingLimitDate = nil
            hintUsed = nil
            firstSlipDate = nil
            if earned < BookPractice.maxStars {
                needsPractice(at: date)
                return
            }
            // Replaying an easy item early cannot exhaust its future reviews.
            let days = [1, 3, 7]
            guard due.map({ $0 <= date }) ?? true else { return }
            guard interval < days.count else {
                due = nil
                return
            }
            let calendar = Calendar.current
            due = calendar.date(byAdding: .day, value: days[interval], to: calendar.startOfDay(for: date))
            interval += 1
        }
    }

    var results: [String: Result] = [:]
    var resumeKey: String?
    var total = 0
    let starScale = BookPractice.maxStars
    // Immutable, keyed by the original task. Reconciling a new edition never drops old marks.
    let fiveStarResults: [String: Result]?
    var completed: Int { results.values.filter(\.completed).count }
    var finished: Bool { total > 0 && completed == total }
    var scoredCount: Int { results.values.filter { ($0.bestStars ?? 0) > 0 }.count }

    enum CodingKeys: String, CodingKey {
        case results, resumeKey, total, starScale, fiveStarResults
    }

    init() { fiveStarResults = nil }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var decodedResults = try c.decodeIfPresent([String: Result].self, forKey: .results) ?? [:]
        resumeKey = try c.decodeIfPresent(String.self, forKey: .resumeKey)
        total = try c.decodeIfPresent(Int.self, forKey: .total) ?? 0
        let decodedScale = try c.decodeIfPresent(Int.self, forKey: .starScale)
        if decodedScale == nil || decodedScale == 5 {
            fiveStarResults = decodedResults.isEmpty ? nil : decodedResults
            for key in decodedResults.keys {
                if let oldBest = decodedResults[key]?.bestStars {
                    decodedResults[key]?.bestStars = oldBest <= 0 ? 0 : (oldBest >= 5 ? 3 : 2)
                }
                if let oldLimit = decodedResults[key]?.pendingLimit {
                    if oldLimit <= 3 { decodedResults[key]?.hintUsed = true }
                    decodedResults[key]?.pendingLimit = oldLimit >= 5 ? 3 : 2
                    // Before PBK-025 gained a separate timestamp, asking for help made the task due immediately.
                    let original = fiveStarResults?[key]
                    decodedResults[key]?.pendingLimitDate = original?.due ?? original?.lastReview
                }
            }
        } else {
            fiveStarResults = try c.decodeIfPresent([String: Result].self, forKey: .fiveStarResults)
        }
        results = decodedResults
    }

    static func rating(_ sum: Int, scored: Int, total: Int) -> Int {
        guard scored > 0, total > 0, sum > 0 else { return 0 }
        let threshold = maxStars * total - (total >= 6 ? 1 : 0)
        if scored == total && sum >= threshold { return maxStars }
        return min(maxStars - 1, max(1, (sum + scored / 2) / scored))
    }

    var stars: Int {
        let sum = results.values.reduce(0) { $0 + ($1.bestStars ?? 0) }
        return Self.rating(sum, scored: scoredCount, total: total)
    }

    func stars(for tasks: [BookExercise]) -> Int {
        let scored = tasks.filter { (results[$0.key]?.bestStars ?? 0) > 0 }
        let sum = scored.reduce(0) { $0 + (results[$1.key]?.bestStars ?? 0) }
        return Self.rating(sum, scored: scored.count, total: tasks.count)
    }

    func completedCount(for tasks: [BookExercise]) -> Int {
        tasks.filter { results[$0.key]?.completed == true }.count
    }

    mutating func reconcile(_ exercises: [BookExercise]) {
        let keys = Set(exercises.map(\.key))
        let wasFinished = finished
        results = results.filter { keys.contains($0.key) }
        if (resumeKey.map { !keys.contains($0) } ?? false) || (wasFinished && completed < exercises.count) {
            resumeKey = exercises.first { results[$0.key]?.completed != true }?.key
        }
        total = exercises.count
    }

    func dueKeys(at date: Date) -> [String] {
        results.filter { $0.value.due.map { $0 <= date } == true }.sorted { a, b in
            // Defer items just tried in a review, including microphone tasks
            // the child cannot do now. Keep them available after the others.
            if a.value.lastReview != b.value.lastReview {
                return (a.value.lastReview ?? .distantPast) < (b.value.lastReview ?? .distantPast)
            }
            if (a.value.interval == 0) != (b.value.interval == 0) { return a.value.interval == 0 }
            if a.value.due != b.value.due { return (a.value.due ?? date) < (b.value.due ?? date) }
            return a.key < b.key
        }.map(\.key)
    }
}

struct BookReview: Identifiable {
    var book: PictureBookSummary
    var id: String { book.id }
    var count: Int
    var weak: Bool
    var due: Date
    var lastReview: Date?
}

extension PictureBookReader {
    var courseOrder: [PictureBookSummary] {
        levelBooks.sorted { $0.learningPath.position < $1.learningPath.position }
    }

    var recommendedBook: PictureBookSummary? {
        courseOrder.first { (progressByID[$0.id]?.completedCount ?? 0) == 0 }
    }

    var nextLesson: PictureBookSummary? {
        guard let current = activeBook, let index = courseOrder.firstIndex(where: { $0.id == current.id }) else { return nil }
        let others = courseOrder.dropFirst(index + 1) + courseOrder.prefix(index)
        return others.first { (progressByID[$0.id]?.completedCount ?? 0) == 0 }
    }

    var dueReviews: [BookReview] {
        let now = practiceClock()
        return levelBooks.compactMap { book -> BookReview? in
            guard let practice = progressByID[book.id]?.practice else { return nil }
            let keys = practice.dueKeys(at: now)
            guard let first = keys.first, let result = practice.results[first], let due = result.due else { return nil }
            return BookReview(book: book, count: keys.count, weak: result.interval == 0, due: due, lastReview: result.lastReview)
        }.sorted {
            if $0.lastReview != $1.lastReview {
                return ($0.lastReview ?? .distantPast) < ($1.lastReview ?? .distantPast)
            }
            if $0.weak != $1.weak { return $0.weak }
            return $0.due < $1.due
        }
    }

    var sourcePage: PictureBookPage? {
        if case .listen(let index) = stage {
            return listeningPages.indices.contains(index) ? listeningPages[index] : nil
        }
        guard let exercise = currentExercise else { return currentPage }
        return activeBook?.pages.first { $0.index == exercise.pageIndex }
    }

    var exerciseAudioLabel: String {
        let text = currentReadDrill?.sentence ?? currentWordSpellDrill?.sentence ?? currentSentenceDrill?.sentence
        return text == sourcePage?.text ? "听原句" : "听整页"
    }

    var currentExercise: BookExercise? {
        guard case .drill(let track, let index) = stage else { return nil }
        return exercises.first { $0.track == track && $0.index == index }
    }

    var practice: BookPractice {
        guard let book = activeBook else { return BookPractice() }
        return progressByID[book.id]?.practice ?? BookPractice()
    }

    var starLimit: Int {
        guard let task = currentExercise else { return BookPractice.maxStars }
        return practice.results[task.key]?.effectiveLimit(at: practiceClock()) ?? BookPractice.maxStars
    }

    var usedHint: Bool {
        guard !answered, let task = currentExercise else { return false }
        return practice.results[task.key]?.hasUsedHint(at: practiceClock()) ?? false
    }

    var clue: String? {
        guard usedHint else { return nil }
        if let word = currentWordSpellDrill?.word {
            if word.count < 4 { return "慢慢听原声的开头和结尾，试着拼出来吧！" }
            return "第一个字母是 \(word.prefix(1).uppercased())，试着自己拼完吧！"
        }
        if let item = currentSentenceDrill, let first = item.words.first {
            if item.words.count < 3 {
                return "慢慢听原句，听听哪个词先说出来！"
            }
            let length = first.filter(\.isLetter).count
            return item.punctuation == "?" ? "这是个问句，开头的词有 \(length) 个字母。" : "找一找，开头的词有 \(length) 个字母。"
        }
        return nil
    }

    var spokenClue: String? {
        guard usedHint else { return nil }
        if let word = currentWordSpellDrill?.word {
            if word.count < 4 { return "慢慢听原声的开头和结尾，试着拼出来吧！" }
            return "看看画面上的开头字母提示，试着自己拼完吧！"
        }
        if let item = currentSentenceDrill {
            return item.punctuation == "?" ? "这是个问句，先找出排在最前面的词吧！" : "听一听原句，先找到排在最前面的词吧！"
        }
        return nil
    }

    var reviewStars: Int { reviewStars(for: reviewQueue) }

    func reviewStars(for tasks: [BookExercise]) -> Int {
        let scores = tasks.compactMap { reviewScores[$0.key] }
        return BookPractice.rating(scores.reduce(0, +), scored: scores.count, total: tasks.count)
    }

    struct FiveStarGrade: Identifiable {
        let id: String
        let title: String
        let stars: Int
    }

    var fiveStarGrades: [FiveStarGrade] {
        guard let original = practice.fiveStarResults else { return [] }
        return original.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.compactMap { key in
            guard let stars = original[key]?.bestStars, (1...5).contains(stars) else { return nil }
            let title: String
            if let task = exercises.first(where: { $0.key == key }) {
                title = "\(task.track.name) · 第 \(task.index + 1) 题"
            } else {
                let parts = key.split(separator: "/")
                if parts.count >= 2, let trackID = Int(parts[0]), let track = DrillTrack(rawValue: trackID),
                   let page = Int(parts[1]) {
                    title = "\(track.name) · 原第 \(page) 页"
                } else {
                    title = "旧题"
                }
            }
            return FiveStarGrade(id: key, title: title, stars: stars)
        }
    }

    var studyTarget: PictureBookWordSpellDrill? {
        guard stage == .reading else { return nil }
        return activeDrills?.wordSpelling.first { $0.pageIndex == currentPageIndex }
    }

    var studyWordFound: Bool {
        guard let studySelection, let target = studyTarget else { return false }
        return studySelection.trimmingCharacters(in: .punctuationCharacters).lowercased() == target.word.lowercased()
    }

    var reviewCount: Int { practice.dueKeys(at: practiceClock()).count }
    var isReview: Bool { !reviewQueue.isEmpty }
    var reviewNumber: Int {
        guard let exercise = currentExercise, let i = reviewQueue.firstIndex(of: exercise) else { return 0 }
        return i + 1
    }

    var nextLessonExercise: BookExercise? {
        guard let task = currentExercise, let i = exercises.firstIndex(of: task) else { return nil }
        let plan = practice
        return exercises.dropFirst(i + 1).first { !resuming || plan.results[$0.key]?.completed != true }
    }

    var nextActionLabel: String {
        if !answered { return "跳过" }
        if isReview { return reviewNumber == reviewQueue.count ? "看结果" : "下一题" }
        guard let exercise = currentExercise, let next = nextLessonExercise?.track else { return "看结果" }
        return next == exercise.track ? "下一题" : (next == .wordSpelling ? "去拼单词" : "去拼句子")
    }
}

// PBK-020/021: one shelf per level. Book numbers identify the original edition;
// the course sequence is only used inside a unit.
enum BookShelfScope: Hashable {
    case recommended
    case unit(String)
    case wholeLevel
    case review
}

enum BookReadFilter: String, CaseIterable {
    case all = "全部"
    case unread = "还没读"
    case read = "读过的"
}

struct BookShelfSection {
    let units: [String]
    let activeUnit: String?
    let completed: Int
    let count: Int
    let featured: PictureBookSummary?
    let books: [PictureBookSummary]
}

extension PictureBookSummary {
    static func code(level: String, order: Int) -> String { level + String(format: "%02d", order) }
    var bookCode: String { Self.code(level: level, order: order) }
}

extension PictureBookReader {
    var shelfBadge: String {
        if let book = activeBook { return PictureBookSummary.code(level: book.level, order: book.order) }
        if shelfPresented { return "Level \(selectedLevel)" }
        return "\(summaries.count)本"
    }

    var isSearchingShelf: Bool { !shelfSearch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var shelfSection: BookShelfSection {
        let ordered = courseOrder
        var seen = Set<String>()
        let units = ordered.map { $0.learningPath.unit }.filter { seen.insert($0).inserted }
        let candidate = continueReadingCandidate
        let unit: String?
        switch shelfScope {
        case .wholeLevel, .review: unit = nil
        case .unit(let name) where units.contains(name): unit = name
        default: unit = candidate?.learningPath.unit ?? units.first
        }

        let group = unit.map { name in ordered.filter { $0.learningPath.unit == name } } ?? levelBooks
        let completed = group.filter { (progressByID[$0.id]?.completedCount ?? 0) > 0 }.count
        let featured: PictureBookSummary?
        var books: [PictureBookSummary]
        if isSearchingShelf {
            featured = nil
            books = filteredSummaries
        } else if shelfReadFilter != .all {
            featured = nil
            books = group.filter { book in
                let read = (progressByID[book.id]?.completedCount ?? 0) > 0
                return read == (shelfReadFilter == .read)
            }
        } else {
            featured = unit != nil && candidate?.learningPath.unit == unit ? candidate : nil
            books = group.filter { $0.id != featured?.id }
        }
        return BookShelfSection(units: units, activeUnit: unit, completed: completed, count: group.count,
                                featured: featured, books: books)
    }
}
