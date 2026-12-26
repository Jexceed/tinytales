import Foundation

@MainActor private final class PhoneFakeEnglishSpeaker: PowerUpEnglishSpeaking {
    private(set) var isSpeaking = false
    var stopCount = 0
    func speak(_ text: String, slow: Bool, onFinish: @escaping @MainActor () -> Void) { isSpeaking = true }
    func stop() { stopCount += 1; isSpeaking = false }
}

@MainActor private final class PhoneFakeCourseAudio: PowerUpAudioPlaying {
    private(set) var isPlaying = false
    private(set) var currentFile: String?
    var stopCount = 0

    func play(url: URL, fileID: String, start: Double?, end: Double?, rate: Float, onFinish: @escaping @MainActor (Bool) -> Void) {
        isPlaying = true
        currentFile = fileID
    }

    func playData(_ data: Data, onFinish: @escaping @MainActor (Bool) -> Void) {
        isPlaying = true
        currentFile = "__recording_replay__"
    }

    func stop() {
        stopCount += 1
        isPlaying = false
        currentFile = nil
    }
}

private func makePhonePowerUpFixture(at root: URL) throws {
    let courseDir = root.appendingPathComponent("powerup-0", isDirectory: true)
    let unitDir = courseDir.appendingPathComponent("unit-01", isDirectory: true)
    let fm = FileManager.default
    try fm.createDirectory(at: unitDir.appendingPathComponent("audio", isDirectory: true), withIntermediateDirectories: true)
    try Data("ID3fake".utf8).write(to: unitDir.appendingPathComponent("audio/pb-1.01.mp3"))

    let unit = PowerUpUnit(
        id: "unit-01", courseID: "powerup-0", unitNumber: 1,
        title: "Friends and family", titleZh: "朋友和家人",
        literacyStage: "listening_speaking_only",
        outcomesZh: ["认识家人和朋友"],
        keyPatterns: ["What's your name?", "How old are you?"],
        phonicsFocus: "b, c, m", crossCurricularTopic: "Family trees",
        vocabulary: [PowerUpFlashcard(id: "fc-26", number: 26, group: "vocab1", word: "boy", zh: "男孩", image: "cards/fc-26.jpg", audio: "audio/pb-1.01.mp3", audioStart: nil, audioEnd: nil)],
        lessons: [
            PowerUpLesson(
                id: "u01-l01", order: 1, kind: "vocabulary1", badge: "Vocabulary 1",
                title: "Friends and family", titleZh: "认识新朋友", pbPage: 8, abPage: 8,
                outcomeZh: "听懂5词", lilyOpeningZh: "欢迎！",
                cards: [
                    PowerUpCard(
                        id: "u01-l01-c1", type: "pageExplore", titleEn: "Cafe scene", titleZh: "咖啡船探索",
                        lilyGuideZh: "找一找小海鸥",
                        audioTracks: [PowerUpAudioTrack(id: "pb-1.01", titleEn: "1.01", titleZh: "对话", file: "audio/pb-1.01.mp3", scriptEn: "Look, Jenny, a family in the café!")]
                    ),
                    PowerUpCard(
                        id: "u01-l01-c2", type: "flashcardSpeak", titleEn: "Say words", titleZh: "闪卡跟读",
                        lilyGuideZh: "跟着读", cardIDs: ["fc-26"]
                    ),
                    PowerUpCard(
                        id: "choose", type: "officialActivity", titleEn: "Listen", titleZh: "听句选图",
                        lilyGuideZh: "听句子。", activityMode: "listenAndSay",
                        items: ["A red kite.", "A blue kite."].enumerated().map { n, text in
                            PowerUpActivityItem(id: "kite-\(n)", promptEn: text, promptZh: "选图", image: nil,
                                options: ["red", "blue", "green", "yellow"], optionImages: ["r.jpg", "b.jpg", "g.jpg", "y.jpg"],
                                correctIndex: n, feedbackZh: "对了")
                        }
                    ),
                    PowerUpCard(
                        id: "read", type: "readAloud", titleEn: "Read", titleZh: "词句朗读", lilyGuideZh: "读一读。",
                        readItems: [
                            PowerUpReadItem(id: "word", kind: "word", sentenceEn: "kite", meaningZh: "风筝", image: nil, audio: nil),
                            PowerUpReadItem(id: "clip", sentenceEn: "A red kite.", meaningZh: "红风筝", image: nil,
                                            audio: "audio/pb-1.01.mp3", audioStart: 1, audioEnd: 2)
                        ]
                    ),
                    PowerUpCard(
                        id: "hello-cats", type: "officialActivity", titleEn: "Count", titleZh: "数猫",
                        lilyGuideZh: "数一数。", activityMode: "pictureMatch",
                        items: [PowerUpActivityItem(id: "cats", promptEn: "How many cats?", promptZh: "几只猫？",
                            image: "cards/cat.jpg", options: ["1", "2"], optionImages: nil, correctIndex: 0, feedbackZh: "数对了！")]
                    ),
                    PowerUpCard(
                        id: "listen", type: "officialActivity", titleEn: "Listen", titleZh: "听数字", lilyGuideZh: "听一听。",
                        activityMode: "chooseNumber", activityAudio: "audio/pb-1.01.mp3",
                        items: [PowerUpActivityItem(id: "age", promptEn: "Age?", promptZh: "几岁？", image: nil,
                            options: ["1", "2"], correctIndex: 0, feedbackZh: "对了", audioStart: 0, audioEnd: 2)]
                    ),
                    PowerUpCard(
                        id: "talk", type: "rolePlayMission", titleEn: "Talk", titleZh: "口语", lilyGuideZh: "读一读。",
                        speakingPromptsEn: ["Hi!", "Bye!"]
                    ),
                    PowerUpCard(
                        id: "answer", type: "rolePlayMission", titleEn: "Answer", titleZh: "回答", lilyGuideZh: "听问题。",
                        replyTurns: [.init(questionEn: "How old are you?", sampleEn: "I'm six.", audioStart: 0.5, audioEnd: 2)],
                        missionAudio: "audio/pb-1.01.mp3"
                    ),
                    PowerUpCard(
                        id: "oral", type: "studyPage", titleEn: "Speak", titleZh: "口语", lilyGuideZh: "看图。",
                        pageImages: ["pages/review-1.jpg"], printablePdf: "docs/review.pdf",
                        studyParts: [.init(id: "compare", top: 0, bottom: 100, actionZh: "比较两幅图。",
                                           trackIDs: [], autoplay: false,
                                           questionsEn: ["Where are the children?", "How many can you see?"])]
                    )
                ]
            )
        ],
        homeBookletPages: [], craftPdf: nil, craftPreviewImage: nil
    )
    let manifest = PowerUpCourseManifest(
        courseID: "powerup-0", title: "Power Up 0 · Start Smart", titleZh: "剑桥启蒙英语", edition: "Second Edition (2025)",
        units: [
            PowerUpUnitSummary(id: "unit-01", unitNumber: 1, title: "Friends and family", titleZh: "朋友和家人", subtitleZh: "示范", literacyStage: "listening_speaking_only", coverImage: nil, folder: "unit-01", available: true, lessonCount: 1, videoCount: 0, vocabPreview: ["boy"])
        ]
    )
    try JSONEncoder().encode(unit).write(to: unitDir.appendingPathComponent("unit.json"))
    try JSONEncoder().encode(manifest).write(to: courseDir.appendingPathComponent("course.json"))
}

@MainActor func powerUpCoursePhoneTestCases() -> [(String, @MainActor () async throws -> Void)] {
    func lastResponseInstructions(_ wire: TestWire) -> String {
        (wire.sent.last { $0["type"] as? String == "response.create" }?["response"] as? [String: Any])?["instructions"] as? String ?? ""
    }

    return [
        ("PUC-009 phone session carries active Power Up unit context and clears it cleanly after closing the course", {
            let store = try phoneFixture()
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-phone-puc009-\(UUID().uuidString)", isDirectory: true)
            try makePhonePowerUpFixture(at: root)
            defer { try? FileManager.default.removeItem(at: root); try? FileManager.default.removeItem(at: store.url.deletingLastPathComponent()) }

            let wire = TestWire()
            let courseAudio = PhoneFakeCourseAudio()
            let app = AppModel(
                store: store, keyProvider: { "fixture-key" },
                callFactory: { store, _, voice, session in
                    RealtimeCall(store: store, wire: wire, audio: SilentCallAudio(), permission: { true }, voice: voice, session: session, inputCommitDelay: 0)
                },
                replySpeaker: { _ in }, booksDirectory: root, coursesDirectory: root, courseAudio: courseAudio, courseEnglishSpeaker: PhoneFakeEnglishSpeaker()
            )
            defer { app.cancel() }

            app.courseEngine.quietMode = true
            try require(app.courseEngine.openUnit(number: 1), "unit 1 did not open")
            app.toggleCall(); await settle()

            wire.emit(["type": "session.created"]); await settle()
            try await waitFor({ wire.sent.contains { $0["type"] as? String == "session.update" } }, seconds: 2)
            let sessionUpdate = wire.sent.first { $0["type"] as? String == "session.update" }?["session"] as? [String: Any] ?? [:]
            let initialInstr = sessionUpdate["instructions"] as? String ?? ""
            try require(initialInstr.contains("Friends and family") && initialInstr.contains("What's your name?"), "phone session missed Power Up course context")

            wire.emit(["type": "session.updated"]); await settle()
            wire.emit(["type": "response.created", "response": ["id": "g0"]]); await settle()
            wire.emit(["type": "response.done", "response": ["id": "g0", "status": "completed", "output": [["type": "message", "id": "m0", "content": [["text": "我在呢！"]]]]]]); await settle()

            // Close course mid-call -> next turn must override initial session prompt and omit old Unit 1 context!
            app.courseEngine.exitCourseSpace()
            let before = wire.sent.filter { $0["type"] as? String == "response.create" }.count
            try await app.phone?.sendText("讲一个小兔子的故事")
            try await waitFor({ wire.sent.filter { $0["type"] as? String == "response.create" }.count > before }, seconds: 2)
            let afterExitInstr = lastResponseInstructions(wire)
            try require(!afterExitInstr.contains("Friends and family"), "closed Power Up context persisted into later phone turn")
        }),

        ("PUC-010 dialing and live call speech immediately pause Power Up course audio and block local replay during call", {
            @MainActor final class InstantRec: EnglishReadAloudRecognizing {
                func recognizeEnglish(wavData: Data, contextualWords: [String]) async -> String? { "boy" }
            }
            let store = try phoneFixture()
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-phone-puc010-\(UUID().uuidString)", isDirectory: true)
            try makePhonePowerUpFixture(at: root)
            defer { try? FileManager.default.removeItem(at: root); try? FileManager.default.removeItem(at: store.url.deletingLastPathComponent()) }

            let wire = TestWire()
            let courseAudio = PhoneFakeCourseAudio()
            let enSpeaker = PhoneFakeEnglishSpeaker()
            let app = AppModel(
                store: store, keyProvider: { "fixture-key" },
                callFactory: { store, _, voice, session in
                    RealtimeCall(store: store, wire: wire, audio: SilentCallAudio(), permission: { true }, voice: voice, session: session, inputCommitDelay: 0)
                },
                replySpeaker: { _ in }, booksDirectory: root, englishRecognizer: InstantRec(), coursesDirectory: root, courseAudio: courseAudio, courseEnglishSpeaker: enSpeaker
            )
            defer { app.cancel() }

            app.courseEngine.quietMode = true
            try require(app.courseEngine.openUnit(number: 1), "unit 1 did not open")

            // 1. Course audio is playing -> dialing pauses it immediately
            app.courseEngine.toggleAudio(relativePath: "audio/pb-1.01.mp3")
            try require(courseAudio.isPlaying && app.courseEngine.playingAudioID == "audio/pb-1.01.mp3", "course audio did not start")
            app.toggleCall(); await settle()
            try require(app.inCall && !courseAudio.isPlaying && app.courseEngine.playingAudioID == nil, "dialing did not stop course audio")

            // 2. During call, course audio, English TTS, and local recording replay are blocked to avoid echo/overlap
            app.courseEngine.toggleAudio(relativePath: "audio/pb-1.01.mp3")
            app.courseEngine.playExactEnglish(text: "Jim", audioFile: nil, start: nil, end: nil, playbackID: "read:jim")
            try require(!courseAudio.isPlaying && !enSpeaker.isSpeaking, "course audio or English TTS restarted during active call")

            // Hang up -> local recording + replay works again -> dialing stops replay cleanly
            app.toggleCall(); await settle()
            try require(!app.inCall, "call did not hang up")
            app.courseEngine.selectCard(1)
            app.courseEngine.startLocalRecording = { $0(RealtimeNarrator.wave(Data(repeating: 3, count: 2048))) }
            app.courseEngine.toggleSpeakingRecording(expectedText: "boy", trackingID: "fc-26")
            try await waitFor({ app.courseEngine.recordedAudioData != nil }, seconds: 2)
            app.courseEngine.toggleMyRecordingReplay()
            try require(app.courseEngine.playingMyRecording && courseAudio.isPlaying, "local recording replay did not start after call ended")

            app.toggleCall(); await settle()
            try require(!app.courseEngine.playingMyRecording && !courseAudio.isPlaying, "re-dialing did not interrupt recording replay")
            app.courseEngine.toggleMyRecordingReplay()
            try require(!app.courseEngine.playingMyRecording && !courseAudio.isPlaying, "recording replay restarted during active call")

            // PUC-035. Neither entering nor switching questions may talk over the call.
            app.courseEngine.quietMode = false
            app.courseEngine.selectCard(2)
            app.courseEngine.nextSubItem()
            try require(!enSpeaker.isSpeaking, "question played during call")
            app.toggleCall(); await settle()
            try require(!app.inCall && !enSpeaker.isSpeaking, "hangup replayed a suppressed question")
            app.courseEngine.previousSubItem()
            try require(enSpeaker.isSpeaking, "question did not play on the next navigation")
            app.toggleCall(); await settle()
            try require(app.inCall && !enSpeaker.isSpeaking, "dialing did not stop the automatic question")

            // PUC-036 covers both local speech and an original audio clip.
            app.courseEngine.selectCard(3)
            try require(!enSpeaker.isSpeaking, "word autoplay interrupted the call")
            app.courseEngine.nextSubItem()
            try require(!courseAudio.isPlaying, "sentence autoplay interrupted the call")
            app.toggleCall(); await settle()
            try require(!app.inCall && !courseAudio.isPlaying, "hangup replayed the sentence")
            app.courseEngine.previousSubItem()
            app.courseEngine.nextSubItem()
            try require(courseAudio.isPlaying, "sentence did not play after navigation")
            app.toggleCall(); await settle()
            try require(app.inCall && !courseAudio.isPlaying, "dialing did not stop the sentence clip")

            // PUC-037. Saving an answer during a call should never queue its spoken feedback.
            let engine = app.courseEngine
            engine.selectCard(4)
            try require(engine.answerActivityItem(engine.activeActivityItem!, choiceIndex: 0), "answer during call rejected")
            engine.toggleActiveActivityItemAudio()
            try require(!enSpeaker.isSpeaking && !engine.lilySpeaking, "answer or praise interrupted the call")
            app.toggleCall(); await settle()
            try require(!app.inCall && !enSpeaker.isSpeaking, "hangup replayed the suppressed answer")
            engine.toggleActiveActivityItemAudio()
            try require(enSpeaker.isSpeaking, "answer replay after hangup failed")
            app.toggleCall(); await settle()
            try require(app.inCall && !enSpeaker.isSpeaking, "dialing did not interrupt the answer")

            engine.selectCard(5)
            try require(!courseAudio.isPlaying && !engine.lilySpeaking, "listening question interrupted call")
            engine.selectCard(6)
            engine.nextSubItem()
            try require(!enSpeaker.isSpeaking && !engine.lilySpeaking, "oral prompt interrupted call")
            app.toggleCall(); await settle()
            try require(!app.inCall && !enSpeaker.isSpeaking && !courseAudio.isPlaying, "hangup queued a prompt")
            engine.selectCard(5)
            try require(courseAudio.currentFile == "item:age", "missing question after navigation")
            app.toggleCall(); await settle()
            try require(app.inCall && !courseAudio.isPlaying, "call did not interrupt question")

            // PUC-044 / PUC-045. A question, sample or pending personal reply must not cross a call.
            engine.selectCard(7)
            engine.toggleReplyAudio(sample: true)
            try require(!courseAudio.isPlaying && !enSpeaker.isSpeaking, "reply example played during call")
            app.toggleCall(); await settle()
            try require(!courseAudio.isPlaying && !enSpeaker.isSpeaking, "delayed question after hangup")
            engine.toggleReplyAudio()
            try require(courseAudio.currentFile == "question:answer-reply-0", "reply did not play its question")
            var finish: ((Data) -> Void)?
            engine.startLocalRecording = { finish = $0 }
            let turn = engine.activeMissionPrompt!
            engine.toggleSpeakingRecording(expectedText: turn.text, trackingID: turn.id)
            await settle()
            try require(finish != nil && engine.recording && !courseAudio.isPlaying, "missing response capture")
            app.toggleCall(); await settle()
            finish?(RealtimeNarrator.wave(Data(repeating: 1, count: 2048)))
            await settle()
            try require(app.inCall && !engine.recording && engine.recordedAudioData == nil &&
                        !engine.isSpokenCompleted(turn.id), "stale reply was kept after dialing")

            // PUC-070. On-demand teacher questions share the same media boundary.
            engine.selectCard(8)
            engine.toggleStudyQuestion(0)
            try require(engine.activeCard?.id == "oral" && !enSpeaker.isSpeaking, "exam prompt interrupted the call")
            app.toggleCall(); await settle()
            try require(!enSpeaker.isSpeaking, "queued teacher question after hangup")
            engine.toggleStudyQuestion(1)
            try require(enSpeaker.isSpeaking, "missing on-demand teacher question")
            app.toggleCall(); await settle()
            try require(app.inCall && !enSpeaker.isSpeaking, "dialling did not stop the exam prompt")
        }),
    ]
}
