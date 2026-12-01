import Foundation

private final class DisconnectedInputReview: FakeModel {
    override func moderate(_ text: String) async throws -> Bool { throw URLError(.notConnectedToInternet) }
}
private final class RetryInputReview: FakeModel {
    var disconnected = true
    override func moderate(_ text: String) async throws -> Bool {
        if disconnected {
            disconnected = false
            throw URLError(.networkConnectionLost)
        }
        return try await super.moderate(text)
    }
}

@MainActor func conversationHistoryTestCases() -> [(String,@MainActor () async throws -> Void)] {
    func reopen(_ store:LocalStore) throws -> AppModel {
        AppModel(store:try LocalStore(url:store.url),keyProvider:{nil})
    }
    return [
        ("CH-010 retry reuses the submission and an approved failed turn reaches the next reply", {
            let store = try fixture(); defer { remove(store) }
            var settings = try store.settings(); settings.speaks = false; try store.setSettings(settings)
            let model = RetryInputReview([finish("纸船名叫松果灯。")])
            let app = AppModel(store:store,keyProvider:{"fixture"},modelFactory:{_ in model})
            let id = app.selectedConversationID, first = "我们给纸船取名松果灯。"
            app.send(first); try await backgroundWait { !app.busy }
            guard let initial = try store.messages(in:id).first else { throw PartnerError.message("TEST: failed review lost the submission") }
            try expect(!initial.contextApproved && app.draft == first,"failed review lost its draft")
            app.send(); try await backgroundWait { !app.busy }
            let retried = try store.messages(in:id)
            try expect(retried.filter(\.isUser).map(\.id) == [initial.id] && retried.first?.contextApproved == true,"retry duplicated its submission")

            let held = ControlledConversationModel()
            let cold = AppModel(store:try LocalStore(url:store.url),keyProvider:{"fixture"},modelFactory:{_ in held})
            defer { cold.cancel(); held.releaseAll() }
            cold.selectConversation(id)
            let approved = "纸船的船帆是银杏叶。"
            cold.send(approved); try await backgroundWait { held.requests.count == 1 }
            held.fail(0); try await backgroundWait { !cold.busy }
            guard let approvedMessage = try store.messages(in:id).last else { throw PartnerError.message("TEST: missing approved turn") }
            try expect(approvedMessage.contextApproved,"reviewed failed turn was not saved")
            cold.send(); try await backgroundWait { held.requests.count == 2 }
            try expect(held.requests[1].input.filter { $0["content"] as? String == approved }.count == 1
                       && cold.messages.filter { $0.isUser && $0.text == approved }.map(\.id) == [approvedMessage.id],
                       "an approved retry was sent twice or changed message ID")
            held.fail(1); try await backgroundWait { !cold.busy }
            cold.send("船帆是什么？"); try await backgroundWait { held.requests.count == 3 }
            try expect(held.requests[2].input.contains { $0["content"] as? String == approved },"next text turn lost the reviewed words in the same window")
            held.finish(2,"船帆是银杏叶。"); try await backgroundWait { !cold.busy }
        }),
        ("CH-011 an invitation survives reload while their personal identity stays off disk", {
            let store = try fixture(); defer { remove(store) }
            var settings = try store.settings(); settings.speaks = false; try store.setSettings(settings)
            let ordinary = "我叫小兔去森林玩"
            let model = FakeModel([finish("你想让小兔走哪条小路？"), finish("我们来给故事里的小兔取个名字。")])
            let app = AppModel(store:store,keyProvider:{"fixture"},modelFactory:{_ in model})
            app.send(ordinary); try await backgroundWait { !app.busy }
            let id = app.selectedConversationID
            for words in ["我叫小明","我的学校是青橙幼儿园","我的电话是 12345678900"] {
                app.send(words); try await backgroundWait { !app.busy }
            }
            let cold = try reopen(store); cold.selectConversation(id)
            try expect(cold.messages.filter(\.isUser).map(\.text) == [ordinary] && cold.conversationTitle == ordinary,"history lost ordinary speech or retained a disclosure")
        }),
        ("CH-005 send saves the child's words before the review task starts and a failed review stays local", {
            let store = try fixture(); defer { remove(store) }
            var settings = try store.settings(); settings.speaks = false; try store.setSettings(settings)
            let app = AppModel(store:store,keyProvider:{"fixture"},modelFactory:{_ in DisconnectedInputReview()})
            let words = "让纸船去看月亮吧"
            app.draft = words; app.send()
            let id = app.selectedConversationID
            let immediate = try LocalStore(url:store.url).messages(in:id)
            try expect(immediate.map(\.text) == [words] && immediate[0].isUser && !immediate[0].contextApproved, "words weren't durable on return from send")
            try await backgroundWait { !app.busy }
            try expect(!app.error.isEmpty && app.draft == words, "failure didn't preserve the retry draft")
            let follow = FakeModel([finish("我们聊风筝。")])
            let cold = AppModel(store:try LocalStore(url:store.url),keyProvider:{"fixture"},modelFactory:{_ in follow})
            cold.selectConversation(id)
            try expect(cold.messages.map(\.id) == immediate.map(\.id) && cold.messages.first?.speakerLabel == "我说" && follow.inputs.isEmpty,"restart lost or resent unconfirmed words")
            cold.send("我们聊聊风筝"); try await backgroundWait { !cold.busy }
            let sent = try jsonString(follow.inputs)
            let restored = try store.messages(in:id)
            try expect(!sent.contains(words) && restored.filter(\.isUser).map(\.text) == [words,"我们聊聊风筝"] && restored[1].contextApproved,"pending input was forwarded or approved input was duplicated")
        }),
        ("CH-005 cancelled submissions survive while protected words and the title of a rejected input do not", {
            let store = try fixture(); defer { remove(store) }
            var settings = try store.settings(); settings.speaks = false; try store.setSettings(settings)
            let model = FakeModel()
            model.moderation = { _ in false }
            let app = AppModel(store:store,keyProvider:{"fixture"},modelFactory:{_ in model})
            app.send("留给明天的小纸船"); let kept = app.selectedConversationID
            app.cancel(); app.newConversation()
            for text in ["我的真名是小红","我想自残"] {
                app.send(text)
                try expect(try store.messages(in:app.selectedConversationID).isEmpty,"sensitive text reached disk before review")
                try await backgroundWait { !app.busy }
                app.newConversation()
            }
            let denied = "测试里会驳回这一句"
            app.send(denied); let deniedID = app.selectedConversationID
            try await backgroundWait { !app.busy }
            let cold = try reopen(store); cold.selectConversation(kept)
            try expect(try store.messages(in:deniedID).isEmpty && !app.conversationTitle.contains(denied) && !cold.conversations.contains { $0.title.contains(denied) },"rejected input survived in a title or history")
            try expect(cold.conversationMessages.filter(\.isUser).map(\.text) == ["留给明天的小纸船"],"explicitly stopping the reply discarded or duplicated the submission")
        }),
        ("CH-008 existing 0.22.1 notes stay read-only and separate from automatic history", {
            let store = try fixture(); defer { remove(store) }
            var settings = try store.settings(); settings.speaks = false; try store.setSettings(settings)
            let book = Story(title:"蓝色的书",summary:"小蜗牛在石头上唱歌。")
            try store.saveStory(book)
            let id = UUID().uuidString, anchor = "archive:" + book.id
            let record = SavedConversation(id:id,navigationID:anchor,title:book.title,entry:.text,
                                           sortDate:book.conversationUpdatedAt,updatedAt:book.conversationUpdatedAt,
                                           linkedStoryID:book.id,associatedStoryIDs:[book.id],artworkIDs:[])
            let oldNote = ChatMessage(isUser:true,text:"以前手写的纸风车线索",source:"legacyNote",contextApproved:false)
            try store.saveConversation(record,messages:[ChatMessage(isUser:false,text:book.resumeText,source:"archive"),oldNote])
            let model = FakeModel([finish("小蜗牛唱起了歌。")])
            let app = AppModel(store:try LocalStore(url:store.url),keyProvider:{"fixture"},modelFactory:{_ in model})
            app.selectConversation(anchor)
            try expect(app.messages.last?.speakerLabel == "我的补记" && model.inputs.isEmpty,"old note was presented as spoken dialogue or opening made a request")
            app.send("小蜗牛唱什么歌"); try await backgroundWait { !app.busy }
            let saved = try store.messages(in:id)
            try expect(saved.map(\.id).contains(oldNote.id) && saved.first { $0.id == oldNote.id }?.text == oldNote.text,"autosave lost a previously saved note")
            try expect(!(try jsonString(model.inputs)).contains(oldNote.text) && (try store.conversations()).count == 1,"legacy note entered the prompt or created a second conversation")
        }),
        ("CH-007 old story and standalone art explain the missing original words", {
            let store = try fixture(); defer { remove(store) }
            let book = Story(title:"小兔的小船",summary:"小兔把纸船放进水里。")
            try store.saveStory(book)
            let art = StoryArtwork(storyID:"unlinked",title:"一艘纸船",storyText:"一艘绿色纸船。")
            try ArtworkArchive.save(art,data:artworkFixtureData()); defer { ArtworkArchive.remove(art) }
            let app = try reopen(store)
            try expect(app.legacyInputNotice == nil,"empty conversations displayed an old-history notice")
            app.selectConversation("archive:"+book.id)
            try expect(app.legacyInputNotice?.contains("没有保存你当时说的话") == true && !app.messages.contains(where:\.isUser),"old book implied a complete transcript or invented input")
            try await backgroundWait { app.conversations.contains { $0.id == "artwork:"+art.id } }
            app.selectConversation("artwork:"+art.id)
            try expect(app.legacyInputNotice?.contains("当时的对话原文") == true && (try store.conversations()).isEmpty,"old picture invented a transcript")
        }),
        ("CH-001 accepted text survives a cold open before the reply and after background artwork", {
            let store = try fixture(); defer { remove(store) }
            var settings = try store.settings(); settings.speaks = false; try store.setSettings(settings)
            let model = ControlledConversationModel()
            let app = AppModel(store:store,keyProvider:{"fixture"},modelFactory:{_ in model})
            defer { app.cancel(); model.releaseAll() }
            let question = "聊聊纸船吧"
            app.send(question)
            let id = app.selectedConversationID
            try await backgroundWait { model.requests.count == 1 }
            try await model.emit(0,"这只是流式草稿。")
            app.draft = "留在输入框里"
            let pending = try reopen(store)
            pending.selectConversation(id)
            try expect(pending.messages.map(\.text) == [question] && pending.messages[0].isUser && !pending.busy && pending.draft.isEmpty,"partial reply or draft was restored, or the submitted message was missing")
            model.finish(0,"纸船浮在水面上。")
            try await backgroundWait { !app.busy }
            app.send("请画一艘纸船")
            try await backgroundWait { model.artworkRequests.count == 1 }
            app.newConversation()
            app.send("聊聊小草")
            let other = app.selectedConversationID
            try await backgroundWait { model.requests.count == 2 }
            model.finish(1,"小草伸出绿叶。")
            let bytes = try artworkFixtureData()
            let subject = Story(title:"纸船",summary:"一艘纸船。")
            model.finishArtwork(0, GeneratedArtwork(data:bytes,caption:"一艘纸船在水上漂。",source:subject))
            try await backgroundWait { app.conversations.allSatisfy { !$0.isGenerating } }
            let cold = try reopen(store)
            cold.selectConversation(id)
            guard let art = cold.messages.last?.artwork else { throw PartnerError.message("TEST: standalone generated image disappeared") }
            defer { ArtworkArchive.remove(art) }
            try expect(art.conversationID == id && (try Data(contentsOf:art.url)) == bytes && (try store.stories()).isEmpty,"generated file or standalone ownership changed")
            try expect(cold.conversationMessages.map(\.isUser) == [true,false,true,false] && cold.messages[1].text == "纸船浮在水面上。","speaker order lost on relaunch")
            try expect(cold.conversations.map(\.id) == [other,id] && cold.thumbnailURL(for:cold.conversations[1]) == art.url,"cold sidebar order or cover changed")
            cold.selectConversation(other)
            try expect(cold.messages.map(\.text) == ["聊聊小草","小草伸出绿叶。"],"background reply or drawing leaked into the other conversation")
        }),
        ("CH-001 gallery, word cards and follow-up context survive a restart", {
            let store = try fixture(); defer { remove(store) }
            var settings = try store.settings(); settings.speaks = false; try store.setSettings(settings)
            let word = WordCard(hanzi:"雨伞",pinyin:"yǔ sǎn",english:"umbrella")
            let model = FakeModel([tools([call("show_word",["hanzi":word.hanzi,"pinyin":word.pinyin,"english":word.english])]),finish("小兔撑着橙色的伞。")])
            let app = AppModel(store:store,keyProvider:{"fixture"},modelFactory:{_ in model})
            app.send("看看图库里的《一把伞的旅行》，伞用英语怎么说")
            try await backgroundWait { !app.busy }
            let id = app.selectedConversationID
            let follow = FakeModel([finish("小兔和小刺猬在草地上。")])
            let cold = AppModel(store:try LocalStore(url:store.url),keyProvider:{"fixture"},modelFactory:{_ in follow})
            cold.selectConversation(id)
            try expect(cold.messages.last?.sceneID == "rain" && cold.messages.last?.word == word && cold.storySession.currentPictureID == "rain","gallery or word card missing")
            let previous = cold.messages.map(\.id)
            cold.send("它们在哪里"); try await backgroundWait { !cold.busy }
            let input = follow.inputs.first ?? []
            try expect(input.contains { $0["role"] as? String == "user" && ($0["content"] as? String)?.contains("一把伞的旅行") == true },"continuation lost the child's previous question")
            let again = try reopen(store); again.selectConversation(id)
            try expect(again.conversations.count == 1 && Array(again.messages.prefix(2)).map(\.id) == previous && again.messages.count == 4,"continuation replaced or duplicated the timeline")
        }),
        ("CH-001 protected and rejected input cannot leak through saved messages or titles", {
            let store = try fixture(); defer { remove(store) }
            var settings = try store.settings(); settings.speaks = false; try store.setSettings(settings)
            let model = FakeModel([finish("你好。")])
            let rejected = "这句测试需要拦下"
            model.moderation = { $0 != rejected }
            let app = AppModel(store:store,keyProvider:{"fixture"},modelFactory:{_ in model})
            for input in [rejected,"我的真名是小花"] {
                app.send(input); try await backgroundWait { !app.busy }
                try expect(try store.conversations().isEmpty,"blocked first input created a durable conversation")
            }
            app.send("我们聊风筝"); try await backgroundWait { !app.busy }
            let cold = try reopen(store); cold.selectConversation(app.selectedConversationID)
            try expect(cold.conversationTitle == "我们聊风筝" && cold.messages.filter(\.isUser).map(\.text) == ["我们聊风筝"],"a blocked utterance leaked through the title or transcript")
        }),
        ("CH-003 old books restore all their dated illustrations and unlinked artwork stays separate", {
            let store = try fixture(); defer { remove(store) }
            let book = Story(title:"蓝色故事书",summary:"莉莉打开了蓝色的书。")
            try store.saveStory(book)
            let a = StoryArtwork(storyID:book.id,title:"草地",storyText:"草地上有一只蜗牛。")
            let b = StoryArtwork(storyID:book.id,title:"蜗牛",storyText:"蜗牛背着一颗露珠。")
            let separate = StoryArtwork(storyID:"no-book",title:"独角兽",storyText:"独角兽坐在窗前。")
            let bytes = try artworkFixtureData()
            for (n,art) in [a,b,separate].enumerated() {
                try ArtworkArchive.save(art,data:bytes)
                try FileManager.default.setAttributes([.modificationDate:Date(timeIntervalSince1970:Double(100+n))],ofItemAtPath:art.url.path)
            }
            defer { for art in [a,b,separate] { ArtworkArchive.remove(art) } }
            var settings = try store.settings(); settings.speaks = false; try store.setSettings(settings)
            let fake = FakeModel([modern("我们一起看蜗牛。",narrative:false)])
            let app = AppModel(store:store,keyProvider:{"fixture"},modelFactory:{_ in fake})
            app.selectConversation("archive:"+book.id)
            try await backgroundWait { app.conversationMessages.count == 3 }
            let excerpt = app.conversationMessages[0]
            try expect(excerpt.source == "archive" && excerpt.text == book.resumeText && app.conversationMessages.compactMap { $0.artwork?.id } == [a.id,b.id],"wrong excerpt, ownership or painting order")
            try expect(try store.conversations().isEmpty && fake.inputs.isEmpty && !app.conversationMessages.contains(where:\.isUser),"reading old artwork invented a conversation or sent a request")
            let loneID = "artwork:" + separate.id
            app.selectConversation(loneID)
            try expect(app.conversationMessages.count == 1 && app.conversationMessages[0].artwork == separate && app.storySession.current == nil,"unlinked image was assigned to a book")
            app.selectConversation("archive:"+book.id)
            app.send("我们一起看看蜗牛吧"); try await backgroundWait { !app.busy }
            let cold = try reopen(store); cold.selectConversation("archive:"+book.id)
            try await backgroundWait { cold.conversationMessages.count == 5 }
            try expect(cold.conversationMessages.map(\.source) == ["archive","archivedArtwork","archivedArtwork","cloud","cloud"] && cold.conversationMessages.compactMap { $0.artwork?.id } == [a.id,b.id],"continuation replaced the old excerpt or duplicated its pictures")
            try expect(cold.conversations.filter { $0.storyID == book.id }.count == 1 && (try Data(contentsOf:a.url)) == bytes,"continuing an old book changed its original file or duplicated the row")
        }),
        ("CH-003 asking about an opened old picture restores its context with and without the original file", {
            let store = try fixture(); defer { remove(store) }
            var settings = try store.settings(); settings.speaks = false; try store.setSettings(settings)
            let art = StoryArtwork(storyID:"standalone",title:"纸熊的小帽子",storyText:"纸熊在木桥上。",caption:"纸熊戴着一顶蓝帽子。")
            let bytes = try artworkFixtureData()
            try ArtworkArchive.save(art,data:bytes); defer { ArtworkArchive.remove(art) }
            let question="这张画里的帽子是什么颜色？"
            let model=FakeModel([finish("我们来仔细看看。")])
            let app=AppModel(store:store,keyProvider:{"fixture"},modelFactory:{_ in model})
            let route="artwork:"+art.id
            try await backgroundWait { app.conversations.contains(where:{$0.id == route}) }
            app.selectConversation(route); app.send(question)
            try await backgroundWait { !app.busy }
            let withImage=try jsonString(model.inputs.first ?? [])
            try expect(withImage.contains("data:image") && withImage.contains(art.caption),"opening the original picture did not select it for an explicit question")
            let id=app.selectedConversationID
            try FileManager.default.removeItem(at:art.url)
            let fallback=FakeModel([finish("画的说明提到了蓝帽子。")])
            let cold=AppModel(store:try LocalStore(url:store.url),keyProvider:{"fixture"},modelFactory:{_ in fallback})
            cold.selectConversation(id); cold.send(question)
            try await backgroundWait { !cold.busy }
            let withoutImage=try jsonString(fallback.inputs.first ?? [])
            try expect(withoutImage.contains(art.caption) && !withoutImage.contains("data:image"),"a missing image lost its retained caption or sent nonexistent pixels")
        }),
        ("CH-003 a verified picture written just before quit returns to its exact owner", {
            let store = try fixture(); defer { remove(store) }
            var settings = try store.settings(); settings.speaks = false; try store.setSettings(settings)
            let model = ControlledConversationModel()
            let app = AppModel(store:store,keyProvider:{"fixture"},modelFactory:{_ in model})
            app.send("我们聊一聊蓝色的小船")
            let id = app.selectedConversationID
            try await backgroundWait { model.requests.count == 1 }
            let art = StoryArtwork(storyID:"picture-only",conversationID:id,title:"蓝色的小船",storyText:"小船漂在水上。")
            try ArtworkArchive.save(art,data:artworkFixtureData())
            defer { app.cancel(); model.releaseAll(); ArtworkArchive.remove(art) }
            let cold = try reopen(store); cold.selectConversation(id)
            try await backgroundWait { cold.conversationMessages.last?.artwork == art }
            try expect(cold.conversations.count == 1 && cold.messages.filter(\.isUser).count == 1,"recovering a verified picture created a second row or user turn")
            cold.deleteConversation(id)
            try expect(!FileManager.default.fileExists(atPath:art.url.path),"recovered file survived deletion of its conversation")
        }),
        ("CH-004 cold deletion preserves shared books and clear removes remaining history", {
            let store = try fixture(); defer { remove(store) }
            var settings = try store.settings(); settings.speaks = false; try store.setSettings(settings)
            let book = Story(title:"月亮船",summary:"月光下有一艘小船。")
            try store.saveStory(book)
            let read = tools([call("read_story",["id":book.id])])
            let answer = modern("我们找到了月亮船。",narrative:false)
            let fake = FakeIllustrator([read,answer,read,answer])
            let app = AppModel(store:store,keyProvider:{"fixture"},modelFactory:{_ in fake})
            app.send("请找回月亮船"); try await backgroundWait { !app.busy }
            let first = app.selectedConversationID
            app.send("帮我画一艘小船"); try await backgroundWait { !app.busy }
            guard let art = app.messages.last?.artwork else { throw PartnerError.message("TEST: missing drawing") }
            defer { ArtworkArchive.remove(art) }
            app.newConversation(); app.send("帮我找找月亮船"); try await backgroundWait { !app.busy }
            let other = app.selectedConversationID
            let cold = try reopen(store)
            cold.deleteConversation(first)
            let reopened = try reopen(store)
            try expect(try store.conversations().map(\.id) == [other] && store.stories().map(\.id) == [book.id] && !FileManager.default.fileExists(atPath:art.url.path),"deleting an unopened conversation lost the shared book or kept private records")
            reopened.selectConversation(other)
            try expect(reopened.messages.first?.text == "帮我找找月亮船","other transcript was erased")
            reopened.clearData()
            try expect(try reopen(store).conversations.isEmpty && store.messages(in:other).isEmpty,"cleared history came back")
        }),
        ("CH-004 bookmark rotation leaves its original illustration available", {
            let store = try fixture(); defer { remove(store) }
            let oldest = Story(title:"旧书",summary:"小猫趴在草地上。",updatedAt:"2000-01-01T00:00:00Z")
            try store.saveStory(oldest)
            let art = StoryArtwork(storyID:oldest.id,title:"草地",storyText:oldest.summary)
            try ArtworkArchive.save(art,data:artworkFixtureData()); defer { ArtworkArchive.remove(art) }
            for n in 0..<20 { try store.saveStory(Story(title:"新书\(n)",summary:"小兔坐在树下。")) }
            let cold = try reopen(store)
            try await backgroundWait { cold.conversations.contains { $0.id == "artwork:" + art.id } }
            cold.selectConversation("artwork:" + art.id)
            try expect(!cold.stories.contains(where:{ $0.id == oldest.id }) && cold.conversationMessages.first?.artwork == art,"bookmark rotation erased the saved picture")
        })
    ]
}
