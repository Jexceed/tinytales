import Foundation
import AVFoundation

private final class BookGuideSynthesizer: AVSpeechSynthesizer {
    var lines: [String] = []
    override func speak(_ utterance: AVSpeechUtterance) { lines.append(utterance.speechString) }
}

@MainActor private final class FakeBookAudio: PictureBookAudioPlaying {
    struct PlayCall: Equatable {
        var url: URL
        var start: Double?
        var end: Double?
    }
    private(set) var isPlaying = false
    var plays: [PlayCall] = []
    var dataPlays: [Data] = []
    var stopCount = 0
    private(set) var activeCompletion: (@MainActor (Bool) -> Void)?

    func playSegment(url: URL, start: Double?, end: Double?, onFinish: @escaping @MainActor (Bool) -> Void) {
        stop()
        isPlaying = true
        plays.append(PlayCall(url: url, start: start, end: end))
        activeCompletion = onFinish
    }

    func playData(_ data: Data, onFinish: @escaping @MainActor (Bool) -> Void) {
        stop()
        isPlaying = true
        dataPlays.append(data)
        activeCompletion = onFinish
    }

    func finishCurrent(normally: Bool = true) {
        guard isPlaying else { return }
        isPlaying = false
        let cb = activeCompletion
        activeCompletion = nil
        cb?(normally)
    }

    func stop() {
        stopCount += 1
        if isPlaying {
            isPlaying = false
            let cb = activeCompletion
            activeCompletion = nil
            cb?(false)
        }
    }
}

@MainActor private final class FakeEnglishRecognizer: EnglishReadAloudRecognizing {
    var nextTranscript: String?
    var receivedContexts: [[String]] = []
    init(_ transcript: String? = nil) { self.nextTranscript = transcript }
    func recognizeEnglish(wavData: Data, contextualWords: [String]) async -> String? {
        receivedContexts.append(contextualWords)
        return nextTranscript
    }
}

private func makeSyntheticBooksRoot() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-books-fixture-\(UUID().uuidString)", isDirectory: true)
    let setDir = root.appendingPathComponent("raz-a", isDirectory: true)
    try FileManager.default.createDirectory(at: setDir, withIntermediateDirectories: true)

    let pngBytes = try artworkFixtureData()
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

    let b1Dir = setDir.appendingPathComponent("fx-a-01", isDirectory: true)
    try FileManager.default.createDirectory(at: b1Dir, withIntermediateDirectories: true)
    for name in ["p01.jpg", "p03.jpg", "p04.jpg", "p06.jpg"] {
        try pngBytes.write(to: b1Dir.appendingPathComponent(name))
    }
    try Data("ID3fake".utf8).write(to: b1Dir.appendingPathComponent("audio.mp3"))

    let b1 = PictureBook(
        id: "fx-a-01", series: "RAZ", level: "A", order: 1,
        title: "Garden Veggies", titleZh: "花园蔬菜", textType: "Nonfiction",
        focusQuestion: "What are some vegetables?", bookSummary: "Introduces garden vegetables.",
        highFrequencyWords: ["this", "is", "are"],
        vocabulary: [
            PictureBookVocab(word: "potato", zh: "土豆", page: 3),
            PictureBookVocab(word: "broccoli", zh: "西兰花", page: 4),
            PictureBookVocab(word: "corn", zh: "玉米", page: 6)
        ],
        audioFile: "audio.mp3", audioAligned: true, coverImage: "p01.jpg",
        openingGuide: "今天我们一起看《Garden Veggies》，花园蔬菜！先跟着读一遍书名吧！",
        closingGuide: "太棒啦！完成《Garden Veggies》的阅读与读写拼练习啦！",
        phonicsTip: "注意听 vegetable 开头的 /v/ 音！",
        pages: [
            PictureBookPage(index: 0, bookPage: 1, role: "cover", image: "p01.jpg", text: "Garden Veggies", audioStart: 0.0, audioEnd: 1.4, visualCue: "一篮新鲜蔬菜", lilyGuide: "今天我们一起看《Garden Veggies》，花园蔬菜！先跟着读一遍书名吧！", autoGuide: true, cloudHint: "封面热身：聊蔬菜经验"),
            PictureBookPage(index: 1, bookPage: 3, role: "story", image: "p03.jpg", text: "This is a potato.", audioStart: 3.5, audioEnd: 7.0, visualCue: "一颗黄皮土豆", lilyGuide: "圆圆的小土豆！轮到你啦，跟着读一遍：This is a potato.", autoGuide: true, cloudHint: "土豆页面提示"),
            PictureBookPage(index: 2, bookPage: 4, role: "story", image: "p04.jpg", text: "This is broccoli.", audioStart: 9.2, audioEnd: 12.4, visualCue: "一朵绿色西兰花", lilyGuide: "绿油油的西兰花像绿色小树！来跟着读一遍：This is broccoli.", autoGuide: true, cloudHint: "对比土豆与西兰花"),
            PictureBookPage(index: 3, bookPage: 6, role: "story", image: "p06.jpg", text: "This is corn.", audioStart: 19.3, audioEnd: 21.6, visualCue: "一根金黄玉米", lilyGuide: "金黄色的甜玉米！跟着读一遍：This is corn.", autoGuide: true, cloudHint: "玉米季节讨论")
        ],
        quiz: [],
        drills: PictureBookDrills(
            readAloud: [
                PictureBookReadDrill(id: "r1", pageIndex: 1, sentence: "This is a potato.", image: "p03.jpg", audioStart: 3.5, audioEnd: 7.0, promptZh: "看着小土豆，大声读出这一句吧！")
            ],
            wordSpelling: [
                PictureBookWordSpellDrill(id: "w1", word: "corn", hintZh: "玉米", image: "p06.jpg", pageIndex: 3, sentence: "This is corn.", audioStart: 19.3, audioEnd: 21.6)
            ],
            sentenceBuilding: [
                PictureBookSentenceDrill(id: "s1", pageIndex: 1, sentence: "This is a potato.", words: ["This", "is", "a", "potato"], punctuation: ".", image: "p03.jpg", audioStart: 3.5, audioEnd: 7.0, hintZh: "听原声，拼出「这是一个土豆」吧！")
            ]
        )
    )
    try encoder.encode(b1).write(to: b1Dir.appendingPathComponent("book.json"))

    let b2Dir = setDir.appendingPathComponent("fx-a-02", isDirectory: true)
    try FileManager.default.createDirectory(at: b2Dir, withIntermediateDirectories: true)
    try pngBytes.write(to: b2Dir.appendingPathComponent("p01.jpg"))
    let b2 = PictureBook(
        id: "fx-a-02", series: "RAZ", level: "A", order: 2,
        title: "Sunny Park", titleZh: "阳光公园", textType: "Fiction",
        focusQuestion: "Where do we go?", bookSummary: "A trip to the park.",
        highFrequencyWords: ["I", "go"], vocabulary: [],
        audioFile: nil, audioAligned: false, coverImage: "p01.jpg",
        openingGuide: "一起去阳光公园逛逛！", closingGuide: "读完啦！", phonicsTip: "",
        pages: [
            PictureBookPage(index: 0, bookPage: 1, role: "cover", image: "p01.jpg", text: "Sunny Park", audioStart: nil, audioEnd: nil, visualCue: "阳光公园", lilyGuide: "今天看《Sunny Park》，阳光公园！", autoGuide: true, cloudHint: "公园热身")
        ],
        quiz: [],
        drills: nil
    )
    try encoder.encode(b2).write(to: b2Dir.appendingPathComponent("book.json"))

    let badDir = setDir.appendingPathComponent("fx-a-99-broken", isDirectory: true)
    try FileManager.default.createDirectory(at: badDir, withIntermediateDirectories: true)
    try Data("{broken json".utf8).write(to: badDir.appendingPathComponent("book.json"))

    let catalog = PictureBookCatalog(version: 1, series: "RAZ", level: "A", generatedAt: "2026-12-07T00:00:00Z", books: [
        PictureBookSummary(id: "fx-a-02", series: "RAZ", level: "A", order: 2, title: "Sunny Park", titleZh: "阳光公园", coverImage: "p01.jpg", pageCount: 1, hasAudio: false, quizCount: 0),
        PictureBookSummary(id: "fx-a-01", series: "RAZ", level: "A", order: 1, title: "Garden Veggies", titleZh: "花园蔬菜", coverImage: "p01.jpg", pageCount: 4, hasAudio: true, quizCount: 3),
        PictureBookSummary(id: "fx-a-99-broken", series: "RAZ", level: "A", order: 99, title: "Broken", titleZh: "坏文件", coverImage: "p01.jpg", pageCount: 1, hasAudio: false, quizCount: 0)
    ])
    try encoder.encode(catalog).write(to: setDir.appendingPathComponent("catalog.json"))
    return root
}

private func syntheticLesson(_ root: URL) throws -> PictureBook {
    guard let book = PictureBookLibrary.loadBook(summary: PictureBookLibrary.loadSummaries(from: root)[0]) else {
        throw PartnerError.message("TEST: synthetic lesson missing")
    }
    return book
}

private func makeGradedShelfFixture() throws -> URL {
    let root = try makeSyntheticBooksRoot()
    var book = try syntheticLesson(root)
    for (level, orders) in [("B", [1, 2, 3, 5]), ("C", [1, 103]), ("D", [1])] {
        for order in orders {
            book.level = level
            book.order = order
            book.id = String(format: "raz-%@-%02d", level.lowercased(), order)
            book.title = "Test \(level) \(order)"
            let folder = root.appendingPathComponent(book.id)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(book).write(to: folder.appendingPathComponent("book.json"))
        }
    }
    return root
}

@MainActor func pictureBookTestCases() -> [(String, @MainActor () async throws -> Void)] {
    [
        ("PBK-001 library loads stably from managed directory, skips corrupt books, and keeps page text pure English", {
            let missing = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-absent-\(UUID().uuidString)")
            try expect(PictureBookLibrary.loadSummaries(from: missing).isEmpty, "absent directory should yield empty library")
            let root = try makeSyntheticBooksRoot()
            defer { try? FileManager.default.removeItem(at: root) }
            let summaries = PictureBookLibrary.loadSummaries(from: root)
            try expect(summaries.map(\.id) == ["fx-a-01", "fx-a-02", "fx-a-99-broken"], "books were not sorted stably by order")
            try expect(PictureBookLibrary.loadBook(summary: summaries[2]) == nil, "corrupt book json should safely return nil")
            guard let first = PictureBookLibrary.loadBook(summary: summaries[0]) else {
                throw PartnerError.message("TEST: failed to load first synthetic book")
            }
            try expect(first.pages.count == 4 && first.pages.allSatisfy(\.isPureEnglishDisplayText), "book page display text contained non-English translation")
            try expect(first.coverURL != nil && first.audioURL != nil, "resolved local book asset URLs were missing")
        }),

        ("PBK-029 bundled Level A works on a new Mac and fills gaps without replacing managed books", {
            let fm = FileManager.default
            let pack = try makeSyntheticBooksRoot()
            defer { try? fm.removeItem(at: pack) }
            let level = pack.appendingPathComponent("raz-a")
            let empty = pack.appendingPathComponent("no-installed-books")
            try fm.removeItem(at: level.appendingPathComponent("fx-a-99-broken"))
            let fresh = PictureBookLibrary.loadSummaries(from: empty, bundledLevelA: level)
            try expect(fresh.map(\.id) == ["fx-a-01", "fx-a-02"] && !fm.fileExists(atPath: empty.path),
                       "a fresh install needs no library copy")
            let first = PictureBookLibrary.loadBook(summary: fresh[0])
            try expect(first?.coverURL != nil && first?.audioURL != nil && first?.pages[1].hasAudioSlice == true,
                       "bundled cover, audio or page unavailable")
            let managed = try makeGradedShelfFixture()
            defer { try? fm.removeItem(at: managed) }
            try fm.removeItem(at: managed.appendingPathComponent("raz-a/fx-a-01"))
            let local = PictureBookLibrary.loadSummaries(from: managed)
            let combined = PictureBookLibrary.loadSummaries(from: managed, bundledLevelA: level)
            try expect(combined == [fresh[0]] + local && combined.contains { $0.level == "B" },
                       "local books must win by ID while missing books come from the package")
            try expect(!local.contains { $0.id == "fx-a-01" },
                       "a standalone preview acquired a book outside its root")
        }),

        ("PBK-030 unavailable teacher uses offline system speech only for picture book guidance", {
            let synth = BookGuideSynthesizer()
            let voice = NativeVoice(synthesizer: synth)
            defer { voice.shutdown() }
            voice.configure(backend: "auto", style: "teacher")
            voice.speak("轮到你读啦", forBookGuide: true)
            try expect(synth.lines == ["轮到你读啦"] && voice.speaking && voice.voiceNotice.isEmpty,
                       "the guide was silent without a teacher model")
            voice.stopSpeaking()
            try expect(!voice.speaking && !voice.preparing, "guide did not stop")
            voice.speak("普通消息")
            try expect(!voice.voiceNotice.isEmpty && !voice.speaking && synth.lines.count == 1,
                       "the book guide changed the user's ordinary reading voice")
        }),

        ("PBK-002 offline mode works end to end without cloud key or blocking setup sheet", {
            let store = try fixture(); defer { remove(store) }
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            let audio = FakeBookAudio()
            var spoken: [String] = []
            let app = AppModel(store: store, keyProvider: { nil }, replySpeaker: { spoken.append($0) }, booksDirectory: root, bookAudio: audio, englishRecognizer: FakeEnglishRecognizer("This is a potato"))
            try expect(!app.cloudAvailable && !app.showParent, "offline app should start without cloud")
            app.send("读第一课")
            try expect(app.bookReader.isOpen && app.bookReader.activeBook?.id == "fx-a-01" && !app.showParent && app.error.isEmpty, "offline natural reading request triggered cloud gate or failed")
            try expect(audio.plays.count == 1 && audio.plays[0].start == 0.0 && audio.plays[0].end == 1.4, "cover original English audio did not play offline")
            audio.finishCurrent(normally: true)
            try expect(spoken.count == 1 && spoken[0].contains("书名") && app.bookReader.lilyCaption.contains("Garden Veggies") && app.bookReader.waitingForFollowRead, "local Scheme A guide did not prompt offline")
            app.bookReader.nextPage()
            try expect(app.bookReader.currentPageIndex == 1 && !app.showParent, "offline page turn failed")
            try expect(try store.bookProgress().first?.lastPageIndex == 1, "offline reading progress was not persisted")
        }),

        ("PBK-003 original audio slices accurately and stops cleanly on turn, speech, recording or close", {
            let store = try fixture(); defer { remove(store) }
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            let audio = FakeBookAudio()
            var spoken: [String] = []
            let reader = PictureBookReader(store: store, libraryRoot: root, audio: audio, englishRecognizer: FakeEnglishRecognizer(nil))
            reader.speakLily = { spoken.append($0) }
            reader.openBook(reader.summaries[0])
            try expect(reader.isPlayingOriginal && audio.plays.last?.start == 0.0 && audio.plays.last?.end == 1.4, "cover slice bounds wrong")
            reader.goToPage(1)
            try expect(audio.stopCount >= 2 && audio.plays.last?.start == 3.5 && audio.plays.last?.end == 7.0, "page turn did not replace slice cleanly")
            reader.speakCurrentLilyGuide()
            try expect(!reader.isPlayingOriginal && !audio.isPlaying && spoken.last?.contains("小土豆") == true && reader.lilyCaption.contains("potato"), "Lily guide overlapped original audio")
            reader.playCurrentOriginalAudio()
            try expect(reader.isPlayingOriginal, "replaying original audio failed")
            reader.closeBook()
            try expect(!reader.isOpen && !reader.isPlayingOriginal && !audio.isPlaying, "closing book left audio active")
        }),

        ("PBK-003 replaying the same audio file ignores the previous clip delegate and reports interruption", {
            final class SilentClip: AVAudioPlayer {
                var running = false
                override func prepareToPlay() -> Bool { true }
                override func play() -> Bool { running = true; return true }
                override var isPlaying: Bool { running }
                override func stop() { running = false }
            }
            let wav = RecordingBuffer.wrapWAV(pcm: Data(repeating: 0, count: 240_000), sampleRate: 24000)
            var players = [SilentClip]()
            let audio = NativePictureBookAudio { _ in
                let player = try SilentClip(data: wav)
                players.append(player)
                return player
            }
            defer { audio.stop() }
            let url = URL(fileURLWithPath: "/fixture/book.wav")
            var ended = [Bool]()
            audio.playSegment(url: url, start: 0, end: 2) { _ in }
            guard let old = players.first else { throw PartnerError.message("TEST: first clip missing") }
            audio.audioPlayerDidFinishPlaying(old, successfully: true)
            audio.playSegment(url: url, start: 2, end: 4, rate: 0.8) { ended.append($0) }
            await Task.yield()
            try expect(players.count == 2 && audio.isPlaying && ended.isEmpty, "old delegate ended a new segment")
            players.last?.stop()
            try await backgroundWait { !ended.isEmpty }
            try expect(ended == [false], "interrupted segment advanced the book")
        }),

        ("PBK-004 every story page prompts read-aloud by default and offline check marks page passed or falls back cleanly", {
            let store = try fixture(); defer { remove(store) }
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            let audio = FakeBookAudio()
            let recognizer = FakeEnglishRecognizer("This is a potato")
            var spoken: [String] = []
            var recordedCallback: ((Data) -> Void)?
            let reader = PictureBookReader(store: store, libraryRoot: root, audio: audio, englishRecognizer: recognizer)
            reader.speakLily = { spoken.append($0) }
            reader.startLocalRecording = { cb in recordedCallback = cb }
            reader.finishLocalRecording = {
                recordedCallback?(Data(repeating: 1, count: 256))
                recordedCallback = nil
            }
            reader.openBook(reader.summaries[0])
            // Page 0 (cover) -> prompts follow-read after original audio
            audio.finishCurrent(normally: true)
            try expect(reader.waitingForFollowRead && spoken.count == 1, "cover did not prompt follow-read")
            // Page 1 (potato) -> ALSO prompts follow-read by default!
            reader.goToPage(1)
            audio.finishCurrent(normally: true)
            try expect(reader.waitingForFollowRead && spoken.count == 2 && spoken[1].contains("小土豆") && !spoken[1].contains("potato"), "story page 1 did not default to follow-read prompt")
            reader.toggleFollowRead()
            try await backgroundWait { reader.isRecordingFollowRead && recordedCallback != nil }
            reader.chooseStudyWord("potato.", at: 3)
            try expect(reader.studyWordFound && reader.isRecordingFollowRead && !audio.isPlaying,
                       "finding the word cancelled an active recording")
            reader.toggleFollowRead()
            try await backgroundWait { reader.latestReadResult?.passed == true && reader.isPageReadPassed(1) }
            try expect(!reader.waitingForFollowRead && !recognizer.receivedContexts.isEmpty, "read-aloud check did not mark page passed")
            // Page 2 with autoLilyGuide OFF -> stays silent on voice, STILL shows screen follow-read prompt!
            reader.autoLilyGuide = false
            let spokenBefore = spoken.count
            reader.goToPage(2)
            audio.finishCurrent(normally: true)
            try expect(reader.waitingForFollowRead && spoken.count == spokenBefore, "muted autoLilyGuide lost visual follow-read prompt or spoke unexpectedly")
            // When offline recognizer returns nil -> falls back cleanly to playback + warm caption (still respects silent mode!)
            recognizer.nextTranscript = nil
            reader.toggleFollowRead()
            try await backgroundWait { reader.isRecordingFollowRead && recordedCallback != nil }
            reader.toggleFollowRead()
            try await backgroundWait { reader.isReplayingFollowRead && audio.dataPlays.count == 1 }
            audio.finishCurrent(normally: true)
            try expect(!reader.isReplayingFollowRead && reader.lilyCaption.contains("敢开口") && spoken.count == spokenBefore, "fallback replay caption failed or broke silent mode")
        }),

        ("PBK-027 the same recorded WAV can be replayed during and after checking without asking for help", {
            @MainActor final class DelayedCheck: EnglishReadAloudRecognizing {
                var received = [Data]()
                var pending: CheckedContinuation<String?, Never>?
                func recognizeEnglish(wavData: Data, contextualWords: [String]) async -> String? {
                    received.append(wavData)
                    defer { pending = nil }
                    return await withCheckedContinuation { pending = $0 }
                }
            }
            let store = try fixture(); defer { remove(store) }
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            let audio = FakeBookAudio(), asr = DelayedCheck()
            let reader = PictureBookReader(store: store, libraryRoot: root, audio: audio, englishRecognizer: asr)
            reader.autoLilyGuide = false
            reader.autoPlayOriginal = false
            var spoken = [String]()
            reader.speakLily = { spoken.append($0) }
            let first = RealtimeNarrator.wave(Data(repeating: 1, count: 4096))
            let second = RealtimeNarrator.wave(Data(repeating: 2, count: 4096))
            reader.openBook(reader.summaries[0], startAt: 1)
            reader.startLocalRecording = { $0(first) }
            reader.toggleFollowRead()
            try await backgroundWait { asr.pending != nil }
            reader.toggleFollowReadReplay()
            try expect(audio.dataPlays == asr.received && audio.dataPlays == [first] && reader.isCheckingReadAloud, "replay changed the input or cancelled recognition")
            asr.pending?.resume(returning: "This is a potato.")
            try await backgroundWait { reader.latestReadResult?.passed == true }
            try expect(reader.isReplayingFollowRead && spoken.isEmpty && reader.practice.stars == 0, "feedback interrupted playback or awarded exam stars")
            audio.finishCurrent()
            reader.toggleFollowReadReplay()
            try expect(audio.dataPlays == [first, first] && asr.received == [first], "successful reading could not be heard again")
            reader.startDrills()
            try expect(!reader.hasFollowReadAudio && !reader.isReplayingFollowRead, "study recording leaked into the exam")
            reader.startLocalRecording = { $0(second) }
            reader.toggleFollowRead()
            try await backgroundWait { asr.pending != nil }
            asr.pending?.resume(returning: "This is")
            try await backgroundWait { reader.latestReadResult != nil }
            reader.toggleFollowReadReplay()
            try expect(audio.dataPlays.last == second && !reader.answered && reader.starLimit == BookPractice.maxStars && !reader.usedHint, "retry played the wrong clip or cost stars")
            reader.toggleFollowRead()
            try expect(!reader.hasFollowReadAudio && !audio.isPlaying, "a new recording kept the previous audio")
            try await backgroundWait { asr.pending != nil }
            asr.pending?.resume(returning: reader.currentReadTargetSentence)
            try await backgroundWait { reader.answered }
            let saved = reader.progressByID
            reader.toggleFollowReadReplay()
            audio.finishCurrent()
            try expect(reader.earnedStars == BookPractice.maxStars && reader.progressByID == saved && audio.dataPlays.last == second &&
                       audio.dataPlays.count == 4 && asr.received.count == 3, "replay changed grades, bookmark or review schedule")
            reader.nextPage()
            reader.toggleFollowReadReplay()
            try expect(!reader.hasFollowReadAudio && !audio.isPlaying, "recording followed the next question")
            reader.toggleFollowRead()
            try await backgroundWait { asr.pending != nil }
            reader.toggleFollowReadReplay()
            reader.toggleFollowReadReplay()
            asr.pending?.resume(returning: nil)
            try await backgroundWait { !reader.isCheckingReadAloud }
            try expect(!audio.isPlaying && reader.hasFollowReadAudio && audio.dataPlays.count == 5, "unavailable recognizer replayed an already heard clip")
        }),

        ("PBK-028 replay yields to page audio, guidance and navigation and ignores stale completions", {
            let store = try fixture(); defer { remove(store) }
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            let audio = FakeBookAudio(), asr = FakeEnglishRecognizer("")
            let reader = PictureBookReader(store: store, libraryRoot: root, audio: audio, englishRecognizer: asr)
            let clip = RealtimeNarrator.wave(Data(repeating: 4, count: 2048))
            reader.startLocalRecording = { $0(clip) }
            reader.autoPlayOriginal = false
            reader.openBook(reader.summaries[0], startAt: 1)
            reader.toggleFollowRead()
            try await backgroundWait { reader.latestReadResult != nil }
            reader.toggleFollowReadReplay()
            let old = audio.activeCompletion
            reader.toggleFollowReadReplay()
            try expect(!audio.isPlaying && !reader.isReplayingFollowRead, "stop left replay running")
            reader.toggleFollowReadReplay()
            old?(true)
            try expect(reader.isReplayingFollowRead && audio.dataPlays == [clip, clip], "stale finish interrupted replay after an empty transcript")
            reader.playCurrentOriginalAudio()
            try expect(reader.isPlayingOriginal && !reader.isReplayingFollowRead, "original overlapped recording")
            reader.toggleFollowReadReplay()
            try expect(!reader.isPlayingOriginal && reader.isReplayingFollowRead, "could not switch back from example to self")
            reader.speakCurrentLilyGuide()
            try expect(!audio.isPlaying && reader.hasFollowReadAudio, "guidance conflicted with replay")
            reader.toggleFollowReadReplay()
            reader.nextPage()
            try expect(!audio.isPlaying && !reader.hasFollowReadAudio, "page turn retained old audio")
            asr.nextTranscript = nil
            reader.toggleFollowRead()
            try await backgroundWait { reader.isReplayingFollowRead }
            audio.finishCurrent()
            reader.toggleFollowReadReplay()
            try expect(reader.isReplayingFollowRead && audio.dataPlays.last == clip, "offline fallback was single use")
            reader.startLocalRecording = { $0(RealtimeNarrator.wave(Data())) }
            reader.toggleFollowRead()
            try await backgroundWait { reader.statusHint.contains("没有录到声音") }
            try expect(!reader.hasFollowReadAudio && asr.receivedContexts.count == 2, "empty recording reused the last take")
            reader.startLocalRecording = { $0(clip) }
            reader.toggleFollowRead()
            try await backgroundWait { reader.isReplayingFollowRead }
            reader.closeBook()
            try expect(!reader.hasFollowReadAudio && !audio.isPlaying && !reader.isReplayingFollowRead, "closing retained the recording")
        }),

        ("PBK-005 3-part mastery drills cover read aloud, word spelling, sentence building and SQLite persistence", {
            let store = try fixture(); defer { remove(store) }
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            let audio = FakeBookAudio()
            let recognizer = FakeEnglishRecognizer("this is a potato")
            var spoken: [String] = []
            var recordedCallback: ((Data) -> Void)?
            let app = AppModel(store: store, keyProvider: { nil }, replySpeaker: { spoken.append($0) }, booksDirectory: root, bookAudio: audio, englishRecognizer: recognizer)
            app.bookReader.autoPlayOriginal = false
            app.bookReader.startLocalRecording = { cb in recordedCallback = cb }
            app.bookReader.finishLocalRecording = {
                recordedCallback?(Data(repeating: 1, count: 256))
                recordedCallback = nil
            }
            app.bookReader.openBook(app.bookReader.summaries[0], startAt: 3)
            // Finishing last page records completion and enters Track 1 (Read Aloud)
            app.bookReader.nextPage()
            try expect(app.bookReader.stage == .drill(.readAloud, 0) && app.bookReader.progress(for: "fx-a-01").completedCount == 1, "finishing last page did not enter Read Aloud drill")
            let reader = app.bookReader
            for i in 0..<3 {
                recognizer.nextTranscript = reader.currentReadDrill?.sentence
                reader.toggleFollowRead()
                try await backgroundWait { reader.isRecordingFollowRead && recordedCallback != nil }
                reader.toggleFollowRead()
                try await backgroundWait { reader.passedDrillIDs.contains("r\(i+1)") && reader.isPageReadPassed(i+1) }
                reader.nextPage()
            }
            try expect(reader.stage == .drill(.wordSpelling, 0), "did not advance to spelling")
            reader.handleSpellingKey("z")
            try expect(reader.spellingFeedback == .wrongLetter("z") && reader.typedLetters.isEmpty, "wrong letter accepted")
            reader.requestClue()
            try expect(reader.typedLetters.isEmpty && reader.usedHint, "hint did not match page")
            for ch in "potato" { reader.handleSpellingKey(ch) }
            try expect(reader.spellingFeedback == .passed && reader.passedDrillIDs.contains("w1"), "word spelling failed")
            reader.nextPage()
            for word in ["broccoli", "corn"] {
                for ch in word { reader.handleSpellingKey(ch) }
                try expect(reader.answered, "did not credit the word on the source page")
                reader.nextPage()
            }
            try expect(reader.stage == .drill(.sentenceBuild, 0), "did not advance to sentence")
            // Place in wrong order first -> slot checks flag mismatch
            for word in ["potato", "a", "is", "This"] {
                if let tile = app.bookReader.wordBank.first(where: { !$0.used && $0.word == word }) {
                    app.bookReader.tapWordTile(id: tile.id)
                }
            }
            try expect(!app.bookReader.sentencePassed && app.bookReader.sentenceSlotChecks.contains(false), "wrong sentence order was accepted")
            reader.sentenceKeyboardMode = true
            try expect(reader.sentenceSlotChecks.isEmpty, "word tile checks leaked onto the typed sentence")
            reader.sentenceKeyboardMode = false
            let beforeHint = reader.placedWords
            for _ in 0..<4 { reader.requestClue() }
            try expect(reader.placedWords == beforeHint && !reader.sentencePassed && reader.usedHint, "hint placed or corrected the words")
            while !reader.placedWords.isEmpty { reader.removePlacedWord(at: 0) }
            for word in ["This", "is", "a", "potato"] {
                if let tile = reader.wordBank.first(where: { !$0.used && $0.word == word }) { reader.tapWordTile(id: tile.id) }
            }
            try expect(reader.sentencePassed && reader.earnedStars == 2 && reader.passedDrillIDs.contains("s1"), "sentence building did not pass")
            // Also verify keyboard typing mode works cleanly
            app.bookReader.enterDrill(track: .sentenceBuild, index: 0)
            app.bookReader.sentenceKeyboardMode = true
            app.bookReader.sentenceTypedInput = "this is a potato"
            app.bookReader.checkTypedSentence()
            try expect(app.bookReader.sentencePassed, "keyboard sentence spelling check failed")
            for _ in 0..<2 {
                reader.nextPage()
                reader.sentenceTypedInput = reader.currentSentenceDrill?.sentence ?? ""
                reader.checkTypedSentence()
                try expect(reader.sentencePassed, "keyboard sentence rejected")
            }
            // Finish drills -> persists stars, passed pages, and quizCompleted across restart
            app.bookReader.nextPage()
            try expect(app.bookReader.stage == .finished && app.bookReader.progress(for: "fx-a-01").quizCompleted, "drill completion was not saved")
            let reopened = AppModel(store: store, keyProvider: { nil }, booksDirectory: root, bookAudio: FakeBookAudio(), englishRecognizer: FakeEnglishRecognizer(nil))
            let saved = reopened.bookReader.progress(for: "fx-a-01")
            try expect(saved.completedCount == 1 && saved.quizCompleted && saved.readPassedPages.contains(1), "mastery progress did not persist across restart")
            reopened.clearData()
            try expect(try store.bookProgress().isEmpty && reopened.bookReader.progress(for: "fx-a-01").completedCount == 0, "clearData did not clear book progress")
        }),

        ("PBK-010 old ambiguous questions, misleading vocabulary and missing drills share one page-based lesson", {
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            var book = try syntheticLesson(root)
            let potato = book.pages[1]
            var wrong = book.effectiveDrills.wordSpelling[0]
            let valid = wrong
            wrong.word = "this"
            book.drills?.wordSpelling = [wrong, valid]
            book.vocabulary = [PictureBookVocab(word: "pen", zh: "笔", page: 3)]
            book.pages[2].text = "This is a pencil."
            book.pages[3].text = "These are carrots!"
            let compiled = book.effectiveDrills
            book.drills = nil
            book.vocabulary = []
            try expect(book.effectiveDrills == compiled, "old manifest changed spelling targets")
            let words = compiled.wordSpelling
            try expect(words.map(\.word) == ["potato", "pencil", "carrots"], "function word, substring, or wrong form")
            try expect(words.map(\.maskedSentence) == ["This is a ____.", "This is a ____.", "These are ____!"], "ambiguous prompt")
            try expect(words[0].image == potato.image && words[0].audioStart == potato.audioStart && words[0].audioEnd == potato.audioEnd, "wrong picture or audio")
            try expect(compiled.readAloud.map(\.sentence) == words.map(\.sentence) && compiled.sentenceBuilding.map(\.sentence) == words.map(\.sentence), "not practising what was read")
            book.pages[2].text = "This is a potato."
            book.pages[3].text = "I can go."
            try expect(book.effectiveDrills.wordSpelling.map(\.word) == ["potato"], "duplicated answer or forced a function word")
        }),

        ("PBK-011 exercises follow their own page, resume after leaving, and skips cannot earn a badge", {
            let store = try fixture(); defer { remove(store) }
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            let audio = FakeBookAudio()
            let reader = PictureBookReader(store: store, libraryRoot: root, audio: audio)
            let book = reader.summaries[0]
            reader.openBook(book, startAt: 2)
            reader.startDrills(track: .wordSpelling)
            try expect(reader.currentContext?.pageIndex == 1 && reader.currentContext?.pageText == "This is a potato." && reader.currentContext?.cloudHint.contains("____") == true, "stale chat prompt")
            try expect(audio.plays.last?.start == 3.5 && !reader.lilyCaption.contains("potato"), "wrong audio or revealed answer")
            for c in "potato" { reader.handleSpellingKey(c) }
            reader.closeBook()
            let restored = PictureBookReader(store: store, libraryRoot: root, audio: audio)
            restored.continueLesson(book)
            try expect(restored.currentWordSpellDrill?.word == "broccoli" && restored.passedDrillIDs == ["w1"], "wrong resume task")
            restored.enterDrill(track: .sentenceBuild, index: 2)
            restored.nextPage()
            let saved = restored.progress(for: book.id)
            try expect(restored.stage == .finished && !saved.quizCompleted && saved.completedCount == 0 && saved.lastPageIndex == 2, "skip forged a pass or moved the bookmark")
            try expect(restored.reviewCount == 1 && restored.practice.completed == 1, "skipped task lost or counted as done")
            let legacy = try JSONDecoder().decode(PictureBookProgress.self, from: Data(#"{"bookID":"fx-a-01","quizCompleted":true,"completedCount":3,"lastPageIndex":1}"#.utf8))
            try store.saveBookProgress(legacy)
            restored.reloadProgress()
            restored.openBook(book)
            try expect(restored.passedDrillIDs.isEmpty && restored.currentPageIndex == 1 && restored.progress(for: book.id).quizCompleted && restored.reviewCount == 0, "legacy award invented new mastery or was discarded")
            try store.clear()
            restored.reloadProgress()
            try expect(restored.progressByID.isEmpty && restored.dueReviews.isEmpty, "clear left review progress")
        }),

        ("PBK-012 study path and short reviews prioritise help and mistakes, then space independent recalls by calendar days", {
            let store = try fixture(); defer { remove(store) }
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            var today = Date(timeIntervalSince1970: 1_800_000_000)
            let reader = PictureBookReader(store: store, libraryRoot: root, audio: FakeBookAudio(), practiceClock: { today })
            let book = reader.summaries[0]
            var catalog = (1...99).map { order in
                var summary = book
                summary.id = String(format: "raz-a-%02d", order)
                return summary
            }
            catalog.sort { $0.learningPath.position < $1.learningPath.position }
            try expect(catalog.prefix(3).map(\.id) == ["raz-a-01", "raz-a-04", "raz-a-07"] && Set(catalog.map { $0.learningPath.unit }).count == 9, "lesson grouping lost")
            try expect(Set(catalog.map { $0.learningPath.position }).count == 99 && Set(catalog.map { $0.learningPath.activity }).count == 99, "lesson path has duplicate or missing activities")
            reader.openBook(book, startAt: 2)
            reader.startDrills(track: .wordSpelling)
            reader.requestClue()
            for c in "potato" { reader.handleSpellingKey(c) }
            reader.nextPage()
            for c in "broccoli" { reader.handleSpellingKey(c) }
            reader.nextPage()
            reader.handleSpellingKey("x")
            for c in "corn" { reader.handleSpellingKey(c) }
            let bookmark = reader.practice.resumeKey
            reader.returnToShelf()
            try expect(reader.dueReviews.first?.count == 2 && reader.dueReviews.first?.weak == true, "hint/wrong did not trigger immediate practice")
            reader.startReview(book)
            try expect(reader.isReview && reader.reviewQueue.count == 2, "clean task in weak-items review")
            for _ in 0..<2 {
                for c in reader.currentWordSpellDrill?.word ?? "" { reader.handleSpellingKey(c) }
                reader.nextPage()
            }
            try expect(reader.stage == .finished && reader.reviewSuccesses.count == 2 && reader.reviewCount == 0, "review did not stop after due tasks")
            try expect(reader.practice.resumeKey == bookmark && reader.progress(for: book.id).lastPageIndex == 2, "review disturbed unfinished lesson")
            for days in [1, 3, 7] {
                today = Calendar.current.date(byAdding: .day, value: days, to: today)!
                reader.reloadProgress()
                try expect(reader.dueReviews.first?.count == 3, "calendar review missing after \(days) days")
                reader.startReview(book)
                for _ in 0..<3 {
                    for c in reader.currentWordSpellDrill?.word ?? "" { reader.handleSpellingKey(c) }
                    reader.nextPage()
                }
                try expect(reader.stage == .finished && reader.reviewCount == 0, "review queue grew while solving it")
            }
            today = today.addingTimeInterval(30*86400)
            try expect(reader.dueReviews.isEmpty, "mastered items never left queue")
        }),

        ("PBK-012 rotating short reviews leave room for other due tasks even when speech is unavailable", {
            let store = try fixture(); defer { remove(store) }
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            var today = Date()
            let reader = PictureBookReader(store: store, libraryRoot: root, audio: FakeBookAudio(), practiceClock: { today })
            let book = reader.summaries[0]
            reader.openBook(book)
            reader.startDrills()
            for _ in 0..<3 { reader.nextPage() }
            for word in ["potato", "broccoli", "corn"] {
                for c in word { reader.handleSpellingKey(c) }
                reader.nextPage()
            }
            today.addTimeInterval(86400)
            reader.startReview(book)
            try expect(reader.reviewQueue.allSatisfy { $0.track == .readAloud }, "missed items were not first")
            for _ in 0..<3 { reader.nextPage() }
            reader.startReview(book)
            try expect(reader.reviewQueue.count == 3 && reader.reviewQueue.allSatisfy { $0.track == .wordSpelling }, "speech displaced other due tasks")
            reader.openShelf()
            try expect(!reader.isOpen && reader.shelfPresented && !reader.isPlayingOriginal, "shortcut did not exit review")
        }),

        ("PBK-014 listen and choose uses distinct pictured clips and preserves the reading bookmark", {
            let store = try fixture(); defer { remove(store) }
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            let audio = FakeBookAudio()
            let reader = PictureBookReader(store: store, libraryRoot: root, audio: audio)
            var book = try syntheticLesson(root)
            reader.openBook(book, startAt: 2)
            reader.startListening()
            var seen = Set<Int>()
            for i in 0..<3 {
                guard let target = reader.sourcePage, let other = reader.listeningChoices.first(where: { $0.index != target.index }) else {
                    throw PartnerError.message("TEST: no listening choices")
                }
                seen.insert(target.index)
                try expect(reader.stage == .listen(i) && reader.currentContext?.pageIndex == target.index && audio.plays.last?.start == target.audioStart, "heard a different answer")
                reader.choosePicture(other.index)
                try expect(!reader.listeningCorrect && audio.plays.last?.start == target.audioStart, "distractor changed the answer")
                reader.choosePicture(target.index)
                try expect(reader.listeningCorrect, "source image was not accepted")
                reader.nextPage()
            }
            try expect(seen.count == 3 && reader.stage == .reading && reader.currentPageIndex == 2 && reader.practice.completed == 0 && reader.reviewCount == 0, "preview changed mastery or bookmark")
            book.pages[2].audioStart = nil
            book.pages[3].image = "missing.jpg"
            reader.openBook(book)
            reader.startListening()
            try expect(reader.stage == .reading, "started without two distinct illustrated clips")
        }),

        ("PBK-019 repeated ends do not reveal the spelling or sentence, and repeated tiles remain usable", {
            let store = try fixture(); defer { remove(store) }
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            let reader = PictureBookReader(store: store, libraryRoot: root, audio: FakeBookAudio())
            var book = try syntheticLesson(root)
            // These words with these ordinals reproduce the three observed unchanged banks.
            let words = ["ships", "mom", "dad"]
            for (i, word) in words.enumerated() { book.pages[i + 1].text = "I see \(word)." }
            reader.openBook(book)
            try expect(reader.activeDrills?.wordSpelling.map(\.word) == words, "missing repeated-letter cases")
            for (i, word) in words.enumerated() {
                try checkSpellingInputs(reader, index: i, word: word, label: word)
            }
            book.pages[1].text = "Lily sees Lily."
            reader.openBook(book)
            reader.startDrills(track: .sentenceBuild)
            guard let sentence = reader.currentSentenceDrill, sentence.sentence == book.pages[1].text else {
                throw PartnerError.message("TEST: missing repeated-word case")
            }
            try checkSentenceInputs(reader, index: 0, item: sentence, label: book.id)
        }),

        ("PBK-020 one shelf shows a single next book, keeps unit order and filters without hiding other lessons", {
            let root = try makeGradedShelfFixture(); defer { try? FileManager.default.removeItem(at: root) }
            let store = try fixture(); defer { remove(store) }
            let record = PictureBookProgress(bookID: "raz-b-01", lastPageIndex: 3, completedCount: 1)
            try store.saveBookProgress(record)
            let reader = PictureBookReader(store: store, libraryRoot: root, audio: FakeBookAudio())
            reader.openShelf()
            let section = reader.shelfSection
            try expect(reader.selectedLevel == "B" && section.units.count == 3 && section.count == 2 && section.completed == 1, "unit totals leaked")
            try expect(section.featured?.bookCode == "B05" && section.books.map(\.bookCode) == ["B01"], "recommendation duplicated or earlier book lost")
            reader.shelfReadFilter = .unread
            try expect(reader.shelfSection.featured == nil && reader.shelfSection.books.map(\.bookCode) == ["B05"], "unread filter hid the recommended book")
            reader.shelfReadFilter = .read
            try expect(reader.shelfSection.books.map(\.bookCode) == ["B01"], "read filter used a different unit")
            reader.shelfReadFilter = .all
            reader.shelfScope = .unit(section.units[1])
            try expect(reader.shelfSection.books.map(\.bookCode) == ["B03"] && reader.shelfSection.featured == nil, "wrong unit contents")
            reader.shelfScope = .wholeLevel
            try expect(reader.shelfSection.books.map(\.bookCode) == ["B01", "B02", "B03", "B05"] && reader.shelfSection.featured == nil, "book order or membership changed")
            try expect(try store.bookProgress() == [record], "browsing wrote progress")
        }),

        ("PBK-021 lesson number lookup keeps level, shelf and practice context consistent", {
            let root = try makeGradedShelfFixture(); defer { try? FileManager.default.removeItem(at: root) }
            let store = try fixture(); defer { remove(store) }
            let reader = PictureBookReader(store: store, libraryRoot: root, audio: FakeBookAudio())
            reader.openShelf()
            reader.selectLevel("B")
            reader.shelfReadFilter = .read
            reader.shelfScope = .unit(reader.shelfSection.units[1])
            for query in ["1", "01", "第 1 课", "Test B 1"] {
                reader.shelfSearch = query
                try expect(reader.shelfSection.books.map(\.bookCode) == ["B01"] && reader.shelfSection.featured == nil, "lookup blocked by filter or unit: \(query)")
            }
            reader.shelfSearch = " c103 "
            try expect(reader.selectedLevel == "C" && reader.shelfBadge == "Level C" && reader.shelfSection.books.map(\.bookCode) == ["C103"], "wrong highlighted level")
            reader.shelfSearch = ""
            try expect(reader.shelfScope == .recommended && reader.shelfReadFilter == .all && reader.shelfSection.featured?.level == "C", "stale level or filters")
            reader.shelfScope = .review
            reader.shelfSearch = "C01"
            reader.selectLevel("D")
            try expect(reader.shelfSearch.isEmpty && reader.shelfScope == .recommended && reader.shelfSection.featured?.bookCode == "D01", "level carried stale search or review")
            try expect(try store.bookProgress().isEmpty, "search created progress")
            reader.openBook(reader.levelBooks[0])
            try expect(reader.shelfBadge == "D01", "reading badge did not identify the level and lesson")
            reader.returnToShelf()
            try expect(reader.shelfBadge == "Level D", "shelf badge did not return to the level")
            reader.closeShelf()
            try expect(reader.shelfBadge == "\(reader.summaries.count)本", "chat lost the total book count")
        }),

        ("PBK-017 level selection, lesson intent and local progress stay scoped to a book's full identity", {
            let store = try fixture(); defer { remove(store) }
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            var book = try syntheticLesson(root)
            for level in ["B", "C", "D"] {
                book.id = "raz-\(level.lowercased())-01"
                book.level = level
                book.title = "Test \(level)"
                book.titleZh = book.title
                let dir = root.appendingPathComponent(book.id)
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try JSONEncoder().encode(book).write(to: dir.appendingPathComponent("book.json"))
            }
            let reader = PictureBookReader(store: store, libraryRoot: root, audio: FakeBookAudio())
            try expect(reader.levels == ["A", "B", "C", "D"] && reader.selectedLevel == "A", "missing level or changed default")
            reader.selectLevel("C")
            let selected = reader.levelBooks[0]
            try expect(reader.courseOrder.count == 1 && selected.id == "raz-c-01" && reader.recommendedBook == selected, "courses interleaved")
            reader.shelfSearch = "B01"
            try expect(reader.filteredSummaries.map(\.id) == ["raz-b-01"], "wrong level in explicit search")
            for query in ["读C级第一课", "读 Level C 第 1 课", "打开绘本 C01", "读第1课"] {
                try expect(PictureBookLibrary.matchIntent(for: query, in: reader.summaries, preferredLevel: "C") == .openBook(selected), "level query failed: \(query)")
            }
            try expect(PictureBookLibrary.matchIntent(for: "读D级绘本", in: reader.summaries) == .openLevel("D"), "level shelf navigation failed")
            try expect(PictureBookLibrary.parseChineseOrArabicLessonNumber(in: "第103课") == 103 &&
                       PictureBookLibrary.parseChineseOrArabicLessonNumber(in: "第一百零三课") == 103, "three-digit lessons lost")
            reader.openBook(selected, startAt: 2)
            reader.startDrills(track: .readAloud)
            reader.nextPage()
            reader.returnToShelf()
            try expect(reader.selectedLevel == "C" && reader.dueReviews.first?.id == selected.id, "wrong level after navigating back")
            reader.selectLevel("B")
            try expect(reader.dueReviews.isEmpty && reader.progress(for: "raz-b-01").lastPageIndex == 0, "another level inherited progress")
            let restored = PictureBookReader(store: store, libraryRoot: root, audio: FakeBookAudio())
            try expect(restored.selectedLevel == "C" && restored.progress(for: selected.id).lastPageIndex == 2, "lost recent book")
        }),

        ("PBK-018 multi-sentence targets, page-level playback and long read-aloud prompts follow the new levels", {
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            let store = try fixture(); defer { remove(store) }
            let reader = PictureBookReader(store: store, libraryRoot: root, audio: FakeBookAudio(), englishRecognizer: FakeEnglishRecognizer("Look here. Mom can swim. Mom can run."))
            var book = try syntheticLesson(root)
            book.id = "raz-b-01"
            book.level = "B"
            book.pages[1].text = "Look here. Mom can swim. Mom can run."
            book.pages[1].illustrationTop = 0.1
            book.pages[1].illustrationLeft = 0.2
            book.pages[1].illustrationRight = 0.8
            book.pages[1].illustrationBottom = 0.7
            reader.openBook(book)
            reader.startDrills(track: .wordSpelling)
            try expect(reader.currentWordSpellDrill?.maskedSentence == "____ can swim." &&
                       reader.currentContext?.pageText == book.pages[1].text && reader.exerciseAudioLabel == "听整页",
                       "multiple answers or misleading sound label")
            try expect(reader.activeDrills?.wordSpelling.count == 1 && reader.activeDrills?.sentenceBuilding.first?.sentence == "Mom can swim.", "invented missing targets or lost sentence")
            let area = book.illustrationArea(for: book.pages[1].image, width: 100, height: 100)
            try expect(abs(area.width - 60) < 0.01 && abs(area.height - 60) < 0.01 && area.minX == 20 && area.minY == 10, "wrong exercise image area")
            try expect(PictureBookReader.recordingSeconds(words: 5) >= 7 &&
                       PictureBookReader.recordingSeconds(words: 20) >= 16, "short page recording limit on long passage")
            reader.startDrills(track: .readAloud)
            reader.startLocalRecording = { receive in receive(Data(repeating: 1, count: 256)) }
            reader.toggleFollowRead()
            try await backgroundWait { reader.answered }
            try expect(reader.isPageReadPassed(1) && reader.currentReadTargetSentence == book.pages[1].text, "reading did not require the whole page")
            book.order = 61
            book.id = "raz-b-61"
            reader.openBook(book)
            try expect(reader.activeDrills?.wordSpelling.isEmpty == true && reader.activeDrills?.sentenceBuilding.isEmpty == false, "forced a spelling target for a repetition lesson")
        }),

        ("PBK-016 spelling grows with the practice area and fits a full row of letters", {
            let compact = PictureBookDrillLayout(available: CGSize(width: 516, height: 545))
            let wide = PictureBookDrillLayout(available: CGSize(width: 956, height: 840))
            let short = PictureBookDrillLayout(available: CGSize(width: 956, height: 545))
            try expect(wide.picture > compact.picture && wide.sentenceFont > compact.sentenceFont &&
                       wide.letterWidth(count: 4) > compact.letterWidth(count: 4) &&
                       compact.letterWidth(count: 4) > 52, "corn stayed at the old fixed size")
            try expect(short.tileHeight <= compact.tileHeight, "short canvas grew beyond its vertical space")
            for layout in [compact, wide, short] {
                let row = 10 * layout.letterWidth(count: 10) + 9 * layout.gap
                try expect(row <= layout.innerWidth && layout.letterWidth(count: 10) >= 36, "long word overflowed or became too small")
                let longRow = 13 * layout.letterWidth(count: 13) + 12 * layout.letterGap(count: 13)
                try expect(longRow <= layout.innerWidth && layout.letterWidth(count: 13) >= 30, "long compound no longer fits")
            }
        }),

        ("PBK-015 exercise pictures exclude embedded labels and the read-aloud prompt omits PDF headers", {
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            var book = try syntheticLesson(root)
            book.id = "raz-a-12"
            book.pages[1].text = "eye This is my eye. Garden Veggies"
            book.prepareLesson()
            try expect(book.pages[1].text == "This is my eye." && book.drills?.wordSpelling.first?.word == "eye", "OCR label became a second answer")
            let area = book.illustrationArea(for: book.pages[1].image, width: 792, height: 1224)
            try expect(area.maxY < 1224 * 0.63 && area.contains(CGPoint(x: 400, y: 550)), "exercise exposes printed label or hides the intended feature")
        }),

        ("PBK-006 picture book reading keeps conversation-first entry and stable sidebar without blank rows", {
            let store = try fixture(); defer { remove(store) }
            try store.saveStory(Story(id: "s-keep", title: "森林小桥", summary: "小恐龙走过森林小桥。"))
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            let app = AppModel(store: store, keyProvider: { nil }, booksDirectory: root, bookAudio: FakeBookAudio(), englishRecognizer: FakeEnglishRecognizer(nil))
            let beforeRows = app.conversations.map(\.navigationID)
            try expect(beforeRows == ["archive:s-keep"] && !app.isConversationStarted, "unexpected initial sidebar")
            app.bookReader.openShelf()
            try expect(app.bookReader.isInBookSpace && app.bookReader.shelfPresented && !app.bookReader.isOpen, "opening shelf did not enter book space")
            app.bookReader.openBook(app.bookReader.summaries[0])
            app.bookReader.nextPage()
            app.bookReader.returnToShelf()
            try expect(app.bookReader.shelfPresented && !app.bookReader.isOpen && app.storySession.pictureBookContext == nil, "returning to shelf kept book context active")
            // Selecting a sidebar conversation exits book space immediately and preserves sidebar order
            app.selectConversation("archive:s-keep")
            try expect(!app.bookReader.isInBookSpace && app.conversations.map(\.navigationID) == beforeRows, "selecting a sidebar row did not exit book space cleanly")
            // Clicking the already-selected conversation row while viewing the shelf also exits book space
            app.bookReader.openShelf()
            app.selectConversation(app.selectedConversationID)
            try expect(!app.bookReader.isInBookSpace, "clicking the active conversation row did not exit the bookshelf")
            app.bookReader.openShelf()
            app.newConversation()
            try expect(!app.bookReader.isInBookSpace && !app.isConversationStarted && app.conversations.map(\.navigationID) == beforeRows, "newConversation did not exit book space cleanly")
            try expect(PictureBookLibrary.matchIntent(for: "读绘本", in: app.bookReader.summaries) == .openShelf, "general reading request did not match shelf")
            try expect(PictureBookLibrary.matchIntent(for: "一起读花园蔬菜", in: app.bookReader.summaries) == .openBook(app.bookReader.summaries[0]), "Chinese book title request did not match book")
            try expect(PictureBookLibrary.matchIntent(for: "读 Garden Veggies", in: app.bookReader.summaries) == .openBook(app.bookReader.summaries[0]), "English book title request did not match book")
            try expect(PictureBookLibrary.matchIntent(for: "我今天吃了很多蔬菜", in: app.bookReader.summaries) == nil, "ordinary chat falsely triggered picture book intent")
            try expect(PictureBookLibrary.matchIntent(for: "画一张花园蔬菜的图", in: app.bookReader.summaries) == nil, "drawing request falsely triggered picture book intent")
        }),

        ("PBK-007 cloud chat automatically receives active picture book page context and clears it when closed", {
            let store = try fixture(); defer { remove(store) }
            var settings = try store.settings(); settings.speaks = false; try store.setSettings(settings)
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            let model = FakeModel([
                modern("西兰花绿油油的，像一棵小树呢。", narrative: false),
                modern("好呀，我们聊聊小星星。", narrative: false)
            ])
            let app = AppModel(store: store, keyProvider: { "fixture" }, modelFactory: { _ in model }, booksDirectory: root, bookAudio: FakeBookAudio(), englishRecognizer: FakeEnglishRecognizer(nil))
            app.bookReader.autoPlayOriginal = false
            app.bookReader.openBook(app.bookReader.summaries[0], startAt: 2)
            app.send("这个像什么呀？")
            try await backgroundWait { !app.busy }
            let firstPrompt = model.prompts.first ?? ""
            try expect(firstPrompt.contains("Garden Veggies") && firstPrompt.contains("This is broccoli.") && firstPrompt.contains("对比土豆与西兰花"), "cloud chat missed active picture book context")
            app.bookReader.closeBook()
            app.send("我们聊聊小星星吧")
            try await backgroundWait { !app.busy }
            let secondPrompt = model.prompts.last ?? ""
            try expect(!secondPrompt.contains("Garden Veggies") && !secondPrompt.contains("This is broccoli."), "closed book leaked stale context into later chat")
        }),

        ("PBK-013 whole words must be heard once each in order and invalid clips never play the whole book", {
            for (expected, heard) in [
                ("This is a potato.", "potato a is this"),
                ("I see a duck.", "I see a duckling"),
                ("These are carrots.", "these are carrot"),
                ("Go home home!", "go home"),
                ("I can run.", "I can not run")
            ] {
                try expect(!ReadAloudEvaluator.evaluate(expected: expected, heard: heard).passed, "incorrect reading passed: \(heard)")
            }
            let partial = ReadAloudEvaluator.evaluate(expected: "I like red apples.", heard: "I like apples")
            try expect(partial.words.map(\.matched) == [true, true, false, true], "a missing word hid later correct words")
            try expect(ReadAloudEvaluator.evaluate(expected: "This is a potato.", heard: "this is potato").passed, "light article tolerance lost")

            let store = try fixture(); defer { remove(store) }
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            let audio = FakeBookAudio()
            let reader = PictureBookReader(store: store, libraryRoot: root, audio: audio)
            guard var book = PictureBookLibrary.loadBook(summary: reader.summaries[0]) else {
                throw PartnerError.message("TEST: missing synthetic book")
            }
            book.pages[1].audioStart = nil
            book.pages[2].audioEnd = book.pages[2].audioStart
            book.pages[3].audioStart = -1
            var spoken = [String]()
            reader.speakLily = { spoken.append($0) }
            reader.openBook(book, startAt: 1)
            reader.goToPage(2)
            reader.goToPage(3)
            try expect(audio.plays.isEmpty && !reader.canPlayCurrentOriginal && reader.waitingForFollowRead && spoken.count == 3, "bad slice played or disabled offline guidance")
            for track in PictureBookReader.DrillTrack.allCases {
                reader.enterDrill(track: track, index: 0)
                reader.playCurrentOriginalAudio()
                try expect(!reader.canPlayCurrentOriginal && audio.plays.isEmpty, "drill played unsegmented audio")
            }
            book.audioAligned = false
            reader.openBook(book, startAt: 0)
            try expect(!reader.canPlayCurrentOriginal && audio.plays.isEmpty, "unaligned recording used a stale time range")
        }),

        ("PBK-013 stale playback, pending recording permission and delayed checks cannot affect a retry or call", {
            @MainActor final class DelayedMedia: PictureBookAudioPlaying, EnglishReadAloudRecognizing {
                var isPlaying = false
                var callbacks = [@MainActor (Bool) -> Void]()
                var checks = [CheckedContinuation<String?, Never>]()
                var received = [Data]()
                var returned = 0
                func playSegment(url: URL, start: Double?, end: Double?, onFinish: @escaping @MainActor (Bool) -> Void) {
                    isPlaying = true
                    callbacks.append(onFinish)
                }
                func playData(_ data: Data, onFinish: @escaping @MainActor (Bool) -> Void) {
                    isPlaying = true
                    callbacks.append(onFinish)
                }
                func stop() { isPlaying = false }
                func recognizeEnglish(wavData: Data, contextualWords: [String]) async -> String? {
                    received.append(wavData)
                    defer { returned += 1 }
                    return await withCheckedContinuation { checks.append($0) }
                }
            }
            let store = try fixture(); defer { remove(store) }
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            let media = DelayedMedia()
            let reader = PictureBookReader(store: store, libraryRoot: root, audio: media, englishRecognizer: media)
            reader.openBook(reader.summaries[0], startAt: 1)
            reader.playCurrentOriginalAudio(chainFollowReadPrompt: true)
            try expect(media.callbacks.count == 2, "same-page replay did not start")
            media.callbacks[0](true)
            try expect(reader.isPlayingOriginal && !reader.waitingForFollowRead, "late original interrupted the replay")
            media.callbacks[1](true)
            try expect(reader.waitingForFollowRead && !reader.isPlayingOriginal, "current playback lost its prompt")

            var permission: CheckedContinuation<Void, Never>?
            var cancelled: Bool?
            reader.startLocalRecording = { _ in
                await withCheckedContinuation { permission = $0 }
                cancelled = Task.isCancelled
                try Task.checkCancellation()
            }
            reader.toggleFollowRead()
            try await backgroundWait { permission != nil }
            try expect(reader.isPreparingFollowRead && !reader.isRecordingFollowRead, "invited speech before the microphone was ready")
            reader.enterDrill(track: .readAloud, index: 0)
            permission?.resume()
            try await backgroundWait { cancelled != nil }
            try expect(cancelled == true && !reader.isPreparingFollowRead && !reader.isRecordingFollowRead, "late permission could start the microphone")

            var recordings = [(Data) -> Void]()
            reader.startLocalRecording = { recordings.append($0) }
            reader.toggleFollowRead()
            try await backgroundWait { recordings.count == 1 }
            reader.enterDrill(track: .wordSpelling, index: 0)
            reader.enterDrill(track: .readAloud, index: 0)
            let sentence = reader.currentReadTargetSentence
            reader.toggleFollowRead()
            try await backgroundWait { recordings.count == 2 }
            let wav = Data(repeating: 2, count: 256)
            recordings[0](Data(repeating: 1, count: 256))
            recordings[1](wav)
            try await backgroundWait { !media.checks.isEmpty }
            try expect(media.received == [wav], "previous exercise recording reached the recognizer")
            reader.toggleFollowRead()
            try await backgroundWait { recordings.count == 3 }
            media.checks[0].resume(returning: sentence)
            try await backgroundWait { media.returned == 1 }
            try expect(reader.isRecordingFollowRead && reader.latestReadResult == nil && reader.passedDrillIDs.isEmpty, "late check credited a retry")
            recordings[2](wav)
            try await backgroundWait { media.checks.count == 2 }
            reader.pauseForCallActivity()
            media.checks[1].resume(returning: nil)
            try await backgroundWait { media.returned == 2 }
            try expect(!reader.isCheckingReadAloud && !reader.isReplayingFollowRead && !media.isPlaying, "stale recording played into the call")
        }),

        ("PBK-022 finding a word and following the example are ungraded, independent reading starts silently", {
            let store = try fixture(); defer { remove(store) }
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            let audio = FakeBookAudio()
            let asr = FakeEnglishRecognizer("This is a potato.")
            let reader = PictureBookReader(store: store, libraryRoot: root, audio: audio, englishRecognizer: asr)
            reader.openBook(reader.summaries[0], startAt: 1)
            audio.finishCurrent(normally: true)
            reader.chooseStudyWord("this")
            try expect(!reader.studyWordFound, "function word accepted")
            reader.chooseStudyWord("potato.")
            try expect(reader.studyWordFound && reader.studyTarget?.word == "potato", "learning target missing")
            reader.startLocalRecording = { receive in receive(Data(repeating: 1, count: 256)) }
            reader.toggleFollowRead()
            try await backgroundWait { reader.isPageReadPassed(1) }
            let plays = audio.plays.count
            reader.startDrills()
            try expect(reader.studyTarget == nil && !reader.answered && reader.practice.stars == 0 &&
                       reader.starLimit == BookPractice.maxStars && audio.plays.count == plays, "practice leaked an answer or credited the exam")
            reader.playCurrentOriginalAudio()
            reader.enterDrill(track: .readAloud, index: 0)
            try expect(reader.starLimit == 2 && reader.usedHint && !reader.isPlayingOriginal, "stopping the example bypassed help")
            reader.toggleFollowRead()
            try await backgroundWait { reader.answered }
            try expect(reader.earnedStars == 2 && reader.reviewCount == 1, "demonstrated reading mis-scored")
            reader.nextPage()
            asr.nextTranscript = ""
            reader.toggleFollowRead()
            try await backgroundWait { reader.latestReadResult != nil }
            try expect(!reader.answered && reader.starLimit == BookPractice.maxStars && reader.reviewCount == 1, "silence penalized or credited")
            asr.nextTranscript = reader.currentReadDrill?.sentence
            reader.toggleFollowRead()
            try await backgroundWait { reader.answered }
            try expect(reader.earnedStars == BookPractice.maxStars, "lost stars after unheard recording")
        }),
        ("PBK-023 restarts and speech segmentation keep negation, exact counts, and word order", {
            for pair in [("This is a pear.", "This, this is a pair"), ("I see two birds.", "I see I see 2 birds"),
                         ("My toothbrush is red.", "my tooth brush is red"), ("I cannot swim.", "I can not swim."),
                         ("It is blue.", "it's blue"), ("I like ice cream.", "I like ice-cream"),
                         ("I write a letter.", "Hmm. I right uh letter."), ("It costs five dollars.", "It costs $5."),
                         ("Twenty-five cents.", "¢25."), ("I read my schoolwork.", "I read my school work."),
                         ("This is a bee.", "Um, this is a be."),
                         ("I have four toys for you.", "I have for toys for you."),
                         ("I see a red deer.", "I see a read dear."),
                         ("This is corn.", "This is corn. This is corn."),
                         ("This is a potato.", "This is a a potato."),
                         ("The little girl is looking for her dog. She looks under the bed.", "The little girl looking for her dog. She looks under the bed.")] {
                try expect(ReadAloudEvaluator.evaluate(expected: pair.0, heard: pair.1).passed, "rejected natural speech: \(pair)")
            }
            for pair in [("I can swim.", "I can't swim"), ("I cannot swim.", "I can swim"),
                         ("I cannot swim.", "I can not not swim."),
                         ("Go go home!", "go home"), ("A dog runs.", "a cat a dog runs"),
                         ("I see two birds.", "I see three birds"), ("That is a pen.", "that is a pencil"),
                         ("I have five cents.", "I have $5."), ("We cannot go.", "we can go")] {
                try expect(!ReadAloudEvaluator.evaluate(expected: pair.0, heard: pair.1).passed, "false pass: \(pair)")
            }
        }),
        ("PBK-024 all text pages, one exact spelling per new prompt and a small set of representative sentences", {
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            var book = try syntheticLesson(root)
            for text in ["This is a carrot.", "This is a potato.", "This is a pea.", "This is a ____.", "happy sad"] {
                var page = book.pages[1]
                page.index = book.pages.count
                page.text = text
                book.pages.append(page)
            }
            let drills = book.effectiveDrills
            try expect(drills.readAloud.map(\.pageIndex) == Array(1...6) && drills.sentenceBuilding.count == 3, "omitted pages or duplicated the sentence bank")
            try expect(drills.wordSpelling.map(\.word) == ["potato", "broccoli", "corn", "carrot", "pea"], "lost new words or duplicated prompts")
            let old = try JSONDecoder().decode(BookPractice.self, from: Data(#"{"results":{},"total":1}"#.utf8))
            var saved = old
            let first = drills.exercises[0]
            saved.results[first.key] = .init(completed: true)
            saved.reconcile(drills.exercises)
            try expect(!saved.finished && saved.completed == 1 && saved.stars == 0 && saved.resumeKey == drills.exercises[1].key, "old badge awarded new tasks")
        }),
        ("PBK-026 a selected repeated word has one slot without a visible answer or an invented sentence", {
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            var book = try syntheticLesson(root)
            book.id = "raz-b-61"; book.level = "B"; book.order = 61
            book.pages[1].text = "A bed near the bed."
            book.pages[2].text = "A bed near a window."
            let tasks = book.effectiveDrills.wordSpelling
            try expect(tasks.count == 1 && tasks.first?.maskedSentence == "A ____ …" &&
                       tasks.first?.sentence == book.pages[1].text && tasks.first?.word == "bed", "repeated answer exposed or omitted")
            book.id = "fx-unknown"
            try expect(!book.effectiveDrills.wordSpelling.contains { $0.word == "bed" && $0.pageIndex == 1 }, "auto-selected an ambiguous repeated word")
        }),
        ("PBK-025 hints and corrections survive relaunch and switching input until independently retried", {
            let store = try fixture(); defer { remove(store) }
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            var clock = Date(timeIntervalSince1970: 1_765_000_000)
            @MainActor func makeReader() -> PictureBookReader { PictureBookReader(store: store, libraryRoot: root, audio: FakeBookAudio(), practiceClock: { clock }) }
            let first = makeReader()
            let book = first.summaries[0]
            first.openBook(book)
            first.startDrills(track: .wordSpelling)
            first.requestClue()
            let clue = first.clue
            first.handleSpellingKey("p")
            first.requestClue()
            try expect(clue != nil && clue == first.clue && first.typedLetters.count == 1 && first.practice.stars == 0, "hint revealed another letter")
            first.closeBook()
            let reader = makeReader()
            reader.continueLesson(book)
            try expect(reader.usedHint && reader.clue == clue && reader.typedLetters.isEmpty && reader.starLimit == 2, "reopening same day reset the hint")
            for c in "potato" { reader.handleSpellingKey(c) }
            try expect(reader.earnedStars == 2, "help earned full marks")
            reader.nextPage()
            // 8-letter "broccoli" allows 1 accidental slip without losing full 3-star growth; a 2nd slip lowers to 2.
            reader.handleSpellingKey("x")
            try expect(reader.starLimit == BookPractice.maxStars, "single slip on long word was penalized harshly")
            reader.closeBook()
            reader.continueLesson(book)
            reader.handleSpellingKey("y")
            reader.enterDrill(track: .wordSpelling, index: 1)
            for c in "broccoli" { reader.handleSpellingKey(c) }
            try expect(reader.earnedStars == 2, "switching bypassed repeated errors")
            reader.nextPage()
            for c in "corn" { reader.handleSpellingKey(c) }
            let tasks = reader.exercises.filter { $0.track == .wordSpelling }
            try expect(reader.earnedStars == BookPractice.maxStars && reader.practice.stars(for: tasks) == 2 && reader.practice.stars < BookPractice.maxStars, "bad aggregate")
            reader.nextPage()
            reader.requestClue()
            try expect(reader.clue?.contains("4 个字母") == true && reader.clue?.contains("This") == false,
                       "sentence clue gave the first word away")
            reader.sentenceKeyboardMode = true
            reader.sentenceTypedInput = "this is a potato"
            reader.checkTypedSentence()
            try expect(reader.earnedStars == 2 && reader.reviewCount == 3, "input mode bypassed help")
            reader.startReview()
            while reader.stage != .finished {
                if let word = reader.currentWordSpellDrill?.word {
                    for c in word { reader.handleSpellingKey(c) }
                } else { reader.sentenceTypedInput = reader.currentSentenceDrill?.sentence ?? ""; reader.checkTypedSentence() }
                try expect(reader.earnedStars == BookPractice.maxStars, "replay couldn't improve")
                reader.nextPage()
            }
            try expect(reader.reviewStars == BookPractice.maxStars && reader.practice.stars(for: tasks) == BookPractice.maxStars && reader.practice.stars < BookPractice.maxStars, "short practice awarded a course score")

            reader.enterDrill(track: .wordSpelling, index: 2)
            reader.requestClue()
            try expect(reader.starLimit == 2 && reader.usedHint, "same-day hint missing")
            clock = clock.addingTimeInterval(86_400)
            reader.enterDrill(track: .wordSpelling, index: 2)
            try expect(reader.starLimit == BookPractice.maxStars && !reader.usedHint, "old hint blocked a new attempt")
            reader.handleSpellingKey("x")
            try expect(!reader.usedHint && reader.clue == nil, "a new mistake resurrected yesterday's clue")
        }),
        ("PBK-025 rating separates unanswered review items from earned stars and requires completion", {
            let store = try fixture(); defer { remove(store) }
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            let reader = PictureBookReader(store: store, libraryRoot: root, audio: FakeBookAudio())
            reader.openBook(reader.summaries[0])
            reader.startDrills(track: .wordSpelling)
            for _ in 0..<3 { reader.nextPage() }
            try expect(reader.startReview() && reader.reviewQueue.count == 3, "review missing skipped items")
            for c in reader.currentWordSpellDrill?.word ?? "" { reader.handleSpellingKey(c) }
            for _ in 0..<3 { reader.nextPage() }
            try expect(reader.stage == .finished && reader.reviewScores.count == 1 && reader.reviewStars == 2,
                       "skips reduced a 3-star answer to one star or awarded full mastery")
            try expect(BookPractice.rating(17, scored: 6, total: 6) == 3 && BookPractice.rating(14, scored: 5, total: 5) == 2,
                       "six-item threshold changed")
        }),
        ("PBK-035 five-star detail survives SQLite, retry, a changed exercise and a second migration", {
            let store = try fixture(); defer { remove(store) }
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            let book = try syntheticLesson(root)
            let tasks = book.effectiveDrills.exercises
            let now = Date(timeIntervalSinceReferenceDate: 750_000_000)
            var past = [String: BookPractice.Result]()
            for (i, task) in tasks.prefix(5).enumerated() {
                past[task.key] = .init(completed: true, interval: 1, due: now, bestStars: i + 1)
            }
            past[tasks[5].key] = .init(due: now, pendingLimit: 3)
            past["2/17/old"] = .init(completed: true, interval: 2, bestStars: 4)
            let data = try JSONEncoder().encode(past)
            let json = Data(#"{"results":\#(String(decoding: data, as: UTF8.self)),"total":7}"#.utf8)
            let plan = try JSONDecoder().decode(BookPractice.self, from: json)
            try expect(plan.starScale == 3 && plan.fiveStarResults == past &&
                       tasks.prefix(5).map { plan.results[$0.key]?.bestStars } == [2, 2, 2, 2, 3], "original per-task scores lost")
            let pending = plan.results[tasks[5].key]
            try expect(pending?.hasUsedHint(at: now) == true && pending?.effectiveLimit(at: now.addingTimeInterval(86_400)) == 3,
                       "old hint did not expire on a new day")
            var record = PictureBookProgress(bookID: book.id, lastPageIndex: 2, completedCount: 1)
            record.practice = plan
            try store.saveBookProgress(record)
            let reader = PictureBookReader(store: store, libraryRoot: root, audio: FakeBookAudio(), practiceClock: { now })
            reader.openBook(reader.summaries[0])
            try expect(reader.fiveStarGrades.count == 6 && reader.fiveStarGrades.contains { $0.id == tasks[3].key && $0.stars == 4 }
                       && reader.practice.results["2/17/old"] == nil, "original marks hidden or counted as active tasks")
            reader.startDrills(track: .wordSpelling)
            for c in "potato" { reader.handleSpellingKey(c) }
            let reloaded = try store.bookProgress().first
            try expect(reloaded?.practice?.results[tasks[3].key]?.bestStars == 3 && reloaded?.practice?.fiveStarResults == past &&
                       reloaded?.lastPageIndex == 2 && reloaded?.completedCount == 1, "retry changed old marks or bookmark")
            let three = try JSONDecoder().decode(BookPractice.self, from: Data(#"{"starScale":3,"results":{"k":{"bestStars":3,"completed":true,"interval":1}}}"#.utf8))
            try expect(three.fiveStarResults == nil && three.results["k"]?.bestStars == 3, "fabricated a previous five-star score")
            try store.clear()
            try expect(try store.bookProgress().isEmpty, "clearing retained grades")
        }),
        ("PBK-031 silent reading mutes follow-read speech, returnToShelf keeps filters, study word tracks index and speech clears status", {
            let store = try fixture(); defer { remove(store) }
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            let audio = FakeBookAudio()
            let asr = FakeEnglishRecognizer("This is a potato.")
            let reader = PictureBookReader(store: store, libraryRoot: root, audio: audio, englishRecognizer: asr)
            var spoken = [String]()
            reader.speakLily = { spoken.append($0) }
            reader.autoPlayOriginal = false
            reader.autoLilyGuide = false
            reader.openShelf()
            reader.shelfReadFilter = .unread
            reader.shelfScope = .wholeLevel
            reader.shelfSearch = "Test"
            reader.openBook(reader.summaries[0], startAt: 1)
            reader.chooseStudyWord("potato.", at: 3)
            try expect(reader.studyWordFound && reader.studySelectionIndex == 3, "study word did not record exact index")
            reader.startLocalRecording = { $0(RealtimeNarrator.wave(Data(repeating: 4, count: 2048))) }
            reader.toggleFollowRead()
            try await backgroundWait { reader.latestReadResult?.passed == true }
            try expect(spoken.isEmpty, "silent reading still spoke after follow-read")
            reader.startLocalRecording = { $0(RealtimeNarrator.wave(Data(repeating: 0, count: 4096))) }
            reader.toggleFollowRead()
            try await backgroundWait { reader.statusHint.contains("没有录到声音") }
            try expect(spoken.isEmpty, "silent reading still spoke on silent recording")
            reader.speakCurrentLilyGuide()
            try expect(reader.statusHint == "莉莉正在陪你读…" && spoken.count == 1, "explicit guide tap did not speak")
            reader.lilySpeechDidFinish()
            try expect(reader.statusHint.isEmpty, "status hint stayed stuck after Lily finished speaking")
            reader.returnToShelf()
            try expect(reader.shelfPresented && reader.shelfScope == .wholeLevel && reader.shelfReadFilter == .unread && reader.shelfSearch == "Test",
                       "returnToShelf erased the user's shelf filters")
        }),
        ("PBK-032 slow original playback uses 0.8x rate and spoken guidance stays pure Mandarin", {
            @MainActor final class RateAudio: PictureBookAudioPlaying {
                var isPlaying = false
                var rates = [Float]()
                func playSegment(url: URL, start: Double?, end: Double?, onFinish: @escaping @MainActor (Bool) -> Void) {
                    playSegment(url: url, start: start, end: end, rate: 1.0, onFinish: onFinish)
                }
                func playSegment(url: URL, start: Double?, end: Double?, rate: Float, onFinish: @escaping @MainActor (Bool) -> Void) {
                    rates.append(rate); isPlaying = true; onFinish(true); isPlaying = false
                }
                func playData(_ data: Data, onFinish: @escaping @MainActor (Bool) -> Void) { onFinish(true) }
                func stop() { isPlaying = false }
            }
            let store = try fixture(); defer { remove(store) }
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            let audio = RateAudio()
            let reader = PictureBookReader(store: store, libraryRoot: root, audio: audio, englishRecognizer: FakeEnglishRecognizer("This is"))
            var spoken = [String]()
            reader.speakLily = { spoken.append($0) }
            reader.openBook(reader.summaries[0], startAt: 1)
            reader.slowOriginalAudio = true
            reader.playCurrentOriginalAudio()
            try expect(audio.rates == [1.0, 0.8], "slow mode did not request 0.8x playback: \(audio.rates)")
            let partial = ReadAloudEvaluator.evaluate(expected: "This is a potato.", heard: "This is")
            let hasASCII = { (s: String) in s.unicodeScalars.contains { ($0.value >= 65 && $0.value <= 90) || ($0.value >= 97 && $0.value <= 122) } }
            try expect(partial.feedbackZh.contains("potato") && partial.feedbackZh.contains("已经读对"), "screen feedback lacked praise or visual word cue")
            try expect(!hasASCII(partial.spokenFeedbackZh), "spoken read-aloud feedback fed English into Mandarin TTS: \(partial.spokenFeedbackZh)")
            reader.startDrills(track: .wordSpelling)
            spoken.removeAll()
            reader.requestClue()
            try expect(spoken.count == 1 && !hasASCII(spoken[0]), "spoken spelling clue fed Latin letter into Mandarin TTS: \(spoken)")
            let cleanActivity = PictureBookReader.pureMandarinSpeech("看看餐桌，选一样菜，用 This is… 介绍它。")
            try expect(!hasASCII(cleanActivity) && cleanActivity.contains("书里的句型"), "pureMandarinSpeech leaked English: \(cleanActivity)")
        }),
        ("PBK-033 local teacher narration streams chunks immediately and isolates cancellation", {
            @MainActor final class FakeStreamPlayer: StreamPCMPlaying {
                var begins = 0
                var stops = 0
                var chunks = [Data]()
                var finishWaiter: CheckedContinuation<Void, Error>?
                func begin() throws { begins += 1 }
                func enqueue(_ pcm: Data) { chunks.append(pcm) }
                func finish() async throws {
                    try await withCheckedThrowingContinuation { finishWaiter = $0 }
                }
                func stop() {
                    stops += 1
                    let w = finishWaiter; finishWaiter = nil
                    w?.resume(throwing: CancellationError())
                }
                func complete() {
                    let w = finishWaiter; finishWaiter = nil
                    w?.resume(returning: ())
                }
            }
            @MainActor final class FakeLocalTeacher: TeacherSpeech {
                var onChunk: (@MainActor (Data) -> Void)?
                var done: CheckedContinuation<Void, Error>?
                func prepare() async throws {}
                func speak(_ text: String, speaker: String, onChunk: @escaping @MainActor (Data) -> Void) async throws {
                    self.onChunk = onChunk
                    try await withCheckedThrowingContinuation { done = $0 }
                }
            }
            let store = try fixture(); defer { remove(store) }
            let root = try makeSyntheticBooksRoot(); defer { try? FileManager.default.removeItem(at: root) }
            let stream = FakeStreamPlayer()
            let teacher = FakeLocalTeacher()
            let voice = NativeVoice(streamPlayer: stream)
            let app = AppModel(store: store, keyProvider: { nil }, booksDirectory: root, bookAudio: FakeBookAudio(), nativeVoice: voice)
            voice.teacherSpeech = teacher
            voice.configure(backend: "auto", warm: false, style: "teacher")
            let message = ChatMessage(isUser: false, text: "你好呀，一起读绘本吧！")
            app.messages.append(message)
            app.toggleReadMessage(in: message.id)
            try await backgroundWait { teacher.done != nil }
            try expect(voice.preparing && !voice.speaking && stream.begins == 0, "started speaking before first chunk arrived")
            let firstChunk = Data(repeating: 3, count: 1920)
            let oldChunk = teacher.onChunk
            let oldDone = teacher.done
            teacher.done = nil
            oldChunk?(firstChunk)
            try expect(stream.begins == 1 && stream.chunks == [firstChunk] && app.readingSpeaking &&
                       !app.readingPreparing && app.readingTarget == .message(message.id), "first chunk lost the message target")
            app.toggleReadMessage(in: message.id)
            try expect(!voice.speaking && !voice.preparing && app.readingTarget == nil, "tapping the same message restarted synthesis")

            let reader = app.bookReader
            reader.autoLilyGuide = false
            reader.openBook(reader.summaries[0], startAt: 1)
            reader.speakCurrentLilyGuide()
            try await backgroundWait { teacher.done != nil }
            try expect(!reader.statusHint.isEmpty && app.readingPreparing, "guide lost its preparing status")
            let secondChunk = Data(repeating: 4, count: 1920)
            teacher.onChunk?(secondChunk)
            let stops = stream.stops
            oldChunk?(firstChunk)
            oldDone?.resume(throwing: CancellationError())
            teacher.done?.resume()
            try await backgroundWait { stream.finishWaiter != nil }
            try expect(stream.stops == stops && stream.chunks == [firstChunk, secondChunk] && app.readingSpeaking &&
                       !reader.statusHint.isEmpty, "late cancellation stopped the next guide")
            stream.complete()
            try await backgroundWait { !app.readingSpeaking && reader.statusHint.isEmpty }
        }),
        ("PBK-034 speech end detector, quiet voice normalization and silence pre-check work cleanly", {
            var detector = SpeechEndDetector()
            // Warmup & background hum never trigger early stop
            for _ in 0..<25 { try expect(!detector.observe(rms: 0.002, duration: 0.1), "silence alone triggered stop") }
            // Child speaks for 0.6s then pauses 1.9s -> auto finishes
            for _ in 0..<6 { try expect(!detector.observe(rms: 0.04, duration: 0.1), "stopped while child was speaking") }
            try expect(detector.heardSpeech, "failed to detect speech")
            var stopped = false
            for _ in 0..<20 {
                if detector.observe(rms: 0.002, duration: 0.1) { stopped = true; break }
            }
            try expect(stopped, "did not auto-stop after trailing silence")
            let silentWAV = RecordingBuffer.wrapWAV(pcm: Data(repeating: 0, count: 9600), sampleRate: 48000)
            try expect(!RecordingBuffer.hasAudibleSpeech(in: silentWAV), "pure silence WAV passed speech energy check")
            var quietSamples = Data(capacity: 200)
            for i in 0..<100 {
                var s = Int16(i % 2 == 0 ? 1200 : -1200).littleEndian
                withUnsafeBytes(of: &s) { quietSamples.append(contentsOf: $0) }
            }
            let boosted = RecordingBuffer.normalizeQuietVoice(quietSamples, peak: 1200.0 / 32768.0)
            let boostedPeak = boosted.withUnsafeBytes { raw -> Int16 in
                let ptr = raw.bindMemory(to: Int16.self)
                return ptr.map { abs(Int16(littleEndian: $0)) }.max() ?? 0
            }
            try expect(boostedPeak > 4500 && boostedPeak <= 32767, "quiet voice normalization did not lift amplitude safely: \(boostedPeak)")
            let spokenWAV = RecordingBuffer.wrapWAV(pcm: boosted, sampleRate: 48000)
            try expect(RecordingBuffer.hasAudibleSpeech(in: spokenWAV), "audible child WAV was rejected")
        }),
        ("PBK-009 offline read-aloud evaluator normalizes variants, highlights missing words, and avoids harsh scores", {
            // Exact match with punctuation & variant ("chili" -> "chile")
            let exact = ReadAloudEvaluator.evaluate(expected: "This is a chile pepper.", heard: "this is a chili pepper")
            try expect(exact.passed && exact.missingWords.isEmpty && exact.words.allSatisfy(\.matched), "chile/chili variant failed to pass")
            // Partial match flags missed content word clearly without numeric score
            let partial = ReadAloudEvaluator.evaluate(expected: "This is broccoli.", heard: "This is")
            try expect(!partial.passed && partial.missingWords == ["broccoli"] && partial.feedbackZh.contains("broccoli") && !partial.feedbackZh.contains("分"), "partial reading did not pinpoint missing word gently")
            // Wrong content word does not pass
            let wrong = ReadAloudEvaluator.evaluate(expected: "These are carrots.", heard: "These are potatoes")
            try expect(!wrong.passed && wrong.missingWords == ["carrots"], "wrong content word passed erroneously")
            // Silent / empty input prompts child to speak louder
            let empty = ReadAloudEvaluator.evaluate(expected: "This is corn.", heard: "   ")
            try expect(!empty.passed && empty.feedbackZh.contains("声音有点小"), "empty audio did not give gentle louder prompt")
        })
    ]
}

// Exercise the controller with both input methods, including repeated tiles.
// Shared by the synthetic regression and the optional local course audit.
@MainActor private func checkSpellingInputs(_ reader: PictureBookReader, index: Int, word: String, label: String) throws {
    reader.enterDrill(track: .wordSpelling, index: index)
    let keys = reader.letterBank.map(\.letter)
    try expect(Set(word).count < 2 || String(keys) != word, "spelling exposed the answer \(label)")
    for character in word {
        guard let key = reader.letterBank.first(where: { !$0.used && $0.letter == character }) else {
            throw PartnerError.message("TEST: missing letter tile \(label)")
        }
        reader.tapLetterTile(id: key.id)
    }
    try expect(reader.answered && reader.letterBank.allSatisfy(\.used), "letter tiles failed \(label)")
    reader.enterDrill(track: .wordSpelling, index: index)
    for character in word { reader.handleSpellingKey(character) }
    try expect(reader.answered && reader.spellingFeedback == .passed, "typed spelling failed \(label)")
}

@MainActor private func checkSentenceInputs(_ reader: PictureBookReader, index: Int, item: PictureBookSentenceDrill, label: String) throws {
    reader.sentenceKeyboardMode = false
    reader.enterDrill(track: .sentenceBuild, index: index)
    try expect(Set(item.words).count < 2 || reader.wordBank.map(\.word) != item.words, "sentence exposed the answer \(label)")
    for word in item.words {
        guard let tile = reader.wordBank.first(where: { !$0.used && $0.word == word }) else {
            throw PartnerError.message("TEST: missing word tile \(label)")
        }
        reader.tapWordTile(id: tile.id)
    }
    try expect(reader.answered && reader.wordBank.allSatisfy(\.used), "word tiles failed \(label)")
    reader.enterDrill(track: .sentenceBuild, index: index)
    reader.sentenceKeyboardMode = true
    reader.sentenceTypedInput = item.sentence
    reader.checkTypedSentence()
    try expect(reader.answered && reader.sentencePassed, "typed sentence failed \(label)")
}

// Optional read-only check of a single level's catalog and real on-disk assets.
// Progress goes to a disposable store. No audio is played, recorded or sent.
@MainActor func checkLevelABooks(at root: URL) throws {
    try checkPictureBookCourse(at: root, level: "A")
}

@MainActor func checkPictureBookCourse(at root: URL, level: String) throws {
    let catalog = try JSONDecoder().decode(PictureBookCatalog.self, from: Data(contentsOf: root.appendingPathComponent("catalog.json")))
    let store = try fixture(); defer { remove(store) }
    let audio = FakeBookAudio()
    let reader = PictureBookReader(store: store, libraryRoot: root, audio: audio, englishRecognizer: FakeEnglishRecognizer())
    reader.autoPlayOriginal = false
    reader.autoLilyGuide = false
    let books = reader.summaries
    let positions = Set(books.map { $0.learningPath.position })
    try expect(catalog.level == level && !books.isEmpty && catalog.books.count == books.count, "incomplete Level \(level) catalog")
    try expect(positions.count == books.count && !positions.contains(.max), "missing Level \(level) route")
    if level == "A" { try expect(books.count == 99 && positions == Set(1...99), "incomplete Level A route") }

    var read = 0, spell = 0, build = 0, pages = 0, clips = 0, aligned = 0, quizzes = 0, warmups = 0, choices = 0
    for summary in books {
        let id = String(format: "raz-%@-%02d", level.lowercased(), summary.order)
        try expect(summary.id == id && summary.level == level, "book outside Level \(level): \(summary.id)")
        reader.openBook(summary)
        guard let book = reader.activeBook, book.id == id, let plan = reader.activeDrills else {
            throw PartnerError.message("TEST: invalid lesson \(id)")
        }
        try expect(book.level == level && book.order == summary.order && book.title == summary.title &&
                   book.pages.count == summary.pageCount && book.coverURL != nil, "wrong book metadata \(id)")
        try expect(plan == book.effectiveDrills && !book.learningPath.goal.isEmpty && !book.learningPath.activity.isEmpty,
                   "invalid lesson plan \(id)")
        let spelling = plan.wordSpelling
        let keys = Set(book.spellingTargets.map { "\($0.page)-\($0.word)" })
        let actual = Set(spelling.map { "\($0.pageIndex ?? -1)-\($0.word)" })
        try expect(keys == actual && keys.count == book.spellingTargets.count, "lost planned targets \(id) \(keys.subtracting(actual))")
        let stories = book.pages.dropFirst().filter { id != "raz-a-25" || ![1, 10].contains($0.index) }
        try expect(plan.readAloud.map(\.sentence) == stories.map(\.text) &&
                   plan.readAloud.map(\.pageIndex) == stories.map(\.index), "incomplete reading coverage \(id)")
        try expect((1...3).contains(plan.sentenceBuilding.count), "unrepresentative sentence count \(id)")
        let missing = stories.filter { page in !spelling.contains { $0.pageIndex == page.index } }
        if !missing.isEmpty { print("\(id) read only (no new spelling): \(missing.map(\.index))") }
        if let lesson = RAZLesson.find(id) {
            try expect(book.titleZh == lesson.title && !lesson.title.isEmpty, "unmatched translated title \(id)")
        }
        try expect(!spelling.isEmpty && !plan.readAloud.isEmpty && !plan.sentenceBuilding.isEmpty,
                   "unexpected exercise tracks \(id)")
        try expect(Set(spelling.map(\.pageIndex)).count == spelling.count &&
                   Set(spelling.map(\.sentence)).count == spelling.count &&
                   Set(spelling.map(\.word)).count == spelling.count, "duplicate target \(id)")
        try expect(Set(plan.exercises.map(\.key)).count == plan.exercises.count, "duplicate progress key \(id)")
        if level == "A", book.order == 1 {
            try expect(spelling.map(\.word) == ["potato", "broccoli", "lettuce", "corn", "pepper", "cabbage", "carrots", "vegetables"] &&
                       spelling.first?.maskedSentence == "This is a ____.", "ambiguous first lesson")
        }

        let duration = try book.audioURL.map { try AVAudioPlayer(contentsOf: $0).duration }
        for (index, page) in book.pages.enumerated() {
            try expect(page.index == index && book.imageURL(for: page.image) != nil && page.isPureEnglishDisplayText,
                       "broken page \(id) \(index)")
            if id == "raz-a-25" && index == 1 {
                try expect(page.audioStart == nil && page.audioEnd == nil, "silent diagram used the next page’s audio")
            } else if book.audioAligned {
                try expect(page.hasAudioSlice && (page.audioEnd ?? .infinity) <= (duration ?? 0), "invalid clip \(id) \(index)")
                clips += 1
            } else {
                try expect(page.audioStart == nil && page.audioEnd == nil, "unverified clip \(id) \(index)")
            }
        }

        // A complex page may give a single sentence task. The image and audio
        // must always follow that sentence's source page, not the reading bookmark.
        func checkSource(_ index: Int?, _ text: String, _ image: String?, _ start: Double?, _ end: Double?, _ label: String) throws {
            guard let index, book.pages.indices.contains(index) else {
                throw PartnerError.message("TEST: missing source \(label)")
            }
            let page = book.pages[index]
            let area = book.illustrationArea(for: page.image, width: 100, height: 100)
            try expect(area.width > 0 && area.height > 0 && area.maxX <= 100.01 && area.maxY <= 100.01,
                       "invalid exercise crop \(label)")
            try expect(page.role == "story" && !text.isEmpty && page.text.contains(text) &&
                       page.image == image && page.audioStart == start && page.audioEnd == end, "wrong source \(label)")
            try expect(reader.currentContext?.bookID == id && reader.currentContext?.pageIndex == index &&
                       (reader.currentContext?.pageText == page.text || reader.currentContext?.pageText == text),
                       "wrong exercise context \(label)")
            let before = audio.plays.count
            reader.playCurrentOriginalAudio()
            if book.audioAligned, let url = book.audioURL {
                try expect(audio.plays.count == before + 1 && audio.plays.last == .init(url: url, start: start, end: end),
                           "wrong exercise clip \(label)")
            } else {
                try expect(audio.plays.count == before, "played unaligned audio \(label)")
            }
        }

        for (index, item) in plan.readAloud.enumerated() {
            reader.enterDrill(track: .readAloud, index: index)
            let label = "\(id) \(item.id)"
            try checkSource(item.pageIndex, item.sentence, item.image, item.audioStart, item.audioEnd, label)
            try expect(reader.currentReadTargetSentence == item.sentence &&
                       ReadAloudEvaluator.evaluate(expected: item.sentence, heard: item.sentence).passed,
                       "reference transcript failed \(label)")
        }
        for (index, item) in spelling.enumerated() {
            let label = "\(id) \(item.id)"
            let mask = item.maskedSentence
            let restored = mask.replacingOccurrences(of: "____", with: item.word).lowercased()
            let original = item.sentence.lowercased()
            let exact = restored == original
            let repeated = restored.hasSuffix(" …") && original.hasPrefix(restored.dropLast(2))
                && original.components(separatedBy: item.word).count > 2
            try expect(mask.components(separatedBy: "____").count == 2 && (exact || repeated) &&
                       !item.hintZh.isEmpty && item.hintZh != "拼出空格里的词" && !["this", "the", "is", "are"].contains(item.word.lowercased()),
                       "ambiguous word \(label)")
            try expect(plan.readAloud.contains { $0.pageIndex == item.pageIndex } &&
                       book.spellingTargets.contains { $0.word == item.word && $0.page == item.pageIndex }, "unpaired spelling \(label)")
            try checkSpellingInputs(reader, index: index, word: item.word, label: label)
            try checkSource(item.pageIndex, item.sentence, item.image, item.audioStart, item.audioEnd, label)
        }
        for (index, item) in plan.sentenceBuilding.enumerated() {
            let label = "\(id) \(item.id)"
            try expect(item.words.joined(separator: " ") + item.punctuation == item.sentence, "broken sentence \(label)")
            try checkSentenceInputs(reader, index: index, item: item, label: label)
            try checkSource(item.pageIndex, item.sentence, item.image, item.audioStart, item.audioEnd, label)
        }

        if reader.listeningPages.count >= 2 {
            let targets = Set(reader.listeningPages.map(\.index))
            var seen = Set<Int>()
            reader.goToPage(0, autoPlay: false)
            reader.startListening()
            for _ in targets {
                guard let page = reader.sourcePage, seen.insert(page.index).inserted else {
                    throw PartnerError.message("TEST: missing or repeated listening target \(id)")
                }
                let choices = Set(reader.listeningChoices.map(\.index))
                try expect(choices.count == min(3, targets.count) && choices.isSubset(of: targets) &&
                           choices.contains(page.index) && audio.plays.last?.start == page.audioStart,
                           "listening choices or clip mismatch \(id)")
                reader.choosePicture(page.index)
                try expect(reader.listeningCorrect, "correct picture rejected \(id)")
                reader.nextPage()
            }
            warmups += 1
            choices += seen.count
        }
        read += plan.readAloud.count
        spell += spelling.count
        build += plan.sentenceBuilding.count
        pages += book.pages.count
        quizzes += book.quiz.count
        if book.audioAligned { aligned += 1 }
    }
    print("Level \(level): \(books.count) books, \(pages) pages, \(read) read, \(spell) spell, \(build) build, \(read + spell + build) exercises, \(aligned) books with \(clips) clips, \(warmups) books with \(choices) listening prompts, \(quizzes) archived quiz items")
}
