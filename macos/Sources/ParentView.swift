import SwiftUI

struct ParentView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var tab = 0
    @State private var key = ""
    @State private var keyMessage = ""
    @State private var changingKey = false
    @State private var confirmClear = false
    @State private var confirmForgetKey = false
    init(model:AppModel,initialTab:Int=0) {self.model=model;_tab=State(initialValue:initialTab)}
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack { VStack(alignment: .leading, spacing: 7) { Text("故事屋设置").font(.system(size: 22, weight: .medium)); EmptyView() }; Spacer(); Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 13)).padding(7) }.buttonStyle(.plain) }
            Picker("设置分类", selection: $tab) { Text(model.pendingCount > 0 ? "记忆小花园 (\(model.pendingCount))" : "记忆小花园").tag(0); Text("陪伴与声音").tag(1); Text("连接与数据").tag(2) }.labelsHidden().pickerStyle(.segmented).accessibilityLabel("设置分类")
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if !model.error.isEmpty { Text(model.error).font(.system(size: 15)).foregroundStyle(Color.peachEdge) }
                    if tab == 0 { memoryTab }
                    if tab == 1 { settingsTab }
                    if tab == 2 { dataTab }
                }.padding(.vertical, 6)
            }
        }.padding(28).frame(width: 780, height: 650).background(Color.paper).foregroundStyle(Color.ink)
        .onAppear { if !model.cloudAvailable { tab = 2 }; changingKey = model.connectionIssue != nil }
        .alert("清空这台 Mac 上的对话与资料？", isPresented: $confirmClear) { Button("先留着", role: .cancel) {}; Button("确认清空", role: .destructive) { model.clearData() } } message: { Text("当前对话将结束，对话记录、配图、记忆、故事和绘本进度将被删除。设置、连接和今日调用次数会保留。") }
        .alert("删除已保存的连接？", isPresented: $confirmForgetKey) { Button("取消", role: .cancel) {}; Button("确认删除", role: .destructive) { do { try model.forgetKey(); changingKey = false; keyMessage = "已删除本机连接。" } catch { keyMessage = error.localizedDescription } } } message: { Text("删除后需要重新填写密钥才能和莉莉聊天或打电话。") }
    }
    private var memoryTab: some View {
        VStack(alignment: .leading, spacing: 17) {
            if !model.settings.memoryEnabled {
                note("记忆小花园已关闭。莉莉已暂停使用和添加记忆，可在“陪伴与声音”中重新开启。", icon: "pause.circle")
            } else {
                note("莉莉会把聊到的兴趣和词汇放在这里。点“记住”后，莉莉就能在以后的聊天中用到它们。", icon: "leaf")
            }
            section("等待确认", count: model.memories.filter { $0.status == "pending" }.count)
            ForEach(model.memories.filter { $0.status == "pending" }) { memory in NativeMemoryRow(memory: memory, memoryEnabled: model.settings.memoryEnabled, onSave: model.updateMemory, onDelete: { model.removeMemory(memory) }) }
            if !model.memories.contains(where: { $0.status == "pending" }) { empty("还没有待确认的记忆。") }
            section("已经记住", count: model.memories.filter { $0.status == "approved" }.count)
            ForEach(model.memories.filter { $0.status == "approved" }) { memory in NativeMemoryRow(memory: memory, memoryEnabled: model.settings.memoryEnabled, onSave: model.updateMemory, onDelete: { model.removeMemory(memory) }) }
            if !model.memories.contains(where: { $0.status == "approved" }) { empty("这里还是一片空白，慢慢了解就好。") }
            Text("确认新记忆后可以接着聊。修改或删除已记住的内容后，会开启新对话。").font(.system(size: 14)).lineSpacing(5).foregroundStyle(Color.quiet)
        }
    }
    private var settingsTab: some View {
        VStack(alignment: .leading, spacing: 22) {
            row("莉莉的声音", detail: "可以试听；通话中的更换在下次接通时生效。") {
                Picker("声音", selection: Binding(get: { model.settings.voiceStyle }, set: { var s = model.settings; s.voiceStyle = $0;s.voiceBackend="auto"; model.updateSettings(s) })) {
                    ForEach(VoiceStyle.ids,id:\.self) {Text(VoiceStyle.title($0)).tag($0)}
                }.labelsHidden().frame(width: 180)
            }
            row("朗读方式", detail: "仅影响文字朗读与试听；老师声音在本机生成，首次准备需要几秒，电话交流仍需联网。") { Picker("声音引擎", selection: Binding(get: { model.settings.voiceBackend }, set: { var s = model.settings; s.voiceBackend = $0; model.updateSettings(s) })) { Text("跟随莉莉的声音").tag("auto"); Text("旧版本机声音").tag("local-f5"); Text("系统声音 · 低延迟").tag("system") }.labelsHidden().frame(width: 200) }
            VoiceStatusView(voice: model.voice,inCall:model.inCall)
            row("显示桌宠", detail: "") { Toggle("显示桌宠", isOn: Binding(get: { model.settings.desktopPetEnabled }, set: { var s = model.settings; s.desktopPetEnabled = $0; model.updateSettings(s) })).labelsHidden().toggleStyle(.switch) }
            row("启动时只显示桌宠", detail: "开启后日常打开直接陪在桌面；双击莉莉或点小房子随时打开主窗口。") { Toggle("启动时只显示桌宠", isOn: Binding(get: { model.settings.launchInPetMode }, set: { var s = model.settings; s.launchInPetMode = $0; model.updateSettings(s) })).labelsHidden().toggleStyle(.switch).disabled(!model.settings.desktopPetEnabled) }
            row("桌宠形象", detail: "") { Picker("伙伴形象", selection: Binding(get: { model.settings.petID }, set: { var s = model.settings; s.petID = $0; model.updateSettings(s) })) { ForEach(PetCatalog.choices()) { pet in Text(pet.name).tag(pet.id) } }.labelsHidden().frame(width: 185).disabled(!model.settings.desktopPetEnabled) }
            row("靠近时回应", detail: "鼠标靠近会打招呼，轻轻来回移动可以摸摸莉莉。") { Toggle("靠近时回应", isOn: Binding(get: { model.settings.petFollowsPointer }, set: { var s = model.settings; s.petFollowsPointer = $0; model.updateSettings(s) })).labelsHidden().toggleStyle(.switch).disabled(!model.settings.desktopPetEnabled) }
            row("空闲小动作", detail: "看书、伸懒腰、玩星星；关闭后安静陪伴。") { Toggle("空闲小动作", isOn: Binding(get: { model.settings.petAmbientEnabled }, set: { var s = model.settings; s.petAmbientEnabled = $0; model.updateSettings(s) })).labelsHidden().toggleStyle(.switch).disabled(!model.settings.desktopPetEnabled) }
            row("每段对话", detail: "时间设置对新对话生效。") { Picker("时长", selection: Binding(get: { model.settings.sessionMinutes }, set: { var s = model.settings; s.sessionMinutes = $0; model.updateSettings(s) })) { Text("5 分钟").tag(5); Text("10 分钟").tag(10); Text("15 分钟").tag(15) }.labelsHidden().frame(width: 135) }
            row("一点点英语", detail: "聊天时，莉莉会顺着话题教几个英语单词。") { Toggle("英语", isOn: Binding(get: { model.settings.english }, set: { var s = model.settings; s.english = $0; model.updateSettings(s) })).labelsHidden().toggleStyle(.switch) }
            row("自动朗读", detail: "文字对话收到回复后自动读出来。") { Toggle("自动朗读", isOn: Binding(get: { model.settings.speaks }, set: { var s = model.settings; s.speaks = $0; model.updateSettings(s) })).labelsHidden().toggleStyle(.switch) }
            row("记忆小花园", detail: "关闭后不再读取确认记忆或新增候选。") { Toggle("记忆", isOn: Binding(get: { model.settings.memoryEnabled }, set: { var s = model.settings; s.memoryEnabled = $0; model.updateSettings(s) })).labelsHidden().toggleStyle(.switch) }
            HStack { Text("今日云端调用").font(.system(size: 16)); Spacer(); Text("\(model.operations) 次").font(.system(size: 21, design: .rounded)).foregroundStyle(Color.sage) }
        }
    }
    private var dataTab: some View {
        let usingEnvironmentKey = !(ProcessInfo.processInfo.environment["OPENAI_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(model.connectionIssue != nil ? "更换连接" : (model.cloudAvailable ? "已保存连接" : "连接莉莉")).font(.system(size: 23, weight: .bold, design: .rounded))
                Spacer()
                if model.cloudAvailable { Button(changingKey ? "收起" : "更换连接") { changingKey.toggle() }.font(.system(size: 16)) }
            }
            Text(model.connectionIssue != nil ? "请输入新密钥并保存。" : (usingEnvironmentKey ? "当前使用环境变量中的密钥。" : model.cloudAvailable ? "这台 Mac 会自动使用已保存的连接。" : "保存连接后，就能和莉莉聊天、打电话和画画。")).font(.system(size: 16)).foregroundStyle(Color.quiet)
            Text("聊天、通话和画画由 OpenAI 云端处理。绘本跟读录音在这台 Mac 上识别和回放。").font(.system(size: 15)).lineSpacing(6).foregroundStyle(Color.quiet)
            if !model.cloudAvailable || changingKey {
                HStack { SecureField("OpenAI 密钥", text: $key).textFieldStyle(.roundedBorder); Button("保存连接") { do { try model.saveKey(key); key = ""; changingKey = false; keyMessage = "已保存，这台 Mac 会自动连接。" } catch { keyMessage = error.localizedDescription } }.disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }.font(.system(size: 16))
                if !model.cloudAvailable && model.connectionIssue == nil { Button("恢复已保存的连接") { model.reconnectSavedKey() }.font(.system(size: 16)) }
            }
            if !keyMessage.isEmpty { Text(keyMessage).font(.system(size: 14)).foregroundStyle(Color.quiet) }
            if changingKey { Button("删除已保存的连接…", role: .destructive) { confirmForgetKey = true }.font(.system(size: 16)) }
            Divider().padding(.vertical, 4)
            Text("本机数据").font(.system(size: 23, weight: .bold, design: .rounded))
            Text("这台 Mac 会保存对话文字、确认的语音转写、配图、记忆、故事和绘本进度。在侧栏可以单独删除一段对话。").font(.system(size: 15)).lineSpacing(6).foregroundStyle(Color.quiet)
            HStack { Button("导出记忆、故事摘要与设置…") { model.exportData() }; Button("清空本机对话与资料…", role: .destructive) { confirmClear = true } }
        }
    }
    private func note(_ text: String, icon: String) -> some View { HStack(alignment: .top, spacing: 10) { Image(systemName: icon).foregroundStyle(Color.sage); Text(text).font(.system(size: 15)).lineSpacing(6).foregroundStyle(Color.quiet) }.padding(15).frame(maxWidth: .infinity, alignment: .leading).background(Color.softSage.opacity(0.55), in: RoundedRectangle(cornerRadius: 9)) }
    private func section(_ title: String, count: Int) -> some View { HStack { Text(title).font(.system(size: 16, weight: .medium)); Text("\(count)").font(.system(size: 14)).foregroundStyle(Color.quiet) } }
    private func empty(_ text: String) -> some View { Text(text).font(.system(size: 15)).foregroundStyle(Color.quiet.opacity(0.85)).padding(.vertical, 9) }
    private func row<V: View>(_ title: String, detail: String, @ViewBuilder content: () -> V) -> some View { HStack { VStack(alignment: .leading, spacing: 8) { Text(title).font(.system(size: 16, weight: .medium)); if !detail.isEmpty { Text(detail).font(.system(size: 14)).foregroundStyle(Color.quiet) } }; Spacer(); content() } }
}
struct VoiceStatusView: View {
    @ObservedObject var voice: NativeVoice
    var inCall=false
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack { Text(voice.backendStatus).font(.system(size: 14)).foregroundStyle(Color.quiet); Spacer(); Button(inCall ? "通话结束后试听" : voice.speaking || voice.preparing ? "停止试听" : "试听这个声音") { if voice.speaking || voice.preparing { voice.stopSpeaking() } else { voice.speak(VoiceStyle.sample) } }.font(.system(size: 14)).disabled(inCall) }
            if !voice.voiceNotice.isEmpty { Text(voice.voiceNotice).font(.system(size: 14)).foregroundStyle(Color.peachEdge) }
        }.padding(12).background(Color.softSage.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }
}
struct NativeMemoryRow: View {
    var memory: Memory
    var memoryEnabled: Bool = true
    var onSave: (Memory) -> Bool
    var onDelete: () -> Void
    @State private var editing = false
    @State private var draft = ""
    private var kindLabel: String {
        switch memory.kind {
        case "interest": return "兴趣"
        case "word": return "词汇"
        case "english": return "英语"
        default: return "记录"
        }
    }
    private func saveEdit() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var updated = memory
        updated.text = trimmed
        if onSave(updated) { editing = false }
    }
    var body: some View {
        HStack(spacing: 12) {
            Circle().fill(memory.status == "approved" ? (memoryEnabled ? Color.sage.opacity(0.7) : Color.quiet.opacity(0.45)) : Color.orange.opacity(0.5)).frame(width: 6, height: 6)
            VStack(alignment: .leading, spacing: 7) {
                if editing {
                    TextField("修改记忆", text: $draft).textFieldStyle(.roundedBorder).onSubmit { saveEdit() }
                } else {
                    HStack(spacing: 8) {
                        Text(kindLabel).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.sage).padding(.horizontal, 7).padding(.vertical, 2).background(Color.softSage.opacity(0.8), in: Capsule())
                        Text(memory.text).font(.system(size: 16))
                    }
                }
                Text(memory.status == "approved" ? (memoryEnabled ? "已确认 · 以后聊天可以用到" : "已确认 · 记忆已暂停") : "原话依据：\(memory.evidence)").font(.system(size: 13)).foregroundStyle(Color.quiet)
            }
            Spacer()
            if editing {
                Button("取消") { editing = false; draft = memory.text }
                Button("保存") { saveEdit() }.disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else {
                Button { draft = memory.text; editing = true } label: { Image(systemName: "pencil").font(.system(size: 16)) }.buttonStyle(.plain).help("编辑记忆").accessibilityLabel("编辑记忆")
                if memory.status == "pending" { Button("记住") { var m = memory; m.status = "approved"; _ = onSave(m) } }
            }
            Button(action: onDelete) { Image(systemName: "trash").font(.system(size: 16)).foregroundStyle(Color.quiet) }.buttonStyle(.plain).help("删除记忆").accessibilityLabel("删除记忆")
        }.padding(.vertical, 10)
    }
}
