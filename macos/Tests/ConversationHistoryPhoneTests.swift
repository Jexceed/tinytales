import Foundation
import AppKit

@MainActor func conversationHistoryPhoneTestCases() -> [(String,@MainActor () async throws -> Void)] {
    [("CH-010 a failed typed call retry keeps a single message ID", {
        let store = try phoneFixture(), wire = TestWire()
        let app = AppModel(store:store,keyProvider:{"fixture"},callFactory:{ store,_,voice,session in
            RealtimeCall(store:store,wire:wire,audio:SilentCallAudio(),permission:{true},voice:voice,session:session,inputCommitDelay:0)
        })
        defer { app.cancel(); try? FileManager.default.removeItem(at:store.url.deletingLastPathComponent()) }
        app.toggleCall(); try await backgroundWait { wire.connections == 1 }
        wire.emit(["type":"session.created"]); await settle(); wire.emit(["type":"session.updated"])
        try await backgroundWait { app.entryOrigin == .voice }
        let typed="纸船想去风铃岛", id=app.selectedConversationID
        wire.failingType="conversation.item.create"
        app.send(typed); try await backgroundWait { app.draft == typed && !app.error.isEmpty }
        guard let original=try store.messages(in:id).first(where:\.isUser) else { throw PartnerError.message("TEST: failed call lost its message") }
        wire.failingType=nil
        app.send()
        try await backgroundWait { app.messages.first(where:\.isUser)?.contextApproved == true }
        try require(try store.messages(in:id).filter(\.isUser).map(\.id) == [original.id],"retry added a second voice-call keyboard bubble")

        let next="岛上有一只风筝"
        @MainActor func sentCopies(of text:String) -> Int {
            wire.sent.filter {
                let item=$0["item"] as? [String:Any], content=item?["content"] as? [[String:Any]]
                return $0["type"] as? String == "conversation.item.create" &&
                    content?.first?["text"] as? String == text
            }.count
        }
        await settle()
        wire.failingType="response.create"
        app.send(next); try await backgroundWait { app.draft == next && !app.error.isEmpty }
        try require(sentCopies(of:next) == 1 && app.messages.last(where:\.isUser)?.contextApproved == true,
                    "a reply-start failure lost an already transmitted input")
        wire.failingType=nil
        let responses=wire.sent.filter { $0["type"] as? String == "response.create" }.count
        app.send()
        try await backgroundWait { wire.sent.filter { $0["type"] as? String == "response.create" }.count > responses }
        try require(sentCopies(of:next) == 1 && (try store.messages(in:id)).filter(\.isUser).map(\.text) == [typed,next],
                    "retry after a failed response duplicated the already submitted typed input")
    }),
    ("CH-012 withdrawing a sole voice turn and cancelling edit preparation preserve the welcome and drafts", {
        let store=try phoneFixture(),wire=TestWire(),audio=SilentCallAudio()
        let app=AppModel(store:store,keyProvider:{"fixture"},callFactory:{store,_,voice,session in
            RealtimeCall(store:store,wire:wire,audio:audio,permission:{true},voice:voice,session:session,inputCommitDelay:0)
        })
        defer { app.cancel(); try? FileManager.default.removeItem(at:store.url.deletingLastPathComponent()) }
        let id=app.selectedConversationID
        app.toggleCall(); try await backgroundWait { wire.connections == 1 }
        wire.emit(["type":"session.created"]); await settle(); wire.emit(["type":"session.updated"]); await settle()
        wire.emit(["type":"response.created","response":["id":"greet"]]); await settle()
        wire.emit(["type":"response.done","response":["id":"greet","status":"completed","output":[]]]); await settle()
        await wire.finishInput("raw-first","今天说说彩虹")
        try await backgroundWait { app.phone?.latestVoiceInputID != nil }
        guard let item=app.phone?.latestVoiceInputID else { throw PartnerError.message("TEST: missing confirmed voice input") }
        app.draft="主输入框的草稿"
        wire.delayedTypes=["conversation.item.delete"]
        app.editVoiceInput(item)
        try await backgroundWait { !app.isConversationStarted && app.voiceCorrectionActive }
        try require(app.conversations.isEmpty && audio.muted && !app.isCorrectingVoice,"withdrawal kept the placeholder or failed to pause microphone during edit preparation")
        app.stopVoiceTurn()
        try require(!audio.muted && app.isCorrectingVoice && app.voiceCorrectionText == "今天说说彩虹","cancelling edit preparation lost the correction or kept the microphone muted")
        app.voiceCorrectionText="想聊橙色雨伞"
        wire.failingType="conversation.item.create"
        app.sendVoiceCorrection()
        try await backgroundWait { app.isCorrectingVoice && !app.error.isEmpty }
        try require(app.draft == "主输入框的草稿" && app.voiceCorrectionText == "想聊橙色雨伞","failed correction overwrote one of the two drafts")
        app.toggleCall(); await settle()
        try require(!app.inCall && app.draft == "主输入框的草稿" && app.isCorrectingVoice && app.voiceCorrectionText == "想聊橙色雨伞",
                    "hangup lost one of the drafts")
        try require(try store.messages(in:id).filter(\.isUser).map(\.text) == ["想聊橙色雨伞"],"withdrawn input returned in local history")
    }),
    ("CH-012 expiry keeps the correction and the main draft until the user can send again", {
        let store=try phoneFixture(),wire=TestWire(),audio=SilentCallAudio()
        let app=AppModel(store:store,keyProvider:{"fixture"},callFactory:{store,_,voice,session in
            RealtimeCall(store:store,wire:wire,audio:audio,permission:{true},voice:voice,session:session,inputCommitDelay:0,
                         sessionDurationNanoseconds:250_000_000,farewellTimeout:250_000_000)
        })
        defer { app.cancel(); try? FileManager.default.removeItem(at:store.url.deletingLastPathComponent()) }
        app.toggleCall(); try await backgroundWait { wire.connections == 1 }
        wire.emit(["type":"session.created"]); await settle(); wire.emit(["type":"session.updated"]); await settle()
        wire.emit(["type":"response.created","response":["id":"greet"]]); await settle()
        wire.emit(["type":"response.done","response":["id":"greet","status":"completed","output":[]]]); await settle()
        await wire.finishInput("voice","一起找一片叶子")
        try await backgroundWait { app.phone?.latestVoiceInputID != nil }
        app.draft="想留下的文字"
        app.editVoiceInput(app.phone?.latestVoiceInputID)
        try await backgroundWait { app.isCorrectingVoice }
        app.voiceCorrectionText="想找一片银杏叶"
        try await backgroundWait { app.phone?.windingDown == true }
        app.sendVoiceCorrection()
        try require(app.draft == "想留下的文字" && app.voiceCorrectionText == "想找一片银杏叶","winding down replaced the main draft or consumed the correction")
        try await backgroundWait { !app.inCall }
        try require(app.isCorrectingVoice && app.voiceCorrectionText == "想找一片银杏叶" && app.draft == "想留下的文字" && app.phone?.muted == false,
                    "expiry lost a draft or left a stale call mute")
    }),
    ("CH-009 reopening a text conversation in a call and then in text restores its own approved turns", {
        let store = try phoneFixture(), model = ControlledConversationModel(), wire = TestWire()
        var settings = try store.settings(); settings.speaks = false; try store.setSettings(settings)
        let writer = AppModel(store:store,keyProvider:{"fixture"},modelFactory:{_ in model})
        let id = writer.selectedConversationID
        defer { model.releaseAll(); try? FileManager.default.removeItem(at:store.url.deletingLastPathComponent()) }
        let first = "纸船的暗号是桂花铃。", answer = "我们给纸船选好了暗号。"
        writer.send(first); try await backgroundWait { model.requests.count == 1 }
        model.finish(0,answer); try await backgroundWait { !writer.busy }
        let unrelated = "气球的暗号是青苹果。"
        writer.newConversation(); writer.send(unrelated); try await backgroundWait { model.requests.count == 2 }
        model.finish(1,"知道啦。"); try await backgroundWait { !writer.busy }

        let phone = AppModel(store:try LocalStore(url:store.url),keyProvider:{"fixture"},modelFactory:{_ in model},callFactory:{ store,_,voice,session in
            RealtimeCall(store:store,wire:wire,audio:SilentCallAudio(),permission:{true},voice:voice,session:session,inputCommitDelay:0)
        })
        defer { phone.cancel() }
        phone.selectConversation(id)
        try require(phone.messages.map(\.text) == [first,answer] && wire.connections == 0,"opening history changed or resent the dialogue")
        phone.toggleCall(); try await backgroundWait { wire.connections == 1 }
        wire.emit(["type":"session.created"])
        try await backgroundWait { wire.sent.contains { $0["type"] as? String == "session.update" } }
        let config = wire.sent.first { $0["type"] as? String == "session.update" }?["session"] as? [String:Any]
        let prompt = config?["instructions"] as? String ?? ""
        let reference = prompt.components(separatedBy:"<reference_data>").last?.components(separatedBy:"</reference_data>").first ?? ""
        let history = try jsonObject(reference)["recentDialogue"] as? [[String:String]]
        try require(history == [["role":"user","content":first],["role":"assistant","content":answer]],"call did not receive the original user's words and answer in order")
        wire.emit(["type":"session.updated"]); await settle()
        wire.emit(["type":"response.created","response":["id":"hello"]]); await settle()
        wire.emit(["type":"response.done","response":["id":"hello","status":"completed","output":[["type":"message","id":"hello-item","content":[["text":"莉莉在这里。"]]]]]]); await settle()
        let spoken = "把暗号改成松果铃吧。", spokenReply = "新暗号选好了。"
        await wire.finishInput("new-codeword",spoken)
        try await backgroundWait { phone.messages.contains { $0.isUser && $0.text == spoken } }
        wire.emit(["type":"response.created","response":["id":"new-answer"]]); await settle()
        wire.emit(["type":"response.done","response":["id":"new-answer","status":"completed","output":[["type":"message","id":"new-item","content":[["text":spokenReply]]]]]])
        try await backgroundWait { phone.messages.last?.text == spokenReply }
        phone.toggleCall(); await settle()

        let next = AppModel(store:try LocalStore(url:store.url),keyProvider:{"fixture"},modelFactory:{_ in model})
        next.selectConversation(id); next.send("现在的暗号是什么？")
        try await backgroundWait { model.requests.count == 3 }
        let items = model.requests[2].input
        try require(items.filter { $0["role"] as? String == "user" }.compactMap { $0["content"] as? String } == [first,spoken,"现在的暗号是什么？"],"text lost the voice correction or imported another conversation")
        try require(items.contains { $0["role"] as? String == "assistant" && $0["content"] as? String == spokenReply } && !(try jsonString(items)).contains(unrelated),"text did not receive this call's reply")
        model.finish(2,"是松果铃。"); try await backgroundWait { !next.busy }
    }),
    ("CH-006 a keyboard submission survives a failed call send and a connection-time draft stays unsent", {
        let store = try phoneFixture(), wire = TestWire()
        let app = AppModel(store:store,keyProvider:{"fixture"},callFactory:{ store,_,voice,session in
            RealtimeCall(store:store,wire:wire,audio:SilentCallAudio(),permission:{true},voice:voice,session:session,inputCommitDelay:0)
        })
        defer { app.cancel(); try? FileManager.default.removeItem(at:store.url.deletingLastPathComponent()) }
        let id = app.selectedConversationID
        app.toggleCall(); app.draft="还在想怎么说"; app.send()
        try require(try store.messages(in:id).isEmpty && app.draft == "还在想怎么说","connecting saved an unsent draft")
        await settle(); wire.emit(["type":"session.created"]); await settle(); wire.emit(["type":"session.updated"]); await settle()
        let typed = "我们用蓝纸折小船吧"
        wire.failingType = "conversation.item.create"
        app.draft=typed; app.send()
        try require(try LocalStore(url:store.url).messages(in:id).filter(\.isUser).map(\.text) == [typed],"call waited for the wire to save typed words")
        try await backgroundWait { !app.error.isEmpty }
        app.toggleCall(); await settle()
        let cold = AppModel(store:try LocalStore(url:store.url),keyProvider:{nil}); cold.selectConversation(id)
        try require(cold.messages.filter(\.isUser).map(\.text) == [typed] && cold.messages.last?.contextApproved == false && !cold.inCall,"failed call changed, replayed or duplicated the text")
    }),
    ("CH-006 verified speech survives a disconnect while replacing either server item", {
        for failedEvent in ["conversation.item.delete","conversation.item.create"] {
            let store = try phoneFixture(), wire = TestWire(), audio = SilentCallAudio(), recognizer = FakeFinalSpeech()
            let app = AppModel(store:store,keyProvider:{"fixture"},callFactory:{ store,_,voice,session in
                RealtimeCall(store:store,wire:wire,audio:audio,permission:{true},voice:voice,session:session,inputCommitDelay:0,finalRecognizer:recognizer)
            })
            defer { app.cancel(); recognizer.close(); try? FileManager.default.removeItem(at:store.url.deletingLastPathComponent()) }
            let id = app.selectedConversationID, words = "请给我讲一只小纸船的故事"
            var events: [String] = []
            @MainActor func waitForStage(_ stage:String, _ condition:()->Bool) async throws {
                do { try await backgroundWait(condition) }
                catch { throw PartnerError.message("TEST: \(failedEvent) timed out at \(stage), events \(events.suffix(8))") }
            }
            app.toggleCall()
            app.phone?.onProtocolEvent = { events.append($0) }
            try await waitForStage("connect") { wire.connections == 1 }
            wire.emit(["type":"session.created"]); await settle(); wire.emit(["type":"session.updated"]); await settle()
            wire.emit(["type":"response.created","response":["id":"hello"]]); await settle()
            wire.emit(["type":"response.done","response":["id":"hello","status":"completed","output":[["type":"message","id":"hello-item","content":[["text":"莉莉在这里。"]]]]]]); await settle()
            wire.emit(["type":"input_audio_buffer.speech_started","item_id":"speech","audio_start_ms":0]); await settle()
            audio.onMicrophone?(Data(repeating:3,count:48_000))
            try await waitForStage("audio") { wire.deliveredAudio.reduce(0) { $0+$1.count } >= 48_000 }
            wire.emit(["type":"input_audio_buffer.speech_stopped","item_id":"speech","audio_end_ms":1000]); await settle()
            wire.emit(["type":"input_audio_buffer.committed","item_id":"speech"]); await settle()
            wire.emit(["type":"conversation.item.input_audio_transcription.completed","item_id":"speech","transcript":words]); await settle()
            try await waitForStage("recognition") { !recognizer.pending.isEmpty }
            try require(try store.messages(in:id).isEmpty,"preview was stored before final recognition")
            wire.failingType=failedEvent
            recognizer.finish(0,words)
            try await waitForStage("disconnect") { !app.inCall }
            let cold = AppModel(store:try LocalStore(url:store.url),keyProvider:{nil}); cold.selectConversation(id)
            try require(cold.messages.filter(\.isUser).map(\.text) == [words], "verified input disappeared on "+failedEvent)
        }
    }),
    ("CH-002 a reopened call contains verified speech, typed words and the delivered picture", {
        let store = try phoneFixture(), wire = TestWire(), audio = SilentCallAudio()
        let image = NSImage(size:NSSize(width:8,height:8))
        image.lockFocus(); NSColor.green.setFill(); NSRect(x:0,y:0,width:8,height:8).fill(); image.unlockFocus()
        let bytes = NSBitmapImageRep(data:image.tiffRepresentation!)!.representation(using:.png,properties:[:])!
        let app = AppModel(store:store,keyProvider:{"fixture"},callFactory:{ store,_,voice,session in
            RealtimeCall(store:store,wire:wire,audio:audio,permission:{true},voice:voice,session:session,
                         illustrator:{ _ in GeneratedArtwork(data:bytes,caption:"小船靠在岸边。",source:Story(title:"小船",summary:"绿色小船停在岸边。")) },inputCommitDelay:0)
        })
        defer { app.cancel(); try? FileManager.default.removeItem(at:store.url.deletingLastPathComponent()) }
        @MainActor func reply(_ id:String,_ output:[[String:Any]]) async {
            wire.emit(["type":"response.created","response":["id":id]]); await settle()
            wire.emit(["type":"response.done","response":["id":id,"status":"completed","output":output]]); await settle()
        }
        func text(_ id:String,_ words:String) -> [[String:Any]] {
            [["type":"message","id":id,"content":[["text":words]]]]
        }
        let id = app.selectedConversationID
        app.toggleCall(); await settle()
        wire.emit(["type":"session.created"]); await settle(); wire.emit(["type":"session.updated"]); await settle()
        await reply("greeting",text("hi","莉莉在这里。"))
        wire.emit(["type":"input_audio_buffer.committed","item_id":"first"]); await settle()
        try require(try store.conversations().isEmpty,"greeting or untranscribed audio persisted")
        wire.emit(["type":"conversation.item.input_audio_transcription.completed","item_id":"first","transcript":"今天想聊纸船"]); await settle()
        try await backgroundWait { app.messages.contains { $0.isUser && $0.text == "今天想聊纸船" } }
        await reply("boat",text("boat-answer","我们来聊纸船。"))
        try require(try store.messages(in:id).contains { $0.text == "我们来聊纸船。" },"call reply did not reach disk")
        _ = await app.phone?.retractLatestVoiceInput()
        try require(try store.conversations().isEmpty && store.messages(in:id).isEmpty,"withdrawing the only voice input retained its transcript")
        await wire.finishInput("next","我们说一说小船")
        try await backgroundWait { app.messages.contains { $0.text == "我们说一说小船" } }
        await reply("next-answer",text("next-item","小船靠在岸边。"))
        app.send("给我画一艘小船")
        try await backgroundWait { app.messages.contains { $0.text == "给我画一艘小船" } }
        await reply("drawing",[["type":"function_call","name":"illustrate_story","call_id":"draw","arguments":"{}"]])
        try await backgroundWait { app.messages.last?.artwork != nil }
        let art = app.messages.last!.artwork!
        defer { ArtworkArchive.remove(art) }
        app.send("我的地址是虚构的测试地址")
        try await backgroundWait { app.messages.contains { $0.text == Safety.privateReply } }
        app.toggleCall(); await settle()
        let cold = AppModel(store:try LocalStore(url:store.url),keyProvider:{nil})
        cold.selectConversation(id)
        try require(!cold.inCall && cold.messages.filter(\.isUser).map(\.text) == ["我们说一说小船","给我画一艘小船"],"retracted, protected or provisional input appeared after reopening")
        try require(cold.messages.contains { $0.text == "小船靠在岸边。" } && !cold.messages.contains { $0.text == "我们来聊纸船。" },"missing valid reply or resurrected retraction")
        try require(cold.messages.compactMap(\.artwork) == [art] && (try Data(contentsOf:art.url)) == bytes,"phone illustration was left off its message")
    }),
    ("CH-002 interrupted narration restores only its heard text and keeps a delivered visual", {
        var draft = ChatMessage(isUser:false,text:"第一句。还没听到的第二句。",isStreaming:true)
        try require(draft.forLocalHistory == nil,"unheard draft became history")
        draft.heardText = "第一句。"
        try require(draft.forLocalHistory?.text == "第一句。" && draft.forLocalHistory?.isStreaming == false,"unheard paragraph survived")
        let visual = ChatMessage(isUser:false,text:"这幅图画好了。",sceneID:"moon",isInterrupted:true)
        try require(visual.forLocalHistory?.sceneID == "moon","interrupting caption audio erased the displayed picture")
    })]
}
