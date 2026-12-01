import AppKit
import SwiftUI
import Combine

final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
@MainActor final class DesktopPetController: NSObject, ObservableObject {
    static let shared = DesktopPetController()
    private var panel: PetPanel?
    private var popover: NSPopover?
    private weak var model: AppModel?
    private var settingsObserver: AnyCancellable?
    private var canvas: PetCanvas?
    @Published private(set) var behaviorCaption = "找我聊天"
    var isVisible: Bool { panel?.isVisible == true }
    func attach(_ model: AppModel) {
        guard self.model !== model else { sync(); return }
        self.model = model
        settingsObserver = model.$settings.sink { [weak self] _ in DispatchQueue.main.async { self?.sync() } }
        sync()
    }
    func sync() {
        guard let model else { return }
        guard model.settings.desktopPetEnabled else {
            if isVisible {
                let mainWindowVisible = !NSApp.isHidden && NSApp.windows.contains {
                    $0.title == "小小故事屋" && $0.isVisible && !$0.isMiniaturized && $0.isOnActiveSpace
                }
                model.endCallWhenHidingPet(mainWindowVisible: mainWindowVisible)
            }
            canvas?.animationsEnabled = false
            model.voice.cancelRecording()
            popover?.close()
            panel?.orderOut(nil)
            return
        }
        if panel == nil { create(model) }
        if let panel, !panel.isVisible { restorePosition(of: panel) }
        canvas?.atlas = PetCatalog.atlas(model.settings.petID)
        canvas?.followsPointer = model.settings.petFollowsPointer
        canvas?.ambientEnabled = model.settings.petAmbientEnabled
        panel?.orderFrontRegardless()
        canvas?.animationsEnabled = true
    }
    private func create(_ model: AppModel) {
        let panel = PetPanel(contentRect: NSRect(x: 0, y: 0, width: 210, height: 284), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "莉莉桌宠"; panel.identifier = NSUserInterfaceItemIdentifier("tinytales-desktop-pet")
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false; panel.level = .floating
        panel.isFloatingPanel = true; panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: DesktopPetView(model: model, voice: model.voice, controller: self))
        self.panel = panel
    }
    private func restorePosition(of panel: PetPanel) {
        let frames = NSScreen.screens.map(\.visibleFrame)
        let frame = NSScreen.main?.visibleFrame ?? frames.first ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var point = NSPoint(x: frame.maxX - 248, y: frame.minY + 60)
        if !CommandLine.arguments.contains("--verify-launch"), let saved = UserDefaults.standard.string(forKey: "desktopPetPosition") { point = NSPointFromString(saved) }
        panel.setFrameOrigin(PetWindowPlacement.origin(for: point, size: panel.frame.size, screens: frames, fallback: frame))
    }
    func register(_ canvas: PetCanvas) {
        self.canvas = canvas
        canvas.onClick = { [weak self] in self?.showQuickChat() }
        canvas.onOpen = { [weak self] in self?.openHouse() }
        canvas.onHide = { [weak self] in self?.hide() }
        canvas.onMove = { point in if !CommandLine.arguments.contains("--verify-launch") { UserDefaults.standard.set(NSStringFromPoint(point), forKey: "desktopPetPosition") } }
        canvas.interactionBlocked = { [weak self] in self?.popover?.isShown == true }
        canvas.onCaptionChange = { [weak self] caption in self?.behaviorCaption = caption ?? "找我聊天" }
        canvas.onAmbientToggle = { [weak self] in
            guard let model = self?.model else { return }
            var settings = model.settings; settings.petAmbientEnabled.toggle(); model.updateSettings(settings)
        }
    }
    func openHouse() {
        popover?.close()
        AppDelegate.showMainWindow()
    }
    func showQuickChat() {
        guard let model else { return }
        if popover?.isShown == true { popover?.close(); return }
        guard let canvas else { return }
        let popover = NSPopover(); popover.behavior = .transient; popover.contentSize = NSSize(width: 420, height: 350)
        popover.contentViewController = NSHostingController(rootView: PetQuickChat(model: model, voice: model.voice, openHouse: { [weak self] in self?.openHouse() }))
        self.popover = popover; popover.show(relativeTo: canvas.bounds, of: canvas, preferredEdge: .minX)
        resizeQuickChat()
        popover.contentViewController?.view.window?.makeKey()
    }
    func resizeQuickChat() {
        guard let popover, let view = popover.contentViewController?.view else { return }
        view.layoutSubtreeIfNeeded()
        popover.contentSize = NSSize(width:420,height:max(350,view.fittingSize.height))
    }
    func hide() { guard let model else { return }; var settings = model.settings; settings.desktopPetEnabled = false; model.updateSettings(settings) }
    func shutdown() { canvas?.animationsEnabled = false; model?.voice.shutdown(); popover?.close(); panel?.orderOut(nil) }
    func capture(to url: URL) -> Bool {
        guard let panel, let view = panel.contentView else { return false }
        view.layoutSubtreeIfNeeded(); view.displayIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { return false }
        do { try data.write(to: url); return true } catch { return false }
    }
    var verification: [String: Any] {
        ["visible": isVisible, "floating": panel?.level == .floating, "transparent": panel?.isOpaque == false, "joinsAllSpaces": panel?.collectionBehavior.contains(.canJoinAllSpaces) == true, "width": panel?.frame.width ?? 0, "height": panel?.frame.height ?? 0, "petID": model?.settings.petID ?? "", "illustrated": canvas?.atlas?.illustrated == true, "behavior": canvas?.behaviorVerification ?? [:]]
    }
}
struct PetCanvasHost: NSViewRepresentable {
    @ObservedObject var model: AppModel
    @ObservedObject var voice: NativeVoice
    let controller: DesktopPetController
    func makeNSView(context: Context) -> PetCanvas {
        let view = PetCanvas(); controller.register(view)
        view.motion = { [weak model, weak voice] in
            PetMotion.resolve(recording: voice?.recording == true || (model?.phone?.state == .listening && model?.phone?.muted != true), busy: model?.busy == true || model?.phone?.state == .thinking, speaking: voice?.speaking == true || model?.phone?.state == .speaking, preparing: voice?.preparing == true || model?.phone?.state == .connecting, error: !(model?.error.isEmpty ?? true))
        }
        view.engaged = { [weak model] in model?.inCall == true }
        view.atlas = PetCatalog.atlas(model.settings.petID); view.followsPointer = model.settings.petFollowsPointer; view.ambientEnabled = model.settings.petAmbientEnabled
        return view
    }
    func updateNSView(_ view: PetCanvas, context: Context) { view.atlas = PetCatalog.atlas(model.settings.petID); view.followsPointer = model.settings.petFollowsPointer; view.ambientEnabled = model.settings.petAmbientEnabled }
}
struct DesktopPetView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var voice: NativeVoice
    @ObservedObject var controller: DesktopPetController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var visualMode: CallVisualMode {
        if model.inCall { return model.callVisualMode }
        if voice.speaking { return .speaking }
        if voice.preparing || model.busy { return .thinking }
        return .idle
    }
    private var title: String {
        if model.phone?.windingDown == true { return "快结束啦" }
        if model.phone?.muted == true { return "已静音" }
        if model.connectingCall { return "接通中…" }
        if model.phone?.state == .listening { return "我在听" }
        if model.phone?.state == .speaking || voice.speaking { return "我在讲" }
        if model.busy || voice.preparing || model.phone?.state == .thinking { return "想一想…" }
        return controller.behaviorCaption
    }
    var body: some View {
        VStack(spacing: 4) {
            PetCanvasHost(model: model, voice: voice, controller: controller).frame(width: 174, height: 174).help("单击聊天，双击打开对话；轻轻来回摸摸莉莉，或右键一起玩。").background { if visualMode != .idle { Circle().fill(visualMode.color.opacity(0.09)).overlay(Circle().stroke(visualMode.color.opacity(0.22),lineWidth:2)).frame(width:155,height:155) } }
            Group {
                if let subtitle = model.petCallSubtitle {
                    Text(subtitle.text).font(.system(size:14,weight:.medium,design:.rounded)).lineLimit(1).truncationMode(.tail).foregroundStyle(subtitle.isWarning ? Color(red:0.76,green:0.33,blue:0.12) : Color.ink).padding(.horizontal,8).padding(.trailing,model.canStopOnPet ? 30 : 0).help(subtitle.text)
                } else if !model.artworkActivity.isEmpty {
                    HStack(spacing:6) {
                        if reduceMotion { Image(systemName: "paintbrush").foregroundStyle(Color.sage) }
                        else { ProgressView().controlSize(.small) }
                        Text(model.artworkActivity).font(.system(size:14,weight:.medium,design:.rounded)).foregroundStyle(Color.ink).lineLimit(1)
                    }.padding(.horizontal,8).padding(.trailing,model.canStopOnPet ? 30 : 0)
                } else if model.inCall && visualMode == .speaking {
                    DuplexLevels(input:model.isCallListeningActive ? (model.phone?.inputLevel ?? 0) : 0,output:model.phone?.outputLevel ?? 0,muted:!model.isCallListeningActive).frame(height:25).padding(.trailing,model.canStopOnPet ? 30 : 0)
                } else if visualMode != .idle {
                    ActivityWave(mode:visualMode,level:model.inCall ? model.callVisualLevel : 0.35).frame(width:100,height:25).padding(.trailing,model.canStopOnPet ? 30 : 0)
                } else {Text(title).font(.system(size:17,weight:.semibold,design:.rounded)).foregroundStyle(Color.ink).padding(.horizontal,13).padding(.vertical,5).background(Color.lilac.opacity(0.97),in:Capsule())}
            }
                .frame(width: 210,height:32)
                .overlay(alignment: .trailing) {
                    if model.canStopOnPet {
                        Button { model.stopFromPet() } label: { Image(systemName: model.inCall || model.busy ? "stop.fill" : "speaker.slash.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(model.inCall ? Color(red:0.80,green:0.24,blue:0.32) : Color.sage).frame(width: 28, height: 28).background(Color.paper, in: Circle()).overlay(Circle().stroke(Color.lilacEdge.opacity(0.45), lineWidth: 1)) }.buttonStyle(.plain).help(model.inCall ? "停下本轮，保持通话" : "停一下").accessibilityLabel(model.inCall ? "停下本轮" : "停止朗读").padding(.trailing, 7)
                    }
                }
            HStack(spacing: 8) {
                Button { controller.showQuickChat() } label: { Image(systemName: "bubble.left.fill").font(.system(size: 18)).frame(width: 42, height: 40) }.help("聊天").accessibilityLabel("聊天")
                PhoneButton(model: model, compact: true).padding(2)
                Button { controller.openHouse() } label: { Image(systemName: "house.fill").font(.system(size: 18)).frame(width: 42, height: 40) }.help("打开对话").accessibilityLabel("打开对话")
            }.padding(.horizontal, 6).padding(.vertical, 2).buttonStyle(.plain).foregroundStyle(Color.sage)
                .background { Capsule().fill(Color.paper.opacity(0.97)).shadow(color: Color.ink.opacity(0.10), radius: 5, x: 0, y: 2) }
        }.frame(width: 210, height: 284).background(.clear)
    }
}
struct PetQuickChat:View {
    @ObservedObject var model:AppModel
    @ObservedObject var voice:NativeVoice
    var openHouse:()->Void
    @FocusState private var inputFocused:Bool
    var body:some View {
        let visualMessage = model.latestAssistantVisualMessage
        let draftLength = model.draftLength
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:9) {UnicornPicture().frame(width:30,height:34);Text("莉莉").font(.system(size:21,weight:.semibold,design:.rounded));Spacer();Button(action:openHouse) {Image(systemName:"arrow.up.left.and.arrow.down.right").font(.system(size:17)).padding(7)}.buttonStyle(.plain).help("打开对话")}
            Text(model.quickChatDisplayText)
                .font(.system(size:18)).lineSpacing(5).lineLimit(4).frame(maxWidth:.infinity,minHeight:62,alignment:.topLeading)
            if let art = visualMessage?.artwork, let image = CachedImages.image(at:art.url) {
                Button(action:openHouse) { Image(nsImage:image).resizable().scaledToFit().frame(maxHeight:160).clipShape(RoundedRectangle(cornerRadius:12)) }.buttonStyle(.plain).help("打开这幅画")
            } else if let scene = model.quickChatScene, let url = scene.url, let image = CachedImages.image(at:url) {
                Button(action:openHouse) {
                    VStack(alignment:.leading,spacing:6) {
                        Image(nsImage:image).resizable().scaledToFit().frame(maxHeight:148).clipShape(RoundedRectangle(cornerRadius:12))
                        Text("看图 · "+scene.title).font(.system(size:14,weight:.semibold,design:.rounded)).foregroundStyle(Color.sage)
                    }
                }.buttonStyle(.plain).help("打开这幅画")
            }
            if let visualMessage, let word = visualMessage.word {
                let readable = model.canReadWord(in: visualMessage)
                let readingWord = model.readingTarget == .word(visualMessage.id) && (model.readingPreparing || model.readingSpeaking)
                let card = HStack(spacing:14) {
                    VStack(alignment:.leading,spacing:3) {
                        Text(word.pinyin).font(.system(size:13)).foregroundStyle(Color.quiet)
                        Text(word.hanzi).font(.system(size:22,weight:.bold,design:.rounded))
                    }
                    Spacer()
                    HStack(spacing:10) {
                        Text(word.english).font(.system(size:17,weight:.medium,design:.rounded))
                        if readable {
                            Image(systemName:readingWord ? (model.readingPreparing ? "ellipsis" : "stop.fill") : "speaker.wave.2.fill")
                                .font(.system(size:13,weight:.bold)).foregroundStyle(.white)
                                .frame(width:28,height:28).background(Circle().fill(readingWord ? Color.sage : Color.mintEdge))
                        }
                    }
                }.padding(.horizontal,14).padding(.vertical,10).toyCard(.mint,readingWord ? Color.sage.opacity(0.6) : Color.sage.opacity(0.28),radius:14)
                    .contentShape(RoundedRectangle(cornerRadius:14))
                if readable {
                    Button { model.readWord(in:visualMessage.id) } label: { card }.buttonStyle(StoryButtonStyle())
                        .help(readingWord ? "停止朗读" : "读一读").accessibilityLabel(readingWord ? "停止朗读，\(word.hanzi)" : "读一读，\(word.hanzi)")
                } else { card }
            }
            if model.showsOpeningOptions {OpeningOptions(model:model,compact:true)}
            if !model.error.isEmpty {
                HStack(alignment:.top,spacing:8) {
                    Text(model.error).font(.system(size:14)).foregroundStyle(Color(red:0.76,green:0.33,blue:0.12)).lineLimit(2)
                    Spacer(minLength:0)
                    Button {model.error=""} label:{Image(systemName:"xmark").font(.system(size:12))}.buttonStyle(.plain).accessibilityLabel("关闭提示")
                }
            }
            if !model.voiceNotice.isEmpty {
                HStack(alignment:.top,spacing:8) {
                    Text(model.voiceNotice).font(.system(size:13)).foregroundStyle(Color.quiet).lineLimit(2)
                    Spacer(minLength:0)
                    Button {model.dismissVoiceNotice()} label:{Image(systemName:"xmark").font(.system(size:12))}.buttonStyle(.plain).accessibilityLabel("关闭声音提示")
                }
            }
            HStack(spacing:10) {
                TextField("写给莉莉…",text:$model.draft,axis:.vertical).textFieldStyle(.plain).font(.system(size:17)).lineLimit(1...3).focused($inputFocused).onSubmit{model.send()}.disabled(model.busy)
                if (voice.speaking || voice.preparing) && !model.busy {
                    Button { voice.stopSpeaking() } label: { Image(systemName:"speaker.slash.fill").font(.system(size:16,weight:.semibold)).foregroundStyle(Color.sage) }.buttonStyle(.plain).help("停止朗读").accessibilityLabel("停止朗读")
                }
                if model.busy {
                    Button("停一下") { model.cancel() }.font(.system(size:14,weight:.semibold)).buttonStyle(.bordered)
                } else if draftLength > 0 {
                    Button {model.send()} label:{Image(systemName:"arrow.up.circle.fill").font(.system(size:29))}.buttonStyle(.plain).disabled(model.holdingCallDraft || draftLength > AppModel.messageLimit).help(model.phone?.windingDown == true ? "通话结束后可发送" : model.connectingCall ? "接通后发送" : "发送")
                }
                PhoneButton(model:model,compact:true)
            }.padding(12).toyCard(.white,.lilacEdge.opacity(0.5),radius:17)
            if draftLength > AppModel.messageLimit { Text("已超过 \(AppModel.messageLimit) 字，请精简一下").font(.system(size:13)).foregroundStyle(Color.quiet) }
            if model.inCall {
                HStack(spacing:12) {
                    VStack(alignment:.leading,spacing:3) {
                        if let hint = model.callCorrectionHint {
                            Text(hint).font(.system(size:14,weight:.medium)).foregroundStyle(Color(red:0.76,green:0.33,blue:0.12)).lineLimit(2)
                        }
                        if let preview = model.callTranscriptPreview {
                            Text(preview).font(.system(size:14,weight:.medium)).foregroundStyle(Color.ink).lineLimit(2)
                        } else if model.callCorrectionHint == nil {
                            Text(model.phone?.listeningHint.isEmpty == false ? model.phone!.listeningHint : model.callStatusTitle).font(.system(size:15,weight:.medium)).foregroundStyle(model.callVisualMode.color).lineLimit(2)
                        }
                    }
                    Spacer()
                    Button {model.phone?.toggleMute()} label:{Label(model.phone?.muted == true ? "开麦" : "静音",systemImage:model.phone?.muted == true ? "mic.slash" : "mic").font(.system(size:15))}.buttonStyle(.plain).disabled(model.voiceCorrectionActive || model.phone?.windingDown == true)
                }.padding(.horizontal,4).padding(.vertical,6)
                VoiceCallControls(model:model,compact:true)
            } else if model.isCorrectingVoice {
                VoiceCorrectionEditor(model: model)
            }
        }.padding(18).frame(width:420).frame(minHeight:330,alignment:.topLeading).background(Color.paper).foregroundStyle(Color.ink)
            .onAppear {inputFocused = !model.inCall}
            .onChange(of:model.inCall) {_,active in if active {inputFocused=false}; DesktopPetController.shared.resizeQuickChat()}
            .onChange(of:model.draft) {_,text in if !text.isEmpty && !model.inCall {inputFocused=true}}
            .onChange(of:draftLength > AppModel.messageLimit) {_,_ in DesktopPetController.shared.resizeQuickChat()}
            .onChange(of:model.error) {_,_ in DesktopPetController.shared.resizeQuickChat()}
            .onChange(of:model.voiceNotice) {_,_ in DesktopPetController.shared.resizeQuickChat()}
            .onChange(of:model.latestAssistantVisualMessage?.artwork?.id) {_,_ in DesktopPetController.shared.resizeQuickChat()}
            .onChange(of:model.latestAssistantVisualMessage?.sceneID) {_,_ in DesktopPetController.shared.resizeQuickChat()}
            .onChange(of:model.latestAssistantVisualMessage?.word) {_,_ in DesktopPetController.shared.resizeQuickChat()}
            .onChange(of:model.isCorrectingVoice) {_,_ in DesktopPetController.shared.resizeQuickChat()}
            .onChange(of:model.phone?.latestVoiceInputID) {_,_ in DesktopPetController.shared.resizeQuickChat()}
    }
}
