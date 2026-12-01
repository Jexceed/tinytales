import Foundation
import os

private final class ReplyTransportFixture: URLProtocol {
    enum Result {
        case status(Int)
        case failure(URLError.Code)
    }
    static let result = OSAllocatedUnfairLock(initialState:Result.failure(.notConnectedToInternet))

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        switch Self.result.withLock({ $0 }) {
        case .status(let status):
            let response = HTTPURLResponse(url:request.url!,statusCode:status,httpVersion:nil,headerFields:["Content-Type":"application/json"])!
            client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
            client?.urlProtocol(self,didLoad:Data(#"{"error":{"code":"fixture_code","param":"model","message":"unused raw server text"}}"#.utf8))
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let code):
            client?.urlProtocol(self,didFailWithError:URLError(code))
        }
    }
    override func stopLoading() {}
}

@MainActor func conversationToolTestCases() -> [(String, @MainActor () async throws -> Void)] {
    [
        ("TL-006 using the last tool slot still permits a final reply without another action", {
            let store = try fixture(); defer { remove(store) }
            let model = FakeModel([tools((0..<8).map { _ in call("recall_memories") }), finish("我们聊聊小兔吧。")])
            let reply = try await CompanionEngine(store:store,model:model).turn("你记得什么？")
            try expect(model.toolPermissions == [true,false] && reply.reply.reply == "我们聊聊小兔吧。", "the model could start more work after exhausting its allowance")
        }),
        ("TL-006 a rejected oversized batch can still finish without action or side effects", {
            let store = try fixture(); defer { remove(store) }
            let candidate = call("propose_memory",["kind":"interest","text":"喜欢风筝","evidence":"我喜欢风筝"])
            let model = FakeModel([tools([candidate] + (0..<8).map { _ in call("recall_memories") }),modern("我们去看风筝吧。",narrative:false)])
            let result = try await CompanionEngine(store:store,model:model).turn("我喜欢风筝")
            try expect(model.toolPermissions == [true,false] && result.reply.reply == "我们去看风筝吧。","oversized batch blocked the final reply")
            try expect(result.activities.isEmpty && (try store.memories()).isEmpty,"part of the oversized batch executed")
            try expect(model.inputs[1].allSatisfy { $0["type"] as? String != "function_call" },"discarded calls were sent back as unfinished actions")
        }),
        ("TL-012 partial replies do not show a nonexistent photo upload option", {
            let store = try fixture(); defer { remove(store) }
            let model = FakeStreamingModel([modern("告诉我照片里有什么呀。",narrative:false)])
            model.pieces = ["小兔真可爱。","小兔真可爱。把小兔照片发给莉莉吧。"]
            let engine = CompanionEngine(store:store,model:model)
            var drafts: [String] = []
            engine.onDraft = { drafts.append($0) }
            _ = try await engine.turn("我有一张小兔子的照片")
            try expect(drafts.contains("小兔真可爱。") && !drafts.contains(where:{$0.contains("发给莉莉")}),"photo upload prompt appeared while streaming")
        }),
        ("TL-012 streaming HTTP errors and transport failures use safe localized responses", {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [ReplyTransportFixture.self]
            let client = OpenAIClient(key:"fixture",sessionConfiguration:configuration)
            var diagnostics: [(String,Int,String,String)] = []
            client.onAPIFailure = { diagnostics.append(($0,$1,$2,$3)) }
            for (status, hint) in [(401,"重新连接"),(403,"访问权限"),(429,"额度或频率")] {
                ReplyTransportFixture.result.withLock { $0 = .status(status) }
                do {
                    _ = try await client.respondStreaming(input:[],instructions:"",tools:[],allowTools:false) { _ in }
                    throw PartnerError.message("TEST: accepted an HTTP failure")
                } catch {
                    try expect(error.localizedDescription.contains(hint) && !error.localizedDescription.contains("unused raw"),"HTTP failure exposed the wrong message")
                }
            }
            try expect(diagnostics.map { $0.1 } == [401,403,429] && diagnostics.allSatisfy { $0.0 == "responses" && $0.2 == "fixture_code" && $0.3 == "model" },"streaming did not report safe HTTP diagnostics")
            let failures: [(URLError.Code, String)] = [(.notConnectedToInternet,"检查网络和代理"),(.timedOut,"等得有点久"),(.cancelled,"")]
            for (code, hint) in failures {
                ReplyTransportFixture.result.withLock { $0 = .failure(code) }
                for stream in [true,false] {
                    do {
                        if stream { _ = try await client.respondStreaming(input:[],instructions:"",tools:[],allowTools:false) { _ in } }
                        else { _ = try await client.speech("你好",voice:"shimmer") }
                        throw PartnerError.message("TEST: accepted a transport failure")
                    } catch {
                        if code == .cancelled { try expect(error is CancellationError,"cancellation became a visible error") }
                        else { try expect(error.localizedDescription.contains(hint),"transport error was not localized") }
                    }
                }
            }
        }),
        ("TL-001 disabled memory tools are absent and stale calls have no activity", {
            let store = try fixture(); defer { remove(store) }
            var settings = try store.settings()
            settings.memoryEnabled = false
            try store.setSettings(settings)
            let fake = FakeModel([tools([call("recall_memories"), call("propose_memory")]), finish("我们聊聊小猫吧。")])
            let reply = try await CompanionEngine(store: store, model: fake).turn("今天想聊小猫")
            try expect(fake.toolNames.count == 2 && fake.toolNames.allSatisfy { !$0.contains("propose_memory") && !$0.contains("recall_memories") && $0.contains("find_stories") }, "memory switch did not control the tool catalog")
            try expect(reply.activities.isEmpty && (try store.memories()).isEmpty, "disabled tools reported a memory action")
        }),
        ("TL-001 full and duplicate candidates leave the story and conversation usable", {
            let store = try fixture(); defer { remove(store) }
            for n in 0..<60 { try store.remember(Memory(kind: "word", text: "词语" + String(n), evidence: "练习词语")) }
            let args = ["kind":"word", "text":"贝壳", "evidence":"贝壳"]
            let fake = FakeModel([tools([call("propose_memory", args)]), modern("小兔拾起蓝贝壳。", state:"小兔拾起蓝贝壳。", title:"蓝贝壳")])
            let result = try await CompanionEngine(store:store, model:fake).turn("我们给贝壳编个故事吧。")
            try expect(result.reply.reply.contains("贝壳") && (try store.stories()).count == 1 && (try store.memories()).count == 60, "full memory lost a reply or a story")
            let toolkit = try PartnerTools(store:store, text:"练习词语")
            let duplicate = try toolkit.execute(name:"propose_memory", args:["kind":"word", "text":"词语0", "evidence":"练习词语"])
            try expect((duplicate.output as? [String:String])?["status"] == "already_recorded" && toolkit.stagedMemories.isEmpty, "duplicate claimed to create another candidate")
            try expect(!result.activities.contains { $0.contains("记忆") } && toolkit.activities.isEmpty, "an unwritten candidate reported success")
        }),
        ("TL-001 competing turns can fill the last memory slot before a story commits", {
            let store = try fixture(); defer { remove(store) }
            for n in 0..<59 { try store.remember(Memory(kind:"word", text:"词语" + String(n), evidence:"练习词语")) }
            let toolkit = try PartnerTools(store:store, text:"我喜欢贝壳")
            _ = try toolkit.execute(name:"propose_memory", args:["kind":"interest","text":"喜欢贝壳","evidence":"我喜欢贝壳"])
            _ = try toolkit.execute(name:"save_story", args:["fictional":true, "title":"蓝贝壳", "summary":"海獭捡到蓝贝壳。"])
            try store.remember(Memory(kind:"word", text:"月亮", evidence:"月亮"))
            try toolkit.commit(expectedRevision:store.revision)
            try expect((try store.stories()).count == 1 && !(try store.memories()).contains { $0.text == "喜欢贝壳" } && !toolkit.activities.contains { $0.contains("记忆") }, "late capacity change lost the story or claimed a memory write")
        }),
        ("TL-002 rejected word cards stay off screen and a corrected card completes the turn", {
            let store = try fixture(); defer { remove(store) }
            let valid = ["hanzi":"雨伞","pinyin":"yǔ sǎn","english":"umbrella"]
            var bad = [call("show_word", ["hanzi":"雨伞","pinyin":"card@example.invalid","english":"umbrella"])]
            for field in valid.keys {
                var empty = valid; empty[field] = "  "
                bad.append(call("show_word", empty))
            }
            let fake = FakeModel([tools(bad), tools([call("show_word", valid)]), finish("雨伞可以帮我们挡雨。")])
            let reply = try await CompanionEngine(store:store, model:fake).turn("给我看看雨伞的词卡。")
            let outputs = fake.inputs[1].filter { $0["type"] as? String == "function_call_output" }
            try expect(outputs.count == bad.count && outputs.allSatisfy { ($0["output"] as? String)?.contains("invalid_word_card") == true }, "malformed card was reported as shown")
            try expect(reply.word == WordCard(hanzi:"雨伞",pinyin:"yǔ sǎn",english:"umbrella") && reply.activities.count == 1, "corrected card did not reach the final reply")
        }),
        ("TL-003 artwork publication cannot commit unreviewed parallel tool writes", {
            let store = try fixture(); defer { remove(store) }
            let fake = FakeIllustrator([tools([
                call("save_story", ["title":"另一篇故事","summary":"小猫在窗边散步。","fictional":true]),
                call("illustrate_story"),
                call("propose_memory", ["kind":"interest","text":"喜欢火车","evidence":"喜欢火车"])
            ])])
            let result = try await CompanionEngine(store:store, model:fake).turn("我喜欢火车，整一张火车的画给我瞧瞧")
            guard let art = result.artwork else { throw PartnerError.message("TEST: no actual picture") }
            defer { ArtworkArchive.remove(art) }
            try expect(FileManager.default.fileExists(atPath:art.url.path) && result.activities.count == 1, "picture missing or an unrelated action reported")
            try expect((try store.stories()).isEmpty && (try store.memories()).isEmpty, "artwork bypassed the review of unrelated writes")
        }),
        ("TL-005 story lookup sees the latest correction before commit and never duplicates a book", {
            let store = try fixture(); defer { remove(store) }
            let old = Story(title:"小兔的红伞",summary:"小兔拿着红伞。")
            try store.saveStory(old)
            let session = StorySession(); session.current = old
            let toolkit = try PartnerTools(store:store, text:"把红伞改成蓝伞", session:session)
            _ = try toolkit.execute(name:"save_story", args:["id":old.id,"title":"小兔的蓝伞","summary":"小兔拿着蓝伞。","fictional":true])
            let read = try toolkit.execute(name:"read_story",args:["id":old.id]).output as? [String:String]
            let found = try toolkit.execute(name:"find_stories",args:["query":"蓝伞"]).output as? [[String:String]]
            let stale = try toolkit.execute(name:"find_stories",args:["query":"红伞"]).output as? [[String:String]]
            try expect(read?["summary"] == "小兔拿着蓝伞。" && found?.map { $0["id"] } == [old.id] && stale?.isEmpty == true, "lookup resurrected the old story")
            try expect(try store.stories() == [old] && session.current == old, "looking up a staged change wrote it before review")
        }),
        ("TL-007 co-created plot choices keep updating the active story bookmark while science questions do not overwrite it", {
            let store = try fixture(); defer { remove(store) }
            let session = StorySession()
            let t1 = try PartnerTools(store: store, text: "我们编一个小恐龙的故事", session: session)
            t1.prepareCheckpoint(PartnerReply(reply: "小恐龙豆豆走到小溪边。", suggestions: []))
            try t1.commit(expectedRevision: store.revision)
            let storyID = session.current?.id
            try expect(storyID != nil && (try store.stories()).count == 1, "initial story was not bookmarked")
            try expect(StoryIntent.continuesActiveStory("我们让豆豆去找种子吧",previous:session.current) && !StoryIntent.continuesActiveStory("我们明天去看牙",previous:session.current),"confused a shared plot choice with a personal plan")
            // Natural child co-creation without saying 'story' continues the same bookmark.
            let t2 = try PartnerTools(store: store, text: "让小恐龙用树枝搭一座小桥吧！", activeStory: storyID, session: session)
            t2.prepareCheckpoint(PartnerReply(reply: "豆豆搬来树枝搭好了小桥，走到了对岸。", suggestions: []))
            try t2.commit(expectedRevision: store.revision)
            try expect(session.current?.id == storyID && (try store.stories()).count == 1 && session.current?.summary.contains("搭好了小桥") == true, "co-created plot choice failed to update the story bookmark")
            // A real-world science question mid-session does not append science explanations into the fictional story.
            let t3 = try PartnerTools(store: store, text: "月亮为什么会发光？", activeStory: storyID, session: session)
            t3.prepareCheckpoint(PartnerReply(reply: "月亮反射太阳的光。", suggestions: []))
            try t3.commit(expectedRevision: store.revision)
            try expect(session.current?.summary.contains("反射太阳") == false, "science question polluted the fictional story bookmark")
        }),
        ("TL-008 open-ended inspiration prompts use bundled ContentLibrary and completed replies expose clickable suggestions", {
            let store = try fixture(); defer { remove(store) }
            var settings = PartnerSettings(); settings.speaks = false; try store.setSettings(settings)
            let replyWithSuggestions = ModelOutput(items: [], text: try jsonString(["reply": "我们一起给小熊编个故事吧。", "suggestions": ["去树屋看看", "找小萤火虫"], "narrative": true, "storyTitle": "小熊树屋", "storyState": "小熊坐在树屋里。"]))
            let nextReply = ModelOutput(items: [], text: try jsonString(["reply": "小熊推开树屋的木门。", "suggestions": [], "narrative": true, "storyTitle": "小熊树屋", "storyState": "小熊推开树屋木门。"]))
            let fake = FakeModel([replyWithSuggestions, nextReply])
            let app = AppModel(store: store, keyProvider: { "fixture" }, modelFactory: { _ in fake })
            app.send("我不知道聊什么，你帮我挑一个好玩的故事吧")
            try await backgroundWait { !app.busy }
            try expect(fake.prompts.first?.contains("<curated_inspirations>") == true, "open-ended inspiration request did not surface ContentLibrary ideas")
            try expect(ContentLibrary.inspirationReference(for: "讲小兔送苹果").isEmpty, "specific request unnecessarily injected random inspirations")
            try expect(app.activeSuggestions == ["去树屋看看", "找小萤火虫"], "completed assistant reply did not expose suggestions")
            app.chooseSuggestion("去树屋看看")
            try await backgroundWait { !app.busy && fake.inputs.count == 2 }
            try expect(app.messages.filter(\.isUser).map(\.text).last == "去树屋看看" && app.activeSuggestions.isEmpty, "choosing a suggestion did not advance the conversation")
        }),
        ("TL-009 pending memory count updates and simple approval preserves active conversations while edits reset context", {
            let store = try fixture(); defer { remove(store) }
            let model = ControlledConversationModel()
            var settings = PartnerSettings(); settings.speaks = false; try store.setSettings(settings)
            let app = AppModel(store: store, keyProvider: { "fixture" }, modelFactory: { _ in model })
            defer { app.newConversation(forgettingHistory: true); model.releaseAll() }
            var candidate = Memory(kind: "interest", text: "喜欢蓝色小火车", evidence: "我喜欢蓝色小火车")
            try store.remember(candidate); app.refresh()
            try expect(app.pendingCount == 1, "pending memory badge count missing")
            app.send("我们继续聊小海獭"); let activeID = app.selectedConversationID
            try await backgroundWait { model.requests.count == 1 }
            app.draft = "下一句想说的话"
            let revBefore = store.revision
            candidate.status = "approved"
            app.updateMemory(candidate)
            try expect(app.pendingCount == 0 && store.revision == revBefore, "simple approval did not clear pending badge or unexpectedly bumped revision")
            try expect(app.selectedConversationID == activeID && app.draft == "下一句想说的话" && app.conversations.first { $0.id == activeID }?.isGenerating == true, "approving a memory wiped active conversation or draft")
            model.finish(0, "小海獭浮上水面。")
            try await backgroundWait { !app.busy }
            // Editing an already approved memory's text DOES bump revision and resets conversations to prevent stale recall.
            candidate.text = "喜欢绿色小火车"
            app.updateMemory(candidate)
            try expect(store.revision > revBefore && !app.isConversationStarted, "editing memory text failed to reset stale conversation context")
        }),
        ("TL-011 action-led story choices continue active bookmarks, inspirations rotate, and no-op memory edits preserve conversations", {
            let story = Story(title: "小熊树屋", summary: "小熊绒绒坐在树屋里，窗外的小萤火虫正提着小灯。")
            try expect(StoryIntent.continuesActiveStory("去树屋看看", previous: story), "action-led story location choice missed")
            try expect(StoryIntent.continuesActiveStory("找小萤火虫", previous: story), "action-led story character choice missed")
            try expect(StoryIntent.continuesActiveStory("后来怎么样了", previous: story), "colloquial continuation missed")
            try expect(!StoryIntent.continuesActiveStory("去看牙", previous: story) && !StoryIntent.continuesActiveStory("明天去学校", previous: story), "personal outing leaked into story continuation")
            let first = ContentLibrary.inspirationReference(for: "不知道聊什么")
            let second = ContentLibrary.inspirationReference(for: "不知道聊什么")
            try expect(!first.isEmpty && !second.isEmpty && first != second, "repeated inspiration requests stayed stuck on one book")
            try expect(ContentLibrary.asksForInspiration("讲点什么好呢"), "natural inspiration prompt missed")
            let store = try fixture(); defer { remove(store) }
            let model = ControlledConversationModel()
            var settings = try store.settings(); settings.speaks = false; try store.setSettings(settings)
            let app = AppModel(store: store, keyProvider: { "fixture" }, modelFactory: { _ in model })
            defer { app.newConversation(forgettingHistory: true); model.releaseAll() }
            let approved = Memory(kind: "interest", text: " 喜欢蓝色小火车 ", evidence: "我喜欢蓝色小火车", status: "approved")
            try store.remember(approved); app.refresh()
            app.send("聊聊海獭"); let activeID = app.selectedConversationID
            try await backgroundWait { model.requests.count == 1 }
            let rev = store.revision
            var unchanged = approved
            unchanged.text = approved.text.trimmingCharacters(in:.whitespacesAndNewlines)
            try expect(app.updateMemory(unchanged) && store.revision == rev && app.selectedConversationID == activeID, "saving an unchanged memory wiped the active conversation")
            var blank = approved; blank.text = "   "
            try expect(!app.updateMemory(blank) && store.revision == rev && !app.error.isEmpty, "blank memory edit was accepted")
            let other = Memory(kind: "interest", text: "喜欢纸飞机 ", evidence: "我喜欢纸飞机", status: "approved")
            try store.remember(other)
            var duplicate = approved
            duplicate.text = "喜欢纸飞机"
            app.draft = "接着聊海獭"
            try expect(!app.updateMemory(duplicate) && app.error.contains("已经"), "duplicate edit reported success")
            try expect(store.revision == rev && app.busy && app.selectedConversationID == activeID && app.draft == "接着聊海獭", "failed edit discarded the live reply or draft")
            try expect(try store.memories().contains(approved), "duplicate edit replaced the original memory")
            model.finish(0, "海獭浮上水面。")
            try await backgroundWait { !app.busy }
        }),
        ("TL-011 an everyday action that shares a verb with the story leaves the bookmark intact", {
            let store = try fixture(); defer { remove(store) }
            let story = Story(title: "小熊的树屋", summary: "小熊走进花园，准备去看树屋里的萤火虫。远处有一家医院。")
            let session = StorySession()
            session.current = story
            try store.saveStory(story)
            for text in ["去看牙", "走进医院"] {
                let tools = try PartnerTools(store: store, text: text, activeStory: story.id, session: session)
                tools.prepareCheckpoint(PartnerReply(reply: "可以聊一聊你的安排。", suggestions: []))
                try tools.commit(expectedRevision: store.revision)
                try expect(session.current == story && (try store.stories()) == [story], "shared verb wrote an everyday plan into the story: " + text)
            }
        })
    ]
}
