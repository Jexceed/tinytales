import Foundation

@MainActor private final class PhoneFakeBookAudio: PictureBookAudioPlaying {
    private(set) var isPlaying = false
    var stopCount = 0
    func playSegment(url: URL, start: Double?, end: Double?, onFinish: @escaping @MainActor (Bool) -> Void) {
        isPlaying = true
    }
    func playData(_ data: Data, onFinish: @escaping @MainActor (Bool) -> Void) {
        isPlaying = true
    }
    func stop() {
        stopCount += 1
        isPlaying = false
    }
}

@MainActor func pictureBookPhoneTestCases() -> [(String, @MainActor () async throws -> Void)] {
    func response(_ wire: TestWire) -> [String: Any] {
        wire.sent.last { $0["type"] as? String == "response.create" }?["response"] as? [String: Any] ?? [:]
    }
    @MainActor func sampleBook() -> PictureBook {
        PictureBook(
            id: "fx-p-01", series: "RAZ", level: "A", order: 1,
            title: "Garden Veggies", titleZh: "花园蔬菜", textType: "Nonfiction",
            focusQuestion: "What are some vegetables?", bookSummary: "Garden vegetables.",
            highFrequencyWords: ["this", "is"], vocabulary: [PictureBookVocab(word: "corn", zh: "玉米", page: 6)],
            audioFile: "audio.mp3", audioAligned: true, coverImage: "p01.jpg",
            openingGuide: "开场", closingGuide: "结尾", phonicsTip: "",
            pages: [
                PictureBookPage(index: 0, bookPage: 1, role: "cover", image: "p01.jpg", text: "Garden Veggies", audioStart: 0.0, audioEnd: 1.3, visualCue: "蔬菜封面", lilyGuide: "开场", autoGuide: false, cloudHint: "封面热身"),
                PictureBookPage(index: 1, bookPage: 6, role: "story", image: "p06.jpg", text: "This is corn.", audioStart: 19.3, audioEnd: 21.6, visualCue: "金黄玉米", lilyGuide: "甜玉米", autoGuide: false, cloudHint: "聊玉米味道")
            ],
            quiz: []
        )
    }
    return [
        ("PBK-028 calling interrupts playback and blocks restarting a local recording in the call", {
            @MainActor final class LocalCheck: EnglishReadAloudRecognizing {
                func recognizeEnglish(wavData: Data, contextualWords: [String]) async -> String? { "This is corn." }
            }
            let store = try phoneFixture(), wire = TestWire(), audio = PhoneFakeBookAudio()
            let app = AppModel(store: store, keyProvider: { "fixture-key" }, callFactory: { store,_,voice,session in
                RealtimeCall(store: store, wire: wire, audio: SilentCallAudio(), permission: { true }, voice: voice, session: session)
            }, replySpeaker: { _ in }, booksDirectory: store.url.deletingLastPathComponent(), bookAudio: audio, englishRecognizer: LocalCheck())
            defer { app.cancel(); try? FileManager.default.removeItem(at: store.url.deletingLastPathComponent()) }
            let reader = app.bookReader
            reader.openBook(sampleBook(), startAt: 1)
            reader.startLocalRecording = { $0(RealtimeNarrator.wave(Data(repeating: 1, count: 2048))) }
            reader.toggleFollowRead()
            try await waitFor({ reader.latestReadResult != nil }, seconds: 2)
            reader.toggleFollowReadReplay()
            try require(audio.isPlaying && reader.isReplayingFollowRead, "self playback did not start")
            app.toggleCall()
            try require(app.inCall && !audio.isPlaying && !reader.isReplayingFollowRead, "dialing left the recording playing")
            reader.toggleFollowReadReplay()
            try require(!audio.isPlaying, "local playback restarted over the call")
        }),
        ("PBK-008 phone carries active picture book context, pauses book audio on speech, and clears on close", {
            let store = try phoneFixture()
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-phone-book-\(UUID().uuidString)", isDirectory: true)
            let bDir = root.appendingPathComponent("fx-p-01", isDirectory: true)
            try FileManager.default.createDirectory(at: bDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }
            try Data("ID3fake".utf8).write(to: bDir.appendingPathComponent("audio.mp3"))
            let book = sampleBook()
            try JSONEncoder().encode(book).write(to: bDir.appendingPathComponent("book.json"))

            let wire = TestWire()
            let bookAudio = PhoneFakeBookAudio()
            let app = AppModel(
                store: store,
                keyProvider: { "fixture-key" },
                callFactory: { store, _, voice, session in
                    RealtimeCall(store: store, wire: wire, audio: SilentCallAudio(), permission: { true }, voice: voice, session: session, inputCommitDelay: 0)
                },
                booksDirectory: root,
                bookAudio: bookAudio
            )
            defer { app.cancel() }

            // Open book on cover -> book audio plays; dialing pauses it immediately
            app.bookReader.openBook(app.bookReader.summaries[0])
            try require(app.bookReader.isPlayingOriginal && bookAudio.isPlaying, "book audio did not start before call")
            app.toggleCall(); await settle()
            try require(!app.bookReader.isPlayingOriginal && !bookAudio.isPlaying, "starting call did not pause book audio")

            wire.emit(["type": "session.created"]); await settle()
            try await waitFor({ wire.sent.contains { $0["type"] as? String == "session.update" } }, seconds: 2)
            let sessionUpdate = wire.sent.first { $0["type"] as? String == "session.update" }?["session"] as? [String: Any] ?? [:]
            try require((sessionUpdate["instructions"] as? String ?? "").contains("Garden Veggies"), "phone session instructions missed open book context")

            wire.emit(["type": "session.updated"]); await settle()
            wire.emit(["type": "response.created", "response": ["id": "greeting"]]); await settle()
            wire.emit(["type": "response.done", "response": ["id": "greeting", "status": "completed", "output": [["type": "message", "id": "hello", "content": [["text": "我在呢，想说什么就说吧。"]]]]]]); await settle()

            // Flip page during live call -> play original audio -> child starts speaking -> book audio yields!
            app.bookReader.goToPage(1, autoPlay: false)
            app.bookReader.playCurrentOriginalAudio()
            try require(app.bookReader.isPlayingOriginal && bookAudio.isPlaying, "manual book replay during call failed")

            let beforeCount = wire.sent.filter { $0["type"] as? String == "response.create" }.count
            wire.emit(["type": "input_audio_buffer.speech_started", "item_id": "pbk-turn-1"]); await settle()
            try require(!app.bookReader.isPlayingOriginal && !bookAudio.isPlaying, "child speaking during call did not pause book audio")

            await wire.finishInput("pbk-turn-1", "这个玉米甜不甜呀")
            try await waitFor({ wire.sent.filter { $0["type"] as? String == "response.create" }.count > beforeCount }, seconds: 2)
            let prompt1 = response(wire)["instructions"] as? String ?? ""
            try require(prompt1.contains("This is corn.") && prompt1.contains("聊玉米味道"), "phone turn missed updated page context after mid-call page flip")

            wire.emit(["type": "response.created", "response": ["id": "r1"]]); await settle()
            wire.emit(["type": "response.done", "response": ["id": "r1", "status": "completed", "output": [["type": "message", "id": "m1", "content": [["text": "金黄色的甜玉米咬起来甜甜脆脆的！"]]]]]]); await settle()

            try require(prompt1.components(separatedBy: "当前页纯英文原句").count == 2, "duplicate book context on the same turn")
            app.bookReader.goToPage(0, autoPlay: false)
            app.bookReader.startDrills(track: .wordSpelling)
            try require(!bookAudio.isPlaying && app.bookReader.currentPageIndex == 0, "drill changed the bookmark or auto-played over the call")
            let beforeDrill = wire.sent.filter { $0["type"] as? String == "response.create" }.count
            try await app.phone?.sendText("能给个提示吗")
            try await waitFor({ wire.sent.filter { $0["type"] as? String == "response.create" }.count > beforeDrill }, seconds: 2)
            let drillPrompt = response(wire)["instructions"] as? String ?? ""
            try require(drillPrompt.contains("This is ____.") && drillPrompt.contains("目标 corn") && !drillPrompt.contains("封面热身"), "phone used the bookmark instead of the spelling task")
            wire.emit(["type": "response.created", "response": ["id": "hint"]]); await settle()
            wire.emit(["type": "response.done", "response": ["id": "hint", "status": "completed", "output": []]]); await settle()

            // Closing the book clears context on the next turn
            app.bookReader.closeBook()
            let afterCloseCount = wire.sent.filter { $0["type"] as? String == "response.create" }.count
            try await app.phone?.sendText("我们聊聊小猫吧")
            try await waitFor({ wire.sent.filter { $0["type"] as? String == "response.create" }.count > afterCloseCount }, seconds: 2)
            let prompt2 = response(wire)["instructions"] as? String ?? ""
            try require(!prompt2.isEmpty && !prompt2.contains("This is corn.") && !prompt2.contains("Garden Veggies"), "closed book context leaked into later phone turn")
        })
    ]
}
