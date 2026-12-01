import Foundation
import AppKit

func artworkFixtureData(jpeg: Bool = false) throws -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:32,pixelsHigh:24,bitsPerSample:8,samplesPerPixel:3,hasAlpha:false,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    for y in 0..<24 { for x in 0..<32 { bitmap.setColor(.orange,atX:x,y:y) } }
    return bitmap.representation(using:jpeg ? .jpeg : .png,properties:[:])!
}
func artworkResponse(_ value: [String: Any]) throws -> [String: Any] {
    ["status":"completed", "output":[["type":"message","content":[["type":"output_text","text":try jsonString(value)]]]]]
}
let trainArtworkPlan: [String: Any] = ["ready":true,"sameStory":false,"title":"唱歌的小火车","source":"一辆红色小火车唱着歌经过小桥，桥下是明亮平静的河水。","scene":"One small red steam train with a smiling face crossing one stone bridge above a calm reflective river, warm morning light."]

@MainActor func artworkTestCases() -> [(String, @MainActor () async throws -> Void)] {
    [
        ("AI-011 non-picture uses of drawing words cannot start a drawing or gallery lookup", {
            let store = try fixture(); defer { remove(store) }
            for text in ["你知道画蛇添足吗", "给我讲一个画蛇添足的故事", "我想看动画片", "你喜欢看动画片吗", "我想看地图", "我把画弄丢了"] {
                let model = FakeIllustrator([tools([call("illustrate_story"),call("show_picture",["id":"rain"])]),modern("我们可以聊聊这个。",narrative:false)])
                var galleryReads = 0
                let engine = CompanionEngine(store:store,model:model,image:{ _ in galleryReads += 1; return Data([1]) })
                let reply = try await engine.turn(text)
                try expect(reply.artwork == nil && reply.sceneID == nil && model.illustrationRequests.isEmpty && galleryReads == 0, "misread image intent: " + text)
            }
            try expect(PictureRequest("我想看动画片，还是请给我画一只兔子吧") == .drawing, "explicit correction was lost")
            try expect(PictureRequest("请把刚才的兔子画出来") == .drawing, "explicit action was lost")
        }),
        ("AI-012 restored art travels only with a picture question and missing data has an honest fallback", {
            let store = try fixture(); defer { remove(store) }
            let bytes = try artworkFixtureData(jpeg:true)
            let art = StoryArtwork(storyID:UUID().uuidString,title:"戴帽子的小熊",storyText:"小熊在公园",caption:"小熊戴了一顶蓝帽子。",fileExtension:"jpg")
            try ArtworkArchive.save(art,data:bytes)
            defer { ArtworkArchive.remove(art) }
            let model = FakeModel((0..<3).map { _ in modern("我们一起看一看。",narrative:false) })
            let engine = CompanionEngine(store:store,model:model)
            engine.session.restoredArtwork = art
            _ = try await engine.turn("这张画的帽子是什么颜色？")
            _ = try await engine.turn("我们聊聊风筝吧。")
            try FileManager.default.removeItem(at:art.url)
            _ = try await engine.turn("这幅画里是谁？")

            func visualInput(_ request: Int) -> [[String:String]] {
                model.inputs[request].compactMap { $0["content"] as? [[String:String]] }.flatMap { $0 }
            }
            try expect(visualInput(0).contains { $0["image_url"] == "data:image/jpeg;base64," + bytes.base64EncodedString() }, "request did not attach the archived pixels")
            try expect(visualInput(0).contains { $0["text"]?.contains("蓝帽子") == true }, "request did not include the archived caption")
            try expect(visualInput(1).isEmpty, "unrelated conversation reattached or serialized a prior picture")
            try expect(visualInput(2).count == 1 && visualInput(2)[0]["text"]?.contains("原图不可用") == true, "missing picture claimed available vision")
        }),
        ("AI-013 clearing local data removes artwork without a valid index", {
            let store = try fixture(); defer { remove(store) }
            let original = ArtworkArchive.directory
            let directory = store.url.deletingLastPathComponent().appendingPathComponent("artwork",isDirectory:true)
            ArtworkArchive.directory = directory
            defer { ArtworkArchive.directory = original }
            let complete = StoryArtwork(storyID:UUID().uuidString,title:"小熊",storyText:"小熊在看书。")
            let bytes = try artworkFixtureData()
            try ArtworkArchive.save(complete,data:bytes)
            let orphan = directory.appendingPathComponent(UUID().uuidString + ".png")
            let corruptID = UUID().uuidString
            let brokenImage = directory.appendingPathComponent(corruptID + ".jpg")
            let brokenIndex = directory.appendingPathComponent(corruptID + ".json")
            let unrelated = directory.appendingPathComponent("example.txt")
            try bytes.write(to:orphan)
            try bytes.write(to:brokenImage)
            try Data("incomplete".utf8).write(to:brokenIndex)
            try Data("unmanaged".utf8).write(to:unrelated)
            try store.clear()
            let files = try FileManager.default.contentsOfDirectory(atPath:directory.path)
            try expect(files == ["example.txt"],"clearing kept orphan artwork or removed unmanaged files")
        }),
        ("AI-009 declining pictures or discussing drawing never opens an image even on a tool call", {
            let store = try fixture(); defer { remove(store) }
            for text in ["不想看图库里的《一颗种子的愿望》了，聊聊种子吧。","你会画画吗？","给我画一张图片这句话是什么意思？","先别给我看图。","画一只狐狸，算了不画了。","什么是插画？"] {
                let model = FakeIllustrator([tools([call("show_picture",["id":"seed"]),call("illustrate_story")]),finish("我们一起聊聊吧。")])
                var reads = 0
                let reply = try await CompanionEngine(store:store,model:model,image:{ _ in reads += 1; return Data([1]) }).turn(text)
                try expect(reply.sceneID == nil && reply.artwork == nil && reads == 0 && model.illustrationRequests.isEmpty, "requested no image: " + text)
            }
        }),
        ("AI-009 observing a familiar library subject uses the actual picture and answers the question", {
            let store = try fixture(); defer { remove(store) }
            let model = FakeIllustrator([modern("小兔撑着伞，小刺猬站在它旁边。",narrative:false)])
            let engine = CompanionEngine(store:store,model:model,image:{ _ in Data([1]) })
            let reply = try await engine.turn("我想看看下雨的画，告诉我画里的小动物正在做什么。")
            try expect(reply.sceneID == "rain" && reply.reply.reply == "小兔撑着伞，小刺猬站在它旁边。" && model.illustrationRequests.isEmpty, "picture observation ran generation or discarded the answer")
            try expect(StoryIntent.illustration("请画一张下雨的画，告诉我画里的小动物在做什么。"), "an explicit drawing request fell back to the gallery")
        }),
        ("AI-009 a replacement selects the requested gallery work or the new drawing", {
            let store = try fixture(); defer { remove(store) }
            let model = FakeIllustrator([tools([call("illustrate_story")]),finish("我看到了小熊。")])
            let engine = CompanionEngine(store:store,model:model,image:{ _ in Data([1]) })
            let reply = try await engine.turn("不看《朋友共用一把伞》这幅图了，打开图库里的《一颗种子的愿望》。")
            try expect(reply.sceneID == "seed" && reply.artwork == nil && model.illustrationRequests.isEmpty, "substituted an unrequested picture")
            let drawn = try await engine.turn("不要看图库里的《一颗种子的愿望》，请给我画一只小狐狸。")
            guard let art = drawn.artwork else { throw PartnerError.message("TEST: correction to new drawing was lost") }
            defer { ArtworkArchive.remove(art) }
            try expect(drawn.sceneID == nil && model.illustrationRequests.count == 1, "a declined gallery overrode the new request")
        }),
        ("AI-008 first drawing still works after welcome idle time and invalid empty input", {
            let store=try fixture();defer{remove(store)}
            var clock=Date(timeIntervalSince1970:1000)
            let fake=FakeIllustrator([]),engine=CompanionEngine(store:store,model:fake,now:{clock})
            clock=clock.addingTimeInterval(7200)
            do {_ = try await engine.turn("   ");throw PartnerError.message("TEST: empty input accepted")}
            catch {try expect(!error.localizedDescription.contains("TEST:"),"empty input accepted")}
            clock=clock.addingTimeInterval(7200)
            let result=try await engine.turn("画一辆红色小火车")
            guard let art=result.artwork else{throw PartnerError.message("TEST: idle welcome blocked drawing")};defer{ArtworkArchive.remove(art)}
            try expect(fake.illustrationRequests.count == 1,"first drawing never started")
        }),
        ("AI-008 an active session retains its deadline and reset starts a new idle session", {
            let store=try fixture();defer{remove(store)}
            var settings=try store.settings();settings.sessionMinutes=5;try store.setSettings(settings)
            var clock=Date(timeIntervalSince1970:1000)
            let fake=FakeModel([finish("你好。"),finish("又见面啦。")]),engine=CompanionEngine(store:store,model:fake,now:{clock})
            _ = try await engine.turn("你好")
            clock=clock.addingTimeInterval(301)
            do {_ = try await engine.turn("再聊聊");throw PartnerError.message("TEST: active deadline lost")}
            catch {try expect(!error.localizedDescription.contains("TEST:"),"expired session was silently extended")}
            try expect(fake.inputs.count == 1,"expired request reached the model")
            engine.reset();clock=clock.addingTimeInterval(7200)
            _ = try await engine.turn("你好")
            try expect(fake.inputs.count == 2,"reset session expired before first input")
        }),
        ("AI-001 colloquial drawing requests are recognized without confusing fictional actions", {
            for text in ["我说你画图吧，还是我要看一张图。","你画图吧","不要画小兔，画一辆红色小火车","画个小火车","生成一张图","我想看一张小火车的图片","把刚才的小火车画出来","我要看一张图"] {
                try expect(StoryIntent.illustration(text),"missed request: " + text)
            }
            for text in ["不要画图，继续讲","我喜欢画画","教我怎么画小兔","给我画一张图片这句话是什么意思？","我们一起编一个故事，小兔画一张小地图。","给纸船再画个朋友，然后接着讲故事。","我想看图库里的《森林里的小种子》这张图片。"] {
                try expect(!StoryIntent.illustration(text),"false drawing request: " + text)
            }
        }),
        ("AI-001 model-selected drawing is not restricted to local keyword matches", {
            let store=try fixture();defer{remove(store)}
            let fake=FakeIllustrator([tools([call("illustrate_story")])])
            let engine=CompanionEngine(store:store,model:fake)
            let result=try await engine.turn("整一张会唱歌的小火车的画给我瞧瞧")
            guard let art=result.artwork else {throw PartnerError.message("TEST: semantic drawing was blocked")};defer{ArtworkArchive.remove(art)}
            try expect(fake.illustrationRequests.count == 1 && fake.inputs.count == 1,"model tool path failed or needed a redundant reply")
        }),
        ("AI-002 typed drawing uses recent dialogue without requiring a saved story", {
            let store = try fixture(); defer { remove(store) }
            let fake = FakeIllustrator([]), engine = CompanionEngine(store:store,model:fake)
            engine.seedHistory([["role":"user","content":"会唱歌的小火车"],["role":"assistant","content":"小火车唱着歌，稳稳走过小桥，桥下的水像镜子。"]])
            let result = try await engine.turn("我说你画图吧，还是我要看一张图。")
            guard let art = result.artwork else { throw PartnerError.message("TEST: missing art") }; defer { ArtworkArchive.remove(art) }
            try expect(fake.illustrationRequests.count == 1 && fake.inputs.isEmpty,"drawing depended on an extra chat completion")
            try expect(fake.illustrationRequests[0].dialogue.contains { $0["text"]?.contains("像镜子") == true },"lost recent scene")
            try expect(try store.stories().isEmpty,"drawing required an invented story archive")
        }),
        ("AI-003 a new subject supersedes an unrelated story and only resolved artwork metadata is stored", {
            let png = try artworkFixtureData(), old = Story(title:"小兔",summary:"小兔在森林捡萝卜。")
            var planningInput = ""
            let client = OpenAIClient(key:"fixture",testTransport:{path,body in
                if path == "images/generations" { return ["data":[["b64_json":png.base64EncodedString()]]] }
                if (body["input"] as? String) != nil { planningInput = body["input"] as? String ?? ""; return try artworkResponse(trainArtworkPlan) }
                return try artworkResponse(["matches":true,"duplicated_character":false,"caption":"红色小火车正在过桥。"])
            })
            let generated = try await client.illustrate(IllustrationRequest(text:"不要画刚才的小兔，画一辆红色小火车",story:old))
            try expect(planningInput.contains("红色小火车") && planningInput.contains("currentStory"),"resolver lost source precedence")
            try expect(generated.source?.id != old.id && generated.source?.summary.contains("小火车") == true && generated.source?.summary.contains("小兔") == false,"old world persisted in new art")
        }),
        ("AI-003 no subject produces a short clarification without generating a fabricated image", {
            var images = 0
            let client = OpenAIClient(key:"fixture",testTransport:{path,_ in
                if path == "images/generations" { images += 1 }
                return try artworkResponse(["ready":false,"sameStory":false,"title":"","source":"","scene":""])
            })
            do { _ = try await client.illustrate(IllustrationRequest(text:"画刚才那个",story:nil)); throw PartnerError.message("TEST: fabricated subject") }
            catch { try expect(!error.localizedDescription.contains("TEST:") && !error.localizedDescription.contains("保存"),"wrong clarification") }
            try expect(images == 0,"paid image request without subject")
        }),
        ("AI-002 an existing story gets one grounded planning recheck before asking for its subject again",{
            let png=try artworkFixtureData();var plans=0,images=0
            let client=OpenAIClient(key:"fixture",testTransport:{path,body in
                if path=="images/generations" {images+=1;return ["data":[["b64_json":png.base64EncodedString()]]]}
                if body["input"] is String {
                    plans+=1
                    if plans==1 {return try artworkResponse(["ready":false,"sameStory":false,"title":"","source":"","scene":""])}
                    try expect((body["input"] as? String)?.contains("小火车") == true,"recheck lost its actual source")
                    return try artworkResponse(trainArtworkPlan)
                }
                return try artworkResponse(["matches":true,"duplicated_character":false,"caption":"小火车在桥上。"])
            })
            _=try await client.illustrate(IllustrationRequest(text:"给我画一张图片",story:Story(title:"小火车",summary:"红色小火车走过一座石桥。")))
            try expect(plans==2 && images==1,"grounded retry was missing or paid for a duplicate image")
        }),
        ("AI-003 an unresolved planning recheck remains bounded and never fabricates an image",{
            var plans=0,images=0
            let client=OpenAIClient(key:"fixture",testTransport:{path,_ in
                if path=="images/generations"{images+=1};plans+=1
                return try artworkResponse(["ready":false,"sameStory":false,"title":"","source":"","scene":""])
            })
            do {_=try await client.illustrate(IllustrationRequest(text:"画那个还没说清楚的东西",story:Story(title:"旧故事",summary:"小猫在树下。")));throw PartnerError.message("TEST: fabricated missing subject")}
            catch{try expect(!error.localizedDescription.contains("TEST:"),"recheck forced an unsupported scene")}
            try expect(plans==2 && images==0,"planning retries were unbounded or generated without a subject")
        }),
        ("AI-004 duplicate tool calls reuse the same generation and cancellation publishes nothing", {
            let store = try fixture(); defer { remove(store) }
            let fake = FakeIllustrator([])
            let toolkit = try PartnerTools(store:store,text:"画一辆小火车",illustrator:{try await fake.illustrate($0)})
            _ = try await toolkit.perform(name:"illustrate_story",args:[:])
            let first = toolkit.selectedArtwork
            _ = try await toolkit.perform(name:"illustrate_story",args:[:])
            try expect(fake.illustrationRequests.count == 1 && toolkit.selectedArtwork == first,"duplicate generation")
            fake.illustrationDelay = 1_000_000_000
            let pending = try PartnerTools(store:store,text:"画一只小猫",illustrator:{try await fake.illustrate($0)})
            let task = Task { try await pending.perform(name:"illustrate_story",args:[:]) }
            try await Task.sleep(nanoseconds:20_000_000); task.cancel()
            do { _ = try await task.value; throw PartnerError.message("TEST: cancellation ignored") }
            catch { try expect(error is CancellationError,"cancellation not propagated") }
            try expect(pending.selectedArtwork == nil,"cancelled art was selected")
        }),
        ("AI-005 JPEG artwork is decodable and legacy PNG metadata still opens", {
            let bytes = try artworkFixtureData(jpeg:true)
            let art = StoryArtwork(storyID:"fixture",title:"小火车",storyText:"小火车过桥",caption:"小火车过桥。",fileExtension:"jpg")
            try ArtworkArchive.save(art,data:bytes); defer { ArtworkArchive.remove(art) }
            try expect(art.url.pathExtension == "jpg" && NSImage(contentsOf:art.url) != nil,"JPEG did not render")
            let old = try JSONDecoder().decode(StoryArtwork.self,from:JSONSerialization.data(withJSONObject:["id":UUID().uuidString,"storyID":"old","title":"旧画","storyText":"旧画内容","caption":"旧画"] ))
            try expect(old.url.pathExtension == "png","old picture migration failed")
        }),
        ("AI-006 generation uses refined settings and repairs a concrete mismatch only once", {
            let bytes = try artworkFixtureData(jpeg:true)
            var imageBodies:[[String:Any]] = [],reviews=0
            let client = OpenAIClient(key:"fixture",testTransport:{path,body in
                if path == "images/generations" { imageBodies.append(body);return ["data":[["b64_json":bytes.base64EncodedString()]]] }
                if body["input"] is String { return try artworkResponse(trainArtworkPlan) }
                reviews += 1
                return try artworkResponse(["matches":reviews > 1,"duplicated_character":reviews == 1,"caption":reviews == 1 ? "同一辆小火车被重复画了两次，只保留一辆。" : "小火车在桥上。"])
            })
            let art = try await client.illustrate(IllustrationRequest(text:"画小火车",story:nil))
            try expect(imageBodies.count == 2 && reviews == 2 && art.fileExtension == "jpg","repair or JPEG failed")
            try expect(imageBodies[1]["size"] as? String == "1536x1024" && imageBodies[1]["output_compression"] as? Int == 90,"wrong quality profile")
            try expect((imageBodies[1]["prompt"] as? String)?.contains("只保留一辆") == true,"repair omitted concrete issue")
        }),
        ("AI-006 commentary and repeated JSON use the final valid structured result", {
            let first = try jsonString(["ready":false,"scene":"old {scene}"])
            let last = try jsonString(trainArtworkPlan)
            let parsed = try artworkObject(first + "\nDraft correction outside JSON.\n```json\n" + last + "\n```")
            try expect(parsed["ready"] as? Bool == true && parsed["title"] as? String == "唱歌的小火车","used commentary or obsolete object")
            do {_ = try artworkObject("not an object");throw PartnerError.message("TEST: non JSON accepted")}
            catch {try expect(!error.localizedDescription.contains("TEST:"),"invalid JSON accepted")}
        }),
        ("AI-006 repeated mismatch and malformed images fail without false success", {
            let bytes = try artworkFixtureData();var images=0
            let client = OpenAIClient(key:"fixture",testTransport:{path,body in
                if path == "images/generations" {images += 1;return ["data":[["b64_json":bytes.base64EncodedString()]]]}
                if body["input"] is String {return try artworkResponse(trainArtworkPlan)}
                return try artworkResponse(["matches":false,"duplicated_character":true,"caption":"小火车重复出现。"])
            })
            do {_ = try await client.illustrate(IllustrationRequest(text:"画小火车",story:nil));throw PartnerError.message("TEST: invalid art published")}
            catch {try expect(!error.localizedDescription.contains("TEST:"),"wrong image accepted")}
            try expect(images == 2,"unbounded paid retry")
        }),
        ("AI-007 progress is visible before a slow render and remains cancellable", {
            var progress:[String]=[],renderStarted=false
            let client = OpenAIClient(key:"fixture",testTransport:{path,_ in
                if path == "images/generations" {renderStarted=true;try expect(!progress.isEmpty,"no progress before rendering");try await Task.sleep(nanoseconds:2_000_000_000)}
                return try artworkResponse(trainArtworkPlan)
            })
            let task = Task {try await client.illustrate(IllustrationRequest(text:"画小火车",story:nil,progress:{progress.append($0)}))}
            for _ in 0..<100 {if renderStarted {break};try await Task.sleep(nanoseconds:1_000_000)}
            task.cancel()
            do {_ = try await task.value;throw PartnerError.message("TEST: ignored cancellation")}
            catch {try expect(error is CancellationError,"slow render cancellation failed")}
            try expect(renderStarted,"did not enter renderer")
        }),
        ("AI-010 gallery descriptions match actual bundled art, colloquial picture questions keep model replies, and titles strip duplicate brackets", {
            let forest = Scene.all.first { $0.id == "world-forest" }!
            let friends = Scene.all.first { $0.id == "world-friends" }!
            let rain = Scene.all.first { $0.id == "rain" }!
            try expect(forest.description.contains("坐") && forest.description.contains("小石桥") && !forest.description.contains("小木桥"),"world-forest description contradicted the bundled illustration")
            try expect(friends.description.contains("小刺猬撑着") && friends.description.contains("小木屋") && !friends.description.contains("树屋"),"world-friends description contradicted the bundled illustration")
            try expect(rain.description.contains("草地") && !rain.description.contains("森林"),"rain description invented a forest")
            let store = try fixture(); defer { remove(store) }
            let model = FakeIllustrator([modern("小兔正笑着靠在小刺猬身边躲雨。",narrative:false)])
            let engine = CompanionEngine(store:store,model:model,image:{ _ in Data([1]) })
            let reply = try await engine.turn("打开图库里的《朋友共用一把伞》，告诉我小兔在干嘛。")
            try expect(reply.sceneID == "world-friends" && reply.reply.reply == "小兔正笑着靠在小刺猬身边躲雨。","colloquial picture question was overwritten by canned description")
            let art = StoryArtwork(storyID:"s1",title:"《红色小火车》",storyText:"小火车过桥。")
            try expect(art.displayTitle == "红色小火车" && StoryArtwork.cleanTitle("《《小船》》") == "小船","duplicate book-title brackets survived")
            let pair = "《纸船》和《小桥》"
            try expect(StoryArtwork.cleanTitle("《" + pair + "》") == pair, "stripping a title broke the brackets of two separate works")
            var paths: [String] = []
            let client = OpenAIClient(key:"fixture", testTransport:{ path, _ in
                paths.append(path)
                var plan = trainArtworkPlan
                plan["title"] = "《 》"
                return try artworkResponse(plan)
            })
            do {
                _ = try await client.illustrate(IllustrationRequest(text:"画一辆小火车",story:nil))
                throw PartnerError.message("TEST: empty picture title accepted")
            } catch {
                try expect(paths == ["responses"] && error.localizedDescription.contains("没选好"), "empty title reached the image generator")
            }
        })
    ]
}
