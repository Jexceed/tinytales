import SwiftUI
import AppKit

extension Color {
    static let paper = Color(PlayfulSurfaces.paper)
    static let sidebarPaper = Color(PlayfulSurfaces.sidebarTop)
    static let ink = Color(PlayfulSurfaces.ink)
    static let sage = Color(PlayfulSurfaces.sage)
    static let softSage = Color(red: 0.902, green: 0.862, blue: 0.922)
    static let quiet = Color(PlayfulSurfaces.quiet)
    static let lilac = Color(red: 0.905, green: 0.865, blue: 0.930)
    static let lilacEdge = Color(red: 0.66, green: 0.55, blue: 0.76)
    static let peach = Color(PlayfulSurfaces.peach)
    static let peachEdge = Color(PlayfulSurfaces.peachEdge)
    static let sky = Color(PlayfulSurfaces.sky)
    static let skyEdge = Color(red: 0.48, green: 0.64, blue: 0.77)
    static let mint = Color(PlayfulSurfaces.mint)
}
struct BrandImage: View {
    var body: some View {
        if let url = Bundle.main.resourceURL?.appendingPathComponent("Brand/story-unicorn.png"), let image = NSImage(contentsOf: url) { Image(nsImage: image).resizable().scaledToFit() }
    }
}
struct UnicornPicture: View {
    var body: some View {
        if let image = PetCatalog.atlas("unicorn")?.frame(row: 0, column: 0) { Image(nsImage: image).resizable().interpolation(.high).scaledToFit() }
        else { BrandImage() }
    }
}
struct ToyCard: ViewModifier {
    var fill: Color
    var edge: Color
    var radius: CGFloat = 20
    func body(content: Content) -> some View {
        content.background {
            RoundedRectangle(cornerRadius: radius).fill(fill)
                .overlay(RoundedRectangle(cornerRadius: radius).fill(LinearGradient(colors: [.white.opacity(0.16), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)))
                .shadow(color: edge.opacity(0.16), radius: 6, x: 0, y: 3)
        }
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(edge.opacity(0.75), lineWidth: 1.2))
    }
}
extension View { func toyCard(_ fill: Color, _ edge: Color, radius: CGFloat = 20) -> some View { modifier(ToyCard(fill: fill, edge: edge, radius: radius)) } }

struct StoryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1).animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
struct StoryRainbow: View {
    var body: some View {
        Canvas { context, size in
            // Matte clay-pastel arcs echoing Lily's rainbow unicorn mane & tail.
            let colors: [Color] = [
                Color(red: 0.89, green: 0.62, blue: 0.66),
                Color(red: 0.92, green: 0.75, blue: 0.56),
                Color(red: 0.68, green: 0.82, blue: 0.73),
                Color(red: 0.64, green: 0.77, blue: 0.86),
                Color(red: 0.74, green: 0.62, blue: 0.83)
            ]
            for (index, color) in colors.enumerated() {
                let inset = CGFloat(index) * 0.082
                var arc = Path()
                arc.move(to: CGPoint(x: size.width * (0.08 + inset), y: size.height * 0.86))
                arc.addCurve(to: CGPoint(x: size.width * (0.92 - inset), y: size.height * 0.86), control1: CGPoint(x: size.width * (0.08 + inset), y: size.height * (0.02 + inset)), control2: CGPoint(x: size.width * (0.92 - inset), y: size.height * (0.02 + inset)))
                context.stroke(arc, with: .color(color), style: StrokeStyle(lineWidth: max(3, size.width * 0.056), lineCap: .round))
            }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}
struct StoryBooks: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8).fill(Color.sky).frame(width: 43, height: 59).rotationEffect(.degrees(-13)).offset(x: -21, y: 4)
            RoundedRectangle(cornerRadius: 8).fill(Color.peach).frame(width: 43, height: 59).rotationEffect(.degrees(12)).offset(x: 22, y: 3)
            RoundedRectangle(cornerRadius: 8).fill(Color.sage).frame(width: 45, height: 63)
                .overlay(alignment: .leading) { Capsule().fill(.white.opacity(0.35)).frame(width: 3, height: 46).padding(.leading, 6) }
                .overlay { Image(systemName: "sparkle").font(.system(size: 22)).foregroundStyle(Color.peach) }
        }.frame(width: 100, height: 78).accessibilityHidden(true)
    }
}

struct MainView:View {
    @ObservedObject var model:AppModel
    @State private var deletionCandidate:ConversationItem?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var paneHeight:CGFloat = 600
    @State private var tailFollow = ConversationTailFollow()
    var body:some View {
        HStack(spacing:0) {
            sidebar
            Divider().overlay(Color.lilacEdge.opacity(0.15))
            if model.courseEngine.isOpen {
                PowerUpUnitStageView(model: model, engine: model.courseEngine)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if model.courseEngine.shelfPresented {
                PowerUpCourseShelfView(engine: model.courseEngine, onBackToChat: { model.courseEngine.closeShelf() })
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if model.bookReader.isOpen {
                PictureBookStageView(model: model, reader: model.bookReader)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if model.bookReader.shelfPresented {
                PictureBookShelfView(reader: model.bookReader, onBackToChat: { model.bookReader.closeShelf() })
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                conversationPane
            }
        }.foregroundStyle(Color.ink).background(Color.paper).frame(minWidth:1000,minHeight:600)
            .sheet(isPresented:$model.showParent) {ParentView(model:model)}
            .alert("删除这段对话？",isPresented:Binding(get:{deletionCandidate != nil},set:{if !$0 {deletionCandidate=nil}}),presenting:deletionCandidate) {item in
                Button("取消",role:.cancel) {deletionCandidate=nil}
                Button("删除",role:.destructive) {model.deleteConversation(item.id);deletionCandidate=nil}
            } message: {item in
                Text("“\(item.title)”及其中的故事和配图将被删除，无法恢复。" + (model.selectedConversationID == item.id && (model.busy || model.inCall) ? "正在进行的通话或生成也会停止。" : ""))
            }
    }
    private var conversationPane:some View {
        let conversation = model.conversationMessages
        let waiting = (model.busy && !conversation.contains(where: { $0.isStreaming })) || !model.artworkActivity.isEmpty
        let progress = model.artworkActivity.isEmpty ? model.activity : model.artworkActivity
        return VStack(spacing:0) {
            header
            Divider().overlay(Color.lilacEdge.opacity(0.15))
            ScrollViewReader {proxy in
                ScrollView {
                    VStack(alignment:.leading,spacing:18) {
                        if conversation.isEmpty || model.showsWelcomeTalkButton {
                            let compactWelcome = PlayfulLayout.isCompactWelcome(paneHeight: paneHeight, hasConversationMessages: !conversation.isEmpty)
                            ConversationWelcome(model:model,compact:compactWelcome).frame(maxWidth:.infinity).padding(.top,compactWelcome ? 12 : 44).padding(.bottom,conversation.isEmpty ? 24 : 8).id("welcome")
                        }
                        ForEach(conversation) {message in
                            let isLatestAssistant = !message.isUser && message.id == conversation.last?.id
                            let isReadingMessage = model.readingTarget == .message(message.id) && (model.readingPreparing || model.readingSpeaking)
                            let isReadingWord = model.readingTarget == .word(message.id) && (model.readingPreparing || model.readingSpeaking)
                            MessageView(
                                message:message,
                                onRead:message.isStreaming || model.inCall || message.isRetracted ? nil : { model.toggleReadMessage(in:message.id) },
                                isReadingMessage:isReadingMessage,
                                isReadingPreparing:model.readingPreparing,
                                onEdit:model.canCorrectVoice(message) ? { model.editVoiceInput(message.externalID) } : nil,
                                onRetry:model.canCorrectVoice(message) ? { model.retryVoiceInput(message.externalID) } : nil,
                                onSelectSuggestion:isLatestAssistant && !model.busy && !model.inCall && !message.isStreaming && !message.isRetracted ? { model.chooseSuggestion($0) } : nil,
                                onReadWord:model.canReadWord(in:message) ? { model.readWord(in:message.id) } : nil,
                                isReadingWord:isReadingWord,
                                beginArtworkCelebration:model.beginArtworkCelebration
                            )
                                .modifier(BubbleEntrance(isUser:message.isUser,createdAt:message.createdAt,reduceMotion:reduceMotion))
                                .id(message.id)
                        }
                        if waiting {
                            let waitText = progress.isEmpty ? "莉莉在想…" : progress
                            if !model.artworkActivity.isEmpty || PaintingStatus.isDrawing(model.activity) {PaintingBubble(text:waitText)}
                            else {ThinkingBubble(text:waitText)}
                        }
                        Color.clear.frame(height: 20).id("tail")
                    }.padding(.horizontal,28).padding(.top,20).frame(maxWidth:820).frame(maxWidth:.infinity)
                        .onGeometryChange(for: CGRect.self) { geometry in
                            geometry.frame(in: .named("conversationScroll"))
                        } action: { frame in
                            tailFollow.observe(contentFrame: frame, viewportHeight: paneHeight)
                        }
                }
                .coordinateSpace(name: "conversationScroll")
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    paneHeight = height
                }
                .onChange(of:model.showsWelcomeTalkButton) { _,visible in
                    tailFollow = ConversationTailFollow()
                    if visible { proxy.scrollTo("welcome",anchor:.top) }
                    else if !conversation.isEmpty { followConversation(with: proxy, animated: false) }
                }
                .onChange(of:model.selectedConversationID, initial: true) {_,_ in
                    tailFollow = ConversationTailFollow()
                    if model.showsWelcomeTalkButton { proxy.scrollTo("welcome",anchor:.top) }
                    else { followConversation(with: proxy, animated: false) }
                }
                .onChange(of: conversation.count) { _,_ in followConversation(with: proxy) }
                .onChange(of: conversation.last?.text) { _,_ in followConversation(with: proxy, animated: false) }
                .onChange(of: conversation.last?.artwork?.id) { _,_ in followConversation(with: proxy, animated: false) }
                .onChange(of: waiting) { _,_ in followConversation(with: proxy) }
                .onChange(of: progress) { _,_ in if waiting { followConversation(with: proxy) } }
            }
            composer.frame(maxWidth:820).frame(maxWidth:.infinity)
        }.frame(maxWidth:.infinity,maxHeight:.infinity).background(StorySkyBackdrop())
    }
    private func followConversation(with proxy: ScrollViewProxy, animated: Bool = true) {
        guard tailFollow.followsLatest, !model.showsWelcomeTalkButton else { return }
        if animated && !reduceMotion {
            withAnimation { proxy.scrollTo("tail", anchor: .bottom) }
        } else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { proxy.scrollTo("tail", anchor: .bottom) }
        }
    }
    private var sidebar:some View {
        VStack(alignment:.leading,spacing:18) {
            HStack(spacing:9) {
                LilyAvatar(size:38)
                Text("小小故事屋").font(.system(size:19,weight:.bold,design:.rounded))
                    .foregroundStyle(LinearGradient(colors:[Color.sage,Color.lilyPink],startPoint:.leading,endPoint:.trailing))
            }.padding(.top,2).padding(.bottom,2)
            VStack(spacing:10) {
                Button {model.newConversation()} label:{
                    HStack(spacing:9) {
                        Image(systemName:"plus").font(.system(size:14,weight:.heavy)).frame(width:26,height:26).background(.white.opacity(0.28),in:Circle())
                        Text("新对话").font(.system(size:17,weight:.bold,design:.rounded))
                        Spacer(minLength:0)
                        Image(systemName:"sparkles").font(.system(size:14,weight:.semibold)).opacity(0.85)
                    }.foregroundStyle(.white)
                        .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,12).padding(.vertical,11)
                        .background(lilyGradient,in:RoundedRectangle(cornerRadius:16))
                        .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(.white.opacity(0.35)))
                        .shadow(color:Color.sage.opacity(0.28),radius:7,x:0,y:4)
                }.buttonStyle(StoryButtonStyle()).hoverLift().disabled(model.inCall).opacity(model.inCall ? 0.5 : 1)

                let inBooks = model.bookReader.isInBookSpace
                Button {
                    if model.bookReader.isOpen { model.bookReader.returnToShelf() }
                    else { model.openBookShelf() }
                } label: {
                    HStack(spacing:9) {
                        Image(systemName:"book.pages.fill").font(.system(size:14,weight:.bold)).frame(width:26,height:26).background(.white.opacity(0.28),in:Circle())
                        VStack(alignment:.leading,spacing:1) {
                            Text("读绘本").font(.system(size:17,weight:.bold,design:.rounded))
                            if let active = model.bookReader.activeBook {
                                Text(active.title).font(.system(size:11,weight:.semibold,design:.rounded)).lineLimit(1)
                            }
                        }
                        Spacer(minLength:0)
                        if !model.bookReader.summaries.isEmpty {
                            Text(model.bookReader.shelfBadge)
                                .font(.system(size:11,weight:.bold,design:.rounded))
                                .padding(.horizontal,7).padding(.vertical,2)
                                .foregroundStyle(Color.ink).background(Color.card,in:Capsule())
                        }
                    }.foregroundStyle(.white)
                        .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,12).padding(.vertical,10)
                        .background(bookHeroGradient,in:RoundedRectangle(cornerRadius:16))
                        .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(.white.opacity(inBooks ? 0.85 : 0.35),lineWidth:inBooks ? 2.2 : 1))
                        .shadow(color:Color.peachEdge.opacity(inBooks ? 0.45 : 0.28),radius:inBooks ? 10 : 6,x:0,y:4)
                }.buttonStyle(StoryButtonStyle()).hoverLift()
                    .accessibilityAddTraits(inBooks ? [.isSelected] : [])
                    .help("打开绘本小书架（离线也可听原声、跟读和拼写）")

                let inCourse = model.courseEngine.isInCourseSpace
                Button {
                    if model.courseEngine.isOpen { model.courseEngine.returnToShelf() }
                    else { model.openCourseShelf() }
                } label: {
                    HStack(spacing:9) {
                        Image(systemName:"graduationcap.fill").font(.system(size:14,weight:.bold)).frame(width:26,height:26).background(.white.opacity(0.28),in:Circle())
                        VStack(alignment:.leading,spacing:1) {
                            Text("英语课").font(.system(size:17,weight:.bold,design:.rounded))
                            if let unit = model.courseEngine.activeUnit {
                                Text(unit.title).font(.system(size:11,weight:.semibold,design:.rounded)).lineLimit(1)
                            }
                        }
                        Spacer(minLength:0)
                        Text(model.courseEngine.sidebarBadge)
                            .font(.system(size:11,weight:.bold,design:.rounded))
                            .padding(.horizontal,7).padding(.vertical,2)
                            .foregroundStyle(Color.ink).background(Color.card,in:Capsule())
                    }.foregroundStyle(.white)
                        .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,12).padding(.vertical,10)
                        .background(LinearGradient(colors:[Color(red:0.34,green:0.67,blue:0.60),Color(red:0.25,green:0.56,blue:0.64)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:16))
                        .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(.white.opacity(inCourse ? 0.85 : 0.35),lineWidth:inCourse ? 2.2 : 1))
                        .shadow(color:Color.sage.opacity(inCourse ? 0.45 : 0.28),radius:inCourse ? 10 : 6,x:0,y:4)
                }.buttonStyle(StoryButtonStyle()).hoverLift()
                    .accessibilityAddTraits(inCourse ? [.isSelected] : [])
                    .help("打开 Power Up 0 英语课")
            }
            VStack(alignment:.leading,spacing:9) {
                Text("会话").font(.system(size:15,weight:.semibold)).foregroundStyle(Color.quiet).padding(.horizontal,4)
                ScrollView {
                    VStack(spacing:4) {
                        if model.conversations.isEmpty {
                            Text("聊过的话题和故事会留在这里").font(.system(size:13)).foregroundStyle(Color.quiet.opacity(0.8)).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,6).padding(.vertical,8)
                        }
                        ForEach(model.conversations,id:\.navigationID) {item in
                            let selected = !model.bookReader.isInBookSpace && !model.courseEngine.isInCourseSpace && model.selectedConversationID == item.id
                            let tint=PlayfulTint.badge(for:item.navigationID)
                            HStack(spacing:0) {
                                Button {model.selectConversation(item.id)} label:{
                                  HStack(alignment:.top,spacing:10) {
                                    let thumbnail=item.isGenerating || item.hasError ? nil : model.thumbnailURL(for:item).flatMap{ArtworkThumbnails.image(at:$0)}
                                    Group {
                                        if item.isGenerating {
                                            if reduceMotion { Image(systemName:"ellipsis").foregroundStyle(tint.edge) }
                                            else { ProgressView().controlSize(.small) }
                                        }
                                        else if item.hasError {Image(systemName:"exclamationmark").foregroundStyle(Color.peachEdge)}
                                        else if let thumbnail {Image(nsImage:thumbnail).resizable().scaledToFill().frame(width:34,height:34).clipShape(Circle()).accessibilityHidden(true)}
                                        else {Image(systemName:item.storyID == nil ? "bubble.left.fill" : "book.closed.fill").foregroundStyle(tint.edge)}
                                    }.font(.system(size:13,weight:.bold)).frame(width:34,height:34)
                                        .background(Circle().fill(item.hasError ? Color.peach : tint.fill.opacity(selected ? 1 : 0.8)))
                                        .overlay(Circle().strokeBorder(thumbnail == nil ? Color.white.opacity(0.9) : tint.edge.opacity(0.8),lineWidth:thumbnail == nil ? 1.5 : 2))
                                    VStack(alignment:.leading,spacing:4) {
                                        Text(item.title).font(.system(size:15,weight:selected ? .semibold : .medium)).lineLimit(2).multilineTextAlignment(.leading)
                                        Text(ConversationLabels.timestamp(item.updatedAt)).font(.system(size:11)).monospacedDigit().foregroundStyle(Color.quiet)
                                            .lineLimit(1).minimumScaleFactor(0.9)
                                    }.padding(.top,1)
                                    Spacer(minLength:0)
                                  }.padding(.leading,9).padding(.trailing,3).padding(.vertical,9).frame(maxWidth:.infinity,alignment:.leading)
                                    .contentShape(RoundedRectangle(cornerRadius:14))
                                }.buttonStyle(StoryButtonStyle()).disabled(model.inCall && !selected).opacity(model.inCall && !selected ? 0.5 : 1)
                                .accessibilityAddTraits(selected ? [.isSelected] : [])
                                .accessibilityLabel(item.title+"，"+ConversationLabels.timestamp(item.updatedAt,full:true))
                                .accessibilityValue(item.statusLabel)
                                .help(item.title+"\n"+ConversationLabels.timestamp(item.updatedAt,full:true)+(item.statusLabel.isEmpty ? "" : "\n"+item.statusLabel))
                                if item.hasUnreadReply && !selected {
                                    Circle().fill(Color.sage).frame(width:6,height:6).padding(.trailing,4).accessibilityLabel("有新回复")
                                }
                                Menu {
                                    Button(role:.destructive) {deletionCandidate=item} label:{Label("删除对话…",systemImage:"trash")}
                                } label:{Image(systemName:"ellipsis").font(.system(size:14,weight:.semibold)).frame(width:25,height:30).contentShape(Rectangle())}
                                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().padding(.trailing,3)
                                    .accessibilityLabel("更多操作，"+item.title).help("更多操作")
                            }.foregroundStyle(selected ? Color.sage : Color.ink)
                                .background(selected ? Color.card : .clear,in:RoundedRectangle(cornerRadius:14))
                                .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(selected ? Color.sage.opacity(0.35) : .clear,lineWidth:1.2))
                                .shadow(color:selected ? Color.sage.opacity(0.14) : .clear,radius:6,x:0,y:3)
                                .overlay(alignment:.leading) {if selected {Capsule().fill(lilyGradient).frame(width:4,height:26).padding(.leading,1)}}
                                .contextMenu {Button(role:.destructive) {deletionCandidate=item} label:{Label("删除对话…",systemImage:"trash")}}
                        }
                    }
                }
            }.frame(maxHeight:.infinity,alignment:.top)
            Button {model.showParent=true} label:{
                HStack(spacing:8) {
                    Label("设置",systemImage:"gearshape").font(.system(size:15,weight:.medium)).foregroundStyle(Color.quiet)
                    if model.pendingCount > 0 {
                        Text("\(model.pendingCount)").font(.system(size:12,weight:.bold,design:.rounded)).foregroundStyle(.white).padding(.horizontal,6).padding(.vertical,2).background(Color.sage,in:Capsule())
                    }
                    Spacer(minLength:0)
                }.frame(maxWidth:.infinity,alignment:.leading).padding(10)
            }.buttonStyle(.plain).accessibilityValue(model.pendingCount > 0 ? "\(model.pendingCount)条待确认记忆" : "")
        }.padding(16).frame(width:236).frame(maxHeight:.infinity,alignment:.top)
            .background(LinearGradient(colors:[Color(PlayfulSurfaces.sidebarTop),Color(PlayfulSurfaces.sidebarMiddle),Color(PlayfulSurfaces.sidebarBottom)],startPoint:.top,endPoint:.bottom))
    }
    private var header:some View {
        HStack(spacing:12) {
            LilyAvatar(size:44)
            if model.isConversationStarted {
                VStack(alignment:.leading,spacing:3) {
                    Text(model.conversationTitle).font(.system(size:20,weight:.semibold,design:.rounded)).lineLimit(1)
                    Text(model.legacyInputNotice ?? "莉莉 · AI伙伴").font(.system(size:13,weight:.medium)).foregroundStyle(Color.quiet)
                }
            } else {
                Text("莉莉").font(.system(size:22,weight:.semibold,design:.rounded))
                Text("AI伙伴").font(.system(size:12,weight:.semibold)).foregroundStyle(Color.sage).padding(.horizontal,9).padding(.vertical,4).background(Color.lilac.opacity(0.7),in:Capsule())
            }
            Spacer()
            if !model.cloudAvailable {Button("连接莉莉"){model.showParent=true}.buttonStyle(.borderedProminent).tint(Color.sage)}
        }.padding(.horizontal,24).padding(.vertical,12).background(Color(PlayfulSurfaces.header).opacity(0.85))
    }
    private var composer:some View {
        VStack(spacing:12) {
            if !model.error.isEmpty {
                HStack(alignment:.top,spacing:10) {
                    Image(systemName:"exclamationmark.circle")
                    Text(model.error).lineSpacing(4)
                    Spacer()
                    if !model.cloudAvailable { Button(model.connectionIssue == nil ? "去连接" : "更换连接") { model.showParent = true }.buttonStyle(.bordered).controlSize(.small) }
                    Button {model.error=""} label:{Image(systemName:"xmark")}.buttonStyle(.plain).accessibilityLabel("关闭提示")
                }.font(.system(size:15)).padding(13).background(Color.peach.opacity(0.45),in:RoundedRectangle(cornerRadius:14))
            }
            if !model.voiceNotice.isEmpty {
                HStack(alignment:.top,spacing:10) {
                    Image(systemName:"speaker.slash")
                    Text(model.voiceNotice).lineSpacing(4)
                    Spacer()
                    Button {model.dismissVoiceNotice()} label:{Image(systemName:"xmark")}.buttonStyle(.plain).accessibilityLabel("关闭声音提示")
                }.font(.system(size:14)).foregroundStyle(Color.quiet).padding(11).background(Color.lilac.opacity(0.55),in:RoundedRectangle(cornerRadius:14))
            }
            NativeComposer(model:model,voice:model.voice)
        }.padding(.horizontal,28).padding(.top,12).padding(.bottom,22)
    }
}
struct OpeningOptions:View {
    @ObservedObject var model:AppModel
    var compact=false
    var body:some View {
        LazyVGrid(columns:[GridItem(.flexible(),spacing:compact ? 10 : 14),GridItem(.flexible(),spacing:compact ? 10 : 14)],spacing:compact ? 10 : 14) {
            ForEach(OpeningPrompt.allCases) {choice in
                let tint=choice.tint
                Button {model.chooseOpening(choice)} label:{
                    HStack(spacing:compact ? 9 : 12) {
                        Image(systemName:choice.playfulIcon).font(.system(size:compact ? 14 : 19,weight:.bold)).foregroundStyle(.white)
                            .frame(width:compact ? 28 : 42,height:compact ? 28 : 42)
                            .background(Circle().fill(LinearGradient(colors:[tint.edge.opacity(0.8),tint.edge],startPoint:.top,endPoint:.bottom)))
                            .shadow(color:tint.edge.opacity(0.35),radius:3,x:0,y:2)
                        Text(choice.title).font(.system(size:compact ? 15 : 18,weight:.semibold,design:.rounded))
                        Spacer(minLength:0)
                    }
                        .foregroundStyle(Color.ink).padding(.horizontal,compact ? 10 : 13).frame(height:compact ? 44 : 64)
                        .background(RoundedRectangle(cornerRadius:compact ? 14 : 20).fill(LinearGradient(colors:[Color.card,tint.fill.opacity(0.75)],startPoint:.topLeading,endPoint:.bottomTrailing)))
                        .overlay(RoundedRectangle(cornerRadius:compact ? 14 : 20).strokeBorder(tint.edge.opacity(0.45),lineWidth:1.3))
                        .contentShape(RoundedRectangle(cornerRadius:compact ? 14 : 20))
                }.buttonStyle(StoryButtonStyle()).hoverLift()
            }
        }.accessibilityElement(children:.contain).accessibilityLabel("开场建议")
    }
}
struct ConversationWelcome:View {
    @ObservedObject var model:AppModel
    /// Short windows shrink the stage so the big talk button always stays above the fold.
    var compact=false
    var body:some View {
        let voice=model.entryOrigin == .voice
        let mode=model.callVisualMode
        VStack(spacing:compact ? 10 : 16) {
            LilyStageView(activity:model.inCall ? mode.stageActivity : .idle,level:model.inCall ? model.callVisualLevel : 0,halo:model.inCall ? mode.color : .lilacEdge,size:PlayfulLayout.stageSize(voice:voice,compact:compact),cheerOnAppear:CommandLine.arguments.contains("--verify-launch") && CommandLine.arguments.contains("--sample-lily-cheer"))
            GreetingBubble(title:PlayfulGreeting.title(hour:Calendar.current.component(.hour,from:Date()),voice:voice),subtitle:PlayfulGreeting.subtitle(voice:voice))
            if model.showsWelcomeTalkButton {
                if voice {
                    WelcomeTalkButton(model:model).padding(.top,compact ? 2 : 8)
                } else {
                    HStack(spacing:16) {
                        WelcomeTalkButton(model:model)
                        WelcomeBookButton(model:model)
                    }.padding(.top,compact ? 2 : 8)
                }
            }
            if model.showsOpeningOptions {OpeningOptions(model:model).frame(maxWidth:470).padding(.top,12)}
        }.frame(maxWidth:620)
    }
}
struct PhoneButton: View {
    @ObservedObject var model: AppModel
    var compact = false
    var body: some View {
        Button { MainWindowActions.toggleCall(model, reveal: AppDelegate.showMainWindow) } label: {
            if compact {
                CallActivityOrb(mode:model.callVisualMode,level:model.callVisualLevel,size:48,hangupBadge:model.inCall)
            } else {
                let hangup = Color(PlayfulSurfaces.micEnd)
                HStack(spacing:9) {
                    Image(systemName:model.inCall ? "phone.down.fill" : "phone.fill").font(.system(size:19,weight:.semibold))
                    Text(model.inCall ? "挂断" : "打电话").font(.system(size:19,weight:.bold,design:.rounded))
                }.foregroundStyle(.white).frame(height:48).padding(.horizontal,18)
                    .background(model.inCall ? AnyShapeStyle(micPrimaryGradient) : AnyShapeStyle(lilyGradient),in:RoundedRectangle(cornerRadius:18))
                    .overlay(RoundedRectangle(cornerRadius:18).strokeBorder(.white.opacity(0.3)))
                    .shadow(color:(model.inCall ? hangup : Color.sage).opacity(0.32),radius:7,x:0,y:4)
            }
        }.buttonStyle(StoryButtonStyle()).disabled(!model.canToggleCall).opacity(model.canToggleCall ? 1 : 0.5)
            .help(model.inCall ? "挂断电话" : model.busy ? "回复完成后可以打电话" : "给莉莉打电话")
            .accessibilityLabel(model.inCall ? "挂断电话" : "开始通话")
    }
}
struct NativeComposer: View {
    @ObservedObject var model: AppModel
    @ObservedObject var voice: NativeVoice
    @FocusState private var inputFocused:Bool
    private var draftHint: String? {
        let length = model.draftLength, limit = AppModel.messageLimit
        if length > limit { return "已超过 \(limit) 字（\(length)/\(limit)），请精简一下" }
        if model.holdingCallDraft && length > 0 {
            return model.phone?.windingDown == true ? "道别结束后就能发送这段话" : "接通后就能发送这段话"
        }
        if length > limit - 50 { return "还可输入 \(limit - length) 字" }
        return nil
    }
    var body: some View {
        VStack(spacing: 10) {
            if model.inCall {
                CallActivityPanel(model: model)
            } else if model.isCorrectingVoice {
                VoiceCorrectionEditor(model: model)
            }
            HStack(spacing: 13) {
                if !model.inCall {
                    Menu {
                        Button("一起读绘本") { model.openBookShelf() }
                        Button("上 Power Up 英语课") { model.openCourseShelf() }
                        Button("编一个新故事"){model.preparePrompt("我们编一个全新的故事吧，你先讲一个有趣的开头，我来接着编。")}
                        if model.storySession.current != nil {Button("把这个故事画出来"){model.preparePrompt("把我们刚刚讲的这个故事画出来吧。")}}
                        else if model.isConversationStarted {Button("把刚才聊的画出来"){model.preparePrompt("把我们刚才聊到的画面画出来吧。")}}
                    } label:{Image(systemName:"plus").font(.system(size:17,weight:.bold)).foregroundStyle(Color.sage).frame(width:36,height:36)}.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().frame(width:36,height:36).background(Circle().fill(Color.lilac.opacity(0.8))).help("更多对话动作")
                }
                TextField("写给莉莉…", text: $model.draft, axis: .vertical).textFieldStyle(.plain).font(.system(size: 18, design: .rounded)).lineLimit(1...3).focused($inputFocused).onSubmit { model.send() }.disabled(model.busy)
                if (voice.speaking || voice.preparing) && !model.busy { Button { voice.stopSpeaking() } label: { Label("停止朗读", systemImage: "speaker.slash.fill").font(.system(size: 16, weight: .medium)).foregroundStyle(Color.sage) }.buttonStyle(.plain) }
                if model.busy { Button("停一下") { model.cancel() }.font(.system(size: 18, weight: .semibold)).buttonStyle(.bordered) }
                else if model.draftLength > 0 { Button { model.send() } label: { Image(systemName: "arrow.up").font(.system(size: 22, weight: .bold)).foregroundStyle(.white).frame(width: 48, height: 48).background(lilyGradient, in: Circle()).shadow(color: Color.sage.opacity(0.32), radius: 6, x: 0, y: 3) }.buttonStyle(StoryButtonStyle()).disabled(model.holdingCallDraft || model.draftLength > AppModel.messageLimit).help(model.phone?.windingDown == true ? "通话结束后可发送" : model.connectingCall ? "接通后发送" : "发送") }
                PhoneButton(model: model)
            }.padding(12).toyCard(.card, .lilacEdge.opacity(0.6), radius: 24)
                .shadow(color: Color.lilacEdge.opacity(0.18), radius: 12, x: 0, y: 5)
            if let draftHint {
                Text(draftHint).font(.system(size: 13)).foregroundStyle(model.draftLength > AppModel.messageLimit ? Color.peachEdge : Color.quiet)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14)
            }
        }.onAppear {inputFocused = !model.inCall}
            .onChange(of:model.inCall) {_,active in if active {inputFocused=false}}
            .onChange(of:model.draft) {_,text in if !text.isEmpty && !model.inCall {inputFocused=true}}
    }
}
struct MessageView: View {
    var message: ChatMessage
    var onRead: (() -> Void)? = nil
    var isReadingMessage = false
    var isReadingPreparing = false
    var onEdit: (() -> Void)? = nil
    var onRetry: (() -> Void)? = nil
    var onSelectSuggestion: ((String) -> Void)? = nil
    var onReadWord: (() -> Void)? = nil
    var isReadingWord = false
    var beginArtworkCelebration: ((StoryArtwork,Bool) -> Date?)? = nil
    @State private var celebrationStart: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var preferredWidth: CGFloat {
        if message.artwork != nil || message.sceneID != nil || message.word != nil || (onSelectSuggestion != nil && !message.suggestions.isEmpty) { return 600 }
        let font = NSFont.systemFont(ofSize: 18, weight: .medium)
        let lineWidth = message.text.components(separatedBy: .newlines).map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        return min(message.isUser ? 490 : 700, max(message.isUser ? (message.isRetracted ? 220 : 145) : 300, ceil(lineWidth) + 46))
    }
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if message.isUser { Spacer(minLength: 48) }
            VStack(alignment: message.isUser ? .trailing : .leading, spacing: 5) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 8) {
                    if message.isUser { ChildAvatar(size: 34) }
                    else { LilyAvatar(size: 34) }
                    Text(message.speakerLabel).font(.system(size: 14, weight: .bold, design: .rounded)).foregroundStyle(message.isUser ? Color.peachEdge : Color.sage)
                    Spacer()
                    if message.isRetracted {Text("已撤回").font(.system(size:13)).foregroundStyle(Color.quiet)}
                    else if message.isInterrupted {Text("已停止").font(.system(size:13)).foregroundStyle(Color.quiet)}
                    if !message.isUser, !message.isStreaming, let onRead {
                        let readTitle = isReadingMessage ? (isReadingPreparing ? "准备中…" : "停止") : "再听"
                        let readIcon = isReadingMessage ? (isReadingPreparing ? "ellipsis" : "stop.fill") : "speaker.wave.2.fill"
                        Button(action: onRead) {
                            Label(readTitle, systemImage: readIcon)
                                .font(.system(size: 16, weight: .semibold, design: .rounded))
                                .foregroundStyle(isReadingMessage ? Color.white : Color.sage)
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .background(isReadingMessage ? Color.sage : Color.lilac.opacity(0.75), in: Capsule())
                                .overlay(Capsule().strokeBorder(isReadingMessage ? Color.sage : Color.lilacEdge.opacity(0.5)))
                        }.buttonStyle(StoryButtonStyle()).hoverLift()
                            .help(isReadingMessage ? "停止朗读" : "再听一遍")
                    }
                }
                if let artwork = message.artwork {
                    if let image = CachedImages.image(at: artwork.url) {
                        VStack(alignment:.leading,spacing:12) {
                            Image(nsImage:image).resizable().scaledToFit().frame(maxWidth:520).clipShape(RoundedRectangle(cornerRadius:14))
                                .padding(8).background(Color.card,in:RoundedRectangle(cornerRadius:20))
                                .shadow(color:Color.ink.opacity(0.14),radius:10,x:0,y:5)
                                .overlay { if !reduceMotion, let celebrationStart { CelebrationBurst(start:celebrationStart) } }
                                .task(id:artwork.id) { celebrationStart=beginArtworkCelebration?(artwork,reduceMotion) }
                            Label("《\(artwork.displayTitle)》的配图",systemImage:"sparkles").font(.system(size:23,weight:.bold,design:.rounded)).labelStyle(PlayfulTitleLabel())
                        }
                    } else {
                        Label("《\(artwork.displayTitle)》的本地图片已不存在", systemImage: "photo").font(.system(size: 15, weight: .medium, design: .rounded)).foregroundStyle(Color.quiet)
                            .padding(.horizontal, 14).padding(.vertical, 10).background(Color.lilac.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                if let id = message.sceneID, let scene = Scene.all.first(where: { $0.id == id }), let url = scene.url, let image = CachedImages.image(at: url) {
                    VStack(alignment: .leading, spacing: 12) {
                        Image(nsImage: image).resizable().scaledToFit().frame(width: min(420, 240 * image.size.width / max(1, image.size.height))).clipShape(RoundedRectangle(cornerRadius: 14))
                            .padding(8).background(Color.card, in: RoundedRectangle(cornerRadius: 20))
                            .shadow(color: Color.ink.opacity(0.14), radius: 10, x: 0, y: 5)
                        Label("看图素材 · " + scene.title, systemImage: "photo.fill").font(.system(size: 23, weight: .bold, design: .rounded)).labelStyle(PlayfulTitleLabel())
                    }
                }
                Text(message.text).strikethrough(message.isRetracted).foregroundStyle(message.isRetracted ? Color.quiet : Color.ink).font(.system(size: 18, weight: .regular, design: .rounded)).lineSpacing(5).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                if message.isStreaming { BouncingDots(color: .sage, size: 6).accessibilityElement().accessibilityLabel("正在生成") }
                if let word = message.word {
                    let card = HStack(spacing: 22) {
                        VStack(alignment: .leading, spacing: 7) {
                            Text(word.pinyin).font(.system(size: 19, weight: .semibold, design: .rounded)).foregroundStyle(Color.mintEdge)
                            Text(word.hanzi).font(.system(size: 40, weight: .heavy, design: .rounded)).tracking(5).foregroundStyle(Color.ink)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 10) {
                            if onReadWord != nil {
                                Image(systemName: isReadingWord ? (isReadingPreparing ? "ellipsis" : "stop.fill") : "speaker.wave.2.fill").font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                                    .frame(width: 40, height: 40).background(Circle().fill(isReadingWord ? Color.sage : Color.mintEdge))
                            }
                            Text(word.english).font(.system(size: 23, weight: .semibold, design: .rounded)).foregroundStyle(Color.skyDeep)
                        }
                    }.padding(19)
                        .background(RoundedRectangle(cornerRadius: 20).fill(LinearGradient(colors: [Color.mint, Color.sky.opacity(0.8)], startPoint: .topLeading, endPoint: .bottomTrailing)))
                        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(isReadingWord ? Color.sage.opacity(0.65) : Color.mintEdge.opacity(0.45), lineWidth: isReadingWord ? 1.8 : 1.3))
                        .contentShape(RoundedRectangle(cornerRadius: 20))
                    if let onReadWord {
                        Button(action:onReadWord) { card }.buttonStyle(StoryButtonStyle()).hoverLift()
                            .help(isReadingWord ? "停止朗读" : "读一读").accessibilityLabel(isReadingWord ? "停止朗读，\(word.hanzi)" : "读一读，\(word.hanzi)")
                    } else { card }
                }
                if let onSelectSuggestion, !message.suggestions.isEmpty {
                    let chips = ForEach(Array(message.suggestions.enumerated()), id: \.offset) { index, suggestion in
                        let tint = PlayfulTint.suggestions[index % PlayfulTint.suggestions.count]
                        Button { onSelectSuggestion(suggestion) } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "sparkles").font(.system(size: 13, weight: .bold)).foregroundStyle(tint.edge)
                                Text(suggestion).font(.system(size: 16, weight: .semibold, design: .rounded)).foregroundStyle(Color.ink).lineLimit(1)
                            }.padding(.horizontal, 14).padding(.vertical, 8)
                                .background(Capsule().fill(LinearGradient(colors: [Color.card, tint.fill], startPoint: .top, endPoint: .bottom)))
                                .overlay(Capsule().strokeBorder(tint.edge.opacity(0.5), lineWidth: 1.2))
                        }.buttonStyle(StoryButtonStyle()).hoverLift().accessibilityLabel("后续建议，\(suggestion)")
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { chips }
                        VStack(alignment: .leading, spacing: 8) { chips }
                    }.padding(.top, 2)
                }
            }.padding(.horizontal, 18).padding(.vertical, 15).frame(maxWidth: preferredWidth, alignment: .leading)
                .toyCard(message.isUser ? Color(PlayfulSurfaces.childBubble) : .card, message.isUser ? .peachEdge : .lilacEdge.opacity(0.65), radius: 22)
            // Voice corrections sit under the child's bubble as tidy chips instead of floating inside it.
            if onEdit != nil || onRetry != nil {
                HStack(spacing: 5) {
                    if let onRetry { VoiceFixChip(title: VoiceFixLabels.retry, symbol: "arrow.counterclockwise", emphasis: .primary, action: onRetry) }
                    if let onEdit { VoiceFixChip(title: VoiceFixLabels.edit, symbol: "pencil", emphasis: .secondary, action: onEdit) }
                }.padding(.trailing, 4)
            }
            }
            if !message.isUser { Spacer(minLength: 40) }
        }.frame(maxWidth: .infinity, alignment: message.isUser ? .trailing : .leading)
    }
}
struct PlayfulTitleLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) { configuration.icon.foregroundStyle(Color.lemonEdge).font(.system(size: 19, weight: .bold)); configuration.title }
    }
}
