import Foundation

// Presentation decisions and entry points for the main window (spec 011).

/// Stable badge colour per conversation. Uses FNV-1a over UTF-8 so the result
/// never depends on Swift's per-process hash seed, list order or selection.
enum PlayfulPalette {
    static let count = 5
    static func fnv1a(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 { hash ^= UInt64(byte); hash = hash &* 0x100000001b3 }
        return hash
    }
    static func index(for id: String, count: Int = PlayfulPalette.count) -> Int {
        guard count > 0 else { return 0 }
        return Int(fnv1a(id) % UInt64(count))
    }
}

/// What the stage Lily should reflect. Mirrors the real call state; `.idle`
/// means no call is shaping her pose.
enum StageActivity: Equatable, CaseIterable { case idle, connecting, listening, thinking, speaking, muted }

/// Poses in the bundled 3x2 unicorn atlas (see Companions/unicorn/manifest.json).
enum StagePose: Int, CaseIterable {
    case idle = 0, blink, listening, thinking, speaking, waving
    var row: Int { rawValue / 3 }
    var column: Int { rawValue % 3 }
}

/// A child's tap on the stage Lily: a short, finite wave with a cooldown so
/// rapid tapping cannot spam particles. Purely visual state.
struct LilyCheer: Equatable {
    static let duration: TimeInterval = 1.6
    static let cooldown: TimeInterval = 0.6
    private(set) var startedAt: Date?
    func progress(at now: Date) -> Double? {
        guard let startedAt else { return nil }
        let elapsed = now.timeIntervalSince(startedAt)
        guard elapsed >= 0, elapsed < Self.duration else { return nil }
        return elapsed / Self.duration
    }
    func isActive(at now: Date) -> Bool { progress(at: now) != nil }
    /// Returns whether a new cheer began.
    @discardableResult mutating func tap(at now: Date) -> Bool {
        if let startedAt {
            let elapsed = now.timeIntervalSince(startedAt)
            if elapsed >= 0, elapsed < Self.duration + Self.cooldown { return false }
        }
        startedAt = now
        return true
    }
}

enum LilyStage {
    static let blinkPeriod: TimeInterval = 5.2
    static let blinkLength: TimeInterval = 0.22
    static let speakingBeat: TimeInterval = 0.45
    /// Real call state always wins over a tap; idle Lily blinks now and then
    /// unless the system asks for reduced motion.
    static func pose(activity: StageActivity, cheering: Bool, elapsed: TimeInterval, reduceMotion: Bool) -> StagePose {
        switch activity {
        case .connecting: return .waving
        case .listening: return .listening
        case .thinking: return .thinking
        case .speaking: return !reduceMotion && Int(max(0, elapsed) / speakingBeat) % 3 == 2 ? .idle : .speaking
        case .muted: return .idle
        case .idle: break
        }
        if cheering { return .waving }
        if !reduceMotion, max(0, elapsed).truncatingRemainder(dividingBy: blinkPeriod) > blinkPeriod - blinkLength { return .blink }
        return .idle
    }
}

/// Motion amplitudes. Every spontaneous movement is zero under reduced motion
/// and stays inside the view; nothing here moves a window.
enum PlayfulMotion {
    static let floatAmplitude: Double = 5
    static let floatPeriod: TimeInterval = 3.6
    static let maxHop: Double = 16
    static let maxHalo: Double = 1.12
    static let particles = 7
    static let entranceWindow: TimeInterval = 1.2
    static func floatOffset(elapsed: TimeInterval, reduceMotion: Bool) -> Double {
        reduceMotion ? 0 : sin(elapsed * 2 * .pi / floatPeriod) * floatAmplitude
    }
    /// Upward hop (negative y) that decays and lands by the end of the cheer.
    static func cheerHop(progress: Double?, reduceMotion: Bool) -> Double {
        guard let progress, !reduceMotion else { return 0 }
        let p = min(1, max(0, progress))
        return -abs(sin(p * .pi * 2)) * maxHop * (1 - p)
    }
    static func haloScale(level: Double, elapsed: TimeInterval, reduceMotion: Bool) -> Double {
        guard !reduceMotion else { return 1 }
        let voice = min(1, max(0, level)).squareRoot() * 0.08
        let breath = (sin(elapsed * 2.2) + 1) / 2 * 0.03
        return min(maxHalo, 1 + voice + breath)
    }
    static func particleCount(reduceMotion: Bool) -> Int { reduceMotion ? 0 : particles }
    /// Only freshly created bubbles pop in; reopening older conversations does not replay.
    static func bubbleEntrance(age: TimeInterval, reduceMotion: Bool) -> Bool {
        !reduceMotion && age >= 0 && age < entranceWindow
    }

    static func liveWaveLevel(_ level: Double, reduceMotion: Bool) -> Double {
        reduceMotion ? 0 : min(1, max(0, level))
    }
}

final class ConversationTailFollow {
    private static let tolerance: CGFloat = 64
    private var previousTop: CGFloat?
    private(set) var followsLatest = true

    func observe(contentFrame: CGRect, viewportHeight: CGFloat) {
        guard viewportHeight > 0 else { return }
        let top = contentFrame.minY
        if contentFrame.maxY - viewportHeight <= Self.tolerance {
            followsLatest = true
        } else if let previousTop, top > previousTop {
            // Growing content increases the bottom gap without moving the
            // top toward the reader. Only movement back up pauses following.
            followsLatest = false
        }
        previousTop = top
    }
}

@MainActor enum MainWindowActions {
    static func openSettings(_ model: AppModel, reveal: () -> Void) {
        reveal()
        model.showParent = true
    }

    static func toggleCall(_ model: AppModel, reveal: () -> Void) {
        guard model.canToggleCall else { return }
        if !model.inCall && !model.cloudAvailable { reveal() }
        model.toggleCall()
    }
}

enum PlayfulGreeting {
    static func title(hour: Int, voice: Bool) -> String {
        if voice { return "莉莉在这里" }
        switch hour {
        case 5..<12: return "早上好，我是莉莉！"
        case 12..<18: return "下午好，我是莉莉！"
        default: return "晚上好，我是莉莉！"
        }
    }
    static func subtitle(voice: Bool) -> String? { voice ? nil : "今天想聊点什么？" }
}

/// sRGB colour with WCAG relative luminance, so "not too bright" is measurable.
struct SoftRGB: Equatable {
    let r: Double, g: Double, b: Double
    init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
    private static func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    var luminance: Double { 0.2126 * Self.linear(r) + 0.7152 * Self.linear(g) + 0.0722 * Self.linear(b) }
    static func contrast(_ a: SoftRGB, _ b: SoftRGB) -> Double {
        let (x, y) = (a.luminance, b.luminance)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
}

/// Main-window and book colors shared with UI-006 and UI-023.
enum PlayfulSurfaces {
    static let maxBackdropLuminance = 0.83
    static let maxSurfaceLuminance = 0.90
    static let minTextContrast = 7.0
    static let minAccentContrast = 4.5
    static let white = SoftRGB(1, 1, 1)

    // Ink & secondary text (warm cocoa-plum inspired by Lily's eyes)
    static let ink = SoftRGB(0.23, 0.17, 0.27)
    static let quiet = SoftRGB(0.38, 0.32, 0.42)

    // Warm Rainbow Unicorn dawn sky & sidebar backdrops (R >= B, Lum ~0.76-0.82)
    static let skyTop = SoftRGB(0.932, 0.906, 0.896)
    static let skyMiddle = SoftRGB(0.918, 0.896, 0.914)
    static let skyBottom = SoftRGB(0.922, 0.910, 0.888)
    static let header = SoftRGB(0.934, 0.910, 0.908)
    static let sidebarTop = SoftRGB(0.906, 0.878, 0.904)
    static let sidebarMiddle = SoftRGB(0.924, 0.890, 0.884)
    static let sidebarBottom = SoftRGB(0.908, 0.896, 0.886)

    // Plush ivory card, child apricot bubble, soft paper, and warm-paper picture glaze
    static let paper = SoftRGB(0.955, 0.935, 0.902)
    static let card = SoftRGB(0.962, 0.944, 0.916)
    static let childBubble = SoftRGB(0.948, 0.874, 0.800)
    static let bookPaperTint = SoftRGB(0.968, 0.948, 0.915)

    // Text and solid button colors.
    static let sage = SoftRGB(0.45, 0.29, 0.58)
    static let lilyPink = SoftRGB(0.66, 0.28, 0.46)
    static let bookHeroStart = SoftRGB(0.76, 0.31, 0.34)
    static let bookHeroEnd = SoftRGB(0.67, 0.27, 0.38)
    static let micStart = SoftRGB(0.76, 0.30, 0.31)
    static let micEnd = SoftRGB(0.67, 0.25, 0.32)
    static let mintEdge = SoftRGB(0.19, 0.44, 0.34)
    static let skyDeep = SoftRGB(0.22, 0.41, 0.58)
    static let peach = SoftRGB(0.955, 0.872, 0.790)
    static let sky = SoftRGB(0.845, 0.902, 0.935)
    static let mint = SoftRGB(0.848, 0.915, 0.858)
    static let peachEdge = SoftRGB(0.55, 0.27, 0.13)
    static let lemonEdge = SoftRGB(0.59, 0.37, 0.09)
    static let blushEdge = SoftRGB(0.68, 0.32, 0.46)
    static let starGold = SoftRGB(0.75, 0.48, 0.10)
    static let levelA = SoftRGB(0.18, 0.46, 0.36)
    static let levelB = SoftRGB(0.21, 0.42, 0.62)
    static let levelC = SoftRGB(0.66, 0.34, 0.19)

    static let cloudOpacityScale = 0.45
    static var backdrops: [SoftRGB] { [skyTop, skyMiddle, skyBottom, header, sidebarTop, sidebarMiddle, sidebarBottom] }
    static var surfaces: [SoftRGB] { [card, childBubble, paper] }
    static var solidButtonAccents: [SoftRGB] { [sage, lilyPink, bookHeroStart, bookHeroEnd, micStart, micEnd, mintEdge, skyDeep, peachEdge, lemonEdge, levelA, levelB, levelC] }
}

// MARK: 0.21.0 child-perspective additions

extension StageActivity {
    /// Status symbol kept on the call avatar so state is not carried by pose alone (P-13).
    var badgeSymbol: String {
        switch self {
        case .idle, .connecting: return "phone.fill"
        case .listening: return "mic.fill"
        case .thinking: return "sparkles"
        case .speaking: return "speaker.wave.2.fill"
        case .muted: return "mic.slash.fill"
        }
    }
}

/// Recognises Lily's drawing progress lines so the wait can show a painting scene.
enum PaintingStatus {
    static let lines: Set<String> = ["莉莉在选画面…", "莉莉在画画…", "莉莉在补好细节…", "快画好啦…"]
    static func isDrawing(_ activity: String) -> Bool {
        let text = activity.trimmingCharacters(in: .whitespacesAndNewlines)
        return lines.contains(text) || text.contains("画画") || text.contains("画面")
    }
    static let cycle: TimeInterval = 6
    static let minimumFill = 0.3
    /// 0...1 fill of the little canvas; loops while waiting, frozen under reduced motion.
    static func fill(elapsed: TimeInterval, reduceMotion: Bool) -> Double {
        guard !reduceMotion else { return 0.6 }
        // Never fully blank, so the canvas already shows colour the moment drawing starts.
        let phase = max(0, elapsed).truncatingRemainder(dividingBy: cycle) / cycle
        return minimumFill + (1 - minimumFill) * (1 - cos(phase * .pi)) / 2
    }
}

extension PlayfulMotion {
    static let celebrationWindow: TimeInterval = 4
    static let celebrationDuration: TimeInterval = 1.8
    static let celebrationParticles = 10
    static func celebrationFrames(start:Date) -> [Date] {
        let fps = 30.0
        // Schedule one empty frame after the burst so the last particles disappear.
        let finalFrame = Int(ceil(celebrationDuration * fps)) + 1
        return (0...finalFrame).map { start.addingTimeInterval(Double($0) / fps) }
    }
    /// Only a picture saved moments ago celebrates; reopening old pictures does not replay.
    static func celebrates(artworkAge: TimeInterval?, reduceMotion: Bool) -> Bool {
        guard let artworkAge, !reduceMotion else { return false }
        return artworkAge >= 0 && artworkAge < celebrationWindow
    }
}

struct ArtworkCelebrations {
    private var seenUntil: [String:Date] = [:]

    mutating func begin(id:String, savedAt:Date?, now:Date, reduceMotion:Bool) -> Date? {
        seenUntil = seenUntil.filter { $0.value > now }
        guard let savedAt, PlayfulMotion.celebrates(artworkAge:now.timeIntervalSince(savedAt),reduceMotion:false),
              seenUntil[id] == nil else { return nil }
        seenUntil[id] = savedAt.addingTimeInterval(PlayfulMotion.celebrationWindow)
        return reduceMotion ? nil : now
    }
}

extension WordCard {
    /// What Lily reads when a child taps the word card.
    var readAloudText: String { hanzi }
}

/// Welcome layout sizes. In a short window (the 1000×600 minimum) the stage shrinks
/// so the stage, greeting and big talk button fit above the fold.
enum PlayfulLayout {
    static let compactWelcomeHeight: Double = 500
    static let talkButtonHeight: Double = 68
    static func isCompactWelcome(paneHeight: Double, hasConversationMessages: Bool) -> Bool {
        paneHeight < compactWelcomeHeight || hasConversationMessages
    }
    static func stageSize(voice: Bool, compact: Bool) -> Double {
        compact ? (voice ? 150 : 110) : (voice ? 190 : 150)
    }
    /// Approximate height used by stage + greeting + talk button for a given layout.
    static func welcomeHeadHeight(voice: Bool, compact: Bool) -> Double {
        let stage = stageSize(voice: voice, compact: compact) * 1.18
        let greeting: Double = voice ? 70 : 96
        let spacing: Double = compact ? 10 * 2 + 2 : 16 * 2 + 8
        let top: Double = compact ? 12 : 44
        return top + stage + greeting + spacing + talkButtonHeight
    }
}

/// The reader's two sidebars are already excluded from the proposed size.
/// Measure outside the ScrollView so a short, wide window keeps its controls in reach.
struct PictureBookDrillLayout {
    let width: CGFloat
    let scale: CGFloat

    init(available: CGSize) {
        width = max(0, min(960, available.width))
        scale = max(1, min(1.5, width / 510, available.height / 535))
    }

    var inset: CGFloat { (16 * scale).rounded() }
    var picture: CGFloat { (152 * scale).rounded() }
    var sentenceFont: CGFloat { (29 * scale).rounded() }
    var controlFont: CGFloat { min(21, (16 * scale).rounded()) }
    var tileHeight: CGFloat { (66 * scale).rounded() }
    var gap: CGFloat { (8 * scale).rounded() }
    var innerWidth: CGFloat { max(0, width - 4 * inset) }

    func letterGap(count: Int) -> CGFloat {
        count > 10 ? max(3, (gap / 2).rounded()) : gap
    }

    func letterWidth(count: Int) -> CGFloat {
        // Slots and keys use the same dimensions, including partially filled words.
        let n = CGFloat(max(1, count))
        return max(0, min(tileHeight + 4, ((innerWidth - (n - 1) * letterGap(count: count)) / n).rounded(.down)))
    }
}

/// Names of the voice-correction entries, shared by the main window, call panel and pet (0.21.2).
enum VoiceFixLabels {
    static let retry = "重说"
    static let edit = "修改"
}
