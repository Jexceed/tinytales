import AppKit

@MainActor final class PetTestWire: RealtimeWire {
    var onEvent: (([String: Any]) -> Void)?
    var onError: ((String) -> Void)?
    func connect() {}
    func send(_ event: [String: Any]) async throws {}
    func close() {}
    func emit(_ event: [String: Any]) { onEvent?(event) }
}
@MainActor final class PetTestAudio: CallAudio {
    var onMicrophone: ((Data) -> Void)?
    var onDrained: ((String) -> Void)?
    var onInputLevel: ((Double) -> Void)?
    var onOutputLevel: ((Double) -> Void)?
    var muted = false
    var playedMilliseconds: Int { 0 }
    var outputStops = 0
    var capturing = false
    func start() throws { capturing = true }
    func beginOutput(itemID: String) {}
    func enqueue(_ pcm: Data) {}
    func outputEnded() {}
    func pauseOutput() {}
    func resumeOutput() {}
    func stopOutput() { outputStops += 1 }
    func stop() { capturing = false }
}
@MainActor private final class PetTestSpeech: TeacherSpeech {
    var chunks: [@MainActor (Data) -> Void] = []
    var continuations: [CheckedContinuation<Void, Error>] = []
    func prepare() async throws {}
    func speak(_ text: String, speaker: String, onChunk: @escaping @MainActor (Data) -> Void) async throws {
        chunks.append(onChunk)
        try await withCheckedThrowingContinuation { continuations.append($0) }
    }
    func close() { let all = continuations; continuations = []; for c in all { c.resume() } }
}
@MainActor private final class PetTestRecognizer: FinalSpeechRecognizing {
    func transcribeFinal(_ wav: Data) async throws -> String { "" }
}

@MainActor func petBehaviorTestCases() -> [(String, @MainActor () async throws -> Void)] {
    func advance(_ director: inout PetBehaviorDirector, from: Double, to: Double, context: PetBehaviorContext = PetBehaviorContext()) -> PetPerformance {
        var result = PetPerformance()
        for t in stride(from: from, through: to, by: 0.25) { result = director.advance(at: t, context: context) }
        return result
    }
    return [
        ("PB-001 ambient life has varied nonrepeating routines and real rests", {
            var director = PetBehaviorDirector(seed: 7)
            var started: [(PetBehavior, Double)] = [], previous: PetBehavior?
            for t in stride(from: 0.0, through: 700, by: 0.25) {
                let behavior = director.advance(at: t, context: PetBehaviorContext()).behavior
                if let behavior, behavior != previous { started.append((behavior, t)) }
                previous = behavior
            }
            let everyday = started.map(\.0).filter { $0 != .nap }
            try expect(started.count >= 20, "idle life never developed")
            try expect(Set(everyday.prefix(5)) == Set(PetBehavior.everyday), "a routine repeated before all five were used")
            for i in 1..<started.count {
                try expect(started[i].0 != started[i-1].0, "adjacent routine repeated")
                try expect(started[i].1 - started[i-1].1 >= started[i-1].0.duration + 11.75, "no rest between routines")
            }
            try expect(started.filter { $0.0 == .nap }.allSatisfy { $0.1 >= 90 }, "pet napped on arrival")
            try expect(started.contains { $0.0 == .nap }, "long idle never permits a nap")
            for i in 1..<everyday.count { try expect(everyday[i] != everyday[i-1], "shuffle boundary repeated") }
        }),
        ("PB-002 hovering greets once and respects the approach preference and cooldown", {
            var director = PetBehaviorDirector(seed: 1), context = PetBehaviorContext()
            context.pointerNear = true; context.ambientEnabled = false
            try expect(director.advance(at: 0, context: context).behavior == .greet, "approach missing")
            try expect(advance(&director, from: 0.25, to: 4, context: context).behavior == nil, "stationary pointer kept greeting")
            context.pointerNear = false; _ = director.advance(at: 4.25, context: context)
            context.pointerNear = true
            try expect(director.advance(at: 4.5, context: context).behavior == nil, "pointer jitter bypassed cooldown")
            _ = advance(&director, from: 4.75, to: 31, context: context)
            context.pointerNear = false; _ = director.advance(at: 31.25, context: context)
            context.pointerNear = true; context.followsPointer = false
            try expect(director.advance(at: 31.5, context: context).behavior == nil, "disabled proximity still greeted")
            context.followsPointer = true
            try expect(director.advance(at: 31.75, context: context).behavior == .greet, "later approach never recovered")
        }),
        ("PB-002 petting requires back and forth movement and affection has a bounded cooldown", {
            var stroke = PetStrokeTracker()
            for i in 0..<30 { try expect(!stroke.move(x: 60, at: Double(i) / 30, enabled: true), "stationary hover counted as a stroke") }
            stroke.reset()
            for (i, x) in [40.0, 65, 90, 115].enumerated() { try expect(!stroke.move(x: x, at: Double(i) * 0.1, enabled: true), "one pass counted as petting") }
            try expect(!stroke.move(x: 80, at: 0.4, enabled: true), "one reversal counted as petting")
            try expect(stroke.move(x: 110, at: 0.5, enabled: true), "back and forth stroke not recognized")
            for (i, x) in [30.0, 70, 30, 70].enumerated() { try expect(!stroke.move(x: x, at: Double(i) * 0.1 + 1, enabled: false), "disabled strokes triggered") }
            var director = PetBehaviorDirector(seed: 1)
            let context = PetBehaviorContext(ambientEnabled: false)
            try expect(director.request(.affection, at: 2, context: context), "explicit petting rejected")
            try expect(!director.request(.affection, at: 2.1, context: context), "petting spam restarted the effect")
            try expect(advance(&director, from: 2.25, to: 6, context: context).behavior == nil, "affection never ended")
        }),
        ("PB-003 real activity and muted calls preempt all decoration without replay", {
            for motion in [PetMotion.waiting, .working, .reading, .failed] {
                var director = PetBehaviorDirector(seed: 1)
                try expect(director.request(.star, at: 0, context: PetBehaviorContext()), "fixture did not start")
                let context = PetBehaviorContext(baseMotion: motion)
                let output = director.advance(at: 0.25, context: context)
                try expect(output.motion == motion && output.behavior == nil, "decoration masked real status")
                try expect(!director.request(.affection, at: 0.5, context: context), "interaction overrode real status")
                try expect(director.advance(at: 0.75, context: PetBehaviorContext()).behavior == nil, "cancelled decoration revived")
            }
            var director = PetBehaviorDirector(seed: 1)
            let muted = PetBehaviorContext(engaged: true)
            try expect(!director.request(.star, at: 0, context: muted), "muted call accepted play")
            for t in 0..<200 { try expect(director.advance(at: Double(t), context: muted).behavior == nil, "muted call fell asleep") }
        }),
        ("PB-003 open chat menus and drag suppress spontaneous routines", {
            var director = PetBehaviorDirector(seed: 1)
            let blocked = PetBehaviorContext(pointerNear: true, blocked: true)
            for t in 0..<160 { try expect(director.advance(at: Double(t), context: blocked).behavior == nil, "open interaction started a routine") }
            try expect(director.advance(at: 160, context: PetBehaviorContext(pointerNear: true)).behavior == nil, "closing a menu invented a new approach")
            try expect(director.advance(at: 160.25, context: PetBehaviorContext()).behavior == nil, "closing chat caused a backlog")
        }),
        ("PB-004 quiet mode cancels ambient activity but preserves explicit play and stored preferences", {
            var director = PetBehaviorDirector(seed: 4)
            _ = advance(&director, from: 0, to: 8)
            let quiet = PetBehaviorContext(ambientEnabled: false)
            try expect(director.advance(at: 8.25, context: quiet).behavior == nil, "quiet mode left automatic motion alive")
            try expect(director.request(.star, at: 9, context: quiet), "quiet mode blocked a deliberate interaction")
            try expect(director.advance(at: 9.25, context: quiet).behavior == .star, "explicit play was immediately cancelled")
            let old = Data("{\"petFollowsPointer\":false,\"sessionMinutes\":15,\"speaks\":false}".utf8)
            var settings = try JSONDecoder().decode(PartnerSettings.self, from: old)
            try expect(settings.petAmbientEnabled && !settings.petFollowsPointer && settings.sessionMinutes == 15 && !settings.speaks, "migration lost existing choices")
            let store = try fixture(); defer { remove(store) }
            try store.setSettings(settings)
            let revision = store.revision
            settings.petAmbientEnabled = false
            try store.setSettings(settings)
            let restored = try store.settings()
            try expect(!restored.petAmbientEnabled && !restored.petFollowsPointer && !restored.speaks, "quiet preference did not persist")
            try expect(store.revision == revision, "visual preference reset conversation")
        }),
        ("PB-005 reduced motion suppresses autonomous behavior and freezes interaction geometry", {
            var director = PetBehaviorDirector(seed: 7)
            let reduced = PetBehaviorContext(reducedMotion: true, pointerNear: true)
            for t in 0..<180 { try expect(director.advance(at: Double(t), context: reduced).behavior == nil, "reduced motion still performed") }
            try expect(director.request(.affection, at: 180, context: reduced), "static feedback unavailable")
            for behavior in PetBehavior.allCases {
                for t in stride(from: 0.0, through: behavior.duration, by: 0.1) {
                    let frame = PetChoreography.frame(PetPerformance(motion: behavior.motion, behavior: behavior, elapsed: t), reducedMotion: true)
                    try expect(frame.offsetX == 0 && frame.offsetY == 0 && frame.rotation == 0 && frame.scaleX == 1 && frame.scaleY == 1 && frame.decorationPhase == 0.5, "reduced motion moved geometry or particles")
                    let reference = PetChoreography.frame(PetPerformance(motion: behavior.motion, behavior: behavior, elapsed: 0), reducedMotion: true)
                    try expect(frame == reference, "static feedback changed while reduced motion was enabled")
                }
            }
        }),
        ("PB-005 hiding sleep gaps and noninteractive portraits discard old routines", {
            for context in [PetBehaviorContext(visible: false), PetBehaviorContext(interactive: false)] {
                var director = PetBehaviorDirector(seed: 7)
                _ = director.request(.star, at: 0, context: PetBehaviorContext())
                try expect(director.advance(at: 0.25, context: context).behavior == nil, "hidden canvas performed")
                try expect(director.advance(at: 0.5, context: PetBehaviorContext()).behavior == nil, "showing replayed hidden work")
            }
            var director = PetBehaviorDirector(seed: 7)
            _ = director.request(.star, at: 0, context: PetBehaviorContext())
            try expect(director.advance(at: 600, context: PetBehaviorContext()).behavior == nil, "wake replayed stale motion")
            try expect(director.advance(at: 601, context: PetBehaviorContext()).behavior == nil, "wake skipped rest")
        }),
        ("PB-006 choreography stays within unicorn and generated imported atlases and returns smoothly to rest", {
            let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("macos/Resources/Companions")
            let importedURL = try spriteAtlasFixture()
            defer { try? FileManager.default.removeItem(at: importedURL) }
            let unicorn = try PetAtlas(url: root.appendingPathComponent("unicorn/poses.png")), imported = try PetAtlas(url: importedURL)
            for behavior in PetBehavior.allCases {
                for t in stride(from: 0.0, through: behavior.duration + 0.1, by: 0.05) {
                    let performance = PetPerformance(motion: behavior.motion, behavior: behavior, elapsed: t)
                    let frame = PetChoreography.frame(performance, reducedMotion: false)
                    try expect(unicorn.frame(row: frame.pose / 3, column: frame.pose % 3) != nil, "unicorn pose missing")
                    try expect(imported.frame(row: behavior.motion.row, column: behavior.motion.column(at: t)) != nil, "imported frame missing")
                    try expect(abs(frame.offsetX) <= 5.01 && abs(frame.offsetY) <= 9.01 && abs(frame.rotation) <= 6.01 && (0.95...1.05).contains(frame.scaleY), "motion exceeded its bounds")
                }
                for t in [0, behavior.duration] {
                    let frame = PetChoreography.frame(PetPerformance(motion: behavior.motion, behavior: behavior, elapsed: t), reducedMotion: false)
                    try expect(abs(frame.offsetX) < 0.001 && abs(frame.offsetY) < 0.001 && abs(frame.rotation) < 0.001 && abs(frame.scaleX - 1) < 0.001 && abs(frame.scaleY - 1) < 0.001, "routine snapped at its endpoints")
                }
            }
        }),
        ("PB-007 native single double click drag and menus keep distinct actions", {
            _ = NSApplication.shared
            let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 210, height: 284), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let canvas = PetCanvas(frame: NSRect(x: 0, y: 0, width: 174, height: 174))
            canvas.followsPointer = false; canvas.ambientEnabled = false
            window.contentView = canvas; window.orderFront(nil)
            defer { canvas.animationsEnabled = false; window.orderOut(nil) }
            var clicks = 0, opens = 0, moves = 0, toggles = 0
            canvas.onClick = { clicks += 1 }; canvas.onOpen = { opens += 1 }; canvas.onMove = { _ in moves += 1 }; canvas.onAmbientToggle = { toggles += 1 }
            func event(_ type: NSEvent.EventType, _ count: Int = 1, x: Double = 70) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: 80), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: count, pressure: 1)!
            }
            func settleClick() async { try? await Task.sleep(nanoseconds: UInt64((NSEvent.doubleClickInterval + 0.12) * 1_000_000_000)) }
            canvas.mouseDown(with: event(.leftMouseDown)); canvas.mouseUp(with: event(.leftMouseUp)); await settleClick()
            try expect(clicks == 1 && opens == 0, "single click failed")
            canvas.mouseDown(with: event(.leftMouseDown)); canvas.mouseUp(with: event(.leftMouseUp))
            canvas.mouseDown(with: event(.leftMouseDown, 2)); canvas.mouseUp(with: event(.leftMouseUp, 2)); await settleClick()
            try expect(clicks == 1 && opens == 1, "double click also opened quick chat")
            canvas.mouseDown(with: event(.leftMouseDown)); canvas.mouseDragged(with: event(.leftMouseDragged, x: 100)); canvas.mouseUp(with: event(.leftMouseUp, x: 100)); await settleClick()
            try expect(moves == 1 && clicks == 1 && opens == 1, "drag triggered chat")
            let menu = canvas.menu(for: event(.rightMouseDown))!
            for title in ["摸摸莉莉", "一起玩星星", "恢复小动作"] {
                guard let item = menu.items.first(where: { $0.title == title }), let action = item.action else { throw PartnerError.message("TEST: missing pet menu item " + title) }
                _ = NSApp.sendAction(action, to: item.target, from: item)
            }
            try expect(clicks == 1 && opens == 1 && toggles == 1, "play menu sent a conversation action")
            try expect(canvas.behaviorVerification["caption"] as? String != nil, "behavior feedback unavailable")
            canvas.animationsEnabled = false
            try expect(canvas.behaviorVerification["timerRunning"] as? Bool == false, "hidden pet kept its timer")
        }),
        ("PB-008 bare desktop pet exposes turn stop subtitle distinction warning state and quick-chat gallery or word cards", {
            let store = try fixture(); defer { remove(store) }
            let wire = PetTestWire(), audio = PetTestAudio(), speech = PetTestSpeech(), recognizer = PetTestRecognizer()
            func settlePet() async { for _ in 0..<15 { await Task.yield() } }
            let app = AppModel(store: store, keyProvider: { "fixture" }, callFactory: { s, _, _, session in
                RealtimeCall(store: s, wire: wire, audio: audio, permission: { true }, voice: "teacher", session: session, inputCommitDelay: 0, teacherSpeech: speech, finalRecognizer: recognizer)
            })
            defer { app.cancel(); speech.close() }
            try expect(!app.canStopOnPet && app.petCallSubtitle == nil, "idle pet showed active stop or subtitle")
            app.toggleCall(); await settlePet()
            wire.emit(["type": "session.created"]); await settlePet(); wire.emit(["type": "session.updated"]); await settlePet()
            // Partial streaming transcript shows provisional label on bare pet.
            wire.emit(["type": "input_audio_buffer.speech_started", "item_id": "p1", "audio_start_ms": 0]); await settlePet()
            wire.emit(["type": "conversation.item.input_audio_transcription.delta", "item_id": "p1", "delta": "小兔子"]); await settlePet()
            try expect(app.petCallSubtitle?.text == "暂时听到：小兔子" && app.petCallSubtitle?.isWarning == false && app.canStopOnPet, "bare pet did not distinguish provisional transcript or expose stop")
            // Missing audio / failed recognition surfaces warning text on bare pet instead of hiding behind wave.
            wire.emit(["type": "input_audio_buffer.speech_stopped", "item_id": "p1", "audio_end_ms": 1000]); await settlePet()
            wire.emit(["type": "input_audio_buffer.committed", "item_id": "p1"]); await settlePet()
            wire.emit(["type": "conversation.item.input_audio_transcription.completed", "item_id": "p1", "transcript": "小兔子"]); await settlePet()
            try expect(app.petCallSubtitle?.isWarning == true && app.petCallSubtitle?.text.isEmpty == false, "bare pet hid recognition failure warning")
            // Speaking turn can be stopped directly from pet without hanging up.
            try await app.phone?.sendText("讲个故事")
            wire.emit(["type": "response.created", "response": ["id": "pet-speak"]]); await settlePet()
            wire.emit(["type": "response.done", "response": ["id": "pet-speak", "status": "completed", "output": [["id": "ps1", "type": "message", "content": [["type": "output_text", "text": "小兔子撑开橙色雨伞。"]]]]]]); await settlePet()
            speech.chunks.last?(Data(repeating: 1, count: 4800)); await settlePet()
            try expect(app.canStopOnPet && app.inCall, "speaking call lacked pet stop button")
            app.stopFromPet()
            for _ in 0..<25 { if app.phone?.state == .listening && audio.outputStops > 0 { break }; await Task.yield() }
            try expect(app.inCall && app.phone?.state == .listening && app.petCallSubtitle?.text.contains("停下") == true, "pet stop hung up or failed to stop current turn")
            app.toggleCall(); await settlePet()
            // Quick-chat exposes bundled gallery scene and word card from latest assistant message.
            let card = WordCard(hanzi: "雨伞", pinyin: "yǔ sǎn", english: "umbrella")
            app.messages.append(ChatMessage(isUser: false, text: "你看小兔子和刺猬。", sceneID: "world-friends", word: card))
            try expect(app.quickChatScene?.id == "world-friends" && app.quickChatWord == card, "quick chat missed gallery picture or word card")
            app.messages[app.messages.count - 1].isRetracted = true
            try expect(app.quickChatScene == nil && app.quickChatWord == nil, "retracted message remained visible in quick chat")
        }),
        ("PB-009 pet-only launch preference persists without resetting context and safely falls back when unconfigured or hidden", {
            let store = try fixture(); defer { remove(store) }
            let revision = store.revision
            var settings = try store.settings()
            try expect(!settings.launchInPetMode, "pet-only launch must default to false")
            settings.launchInPetMode = true
            try store.setSettings(settings)
            try expect(try store.settings().launchInPetMode && store.revision == revision, "pet-only launch did not persist or unexpectedly invalidated context")
            let configured = AppModel(store: store, keyProvider: { "fixture" })
            try expect(!configured.shouldOpenMainWindowOnLaunch, "configured pet-only mode still forced main window on launch")
            let unconfigured = AppModel(store: store, keyProvider: { nil })
            try expect(unconfigured.shouldOpenMainWindowOnLaunch, "missing credentials stranded user without main window")
            settings.desktopPetEnabled = false
            try store.setSettings(settings)
            let hiddenPet = AppModel(store: store, keyProvider: { "fixture" })
            try expect(hiddenPet.shouldOpenMainWindowOnLaunch, "disabled desktop pet left launch with neither pet nor main window")
        }),
        ("PB-010 pet quick chat displays live activity or streaming text and shares guarded word-card reading", {
            let store = try fixture(); defer { remove(store) }
            var settings = try store.settings(); settings.speaks = false; settings.voiceStyle = "shimmer"; try store.setSettings(settings)
            let model = ControlledConversationModel()
            let app = AppModel(store: store, keyProvider: { "fixture" }, modelFactory: { _ in model })
            defer { app.cancel(); model.releaseAll() }
            let card = WordCard(hanzi: "雨伞", pinyin: "yǔ sǎn", english: "umbrella")
            let msg = ChatMessage(isUser: false, text: "小刺猬和小兔共用一把雨伞。", sceneID: "world-friends", word: card)
            app.messages.append(msg)
            var spoken: [String] = []
            app.voice.cloudSpeech = { text in spoken.append(text); throw CancellationError() }
            try expect(app.latestAssistantVisualMessage?.id == msg.id && app.canReadWord(in: msg), "quick chat word card was not readable when idle")
            app.readWord(in: msg.id)
            try await backgroundWait { spoken == ["雨伞"] }
            app.voice.stopSpeaking()
            app.send("聊聊雨伞的故事")
            try await backgroundWait { model.requests.count == 1 }
            app.activity = "莉莉在画画…"
            try expect(app.quickChatDisplayText == "莉莉在画画…" && !app.canReadWord(in: msg), "quick chat hid live drawing activity or kept word card active during generation")
            app.cancel()
            try expect(!app.busy && app.quickChatDisplayText == msg.text, "quick chat stop did not restore the previous reply")
        }),
        ("PB-011 hiding the only control surface stops an established or connecting microphone", {
            let store = try fixture(); defer { remove(store) }
            var settings = try store.settings()
            settings.voiceStyle = "shimmer"
            try store.setSettings(settings)
            let wire = PetTestWire(), audio = PetTestAudio()
            var approval: CheckedContinuation<Bool, Never>?
            let app = AppModel(store: store, keyProvider: { "fixture" }, callFactory: { store, _, voice, session in
                RealtimeCall(store: store, wire: wire, audio: audio, permission: {
                    await withCheckedContinuation { approval = $0 }
                }, voice: voice, session: session)
            })
            defer { app.cancel(); approval?.resume(returning: false) }

            app.toggleCall()
            try await backgroundWait { approval != nil }
            app.endCallWhenHidingPet(mainWindowVisible: false)
            approval?.resume(returning: true)
            approval = nil
            for _ in 0..<15 { await Task.yield() }
            try expect(!app.inCall && !audio.capturing, "late permission opened the microphone after the pet was hidden")

            app.toggleCall()
            try await backgroundWait { approval != nil }
            approval?.resume(returning: true)
            approval = nil
            try await backgroundWait { audio.capturing && wire.onEvent != nil }
            wire.emit(["type": "session.created"])
            for _ in 0..<15 { await Task.yield() }
            wire.emit(["type": "session.updated"])
            try await backgroundWait { app.phone?.state == .listening }
            let activePhone = app.phone
            app.endCallWhenHidingPet(mainWindowVisible: true)
            try expect(app.inCall && audio.capturing && app.phone === activePhone, "hiding the pet dropped the call in a visible main window")
            app.endCallWhenHidingPet(mainWindowVisible: false)
            try expect(!app.inCall && !audio.capturing, "hiding the last call control left the microphone open")
        }),
        ("PB-012 placement restores a connected secondary display and falls back after removal", {
            let main = CGRect(x: 0, y: 32, width: 1440, height: 844)
            let secondary = CGRect(x: -1280, y: -120, width: 1280, height: 780)
            let size = CGSize(width: 210, height: 284)
            let saved = CGPoint(x: -700, y: -44)
            func place(_ point: CGPoint, on screens: [CGRect]) -> CGPoint {
                PetWindowPlacement.origin(for: point, size: size, screens: screens, fallback: main)
            }
            try expect(place(saved, on: [main, secondary]) == saved, "restoring moved a visible secondary display position to the main display")
            try expect(place(CGPoint(x: -1320, y: -140), on: [main, secondary]) == secondary.origin, "clamping a partly visible pet changed displays")
            try expect(place(saved, on: [main]) == main.origin, "a removed display left the pet off-screen")
        })
    ]
}
