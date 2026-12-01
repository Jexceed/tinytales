import Foundation

@MainActor func backgroundConversationPhoneTestCases() -> [(String,@MainActor () async throws -> Void)] {
    [("BG-009 dial waits for the current reply and failing permission preserves the welcome state", {
        let store=try phoneFixture(),model=ControlledConversationModel(),wire=TestWire()
        var settings=try store.settings(); settings.speaks=false; try store.setSettings(settings)
        var allowed=false
        let app=AppModel(store:store,keyProvider:{"fixture"},modelFactory:{_ in model},callFactory:{store,_,voice,session in
            RealtimeCall(store:store,wire:wire,audio:SilentCallAudio(),permission:{allowed},voice:voice,session:session,inputCommitDelay:0)
        })
        defer { app.cancel(); model.releaseAll(); try? FileManager.default.removeItem(at:store.url.deletingLastPathComponent()) }
        app.send("请说说彩虹"); try await backgroundWait { model.requests.count == 1 }
        app.toggleCall()
        try require(!app.canToggleCall && app.busy && !app.inCall && wire.connections == 0,"dial cancelled a text task or opened a second task in its conversation")
        model.finish(0,"雨后有时能看见彩虹。"); try await backgroundWait { !app.busy }
        app.newConversation()
        let blank=app.selectedConversationID
        app.draft="我想先写下来"
        app.toggleCall(); try await backgroundWait { !app.inCall }
        try require(app.selectedConversationID == blank && app.entryOrigin == .text && app.showsOpeningOptions && app.draft == "我想先写下来","permission denial consumed the welcome or unsent draft")
        allowed=true
        app.toggleCall(); try await backgroundWait { wire.connections == 1 }
        try require(app.entryOrigin == .text,"dial changed the entry before the handshake")
        wire.emit(["type":"session.created"]); await settle()
        wire.emit(["type":"session.updated"]); try await backgroundWait { app.entryOrigin == .voice }
        try require(app.draft == "我想先写下来" && !app.showsOpeningOptions,"connected call consumed the unsent draft or retained starter suggestions")
    }),
    ("BG-007 rejecting a pending memory keeps a background reply and the active call", {
        let store=try phoneFixture(),model=ControlledConversationModel(),wire=TestWire(),audio=SilentCallAudio()
        try store.remember(Memory(kind:"interest",text:"喜欢折纸船",evidence:"我喜欢折纸船"))
        let app=AppModel(store:store,keyProvider:{"fixture"},modelFactory:{_ in model},callFactory:{store,_,voice,session in
            RealtimeCall(store:store,wire:wire,audio:audio,permission:{true},voice:voice,session:session,inputCommitDelay:0)
        })
        defer { app.cancel(); model.releaseAll(); try? FileManager.default.removeItem(at:store.url.deletingLastPathComponent()) }
        app.send("我们聊聊云朵")
        let original=app.selectedConversationID
        try await backgroundWait { model.requests.count == 1 }
        app.newConversation(); app.draft="这一句还没发"
        let active=app.selectedConversationID
        app.toggleCall(); try await backgroundWait { wire.connections == 1 }
        wire.emit(["type":"session.created"]); await settle(); wire.emit(["type":"session.updated"]); await settle()
        let revision=store.revision, stops=audio.stops
        guard let pending=app.memories.first else { throw PartnerError.message("TEST: missing pending memory") }
        app.removeMemory(pending)
        try require(app.memories.isEmpty && store.revision == revision && app.selectedConversationID == active && app.inCall,
                    "rejecting a pending memory invalidated context or the call")
        try require(app.draft == "这一句还没发" && audio.stops == stops && app.conversations.first(where:{$0.id == original})?.isGenerating == true,
                    "rejecting a pending memory lost a draft or a pending reply")
        model.finish(0,"云朵里有很多小水滴。")
        try await backgroundWait { app.conversations.first(where:{$0.id == original})?.isGenerating == false }
        app.toggleCall(); app.selectConversation(original)
        try require(app.messages.last?.text == "云朵里有很多小水滴。","unrelated reply was lost after rejecting a pending memory")
    }),
    ("BG-007 background completion stays silent and cannot disturb another conversation's call", {
        let store=try phoneFixture(),model=ControlledConversationModel(),wire=TestWire(),audio=SilentCallAudio()
        var spoken:[String]=[]
        let app=AppModel(store:store,keyProvider:{"fixture"},modelFactory:{_ in model},callFactory:{store,_,voice,session in
            RealtimeCall(store:store,wire:wire,audio:audio,permission:{true},voice:voice,session:session,inputCommitDelay:0)
        },replySpeaker:{spoken.append($0)})
        defer{app.newConversation(forgettingHistory:true);model.releaseAll();try? FileManager.default.removeItem(at:store.url.deletingLastPathComponent())}
        app.send("一起看看彩虹");let original=app.selectedConversationID
        try await backgroundWait{model.requests.count == 1}
        app.newConversation();let calling=app.selectedConversationID
        app.toggleCall();await settle();wire.emit(["type":"session.created"]);await settle();wire.emit(["type":"session.updated"]);await settle()
        let stops=audio.stops
        try await model.emit(0,"彩虹有许多颜色。")
        model.finish(0,"雨后的天空出现一道彩虹。")
        try await backgroundWait{app.conversations.first{$0.id == original}?.isGenerating == false}
        try require(app.selectedConversationID == calling && app.inCall && audio.stops == stops && !wire.closed,"background result ended or replaced the active call")
        try require(spoken.isEmpty && !app.voice.preparing && !app.messages.contains{$0.text.contains("彩虹")},"hidden reply spoke or appeared inside the call")
        app.selectConversation(original)
        try require(app.selectedConversationID == calling,"active call navigation rule was bypassed")
        app.toggleCall();await settle();app.selectConversation(original)
        try require(app.messages.last?.text == "雨后的天空出现一道彩虹。" && spoken.isEmpty && !app.inCall,"returning lost or automatically replayed the hidden reply")
        app.send("再聊聊彩虹");try await backgroundWait{model.requests.count == 2}
        model.finish(1,"我们再看看彩虹的颜色。")
        try await backgroundWait{!app.busy}
        try require(spoken == ["我们再看看彩虹的颜色。"],"visible completion no longer respects automatic narration")
    })]
}
