import Foundation

@MainActor func classicalKnowledgePhoneTestCases()->[(String,@MainActor () async throws -> Void)] {
    func fixture(session: StorySession? = nil) async throws -> (RealtimeCall,TestWire) {
        let wire=TestWire()
        let connected=RealtimeCall(store:try phoneFixture(),wire:wire,audio:SilentCallAudio(),permission:{true},session:session,inputCommitDelay:0)
        try await connected.connect(history:[],microphone:false,greet:false)
        wire.emit(["type":"session.created"]);await settle();wire.emit(["type":"session.updated"]);await settle()
        return (connected,wire)
    }
    func response(_ wire:TestWire)->[String:Any] {wire.sent.last{$0["type"] as? String=="response.create"}?["response"] as? [String:Any] ?? [:]}
    return [
        ("AI-011 phone keeps idiom and animation questions out of the drawing path",{
            let (call,wire) = try await fixture(); defer { call.hangUp() }
            try await call.sendText("你知道画蛇添足吗")
            let idiom = response(wire)
            guard let tools = idiom["tools"] as? [[String:Any]] else { throw PartnerError.message("TEST: inherited unrestricted picture tools") }
            let names = tools.compactMap { $0["name"] as? String }
            try require(idiom["tool_choice"] as? [String:String] == nil && !names.contains("illustrate_story") && !names.contains("show_picture"),"idiom had a drawing tool")
            try require((idiom["instructions"] as? String)?.contains("idiom-hua-she-tian-zu") == true,"idiom missed the library")
            try await call.sendText("我想看动画片，还是请给我画一只兔子吧")
            try require((response(wire)["tool_choice"] as? [String:String])?["name"] == "illustrate_story","explicit change to drawing did not take effect")
        }),
        ("AI-012 a phone picture question supplies the currently restored picture",{
            let scene = Scene.all.first { $0.id == "rain" }
            guard let url = scene?.visionURL else { throw PartnerError.message("TEST: missing visual fixture") }
            let bytes = try Data(contentsOf:url)
            let art = StoryArtwork(storyID:UUID().uuidString,title:"旧雨伞",storyText:"小刺猬撑伞。",caption:"小刺猬撑着橙色的雨伞。")
            try ArtworkArchive.save(art,data:bytes)
            defer { ArtworkArchive.remove(art) }
            let session = StorySession()
            session.restoredArtwork = art
            let (call,wire) = try await fixture(session:session)
            defer { call.hangUp() }
            let first = wire.sent.count
            try await call.sendText("这张画里的雨伞是什么颜色？")
            let imageURL = "data:image/png;base64," + bytes.base64EncodedString()
            let visual = wire.sent.dropFirst(first).compactMap { $0["item"] as? [String:Any] }.first {
                ($0["content"] as? [[String:Any]])?.contains { $0["image_url"] as? String == imageURL } == true
            }
            guard let imageID = visual?["id"] as? String else { throw PartnerError.message("TEST: missing original image") }
            try require((response(wire)["instructions"] as? String)?.contains("橙色的雨伞") == true,"missing caption")
            let second = wire.sent.count
            try await call.sendText("我们聊聊小风筝")
            let nextTurn = Array(wire.sent.dropFirst(second))
            let unrelated = nextTurn.compactMap { $0["item"] as? [String:Any] }.compactMap { $0["content"] as? [[String:Any]] }.flatMap { $0 }
            try require(!unrelated.contains { $0["type"] as? String == "input_image" },"unrelated turn reattached the image")
            let removed = nextTurn.firstIndex { $0["type"] as? String == "conversation.item.delete" && $0["item_id"] as? String == imageID }
            let reply = nextTurn.firstIndex { $0["type"] as? String == "response.create" }
            guard let removed, let reply, removed < reply else { throw PartnerError.message("TEST: previous image stayed in the phone conversation") }
        }),
        ("CK-010 phone injects both requested Min Nong poems and ignores a fictional title",{
            let (call,wire) = try await fixture(); defer { call.hangUp() }
            try await call.sendText("背一下悯农其一和悯农其二")
            let prompt = response(wire)["instructions"] as? String ?? ""
            try require(prompt.contains("春种一粒粟") && prompt.contains("锄禾日当午"),"combined request lost a poem")
            try await call.sendText("我们给自己编一个叫《风》的故事吧")
            try require((response(wire)["instructions"] as? String)?.contains("poem-feng") != true,"fictional story pulled in a poem")
        }),
        ("CK-005 phone uses an uncertain poem reference without rewriting the user's words",{
            let (call,wire)=try await fixture();defer{call.hangUp()}
            try await call.sendText("我说的是许头望明月")
            let prompt=response(wire)["instructions"] as? String ?? ""
            try require(prompt.contains("possible_misheard_quote") && prompt.contains("举头望明月"),"phone lost the tentative poem reference")
            let input=wire.sent.compactMap{$0["item"] as? [String:Any]}.last{$0["role"] as? String=="user"}
            try require((input?["content"] as? [[String:Any]])?.first?["text"] as? String=="我说的是许头望明月","lookup silently rewrote the input")
        }),
        ("CK-004 phone text and transcribed requests receive references without leaking them to later turns",{
            let (call,wire)=try await fixture();defer{call.hangUp()}
            let session=wire.sent.first{$0["type"] as? String=="session.update"}?["session"] as? [String:Any] ?? [:]
            try require((session["instructions"] as? String ?? "").contains(ClassicalKnowledge.instructions),"phone rules differ from typed rules")
            try require((session["tools"] as? [[String:Any]] ?? []).contains{$0["name"] as? String=="lookup_classics"},"phone cannot use the knowledge tool")
            try await call.sendText("背一下静夜思")
            let prompt=response(wire)["instructions"] as? String ?? ""
            try require(prompt.contains("床前明月光") && prompt.contains(LilyPersona.description) && prompt.contains("电话交流"),"response references erased persona or call rules")
            try await call.sendText("你好")
            try require(response(wire)["instructions"]==nil,"the previous poem reference survived into another turn")
            wire.emit(["type":"input_audio_buffer.speech_started","item_id":"idiom"]);await settle()
            await wire.finishInput("idiom","给我解释拔苗助长")
            try require((response(wire)["instructions"] as? String ?? "").contains("公孙丑上"),"voice transcript did not use the same reference injection")
            try await call.sendText("讲一个关于植物的成语")
            try require((response(wire)["instructions"] as? String ?? "").contains("idiom-ya-miao-zhu-zhang"),"phone topic lookup still depended on model query wording")
        }),
        ("CK-004 phone function calls return curated text and provenance through the realtime wire",{
            let (call,wire)=try await fixture();defer{call.hangUp()}
            try await call.sendText("讲一首关于春天的诗")
            wire.emit(["type":"response.created","response":["id":"lookup-response"]]);await settle()
            wire.emit(["type":"response.done","response":["id":"lookup-response","status":"completed","output":[["type":"function_call","name":"lookup_classics","call_id":"lookup-1","arguments":"{\"query\":\"春天\",\"kind\":\"poem\"}"]]]]);await settle()
            try await waitFor({wire.sent.contains{($0["item"] as? [String:Any])?["call_id"] as? String=="lookup-1"}},seconds:1)
            let output=wire.sent.compactMap{$0["item"] as? [String:Any]}.first{$0["call_id"] as? String=="lookup-1"}?["output"] as? String ?? ""
            try require(output.contains("春眠不觉晓") && output.contains("孟浩然") && output.contains("KS1_08.pdf"),"realtime tool omitted the checked source")
            try require(wire.sent.filter{$0["type"] as? String=="response.create"}.count==2,"lookup did not continue the same reply")
        })
    ]
}
