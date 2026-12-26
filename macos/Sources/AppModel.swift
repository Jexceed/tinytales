import Foundation
import SwiftUI
import AppKit
import Combine

@MainActor private final class ConversationRuntime {
    let session: StorySession
    init(id: String) { session = StorySession(conversationID:id) }
    var engine:CompanionEngine?
    var work:Task<Void,Never>?
    var requestID=UUID()
    var streamingID:UUID?
    var openedArchive: (storyID:String, openedAt:Date, cover:URL?)?
    var restoredAt: Date?
    var useRestoredArtwork = false
}

@MainActor final class AppModel: ObservableObject {
    @Published private(set) var selectedConversationID=UUID().uuidString
    @Published private(set) var conversationTitle="莉莉"
    @Published private(set) var conversationUpdatedAt:Date?
    // A new composer is not a sidebar record until a user message is sent.
    @Published private(set) var isConversationStarted=false
    @Published private var conversationCache:[String:ConversationSnapshot]=[:]
    @Published private var savedConversations: [String:SavedConversation] = [:]
    private var runtimeConversationIDs:[String]=[]
    // Sidebar position and view identity do not change when a bookmark is opened.
    private var sidebarOrder:[String]=[]
    private var sidebarNavigationID=""
    private var associatedStoryIDs:Set<String>=[]
    private var linkedStoryID:String?
    private var conversationRevision=0
    private var pendingNewDraft=""
    private var pendingNewCorrection=""
    @Published var messages: [ChatMessage] = []
    @Published var isCorrectingVoice=false
    @Published var voiceCorrectionText=""
    @Published private var voiceCorrectionID:UUID?
    private var voiceCorrectionMutedMicrophone=false
    var voiceCorrectionActive:Bool { voiceCorrectionID != nil || isCorrectingVoice }
    private var voiceControlWork:Task<Void,Never>?
    private var voiceConversationStates:[String:(title:String,linkedStoryID:String?,associatedStoryIDs:Set<String>,updatedAt:Date?,useRestoredArtwork:Bool)]=[:]
    @Published var stories: [Story] = []
    @Published var memories: [Memory] = []
    @Published var settings = PartnerSettings()
    @Published var draft = ""
    static let messageLimit = 600
    var draftLength: Int { draft.trimmingCharacters(in: .whitespacesAndNewlines).count }
    var correctionLength: Int { voiceCorrectionText.trimmingCharacters(in: .whitespacesAndNewlines).count }
    @Published var choosingStory = false
    @Published var browsing = false
    @Published private(set) var entryOrigin = ConversationEntry.text
    @Published private(set) var openingConsumed = false
    @Published var selectedStarter:StoryStarter?
    @Published var storyDirection = ""
    @Published var busy = false
    @Published var activity = ""
    @Published var error = ""
    @Published var showParent = false
    @Published var cloudAvailable = false
    @Published var operations = 0
    @Published private(set) var phone: RealtimeCall?
    @Published private var startingCall = false
    enum ReadingTarget: Equatable { case message(UUID), word(UUID) }
    @Published private(set) var readingTarget: ReadingTarget?
    @Published private(set) var readingPreparing = false
    @Published private(set) var readingSpeaking = false
    @Published var voiceNotice = ""
    let voice: NativeVoice
    let bookReader: PictureBookReader
    let courseEngine: PowerUpCourseEngine
    private var voiceObservers: Set<AnyCancellable> = []
    private var bookObserver: AnyCancellable?
    private var courseObserver: AnyCancellable?
    private var teacherSpeech:TeacherSpeechClient?
    let store: LocalStore
    private var conversationRuntimes:[String:ConversationRuntime]=[:]
    private func runtime(for id:String) -> ConversationRuntime {
        if let existing=conversationRuntimes[id] {return existing}
        let created=ConversationRuntime(id:id);conversationRuntimes[id]=created;return created
    }
    var storySession:StorySession {runtime(for:selectedConversationID).session}
    private let keyProvider: () -> String?
    private let modelFactory: (String) -> PartnerModel
    private let callFactory: ((LocalStore,String,String,StorySession)->RealtimeCall)?
    private let now: () -> Date
    private let replySpeaker:((String)->Void)?
    private let loadArtworkIndex: @Sendable (URL) -> ArtworkThumbnailIndex
    @Published private var archiveIndex = ArtworkThumbnailIndex()
    private var archiveVersion: ArtworkThumbnailIndex.Version?
    private var archiveLoad: Task<Void,Never>?
    private var celebrations = ArtworkCelebrations()
    private var authorizedKey: String?
    @Published private(set) var connectionIssue: String?
    private var connectionKey: String? { connectionIssue == nil ? authorizedKey : nil }
    private var engine:CompanionEngine? {conversationRuntimes[selectedConversationID]?.engine}
    private var callWork: Task<Void, Never>?
    private var phoneObserver: AnyCancellable?
    private var generation = UUID()
    private var priorStoryDraft = ""
    private var priorBrowsing = true
    var showsOpeningOptions:Bool {
        !openingConsumed && entryOrigin == .text && !inCall && !busy && !messages.contains { $0.source != "welcome" }
    }
    func chooseOpening(_ choice:OpeningPrompt) {
        guard showsOpeningOptions else{return}
        preparePrompt(choice.text)
    }
    func enterVoiceConversation() {
        if choosingStory {cancelStory()}
        browsing=false;entryOrigin = .voice;openingConsumed=true
        selectedStarter=nil;storyDirection=""
    }
    private func enterTextConversation() {browsing=false;entryOrigin = .text;openingConsumed=true}
    var pendingCount: Int { memories.filter { $0.status == "pending" }.count }
    var shouldOpenMainWindowOnLaunch: Bool { !settings.desktopPetEnabled || !settings.launchInPetMode || !cloudAvailable }
    var canStopOnPet: Bool { inCall ? (phone?.canStopCurrentTurn == true) : (voice.speaking || voice.preparing || busy) }
    func stopFromPet() {
        if inCall { stopVoiceTurn() }
        else if busy { cancel() }
        else { voice.stopSpeaking() }
    }
    func endCallWhenHidingPet(mainWindowVisible: Bool) {
        if inCall && !mainWindowVisible { toggleCall() }
    }
    var petCallSubtitle: (text: String, isWarning: Bool)? {
        guard inCall, let phone else { return nil }
        if phone.windingDown { return (callBannerTitle, false) }
        if phone.inputNeedsCorrection {
            return (phone.listeningHint.isEmpty ? "这句没听清，再说一次吧" : phone.listeningHint, true)
        }
        if !phone.inputTranscript.isEmpty {
            return ((phone.inputPreviewIsFinal ? "你说：" : "暂时听到：") + phone.inputTranscript, false)
        }
        if !phone.artworkStatus.isEmpty { return nil }
        if !phone.listeningHint.isEmpty, phone.state != .speaking {
            return (phone.listeningHint, false)
        }
        return nil
    }
    var latestAssistantVisualMessage: ChatMessage? {
        conversationMessages.last(where: { !$0.isUser && !$0.isRetracted })
    }
    var quickChatDisplayText: String {
        if let streaming = latestAssistantVisualMessage, streaming.isStreaming, !streaming.text.isEmpty {
            return streaming.text
        }
        if busy { return activity.isEmpty ? "莉莉在想…" : activity }
        return latestAssistantVisualMessage?.text ?? (entryOrigin == .voice ? "莉莉在这里。" : "你好，想聊些什么？")
    }
    var quickChatScene: Scene? {
        guard let id = latestAssistantVisualMessage?.sceneID else { return nil }
        return Scene.all.first { $0.id == id }
    }
    var quickChatWord: WordCard? { latestAssistantVisualMessage?.word }
    func dismissVoiceNotice() { voice.voiceNotice = "" }
    private func startReading(_ text: String, target: ReadingTarget) {
        voice.speak(text)
        readingTarget = voice.preparing || voice.speaking ? target : nil
    }
    private func toggleReading(_ text: String, target: ReadingTarget) {
        if readingTarget == target {
            voice.stopSpeaking()
        } else {
            startReading(text, target:target)
        }
    }
    func toggleReadMessage(in messageID: UUID) {
        guard !inCall, let message = conversationMessages.first(where: { $0.id == messageID }),
              !message.isUser, !message.isStreaming, !message.isRetracted else { return }
        toggleReading(message.text, target:.message(messageID))
    }
    var activeSuggestions: [String] {
        guard !busy, !inCall, let last = messages.last, !last.isUser, !last.isStreaming, !last.isRetracted else { return [] }
        return last.suggestions
    }
    func chooseSuggestion(_ suggestion: String) {
        let text = suggestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy, !inCall else { return }
        if cloudAvailable { send(text) } else { preparePrompt(text) }
    }
    var inCall: Bool { startingCall || phone?.active == true }
    var canToggleCall: Bool { inCall || !busy }
    var connectingCall: Bool { startingCall || phone?.state == .connecting }
    var holdingCallDraft: Bool { connectingCall || phone?.windingDown == true }
    var artworkActivity: String { phone?.artworkStatus ?? "" }
    var isCallListeningActive: Bool {
        guard let phone else { return false }
        return phone.active && !phone.muted && !phone.windingDown
    }
    var callBannerTitle: String {
        if phone?.windingDown == true { return "这一段快结束啦" }
        if !artworkActivity.isEmpty { return artworkActivity }
        if phone?.inputNeedsCorrection == true { return "这句没听清" }
        if phone?.verifyingInput == true && phone?.state != .speaking { return "正在听清这句话" }
        if connectingCall { return "正在接通" }
        if phone?.state == .speaking { return isCallListeningActive ? "莉莉在讲，也在听" : "莉莉正在讲" }
        if phone?.muted == true { return "麦克风已静音" }
        switch phone?.state {
        case .connecting: return "正在接通"
        case .listening: return "你说，莉莉在听"
        case .thinking: return "莉莉在想"
        default: return "打电话"
        }
    }
    var callCorrectionHint: String? {
        guard let phone, phone.inputNeedsCorrection else { return nil }
        return phone.listeningHint.isEmpty ? "这句没听清，可以重说或修改。" : phone.listeningHint
    }
    var callTranscriptPreview: String? {
        guard let phone, !phone.inputTranscript.isEmpty else { return nil }
        return (phone.inputPreviewIsFinal ? "你说：" : "暂时听到：") + phone.inputTranscript
    }
    var callCaption: String {
        if connectingCall { return "正在接通…" }
        guard let phone, phone.active else { return "打个电话，直接聊聊" }
        if phone.windingDown { return callBannerTitle }
        if phone.muted { return "麦克风已静音" }
        switch phone.state { case .connecting: return "正在接通…"; case .listening: return "已接通，想说什么就说吧"; case .thinking: return "莉莉正在想一想…"; case .speaking: return "莉莉正在说，你也可以接话"; case .ended: return "通话已结束" }
    }
    init(store: LocalStore, keyProvider: @escaping () -> String? = Credentials.load, modelFactory: @escaping (String) -> PartnerModel = { OpenAIClient(key: $0) }, callFactory: ((LocalStore,String,String,StorySession)->RealtimeCall)? = nil, now: @escaping () -> Date = Date.init, loadArtworkIndex: @escaping @Sendable (URL) -> ArtworkThumbnailIndex = { ArtworkThumbnailIndex.load(from:$0) }, replySpeaker:((String)->Void)? = nil, booksDirectory: URL = PictureBookLibrary.defaultDirectory, bookAudio: PictureBookAudioPlaying? = nil, englishRecognizer: EnglishReadAloudRecognizing? = nil, nativeVoice: NativeVoice? = nil, coursesDirectory: URL = PowerUpLibrary.defaultDirectory, courseAudio: PowerUpAudioPlaying? = nil, courseEnglishSpeaker: PowerUpEnglishSpeaking? = nil) {
        self.store = store; self.keyProvider = keyProvider; self.modelFactory = modelFactory; self.callFactory=callFactory
        self.voice = nativeVoice ?? NativeVoice()
        self.now=now
        self.replySpeaker=replySpeaker
        self.loadArtworkIndex=loadArtworkIndex
        self.bookReader = PictureBookReader(store: store, libraryRoot: booksDirectory, audio: bookAudio, englishRecognizer: englishRecognizer)
        self.courseEngine = PowerUpCourseEngine(store: store, coursesRoot: coursesDirectory, audio: courseAudio, englishRecognizer: englishRecognizer, englishSpeaker: courseEnglishSpeaker)
        voice.$preparing.combineLatest(voice.$speaking)
            .removeDuplicates { $0 == $1 }
            .sink { [weak self] preparing, speaking in
                guard let self else { return }
                self.readingPreparing = preparing
                self.readingSpeaking = speaking
                if !preparing && !speaking {
                    self.readingTarget = nil
                    self.bookReader.lilySpeechDidFinish()
                    self.courseEngine.lilySpeechDidFinish()
                }
            }.store(in: &voiceObservers)
        voice.$voiceNotice.sink { [weak self] notice in
            self?.voiceNotice = notice
        }.store(in: &voiceObservers)
        voice.onRecordingLevel = { [weak self] level in
            self?.bookReader.recordingLevel = level
            self?.courseEngine.recordingLevel = level
        }
        bookObserver = bookReader.objectWillChange.sink { [weak self] _ in
            Task { @MainActor in self?.objectWillChange.send() }
        }
        courseObserver = courseEngine.objectWillChange.sink { [weak self] _ in
            Task { @MainActor in self?.objectWillChange.send() }
        }
        authorizedKey = keyProvider()
        cloudAvailable = connectionKey != nil
        wireBookReader()
        wireCourseEngine()
        refresh(); newConversation()
    }
    private func wireBookReader() {
        bookReader.speakLily = { [weak self] text in
            guard let self, !self.inCall else { return }
            if let replySpeaker = self.replySpeaker { replySpeaker(text) }
            else { self.voice.speak(text, forBookGuide: true) }
        }
        bookReader.stopLilySpeech = { [weak self] in
            self?.voice.stopSpeaking()
        }
        bookReader.startLocalRecording = { [weak self] onReady in
            guard let self else { return }
            try await self.voice.startRecording(onReady: onReady)
        }
        bookReader.finishLocalRecording = { [weak self] in
            self?.voice.finishRecording()
        }
        bookReader.cancelLocalRecording = { [weak self] in
            self?.voice.cancelRecording()
        }
        bookReader.isInCloudCall = { [weak self] in
            self?.inCall ?? false
        }
        bookReader.onContextChanged = { [weak self] context in
            self?.storySession.pictureBookContext = context
        }
        bookReader.onSendToCloudChat = { [weak self] prompt in
            guard let self else { return }
            if self.cloudAvailable { self.send(prompt) }
            else { self.preparePrompt(prompt) }
        }
    }
    private func wireCourseEngine() {
        courseEngine.useTeacherClips = { [weak self] in
            guard let self, self.settings.voiceBackend == "auto",
                  self.settings.voiceStyle == VoiceStyle.defaultID else { return false }
            #if arch(x86_64)
            // Migrated Apple silicon model files can exist without a usable MLX runtime.
            return true
            #else
            return self.voice.teacherSpeech == nil
            #endif
        }
        courseEngine.speakLily = { [weak self] text in
            guard let self, !self.inCall else { return }
            if let replySpeaker = self.replySpeaker { replySpeaker(text) }
            else { self.voice.speak(text, forBookGuide: true) }
        }
        courseEngine.stopLilySpeech = { [weak self] in
            self?.voice.stopSpeaking()
        }
        courseEngine.startLocalRecording = { [weak self] onReady in
            guard let self else { return }
            try await self.voice.startRecording(onReady: onReady)
        }
        courseEngine.finishLocalRecording = { [weak self] in
            self?.voice.finishRecording()
        }
        courseEngine.cancelLocalRecording = { [weak self] in
            self?.voice.cancelRecording()
        }
        courseEngine.isInCloudCall = { [weak self] in
            self?.inCall ?? false
        }
        courseEngine.onContextChanged = { [weak self] context in
            self?.storySession.powerUpContext = context
        }
        courseEngine.onSendToCloudChat = { [weak self] prompt in
            guard let self else { return }
            if self.cloudAvailable { self.send(prompt) }
            else { self.preparePrompt(prompt) }
        }
        courseEngine.onEnterCourseSpace = { [weak self] in
            self?.bookReader.exitBookSpace()
        }
    }
    func openBookShelf() {
        courseEngine.exitCourseSpace()
        bookReader.openShelf()
    }
    func openCourseShelf() {
        bookReader.exitBookSpace()
        courseEngine.openShelf()
    }
    func refresh() {
        do {
            savedConversations = Dictionary(uniqueKeysWithValues:try store.conversations().map { ($0.id,$0) })
            stories = try store.stories().filter { $0.source == "cloud" }; memories = try store.memories(); settings = try store.settings(); operations = try store.usage().operations
            rememberSidebarPositions()
        }
        catch { self.error = error.localizedDescription }
        refreshArchivedThumbnails()
    }
    deinit { archiveLoad?.cancel() }
    private func refreshArchivedThumbnails() {
        let version = ArtworkThumbnailIndex.Version(ArtworkArchive.directory)
        guard version != archiveVersion else { return }
        archiveLoad?.cancel()
        if archiveVersion?.directory != version?.directory { archiveIndex = ArtworkThumbnailIndex() }
        archiveVersion = version
        guard let version else { archiveLoad=nil; return }
        let load = loadArtworkIndex
        archiveLoad = Task.detached(priority:.utility) { [weak self] in
            let index = load(version.directory)
            guard !Task.isCancelled else { return }
            await self?.receiveArtworkIndex(index,version:version)
        }
    }
    private func receiveArtworkIndex(_ index:ArtworkThumbnailIndex, version:ArtworkThumbnailIndex.Version) {
        guard !Task.isCancelled, archiveVersion == version else { return }
        guard ArtworkThumbnailIndex.Version(ArtworkArchive.directory) == version else { refreshArchivedThumbnails(); return }
        archiveIndex=index
        archiveLoad=nil
        refreshRestoredArtwork()
        rememberSidebarPositions()
    }
    var legacyInputNotice: String? {
        if sidebarNavigationID.hasPrefix("archive:"), messages.first?.source == "archive" { return "旧版没有保存你当时说的话。" }
        if sidebarNavigationID.hasPrefix("artwork:"), messages.first?.source == "archivedArtwork" {
            return "这张画保留了下来，当时的对话原文没有留下。"
        }
        return nil
    }
    var conversationMessages: [ChatMessage] {
        var timeline = messages.filter { $0.source != "welcome" }
        guard let context = conversationRuntimes[selectedConversationID],
              context.openedArchive != nil || context.restoredAt != nil else { return timeline }
        let attached = Set(timeline.compactMap { $0.artwork?.id })
        if let opened = context.openedArchive, let excerpt = timeline.firstIndex(where:{ $0.source == "archive" }) {
            let pictures = archiveIndex.legacyPictures(for:opened.storyID, savedBy:opened.openedAt)
                .filter { !attached.contains($0.artwork.id) }.map(\.message)
            timeline.insert(contentsOf:pictures, at:excerpt + 1)
        }
        // The verified image file can survive a quit just before the reply reaches SQLite.
        if let cutoff = context.restoredAt {
            let pictures = archiveIndex.pictures(ownedBy:selectedConversationID, savedBy:cutoff)
            for entry in pictures where !attached.contains(entry.artwork.id) {
                let next = timeline.firstIndex { $0.createdAt > entry.modified } ?? timeline.endIndex
                if next < timeline.endIndex, !timeline[next].isUser, timeline[next].artwork == nil, timeline[next].text == entry.artwork.caption {
                    timeline[next].artwork = entry.artwork
                } else { timeline.insert(entry.message, at:next) }
            }
        }
        return timeline
    }
    /// Only a persisted archive row looks up a book-wide cover. Two live conversations can share a book.
    func thumbnailURL(for item:ConversationItem) -> URL? {
        if item.id.hasPrefix("artwork:") { return archiveIndex.byID[String(item.id.dropFirst(8))]?.url }
        if let storyID=item.storyID, item.id == "archive:"+storyID { return archiveIndex.cover(for:storyID) }
        if item.id != selectedConversationID, conversationCache[item.id] == nil, let record = savedConversations[item.id] {
            for id in record.artworkIDs.reversed() {
                if let url = archiveIndex.byID[id]?.url, FileManager.default.fileExists(atPath:url.path) { return url }
            }
            if let gallery = record.galleryID { return Scene.all.first { $0.id == gallery }?.url }
            if record.navigationID.hasPrefix("archive:") { return archiveIndex.legacyPictures(for:String(record.navigationID.dropFirst(8))).last?.url }
        }
        let history = item.id == selectedConversationID ? messages : conversationCache[item.id]?.messages ?? []
        var gallery: URL?
        for message in history.reversed() where !message.isRetracted {
            if let url=message.artwork?.url, FileManager.default.fileExists(atPath:url.path) { return url }
            if gallery == nil, let id=message.sceneID { gallery=Scene.all.first { $0.id==id }?.url }
        }
        if let gallery { return gallery }
        guard let opened=conversationRuntimes[item.id]?.openedArchive else { return nil }
        if let url=opened.cover, FileManager.default.fileExists(atPath:url.path) { return url }
        return archiveIndex.legacyPictures(for:opened.storyID,savedBy:opened.openedAt).last?.url
    }
    /// Big "talk to Lily" entry on a blank conversation (spec 011 UI-007).
    var showsWelcomeTalkButton:Bool { !inCall && !busy && !isConversationStarted }
    /// Word cards read aloud outside calls only, so they never compete with the call audio (UI-011).
    var canReadWords:Bool { !inCall && !busy }
    func canReadWord(in message:ChatMessage) -> Bool {
        canReadWords && !message.isUser && !message.isStreaming && !message.isRetracted && message.word != nil
    }
    func readWord(in messageID:UUID) {
        guard let message=messages.first(where:{ $0.id==messageID }), canReadWord(in:message), let word=message.word else { return }
        toggleReading(word.readAloudText, target:.word(messageID))
    }
    func beginArtworkCelebration(_ art:StoryArtwork, reduceMotion:Bool) -> Date? {
        celebrations.begin(id:art.id,savedAt:ArtworkArchive.savedAt(art),now:Date(),reduceMotion:reduceMotion)
    }
    private func refreshRestoredArtwork() {
        guard let context = conversationRuntimes[selectedConversationID], context.useRestoredArtwork else { return }
        let visual = conversationMessages.last { !$0.isRetracted && ($0.artwork != nil || $0.sceneID != nil) }
        context.session.restoredArtwork = visual?.artwork
    }
    private func clearRestoredArtwork(in context: ConversationRuntime) {
        context.useRestoredArtwork = false
        context.session.restoredArtwork = nil
    }
    private func history(excluding messageID: UUID? = nil, includeGalleryReference: Bool = false) -> [[String: Any]] {
        let eligible = messages.flatMap { message -> [[String:Any]] in
            guard message.id != messageID, message.contextApproved, message.source != "welcome", !message.isRetracted,
                  isConversationStarted || message.source != "callGreeting",
                  !(message.isUser && Safety.isPrivateConversationInput(message.text)) else { return [] }
            let text = message.isInterrupted ? message.heardText ?? "" : message.isStreaming ? "" : message.text
            guard !text.isEmpty, text != "…" else { return [] }
            var items = [["role":message.isUser ? "user" : "assistant","content":text]]
            if includeGalleryReference, let sceneID = message.sceneID {
                items.append(["role":"assistant","content":"当前展示的插画：\(sceneID)。"])
            }
            return items
        }
        return Array(eligible.suffix(12))
    }
    private func rememberSidebarPositions() {
        let rows = unorderedConversations
        let valid = Set(rows.map(\.navigationID))
        sidebarOrder.removeAll{!valid.contains($0)}
        guard sidebarOrder.count < valid.count else { return }
        let chronological = rows.sorted {
            let lhs = savedConversations[$0.id]?.sortDate ?? $0.updatedAt ?? .distantPast
            let rhs = savedConversations[$1.id]?.sortDate ?? $1.updatedAt ?? .distantPast
            return lhs == rhs ? $0.navigationID < $1.navigationID : lhs > rhs
        }
        if sidebarOrder.isEmpty { sidebarOrder = chronological.map(\.navigationID); return }
        for (i,row) in chronological.enumerated() where !sidebarOrder.contains(row.navigationID) {
            let next = chronological.dropFirst(i+1).first { sidebarOrder.contains($0.navigationID) }
            let position = next.flatMap { sidebarOrder.firstIndex(of:$0.navigationID) } ?? sidebarOrder.endIndex
            sidebarOrder.insert(row.navigationID, at:position)
        }
    }
    private var unorderedConversations:[ConversationItem] {
        var items=runtimeConversationIDs.compactMap {id -> ConversationItem? in
            if id == selectedConversationID {return isConversationStarted ? ConversationItem(id:id,title:conversationTitle,storyID:linkedStoryID,rowID:sidebarNavigationID,updatedAt:conversationUpdatedAt,isGenerating:busy,hasError:!error.isEmpty) : nil}
            guard let saved=conversationCache[id],saved.hasStarted else{return nil}
            return ConversationItem(id:id,title:saved.title,storyID:saved.linkedStoryID,rowID:saved.navigationID,updatedAt:saved.updatedAt,isGenerating:saved.busy,hasUnreadReply:saved.hasUnreadReply,hasError:!saved.error.isEmpty)
        }
        if isConversationStarted && !items.contains(where:{$0.id == selectedConversationID}) {items.append(ConversationItem(id:selectedConversationID,title:conversationTitle,storyID:linkedStoryID,rowID:sidebarNavigationID,updatedAt:conversationUpdatedAt,isGenerating:busy,hasError:!error.isEmpty))}
        let live = Set(items.map(\.id))
        items += savedConversations.values.filter { !live.contains($0.id) }.map(\.row)
        let navigationIDs = Set(items.map(\.navigationID))
        var represented=Set(items.compactMap(\.storyID))
        if isConversationStarted {represented.formUnion(associatedStoryIDs)}
        for saved in conversationCache.values where saved.hasStarted {represented.formUnion(saved.associatedStoryIDs)}
        var attached = Set(savedConversations.values.flatMap(\.artworkIDs))
        for record in savedConversations.values { represented.formUnion(record.associatedStoryIDs) }
        attached.formUnion(messages.compactMap { $0.artwork?.id })
        for cached in conversationCache.values { attached.formUnion(cached.messages.compactMap { $0.artwork?.id }) }
        for story in stories where !navigationIDs.contains("archive:" + story.id) {
            if !represented.contains(story.id) || archiveIndex.legacyPictures(for:story.id).contains(where:{ !attached.contains($0.artwork.id) }) {
                items.append(ConversationItem(id:"archive:"+story.id,title:story.conversationTitle,storyID:story.id,updatedAt:story.conversationUpdatedAt))
            }
        }
        let books = Set(stories.map(\.id))
        let owners = Set(items.map(\.id))
        for entry in archiveIndex.byID.values where !attached.contains(entry.artwork.id) {
            if let owner = entry.artwork.conversationID {
                if owners.contains(owner) { continue }
            } else if books.contains(entry.artwork.storyID) || navigationIDs.contains("archive:" + entry.artwork.storyID) { continue }
            guard FileManager.default.fileExists(atPath:entry.url.path) else { continue }
            items.append(ConversationItem(id:"artwork:"+entry.artwork.id, title:entry.artwork.displayTitle, updatedAt:entry.modified))
        }
        return items
    }
    var conversations:[ConversationItem] {
        let ranks=Dictionary(sidebarOrder.enumerated().map{($0.element,$0.offset)},uniquingKeysWith:min)
        return unorderedConversations.sorted {
            let left=ranks[$0.navigationID] ?? Int.max,right=ranks[$1.navigationID] ?? Int.max
            return left == right ? $0.navigationID < $1.navigationID : left < right
        }
    }
    private func currentSnapshot() -> ConversationSnapshot {
        ConversationSnapshot(id:selectedConversationID,title:conversationTitle,messages:messages,draft:draft,entry:entryOrigin,openingConsumed:openingConsumed,story:storySession.current,pictureID:storySession.currentPictureID,linkedStoryID:linkedStoryID,hasStarted:isConversationStarted,navigationID:sidebarNavigationID,associatedStoryIDs:associatedStoryIDs,updatedAt:conversationUpdatedAt,busy:busy,activity:activity,error:error,correctionDraft:voiceCorrectionText)
    }
    private func titleFromInputs(_ userMessages: [ChatMessage]) -> String {
        let labels = userMessages.compactMap { ConversationLabels.messageTitle(from:$0.text) }
        return labels.first(where:{ !ConversationLabels.isPlaceholder($0) }) ?? labels.first ?? "新对话"
    }
    private func finishInputReview(_ approved: Bool, messageID: UUID, in id: String) {
        updateConversation(id) { snapshot in
            guard let index = snapshot.messages.firstIndex(where:{ $0.id == messageID }) else { return }
            snapshot.messages[index].contextApproved = approved
            snapshot.messages[index].source = approved ? "cloud" : "safety"
            if !approved, snapshot.linkedStoryID == nil, snapshot.navigationID?.hasPrefix("artwork:") != true {
                let inputs = snapshot.messages.filter(\.isUser).compactMap(\.forLocalHistory)
                snapshot.title = titleFromInputs(inputs)
            }
        }
        saveHistory(in:id)
    }
    private func saveHistory(in id: String) {
        guard conversationRevision == store.revision,
              let snapshot = id == selectedConversationID ? currentSnapshot() : conversationCache[id],
              snapshot.hasStarted else { return }
        do { try persistHistory(snapshot) }
        catch { updateConversation(id) { $0.error = error.localizedDescription } }
    }
    private func persistHistory(_ snapshot: ConversationSnapshot) throws {
        let id = snapshot.id
        let timeline = snapshot.messages.compactMap(\.forLocalHistory)
        let userMessages = timeline.filter(\.isUser)
        guard !userMessages.isEmpty else {
            if savedConversations[id] != nil {
                try store.removeTranscript(id)
                savedConversations.removeValue(forKey:id)
            }
            return
        }
        let rowID = snapshot.navigationID ?? id
        let prior = savedConversations[id]
        let title = snapshot.linkedStoryID != nil || rowID.hasPrefix("archive:") || rowID.hasPrefix("artwork:") ? snapshot.title : titleFromInputs(userMessages)
        let archiveDate = rowID.hasPrefix("archive:") ? stories.first { "archive:" + $0.id == rowID }?.conversationUpdatedAt : nil
        let pictureDate = rowID.hasPrefix("artwork:") ? archiveIndex.byID[String(rowID.dropFirst(8))]?.modified : nil
        let record = SavedConversation(id:id, navigationID:rowID, title:title, entry:snapshot.entry,
                                       sortDate:prior?.sortDate ?? archiveDate ?? pictureDate ?? snapshot.updatedAt,
                                       updatedAt:snapshot.updatedAt, linkedStoryID:snapshot.linkedStoryID,
                                       associatedStoryIDs:snapshot.associatedStoryIDs, pictureID:snapshot.pictureID,
                                       artworkIDs:timeline.compactMap { $0.artwork?.id }, galleryID:timeline.compactMap(\.sceneID).last)
        try store.saveConversation(record, messages:timeline)
        savedConversations[id] = record
    }
    private func cacheCurrentConversation() {
        guard isConversationStarted else {
            pendingNewDraft=Safety.shouldProtectUserInput(draft) ? "" : draft
            pendingNewCorrection=Safety.isPrivateConversationInput(voiceCorrectionText) ? "" : voiceCorrectionText
            conversationCache.removeValue(forKey:selectedConversationID);conversationRuntimes.removeValue(forKey:selectedConversationID);runtimeConversationIDs.removeAll{$0 == selectedConversationID};return
        }
        var snapshot=currentSnapshot()
        snapshot.messages.removeAll{$0.isUser && Safety.isPrivateConversationInput($0.text)}
        if Safety.shouldProtectUserInput(snapshot.draft) {snapshot.draft=""}
        if Safety.isPrivateConversationInput(snapshot.correctionDraft) {snapshot.correctionDraft=""}
        conversationCache[selectedConversationID]=snapshot
    }
    /// Apply events to their owning conversation, irrespective of the visible row.
    private func updateConversation(_ id:String,_ change:(inout ConversationSnapshot)->Void) {
        if id == selectedConversationID {
            var snapshot=currentSnapshot();change(&snapshot)
            conversationTitle=snapshot.title;conversationUpdatedAt=snapshot.updatedAt
            linkedStoryID=snapshot.linkedStoryID;associatedStoryIDs=snapshot.associatedStoryIDs
            messages=snapshot.messages;draft=snapshot.draft;busy=snapshot.busy;activity=snapshot.activity;error=snapshot.error
        } else if var snapshot=conversationCache[id] {
            change(&snapshot);conversationCache[id]=snapshot
        }
    }
    private func configureEngine() {
        let context=runtime(for:selectedConversationID)
        guard context.engine == nil,let key=connectionKey else{return}
        let story=context.session.current,picture=context.session.currentPictureID,artwork=context.session.restoredArtwork,bookContext=context.session.pictureBookContext,courseContext=context.session.powerUpContext
        context.engine=CompanionEngine(store:store,model:modelFactory(key),session:context.session,now:now)
        context.session.current=story; context.session.currentPictureID=picture; context.session.restoredArtwork=artwork; context.session.pictureBookContext=bookContext; context.session.powerUpContext=courseContext
    }
    private func nameConversation(from text:String) {
        guard ConversationLabels.isPlaceholder(conversationTitle),
              let derived=ConversationLabels.messageTitle(from:text) else{return}
        let genericSystemTitles:Set<String>=["", "莉莉", "新对话", "语音对话", "故事对话"]
        if !genericSystemTitles.contains(conversationTitle) && ConversationLabels.isPlaceholder(derived) {return}
        conversationTitle=derived
    }
    func recordUserMessageSent(_ text:String,isVoice:Bool=false) {
        guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{return}
        if !isConversationStarted {
            isConversationStarted=true;pendingNewDraft="";pendingNewCorrection=""
            conversationTitle=isVoice ? "语音对话" : "新对话"
            if !runtimeConversationIDs.contains(selectedConversationID) {runtimeConversationIDs.insert(selectedConversationID,at:0)}
            if !sidebarOrder.contains(sidebarNavigationID) {sidebarOrder.insert(sidebarNavigationID,at:0)}
        }
        conversationUpdatedAt=now()
        nameConversation(from:text)
    }
    private func syncConversationStory() {
        guard isConversationStarted else{return}
        if let story=storySession.current {
            linkedStoryID=story.id;associatedStoryIDs.insert(story.id);conversationTitle=story.conversationTitle
            if let saved=story.conversationUpdatedAt {conversationUpdatedAt=max(conversationUpdatedAt ?? saved,saved)}
        }
    }
    func selectConversation(_ id:String) {
        guard !inCall else{return}
        if conversationRevision != store.revision {newConversation(forgettingHistory:true);refresh()}
        if id == selectedConversationID {
            if bookReader.isInBookSpace { bookReader.exitBookSpace() }
            if courseEngine.isInCourseSpace { courseEngine.exitCourseSpace() }
            return
        }
        if id.hasPrefix("archive:") || id.hasPrefix("artwork:") {
            let rows = conversations
            if let existing = rows.first(where:{ $0.navigationID == id && $0.id != id }) { selectConversation(existing.id); return }
            if id.hasPrefix("archive:"), !rows.contains(where:{ $0.id == id }), let owner = rows.first(where:{ $0.storyID == String(id.dropFirst(8)) }) { selectConversation(owner.id); return }
        }
        let target:ConversationSnapshot
        if let cached=conversationCache[id] {target=cached}
        else if let record = savedConversations[id] {
            do {
                let timeline = try store.messages(in:id)
                let story = stories.first { $0.id == record.linkedStoryID }
                target = ConversationSnapshot(id:id, title:record.title, messages:timeline, draft:"", entry:record.entry, openingConsumed:true,
                                              story:story, pictureID:record.pictureID, linkedStoryID:record.linkedStoryID, hasStarted:true,
                                              navigationID:record.navigationID, associatedStoryIDs:record.associatedStoryIDs, updatedAt:record.updatedAt)
            } catch { self.error = error.localizedDescription; return }
        }
        else if let story=stories.first(where:{"archive:"+$0.id == id}) {
            let excerpt = ChatMessage(createdAt:story.conversationUpdatedAt ?? .distantPast,isUser:false,text:story.resumeText,source:"archive")
            target=ConversationSnapshot(id:UUID().uuidString,title:story.conversationTitle,messages:[excerpt],draft:"",entry:.text,openingConsumed:true,story:story,pictureID:nil,linkedStoryID:story.id,hasStarted:true,navigationID:id,associatedStoryIDs:[story.id],updatedAt:story.conversationUpdatedAt)
        } else if id.hasPrefix("artwork:"), let entry = archiveIndex.byID[String(id.dropFirst(8))],
                  conversations.contains(where:{ $0.id == id }) {
            target = ConversationSnapshot(id:UUID().uuidString, title:entry.artwork.displayTitle, messages:[entry.message], draft:"", entry:.text,
                                          openingConsumed:true, story:nil, pictureID:nil, linkedStoryID:nil, hasStarted:true, navigationID:id, updatedAt:entry.modified)
        } else {return}
        stopVoiceForNavigation();bookReader.exitBookSpace();courseEngine.exitCourseSpace();cacheCurrentConversation()
        selectedConversationID=target.id;conversationTitle=target.title;linkedStoryID=target.linkedStoryID;isConversationStarted=target.hasStarted
        conversationUpdatedAt=target.updatedAt
        sidebarNavigationID=target.navigationID ?? target.id;associatedStoryIDs=target.associatedStoryIDs
        if !runtimeConversationIDs.contains(target.id) {runtimeConversationIDs.append(target.id)}
        messages=target.messages;draft=target.draft;entryOrigin=target.entry;openingConsumed=target.openingConsumed
        voiceCorrectionText=target.correctionDraft;isCorrectingVoice = !voiceCorrectionText.isEmpty
        browsing=false;choosingStory=false;selectedStarter=nil;storyDirection=""
        busy=target.busy;activity=target.activity;error=target.error
        if conversationRuntimes[target.id] == nil {
            let context=runtime(for:target.id)
            context.session.current=target.story;context.session.currentPictureID=target.pictureID
            if savedConversations[id] != nil { context.restoredAt = Date() }
            if sidebarNavigationID.hasPrefix("archive:") {
                let storyID = String(sidebarNavigationID.dropFirst(8))
                context.openedArchive=(storyID,Date(),archiveIndex.legacyPictures(for:storyID).last?.url)
            }
            context.useRestoredArtwork = context.restoredAt != nil || context.openedArchive != nil || sidebarNavigationID.hasPrefix("artwork:")
        }
        refreshRestoredArtwork()
        conversationCache[target.id]?.hasUnreadReply=false
        configureVoice();configureEngine()
        rememberSidebarPositions()
    }
    func deleteConversation(_ id:String) {
        guard let target=conversations.first(where:{$0.id == id || $0.navigationID == id}) else { return }
        let selected=target.id == selectedConversationID
        let cached=conversationCache[target.id]
        var storyIDs=selected ? associatedStoryIDs : cached?.associatedStoryIDs ?? savedConversations[target.id]?.associatedStoryIDs ?? []
        if let storyID=target.storyID {storyIDs.insert(storyID)}
        if let storyID=(selected ? storySession.current : cached?.story)?.id {storyIDs.insert(storyID)}
        if let storyID=conversationRuntimes[target.id]?.session.current?.id {storyIDs.insert(storyID)}
        var otherStoryIDs:Set<String>=[],otherArtworkIDs:Set<String>=[]
        for record in savedConversations.values where record.id != target.id {
            otherStoryIDs.formUnion(record.associatedStoryIDs)
            if let storyID=record.linkedStoryID {otherStoryIDs.insert(storyID)}
            otherArtworkIDs.formUnion(record.artworkIDs)
        }
        for row in conversations where row.id != target.id && row.id.hasPrefix("archive:") {
            if let storyID = row.storyID { otherStoryIDs.insert(storyID) }
        }
        for saved in conversationCache.values where saved.id != target.id && saved.id != selectedConversationID {
            otherStoryIDs.formUnion(saved.associatedStoryIDs)
            if let storyID=saved.linkedStoryID {otherStoryIDs.insert(storyID)}
            if let storyID=saved.story?.id {otherStoryIDs.insert(storyID)}
            otherArtworkIDs.formUnion(saved.messages.compactMap{$0.artwork?.id})
        }
        if !selected && isConversationStarted {
            otherStoryIDs.formUnion(associatedStoryIDs)
            if let linkedStoryID {otherStoryIDs.insert(linkedStoryID)}
            if let storyID=storySession.current?.id {otherStoryIDs.insert(storyID)}
            otherArtworkIDs.formUnion(messages.compactMap{$0.artwork?.id})
        }
        do {
            let targetMessages = selected ? messages : cached?.messages ?? []
            var pictureIDs = Set(savedConversations[target.id]?.artworkIDs ?? [])
            pictureIDs.formUnion(targetMessages.compactMap { $0.artwork?.id })
            if target.navigationID.hasPrefix("artwork:") { pictureIDs.insert(String(target.navigationID.dropFirst(8))) }
            let removedStoryIDs=storyIDs.subtracting(otherStoryIDs)
            try store.deleteConversationStories(removedStoryIDs, conversationID:target.id, artworkIDs:pictureIDs,
                                               preservingArtworkIDs:otherArtworkIDs)
            savedConversations.removeValue(forKey:target.id)
            cancelRequest(in:target.id)
            conversationCache.removeValue(forKey:target.id)
            conversationRuntimes.removeValue(forKey:target.id)
            runtimeConversationIDs.removeAll{$0 == target.id}
            sidebarOrder.removeAll{$0 == target.navigationID || ($0.hasPrefix("archive:") && removedStoryIDs.contains(String($0.dropFirst("archive:".count))))}
            if selected {
                // Mark it unstarted before cancellation callbacks can checkpoint it.
                isConversationStarted=false;stopVoiceForNavigation();draft=pendingNewDraft
                voiceCorrectionText=pendingNewCorrection;isCorrectingVoice = !voiceCorrectionText.isEmpty
                newConversation()
            }
            refresh()
        } catch { self.error=error.localizedDescription }
    }
    func newConversation(forgettingHistory:Bool=false) {
        stopVoiceForNavigation()
        bookReader.exitBookSpace()
        courseEngine.exitCourseSpace()
        if forgettingHistory || conversationRevision != store.revision {
            for context in conversationRuntimes.values {context.requestID=UUID();context.work?.cancel();context.engine?.interrupt()}
            conversationRuntimes.removeAll();conversationCache.removeAll();runtimeConversationIDs.removeAll();pendingNewDraft="";pendingNewCorrection=""
        }
        else {cacheCurrentConversation()}
        conversationRevision=store.revision
        selectedConversationID=UUID().uuidString;sidebarNavigationID=selectedConversationID;associatedStoryIDs=[];conversationTitle="莉莉";linkedStoryID=nil;isConversationStarted=false
        conversationUpdatedAt=nil
        choosingStory=false;browsing=false;entryOrigin = .text;openingConsumed = !pendingNewDraft.isEmpty;selectedStarter=nil;storyDirection="";generation=UUID();error="";draft=pendingNewDraft;busy=false;activity=""
        voiceCorrectionText=pendingNewCorrection;isCorrectingVoice = !voiceCorrectionText.isEmpty
        messages=[ChatMessage(isUser:false,text:"你好，我是莉莉。想聊些什么？",source:"welcome")]
        configureVoice();cloudAvailable=connectionKey != nil;configureEngine();rememberSidebarPositions()
    }
    private func configureVoice() {
        if VoiceStyle.speaker(settings.voiceStyle) != nil,teacherSpeech==nil {teacherSpeech=TeacherSpeechClient.discover()}
        voice.teacherSpeech=teacherSpeech
        if let key = connectionKey {
            let client = OpenAIClient(key: key), style = VoiceStyle.cloudVoice(settings.voiceStyle)
            voice.cloudSpeech = { [weak self] text in
                guard let self else { throw CancellationError() }
                try self.store.recordCloudOperation()
                let narrator = RealtimeNarrator(wire:OpenAIRealtimeWire(key:key))
                let bytes: Data
                do { bytes = try await narrator.speak(text,voice:style) }
                catch is CancellationError { throw CancellationError() }
                catch { try Task.checkCancellation(); try self.store.recordCloudOperation(); bytes = try await client.speech(text,voice:style) }
                self.refresh(); return bytes
            }
        } else { voice.cloudSpeech = nil }
        voice.configure(backend: settings.voiceBackend, warm: false,style:settings.voiceStyle)
    }
    private func updateDraftReply(_ text:String,in id:String,context:ConversationRuntime) {
        updateConversation(id) { snapshot in
            if text.isEmpty {
                if let streamingID=context.streamingID {snapshot.messages.removeAll{$0.id == streamingID}}
                context.streamingID=nil
            } else if let streamingID=context.streamingID,let index=snapshot.messages.firstIndex(where:{$0.id == streamingID}) {
                snapshot.messages[index].text=text
            } else {
                var message=ChatMessage(isUser:false,text:text);message.isStreaming=true
                context.streamingID=message.id;snapshot.messages.append(message)
            }
        }
    }
    func beginStory() {
        if !choosingStory { priorStoryDraft = draft; priorBrowsing = browsing; draft = ""; selectedStarter = nil; storyDirection = "" }
        voice.stopSpeaking(); choosingStory = true; browsing = false; openingConsumed=true
    }
    func chooseStory(_ choice: StoryStarter) { selectedStarter = choice; storyDirection = ""; draft = choice.title }
    func openStory(_ choice:StoryStarter) { beginStory(); chooseStory(choice) }
    func chooseDirection(_ direction:String) { guard let selectedStarter else{return};storyDirection=direction;draft=selectedStarter.title + " · " + direction }
    func preparePrompt(_ text:String) { voice.stopSpeaking(); enterTextConversation(); draft=text }
    func cancelStory() { choosingStory = false; draft = priorStoryDraft; browsing = priorBrowsing; selectedStarter = nil; storyDirection = "" }

    private func stopVoiceForNavigation() {
        startingCall = false
        voiceControlWork?.cancel();voiceControlWork=nil
        voiceConversationStates=[:]
        bookReader.stopAllMedia()
        courseEngine.stopAllMedia()
        voice.cancelRecording();voice.stopSpeaking()
        callWork?.cancel(); callWork = nil; phone?.hangUp()
        releaseVoiceCorrectionMute()
        phoneObserver=nil;phone=nil;generation=UUID()
    }
    private func cancelRequest(in id:String) {
        guard let context=conversationRuntimes[id] else{return}
        context.requestID=UUID();context.work?.cancel();context.work=nil;context.engine?.interrupt()
        updateDraftReply("",in:id,context:context)
        updateConversation(id) {$0.busy=false;$0.activity=""}
    }
    func cancel() {
        cancelRequest(in:selectedConversationID)
        stopVoiceForNavigation()
    }
    func send(_ given: String? = nil) {
        send(given ?? draft, fromCorrection:false)
    }
    private func send(_ input: String, fromCorrection: Bool) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, !text.isEmpty else { return }
        guard text.count <= Self.messageLimit else { error = "这一段有点长，请分成几句慢慢说。"; return }
        if holdingCallDraft {
            if !fromCorrection && draft.isEmpty { draft = text }
            return
        }
        if !inCall && !courseEngine.isOpen, courseEngine.openRequest(text) {
            error = ""
            if fromCorrection { cancelVoiceCorrection() } else { draft = "" }
            bookReader.exitBookSpace()
            return
        }
        if !inCall && !bookReader.isOpen, let intent = PictureBookLibrary.matchIntent(for: text, in: bookReader.summaries, preferredLevel: bookReader.selectedLevel) {
            error = ""
            if fromCorrection { cancelVoiceCorrection() } else { draft = "" }
            courseEngine.exitCourseSpace()
            switch intent {
            case .openShelf: bookReader.openShelf()
            case .openLevel(let level): bookReader.openShelf(); bookReader.selectLevel(level)
            case .openBook(let summary): bookReader.openBook(summary)
            }
            return
        }
        let startingStory = choosingStory
        let request:String
        if startingStory, let selectedStarter, text == selectedStarter.title || text == selectedStarter.title + " · " + storyDirection {
            request = selectedStarter.prompt + (storyDirection.isEmpty ? "" : "小朋友选择的方向是：" + storyDirection + "。请沿着这个选择展开。")
        } else { request = text }
        if startingStory && !inCall { newConversation() }
        if startingStory && inCall { self.engine?.reset() }
        enterTextConversation()
        configureEngine()
        guard cloudAvailable, let engine else { error = "先连接故事伙伴，连接完成后就能直接聊。"; showParent = true; return }
        let id = selectedConversationID
        let messageID: UUID
        if let index = messages.lastIndex(where:{ $0.isUser && !$0.isRetracted }),
           messages[index].text == text, messages[index].retryable == true || (!inCall && messages[index].awaitsInputReview) {
            messageID = messages[index].id
            messages[index].retryable = nil
        } else {
            let message = ChatMessage.submittedText(text)
            messageID = message.id
            messages.append(message)
        }
        recordUserMessageSent(text)
        choosingStory=false; error=""
        if fromCorrection { cancelVoiceCorrection() }
        else { draft="" }
        saveHistory(in:id)
        if inCall, let phone {
            Task { [weak self] in
                do {
                    try await phone.sendText(request,newStory:startingStory,submissionID:messageID) { [weak self] accepted in
                        guard let self, self.selectedConversationID==id, self.phone === phone else {return}
                        self.finishInputReview(accepted, messageID:messageID, in:id)
                    }
                } catch {
                    guard let self, self.phone === phone, self.selectedConversationID==id, !(error is CancellationError) else { return }
                    self.recordSendFailure(error, text:text, messageID:messageID, in:id, fromCorrection:fromCorrection)
                }
            }
            return
        }
        voice.stopSpeaking(); busy = true; activity = "莉莉在认真听"
        let context=runtime(for:selectedConversationID)
        let capturedCourseContext = context.session.powerUpContext
        engine.seedHistory(history(excluding:messageID, includeGalleryReference:true))
        let requestID=UUID(),revision=store.revision
        context.requestID=requestID
        engine.onActivity = { [weak self,weak context] value in
            guard let self,let context,self.conversationRuntimes[id] === context,context.requestID == requestID,self.store.revision == revision else{return}
            self.updateConversation(id) {$0.activity=value}
        }
        engine.onDraft = { [weak self,weak context] value in
            guard let self,let context,self.conversationRuntimes[id] === context,context.requestID == requestID,self.store.revision == revision else{return}
            self.updateDraftReply(value,in:id,context:context)
        }
        context.work = Task { [weak self,weak context] in
            do {
                let result = try await engine.turn(request, newStory: startingStory, powerUpContext: capturedCourseContext) { [weak self, weak context] approved in
                    guard let self, let context, self.conversationRuntimes[id] === context,
                          context.requestID == requestID, self.store.revision == revision else { return }
                    self.finishInputReview(approved, messageID:messageID, in:id)
                }
                try Task.checkCancellation()
                guard let self,let context,self.conversationRuntimes[id] === context,context.requestID == requestID else{return}
                guard self.store.revision == revision else {self.newConversation(forgettingHistory:true);self.refresh();return}
                self.updateConversation(id) { snapshot in
                    if let streamingID=context.streamingID,let index=snapshot.messages.firstIndex(where:{$0.id == streamingID}) {
                        snapshot.messages[index].text=result.reply.reply;snapshot.messages[index].activities=result.activities
                        snapshot.messages[index].sceneID=result.sceneID;snapshot.messages[index].word=result.word;snapshot.messages[index].artwork=result.artwork
                        snapshot.messages[index].suggestions=result.reply.suggestions;snapshot.messages[index].source=result.source;snapshot.messages[index].isStreaming=false
                    } else {snapshot.messages.append(ChatMessage(isUser:false,text:result.reply.reply,activities:result.activities,sceneID:result.sceneID,word:result.word,source:result.source,artwork:result.artwork,suggestions:result.reply.suggestions))}
                    snapshot.story=context.session.current;snapshot.pictureID=context.session.currentPictureID
                    if let story=context.session.current {
                        snapshot.linkedStoryID=story.id;snapshot.associatedStoryIDs.insert(story.id);snapshot.title=story.conversationTitle
                        if let saved=story.conversationUpdatedAt {snapshot.updatedAt=max(snapshot.updatedAt ?? saved,saved)}
                    }
                    snapshot.busy=false;snapshot.activity="";snapshot.error="";snapshot.hasUnreadReply=self.selectedConversationID != id
                }
                if result.reply.narrative || result.sceneID != nil || result.artwork != nil {
                    self.clearRestoredArtwork(in:context)
                }
                context.streamingID=nil;context.work=nil;self.saveHistory(in:id);self.refresh()
                if self.selectedConversationID == id && !self.inCall && self.settings.speaks {
                    if let speaker=self.replySpeaker { speaker(result.reply.reply) }
                    else if let message=self.messages.last { self.startReading(message.text, target:.message(message.id)) }
                }
            } catch {
                guard let self,let context,self.conversationRuntimes[id] === context,context.requestID == requestID else{return}
                guard self.store.revision == revision else {self.newConversation(forgettingHistory:true);self.refresh();return}
                self.updateDraftReply("",in:id,context:context);context.work=nil
                self.updateConversation(id) { $0.busy=false; $0.activity="" }
                if !(error is CancellationError) {
                    self.recordSendFailure(error, text:text, messageID:messageID, in:id, fromCorrection:fromCorrection)
                }
                self.refresh()
            }
        }
    }
    private func recordSendFailure(_ error: Error, text: String, messageID: UUID, in id: String, fromCorrection: Bool) {
        let visible = selectedConversationID == id
        updateConversation(id) { snapshot in
            snapshot.error=error.localizedDescription
            if let index = snapshot.messages.firstIndex(where:{ $0.id == messageID && $0.source != "safety" && !$0.isRetracted }) {
                snapshot.messages[index].retryable = true
            }
            if !visible && fromCorrection && snapshot.correctionDraft.isEmpty && !Safety.isPrivateConversationInput(text) {
                snapshot.correctionDraft=text
            } else if !fromCorrection && snapshot.draft.isEmpty && (visible || !Safety.isPrivateConversationInput(text)) {
                snapshot.draft=text
            }
        }
        if fromCorrection && visible && !voiceCorrectionActive {
            voiceCorrectionText=text
            isCorrectingVoice=true
        }
        saveHistory(in:id)
    }
    private func updateCallReply(_ item: String, text: String, from call: RealtimeCall) -> Int {
        let greeting = call.isGreetingTurn
        if greeting && !isConversationStarted {
            messages.removeAll { $0.source == "callGreeting" && $0.externalID != item }
        }
        if let index = messages.firstIndex(where:{ !$0.isUser && $0.externalID == item }) {
            messages[index].text = text
            return index
        }
        messages.append(ChatMessage(isUser:false, text:text, source:greeting ? "callGreeting" : "cloud", externalID:item))
        return messages.count - 1
    }
    func toggleCall() {
        if inCall { startingCall = false; callWork?.cancel(); phone?.hangUp(); return }
        guard canToggleCall else { return }
        guard let key = connectionKey else { error = connectionIssue ?? "先连接故事伙伴，之后点一次电话就能持续交流。"; showParent = true; return }
        voiceConversationStates=[:]
        bookReader.pauseForCallActivity()
        courseEngine.pauseForCallActivity()
        configureEngine();voice.shutdown();error=""
        let intentClient=OpenAIClient(key:key)
        intentClient.onVoiceIntentRequest={ [store] in try await MainActor.run{try store.recordCloudOperation()} }
        intentClient.onTranscriptionRequest={ [store] in try await MainActor.run{try store.recordCloudOperation()} }
        let call = callFactory?(store,key,settings.voiceStyle,storySession) ?? RealtimeCall(store: store, wire: OpenAIRealtimeWire(key: key,model:"gpt-realtime-2.1"), audio: NativeCallAudio(), voice: settings.voiceStyle, session: storySession, illustrator: { [store] story in
            let client = OpenAIClient(key:key)
            client.onArtworkRequest = { try await MainActor.run { try store.recordCloudOperation() } }
            return try await client.illustrate(story)
        },teacherSpeech:teacherSpeech,intentJudge:intentClient,finalRecognizer:intentClient,safetyJudge:intentClient)
        phone = call
        call.onUserSpeechActivity = { [weak self, weak call] in
            guard let self, let call, self.phone === call else { return }
            self.bookReader.pauseForCallActivity()
            self.courseEngine.pauseForCallActivity()
        }
        call.onReady = { [weak self, weak call] in
            guard let self, let call, self.phone === call else { return }
            self.enterVoiceConversation()
        }
        phoneObserver = call.objectWillChange.sink { [weak self] _ in Task { @MainActor in self?.objectWillChange.send() } }
        call.onStoryCheckpointAdjusted = { [weak self, weak call] in
            guard let self, let call, self.phone === call else { return }
            self.clearRestoredArtwork(in:self.runtime(for:self.selectedConversationID))
            self.syncConversationStory(); self.saveHistory(in:self.selectedConversationID); self.refresh()
        }
        call.onUserText = { [weak self, weak call] item, text in
            guard let self, let call, self.phone === call else { return }
            guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{return}
            if !self.messages.contains(where:{$0.externalID==item}) {
                self.voiceConversationStates[item]=(self.conversationTitle,self.linkedStoryID,self.associatedStoryIDs,
                    self.conversationUpdatedAt,self.runtime(for:self.selectedConversationID).useRestoredArtwork)
            }
            self.recordUserMessageSent(text,isVoice:true)
            if let index = self.messages.firstIndex(where: { $0.externalID == item }) { self.messages[index].text = text }
            else { self.messages.append(ChatMessage(isUser: true, text: text, externalID: item)) }
            self.saveHistory(in:self.selectedConversationID)
        }
        call.onAssistantDraft = { [weak self, weak call] item, text in
            guard let self, let call, self.phone === call else { return }
            let index = self.updateCallReply(item, text:text, from:call)
            self.messages[index].isStreaming = true
        }
        call.onAssistantInterrupted = { [weak self, weak call] item in
            guard let self, let call, self.phone === call, let index = self.messages.firstIndex(where: { $0.externalID == item }) else { return }
            self.messages[index].isStreaming = false;self.messages[index].isInterrupted=true
            self.saveHistory(in:self.selectedConversationID)
        }
        call.onAssistantHeard = { [weak self, weak call] item,text in
            guard let self, let call, self.phone === call, let index = self.messages.firstIndex(where:{ $0.externalID == item }) else { return }
            self.messages[index].heardText = text
            self.saveHistory(in:self.selectedConversationID)
        }
        call.onVoiceInputRetracted = { [weak self, weak call] input,related in
            guard let self, let call, self.phone === call else{return}
            for index in self.messages.indices where self.messages[index].externalID==input || self.messages[index].externalID.map({related.contains($0)}) == true {
                self.messages[index].isRetracted=true;self.messages[index].isStreaming=false
                if let art = self.messages[index].artwork, art.conversationID == self.selectedConversationID { ArtworkArchive.remove(art) }
            }
            if let prior=self.voiceConversationStates.removeValue(forKey:input) {
                self.conversationTitle=prior.title
                self.linkedStoryID=prior.linkedStoryID;self.associatedStoryIDs=prior.associatedStoryIDs
                self.conversationUpdatedAt=prior.updatedAt
                let context=self.runtime(for:self.selectedConversationID)
                context.useRestoredArtwork=prior.useRestoredArtwork
                self.refreshRestoredArtwork()
            }
            self.syncConversationStory();self.saveHistory(in:self.selectedConversationID);self.refresh()
            if self.sidebarNavigationID == self.selectedConversationID,
               self.linkedStoryID == nil, !self.messages.contains(where:{ $0.isUser && $0.forLocalHistory != nil }) {
                self.isConversationStarted=false;self.conversationTitle="莉莉";self.conversationUpdatedAt=nil
                self.runtimeConversationIDs.removeAll { $0 == self.selectedConversationID }
                self.sidebarOrder.removeAll { $0 == self.sidebarNavigationID }
            }
        }
        call.onAssistantText = { [weak self, weak call] item, text, scene, word, actions in
            guard let self, let call, self.phone === call else { return }
            let index = self.updateCallReply(item, text:text, from:call)
            self.messages[index].activities = actions
            self.messages[index].sceneID = scene; self.messages[index].word = word; self.messages[index].isStreaming = false
            if scene != nil { self.clearRestoredArtwork(in:self.runtime(for:self.selectedConversationID)) }
            self.syncConversationStory();self.saveHistory(in:self.selectedConversationID);self.refresh()
        }
        call.onArtwork = { [weak self, weak call] item, artwork in
            guard let self, let call, self.phone === call, let index = self.messages.firstIndex(where: { $0.externalID == item }) else { return }
            self.messages[index].artwork = artwork
            self.clearRestoredArtwork(in:self.runtime(for:self.selectedConversationID))
            self.saveHistory(in:self.selectedConversationID);self.refreshArchivedThumbnails()
        }
        call.onEnd = { [weak self, weak call] in
            guard let self, let call, self.phone === call else { return }
            self.bookReader.pauseForCallActivity()
            self.courseEngine.pauseForCallActivity()
            for index in self.messages.indices {
                if self.messages[index].isStreaming {self.messages[index].isInterrupted=true}
                self.messages[index].isStreaming = false
            }
            self.endVoiceCorrectionForCall()
            self.syncConversationStory();self.saveHistory(in:self.selectedConversationID);self.refresh()
            if call.credentialRejected {
                self.connectionIssue = call.notice
                self.cloudAvailable = false
                self.voice.cloudSpeech = nil
            }
            if !call.notice.isEmpty { self.error = call.notice }
        }
        let prior = history()
        startingCall = true
        callWork = Task {
            guard !Task.isCancelled, self.phone === call else { return }
            defer { if self.phone === call { self.startingCall = false } }
            do { try await call.connect(history:prior) }
            catch {
                guard self.phone === call, !(error is CancellationError) else { return }
                self.error = error.localizedDescription; call.hangUp()
            }
        }
    }
    func stopVoiceTurn() {
        guard let phone,inCall else{voice.stopSpeaking();return}
        voiceControlWork?.cancel()
        interruptVoiceCorrectionPreparation()
        voiceControlWork=Task {await phone.stopCurrentTurn()}
    }
    func cancelVoiceInput() {
        guard let phone,inCall else{return}
        voiceControlWork?.cancel()
        interruptVoiceCorrectionPreparation()
        voiceControlWork=Task {await phone.cancelPendingInput()}
    }
    func canCorrectVoice(_ message:ChatMessage)->Bool {
        inCall && phone?.windingDown != true && message.isUser && !message.isRetracted && message.externalID != nil && message.externalID==phone?.latestVoiceInputID
    }
    func retryVoiceInput(_ messageID:String?=nil) {
        guard let phone,inCall,!phone.windingDown else{return}
        let latest=messageID != nil && messageID==phone.latestVoiceInputID
        voiceControlWork?.cancel()
        interruptVoiceCorrectionPreparation()
        voiceControlWork=Task {
            if latest {await phone.retractLatestVoiceInput()}
            else {await phone.cancelPendingInput()}
        }
    }
    func editVoiceInput(_ messageID:String?=nil) {
        guard let phone,inCall,!phone.windingDown,!voiceCorrectionActive else{return}
        let latest=messageID != nil && messageID==phone.latestVoiceInputID
        let text=latest ? phone.latestVoiceInputText ?? "" : phone.inputTranscript
        let correction=UUID()
        voiceCorrectionID=correction;voiceCorrectionText=text
        voiceCorrectionMutedMicrophone = !phone.muted
        if voiceCorrectionMutedMicrophone {phone.toggleMute()}
        voiceControlWork?.cancel()
        voiceControlWork=Task {[weak self] in
            if latest {
                let retracted=await phone.retractLatestVoiceInput()
                guard retracted != nil else {
                    if !Task.isCancelled,let self,self.voiceCorrectionID==correction,self.phone === phone {
                        if phone.windingDown {
                            self.interruptVoiceCorrectionPreparation()
                            return
                        }
                        self.error=phone.notice; self.cancelVoiceCorrection()
                    }
                    return
                }
            } else {await phone.stopCurrentTurn()}
            guard !Task.isCancelled,let self,self.voiceCorrectionID==correction,self.phone === phone,phone.active else{return}
            if phone.windingDown { self.interruptVoiceCorrectionPreparation() }
            else { self.isCorrectingVoice=true }
        }
    }
    private func releaseVoiceCorrectionMute() {
        voiceCorrectionID=nil
        let shouldRestore = voiceCorrectionMutedMicrophone
        voiceCorrectionMutedMicrophone=false
        if shouldRestore && phone?.muted==true {phone?.toggleMute()}
    }
    private func interruptVoiceCorrectionPreparation() {
        guard voiceCorrectionID != nil && !isCorrectingVoice else { return }
        releaseVoiceCorrectionMute()
        isCorrectingVoice = !voiceCorrectionText.isEmpty
    }
    private func endVoiceCorrectionForCall() {
        voiceControlWork?.cancel();voiceControlWork=nil
        releaseVoiceCorrectionMute()
        if draft.isEmpty && !voiceCorrectionText.isEmpty {
            draft=voiceCorrectionText;voiceCorrectionText=""
        }
        isCorrectingVoice = !voiceCorrectionText.isEmpty
    }
    func cancelVoiceCorrection() {
        if voiceCorrectionID != nil { voiceControlWork?.cancel();voiceControlWork=nil }
        isCorrectingVoice=false;voiceCorrectionText=""
        releaseVoiceCorrectionMute()
    }
    func sendVoiceCorrection() {
        let text=voiceCorrectionText.trimmingCharacters(in:.whitespacesAndNewlines)
        guard isCorrectingVoice,!text.isEmpty,text.count<=Self.messageLimit,!holdingCallDraft else{return}
        send(text,fromCorrection:true)
    }
    func updateSettings(_ value: PartnerSettings) {
        do {
            let reset = settings.memoryEnabled != value.memoryEnabled || settings.english != value.english
            let voiceChanged = settings.voiceBackend != value.voiceBackend || settings.speaks != value.speaks || settings.voiceStyle != value.voiceStyle
            try store.setSettings(value); settings = value
            if reset { newConversation(forgettingHistory:true) }
            else if voiceChanged { voice.stopSpeaking(); configureVoice() }
            refresh()
        } catch { self.error = error.localizedDescription }
    }
    @discardableResult func updateMemory(_ memory: Memory) -> Bool {
        do {
            let revision = store.revision
            try store.editMemory(memory)
            if store.revision != revision { newConversation(forgettingHistory:true) }
            refresh()
            return true
        } catch { self.error = error.localizedDescription; return false }
    }
    func removeMemory(_ memory: Memory) {
        do {
            let revision = store.revision
            try store.deleteMemory(id:memory.id)
            if store.revision != revision { newConversation(forgettingHistory:true) }
            refresh()
        } catch { self.error = error.localizedDescription }
    }
    func deleteStory(_ story: Story) { do { try store.delete("stories", id: story.id); newConversation(forgettingHistory:true); refresh() } catch { self.error = error.localizedDescription } }
    func clearData() { do { try store.clear(); bookReader.reloadProgress(); courseEngine.reloadProgress(); newConversation(forgettingHistory:true); refresh() } catch { self.error = error.localizedDescription } }
    func saveKey(_ key: String) throws {
        let updated = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if let connectionIssue, updated == authorizedKey { throw PartnerError.message(connectionIssue) }
        try Credentials.save(updated)
        useUpdatedConnection(updated)
    }

    private func useUpdatedConnection(_ key: String?) {
        let unsent = draft
        authorizedKey = key
        connectionIssue = nil
        newConversation(forgettingHistory: true)
        draft = unsent
    }

    func reconnectSavedKey() {
        guard let key = Credentials.authorizeSavedKey() else { error = "还没有找到可用的连接配置，请填写后保存。"; return }
        if let connectionIssue, key == authorizedKey { error = connectionIssue; return }
        useUpdatedConnection(key)
        showParent = false
    }

    func forgetKey() throws {
        try Credentials.delete()
        useUpdatedConnection(keyProvider())
    }
    func exportData() {
        let panel = NSSavePanel(); panel.nameFieldStringValue = "小小故事屋-本机数据.json"
        if panel.runModal() == .OK, let url = panel.url { do { try store.export().write(to: url, options: .atomic) } catch { self.error = error.localizedDescription } }
    }
}
