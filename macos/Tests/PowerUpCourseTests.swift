import Foundation
import AppKit
import AVFoundation

@MainActor private final class FakePowerUpAudio: PowerUpAudioPlaying {
    struct PlayCall: Equatable {
        var file: String
        var start: Double?
        var end: Double?
        var rate: Float
    }

    private(set) var isPlaying = false
    private(set) var currentFile: String?
    var playedCalls: [PlayCall] = []
    var playedDataBytes: [Data] = []
    var stopCount = 0
    private var pendingFinish: (@MainActor (Bool) -> Void)?

    func play(url: URL, fileID: String, start: Double?, end: Double?, rate: Float, onFinish: @escaping @MainActor (Bool) -> Void) {
        isPlaying = true
        currentFile = fileID
        playedCalls.append(PlayCall(file: fileID, start: start, end: end, rate: rate))
        pendingFinish = onFinish
    }

    func playData(_ data: Data, onFinish: @escaping @MainActor (Bool) -> Void) {
        isPlaying = true
        currentFile = "__recording_replay__"
        playedDataBytes.append(data)
        pendingFinish = onFinish
    }

    func stop() {
        stopCount += 1
        isPlaying = false
        currentFile = nil
        let cb = pendingFinish
        pendingFinish = nil
        cb?(false)
    }

    func takeCompletion() -> (@MainActor (Bool) -> Void)? {
        defer { pendingFinish = nil }
        return pendingFinish
    }

    func finishCurrent(completed: Bool = true) {
        isPlaying = false
        currentFile = nil
        let cb = pendingFinish
        pendingFinish = nil
        cb?(completed)
    }
}

@MainActor private final class FakeEnglishSpeaker: PowerUpEnglishSpeaking {
    struct SpokenCall: Equatable {
        var text: String
        var slow: Bool
    }
    private(set) var isSpeaking = false
    var spokenCalls: [SpokenCall] = []
    var stopCount = 0
    private var pendingFinish: (@MainActor () -> Void)?

    func speak(_ text: String, slow: Bool, onFinish: @escaping @MainActor () -> Void) {
        isSpeaking = true
        spokenCalls.append(SpokenCall(text: text, slow: slow))
        pendingFinish = onFinish
    }

    func stop() {
        stopCount += 1
        isSpeaking = false
        let cb = pendingFinish
        pendingFinish = nil
        cb?()
    }

    func finishCurrent() {
        isSpeaking = false
        let cb = pendingFinish
        pendingFinish = nil
        cb?()
    }
}

@MainActor private final class FakeCourseRecognizer: EnglishReadAloudRecognizing {
    var nextResult: String? = "boy"
    var calls = 0
    func recognizeEnglish(wavData: Data, contextualWords: [String]) async -> String? {
        calls += 1
        return nextResult
    }
}

private func makeSyntheticPowerUpCourse(at root: URL, includeInvalidSlice: Bool = false, initialReadItems: [PowerUpReadItem]? = nil) throws {
    let courseDir = root.appendingPathComponent("powerup-0", isDirectory: true)
    let unit0Dir = courseDir.appendingPathComponent("unit-00", isDirectory: true)
    let unit1Dir = courseDir.appendingPathComponent("unit-01", isDirectory: true)
    let fm = FileManager.default
    let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])

    for dir in [unit0Dir, unit1Dir] {
        for sub in ["pages", "cards", "audio", "videos", "docs"] {
            try fm.createDirectory(at: dir.appendingPathComponent(sub, isDirectory: true), withIntermediateDirectories: true)
        }
    }

    // Synthetic Unit 0 assets
    for img in ["pages/pb-04.jpg", "pages/ab-06.jpg", "pages/pb-07.jpg", "cards/fc-01.jpg", "cards/fc-07.jpg", "cards/fc-24.jpg", "cards/fc-25.jpg"] {
        try png.write(to: unit0Dir.appendingPathComponent(img))
    }
    for aud in ["audio/pb-0.01.mp3", "audio/pb-0.03.mp3", "audio/pb-0.04.mp3", "audio/ab-0.01.mp3", "audio/pb-0.07.mp3"] {
        try Data("ID3fake".utf8).write(to: unit0Dir.appendingPathComponent(aud))
    }
    try Data("WEBVTT\n\n00:00:01.000 --> 00:00:03.000\nA bus, a bird, a boat, a book, a cat!\n".utf8)
        .write(to: unit0Dir.appendingPathComponent("videos/u0-01-objects.vtt"))

    let unit0 = PowerUpUnit(
        id: "unit-00", courseID: "powerup-0", unitNumber: 0,
        title: "Hello", titleZh: "你好 · 预备启程", literacyStage: "listening_speaking_only",
        outcomesZh: ["打招呼", "认识 5 个高频词", "数字 1-6", "六种颜色"],
        keyPatterns: ["Hello, I'm ...", "It's a ..."],
        phonicsFocus: "Listening & speaking rhythm", crossCurricularTopic: "Hello",
        vocabulary: [
            PowerUpFlashcard(id: "fc-24", number: 24, group: "objects", word: "bus", zh: "公交车", image: "cards/fc-24.jpg", audio: "audio/pb-0.03.mp3", audioStart: nil, audioEnd: nil),
            PowerUpFlashcard(id: "fc-07", number: 7, group: "numbers", word: "one", zh: "1", image: "cards/fc-07.jpg", audio: "audio/pb-0.04.mp3", audioStart: 0.85, audioEnd: 2.00),
            PowerUpFlashcard(id: "fc-01", number: 1, group: "colours", word: "red", zh: "红色", image: "cards/fc-01.jpg", audio: "audio/pb-0.07.mp3", audioStart: nil, audioEnd: nil),
        ],
        lessons: [
            PowerUpLesson(
                id: "u00-l01", order: 1, kind: "hello", badge: "Hello · Lesson 1",
                title: "Hello! Meet the Friendly Family", titleZh: "启程打招呼", pbPage: 4, abPage: 4,
                outcomeZh: "打招呼", lilyOpeningZh: "欢迎登船！",
                cards: [
                    PowerUpCard(
                        id: "u00-l01-c1", type: "readAloud", titleEn: "Read greetings", titleZh: "主动朗读",
                        lilyGuideZh: "大声读出来！",
                        readItems: initialReadItems ?? [
                            PowerUpReadItem(id: "u0-r1", sentenceEn: "Hello, Mum.", meaningZh: "你好，妈妈。", image: "cards/fc-24.jpg", audio: "audio/pb-0.01.mp3", audioStart: nil, audioEnd: nil)
                        ]
                    ),
                    PowerUpCard(
                        id: "u00-l01-c2", type: "sentenceBuild", titleEn: "Build greeting", titleZh: "句型拼装",
                        lilyGuideZh: "排好词块！",
                        sentenceItems: [
                            PowerUpSentenceItem(id: "u0-s1", sentenceEn: "Hello, I'm Jim.", words: ["Hello,", "I'm", "Jim"], punctuation: ".", hintZh: "你好，我是吉姆。", image: "cards/fc-24.jpg", audio: "audio/pb-0.01.mp3", audioStart: nil, audioEnd: nil)
                        ]
                    ),
                ]
            ),
            PowerUpLesson(
                id: "u00-l02", order: 2, kind: "vocabulary1", badge: "Hello · Lesson 2",
                title: "Objects", titleZh: "身边 5 词", pbPage: 5, abPage: 5,
                outcomeZh: "拼读 5 词", lilyOpeningZh: "拼出单词！",
                cards: [
                    PowerUpCard(
                        id: "u00-l02-c1", type: "wordSpell", titleEn: "Spell Hello words", titleZh: "主动拼词",
                        lilyGuideZh: "拼一拼！",
                        spellItems: [
                            PowerUpSpellItem(id: "sp-u0-bus", word: "bus", hintZh: "公交车", sentenceFrameEn: "It's a ____.", image: "cards/fc-24.jpg", audio: "audio/pb-0.03.mp3", audioStart: nil, audioEnd: nil),
                            PowerUpSpellItem(id: "sp-u0-cat", word: "cat", hintZh: "小猫", sentenceFrameEn: "It's a ____.", image: "cards/fc-25.jpg", audio: "audio/pb-0.03.mp3", audioStart: nil, audioEnd: nil),
                        ]
                    )
                ]
            ),
            PowerUpLesson(
                id: "u00-l03", order: 3, kind: "numbers", badge: "Hello · Lesson 3",
                title: "Numbers 1-6", titleZh: "数字 1-6", pbPage: 6, abPage: 6,
                outcomeZh: "听数选数", lilyOpeningZh: "一起数数！",
                cards: [
                    PowerUpCard(
                        id: "u00-l03-c1", type: "officialActivity", titleEn: "Numbers", titleZh: "分段选数",
                        lilyGuideZh: "逐题听音！", activityMode: "chooseNumber",
                        referenceImage: "pages/ab-06.jpg", activityAudio: "audio/ab-0.01.mp3",
                        items: [
                            PowerUpActivityItem(id: "u0-ab6-1", promptEn: "1. Cats", promptZh: "几只猫？", image: "cards/fc-25.jpg", options: ["1", "2", "3"], optionImages: nil, correctIndex: 2, feedbackZh: "Three cats!", audioStart: 1.05, audioEnd: 3.00),
                            PowerUpActivityItem(id: "u0-ab6-2", promptEn: "2. Buses", promptZh: "几辆车？", image: "cards/fc-24.jpg", options: ["1", "2", "3"], optionImages: nil, correctIndex: 1, feedbackZh: "Two buses!", audioStart: 6.10, audioEnd: 7.80),
                        ]
                    )
                ]
            ),
            PowerUpLesson(
                id: "u00-l04", order: 4, kind: "colours", badge: "Hello · Lesson 4",
                title: "Colours", titleZh: "六种颜色", pbPage: 7, abPage: 7,
                outcomeZh: "颜色辨识", lilyOpeningZh: "彩色巴士！",
                cards: [
                    PowerUpCard(
                        id: "u00-l04-c1", type: "officialActivity", titleEn: "Bus colours", titleZh: "彩色巴士",
                        lilyGuideZh: "判断对错！", activityMode: "tickOrCross",
                        referenceImage: "pages/pb-07.jpg", activityAudio: "audio/pb-0.07.mp3",
                        items: [
                            PowerUpActivityItem(id: "u0-pb7-1", promptEn: "Bus 3 is purple", promptZh: "3号是紫色吗？", image: nil, options: ["✓", "✗"], optionImages: nil, correctIndex: 0, feedbackZh: "对啦！", audioStart: 0.75, audioEnd: 3.50),
                        ]
                    )
                ]
            ),
        ],
        homeBookletPages: [], craftPdf: nil, craftPreviewImage: nil
    )

    // Synthetic Unit 1 assets
    for img in ["pages/pb-08.jpg", "pages/ab-08.jpg", "pages/pb-17.jpg", "cards/fc-26.jpg", "cards/fc-29.jpg", "cards/fc-33.jpg", "cards/cameron-eval-1.jpg", "cards/cameron-eval-4.jpg"] {
        try png.write(to: unit1Dir.appendingPathComponent(img))
    }
    for aud in ["audio/pb-1.01.mp3", "audio/pb-1.02.mp3", "audio/ab-1.01.mp3", "audio/pb-1.20.mp3"] {
        try Data("ID3fake".utf8).write(to: unit1Dir.appendingPathComponent(aud))
    }
    try Data("WEBVTT\n\n00:00:01.000 --> 00:00:03.500\n<b>Boy:</b> What's your name?\n\n00:00:04.000 --> 00:00:06.000\n<b>Girl:</b> My name's Chen.\n".utf8)
        .write(to: unit1Dir.appendingPathComponent("videos/u1-01-chant.vtt"))

    let vocab1 = [
        PowerUpFlashcard(id: "fc-26", number: 26, group: "vocab1", word: "boy", zh: "男孩", image: "cards/fc-26.jpg", audio: "audio/pb-1.02.mp3", audioStart: 0.4, audioEnd: 1.8),
        PowerUpFlashcard(id: "fc-29", number: 29, group: "vocab1", word: "man", zh: "男士", image: "cards/fc-29.jpg", audio: "audio/pb-1.02.mp3", audioStart: 2.0, audioEnd: 3.5),
    ]
    let l1Cards: [PowerUpCard] = [
        PowerUpCard(
            id: "u01-l01-c1", type: "pageExplore", titleEn: "PB p.8", titleZh: "大图探索",
            lilyGuideZh: "先在画里找一找小海鸥和新朋友。",
            pageImages: ["pages/pb-08.jpg"],
            audioTracks: [PowerUpAudioTrack(id: "pb-1.01", titleEn: "1.01", titleZh: "对话", file: "audio/pb-1.01.mp3", scriptEn: "Look, a family!")],
            hotspots: [
                PowerUpHotspot(id: "hs-bird", labelEn: "Hidden bird!", labelZh: "隐藏海鸥", x: 0.28, y: 0.44, radius: 0.08, isBonus: true),
                PowerUpHotspot(id: "hs-boy", labelEn: "boy", labelZh: "男孩", x: 0.41, y: 0.71, radius: 0.08, isBonus: false),
            ]
        ),
        PowerUpCard(
            id: "u01-l01-c2", type: "flashcardSpeak", titleEn: "Say words", titleZh: "闪卡跟读",
            lilyGuideZh: "点麦克风跟着读一读。",
            cardIDs: ["fc-26", "fc-29"], chantAudio: "audio/pb-1.02.mp3"
        ),
        PowerUpCard(
            id: "u01-l01-c3", type: "officialActivity", titleEn: "How old? (PB p.17)", titleZh: "分段听年龄",
            lilyGuideZh: "逐题听年龄选数字。",
            activityMode: "chooseNumber",
            referenceImage: "pages/pb-17.jpg", activityAudio: "audio/pb-1.20.mp3",
            items: [
                PowerUpActivityItem(
                    id: "pb17-1", promptEn: "1. Sister", promptZh: "姐姐几岁了？", image: nil,
                    options: ["2", "4", "5", "6"], optionImages: nil, correctIndex: 3, feedbackZh: "姐姐 6 岁！",
                    audioStart: includeInvalidSlice ? 15.0 : 0.40, audioEnd: includeInvalidSlice ? 5.0 : 13.55
                ),
                PowerUpActivityItem(
                    id: "pb17-2", promptEn: "2. Friend", promptZh: "朋友几岁了？", image: nil,
                    options: ["2", "4", "5", "6"], optionImages: nil, correctIndex: 2, feedbackZh: "朋友 5 岁！",
                    audioStart: 18.85, audioEnd: 31.10
                ),
                PowerUpActivityItem(
                    id: "pb17-3", promptEn: "3. Brother", promptZh: "弟弟几岁了？", image: nil,
                    options: ["2", "4", "5", "6"], optionImages: nil, correctIndex: 0, feedbackZh: "弟弟 2 岁！",
                    audioStart: 36.25, audioEnd: 51.00
                ),
            ]
        ),
        PowerUpCard(
            id: "u01-l01-c4", type: "wordSpell", titleEn: "Spell words", titleZh: "主动拼词",
            lilyGuideZh: "拼出核心单词！",
            spellItems: [
                PowerUpSpellItem(id: "sp-boy", word: "boy", hintZh: "男孩", sentenceFrameEn: "He's a ____.", image: "cards/fc-26.jpg", audio: "audio/pb-1.02.mp3", audioStart: 0.4, audioEnd: 1.8),
                PowerUpSpellItem(id: "sp-mum", word: "mum", hintZh: "妈妈", sentenceFrameEn: "She's my ____.", image: "cards/fc-33.jpg", audio: "audio/pb-1.02.mp3", audioStart: 2.0, audioEnd: 3.5),
            ]
        ),
        PowerUpCard(
            id: "u01-l01-c5", type: "sentenceBuild", titleEn: "Build sentences", titleZh: "句型组句",
            lilyGuideZh: "排好单词！",
            sentenceItems: [
                PowerUpSentenceItem(id: "sb-1", sentenceEn: "What's your name?", words: ["What's", "your", "name"], punctuation: "?", hintZh: "问别人叫什么名字", image: "cards/fc-26.jpg", audio: "audio/pb-1.01.mp3", audioStart: 1.0, audioEnd: 3.0),
                PowerUpSentenceItem(id: "sb-2", sentenceEn: "How old are you?", words: ["How", "old", "are", "you"], punctuation: "?", hintZh: "问别人几岁了", image: "cards/fc-29.jpg", audio: "audio/pb-1.01.mp3", audioStart: 3.2, audioEnd: 5.0),
            ]
        ),
        PowerUpCard(
            id: "u01-l01-c6", type: "readAloud", titleEn: "Read aloud", titleZh: "主动朗读",
            lilyGuideZh: "大声读出来！",
            readItems: [
                PowerUpReadItem(id: "ra-1", sentenceEn: "This is my mum.", meaningZh: "这是我的妈妈。", image: "cards/fc-33.jpg", audio: "audio/pb-1.01.mp3", audioStart: 0.5, audioEnd: 2.5)
            ]
        ),
    ]
    let l2Cards: [PowerUpCard] = [
        PowerUpCard(
            id: "u01-l02-c1", type: "officialActivity", titleEn: "Match sounds", titleZh: "同首音连线",
            lilyGuideZh: "连一连相同开头音。",
            activityMode: "matchPairs",
            pairs: [
                PowerUpMatchPair(id: "mp-1", leftEn: "c · Cameron", leftImage: nil, rightEn: "c · café", rightImage: nil),
                PowerUpMatchPair(id: "mp-2", leftEn: "b · brother", leftImage: nil, rightEn: "b · book", rightImage: nil),
            ]
        ),
        PowerUpCard(
            id: "u01-l02-c2", type: "officialActivity", titleEn: "Multi pick", titleZh: "找家人",
            lilyGuideZh: "选出吉姆的家人。",
            activityMode: "multiPick",
            items: [
                PowerUpActivityItem(id: "dad", promptEn: "Dad", promptZh: "爸爸", image: nil, options: [], optionImages: nil, correctIndex: 0, feedbackZh: ""),
                PowerUpActivityItem(id: "friend", promptEn: "Matt", promptZh: "朋友", image: nil, options: [], optionImages: nil, correctIndex: 0, feedbackZh: ""),
            ],
            multiPickTargetIDs: ["dad"]
        ),
        PowerUpCard(
            id: "u01-l02-c3", type: "officialActivity", titleEn: "Self eval", titleZh: "单元自评",
            lilyGuideZh: "选一只卡梅隆。",
            activityMode: "selfEval",
            evalImages: ["cards/cameron-eval-1.jpg", "cards/cameron-eval-4.jpg"]
        ),
    ]
    let unit1 = PowerUpUnit(
        id: "unit-01", courseID: "powerup-0", unitNumber: 1,
        title: "Friends and family", titleZh: "朋友和家人",
        literacyStage: "listening_speaking_only",
        outcomesZh: ["听懂家人与朋友词"],
        keyPatterns: ["What's your name?", "How old are you?"],
        phonicsFocus: "b, c, m", crossCurricularTopic: "Family trees",
        vocabulary: vocab1,
        lessons: [
            PowerUpLesson(id: "u01-l01", order: 1, kind: "vocabulary1", badge: "Vocabulary 1", title: "Friends and family", titleZh: "认识新朋友", pbPage: 8, abPage: 8, outcomeZh: "认识5词", lilyOpeningZh: "欢迎来到水上咖啡船！", cards: l1Cards),
            PowerUpLesson(id: "u01-l02", order: 2, kind: "review", badge: "Review", title: "Review", titleZh: "单元复习", pbPage: 17, abPage: 17, outcomeZh: "复习与自评", lilyOpeningZh: "一起复习吧！", cards: l2Cards),
        ],
        homeBookletPages: [], craftPdf: nil, craftPreviewImage: nil
    )
    let manifest = PowerUpCourseManifest(
        courseID: "powerup-0", title: "Power Up 0 · Start Smart", titleZh: "剑桥启蒙英语 · Power Up 0", edition: "Second Edition (2025)",
        units: [
            PowerUpUnitSummary(id: "unit-00", unitNumber: 0, title: "Hello", titleZh: "你好 · 预备启程", subtitleZh: "打招呼与数字颜色", literacyStage: "listening_speaking_only", coverImage: "unit-00/pages/pb-04.jpg", folder: "unit-00", available: true, lessonCount: 4, videoCount: 3, vocabPreview: ["bus", "one", "red"]),
            PowerUpUnitSummary(id: "unit-01", unitNumber: 1, title: "Friends and family", titleZh: "朋友和家人", subtitleZh: "示范单元", literacyStage: "listening_speaking_only", coverImage: "unit-01/pages/pb-08.jpg", folder: "unit-01", available: true, lessonCount: 2, videoCount: 1, vocabPreview: ["boy", "man"]),
            PowerUpUnitSummary(id: "unit-02", unitNumber: 2, title: "At school", titleZh: "在学校", subtitleZh: "待导入", literacyStage: "listening_speaking_only", coverImage: nil, folder: nil, available: false, lessonCount: 10, videoCount: 6, vocabPreview: ["bag"]),
        ]
    )
    try JSONEncoder().encode(unit0).write(to: unit0Dir.appendingPathComponent("unit.json"))
    try JSONEncoder().encode(unit1).write(to: unit1Dir.appendingPathComponent("unit.json"))
    try JSONEncoder().encode(manifest).write(to: courseDir.appendingPathComponent("course.json"))
}

private func makeSpokenChoiceCourse(at root: URL) throws -> [PowerUpActivityItem] {
    try makeSyntheticPowerUpCourse(at: root)
    let file = root.appendingPathComponent("powerup-0/unit-00/unit.json")
    var unit = try JSONDecoder().decode(PowerUpUnit.self, from: Data(contentsOf: file))
    let photos = ["cards/fc-01.jpg", "cards/fc-07.jpg", "cards/fc-24.jpg", "cards/fc-25.jpg"]
    let items = ["A red kite.", "One kite."].enumerated().map { n, text in
        PowerUpActivityItem(id: "speak-p\(n)", promptEn: text, promptZh: "选图", image: nil,
                            options: ["red", "one", "bus", "cat"], optionImages: photos, correctIndex: n, feedbackZh: "找到了")
    }
    unit.lessons[0].cards[0] = PowerUpCard(id: "speak", type: "officialActivity", titleEn: "Listen", titleZh: "听句选图",
        lilyGuideZh: "听一句，选一张图。", activityMode: "listenAndSay", items: items, paperGuideZh: "在纸上画风筝。")
    try expect(unit.validatesCurriculumAssets, "invalid game")
    try JSONEncoder().encode(unit).write(to: file)
    unit.lessons[0].cards[0].items?[0].optionImages = nil
    try expect(!unit.validatesCurriculumAssets, "missing picture bank accepted")
    return items
}

@MainActor func powerUpCourseTestCases() -> [(String, @MainActor () async throws -> Void)] {
    return [
        ("PUC-001 managed course loader loads Unit 0 and Unit 1, rejects path traversal, and validates audio slice bounds", {
            let emptyRoot = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-empty-\(UUID().uuidString)", isDirectory: true)
            try expect(PowerUpLibrary.loadCourse(from: emptyRoot) == nil, "missing directory should return nil safely")

            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-001-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root, includeInvalidSlice: false)
            let manifest = PowerUpLibrary.loadCourse(from: root)
            try expect(manifest?.units.count == 3, "manifest did not load units")
            let unit0 = PowerUpLibrary.loadUnit(summary: manifest!.units[0], from: root)
            let unit1 = PowerUpLibrary.loadUnit(summary: manifest!.units[1], from: root)
            try expect(unit0 != nil && unit1 != nil, "Unit 0 or Unit 1 failed to load")
            try expect(unit0!.validatesCurriculumAssets && unit1!.validatesCurriculumAssets, "valid curriculum failed validation")
            try expect(unit1!.assetURL(for: "../course.json") == nil, "path traversal was not rejected")
            try expect(unit1!.assetURL(for: "pages/pb-08.jpg") != nil, "valid unit page asset not resolved")

            let badRoot = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-bad-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: badRoot) }
            try makeSyntheticPowerUpCourse(at: badRoot, includeInvalidSlice: true)
            let badManifest = PowerUpLibrary.loadCourse(from: badRoot)!
            let badUnit = PowerUpLibrary.loadUnit(summary: badManifest.units[1], from: badRoot)!
            try expect(!badUnit.validatesCurriculumAssets, "inverted audio slice (end <= start) was not rejected")
        }),

        ("PUC-002 WebVTT parser strips HTML tags and returns synced pure-English subtitle cues", {
            let vtt = """
            WEBVTT

            00:00:01.000 --> 00:00:03.200
            <b>Boy:</b> What's your name?

            00:00:03.500 --> 00:00:06.000
            <b>Girl:</b> My name's Chen.
            How old are you?
            """
            let cues = PowerUpVTTParser.parse(vtt)
            try expect(cues.count == 2, "expected 2 cues, got \(cues.count)")
            try expect(cues[0].text == "Boy: What's your name?", "HTML bold tag not stripped: \(cues[0].text)")
            try expect(PowerUpVTTParser.activeText(at: 0.5, in: cues).isEmpty, "subtitle shown before cue start")
            try expect(PowerUpVTTParser.activeText(at: 2.0, in: cues) == "Boy: What's your name?", "wrong active subtitle at 2.0s")
            try expect(PowerUpVTTParser.activeText(at: 4.5, in: cues).contains("How old are you?"), "multi-line cue not joined")
            try expect(PowerUpVTTParser.activeText(at: 8.0, in: cues).isEmpty, "subtitle stuck after cue end")
        }),

        ("PUC-003 offline Unit 0 and Unit 1 workflows run hotspots and official activities without cloud key", {
            let store = try fixture(); defer { remove(store) }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-003-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)
            let audio = FakePowerUpAudio()
            let app = AppModel(store: store, keyProvider: { nil }, replySpeaker: { _ in }, booksDirectory: root, coursesDirectory: root, courseAudio: audio, courseEnglishSpeaker: FakeEnglishSpeaker())
            defer { app.cancel() }

            try expect(!app.cloudAvailable && !app.showParent, "offline launch prompted for cloud key")
            app.openCourseShelf()
            try expect(app.courseEngine.shelfPresented && !app.showParent, "opening shelf required cloud connection")
            try expect(app.courseEngine.openUnit(number: 0), "failed to open Unit 0 offline")
            try expect(app.courseEngine.openUnit(number: 1), "failed to open Unit 1 offline")

            // Hotspots on PB p.8
            let card1 = app.courseEngine.activeCard!
            app.courseEngine.tapHotspot(card1.hotspots![0])
            app.courseEngine.tapHotspot(card1.hotspots![1])
            try expect(app.courseEngine.isHotspotFound("hs-bird") && app.courseEngine.isCardCompleted(card1.id), "hotspots did not complete exploration card")

            // Stepped activity on PB p.17
            app.courseEngine.selectCard(2)
            let item = app.courseEngine.activeActivityItem!
            try expect(!app.courseEngine.answerActivityItem(item, choiceIndex: 0), "wrong age accepted")
            try expect(app.courseEngine.answerActivityItem(item, choiceIndex: 3), "right age rejected")
            try expect(app.courseEngine.isActivityItemSolved(item), "solved activity not recorded")

            // Lesson 2: matchPairs + multiPick + selfEval
            app.courseEngine.selectLesson(1)
            app.courseEngine.tapMatchLeft("mp-1")
            try expect(!app.courseEngine.tapMatchRight("mp-2"), "mismatched initial sound accepted")
            try expect(app.courseEngine.tapMatchRight("mp-1"), "matching pair rejected")
            app.courseEngine.tapMatchLeft("mp-2")
            try expect(app.courseEngine.tapMatchRight("mp-2"), "second pair rejected")
            try expect(app.courseEngine.isCardCompleted("u01-l02-c1"), "matchPairs card not completed")

            app.courseEngine.selectCard(1)
            app.courseEngine.toggleMultiPick("friend")
            try expect(!app.courseEngine.submitMultiPick(), "wrong multiPick accepted")
            app.courseEngine.toggleMultiPick("friend")
            app.courseEngine.toggleMultiPick("dad")
            try expect(app.courseEngine.submitMultiPick(), "correct multiPick rejected")

            app.courseEngine.selectCard(2)
            app.courseEngine.chooseSelfEvaluation(4)
            try expect(app.courseEngine.selfEvaluationChoice(for: "u01-l02-c3") == 4, "Cameron self-evaluation not saved")
            try expect(!app.showParent, "offline activities triggered cloud key sheet")
        }),

        ("PUC-004 audio playback supports sliced segments, 0.8x speed, isolates stale callbacks, and stops on navigation", {
            let store = try fixture(); defer { remove(store) }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-004-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)
            let audio = FakePowerUpAudio()
            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: audio, englishSpeaker: FakeEnglishSpeaker())
            engine.quietMode = true
            try expect(engine.openUnit(number: 1), "unit 1 did not open")

            engine.toggleAudio(relativePath: "audio/pb-1.01.mp3")
            try expect(engine.playingAudioID == "audio/pb-1.01.mp3" && audio.playedCalls.last?.rate == 1.0 && audio.playedCalls.last?.start == nil, "normal speed full audio did not play")

            engine.toggleSpeed()
            engine.selectCard(2) // stepped PB p.17
            engine.toggleActiveActivityItemAudio()
            let sliceCall = audio.playedCalls.last
            try expect(sliceCall?.start == 0.40 && sliceCall?.end == 13.55 && abs((sliceCall?.rate ?? 0) - 0.8) < 0.01, "sliced 0.8x segment audio did not play with exact bounds")

            // Switching sub-item immediately stops slice playback
            engine.selectSubItem(1)
            try expect(engine.playingAudioID == nil && !audio.isPlaying, "switching sub-item did not stop audio")

            engine.toggleActiveActivityItemAudio()
            try expect(audio.playedCalls.last?.start == 18.85 && audio.playedCalls.last?.end == 31.10, "second sub-item did not play its own slice")

            engine.selectLesson(1)
            try expect(engine.playingAudioID == nil && !audio.isPlaying, "switching lesson did not stop audio")
        }),

        ("PUC-005 flashcard and readAloud offline recognition and local WAV replay degrade gently and clear on navigation", {
            let store = try fixture(); defer { remove(store) }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-005-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)
            let audio = FakePowerUpAudio()
            let rec = FakeCourseRecognizer()
            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: audio, englishRecognizer: rec, englishSpeaker: FakeEnglishSpeaker())
            engine.quietMode = true
            let sampleWAV = RealtimeNarrator.wave(Data(repeating: 7, count: 2048))
            engine.startLocalRecording = { onReady in onReady(sampleWAV) }

            try expect(engine.openUnit(number: 1), "unit 1 did not open")
            engine.selectCard(1) // flashcardSpeak
            engine.toggleSpeakingRecording(expectedText: "boy", trackingID: "fc-26")
            try await Task.sleep(nanoseconds: 80_000_000)
            try expect(rec.calls == 1 && engine.speechResult?.passed == true, "offline recognition did not pass 'boy'")
            try expect(engine.isSpokenCompleted("fc-26"), "spoken word mastery not saved")
            try expect(engine.recordedAudioData == sampleWAV, "recorded WAV not kept in memory for replay")

            engine.toggleMyRecordingReplay()
            try expect(engine.playingMyRecording && audio.playedDataBytes.last == sampleWAV, "local recording replay did not play exact WAV")
            engine.toggleMyRecordingReplay()
            try expect(!engine.playingMyRecording, "toggling replay did not stop")

            // Switching card wipes in-memory recording
            engine.selectCard(0)
            try expect(engine.recordedAudioData == nil && !engine.playingMyRecording, "leaving card did not clear recording")

            // Unavailable recognizer falls back gently without failing child
            rec.nextResult = nil
            engine.selectCard(1)
            engine.toggleSpeakingRecording(expectedText: "man", trackingID: "fc-29")
            try await Task.sleep(nanoseconds: 80_000_000)
            try expect(engine.isSpokenCompleted("fc-29") && engine.statusBanner.contains("听我的录音"), "unavailable recognizer did not degrade gently")
        }),

        ("PUC-006 SQLite course_progress persists all active outputs across restarts, decodes legacy JSON, and clears on clearData", {
            // Backward compatibility: legacy JSON missing new readSentenceIDs/spelledWordIDs/builtSentenceIDs
            let legacyJSON = #"{"unitID":"unit-01","courseID":"powerup-0","lastLessonID":"u01-l01","lastCardIndex":1,"completedCardIDs":["u01-l01-c1"]}"#
            let decodedLegacy = try JSONDecoder().decode(PowerUpProgress.self, from: Data(legacyJSON.utf8))
            try expect(decodedLegacy.spelledWordIDs.isEmpty && decodedLegacy.builtSentenceIDs.isEmpty && decodedLegacy.readSentenceIDs.isEmpty, "legacy progress JSON did not default new output arrays")

            let store = try fixture(); defer { remove(store) }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-006-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)

            let e1 = PowerUpCourseEngine(store: store, coursesRoot: root, audio: FakePowerUpAudio(), englishSpeaker: FakeEnglishSpeaker())
            e1.quietMode = true
            try expect(e1.openUnit(number: 1), "open unit 1")
            e1.selectCard(3) // wordSpell ("boy")
            for ch in "boy" { _ = e1.handleSpellKey(ch) }
            e1.selectCard(4) // sentenceBuild ("What's your name?")
            e1.sentenceKeyboardMode = true
            e1.sentenceTypedInput = "what's your name"
            _ = e1.checkTypedSentence()
            e1.selectLesson(1)
            e1.nextCardOrLesson()
            e1.nextCardOrLesson()
            e1.chooseSelfEvaluation(3)
            e1.nextCardOrLesson()

            let e2 = PowerUpCourseEngine(store: store, coursesRoot: root, audio: FakePowerUpAudio(), englishSpeaker: FakeEnglishSpeaker())
            e2.quietMode = true
            try expect(e2.openUnit(number: 1), "reopen unit 1")
            try expect(e2.activeLessonIndex == 1 && e2.activeCardIndex == 2, "bookmark not restored on reopen")
            try expect(e2.isWordSpelled("sp-boy"), "spelled word not persisted")
            try expect(e2.isSentenceBuilt("sb-1"), "built sentence not persisted")
            try expect(e2.selfEvaluationChoice(for: "u01-l02-c3") == 3, "self-eval not persisted")
            try expect(e2.isLessonCompleted("u01-l02"), "completed lesson not persisted")

            let app = AppModel(store: store, keyProvider: { nil }, replySpeaker: { _ in }, booksDirectory: root, coursesDirectory: root, courseAudio: FakePowerUpAudio(), courseEnglishSpeaker: FakeEnglishSpeaker())
            defer { app.cancel() }
            app.clearData()
            try expect((try store.courseProgress()).isEmpty, "clearData did not clear course_progress")
            try expect(app.courseEngine.progressByUnit.isEmpty, "in-memory course progress not reset after clearData")
        }),

        ("PUC-007 sidebar order stays stable, course and picture-book spaces exclude each other, and natural intent opens Unit 0 and Unit 1", {
            let store = try fixture(); defer { remove(store) }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-007-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)

            let model = FakeModel([finish("你好呀！")])
            let app = AppModel(store: store, keyProvider: { "fixture" }, modelFactory: { _ in model }, replySpeaker: { _ in }, booksDirectory: root, coursesDirectory: root, courseAudio: FakePowerUpAudio(), courseEnglishSpeaker: FakeEnglishSpeaker())
            defer { app.cancel() }

            app.send("聊聊小恐龙")
            try await Task.sleep(nanoseconds: 80_000_000)
            let beforeIDs = app.conversations.map(\.navigationID)
            try expect(beforeIDs.count == 1, "expected 1 conversation before opening course")

            app.openCourseShelf()
            try expect(app.courseEngine.isInCourseSpace && !app.bookReader.isInBookSpace, "course space did not open exclusively")
            app.openBookShelf()
            try expect(app.bookReader.isInBookSpace && !app.courseEngine.isInCourseSpace, "opening books did not exit course space")
            app.openCourseShelf()
            try expect(app.courseEngine.isInCourseSpace && !app.bookReader.isInBookSpace, "reopening course did not exit book space")
            try expect(app.conversations.map(\.navigationID) == beforeIDs, "course navigation mutated sidebar order or created placeholder")

            app.selectConversation(app.conversations[0].id)
            try expect(!app.courseEngine.isInCourseSpace, "selecting conversation did not exit course space")

            // Natural intent opens Unit 0 and Unit 1 directly without sending chat messages
            app.send("我想上 Power Up Unit 0 Hello")
            try expect(app.courseEngine.activeUnit?.unitNumber == 0, "natural intent did not open Unit 0")
            app.courseEngine.exitCourseSpace()
            app.send("我想上 Power Up 第一单元")
            try expect(app.courseEngine.activeUnit?.unitNumber == 1, "natural intent did not open Unit 1")
            try expect(app.conversations.map(\.navigationID) == beforeIDs, "intent navigation polluted sidebar conversations")
        }),

        ("PUC-008 cloud text chat receives active Power Up unit context with words and patterns and clears on exit", {
            let store = try fixture(); defer { remove(store) }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-008-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)

            let model = FakeModel([finish("我们来拼读和说一说吧！"), finish("好的，我们聊别的故事！")])
            let app = AppModel(store: store, keyProvider: { "fixture" }, modelFactory: { _ in model }, replySpeaker: { _ in }, booksDirectory: root, coursesDirectory: root, courseAudio: FakePowerUpAudio(), courseEnglishSpeaker: FakeEnglishSpeaker())
            defer { app.cancel() }

            app.courseEngine.quietMode = true
            try expect(app.courseEngine.openUnit(number: 1), "open unit 1")
            try expect(app.storySession.powerUpContext?.unitTitle == "Friends and family", "StorySession did not receive powerUpContext")

            app.send("这节课怎么玩")
            try await Task.sleep(nanoseconds: 80_000_000)
            let p1 = model.prompts.first ?? ""
            try expect(p1.contains("Friends and family") && p1.contains("What's your name?"), "cloud text prompt missed Power Up unit context or patterns")

            app.courseEngine.exitCourseSpace()
            try expect(app.storySession.powerUpContext == nil, "powerUpContext not cleared on exit")
            app.send("讲个月亮故事")
            try await Task.sleep(nanoseconds: 80_000_000)
            let p2 = model.prompts.last ?? ""
            try expect(!p2.contains("Friends and family"), "stale Power Up context leaked after closing course")
        }),

        ("PUC-011 multi-part official activities split into stepped single-question views with per-question sliced audio and full-track fallback", {
            let store = try fixture(); defer { remove(store) }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-011-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)
            let audio = FakePowerUpAudio()
            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: audio, englishSpeaker: FakeEnglishSpeaker())
            engine.quietMode = true
            try expect(engine.openUnit(number: 1), "open unit 1")
            engine.selectCard(2) // PB p.17 with 3 stepped age items

            try expect(engine.currentSubItemCount == 3 && engine.activeSubItemIndex == 0, "did not split 3-part activity into stepped sub-items")
            try expect(engine.activeActivityItem?.id == "pb17-1", "first sub-item should be sister")

            // Play item 1 slice
            engine.toggleActiveActivityItemAudio()
            try expect(audio.playedCalls.last?.file == "item:pb17-1" && audio.playedCalls.last?.start == 0.40 && audio.playedCalls.last?.end == 13.55, "item 1 did not play its exact audio slice")

            // Full-track fallback plays whole file without slice bounds
            engine.toggleFullActivityAudio()
            try expect(audio.playedCalls.last?.file == "audio/pb-1.20.mp3" && audio.playedCalls.last?.start == nil && audio.playedCalls.last?.end == nil, "full-track fallback did not play entire audio")

            // Solve item 1 -> advance to item 2 -> jump to item 3 -> solve all -> completes card
            try expect(engine.answerActivityItem(engine.activeActivityItem!, choiceIndex: 3), "item 1 answer failed")
            try expect(!engine.isCardCompleted("u01-l01-c3"), "card marked complete after only 1 of 3 items")
            engine.nextSubItem()
            try expect(engine.activeSubItemIndex == 1 && engine.activeActivityItem?.id == "pb17-2", "nextSubItem did not focus item 2")
            engine.toggleActiveActivityItemAudio()
            try expect(audio.playedCalls.last?.start == 18.85 && audio.playedCalls.last?.end == 31.10, "item 2 slice wrong")
            try expect(engine.answerActivityItem(engine.activeActivityItem!, choiceIndex: 2), "item 2 answer failed")

            engine.selectSubItem(2)
            try expect(engine.activeActivityItem?.id == "pb17-3", "jump to item 3 failed")
            try expect(engine.answerActivityItem(engine.activeActivityItem!, choiceIndex: 0), "item 3 answer failed")
            try expect(engine.isCardCompleted("u01-l01-c3"), "card not marked completed after solving all 3 stepped items")
        }),

        ("PUC-012 active wordSpell, sentenceBuild, and readAloud enforce non-identity shuffle, keyboard input, fixed clue, and persistence", {
            let store = try fixture(); defer { remove(store) }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-012-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)
            let audio = FakePowerUpAudio()
            let rec = FakeCourseRecognizer()
            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: audio, englishRecognizer: rec, englishSpeaker: FakeEnglishSpeaker())
            engine.quietMode = true
            try expect(engine.openUnit(number: 1), "open unit 1")

            // 1. wordSpell: non-identity shuffle + wrong letter + backspace + clue + keyboard completion
            engine.selectCard(3) // ["boy", "mum"]
            let scrambledBoy = String(engine.spellLetterBank.map(\.letter))
            try expect(scrambledBoy != "boy" && scrambledBoy.sorted() == "boy".sorted(), "wordSpell did not scramble 'boy' away from identity: \(scrambledBoy)")
            try expect(!engine.handleSpellKey("z"), "wrong letter should not advance")
            engine.requestSpellClue()
            try expect(engine.spellUsedClue && engine.spellClueText.contains("b"), "fixed spell clue did not reveal next letter")
            try expect(engine.handleSpellKey("b"), "valid first letter rejected")
            engine.backspaceSpell()
            try expect(engine.spellTypedLetters.isEmpty, "backspace did not remove letter")
            for ch in "boy" { try expect(engine.handleSpellKey(ch), "typing '\(ch)' failed") }
            try expect(engine.spellSolved && engine.isWordSpelled("sp-boy"), "completing 'boy' did not mark solved and persist")

            // Palindrome-like word 'mum' also scrambled != 'mum'
            engine.nextSubItem()
            let scrambledMum = String(engine.spellLetterBank.map(\.letter))
            try expect(scrambledMum != "mum" && scrambledMum.sorted() == "mum".sorted(), "wordSpell failed to scramble 'mum': \(scrambledMum)")
            for ch in "mum" { try expect(engine.handleSpellKey(ch), "typing '\(ch)' failed") }
            try expect(engine.isCardCompleted("u01-l01-c4"), "wordSpell card did not complete after all words spelled")

            // 2. sentenceBuild: non-identity shuffle + tiles + remove + keyboard mode + clue
            engine.selectCard(4) // ["What's your name?", "How old are you?"]
            let bankWords = engine.sentenceWordBank.map(\.word)
            try expect(bankWords != ["What's", "your", "name"], "sentenceBuild did not scramble words")
            engine.requestSentenceClue()
            try expect(engine.sentenceUsedClue && engine.sentenceClueText.contains("What's"), "sentence clue did not hint first word")
            // Tap tiles in exact order
            for target in ["What's", "your", "name"] {
                let id = engine.sentenceWordBank.first(where: { !$0.used && $0.word == target })!.id
                engine.tapSentenceTile(id: id)
            }
            try expect(engine.sentenceSolved && engine.isSentenceBuilt("sb-1"), "sentenceBuild tile solve failed")

            // Sub-item 2 via keyboard mode (case & punctuation insensitive)
            engine.nextSubItem()
            engine.sentenceKeyboardMode = true
            engine.sentenceTypedInput = "how old are you"
            try expect(engine.checkTypedSentence() && engine.isSentenceBuilt("sb-2"), "keyboard sentence check failed")
            try expect(engine.isCardCompleted("u01-l01-c5"), "sentenceBuild card did not complete")

            // 3. readAloud: word-by-word evaluation + persistence
            engine.selectCard(5)
            rec.nextResult = "This is my mum"
            engine.startLocalRecording = { $0(RealtimeNarrator.wave(Data(repeating: 9, count: 2048))) }
            let readItem = engine.activeReadItem!
            engine.toggleSpeakingRecording(expectedText: readItem.sentenceEn, trackingID: readItem.id)
            try await Task.sleep(nanoseconds: 80_000_000)
            try expect(engine.speechResult?.passed == true && engine.isReadSentenceCompleted("ra-1") && engine.isCardCompleted("u01-l01-c6"), "readAloud did not pass and complete card")
        }),

        ("PUC-013 Unit 0 Hello covers 4 official lessons with sliced listening, spelling, sentence building, and read-aloud", {
            let store = try fixture(); defer { remove(store) }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-013-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)
            let audio = FakePowerUpAudio()
            let rec = FakeCourseRecognizer()
            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: audio, englishRecognizer: rec, englishSpeaker: FakeEnglishSpeaker())
            engine.quietMode = true

            try expect(engine.openUnit(number: 0), "Unit 0 Hello did not open")
            let unit0 = engine.activeUnit!
            try expect(unit0.unitNumber == 0 && unit0.title == "Hello" && unit0.lessons.count == 4, "Unit 0 metadata/lessons mismatch")
            try expect(engine.sidebarBadge == "Hello", "Unit 0 sidebar badge expected 'Hello', got \(engine.sidebarBadge)")

            // L01: readAloud + sentenceBuild
            rec.nextResult = "Hello Mum"
            engine.startLocalRecording = { $0(RealtimeNarrator.wave(Data(repeating: 5, count: 2048))) }
            engine.toggleSpeakingRecording(expectedText: engine.activeReadItem!.sentenceEn, trackingID: engine.activeReadItem!.id)
            try await Task.sleep(nanoseconds: 80_000_000)
            try expect(engine.isReadSentenceCompleted("u0-r1"), "Unit 0 L01 readAloud failed")

            engine.selectCard(1)
            engine.sentenceKeyboardMode = true
            engine.sentenceTypedInput = "hello i'm jim"
            try expect(engine.checkTypedSentence() && engine.isSentenceBuilt("u0-s1"), "Unit 0 L01 greeting sentence build failed")

            // L02: wordSpell ('bus', 'cat')
            engine.selectLesson(1)
            for ch in "bus" { try expect(engine.handleSpellKey(ch), "Unit 0 spell bus failed") }
            engine.nextSubItem()
            for ch in "cat" { try expect(engine.handleSpellKey(ch), "Unit 0 spell cat failed") }
            try expect(engine.isWordSpelled("sp-u0-bus") && engine.isWordSpelled("sp-u0-cat"), "Unit 0 L02 wordSpell failed")

            // L03: stepped sliced numbers listening
            engine.selectLesson(2)
            engine.toggleActiveActivityItemAudio()
            try expect(audio.playedCalls.last?.start == 1.05 && audio.playedCalls.last?.end == 3.00, "Unit 0 L03 AB p.6 slice 1 wrong")
            try expect(engine.answerActivityItem(engine.activeActivityItem!, choiceIndex: 2), "Unit 0 L03 Q1 answer failed")

            // L04: bus colour tickOrCross
            engine.selectLesson(3)
            engine.toggleActiveActivityItemAudio()
            try expect(audio.playedCalls.last?.start == 0.75 && audio.playedCalls.last?.end == 3.50, "Unit 0 L04 PB p.7 slice 1 wrong")
            try expect(engine.answerActivityItem(engine.activeActivityItem!, choiceIndex: 0), "Unit 0 L04 Q1 answer failed")
            try expect(engine.isCardCompleted("u00-l04-c1"), "Unit 0 L04 bus colour card did not complete")
        }),

        ("PUC-014 trimmed dialogue tracks skip preambles, hotspots read English immediately, and single words never fall back to long unrelated audio", {
            let store = try fixture(); defer { remove(store) }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-014-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)
            let audio = FakePowerUpAudio()
            let enSpeaker = FakeEnglishSpeaker()
            var lilySpoken: [String] = []
            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: audio, englishSpeaker: enSpeaker)
            engine.speakLily = { lilySpoken.append($0) }
            engine.quietMode = true
            try expect(engine.openUnit(number: 1), "open unit 1")

            // 1. Trimmed audioTrack plays exact [audioStart, audioEnd] skipping preamble
            let trimmedTrack = PowerUpAudioTrack(id: "t-trim", titleEn: "Trimmed", titleZh: "去前奏", file: "audio/pb-1.01.mp3", scriptEn: nil, audioStart: 7.80, audioEnd: 75.20)
            engine.toggleAudioTrack(trimmedTrack)
            try expect(audio.playedCalls.last?.start == 7.80 && audio.playedCalls.last?.end == 75.20, "trimmed dialogue track did not honor [start, end]")

            // 2. Tapping a hotspot without isolated audio reads ENGLISH via englishSpeaker (NOT Chinese Lily!)
            let hsNoAudio = PowerUpHotspot(id: "hs-en", labelEn: "Jim", labelZh: "吉姆", x: 0.5, y: 0.5, radius: 0.1, isBonus: false, spokenEn: "Hello, Mum!", audio: nil, audioStart: nil, audioEnd: nil)
            engine.tapHotspot(hsNoAudio)
            try expect(engine.activeHotspot?.id == "hs-en", "activeHotspot not focused")
            try expect(enSpeaker.spokenCalls.last == .init(text: "Hello, Mum!", slow: false), "hotspot did not immediately speak English phrase")
            try expect(lilySpoken.isEmpty, "tapping hotspot spoke Chinese instead of English")

            // 3. Tapping a hotspot WITH isolated official slice plays THAT slice instead of TTS
            let hsSliced = PowerUpHotspot(id: "hs-slice", labelEn: "boy", labelZh: "男孩", x: 0.4, y: 0.5, radius: 0.1, isBonus: false, spokenEn: "boy", audio: "audio/pb-1.02.mp3", audioStart: 84.45, audioEnd: 85.60)
            engine.tapHotspot(hsSliced)
            try expect(audio.playedCalls.last?.file == "hs:hs-slice" && audio.playedCalls.last?.start == 84.45 && audio.playedCalls.last?.end == 85.60, "sliced hotspot did not play official clip")

            // 4. Single word with audio file lacking [start, end] NEVER plays the whole song — speaks exact word via englishSpeaker at 0.8x when slow!
            engine.toggleSpeed() // slow = true
            engine.playExactEnglish(text: "Jim", audioFile: "audio/pb-1.01.mp3", start: nil, end: nil, playbackID: "read:jim")
            try expect(enSpeaker.spokenCalls.last == .init(text: "Jim", slow: true), "unsliced word fell back to full file instead of exact English speech")
            try expect(engine.isPlayingOrSpeaking("read:jim"), "speakingEnglishID not tracked")

            // 5. pauseForCallActivity stops englishSpeaker immediately
            engine.pauseForCallActivity()
            try expect(!enSpeaker.isSpeaking && engine.speakingEnglishID == nil, "pauseForCallActivity did not stop English TTS")
        }),

        ("PUC-016 page exploration can play a full recording and an isolated repeat without crossing page boundaries", {
            let store = try fixture(); defer { remove(store) }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-016-\(UUID())")
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)
            let file = root.appendingPathComponent("powerup-0/unit-01/unit.json")
            var unit = try JSONDecoder().decode(PowerUpUnit.self, from: Data(contentsOf: file))
            var scene = unit.lessons[0].cards[0]
            scene.hotspots = [PowerUpHotspot(id: "repeat", labelEn: "A frog.", labelZh: "青蛙", x: 0.3, y: 0.6,
                                            radius: 0.1, audio: "audio/pb-1.01.mp3", audioStart: 1, audioEnd: 2)]
            unit.lessons[0].cards[0] = scene
            try JSONEncoder().encode(unit).write(to: file)
            let audio = FakePowerUpAudio()
            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: audio, englishSpeaker: FakeEnglishSpeaker())
            engine.quietMode = true
            try expect(engine.openUnit(number: 1), "open repeat page")
            engine.toggleAudioTrack(scene.audioTracks![0])
            try expect(audio.playedCalls.count == 1 && audio.playedCalls[0].start == nil, "whole recording unavailable")
            engine.tapHotspot(scene.hotspots![0])
            try expect(audio.playedCalls.last?.start == 1 && audio.playedCalls.last?.end == 2, "wrong repeat clip")
            engine.selectCard(1)
            try expect(!audio.isPlaying && engine.activeHotspot == nil, "previous picture still active")
            unit.lessons[0].cards[0].pageImages = []
            try expect(!unit.validatesCurriculumAssets, "point-and-say with missing page accepted")
            unit.lessons[0].cards[0] = scene
            unit.lessons[0].cards[0].hotspots?[0].x = 1.1
            try expect(!unit.validatesCurriculumAssets, "unreachable hotspot accepted")
        }),

        ("PUC-017 worksheet and picture matching keep printed pages, independent answers and paired audio cuts", {
            let store = try fixture(); defer { remove(store) }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-017-\(UUID())")
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)
            let folder = root.appendingPathComponent("powerup-0/unit-01")
            let file = folder.appendingPathComponent("unit.json")
            let pdf = folder.appendingPathComponent("docs/sample.pdf")
            try Data("fixture".utf8).write(to: pdf)
            var unit = try JSONDecoder().decode(PowerUpUnit.self, from: Data(contentsOf: file))
            var sheet = unit.lessons[0].cards[2]
            sheet.printablePdf = "docs/sample.pdf"
            sheet.activityMode = "listenAndFind"
            var picture = sheet
            picture.id = "find-picture"
            picture.activityMode = "pictureMatch"
            picture.activityAudio = nil
            picture.printablePdf = nil
            picture.items = [PowerUpActivityItem(id: "frog", promptEn: "Find the frog", promptZh: "找找青蛙", image: nil,
                                                  options: ["1", "2"], optionImages: nil, correctIndex: 1, feedbackZh: "找到了")]
            unit.lessons[0].cards = [sheet, picture]
            try expect(unit.validatesCurriculumAssets, "invalid picture or worksheet")
            try JSONEncoder().encode(unit).write(to: file)
            let audio = FakePowerUpAudio()
            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: audio, englishSpeaker: FakeEnglishSpeaker())
            engine.quietMode = true
            try expect(engine.openUnit(number: 1) && engine.printableURL == pdf, "wrong print source")
            engine.selectSubItem(1)
            engine.toggleActiveActivityItemAudio()
            try expect(audio.playedCalls.last?.start == sheet.items?[1].audioStart, "sheet item not isolated")
            engine.selectCard(1)
            engine.toggleActiveActivityItemAudio()
            try expect(audio.playedCalls.count == 1 && engine.printableURL == nil, "previous sheet leaked to silent picture")
            let question = picture.items![0]
            try expect(!engine.answerActivityItem(question, choiceIndex: 0) && !engine.statusBanner.contains("听"), "wrong hint for silent task")
            try expect(engine.answerActivityItem(question, choiceIndex: 1) && engine.isActivityItemSolved(question), "picture answer missing")
            var bank = question
            bank.options = ["red", "blue", "green"]
            try expect(bank.optionOrder == [1, 2, 0] && bank.optionOrder.first == bank.correctIndex,
                       "word order lost the original answer index")
            bank.options = ["4", "3", "2", "1"]
            try expect(bank.optionOrder == [3, 2, 1, 0], "picture numbers out of order")
            bank.options = ["✓", "✗"]
            try expect(bank.optionOrder == [0, 1], "tick and cross unexpectedly moved")
            unit.lessons[0].cards[1].items?[0].options = ["1", "2 ✓"]
            try expect(!unit.validatesCurriculumAssets, "marked answer accepted")
            unit.lessons[0].cards[1] = picture
            unit.lessons[0].cards[0].items?[0].audioEnd = nil
            try expect(!unit.validatesCurriculumAssets, "one-ended clip accepted")
        }),

        ("PUC-018 inserting a step restores legacy indexed bookmarks and preserves new ID-based progress on reorder", {
            let store = try fixture(); defer { remove(store) }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-018-\(UUID())")
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)
            let file = root.appendingPathComponent("powerup-0/unit-01/unit.json")
            var unit = try JSONDecoder().decode(PowerUpUnit.self, from: Data(contentsOf: file))
            var added = unit.lessons[0].cards[3]
            added.id = "new-page"
            added.spellItems = [PowerUpSpellItem(id: "name", word: "Sam", hintZh: "名字", sentenceFrameEn: nil, image: nil, audio: nil)]
            unit.lessons[0].cards.insert(added, at: 0)
            try JSONEncoder().encode(unit).write(to: file)
            var old = PowerUpProgress(unitID: unit.id, courseID: unit.courseID)
            old.lastLessonID = unit.lessons[0].id
            old.lastCardIndex = 2
            old.activityAnswers["saved"] = 2
            old.selfEvalChoices["mood"] = 3
            try store.saveCourseProgress(old)
            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: FakePowerUpAudio(), englishSpeaker: FakeEnglishSpeaker())
            engine.quietMode = true
            try expect(engine.openUnit(number: 1) && engine.activeCard?.id == "u01-l01-c3", "old bookmark moved")
            engine.selectCard(0)
            for key in "sam" { try expect(engine.handleSpellKey(key), "name entry failed") }
            try expect(String(engine.spellTypedLetters.map(\.letter)) == "Sam", "proper name lost its capital")
            unit.lessons[0].cards.swapAt(0, 1)
            try JSONEncoder().encode(unit).write(to: file)
            let reopened = PowerUpCourseEngine(store: store, coursesRoot: root, audio: FakePowerUpAudio(), englishSpeaker: FakeEnglishSpeaker())
            reopened.quietMode = true
            try expect(reopened.openUnit(number: 1) && reopened.activeCard?.id == added.id, "new bookmark moved")
            let restored = reopened.progress(for: unit)
            try expect(restored.activityAnswers == old.activityAnswers && restored.selfEvalChoices == old.selfEvalChoices, "old answers lost")
        }),

        ("PUC-019 course shelf omits previews and lesson menus use the current unit's own title", {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-019-\(UUID())")
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)
            let course = PowerUpLibrary.loadCourse(from: root)!
            try expect(course.availableUnits.map(\.unitNumber) == [0, 1], "preview became a classroom")
            var lesson = PowerUpLibrary.loadUnit(summary: course.units[1], from: root)!.lessons[0]
            lesson.titleZh = "找教室"
            try expect(lesson.menuTitle(in: 2) == "Unit 2 · 第1课 · 找教室", "school lesson inherited another unit's label")
            try expect(lesson.menuTitle(in: 0).hasPrefix("Hello · "), "Hello menu lost its name")
        }),
        ("PUC-020 school course requests respect availability, unit numbers and ordinary conversation", {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-020-\(UUID())")
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)
            var course = PowerUpLibrary.loadCourse(from: root)!
            try expect(PowerUpLibrary.matchIntent(for: "英语课第二单元", manifest: course) == .openCourseShelf, "unavailable unit opened")
            course.units[2].available = true
            for request in ["英语课第二单元", "上英语第 2 单元", "Power Up Unit 2", "PowerUp Unit2", "Power Up At school"] {
                try expect(PowerUpLibrary.matchIntent(for: request, manifest: course) == .openUnit(2), "missed \(request)")
            }
            try expect(PowerUpLibrary.matchIntent(for: "I am at school.", manifest: course) == nil, "captured ordinary speech")
            try expect(PowerUpLibrary.matchIntent(for: "Power Up Unit 20", manifest: course) == .openCourseShelf, "matched a number prefix")
        }),
        ("PUC-021 repeated recordings across two tasks keep separate answers, playback and unit bookmarks", {
            let store = try fixture(); defer { remove(store) }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-021-\(UUID())")
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)
            let folder = root.appendingPathComponent("powerup-0")
            var course = PowerUpLibrary.loadCourse(from: root)!
            var unit = PowerUpLibrary.loadUnit(summary: course.units[1], from: root)!
            var listening = unit.lessons[0].cards[2]
            listening.items = [listening.items![0]]
            var followup = listening
            followup.id = "second-task"
            followup.items![0].id = "second-question"
            unit.id = "unit-02"
            unit.unitNumber = 2
            unit.lessons[0].cards = [listening, followup]
            course.units[2].folder = unit.id
            course.units[2].available = true
            try FileManager.default.copyItem(at: folder.appendingPathComponent("unit-01"), to: folder.appendingPathComponent(unit.id))
            try JSONEncoder().encode(unit).write(to: folder.appendingPathComponent("unit-02/unit.json"))
            try JSONEncoder().encode(course).write(to: folder.appendingPathComponent("course.json"))
            let audio = FakePowerUpAudio()
            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: audio, englishSpeaker: FakeEnglishSpeaker())
            engine.quietMode = true
            try expect(engine.openUnit(number: 1), "first unit inaccessible")
            engine.selectCard(2)
            try expect(engine.openUnit(number: 2), "school unit inaccessible")
            let item = engine.activeActivityItem!
            try expect(engine.answerActivityItem(item, choiceIndex: item.correctIndex), "first answer failed")
            engine.selectCard(1)
            try expect(!engine.isActivityItemSolved(engine.activeActivityItem!), "answer leaked into a second task")
            engine.toggleActiveActivityItemAudio()
            try expect(audio.playedCalls.last?.start == item.audioStart && audio.playedCalls.last?.end == item.audioEnd, "lost question cut")
            try expect(engine.openUnit(number: 1) && engine.activeCardIndex == 2, "previous unit bookmark lost")
            try expect(engine.openUnit(number: 2) && engine.activeCard?.id == followup.id, "school bookmark lost")
        }),

        ("PUC-022 longest school spelling fits the small stage and wrapped controls reserve their second row", {
            for width: CGFloat in [680, 731, 1120] {
                let layout = PowerUpSpellingLayout(stage: CGSize(width: width, height: 506), letters: 10, hasImage: true)
                let row = layout.letterSide * 10 + layout.gap * 9
                let outside = 2 * (PowerUpSpellingLayout.inset + PowerUpSpellingLayout.imagePadding)
                try expect(layout.imageSide + row + outside + PowerUpSpellingLayout.columnGap <= width &&
                           layout.letterSide >= 38, "playground exceeds stage or has tiny letters")
            }
            let controls = [CGSize(width: 141, height: 44), CGSize(width: 150, height: 44)]
            let narrow = PowerUpFlowRows(sizes: controls, width: 300, gap: 10)
            let wide = PowerUpFlowRows(sizes: controls, width: 301, gap: 10)
            try expect(narrow.rows.count == 2 && narrow.size.height == 98 && wide.size.height == 44, "record button overlaps navigation")
        }),

        ("PUC-023 short and wide stages fit the media and all eight oral prompts are reachable without scrolling", {
            for size in [CGSize(width: 730, height: 478), CGSize(width: 1120, height: 744)] {
                let layout = PowerUpStageLayout(size: size)
                try expect(layout.videoHeight + layout.inset * 2 + 3 * layout.gap + 126 <= size.height,
                           "video crowds out captions or playback controls")
                try expect(layout.pictureTile * 2 + 12 <= size.height && layout.pictureTile * 2 + 12 + 16 + 300 <= size.width,
                           "picture choices crowd out recording")
                try expect(layout.referenceWidth + 18 + 340 <= size.width, "no room for a spoken sentence")
            }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-023-\(UUID())")
            defer { try? FileManager.default.removeItem(at: root) }
            let store = try fixture(); defer { remove(store) }
            try makeSyntheticPowerUpCourse(at: root)
            let file = root.appendingPathComponent("powerup-0/unit-01/unit.json")
            var unit = try JSONDecoder().decode(PowerUpUnit.self, from: Data(contentsOf: file))
            unit.lessons[0].cards[0] = PowerUpCard(id: "speak", type: "rolePlayMission", titleEn: "Talk", titleZh: "说一说",
                lilyGuideZh: "问一问。", speakingPromptsEn: (1...8).map { "Line \($0)" })
            try JSONEncoder().encode(unit).write(to: file)
            let speaker = FakeEnglishSpeaker()
            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: FakePowerUpAudio(), englishSpeaker: speaker)
            engine.quietMode = true
            try expect(engine.openUnit(number: 1) && engine.currentSubItemCount == 8, "long mission collapsed")
            engine.selectSubItem(7)
            engine.togglePromptEnglish("Line 8", id: "speak-p7")
            engine.previousSubItem()
            try expect(engine.activeSubItemIndex == 6 && !speaker.isSpeaking, "old prompt continued")
            engine.nextSubItem()
            engine.nextSubItem()
            try expect(engine.activeCardIndex == 1 && engine.activeSubItemIndex == 0, "last prompt did not lead to next card")
        }),

        ("PUC-037 matching pictures grow with the window and share the row with the question", {
            let small = PowerUpStageLayout(size: CGSize(width: 731, height: 500))
            let large = PowerUpStageLayout(size: CGSize(width: 1245, height: 744))
            try expect(small.matchingPictureSide >= 150 && large.matchingPictureSide >= 240, "matching picture is still a thumbnail")
            for layout in [small, large] {
                let panelWidth = layout.size.width - layout.referenceWidth - PowerUpStageLayout.referenceGap
                let remaining = panelWidth - layout.inset * 4 - layout.matchingPictureSide - 8 - layout.gap
                try expect(remaining >= 140, "no room for the question and replay control")
            }
        }),

        ("PUC-038 listening starts the current cut once, including on return, without reading options or a whole shared track", {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-038-\(UUID())")
            defer { try? FileManager.default.removeItem(at: root) }
            let store = try fixture(); defer { remove(store) }
            try makeSyntheticPowerUpCourse(at: root)
            let file = root.appendingPathComponent("powerup-0/unit-01/unit.json")
            var unit = try JSONDecoder().decode(PowerUpUnit.self, from: Data(contentsOf: file))
            unit.lessons[1].cards[0].activityAudio = "audio/pb-1.01.mp3"
            unit.lessons[1].cards[1].activityAudio = "audio/ab-1.01.mp3"
            var unsliced = unit.lessons[0].cards[2]
            unsliced.id = "shared"
            unsliced.items?[0].audioStart = nil
            unsliced.items?[0].audioEnd = nil
            unit.lessons[1].cards.append(unsliced)
            try JSONEncoder().encode(unit).write(to: file)
            let audio = FakePowerUpAudio(), speaker = FakeEnglishSpeaker()
            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: audio, englishSpeaker: speaker)
            try expect(engine.openUnit(number: 1) && audio.playedCalls.isEmpty, "exploration chose a track for the child")
            engine.selectCard(2)
            let first = FakePowerUpAudio.PlayCall(file: "item:pb17-1", start: 0.4, end: 13.55, rate: 1)
            try expect(audio.playedCalls == [first] && !engine.lilySpeaking, "entry missed the first cut or added a guide")
            let stale = audio.takeCompletion()
            engine.selectSubItem(0)
            engine.toggleSpeed()
            engine.nextSubItem()
            engine.selectSubItem(2)
            engine.previousSubItem()
            stale?(true)
            let second = FakePowerUpAudio.PlayCall(file: "item:pb17-2", start: 18.85, end: 31.10, rate: 0.8)
            try expect(audio.playedCalls == [first, second, .init(file: "item:pb17-3", start: 36.25, end: 51, rate: 0.8), second]
                       && engine.playingAudioID == second.file, "wrong cut, rate, duplicate or stale completion")
            engine.toggleActiveActivityItemAudio()
            try expect(!audio.isPlaying, "manual stop failed")
            engine.toggleActiveActivityItemAudio()
            try expect(audio.isPlaying && audio.playedCalls.last == second, "manual replay failed")
            engine.quietMode = true
            engine.nextSubItem()
            engine.quietMode = false
            try expect(!audio.isPlaying && audio.playedCalls.count == 5, "quiet navigation leaked or queued audio")
            engine.exitCourseSpace()
            try expect(engine.openUnit(number: 1) && audio.currentFile == first.file && !engine.isCardCompleted("u01-l01-c3"),
                       "resuming a listening card was silent or awarded credit")
            engine.selectLesson(1)
            try expect(audio.currentFile == "audio/pb-1.01.mp3", "sound matching did not start")
            engine.selectCard(1)
            try expect(audio.currentFile == "audio/ab-1.01.mp3", "shared multi-select track did not start")
            engine.selectCard(3)
            try expect(!audio.isPlaying && speaker.spokenCalls.isEmpty, "missing cut played a whole test or read a label")
        }),

        ("PUC-039 spelling models the word, preserves independent answers and respects quiet mode after solving", {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-039-\(UUID())")
            defer { try? FileManager.default.removeItem(at: root) }
            let store = try fixture(); defer { remove(store) }
            try makeSyntheticPowerUpCourse(at: root)
            let file = root.appendingPathComponent("powerup-0/unit-01/unit.json")
            var unit = try JSONDecoder().decode(PowerUpUnit.self, from: Data(contentsOf: file))
            var test = unit.lessons[0].cards[3]
            test.id = "u01-l10-c4"
            unit.lessons[0].cards.append(test)
            try JSONEncoder().encode(unit).write(to: file)
            let audio = FakePowerUpAudio(), speaker = FakeEnglishSpeaker()
            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: audio, englishSpeaker: speaker)
            try expect(engine.openUnit(number: 0), "missing Hello")
            engine.selectLesson(1)
            try expect(speaker.spokenCalls.last?.text == "bus" && !engine.lilySpeaking, "did not pronounce the word")
            try expect(engine.handleSpellKey("b"), "first letter rejected")
            engine.selectSubItem(0)
            try expect(engine.spellTypedLetters.count == 1, "tapping current number discarded the attempt")
            for ch in "us" { try expect(engine.handleSpellKey(ch), "could not finish word") }
            try expect(engine.spellSolved && speaker.isSpeaking, "a fast answer toggled the prompt off")
            engine.nextSubItem()
            try expect(speaker.spokenCalls.last?.text == "cat" && !engine.spellSolved && engine.spellTypedLetters.isEmpty,
                       "new word was silent or disclosed letters")
            engine.quietMode = true
            for ch in "cat" { try expect(engine.handleSpellKey(ch), "silent spelling failed") }
            try expect(!speaker.isSpeaking && !audio.isPlaying, "silent spelling spoke the answer")
            engine.quietMode = false
            try expect(engine.openUnit(number: 1), "missing unit 1")
            engine.selectCard(1)
            try expect(audio.currentFile == "fc:fc-26", "legacy flashcard missed its recording")
            engine.selectCard(3)
            try expect(audio.currentFile == "spell:sp-boy" && audio.playedCalls.last?.start == 0.4, "word cut not used")
            engine.selectCard(6)
            engine.nextSubItem()
            try expect(!audio.isPlaying && !speaker.isSpeaking, "picture test supplied the word")
            engine.toggleActiveSpellAudio()
            try expect(audio.currentFile == "spell:sp-mum", "manual spelling help unavailable")
            engine.selectCard(4)
            try expect(!audio.isPlaying && !speaker.isSpeaking, "unsolved sentence order disclosed")
            engine.sentenceTypedInput = "what's your name"
            try expect(engine.checkTypedSentence() && audio.currentFile == "sent:sb-1", "solved sentence not modeled")
            engine.quietMode = true
            engine.nextSubItem()
            engine.sentenceTypedInput = "how old are you"
            try expect(engine.checkTypedSentence() && !audio.isPlaying && !speaker.isSpeaking, "quiet sentence spoke")
        }),

        ("PUC-040 oral tasks play the opening recording or current line once and never start a word game early", {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-040-\(UUID())")
            defer { try? FileManager.default.removeItem(at: root) }
            let store = try fixture(); defer { remove(store) }
            try makeSyntheticPowerUpCourse(at: root)
            let file = root.appendingPathComponent("powerup-0/unit-01/unit.json")
            var unit = try JSONDecoder().decode(PowerUpUnit.self, from: Data(contentsOf: file))
            let talk = PowerUpCard(id: "talk", type: "rolePlayMission", titleEn: "Talk", titleZh: "说一说",
                                   lilyGuideZh: "跟读。", speakingPromptsEn: ["Hello!", "I'm six."])
            var listen = talk
            listen.id = "interview"
            listen.missionAudio = "audio/pb-1.01.mp3"
            let words = ["kite", "cat", "desk", "fish", "toy", "sun"]
            var bingo = listen
            bingo.id = "bingo"
            bingo.activityMode = "bingo"
            bingo.wordChoices = words
            var draw = talk
            draw.id = "draw"
            draw.activityMode = "reviewWords"
            draw.wordChoices = words
            var story = listen
            story.id = "story"
            story.missionAudio = "audio/pb-1.02.mp3"
            var panels = unit.lessons[0].cards[0]
            panels.audioTracks = (0...1).map { i in
                PowerUpAudioTrack(id: "panel-\(i)", titleEn: "Story", titleZh: "故事", file: "audio/pb-1.02.mp3",
                                  audioStart: Double(i), audioEnd: Double(i + 1))
            }
            unit.lessons[0].cards = [talk, listen, bingo, draw, story, panels]
            try JSONEncoder().encode(unit).write(to: file)
            let audio = FakePowerUpAudio(), speaker = FakeEnglishSpeaker()
            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: audio, englishSpeaker: speaker)
            try expect(engine.openUnit(number: 1) && engine.speakingEnglishID == "prompt:talk-p0", "no opening demonstration")
            engine.nextSubItem()
            engine.selectSubItem(1)
            try expect(speaker.spokenCalls.map(\.text) == ["Hello!", "I'm six."] && !engine.lilySpeaking, "wrong oral prompt")
            engine.selectCard(1)
            try expect(audio.currentFile == listen.missionAudio && !speaker.isSpeaking, "example answer replaced the question")
            engine.nextSubItem()
            engine.previousSubItem()
            try expect(!audio.isPlaying && audio.playedCalls.count == 1 && engine.speakingEnglishID == "prompt:interview-p0",
                       "changing lines replayed the full recording")
            engine.selectCard(2)
            try expect(!audio.isPlaying && !speaker.isSpeaking, "Bingo started before choosing words")
            var round = PowerUpWordRound()
            for word in words { round.select(word) }
            round.start(words: words)
            engine.playWordRound(round)
            try expect(audio.currentFile == bingo.missionAudio && !speaker.isSpeaking, "Bingo missed its caller")
            engine.selectCard(3)
            try expect(!audio.isPlaying && !speaker.isSpeaking, "review started before choosing words")
            engine.playWordRound(round)
            try expect(speaker.spokenCalls.last?.text == round.current, "missed first draw")
            let before = speaker.spokenCalls.count
            round.answer(false)
            engine.playWordRound(round)
            try expect(speaker.spokenCalls.count == before, "retry restarted the same word")
            round.answer(true)
            engine.playWordRound(round)
            try expect(speaker.spokenCalls.count == before + 1 && speaker.spokenCalls.last?.text == round.current, "missed next draw")
            engine.quietMode = true
            round.answer(true)
            engine.playWordRound(round)
            try expect(!speaker.isSpeaking && !audio.isPlaying, "quiet mode leaked a game prompt")
            engine.quietMode = false
            engine.selectCard(4)
            try expect(engine.speakingEnglishID == "prompt:story-p0" && !audio.isPlaying, "whole story replaced the active line")
        }),

        ("PUC-037 counting pictures speak the question and correct count, with replay and uninterrupted final feedback", {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-037-\(UUID())")
            defer { try? FileManager.default.removeItem(at: root) }
            let store = try fixture(); defer { remove(store) }
            try makeSyntheticPowerUpCourse(at: root)
            let file = root.appendingPathComponent("powerup-0/unit-00/unit.json")
            var unit = try JSONDecoder().decode(PowerUpUnit.self, from: Data(contentsOf: file))
            unit.lessons[0].cards = ["cats", "dots"].map { noun in
                PowerUpCard(id: "hello-\(noun)", type: "officialActivity", titleEn: "Count", titleZh: "数一数",
                    lilyGuideZh: "看看图。", activityMode: "pictureMatch",
                    items: [1, 0].enumerated().map { i, answer in
                        PowerUpActivityItem(id: "\(noun)-\(i)", promptEn: "How many \(noun)?", promptZh: "有几个？",
                            image: "cards/fc-25.jpg", options: ["3", "1"], optionImages: nil, correctIndex: answer, feedbackZh: "数对了！")
                    })
            }
            try JSONEncoder().encode(unit).write(to: file)
            let speaker = FakeEnglishSpeaker()
            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: FakePowerUpAudio(), englishSpeaker: speaker)
            var guides: [String] = []
            engine.speakLily = { guides.append($0) }
            try expect(engine.openUnit(number: 0), "missing counting exercise")
            try expect(speaker.spokenCalls == [.init(text: "How many cats?", slow: false)] && guides.isEmpty,
                       "counting should ask the question without the answer")
            let first = engine.activeActivityItem!
            try expect(engine.answerActivityItem(first, choiceIndex: 1), "correct count rejected")
            try expect(speaker.spokenCalls.count == 2 && speaker.spokenCalls.last == .init(text: "How many cats? One cat.", slow: false) && !engine.lilySpeaking,
                       "selecting one must read the English question and singular answer once")
            engine.nextSubItem()
            let last = engine.activeActivityItem!
            try expect(speaker.isSpeaking && speaker.spokenCalls.last?.text == "How many cats?" && !engine.isActivityItemSolved(last),
                       "previous answer leaked")
            engine.toggleSpeed()
            try expect(!engine.answerActivityItem(last, choiceIndex: 1) && !engine.isActivityItemSolved(last) &&
                       speaker.spokenCalls.last == .init(text: "How many cats?", slow: true), "retry revealed the count")
            guides.removeAll()
            try expect(engine.answerActivityItem(last, choiceIndex: 0) && engine.isCardCompleted("hello-cats"), "group not completed")
            try expect(speaker.spokenCalls.last == .init(text: "How many cats? Three cats.", slow: true) &&
                       speaker.isSpeaking && guides.isEmpty, "the final answer was stopped by retry or group praise")
            speaker.finishCurrent()
            try expect(guides.count == 1 && engine.lilySpeaking, "group praise should follow the answer")
            engine.toggleActiveActivityItemAudio()
            try expect(!engine.lilySpeaking && speaker.spokenCalls.count == 6 && speaker.spokenCalls.last?.text == "How many cats? Three cats.",
                       "solved item did not replay the full answer")
            engine.toggleActiveActivityItemAudio()
            try expect(!speaker.isSpeaking && guides.count == 1, "stopping replay repeated praise")
            engine.selectCard(1)
            try expect(speaker.spokenCalls.last?.text == "How many dots?", "dot question missed")
            engine.quietMode = true
            let beforeReplay = speaker.spokenCalls.count
            engine.toggleActiveActivityItemAudio()
            try expect(speaker.spokenCalls.last?.text == "How many dots?", "manual question leaked an answer")
            speaker.finishCurrent()
            try expect(engine.answerActivityItem(engine.activeActivityItem!, choiceIndex: 1) && speaker.spokenCalls.count == beforeReplay + 1,
                       "quiet answer started speech")
            engine.toggleActiveActivityItemAudio()
            try expect(speaker.spokenCalls.last?.text == "How many dots? One dot.", "manual quiet replay missed the answer")
            engine.nextSubItem()
            engine.quietMode = false
            guides.removeAll()
            try expect(engine.answerActivityItem(engine.activeActivityItem!, choiceIndex: 0) &&
                       speaker.spokenCalls.last?.text == "How many dots? Three dots.", "dots answer was not plural")
            engine.quietMode = true
            engine.quietMode = false
            try expect(!speaker.isSpeaking && guides.isEmpty && speaker.spokenCalls.count == beforeReplay + 3, "muting queued praise or replay")
            try expect(engine.answerActivityItem(engine.activeActivityItem!, choiceIndex: 0) && speaker.isSpeaking,
                       "tapping the correct number again should repeat the answer")
            speaker.finishCurrent()
            try expect(guides.isEmpty, "tapping a solved count repeated the group celebration")
            engine.toggleActiveActivityItemAudio()
            engine.exitCourseSpace()
            try expect(!speaker.isSpeaking && guides.isEmpty, "exit leaked answer feedback")
        }),

        ("PUC-036 readAloud models the current word or sentence on entry, paging and selection without awarding credit", {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-036-\(UUID())")
            defer { try? FileManager.default.removeItem(at: root) }
            let store = try fixture(); defer { remove(store) }
            try makeSyntheticPowerUpCourse(at: root, initialReadItems: [
                PowerUpReadItem(id: "word", kind: "word", sentenceEn: "bus", meaningZh: "公交车", image: nil, audio: nil),
                PowerUpReadItem(id: "clip", kind: "sentence", sentenceEn: "It's a bus.", meaningZh: "这是公交车。", image: nil,
                                audio: "audio/pb-0.03.mp3", audioStart: 1.2, audioEnd: 2.8),
                PowerUpReadItem(id: "text", kind: "sentence", sentenceEn: "A red bus.", meaningZh: "红色公交车。", image: nil, audio: nil)
            ])
            var progress = PowerUpProgress(unitID: "unit-00", courseID: "powerup-0")
            progress.readSentenceIDs = ["word"]
            try store.saveCourseProgress(progress)
            let audio = FakePowerUpAudio(), speaker = FakeEnglishSpeaker()
            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: audio, englishSpeaker: speaker)
            var guides: [String] = []
            engine.speakLily = { guides.append($0) }
            try expect(engine.openUnit(number: 0) && engine.isReadSentenceCompleted("word"), "missing saved word")
            try expect(speaker.spokenCalls == [.init(text: "bus", slow: false)] && guides.isEmpty, "entry should read the passed word once")
            engine.toggleSpeed()
            engine.nextSubItem()
            let clip = FakePowerUpAudio.PlayCall(file: "read:clip", start: 1.2, end: 2.8, rate: 0.8)
            try expect(!speaker.isSpeaking && audio.playedCalls == [clip], "next must replace speech with the slow, trimmed sentence")
            engine.previousSubItem()
            engine.selectSubItem(2)
            try expect(!audio.isPlaying && speaker.spokenCalls.map(\.text) == ["bus", "bus", "A red bus."] && speaker.spokenCalls.last?.slow == true, "previous or selection missed or repeated a prompt")
            engine.startLocalRecording = { _ in }
            engine.toggleSpeakingRecording(expectedText: "A red bus.", trackingID: "text")
            try expect(engine.recording && !speaker.isSpeaking, "recording did not stop the example")
            engine.previousSubItem()
            try expect(!engine.recording && audio.isPlaying, "previous did not switch from recording to the clip")
            engine.quietMode = true
            try expect(!audio.isPlaying, "quiet mode did not stop the clip")
            engine.previousSubItem()
            engine.nextSubItem()
            try expect(speaker.spokenCalls.count == 3 && audio.playedCalls.count == 2, "autoplay bypassed quiet mode")
            engine.toggleActiveReadAudio()
            try expect(audio.playedCalls == [clip, clip, clip] && audio.isPlaying, "manual replay in quiet mode failed")
            try expect(!engine.isReadSentenceCompleted("clip") && !engine.isReadSentenceCompleted("text"), "demo awarded credit")
            engine.exitCourseSpace()
            try expect(!audio.isPlaying, "leaving did not stop the clip")
        }),

        ("PUC-035 spoken choices read once on entry, on question changes and on return, with replay and quiet controls", {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-035-\(UUID())")
            defer { try? FileManager.default.removeItem(at: root) }
            let store = try fixture(); defer { remove(store) }
            let items = try makeSpokenChoiceCourse(at: root)
            let speaker = FakeEnglishSpeaker()
            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: FakePowerUpAudio(), englishSpeaker: speaker)
            var guides: [String] = []
            engine.speakLily = { guides.append($0) }
            let first = items[0].promptEn, second = items[1].promptEn
            try expect(engine.openUnit(number: 0), "missing course")
            try expect(speaker.spokenCalls == [.init(text: first, slow: false)] && guides.isEmpty, "entry must read only the English question")
            engine.selectSubItem(0)
            try expect(speaker.isSpeaking && speaker.spokenCalls.count == 1 && !engine.isActivityItemSolved(items[0]), "same item restarted or revealed answer")
            engine.toggleSpeed()
            engine.nextSubItem()
            try expect(speaker.spokenCalls.last == .init(text: second, slow: true), "next did not respect slow mode")
            engine.previousSubItem()
            engine.selectSubItem(1)
            try expect(engine.answerActivityItem(items[1], choiceIndex: items[1].correctIndex), "picture answer rejected")
            try expect(speaker.spokenCalls.map(\.text) == [first, second, first, second], "unexpected speech on answer or navigation")
            engine.toggleActiveActivityItemAudio()
            try expect(!speaker.isSpeaking, "stop did not interrupt automatic reading")
            engine.toggleActiveActivityItemAudio()
            try expect(speaker.spokenCalls.last?.text == second && speaker.isSpeaking, "manual replay failed")
            engine.quietMode = true
            try expect(!speaker.isSpeaking, "quiet mode left an automatic prompt playing")
            engine.previousSubItem()
            engine.quietMode = false
            try expect(speaker.spokenCalls.count == 5, "quiet navigation queued a prompt")
            engine.nextSubItem()
            try expect(speaker.spokenCalls.count == 6 && engine.isActivityItemSolved(items[1]), "revisiting a solved question did not read it")
            engine.nextSubItem()
            try expect(!speaker.isSpeaking && speaker.spokenCalls.count == 6 && guides.count == 1, "speech leaked into the next activity")
            engine.previousCardOrLesson()
            try expect(speaker.spokenCalls.count == 7 && speaker.spokenCalls.last?.text == first, "returning to this card was silent")
            engine.exitCourseSpace()
            try expect(!speaker.isSpeaking, "leaving course did not stop the prompt")
        }),

        ("PUC-024 hear a sentence, choose its picture, record and replay without needing the optional printout", {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-024-\(UUID())")
            defer { try? FileManager.default.removeItem(at: root) }
            let store = try fixture(); defer { remove(store) }
            let items = try makeSpokenChoiceCourse(at: root)
            let speaker = FakeEnglishSpeaker(), audio = FakePowerUpAudio(), rec = FakeCourseRecognizer()
            rec.nextResult = "A red kite."
            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: audio, englishRecognizer: rec, englishSpeaker: speaker)
            engine.quietMode = true
            try expect(engine.openUnit(number: 0) && engine.activeCard?.hasPaperActivity == true && engine.printableURL == nil,
                       "optional paper activity required a printer")
            engine.toggleActiveActivityItemAudio()
            try expect(speaker.spokenCalls.last?.text == items[0].promptEn && audio.playedCalls.isEmpty, "wrong demonstration")
            try expect(!engine.answerActivityItem(items[0], choiceIndex: 1) && !engine.isActivityItemSolved(items[0]), "wrong picture accepted")
            try expect(engine.answerActivityItem(items[0], choiceIndex: 0), "correct picture rejected")
            let wav = RealtimeNarrator.wave(Data(repeating: 6, count: 2048))
            engine.startLocalRecording = { onReady in onReady(wav) }
            engine.toggleSpeakingRecording(expectedText: items[0].promptEn, trackingID: items[0].id)
            for _ in 0..<100 where !engine.isSpokenCompleted(items[0].id) { try await Task.sleep(nanoseconds: 5_000_000) }
            engine.toggleMyRecordingReplay()
            try expect(audio.playedDataBytes.last == wav && engine.isSpokenCompleted(items[0].id), "new recording not replayable")
            engine.nextSubItem()
            try expect(!audio.isPlaying && engine.recordedAudioData == nil && engine.activeActivityItem == items[1] &&
                       !engine.isActivityItemSolved(items[1]), "cross-question state leak")
            engine.previousSubItem()
            try expect(engine.isActivityItemSolved(items[0]), "lost the answer on return")
        }),

        ("PUC-015 unified readAloud merges word and sentence reading without duplication and supports official Unit 1 Extension Test", {
            let store = try fixture(); defer { remove(store) }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-015-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)
            let audio = FakePowerUpAudio()
            let enSpeaker = FakeEnglishSpeaker()
            let rec = FakeCourseRecognizer()

            // Verify unified readAloud supports both kind="word" and kind="sentence" in one progressive card
            let wordItem = PowerUpReadItem(id: "r-w1", kind: "word", sentenceEn: "Jim", meaningZh: "吉姆", image: nil, audio: nil)
            let sentItem = PowerUpReadItem(id: "r-s1", kind: "sentence", sentenceEn: "Hello, Mum.", meaningZh: "你好，妈妈。", image: nil, audio: "audio/pb-0.01.mp3", audioStart: 23.40, audioEnd: 25.00)
            try expect(wordItem.isWord && !sentItem.isWord, "PowerUpReadItem kind classification failed")

            // Verify real imported managed course (if present) or synthetic fixture has zero duplicate flashcardSpeak and valid official slices
            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: audio, englishRecognizer: rec, englishSpeaker: enSpeaker)
            engine.quietMode = true
            try expect(engine.openUnit(number: 0), "Unit 0 open failed")
            for lesson in engine.activeUnit!.lessons {
                for card in lesson.cards {
                    try expect(card.type != "flashcardSpeak", "duplicate flashcardSpeak found in Unit 0 \(lesson.id)")
                }
            }
            // Verify reading item with audio == nil speaks exact English word cleanly
            engine.playExactEnglish(text: wordItem.sentenceEn, audioFile: wordItem.audio, start: wordItem.audioStart, end: wordItem.audioEnd, playbackID: "read:\(wordItem.id)")
            try expect(enSpeaker.spokenCalls.last?.text == "Jim", "unified readAloud word did not speak cleanly")

            // Verify official Unit 1 Extension Test card schema (writing spellItems + TR01 sliced listening) passes validation
            let extUnit = PowerUpUnit(
                id: "unit-01-ext", courseID: "powerup-0", unitNumber: 1,
                title: "Friends and family", titleZh: "朋友和家人", literacyStage: "active_read_spell",
                outcomesZh: ["单元测试"], keyPatterns: ["She's my sister."], phonicsFocus: "b,c,m", crossCurricularTopic: "Family",
                vocabulary: [],
                lessons: [
                    PowerUpLesson(
                        id: "u01-l10", order: 10, kind: "review", badge: "Unit Test",
                        title: "Official Test", titleZh: "官方结课测验", pbPage: 17, abPage: 17, outcomeZh: "结课测验", lilyOpeningZh: "开始测验",
                        cards: [
                            PowerUpCard(id: "ext-spell", type: "wordSpell", titleEn: "Write the words", titleZh: "拼写 6 词", lilyGuideZh: "", spellItems: [
                                PowerUpSpellItem(id: "ext-cat", word: "cat", hintZh: "小猫", sentenceFrameEn: "6. ____", image: nil, audio: nil)
                            ]),
                            PowerUpCard(id: "ext-tr01", type: "officialActivity", titleEn: "Listening TR01", titleZh: "听力连线", lilyGuideZh: "", activityMode: "chooseNumber", activityAudio: "audio/ext-tr01.mp3", items: [
                                PowerUpActivityItem(id: "ext-q1", promptEn: "1.", promptZh: "第 1 题", image: nil, options: ["a", "e"], optionImages: nil, correctIndex: 1, feedbackZh: "e", audioStart: 12.40, audioEnd: 23.00)
                            ]),
                        ]
                    )
                ],
                homeBookletPages: [], craftPdf: nil, craftPreviewImage: nil
            )
            try expect(extUnit.validatesCurriculumAssets, "official Unit 1 Extension Test card schema failed validation")
        }),

        ("PUC-028 ordered listening banks do not encode the answer sequence or change stored source indexes", {
            let options = ["窗边", "椅子下", "床上", "门口", "桌上"]
            let items = options.indices.map { i in
                PowerUpActivityItem(id: "item-\(i)", promptEn: "Listen", promptZh: "听一听", image: nil, options: options,
                                    optionImages: nil, correctIndex: i, feedbackZh: "对了")
            }
            let card = PowerUpCard(id: "positions", type: "officialActivity", titleEn: "Where?", titleZh: "在哪里？",
                                   lilyGuideZh: "听音找位置", activityMode: "listenAndFind", items: items)
            let display = card.presentationOrder(for: items[0])
            try expect(display != Array(options.indices) && display.sorted() == Array(options.indices), "order disclosed every answer")
            for item in items {
                try expect(card.presentationOrder(for: item) == display && item.options == options, "choices moved between items")
            }
        }),

        ("PUC-029 review and listening bingo allow six picks, retry, full coverage and an independent new round", {
            let words = ["lamp", "ball", "tree", "fish", "sun", "bus", "bike", "doll"]
            var round = PowerUpWordRound()
            round.start(words: words)
            try expect(!round.started, "empty round started")
            for word in words { round.select(word) }
            try expect(round.chosen.count == 6, "exceeded six choices")
            round.select("bus")
            round.select("bike")
            round.start(words: words)
            guard let first = round.current else { throw PartnerError.message("no first word") }
            round.answer(!round.chosen.contains(first))
            try expect(round.retry && round.current == first && round.marked.isEmpty, "wrong response advanced the draw")
            for _ in words.indices {
                if let current = round.current { round.answer(round.chosen.contains(current)) }
            }
            try expect(round.finished && round.marked == round.chosen, "review left words behind")
            round = PowerUpWordRound()
            for word in words.suffix(6) { round.select(word) }
            round.start(words: words)
            round.markHeard("lamp")
            try expect(round.marked.isEmpty, "absent word was credited")
            for word in words.suffix(6) { round.markHeard(word) }
            try expect(round.finished, "bingo did not finish")
            round.markHeard("fish")
            try expect(!round.finished && round.marked.count == 5, "cannot undo an accidental tap")
        }),

        ("PUC-034 writing exercises keep spellable picture clues and preserve the bookmarked next activity after insertion", {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-034-\(UUID())")
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)
            let store = try fixture(); defer { remove(store) }
            let file = root.appendingPathComponent("powerup-0/unit-01/unit.json")
            var unit = try JSONDecoder().decode(PowerUpUnit.self, from: Data(contentsOf: file))
            let next = unit.lessons[0].cards[2]
            var old = PowerUpProgress(unitID: unit.id, courseID: unit.courseID)
            old.lastLessonID = unit.lessons[0].id
            old.lastCardIndex = 2
            old.lastCardID = next.id
            try store.saveCourseProgress(old)
            let task = PowerUpCard(id: "write", type: "wordSpell", titleEn: "Write", titleZh: "看图写词", lilyGuideZh: "补全短语",
                                    spellItems: [PowerUpSpellItem(id: "write-a", word: "blue", hintZh: "蓝色", sentenceFrameEn: "____ boat", image: "cards/fc-26.jpg", audio: nil),
                                                 PowerUpSpellItem(id: "write-b", word: "boat", hintZh: "小船", sentenceFrameEn: "blue ____", image: "cards/fc-26.jpg", audio: nil)])
            unit.lessons[0].cards.insert(task, at: 2)
            try JSONEncoder().encode(unit).write(to: file)
            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: FakePowerUpAudio(), englishSpeaker: FakeEnglishSpeaker())
            engine.quietMode = true
            try expect(engine.openUnit(number: 1) && engine.activeCard?.id == next.id, "inserted writing step hijacked bookmark")
            engine.previousCardOrLesson()
            for word in ["blue", "boat"] {
                for letter in word { try expect(engine.handleSpellKey(letter), "letter missing from bank") }
                try expect(engine.spellSolved, "could not finish phrase")
                engine.nextSubItem()
            }
            try expect(engine.activeCard?.id == next.id, "missing next activity")
        }),

        ("PUC-033 the complete shelf reserves space for all ten unit buttons without losing the final row", {
            for height: CGFloat in [532, 620, 630, 780, 900] {
                let layout = PowerUpShelfGrid(height: height, units: 10)
                let occupied = layout.rowHeight * 5 + layout.gap * 4 + layout.padding * 2
                try expect(layout.rows == 5 && layout.rowHeight >= 88 && occupied <= height, "Unit 9 is below the fold")
            }
        }),

        ("PUC-032 scene playback is separate from the word and sentence on its hotspots", {
            let store = try fixture(); defer { remove(store) }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-032-\(UUID())")
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)
            let speaker = FakeEnglishSpeaker(), audio = FakePowerUpAudio()
            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: audio, englishSpeaker: speaker)
            engine.quietMode = true
            guard engine.openUnit(number: 1), let track = engine.activeCard?.audioTracks?.first else {
                throw PartnerError.message("missing story recording")
            }
            let phrase = PowerUpHotspot(id: "hungry", labelEn: "Rabbit", labelZh: "小兔子", x: 0.5, y: 0.5, radius: 0.08,
                                       spokenEn: "I'm very hungry!", audio: track.file, audioStart: 13.64, audioEnd: 15.70)
            engine.toggleAudioTrack(track)
            engine.tapHotspot(phrase)
            try expect(audio.playedCalls.count == 2 && audio.playedCalls[0].start == nil &&
                       audio.playedCalls[1].start == 13.64 && audio.playedCalls[1].end == 15.70, "point played the whole story")
            engine.tapHotspot(PowerUpHotspot(id: "object", labelEn: "clock", labelZh: "钟", x: 0.2, y: 0.4,
                                              radius: 0.1, spokenEn: "A watermelon clock."))
            try expect(speaker.spokenCalls.last?.text == "A watermelon clock." && !audio.isPlaying, "word audio replaced the full sentence")
        }),

        ("PUC-030 jumping to the final activity does not complete missing lessons or announce unit mastery", {
            let store = try fixture(); defer { remove(store) }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-030-\(UUID())")
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)
            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: FakePowerUpAudio(), englishSpeaker: FakeEnglishSpeaker())
            engine.quietMode = true
            try expect(engine.openUnit(number: 1), "missing unit")
            engine.selectLesson(1)
            engine.selectCard(2)
            engine.nextCardOrLesson()
            try expect(!engine.isLessonCompleted("u01-l02") && !engine.statusBanner.contains("全部"), "last card credited a skipped lesson")
            engine.selectLesson(0)
            for lesson in engine.activeUnit!.lessons {
                for _ in lesson.cards { engine.nextCardOrLesson() }
                try expect(engine.isLessonCompleted(lesson.id), "missing credit after visiting every step")
            }
            try expect(engine.statusBanner.contains("全部"), "missing completed unit announcement")
        }),

        ("PUC-031 a plain turn cannot acquire a course opened after send", {
            let store = try fixture(); defer { remove(store) }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-031-\(UUID())")
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)
            let model = FakeModel([finish("雪花落在了树上。")])
            let app = AppModel(store: store, keyProvider: { "fixture" }, modelFactory: { _ in model },
                               replySpeaker: { _ in }, booksDirectory: root, coursesDirectory: root,
                               courseAudio: FakePowerUpAudio(), courseEnglishSpeaker: FakeEnglishSpeaker())
            defer { app.cancel() }
            app.courseEngine.quietMode = true
            app.send("讲一个小雪花的故事")
            try expect(app.courseEngine.openUnit(number: 1), "course not opened")
            for _ in 0..<100 where app.busy { try await Task.sleep(nanoseconds: 10_000_000) }
            try expect(model.prompts.count == 1 && !model.prompts[0].contains("powerup_course_context"), "late course leaked into chat")
        }),

        ("PUC-031 delayed audio completion cannot clear a replay or credit a different page", {
            let store = try fixture(); defer { remove(store) }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-031-audio-\(UUID())")
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)
            let audio = FakePowerUpAudio()
            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: audio, englishSpeaker: FakeEnglishSpeaker())
            engine.quietMode = true
            try expect(engine.openUnit(number: 1), "course not opened")
            let file = "audio/pb-1.01.mp3"
            engine.toggleAudio(relativePath: file)
            let delayed = audio.takeCompletion()
            engine.stopAudio()
            engine.toggleAudio(relativePath: file)
            delayed?(true)
            try expect(delayed != nil && engine.playingAudioID == file && !engine.isCardCompleted("u01-l01-c1"), "old completion affected replay")
            audio.finishCurrent()
            try expect(engine.isCardCompleted("u01-l01-c1"), "current playback was not credited")
        }),

        ("PUC-031 queued video end cannot mark the following card as visited", {
            let store = try fixture(); defer { remove(store) }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-031-video-\(UUID())")
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)
            let file = root.appendingPathComponent("powerup-0/unit-01/unit.json")
            var unit = try JSONDecoder().decode(PowerUpUnit.self, from: Data(contentsOf: file))
            unit.lessons[0].cards.insert(PowerUpCard(id: "video", type: "videoPlayer", titleEn: "Movie", titleZh: "视频",
                lilyGuideZh: "", videoFile: "audio/pb-1.01.mp3"), at: 0)
            try JSONEncoder().encode(unit).write(to: file)
            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: FakePowerUpAudio(), englishSpeaker: FakeEnglishSpeaker())
            engine.quietMode = true
            guard engine.openUnit(number: 1), let item = engine.videoPlayer?.currentItem else { throw PartnerError.message("missing player") }
            NotificationCenter.default.post(name: .AVPlayerItemDidPlayToEndTime, object: item)
            engine.selectCard(1)
            await Task.yield()
            try expect(!engine.isCardCompleted("u01-l01-c1"), "finished video completed unseen card")
        }),

        ("PUC-025 role-play handoff preserves single-turn context without intent hijack, TTS isolates stale cancel, listenAndSay prompts replay, matchPairs/multiPick restore and derange", {
            // 1. Role-play starter containing "Power Up 0 第一单元" must NOT bounce back into Unit 1,
            //    must inject Unit 1 context into that turn, and must clear context for subsequent turns.
            let store = try fixture(); defer { remove(store) }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-025-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)
            let unit1URL = root.appendingPathComponent("powerup-0/unit-01/unit.json")
            var unit1 = try JSONDecoder().decode(PowerUpUnit.self, from: Data(contentsOf: unit1URL))
            unit1.lessons[0].cards.append(PowerUpCard(
                id: "u01-roleplay-handoff", type: "rolePlayMission",
                titleEn: "Talk to Cameron", titleZh: "和卡梅隆聊聊天", lilyGuideZh: "试试开口说",
                speakingPromptsEn: ["Hello, Cameron!"],
                cloudStarterZh: "我刚学完 Power Up 0 第一单元第 2 课，能像小猫 Cameron 一样问问我的名字吗？"
            ))
            try JSONEncoder().encode(unit1).write(to: unit1URL)

            let model = FakeModel([finish("Hello! What's your name?"), finish("好的，我们聊月亮故事吧！")])
            let app = AppModel(
                store: store, keyProvider: { "fixture" }, modelFactory: { _ in model },
                replySpeaker: { _ in }, booksDirectory: root, coursesDirectory: root,
                courseAudio: FakePowerUpAudio(), courseEnglishSpeaker: FakeEnglishSpeaker()
            )
            defer { app.cancel() }
            app.courseEngine.quietMode = true
            try expect(app.courseEngine.openUnit(number: 1), "open unit 1")
            let rpIdx = app.courseEngine.activeLesson!.cards.count - 1
            app.courseEngine.selectCard(rpIdx)
            app.courseEngine.sendRolePlayToCloudLily()
            try expect(!app.courseEngine.isInCourseSpace && app.storySession.powerUpContext == nil,
                       "role-play handoff should exit course space and clear session context immediately")
            for _ in 0..<100 where app.busy || model.prompts.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
            try expect(!app.courseEngine.isInCourseSpace && model.prompts.count == 1,
                       "role-play handoff was hijacked by PowerUpLibrary.matchIntent instead of sending to Lily")
            try expect(model.prompts[0].contains("Friends and family") && model.prompts[0].contains("What's your name?"),
                       "role-play starter turn lost active Power Up context")

            app.send("讲个月亮故事")
            for _ in 0..<100 where app.busy || model.prompts.count < 2 { try await Task.sleep(nanoseconds: 10_000_000) }
            try expect(!model.prompts[1].contains("Friends and family"),
                       "Power Up context leaked past the role-play starter turn")

            // 2. NativePowerUpEnglishSpeaker ignores stale utterance callbacks after rapid switch
            let nativeSpeaker = NativePowerUpEnglishSpeaker()
            var finishes = 0
            let staleUtterance = AVSpeechUtterance(string: "old")
            nativeSpeaker.speak("cat", slow: false) { finishes += 1 }
            try expect(nativeSpeaker.isSpeaking, "native speaker did not mark speaking")
            nativeSpeaker.handleSynthesizerCallback(utteranceID: ObjectIdentifier(staleUtterance))
            try expect(nativeSpeaker.isSpeaking && finishes == 0,
                       "stale utterance cancel/finish cleared active native speaker state")
            nativeSpeaker.stop()
            try expect(!nativeSpeaker.isSpeaking, "native speaker did not stop cleanly")

            // 3. listenAndSay wrong choice shows replay-audio prompt (not visual-only prompt)
            let spokenCard = PowerUpCard(
                id: "listen-say-test", type: "officialActivity", titleEn: "Listen", titleZh: "听句选图", lilyGuideZh: "",
                activityMode: "listenAndSay",
                items: [PowerUpActivityItem(id: "ls-0", promptEn: "A cat and a bus.", promptZh: "听句子选图",
                                            image: nil, options: ["bus", "boat"], optionImages: nil, correctIndex: 0, feedbackZh: "对了")]
            )
            // 4. matchPairs derangedPairs has no fixed points, and matchPairs/multiPick restore state on revisit
            let pairsCard = PowerUpCard(
                id: "mp-test", type: "officialActivity", titleEn: "Match", titleZh: "首音连线", lilyGuideZh: "",
                activityMode: "matchPairs",
                pairs: [
                    PowerUpMatchPair(id: "p1", leftEn: "Cameron", leftImage: nil, rightEn: "café", rightImage: nil),
                    PowerUpMatchPair(id: "p2", leftEn: "Matt", leftImage: nil, rightEn: "mum", rightImage: nil),
                    PowerUpMatchPair(id: "p3", leftEn: "brother", leftImage: nil, rightEn: "book", rightImage: nil),
                ]
            )
            let deranged = pairsCard.derangedPairs
            try expect(deranged.count == 3 && zip(pairsCard.pairs!, deranged).allSatisfy { $0.id != $1.id },
                       "matchPairs right column kept a fixed point across from its match")
            let multiCard = PowerUpCard(
                id: "multi-test", type: "officialActivity", titleEn: "Pick", titleZh: "找家人", lilyGuideZh: "",
                activityMode: "multiPick",
                items: [
                    PowerUpActivityItem(id: "m1", promptEn: "Dad", promptZh: "爸爸", image: nil, options: [], optionImages: nil, correctIndex: 0, feedbackZh: ""),
                    PowerUpActivityItem(id: "m2", promptEn: "Friend", promptZh: "朋友", image: nil, options: [], optionImages: nil, correctIndex: 0, feedbackZh: ""),
                    PowerUpActivityItem(id: "m3", promptEn: "Mum", promptZh: "妈妈", image: nil, options: [], optionImages: nil, correctIndex: 0, feedbackZh: ""),
                ],
                multiPickTargetIDs: ["m1", "m3"]
            )
            let unit2URL = root.appendingPathComponent("powerup-0/unit-00/unit.json")
            var unit0 = try JSONDecoder().decode(PowerUpUnit.self, from: Data(contentsOf: unit2URL))
            unit0.lessons[0].cards = [spokenCard, pairsCard, multiCard]
            try JSONEncoder().encode(unit0).write(to: unit2URL)

            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: FakePowerUpAudio(), englishSpeaker: FakeEnglishSpeaker())
            engine.quietMode = true
            try expect(engine.openUnit(number: 0), "open unit 0")
            try expect(!engine.answerActivityItem(spokenCard.items![0], choiceIndex: 1) && engine.statusBanner.contains("再听一遍"),
                       "listenAndSay wrong choice showed look-only prompt: \(engine.statusBanner)")

            engine.selectCard(1)
            for pair in pairsCard.pairs! {
                engine.tapMatchLeft(pair.id)
                try expect(engine.tapMatchRight(pair.id), "match pair \(pair.id) failed")
            }
            engine.selectCard(2)
            engine.toggleMultiPick("m1")
            engine.toggleMultiPick("m3")
            try expect(engine.submitMultiPick(), "multiPick failed")

            // Revisit both cards -> completed selections must restore cleanly
            engine.selectCard(1)
            try expect(engine.matchedPairIDs == Set(["p1", "p2", "p3"]), "matchPairs did not restore completed state on revisit")
            engine.selectCard(2)
            try expect(engine.multiPickSelected == Set(["m1", "m3"]), "multiPick did not restore completed selections on revisit")
        }),

        ("PUC-026 all ten units open via shelf and natural intents with independent bookmarks, T-shirt mixed-case keyboard spelling, and generic matchPairs/multiPick copy", {
            let store = try fixture(); defer { remove(store) }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-026-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)
            let courseDir = root.appendingPathComponent("powerup-0", isDirectory: true)
            let titles: [(Int, String, String)] = [
                (3, "Food shopping", "买食物"), (4, "At home", "在家里"), (5, "My body", "我的身体"),
                (6, "My toys", "我的玩具"), (7, "Free time", "自由时光"),
                (8, "We're having fun!", "玩得真开心"), (9, "Moving to the farm", "搬去农场")
            ]
            var manifest = PowerUpLibrary.loadCourse(from: root)!
            for (n, en, zh) in titles {
                let uDir = courseDir.appendingPathComponent(String(format: "unit-%02d", n), isDirectory: true)
                try FileManager.default.createDirectory(at: uDir, withIntermediateDirectories: true)
                let cards: [PowerUpCard] = [
                    PowerUpCard(id: "u\(n)-spell", type: "wordSpell", titleEn: "Spell", titleZh: "拼词", lilyGuideZh: "拼一拼",
                                spellItems: [PowerUpSpellItem(id: "u\(n)-sp-1", word: n == 9 ? "T-shirt" : "watermelon", hintZh: "测试词", sentenceFrameEn: nil, image: nil, audio: nil)]),
                    PowerUpCard(id: "u\(n)-match", type: "officialActivity", titleEn: "Match", titleZh: "实物配对", lilyGuideZh: "配对",
                                activityMode: "matchPairs",
                                pairs: [
                                    PowerUpMatchPair(id: "u\(n)-mp1", leftEn: "cow", leftImage: nil, rightEn: "milk", rightImage: nil),
                                    PowerUpMatchPair(id: "u\(n)-mp2", leftEn: "bee", leftImage: nil, rightEn: "honey", rightImage: nil),
                                ]),
                    PowerUpCard(id: "u\(n)-multi", type: "officialActivity", titleEn: "Pick", titleZh: "多选练习", lilyGuideZh: "多选",
                                activityMode: "multiPick",
                                items: [
                                    PowerUpActivityItem(id: "u\(n)-m1", promptEn: "dog", promptZh: "小狗", image: nil, options: [], optionImages: nil, correctIndex: 0, feedbackZh: ""),
                                    PowerUpActivityItem(id: "u\(n)-m2", promptEn: "cat", promptZh: "小猫", image: nil, options: [], optionImages: nil, correctIndex: 0, feedbackZh: ""),
                                ],
                                multiPickTargetIDs: ["u\(n)-m1"])
                ]
                let unit = PowerUpUnit(
                    id: String(format: "unit-%02d", n), courseID: "powerup-0", unitNumber: n,
                    title: en, titleZh: zh, literacyStage: "active_read_spell",
                    outcomesZh: [zh], keyPatterns: ["I want a \(en)."], phonicsFocus: "Review", crossCurricularTopic: en,
                    vocabulary: [],
                    lessons: [PowerUpLesson(id: "u0\(n)-l01", order: 1, kind: "vocabulary1", badge: en, title: en, titleZh: zh, pbPage: 28, abPage: 28, outcomeZh: zh, lilyOpeningZh: zh, cards: cards)],
                    homeBookletPages: [], craftPdf: nil, craftPreviewImage: nil
                )
                try JSONEncoder().encode(unit).write(to: uDir.appendingPathComponent("unit.json"))
                manifest.units.append(PowerUpUnitSummary(
                    id: unit.id, unitNumber: n, title: en, titleZh: zh, subtitleZh: zh,
                    literacyStage: "active_read_spell", coverImage: nil, folder: unit.id,
                    available: true, lessonCount: 1, videoCount: 0, vocabPreview: [en]
                ))
            }
            manifest.units[2].available = true
            let u2Dir = courseDir.appendingPathComponent("unit-02", isDirectory: true)
            try FileManager.default.createDirectory(at: u2Dir, withIntermediateDirectories: true)
            try Data(contentsOf: courseDir.appendingPathComponent("unit-01/unit.json")).write(to: u2Dir.appendingPathComponent("unit.json"))
            try JSONEncoder().encode(manifest).write(to: courseDir.appendingPathComponent("course.json"))

            let reloaded = PowerUpLibrary.loadCourse(from: root)!
            try expect(reloaded.availableUnits.map(\.unitNumber) == Array(0...9), "10-unit shelf incomplete")
            let intents: [(String, Int)] = [
                ("英语课第三单元", 3), ("Power Up Unit 4", 4), ("上英语第 5 单元", 5),
                ("Power Up My toys", 6), ("PowerUp Unit7", 7), ("Power Up We're having fun!", 8), ("英语课第九单元", 9)
            ]
            for (query, expected) in intents {
                try expect(PowerUpLibrary.matchIntent(for: query, manifest: reloaded) == .openUnit(expected), "intent failed: \(query)")
            }

            let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: FakePowerUpAudio(), englishSpeaker: FakeEnglishSpeaker())
            engine.quietMode = true
            try expect(engine.openUnit(number: 9), "failed to open unit 9")
            // Lowercase keyboard input must spell "T-shirt" even though 't' appears twice in mixed case!
            for ch in "t-shirt" {
                try expect(engine.handleSpellKey(ch), "failed mixed-case keyboard char '\(ch)' on T-shirt")
            }
            try expect(engine.isWordSpelled("u9-sp-1"), "T-shirt spelling not marked solved")

            // Generic non-phonics matchPairs and non-family multiPick must NOT show Unit 1 family/phonics copy
            engine.selectCard(1)
            engine.tapMatchLeft("u9-mp1")
            try expect(engine.tapMatchRight("u9-mp1") && !engine.statusBanner.contains("开头声音"), "non-phonics matchPairs showed phonics wording")
            engine.selectCard(2)
            engine.toggleMultiPick("u9-m1")
            try expect(engine.submitMultiPick() && !engine.multiPickFeedback.contains("吉姆"), "non-family multiPick showed Jim family wording")

            // Independent bookmark across units
            try expect(engine.openUnit(number: 3), "open unit 3")
            engine.selectCard(1)
            try expect(engine.openUnit(number: 9) && engine.activeCardIndex == 2, "unit 9 bookmark lost")
            try expect(engine.openUnit(number: 3) && engine.activeCardIndex == 1, "unit 3 bookmark lost")
        }),

        ("PUC-027 stage review lessons 11 and 12 format menu titles, persist bookmarks, and validate multi-unit structure", {
            let store = try fixture(); defer { remove(store) }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-puc-027-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            try makeSyntheticPowerUpCourse(at: root)
            let courseDir = root.appendingPathComponent("powerup-0", isDirectory: true)
            let u3Dir = courseDir.appendingPathComponent("unit-03", isDirectory: true)
            try FileManager.default.createDirectory(at: u3Dir, withIntermediateDirectories: true)
            let lessons: [PowerUpLesson] = (1...12).map { idx in
                let isRev = idx >= 11
                let title = isRev ? "阶段复习 1–3（\(idx == 11 ? "上" : "下")）" : "第 \(idx) 课"
                return PowerUpLesson(
                    id: String(format: "u03-l%02d", idx), order: idx,
                    kind: isRev ? "stageReview\(idx - 10)" : "lesson",
                    badge: isRev ? "Review Units 1–3" : "Lesson \(idx)",
                    title: isRev ? "Review Units 1–3" : "Lesson \(idx)", titleZh: title,
                    pbPage: 27 + idx, abPage: 27 + idx, outcomeZh: "巩固复习", lilyOpeningZh: "开始复习",
                    cards: [PowerUpCard(id: "u03-l\(idx)-c1", type: "rolePlayMission", titleEn: "Say", titleZh: "说一说",
                                        lilyGuideZh: "跟着说", speakingPromptsEn: ["There are three apples."])]
                )
            }
            let unit3 = PowerUpUnit(
                id: "unit-03", courseID: "powerup-0", unitNumber: 3,
                title: "Food shopping", titleZh: "买食物", literacyStage: "active_read_spell",
                outcomesZh: ["认识食物", "阶段复习 1–3"], keyPatterns: ["There's / There are ..."],
                phonicsFocus: "b, c", crossCurricularTopic: "Where food comes from",
                vocabulary: [], lessons: lessons, homeBookletPages: [], craftPdf: nil, craftPreviewImage: nil
            )
            try expect(unit3.validatesCurriculumAssets, "12-lesson stage-review unit failed validation")
            try expect(lessons[10].menuTitle(in: 3) == "Unit 3 · 第11课 · 阶段复习 1–3（上）" &&
                       lessons[11].menuTitle(in: 3) == "Unit 3 · 第12课 · 阶段复习 1–3（下）",
                       "stage review lesson menu title unexpected")
            try JSONEncoder().encode(unit3).write(to: u3Dir.appendingPathComponent("unit.json"))
            var manifest = PowerUpLibrary.loadCourse(from: root)!
            manifest.units.append(PowerUpUnitSummary(
                id: "unit-03", unitNumber: 3, title: "Food shopping", titleZh: "买食物",
                subtitleZh: "水果食物与阶段复习", literacyStage: "active_read_spell",
                coverImage: nil, folder: "unit-03", available: true, lessonCount: 12, videoCount: 6, vocabPreview: ["apple"]
            ))
            try JSONEncoder().encode(manifest).write(to: courseDir.appendingPathComponent("course.json"))

            let e1 = PowerUpCourseEngine(store: store, coursesRoot: root, audio: FakePowerUpAudio(), englishSpeaker: FakeEnglishSpeaker())
            e1.quietMode = true
            try expect(e1.openUnit(number: 3), "open unit 3")
            e1.selectLesson(11)
            try expect(e1.activeLesson?.id == "u03-l12" && e1.activeLesson?.pbPage == 39, "did not reach lesson 12")
            let e2 = PowerUpCourseEngine(store: store, coursesRoot: root, audio: FakePowerUpAudio(), englishSpeaker: FakeEnglishSpeaker())
            e2.quietMode = true
            try expect(e2.openUnit(number: 3) && e2.activeLessonIndex == 11 && e2.activeLesson?.id == "u03-l12",
                       "lesson 12 stage-review bookmark did not restore across restart")
        }),
    ]
}

// PUC-016 / PUC-017. Optional local integration check, never run by the fixture-only suite.
// Inventory is independent of the exporter. A file on disk or a word clip alone is not
// evidence that a child can open the page or listen to the lesson recording.
@MainActor func checkPowerUpCourse(at root: URL) throws {
    let store = try fixture(); defer { remove(store) }
    let audio = FakePowerUpAudio()
    let speaker = FakeEnglishSpeaker()
    let engine = PowerUpCourseEngine(store: store, coursesRoot: root, audio: audio, englishSpeaker: speaker)
    engine.quietMode = true
    // Printed page -> PB identifiers, AB identifiers, supplement, video index.
    let syllabus: [(pb: [Int], ab: [Int], extra: String?, video: Int?)] = [
        ([1], [], nil, nil), ([2, 3], [], nil, 1), ([4, 5], [1], nil, 2), ([6, 7], [2, 3], nil, 3),
        ([1, 2, 3], [1], "ws-01", 1), ([4, 5, 6], [2, 3], "ws-02", 2), ([7, 8], [4, 5], nil, 3),
        ([9, 10, 11, 12], [6, 7], "ws-03", 4), ([13], [], nil, nil), ([13], [8, 9], nil, nil),
        ([14, 15, 16], [10, 11, 12], nil, nil), ([17], [], nil, 5), ([18], [13], nil, 6),
        ([19, 20], [14], "ext-tr01", nil),
        ([1, 2, 3], [1], "ws-04", 1), ([4, 5, 6], [2, 3], nil, 2), ([7, 8], [4, 5], "ws-05", 3),
        ([9, 10, 11, 12], [6, 7], "ws-06", 4), ([13], [8], nil, nil), ([13], [9], nil, nil),
        ([14, 15, 16], [10], nil, nil), ([17, 18], [], nil, 5), ([19], [11], nil, 6),
        ([20, 21], [12], "ext-tr02", nil),
        // Unit 3 and Review 1–3, pages 28–39
        ([1,2,3], [1], "ws-07", 1), ([4,5,6], [2,3], "ws-08", 2), ([7,8], [4,5], nil, 3),
        ([9,10,11,12], [6], "ws-09", 4), ([13], [], nil, nil), ([13], [], nil, nil),
        ([14,15], [], nil, nil), ([16,17], [], nil, 5), ([18], [7], nil, 6), ([19,20], [8], "ext-tr03", nil),
        ([21,22], [9,10], nil, nil), ([23], [], "rev-tr04", nil),
        // Unit 4, pages 40–49
        ([1,2,3], [1], "ws-10", 1), ([4,5,6], [2,3,4], nil, 2), ([7,8], [5,6], nil, 3),
        ([9,10,11,12], [7,8], "ws-11", 4), ([13], [9], nil, nil), ([13], [10], nil, nil),
        ([14,15,16], [11,12], nil, nil), ([17,18], [], nil, 5), ([19], [13], nil, 6), ([20,21], [14], "ext-tr05", nil),
        // Unit 5, pages 50–59
        ([1,2,3], [1], nil, 1), ([4,5,6], [2,3], "ws-12", 2), ([7,8], [4,5], "ws-13", 3),
        ([9,10,11,12], [6,7], nil, 4), ([13], [], nil, nil), ([13], [], nil, nil),
        ([14,15], [8,9], nil, nil), ([16,17], [], nil, 5), ([18], [10], nil, 6), ([19,20], [11], "ext-tr06", nil),
        // Unit 6 and Review 4–6, pages 60–71
        ([1,2,3], [1], "ws-14", 1), ([4,5,6], [2,3], nil, 2), ([7,8,9], [4], nil, 3),
        ([10,11,12,13], [5], "ws-15", 4), ([14], [], nil, nil), ([14], [6], nil, nil),
        ([15,16], [7,8], nil, nil), ([17,18,19], [], nil, 5), ([20], [9], nil, 6), ([21], [10], "ext-tr07", nil),
        ([22,23], [11], nil, nil), ([24], [], "rev-tr08", nil),
        // Unit 7, pages 72–81
        ([1,2,3], [1], nil, 1), ([4,5,6], [2,3], "ws-16", 2), ([7,8], [4,5], nil, 3),
        ([9,10,11,12], [6,7], "ws-17", 4), ([13], [8], nil, nil), ([13], [], nil, nil),
        ([14,15,16], [9,10], nil, nil), ([17], [], nil, 5), ([18], [11], nil, 6), ([19], [12], "ext-tr09", nil),
        // Unit 8, pages 82–91
        ([1,2,3], [], nil, 1), ([4,5,6], [1,2], "ws-18", 2), ([7,8], [3], nil, 3),
        ([9,10,11,12], [4], nil, 4), ([13], [], nil, nil), ([13], [5], nil, nil),
        ([14,15,16], [6,7,8,9], nil, nil), ([17,18], [], nil, 5), ([19], [10], nil, 6), ([20,21], [11], "ext-tr10", nil),
        // Unit 9 and Review 7–9, pages 92–103. PB 9.23 is the farm colouring activity.
        ([1,2,3], [], nil, 1), ([4,5,6], [1], "ws-19", 2), ([7,8,9], [2], nil, 3),
        ([10,11,12,13], [3,4], "ws-20", 4), ([14], [], nil, nil), ([14], [], nil, nil),
        ([15,16,17,18], [5,6,7], nil, nil), ([19,20], [], nil, 5), ([21], [8], nil, 6), ([22,23], [9], "ext-tr11", nil),
        ([24,25], [10], nil, nil), ([], [], "rev-tr12", nil)
    ]
    // TB4–27, AB and worksheet keys, Extension tests and home activities. Order is the
    // on-screen question order, including worked examples. Compare semantic answers.
    let keys: [String: String] = [
        "hello-draw": "bus boat bird book", "hello-sounds": "bus bird cat book boat", "hello-cats": "3 6 4 1 5 2", "hello-dots": "2 1 3 5 6 4",
        "u00-l03-c4": "3 2 5 1 6 4", "u00-l04-c4": "✓ ✗ ✓ ✓ ✗ ✗", "u00-l04-c5": "✗ ✓ ✓ ✗ ✗ ✓",
        "u00-l04-c6": "purple green red orange yellow blue", "ab8-match": "book cat boat bird",
        "u01-l01-c5": "purple orange yellow green", "ws-v1": "1 4 2 3", "u01-l02-c2": "6 4 5 5",
        "u01-l02-c3": "右上 右下 左下 左上", "u01-l02-c4": "✗ ✓ ✗ ✓ ✗", "ws-l1": "5 2 4 6 3",
        "u01-l03-c4": "左下 左上 右上 右下", "u01-l04-c2": "4 3 2 1", "u01-l04-c3": "4 6",
        "u01-l04-c4": "✗ ✗ ✓ ✓ ✗ ✗", "u01-l04-c5": "右 · sister 右 · dad 右 · mum 左 · brother",
        "ab11-frames": "左下 右下 左上 右上", "u01-l04-c6": "green red purple blue", "ws-l2": "✓ ✗ ✓ ✗ ✓ ✗",
        "u01-l05-c2": "✓ ✓ ✗ ✓", "u01-l06-c2": "bus crayon bird book cat boat",
        "u01-l06-c3": "red green purple yellow orange blue", "u01-l07-c3": "5 1 2 4 3 6",
        "tree-video": "grandpa mum", "tree-match": "上层 下层 中层 上层 下层 中层 下层 下层",
        "u01-l08-c3": "blue red blue red blue red", "u01-l09-c3": "Anna Jenny Matt Jim", "fish-check": "✗ ✓ ✓ ✗",
        "u01-l10-c1": "red bus yellow book crayons orange cat baby brother", "u01-l10-c2": "6 5 2",
        "u01-l10-c3": "blue green yellow purple orange red", "extension-find": "6 4 2 3 5 1",
        "extension-lines": "3 6 1 4 5 2", "u01-l10-c5": "e c f b a d", "home-balloons": "blue yellow red orange purple",
        "home-grow": "1 5 3 2 4",
        "school-colour": "orange purple yellow blue red", "school-pattern": "pencil book bag",
        "school-ws4": "blue orange red purple green", "school-guesses": "Matt Jim Matt Jim Matt Jim",
        "school-number": "右上 左上 左下 右下", "school-count": "4 5 3 2",
        "school-furniture": "5 1 4 3 2", "school-furniture-check": "✓ ✓ ✗ ✗ ✓",
        "school-path": "chairs classroom bookcase cupboard books board tables pencils",
        "school-ws5": "右上 左下 左上 右下 中间", "school-crayon": "4 3 1 2", "school-sue": "✗ ✓ ✓ ✗ ✗ ✓",
        "school-crayon-place": "右下 右上 左上 左下", "school-crayon-colour": "red orange blue green",
        "school-lines": "桌子上 椅子下 书包里 黑板下", "school-ws6": "左图 右图 左图",
        "school-ws6-colour": "blue red yellow", "school-hugo": "猫 窗边 老师的包上",
        "school-order": "4 2 3 5 1", "school-hugo-check": "✗ ✗ ✗ ✓ ✗ ✓", "school-happy": "✗ ✗ ✓",
        "school-books": "red blue green purple yellow", "school-sound": "✓ ✗ ✗ ✓ ✓ ✗ ✓ ✓",
        "school-sounds-ab": "3 1 4 2", "school-odd": "3 2 1 4", "school-video-colours": "原色 间色",
        "school-mix": "蓝和红 红和黄 蓝和黄", "school-paint": "orange green red",
        "school-circles": "原色 间色 原色 原色 间色 间色", "school-friend": "✗ ✗ ✗ ✓ ✗ ✓",
        "school-dialogue": "✗ ✓ ✓ ✗ ✓ ✗", "school-stickers": "黄椅子上 柜子里 桌子下 书架上 黑板上",
        "school-bus-boat": "黄色书包里 橙色铅笔下方的柜子里", "school-review": "orange purple yellow green blue red",
        "school-test-listen": "中 左 右 左 右 中", "school-test-ask": "chairs bags Yes No pencils Yes",
        "school-test-find": "1 2 6 4 5 3", "school-home-count": "3 5 6", "school-home-colour": "red yellow blue",
        "school-home-hidden": "chair cupboard"
    ]
    let allKeys = keys.merging(PowerUpCourseKeys.answers) { _, _ in preconditionFailure("duplicate Power Up answer key") }
    var checked = Set<String>()
    var checkedPairs = Set<String>(), checkedMulti = Set<String>(), boards = Set<String>()
    var demoPhrases = [String: String]()
    let availableNumbers = engine.manifest?.availableUnits.map(\.unitNumber) ?? []
    try expect(availableNumbers == Array(0...9), "unexpected course shelf: \(availableNumbers)")
    struct ExtendedUnitCheck {
        let number: Int
        let startPage: Int
        let lessons: Int
        let pbCount: Int
        let abCount: Int
        let fcStart: Int
        let extras: [String]
        let hbPages: [Int]
        let hasReview: Bool
    }
    let extendedSpecs: [Int: ExtendedUnitCheck] = [
        3: ExtendedUnitCheck(number: 3, startPage: 28, lessons: 12, pbCount: 23, abCount: 10, fcStart: 46, extras: ["ws-07", "ws-08", "ws-09", "ext-tr03", "rev-tr04"], hbPages: [6, 7], hasReview: true),
        4: ExtendedUnitCheck(number: 4, startPage: 40, lessons: 10, pbCount: 21, abCount: 14, fcStart: 56, extras: ["ws-10", "ws-11", "ext-tr05"], hbPages: [8, 9], hasReview: false),
        5: ExtendedUnitCheck(number: 5, startPage: 50, lessons: 10, pbCount: 20, abCount: 11, fcStart: 66, extras: ["ws-12", "ws-13", "ext-tr06"], hbPages: [10, 11], hasReview: false),
        6: ExtendedUnitCheck(number: 6, startPage: 60, lessons: 12, pbCount: 24, abCount: 11, fcStart: 76, extras: ["ws-14", "ws-15", "ext-tr07", "rev-tr08"], hbPages: [12, 13], hasReview: true),
        7: ExtendedUnitCheck(number: 7, startPage: 72, lessons: 10, pbCount: 19, abCount: 12, fcStart: 86, extras: ["ws-16", "ws-17", "ext-tr09"], hbPages: [14, 15], hasReview: false),
        8: ExtendedUnitCheck(number: 8, startPage: 82, lessons: 10, pbCount: 21, abCount: 11, fcStart: 96, extras: ["ws-18", "ext-tr10"], hbPages: [16, 17], hasReview: false),
        9: ExtendedUnitCheck(number: 9, startPage: 92, lessons: 12, pbCount: 25, abCount: 10, fcStart: 106, extras: ["ws-19", "ws-20", "ext-tr11", "rev-tr12"], hbPages: [18, 19], hasReview: true),
    ]
    let unitStarts = [4, 8, 18, 28, 40, 50, 60, 72, 82, 92]
    var totalQuestionsAll = 0, totalCardsAll = 0, totalSlicesAll = 0
    for (number, start) in unitStarts.enumerated() {
        guard engine.openUnit(number: number), let unit = engine.activeUnit else {
            throw PartnerError.message("Unable to load Power Up unit \(number)")
        }
        try expect(unit.validatesCurriculumAssets, "\(unit.id) invalid choices, pages or slices")
        let expectedLessonCount = extendedSpecs[number]?.lessons ?? (number == 0 ? 4 : 10)
        try expect(unit.lessons.count == expectedLessonCount, "\(unit.id) lesson count mismatch: \(unit.lessons.count) != \(expectedLessonCount)")
        var durations = [String: Double]()
        var cards = Set<String>(), questions = Set<String>(), pages = Set<String>(), prints = Set<String>()
        var unitRecordings = Set<String>()
        var videoCount = 0, slices = 0
        func media(_ file: String?, _ from: Double?, _ to: Double?) throws {
            guard let file else {
                try expect(from == nil && to == nil, "slice without a file")
                return
            }
            guard let url = unit.assetURL(for: file) else { throw PartnerError.message("Missing \(file)") }
            if durations[file] == nil { durations[file] = try AVAudioPlayer(contentsOf: url).duration }
            guard let duration = durations[file], duration > 0 else { throw PartnerError.message("Unreadable \(file)") }
            if let from, let to {
                try expect(from >= 0 && from < to && to <= duration, "\(file) slice \(from)...\(to) exceeds \(duration)")
                slices += 1
            } else {
                try expect(from == nil && to == nil, "incomplete cut \(file)")
            }
        }
        for (index, lesson) in unit.lessons.enumerated() {
            engine.selectLesson(index)
            let page = start + index
            try expect(lesson.pbPage == page && lesson.abPage == page, "printed page mismatch: \(lesson.id)")
            var recordings = Set<String>(), visible = Set<String>()
            var videos: [String] = []
            for (step, card) in lesson.cards.enumerated() {
                engine.selectCard(step)
                try expect(engine.activeCard?.id == card.id && cards.insert(card.id).inserted, "duplicate or unreachable \(card.id)")
                switch card.type {
                case "videoPlayer":
                    guard let file = card.videoFile, let url = unit.assetURL(for: file),
                          let subtitle = card.vttFile, let vtt = unit.assetURL(for: subtitle) else {
                        throw PartnerError.message("Missing video or subtitle \(card.id)")
                    }
                    let raw = try String(contentsOf: vtt, encoding: .utf8)
                    try expect(url.deletingPathExtension() == vtt.deletingPathExtension() &&
                               !engine.subtitleCues.isEmpty && engine.subtitleCues.count == raw.components(separatedBy: "-->").count - 1,
                               "video or subtitle mismatch \(card.id)")
                    videos.append(file)
                    if let alt = card.altAudioFile { recordings.insert(alt) }
                case "pageExplore":
                    try expect(card.pageImages?.count == 1 && !(card.hotspots ?? []).isEmpty, "check hotspots on \(card.id)")
                    visible.formUnion(card.pageImages ?? [])
                    for track in card.audioTracks ?? [] {
                        try media(track.file, track.audioStart, track.audioEnd)
                        if track.audioStart == nil || track.file == String(format: "audio/pb-%d.01.mp3", number) {
                            recordings.insert(track.file)
                        }
                    }
                    for h in card.hotspots ?? [] {
                        try media(h.audio, h.audioStart, h.audioEnd)
                        if let file = h.audio, let from = h.audioStart, let to = h.audioEnd {
                            let key = "\(file)@\(from)-\(to)"
                            let phrase = h.effectiveSpokenEn.lowercased().filter(\.isLetter)
                            try expect(demoPhrases[key] == nil || demoPhrases[key] == phrase, "different prompts share a clip: \(h.id)")
                            demoPhrases[key] = phrase
                            let scene = card.audioTracks?.contains { $0.file == file && $0.audioStart == from && $0.audioEnd == to }
                            try expect(scene != true || to - from < 5, "whole scene used as phrase: \(h.id)")
                        }
                    }
                    if number >= 3 && lesson.order == 9 {
                        let scenes = (card.audioTracks ?? []).filter { $0.audioStart != nil }
                        try expect(scenes.count == 6, "\(card.id) missing cartoon dialogue")
                    }
                case "rolePlayMission":
                    if let choices = card.wordChoices {
                        try expect(card.hasPaperActivity && Set(choices).count >= 6, "missing word board: \(card.id)")
                        boards.insert(card.id)
                    }
                    try expect(!card.lilyGuideZh.contains("打印") && !card.lilyGuideZh.contains("剪下"), "paper step in class: \(card.id)")
                    visible.formUnion(card.previewImages ?? [])
                    if card.hasPaperActivity, let page = card.referenceImage { visible.insert(page) }
                    try expect(engine.currentSubItemCount > 0, "no on-screen activity: \(card.id)")
                    for i in 0..<engine.currentSubItemCount {
                        engine.selectSubItem(i)
                        try expect(engine.activeSubItemIndex == i, "unreachable oral exercise \(card.id)")
                    }
                    if let file = card.missionAudio { recordings.insert(file) }
                case "officialActivity":
                    if card.id == "hello-draw" {
                        try expect(card.usesSpokenChoices && card.hasPaperActivity, "missing listen-and-say game")
                        for (i, item) in (card.items ?? []).enumerated() {
                            let answer = item.options[item.correctIndex]
                            try expect(item.id == "hello-draw-p\(i)" && item.promptEn == "A cat and a \(answer)." &&
                                       item.optionImages?[item.correctIndex] == "cards/cat-scene-\(i + 1).jpg", "cat picture mismatch")
                            visible.formUnion(item.optionImages ?? [])
                        }
                    }
                    if let image = card.referenceImage { visible.insert(image) }
                    if let file = card.activityAudio { recordings.insert(file) }
                    if let file2 = card.activityAudio2 { recordings.insert(file2) }
                    if card.activityMode == "matchPairs" {
                        try expect((card.pairs ?? []).allSatisfy { !$0.rightEn.contains(" · ") }, "matchPairs right column prefix spoiler on \(card.id)")
                    }
                    if let pairs = card.pairs, card.activityMode == "matchPairs" {
                        let values = pairs.map { "\($0.leftEn)=\($0.rightEn)" }
                        try expect(values == PowerUpCourseKeys.pairs[card.id], "pair key for \(card.id)")
                        for pair in pairs {
                            if let image = pair.rightImage { visible.insert(image) }
                            if let image = pair.leftImage { visible.insert(image) }
                        }
                        checkedPairs.insert(card.id)
                    }
                    if card.activityMode == "multiPick" {
                        let targets = Set(card.multiPickTargetIDs ?? [])
                        try expect(targets == PowerUpCourseKeys.multi[card.id] &&
                                   targets.isSubset(of: (card.items ?? []).map(\.id)), "multi key for \(card.id)")
                        checkedMulti.insert(card.id)
                    }
                    if card.usesSteppedActivityItems {
                        var answers: [String] = []
                        for (i, item) in (card.items ?? []).enumerated() {
                            engine.selectSubItem(i)
                            try expect(questions.insert(item.id).inserted && engine.activeActivityItem == item, "question \(item.id)")
                            try expect((card.activityAudio == nil) == (item.audioStart == nil), "missing cut \(item.id)")
                            try media(card.activityAudio, item.audioStart, item.audioEnd)
                            if card.activityAudio != nil {
                                let played = audio.playedCalls.count
                                engine.toggleActiveActivityItemAudio()
                                try expect(audio.playedCalls.count == played + 1 && audio.playedCalls.last?.start == item.audioStart &&
                                           audio.playedCalls.last?.end == item.audioEnd, "wrong playback \(item.id)")
                            }
                            answers.append(item.options[item.correctIndex])
                            try expect(engine.answerActivityItem(item, choiceIndex: item.correctIndex), "cannot answer \(item.id)")
                            if card.id == "hello-cats" || card.id == "hello-dots" {
                                let plural = card.id == "hello-cats" ? "cats" : "dots"
                                let words = unit.vocabulary.filter { $0.group == "numbers" }.sorted { $0.number < $1.number }
                                let count = Int(item.options[item.correctIndex]) ?? 0
                                try expect((1...6).contains(count) && words.count == 6 && unit.assetURL(for: item.image) != nil,
                                           "invalid quantity or missing illustration \(item.id)")
                                let noun = count == 1 ? String(plural.dropLast()) : plural
                                engine.toggleActiveActivityItemAudio()
                                try expect(speaker.spokenCalls.last?.text == "How many \(plural)? \(words[count - 1].word.capitalized) \(noun).",
                                           "incorrect spoken count for \(item.id)")
                            }
                            try expect(!item.feedbackZh.contains("大满贯") && !item.feedbackZh.contains("4 幅答对了"),
                                       "premature all-correct feedback on \(item.id): \(item.feedbackZh)")
                        }
                        let fields = number <= 2 ? " " : "|"
                        try expect(answers.joined(separator: fields) == allKeys[card.id], "check answer key for \(card.id)")
                        checked.insert(card.id)
                    }
                case "readAloud", "wordSpell", "sentenceBuild":
                    for r in card.readItems ?? [] { try media(r.audio, r.audioStart, r.audioEnd) }
                    for r in card.spellItems ?? [] {
                        try media(r.audio, r.audioStart, r.audioEnd)
                        if let image = r.image { visible.insert(image) }
                    }
                    for r in card.sentenceItems ?? [] { try media(r.audio, r.audioStart, r.audioEnd) }
                    if number >= 2 {
                        for (i, item) in (card.spellItems ?? []).enumerated() {
                            engine.selectSubItem(i)
                            for ch in item.word.lowercased() { try expect(engine.handleSpellKey(ch), "cannot spell \(item.word) on \(card.id)") }
                            try expect(engine.isWordSpelled(item.id), "missing spelling credit: \(item.id)")
                        }
                        for (i, item) in (card.sentenceItems ?? []).enumerated() {
                            engine.selectSubItem(i)
                            engine.sentenceTypedInput = item.sentenceEn
                            try expect(engine.checkTypedSentence(), "cannot type \(item.sentenceEn) on \(card.id)")
                        }
                    }
                default: throw PartnerError.message("Unsupported step \(card.id)")
                }
                if let path = card.printablePdf {
                    try expect(engine.printableURL != nil, "no print source for \(card.id)")
                    prints.insert(path)
                }
            }
            let expectedPages = ["pb", "ab"].map { String(format: "pages/%@-%02d.jpg", $0, page) }
            try expect(visible.isSuperset(of: expectedPages), "\(lesson.id) missing page \(Set(expectedPages).subtracting(visible))")
            for file in recordings { try media(file, nil, nil) }
            unitRecordings.formUnion(recordings)
            let source = syllabus[page - 4]
            let required = source.pb.map { String(format: "audio/pb-%d.%02d.mp3", number, $0) }
                + source.ab.map { String(format: "audio/ab-%d.%02d.mp3", number, $0) }
                + [source.extra].compactMap { $0.map { "audio/\($0).mp3" } }
            try expect(recordings == Set(required), "\(lesson.id) recording mismatch \(recordings.symmetricDifference(required))")
            let expectedVideos = source.video.map { ["videos/u\(number)-0\($0)-"] } ?? []
            try expect(videos.count == expectedVideos.count && zip(videos, expectedVideos).allSatisfy { $0.hasPrefix($1) },
                       "wrong animation on \(lesson.id)")
            videoCount += videos.count
            pages.formUnion(visible)
        }
        for image in pages {
            try expect(unit.assetURL(for: image).flatMap { NSImage(contentsOf: $0) } != nil, "unreadable \(image)")
        }
        if number == 1 {
            let steps = unit.lessons.flatMap(\.cards)
            let panels = steps.flatMap { $0.audioTracks ?? [] }.filter { $0.id.hasPrefix("home-time-") }
            try expect(panels.count == 8 && panels.allSatisfy { $0.audioStart != nil && $0.audioEnd != nil }, "missing story cut")
            try expect(steps.first { $0.id == "u01-l10-c4" }?.spellItems?.map(\.word) == ["cat", "woman", "boy", "man", "girl", "family"], "Extension writing")
            let extras = ["vocab-1", "vocab-2", "language-1", "language-2", "ext-01", "ext-02", "hb-02", "hb-03", "craft-01", "poster-1", "poster-2"]
            try expect(pages.isSuperset(of: extras.map { "pages/\($0).jpg" }), "missing supplement")
            for cid in ["extension-lines", "u01-l10-c5", "home-balloons", "home-grow"] {
                try expect(steps.first(where: { $0.id == cid })?.printablePdf != nil, "missing printablePdf on \(cid)")
            }
        }
        if number == 2 {
            try checkSchoolMaterials(unit, pages: pages, prints: prints)
        } else if let ext = extendedSpecs[number] {
            let expectedAudio = Set((1...ext.pbCount).map { String(format: "audio/pb-%d.%02d.mp3", number, $0) })
                .union((1...ext.abCount).map { String(format: "audio/ab-%d.%02d.mp3", number, $0) })
                .union(ext.extras.map { "audio/\($0).mp3" })
            try expect(unitRecordings == expectedAudio, "\(unit.id) audio mismatch \(unitRecordings.symmetricDifference(expectedAudio))")
            try expect(videoCount == 6, "\(unit.id) expected 6 videos, got \(videoCount)")
            try expect(unit.vocabulary.count == 10, "\(unit.id) expected 10 vocabulary flashcards")
            for (i, term) in unit.vocabulary.enumerated() {
                let path = String(format: "cards/fc-%02d.jpg", ext.fcStart + i)
                try expect(term.image == path && unit.assetURL(for: path).flatMap { NSImage(contentsOf: $0) } != nil,
                           "\(unit.id) bad flashcard \(path)")
            }
            var reqSupp = ["vocab-1", "vocab-2", "language-1", "language-2", String(format: "craft-%02d", number), "poster", "ext-01", "ext-02"]
                + ext.hbPages.map { String(format: "hb-%02d", $0) }
            if ext.hasReview { reqSupp += ["rev-01", "rev-02"] }
            try expect(pages.isSuperset(of: reqSupp.map { "pages/\($0).jpg" }), "\(unit.id) missing supplement pages")
            try expect(prints.isSuperset(of: reqSupp.map { "docs/\($0).pdf" }), "\(unit.id) missing supplement printables")
            let steps = unit.lessons.flatMap(\.cards)
            let pictures: [String: [Int]] = [
                "u06-l12-ab-spell": [60, 69, 57, 63, 70, 64],
                "u06-l10-ext2-spell": [22, 76, 76, 77, 78, 79, 80],
                "u08-l10-ab-write": [104, 83, 77], "u09-l10-ext-write": [107, 108, 110, 36, 106, 109]
            ]
            for (id, ids) in pictures where id.hasPrefix(String(format: "u%02d-", number)) {
                let writing = steps.first { $0.id == id }
                try expect(writing?.spellItems?.compactMap(\.image) == ids.map { "cards/fc-\($0).jpg" } &&
                           writing?.printablePdf != nil, "missing writing picture or page: \(id)")
            }
            for id in ["u04-l10-c6", "u06-l10-ext1-write", "u09-l10-c7"] where id.hasPrefix(String(format: "u%02d-", number)) {
                try expect(steps.first { $0.id == id }?.sentenceItems?.count == 6, "missing sentence on \(id)")
            }
            try expect(steps.filter { $0.activityMode == "selfEval" }.count >= 3, "\(unit.id) missing self-evaluations")
        } else {
            try expect(prints.count == (number == 0 ? 1 : 11), "missing print task")
        }
        totalCardsAll += cards.count
        totalQuestionsAll += questions.count
        totalSlicesAll += slices
        print("\(unit.id): \(unit.lessons.count) lessons, \(cards.count) steps, \(questions.count) choices, \(durations.count) audio, \(slices) clip references, \(videoCount) videos with VTT, \(prints.count) print files")
    }
    try expect(checked == Set(allKeys.keys), "missing exercise: \(Set(allKeys.keys).subtracting(checked))")
    try expect(checkedPairs == Set(PowerUpCourseKeys.pairs.keys) && checkedMulti == Set(PowerUpCourseKeys.multi.keys), "missing matching or selection activity")
    try expect(boards == ["u03-l12-c3", "u06-l12-ab-game", "u09-l07-c5", "u09-l12-c3"], "missing on-screen word activity")
    print("Power Up ALL 10 UNITS: \(totalCardsAll) steps, \(totalQuestionsAll) choices, \(totalSlicesAll) clip references, \(checked.count) answer groups, \(checkedPairs.count) matching sets and \(checkedMulti.count) multi-select sets verified.")
}

// PUC-019–021. A full lesson can still work with a missing printout, word or story panel.
private func checkSchoolMaterials(_ unit: PowerUpUnit, pages: Set<String>, prints: Set<String>) throws {
    let cards = unit.lessons.flatMap(\.cards)
    let words = ["bag", "classroom", "pencil", "playground", "teacher", "board", "bookcase", "chair", "cupboard", "table"]
    let spoken = cards.flatMap { $0.readItems ?? [] }.filter(\.isWord)
    let spelled = cards.flatMap { $0.spellItems ?? [] }
    try expect(unit.vocabulary.map(\.word) == words && spoken.map(\.sentenceEn) == words && spelled.map(\.word) == words,
               "school vocabulary, reading and spelling disagree")
    for (i, term) in unit.vocabulary.enumerated() {
        let path = "cards/fc-\(36 + i).jpg"
        try expect(term.image == path && spoken[i].image == path && spelled[i].image == path &&
                   unit.assetURL(for: path).flatMap { NSImage(contentsOf: $0) } != nil, "wrong flashcard for \(term.word)")
    }
    for (p, count, track) in [(22, 4, "pb-2.13"), (23, 4, "pb-2.13"), (26, 6, "pb-2.19")] {
        let card = cards.first { $0.pageImages == ["pages/pb-\(p).jpg"] }
        let parts = (card?.audioTracks ?? []).filter { $0.file == "audio/\(track).mp3" && $0.audioStart != nil }
        try expect(card?.hotspots?.count == count && parts.count == count &&
                   zip(parts, parts.dropFirst()).allSatisfy { $0.audioEnd! <= $1.audioStart! }, "check story panels on \(p)")
    }
    let extra = ["vocab-1", "vocab-2", "language-1", "language-2", "craft-02", "hb-04", "hb-05", "poster", "ext-01", "ext-02"]
    let paper = extra + ["ab-18", "ab-20", "ab-21", "ab-23", "ab-25", "ab-27"]
    try expect(pages.isSuperset(of: extra.map { "pages/\($0).jpg" }) && prints == Set(paper.map { "docs/\($0).pdf" }),
               "school supplement missing")
    try expect(cards.first { $0.id == "school-sound" }?.activityAudio == "audio/pb-2.15.mp3" &&
               cards.first { $0.id == "school-check-b" }?.missionAudio == "audio/pb-2.16.mp3", "phonics key played during the question")
    let writeCard = cards.first { $0.id == "school-test-write" }
    let written = writeCard?.sentenceItems?.map(\.sentenceEn)
    try expect(written == ["The pencil is in the bag.", "The bag is on the chair.", "The crayon is on the table.",
                           "The boat is in the cupboard.", "The books are on the bookcase.", "The pencil is under the book."],
               "check Extension 2 picture order and writing")
    try expect((writeCard?.sentenceItems ?? []).allSatisfy { $0.image == "pages/ext-02.jpg" } && writeCard?.printablePdf == "docs/ext-02.pdf",
               "Extension 2 writing missing reference page or printable PDF")
    try expect(cards.filter { $0.activityMode == "selfEval" }.count == 3, "missing school self-evaluation")
}
