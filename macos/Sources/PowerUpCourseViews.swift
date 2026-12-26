import SwiftUI
import AppKit
import AVKit

// Native macOS interactive views for Power Up 0–4 (Second Edition) — spec 014.
// Warm-paper storybook styling harmonized with Lily's pastel palette (P-19).
// - Collapsed single-row top bar with Lesson & Step dropdown menus (zero bottom-bar duplication, +150pt vertical canvas).
// - Large responsive media framing for videos, textbook spreads, flashcards, and activities.
// - Tap-to-read-English textbook exploration, unified word->sentence readAloud, stepped sliced listening,
//   wordSpell (tiles + keyboard), sentenceBuild (tiles + keyboard), and official unit test support.

private let courseHeroGradient = LinearGradient(
    colors: [Color(red: 0.12, green: 0.43, blue: 0.39), Color(red: 0.15, green: 0.38, blue: 0.48)],
    startPoint: .topLeading, endPoint: .bottomTrailing
)

private let courseAccentGreen = Color(red: 0.10, green: 0.42, blue: 0.33)

private struct NativeVideoPlayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.showsFullScreenToggleButton = true
        view.videoGravity = .resizeAspect
        view.player = player
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        if nsView.player !== player {
            nsView.player = player
        }
    }
}

private enum CourseImageCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let storage = NSCache<NSString, NSImage>()
        storage.countLimit = 96
        return storage
    }()

    static func image(for url: URL, region: PowerUpPageRegion? = nil) -> NSImage? {
        // The same source often appears in two adjacent steps. Share its decode
        // but cache each displayed section separately from the printable page.
        let box = region?.bounds
        let key = (url.absoluteString + (box.map { "#"+NSStringFromRect($0) } ?? "")) as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let decoded: NSImage
        if let box {
            guard let source = image(for: url),
                  let cg = source.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            let pixels = box.applying(CGAffineTransform(scaleX: CGFloat(cg.width), y: CGFloat(cg.height))).integral
            guard let part = cg.cropping(to: pixels) else { return nil }
            decoded = NSImage(cgImage: part, size: .zero)
        } else {
            guard let original = NSImage(contentsOf: url) else { return nil }
            decoded = original
        }
        cache.setObject(decoded, forKey: key)
        return decoded
    }
}

private struct WarmCourseImage: View {
    let url: URL
    var cornerRadius: CGFloat = 14
    var region: PowerUpPageRegion? = nil

    var body: some View {
        if let image = CourseImageCache.image(for: url, region: region) {
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
            .overlay {
                Rectangle()
                    .fill(Color.bookPaperTint)
                    .blendMode(.multiply)
                    .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        }
    }
}

private struct CourseRecordingLevelBar: View {
    var level: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let clamped = reduceMotion ? 0.35 : max(0.14, min(1.0, level))
        let weights: [Double] = [0.55, 0.85, 1.0, 0.8, 0.5]
        HStack(spacing: 3) {
            ForEach(0..<weights.count, id: \.self) { i in
                Capsule()
                    .fill(Color(PlayfulSurfaces.micStart))
                    .frame(width: 4, height: CGFloat(5 + clamped * 14 * weights[i]))
            }
        }
        .frame(height: 20)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: level)
        .accessibilityHidden(true)
    }
}

// The two panes are independent of lesson navigation. Reviewing a source
// never selects another card, starts a recording, or updates the bookmark.
private struct CoursePageComparison: View {
    let sources: [PowerUpPageReference]
    let unit: PowerUpUnit
    let taskURL: URL
    let taskArea: PowerUpPageRegion
    let taskTitle: String
    let stage: CGSize
    @Binding var presented: Bool
    @State private var selected = 0
    @State private var zoomed = false
    @State private var fullSource = false

    var body: some View {
        let width = min(1080, stage.width + 110)
        let height = min(650, stage.height - 50)
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                Label("对照阅读", systemImage: "book.pages")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                if sources.count > 1 {
                    Picker("材料", selection: $selected) {
                        ForEach(sources.indices, id: \.self) { i in
                            Text(sources[i].title).tag(i)
                        }
                    }.pickerStyle(.segmented).labelsHidden().fixedSize()
                        .onChange(of: selected) { _, _ in fullSource = false }
                }
                Spacer()
                if sources.indices.contains(selected), sources[selected].focus != nil {
                    Button(fullSource ? "看原文" : "看整页") { fullSource.toggle() }
                }
                Button(zoomed ? "还原" : "放大") { zoomed.toggle() }
                Button("回到本题") { presented = false }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.borderedProminent).tint(courseAccentGreen)
            }
            HStack(alignment: .top, spacing: 16) {
                if sources.indices.contains(selected), let url = unit.assetURL(for: sources[selected].image) {
                    pane(title: sources[selected].title, url: url, region: fullSource ? nil : sources[selected].focus,
                         width: (width - 16) * 0.54)
                        .id(sources[selected].id + String(fullSource))
                }
                pane(title: taskTitle, url: taskURL, region: taskArea, width: (width - 16) * 0.46)
            }
            .frame(height: height)
        }
        .frame(width: width)
        .padding(18)
        .foregroundStyle(Color.ink)
        .background(Color.paper)
    }

    private func pane(title: String, url: URL, region: PowerUpPageRegion?, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 15, weight: .bold, design: .rounded))
            ScrollView([.horizontal, .vertical]) {
                WarmCourseImage(url: url, cornerRadius: 10, region: region)
                    .frame(width: (width - 4) * (zoomed ? 1.55 : 1))
                    .frame(minHeight: min(650, stage.height - 50) - 28, alignment: .top)
            }
            .frame(width: width)
        }
    }
}

private struct CourseWrapLayout: Layout {
    var spacing: CGFloat = 8
    var centered: Bool = false
    var balanced: Bool = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        PowerUpFlowRows(sizes: subviews.map { $0.sizeThatFits(.unspecified) }, width: proposal.width, gap: spacing, balanced: balanced).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let flow = PowerUpFlowRows(sizes: sizes, width: bounds.width, gap: spacing, balanced: balanced)
        var y = bounds.minY
        for row in flow.rows {
            var x = centered ? bounds.midX - row.width / 2 : bounds.minX
            for i in row.indices {
                let size = sizes[i]
                subviews[i].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }
}

// AB 39/71/103 use a shuffled word draw. AB 98 keeps the original caller recording.
private struct CourseWordBoard: View {
    @ObservedObject var engine: PowerUpCourseEngine
    let words: [String]
    let bingo: Bool
    let page: URL?
    let region: PowerUpPageRegion?
    let layout: PowerUpStageLayout
    @State private var round = PowerUpWordRound()
    @State private var showPage = false

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(round.started ? "找到 \(round.marked.count) / 6" : "选词 \(round.chosen.count) / 6")
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                Spacer()
                if page != nil {
                    Button(showPage ? "回到词卡" : "看原图") { showPage.toggle() }
                }
                Button("重选") {
                    engine.stopAudio()
                    round = PowerUpWordRound()
                    showPage = false
                }.disabled(round.chosen.isEmpty)
            }
            if showPage, let page {
                WarmCourseImage(url: page, region: region)
                    .frame(maxWidth: .infinity, maxHeight: layout.size.height - 78)
            } else {
                let choices = round.started ? words.filter(round.chosen.contains) : words
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(choices, id: \.self) { word in
                        let found = round.marked.contains(word)
                        let chosen = round.chosen.contains(word)
                        Button {
                            if !round.started { round.select(word) }
                            else if bingo { round.markHeard(word) }
                            else { engine.togglePromptEnglish(word, id: "review-\(word)") }
                        } label: {
                            Text(word)
                                .font(.system(size: layout.compact ? 15 : 18, weight: .bold, design: .rounded))
                                .lineLimit(1).minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity, minHeight: layout.compact ? 46 : 58)
                                .foregroundStyle(found ? .white : Color.ink)
                                .background(found ? courseAccentGreen : (chosen ? Color.mint : Color.paper), in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(chosen ? courseAccentGreen : Color.lilacEdge.opacity(0.5), lineWidth: chosen ? 2 : 1))
                        }
                        .buttonStyle(StoryButtonStyle())
                        .disabled(!round.started && !chosen && round.chosen.count == PowerUpWordRound.goal)
                        .accessibilityValue(found ? "已找到" : (chosen ? "已选" : "未选"))
                    }
                }
                if !round.started {
                    Button {
                        round.start(words: words)
                        engine.playWordRound(round)
                    } label: {
                        Label(bingo ? "开始宾果" : "开始抽词", systemImage: "play.fill")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18).padding(.vertical, 9)
                            .background(courseHeroGradient, in: Capsule())
                    }.buttonStyle(StoryButtonStyle()).disabled(round.chosen.count != PowerUpWordRound.goal)
                } else if round.finished {
                    Label(bingo ? "Bingo!" : "六个词都找到了！", systemImage: "star.fill")
                        .font(.title3.bold()).foregroundStyle(courseAccentGreen)
                } else if bingo {
                    Text("听到哪个词就点亮它，再点一次可取消。点「听原声」可以重听。")
                        .fixedSize(horizontal: false, vertical: true)
                } else if let word = round.current {
                    Button { engine.togglePromptEnglish(word, id: "draw-\(word)") } label: {
                        Label(word, systemImage: "speaker.wave.2.fill")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.ink)
                            .padding(12).background(Color.sky.opacity(0.65), in: RoundedRectangle(cornerRadius: 12))
                    }.buttonStyle(StoryButtonStyle())
                    Text(round.retry ? "再看看上面选过的词。" : "你选过这个词吗？")
                    HStack(spacing: 12) {
                        ForEach([true, false], id: \.self) { yes in
                            Button {
                                round.answer(yes)
                                if !round.retry {
                                    engine.stopAudio()
                                    engine.playWordRound(round)
                                }
                            } label: {
                                Text(yes ? "Yes" : "No")
                                    .font(.system(size: 17, weight: .bold, design: .rounded))
                                    .padding(.horizontal, 24).padding(.vertical, 8)
                                    .background(yes ? Color.mint : Color.peach, in: Capsule())
                            }.buttonStyle(StoryButtonStyle())
                        }
                    }
                }
            }
        }
        .frame(width: layout.referenceWidth - 2 * layout.inset)
        .padding(layout.inset)
        .toyCard(Color.card, Color.lilacEdge.opacity(0.5), radius: 20)
    }
}

// MARK: - Unit Shelf View

struct PowerUpCourseShelfView: View {
    @ObservedObject var engine: PowerUpCourseEngine
    var onBackToChat: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Color.lilacEdge.opacity(0.2))
            if let units = engine.manifest?.availableUnits, !units.isEmpty {
                GeometryReader { bounds in
                    let fullCourse = units.count > 3
                    let recent = PowerUpCourseOutline.recentUnit(in: units) { engine.progress(for: $0) }
                    let grid = PowerUpShelfGrid(height: bounds.size.height, units: units.count)
                    let columns = fullCourse ? 2 : units.count
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: columns), spacing: grid.gap) {
                            ForEach(units) { unit in
                                if fullCourse {
                                    unitRow(unit, height: grid.rowHeight, recent: recent == unit.id)
                                } else {
                                    unitCard(unit, coverHeight: min(320, max(170, bounds.size.height * 0.39)))
                                }
                            }
                        }
                        .frame(maxWidth: fullCourse ? 1240 : CGFloat(columns) * 398)
                        .padding(fullCourse ? grid.padding : 22)
                        .frame(maxWidth: .infinity)
                    }
                }
            } else {
                emptyState
            }
        }
        .foregroundStyle(Color.ink)
        .background(StorySkyBackdrop())
    }

    private var header: some View {
        HStack(spacing: 12) {
            if let onBackToChat {
                Button(action: onBackToChat) {
                    Label("返回对话", systemImage: "chevron.left")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Color.card, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.lilacEdge.opacity(0.45)))
                }.buttonStyle(StoryButtonStyle())
            }
            Text(engine.availableLevels.count > 1 ? "Power Up" : engine.manifest?.titleZh ?? "英语课")
                .font(.system(size: 20, weight: .bold, design: .rounded))
            Spacer(minLength: 8)
            if engine.availableLevels.count > 1 {
                HStack(spacing: 4) {
                    ForEach(engine.availableLevels, id: \.self) { level in
                        let selected = level == engine.selectedLevel
                        Button { engine.selectLevel(level) } label: {
                            Text(level == 0 ? "启蒙" : "第\(level)册")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .padding(.horizontal, 13).padding(.vertical, 8)
                                .foregroundStyle(selected ? Color.white : Color.ink)
                                .background(selected ? Color.sage : Color.clear, in: Capsule())
                        }
                        .buttonStyle(StoryButtonStyle())
                        .accessibilityLabel("Power Up \(level)")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }.padding(3).background(Color.card, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.lilacEdge.opacity(0.55)))
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(Color.paper.opacity(0.92))
    }

    private func unitTint(_ unit: PowerUpUnitSummary) -> Color {
        let tints: [Color] = [.peach, .lilac, .mint, .sky, .lemon]
        return tints[max(0, unit.unitNumber) % tints.count]
    }

    private func unitRow(_ unit: PowerUpUnitSummary, height: CGFloat, recent: Bool) -> some View {
        let done = engine.completedLessonCount(for: unit)
        let started = engine.progress(for: unit).lastLessonID != nil || done > 0
        let roomy = height >= 124
        let tint = unitTint(unit)
        return Button { engine.openUnit(unit) } label: {
            HStack(spacing: roomy ? 16 : 11) {
                if let url = PowerUpLibrary.coverImageURL(for: unit, courseID: engine.selectedCourseID, from: engine.coursesRoot) {
                    WarmCourseImage(url: url, cornerRadius: 6)
                        .frame(width: (height - 26) * 0.79, height: height - 26)
                        .padding(5)
                        .background(tint.opacity(0.72), in: RoundedRectangle(cornerRadius: 10))
                }
                VStack(alignment: .leading, spacing: roomy ? 6 : 3) {
                    HStack(spacing: 7) {
                        Text("Unit \(unit.unitNumber)")
                            .font(.system(size: 12, weight: .heavy, design: .rounded))
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(tint, in: Capsule())
                        Text(unit.titleZh).font(.system(size: 13, weight: .semibold, design: .rounded))
                            .lineLimit(1).minimumScaleFactor(0.82)
                        Spacer(minLength: 0)
                        Text("看过 \(done)/\(unit.lessonCount) 课")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.quiet)
                    }
                    Text(unit.title)
                        .font(.system(size: roomy ? 22 : 17, weight: .bold, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.85)
                    if roomy {
                        Text(unit.subtitleZh)
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .lineLimit(1).minimumScaleFactor(0.88)
                    }
                    Text(unit.vocabPreview.prefix(3).joined(separator: "  ·  "))
                        .font(.system(size: roomy ? 14 : 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.quiet)
                        .lineLimit(1).minimumScaleFactor(0.85)
                }
                VStack(spacing: 4) {
                    Image(systemName: started ? "arrow.right" : "play.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(courseHeroGradient, in: Circle())
                    if recent {
                        Text(done == unit.lessonCount ? "复习" : "继续")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(courseAccentGreen)
                    }
                }.accessibilityHidden(true)
            }
            .padding(.leading, 9).padding(.trailing, 13)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
            .toyCard(recent ? Color.mint.opacity(0.32) : Color.card, Color.lilacEdge.opacity(0.55), radius: 16)
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(recent ? courseAccentGreen : Color.clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(StoryButtonStyle())
        .help(started ? "继续上课" : "开始上课")
        .accessibilityLabel((recent ? "上次学习，" : "") + "Unit \(unit.unitNumber) · \(unit.title) · \(unit.titleZh)，已看过 \(done) / \(unit.lessonCount) 课")
    }

    private func unitCard(_ unit: PowerUpUnitSummary, coverHeight: CGFloat) -> some View {
        let done = engine.completedLessonCount(for: unit)
        let started = engine.progress(for: unit).lastLessonID != nil || done > 0
        let tint = unitTint(unit)
        return Button { engine.openUnit(unit) } label: {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    Text("Unit \(unit.unitNumber)")
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .padding(.horizontal, 11).padding(.vertical, 5)
                        .background(tint, in: Capsule())
                    Spacer()
                    Text("\(done) / \(unit.lessonCount) 课")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                }
                if let url = PowerUpLibrary.coverImageURL(for: unit, courseID: engine.selectedCourseID, from: engine.coursesRoot) {
                    WarmCourseImage(url: url, cornerRadius: 10)
                        .shadow(color: Color.ink.opacity(0.14), radius: 5, y: 3)
                        .frame(maxWidth: .infinity, minHeight: coverHeight, maxHeight: coverHeight)
                        .padding(.vertical, 10)
                        .background(tint.opacity(0.46), in: RoundedRectangle(cornerRadius: 16))
                }
                Text(unit.title)
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.80)
                Text(unit.titleZh)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                Text(unit.subtitleZh)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.quiet)
                Text(unit.vocabPreview.prefix(4).joined(separator: "   "))
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                Label(started ? "继续上课" : "开始上课", systemImage: "play.fill")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(courseHeroGradient, in: Capsule())
                    .padding(.top, 4)
            }
            .multilineTextAlignment(.leading)
            .padding(16)
            .toyCard(Color.card, Color.lilacEdge.opacity(0.55), radius: 22)
        }
        .buttonStyle(StoryButtonStyle())
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "graduationcap.fill")
                .font(.system(size: 46))
                .foregroundStyle(Color.sage)
            Text("还没有找到英语课")
                .font(.system(size: 19, weight: .bold, design: .rounded))
            Button("重新加载") { engine.reloadLibrary() }
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(Color.card, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.lilacEdge.opacity(0.5)))
                .buttonStyle(StoryButtonStyle())
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Unit Interactive Lesson Stage View (Collapsed Single Top Bar, Zero Bottom Overlap!)

private extension View {
    func courseMenuStyle() -> some View {
        menuStyle(.button)
            .buttonStyle(StoryButtonStyle())
            .menuIndicator(.hidden)
            .tint(Color.ink)
            .lineLimit(1)
    }
}

struct PowerUpUnitStageView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var engine: PowerUpCourseEngine
    @FocusState private var spellFocused: Bool
    @State private var explorePageSelection = 0
    @State private var showingPaper = false
    @State private var wholeStudyPage: String?
    @State private var studyZoom = false
    @State private var comparingPages = false
    @State private var readingPage: Int?
    @State private var studyAnswers = false
    @State private var showPeople = false

    var body: some View {
        VStack(spacing: 0) {
            if let unit = engine.activeUnit, let lesson = engine.activeLesson, let card = engine.activeCard {
                stageHeader(card: card)
                GeometryReader { stageGeo in
                    let stageSize = CGSize(width: max(1, stageGeo.size.width - 32),
                                           height: max(1, stageGeo.size.height - 16))
                    cardBody(unit: unit, lesson: lesson, card: card, stageSize: stageSize)
                        .frame(width: stageSize.width, height: stageSize.height, alignment: .center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .id(card.id)
                        .onChange(of: card.id) { _, _ in
                            explorePageSelection = 0
                            showingPaper = false
                            wholeStudyPage = nil
                            readingPage = nil
                            studyAnswers = false
                            studyZoom = false
                            comparingPages = false
                            showPeople = false
                        }
                        .onChange(of: engine.activeSubItemIndex) { _, _ in
                            wholeStudyPage = nil
                            readingPage = nil
                            studyAnswers = false
                            studyZoom = false
                            comparingPages = false
                            showPeople = false
                        }
                }
            }
        }
        .foregroundStyle(Color.ink)
        .background(StorySkyBackdrop())
    }

    func stageHeader(card: PowerUpCard) -> some View {
        VStack(spacing: 0) {
            compactUnifiedTopBar
            Divider().overlay(Color.lilacEdge.opacity(0.18))
            slimLilyGuideBar(card: card)
        }
    }

    /// Single collapsed top bar (~42pt): Back | Lesson Dropdown | ◀ Step Dropdown ▶ | Speed | Companion | Back to Chat
    private var compactUnifiedTopBar: some View {
        HStack(spacing: 8) {
            Button { engine.returnToShelf() } label: {
                Label("课程", systemImage: "chevron.left")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Color.card, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.lilacEdge.opacity(0.45)))
            }.buttonStyle(StoryButtonStyle()).fixedSize()

            if let unit = engine.activeUnit, let lesson = engine.activeLesson, engine.activeCard != nil {
                // Lesson selector dropdown (collapses the 10-pill lesson ribbon!)
                let lessonGroups = PowerUpCourseOutline.lessons(in: unit)
                Menu {
                    ForEach(lessonGroups) { group in
                        Section(lessonGroups.count > 1 ? group.title : "") {
                            ForEach(group.indices, id: \.self) { idx in
                                let entry = unit.lessons[idx]
                                let mark = engine.isLessonCompleted(entry.id) ? "看过 · " : (idx == engine.activeLessonIndex ? "● " : "")
                                Button(mark + entry.menuTitle(in: unit.unitNumber, level: engine.selectedLevel)) {
                                    engine.selectLesson(idx)
                                }
                            }
                        }
                    }
                } label: {
                    let title = lesson.menuTitle(in: unit.unitNumber, level: engine.selectedLevel)
                    courseMenuLabel(title.replacingOccurrences(of: "阶段复习 · 综合运用", with: "综合复习")
                        .replacingOccurrences(of: "阶段复习 · ", with: "复习 · "))
                }
                .courseMenuStyle()

                // Integrated Step Cluster: [◀] [Step k/N · Label ▾] [▶] — replaces BOTH step pills AND bottom bar!
                let isFirst = engine.activeLessonIndex == 0 && engine.activeCardIndex == 0
                HStack(spacing: 4) {
                    Button { engine.previousCardOrLesson() } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .bold))
                            .frame(width: 26, height: 26)
                            .background(Color.card, in: Circle())
                            .overlay(Circle().strokeBorder(Color.lilacEdge.opacity(0.45)))
                    }
                    .buttonStyle(StoryButtonStyle())
                    .disabled(isFirst)
                    .opacity(isFirst ? 0.4 : 1)
                    .help("上一步")

                    let stepGroups = PowerUpCourseOutline.steps(in: lesson)
                    Menu {
                        ForEach(stepGroups) { group in
                            Section(stepGroups.count > 1 ? group.title : "") {
                                ForEach(group.indices, id: \.self) { idx in
                                    let step = lesson.cards[idx]
                                    let mark = engine.isCardCompleted(step.id) ? "看过 · " : (idx == engine.activeCardIndex ? "● " : "")
                                    let title = PowerUpCourseOutline.stepTitle(idx, in: lesson, detailed: true)
                                    Button("\(mark)步骤 \(idx + 1) · \(title)") { engine.selectCard(idx) }
                                }
                            }
                        }
                    } label: {
                        let title = PowerUpCourseOutline.stepTitle(engine.activeCardIndex, in: lesson)
                        courseMenuLabel("步骤 \(engine.activeCardIndex + 1)/\(lesson.cards.count) · \(title)")
                    }
                    .courseMenuStyle()
                    .fixedSize()

                    Button { engine.nextCardOrLesson() } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(courseHeroGradient, in: Circle())
                    }
                    .buttonStyle(StoryButtonStyle())
                    .help(engine.nextMissionStepTitle.map { "下一步 · " + $0 } ?? "下一步")
                }
            }

            Spacer(minLength: 4)

            Button { engine.toggleSpeed() } label: {
                Text(engine.slowSpeed ? "0.8×" : "原速")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(engine.slowSpeed ? Color.peach : Color.card, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.lilacEdge.opacity(0.45)))
            }.buttonStyle(StoryButtonStyle()).fixedSize()

            Button { engine.quietMode.toggle() } label: {
                Text(engine.quietMode ? "静默" : "伴读")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(engine.quietMode ? Color.lilac : Color.mint.opacity(0.75), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.lilacEdge.opacity(0.45)))
            }.buttonStyle(StoryButtonStyle()).fixedSize()

            Button { engine.exitCourseSpace() } label: {
                Text("回对话")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(Color.card, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.lilacEdge.opacity(0.45)))
            }.buttonStyle(StoryButtonStyle()).fixedSize()
        }
        .padding(.horizontal, 14).padding(.vertical, 7)
        .background(Color.paper.opacity(0.95))
    }

    private func slimLilyGuideBar(card: PowerUpCard) -> some View {
        let text = engine.statusBanner.isEmpty ? card.guideText : engine.statusBanner
        return HStack(spacing: 8) {
            LilyAvatar(size: 24)
            Text(card.titleZh)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(Color.ink)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            Text("·")
                .foregroundStyle(Color.quiet)
            Text(text)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(engine.statusBanner.isEmpty ? Color.quiet : Color.ink)
                .fixedSize(horizontal: false, vertical: true)
                .truncationMode(.tail)
            Spacer(minLength: 6)
            paperButton(card)
            Button {
                if engine.lilySpeaking { engine.stopLilyGuide() }
                else { engine.speakLilyGuide(engine.currentInstruction) }
            } label: {
                Label(engine.lilySpeaking ? "停" : "听莉莉", systemImage: engine.lilySpeaking ? "stop.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.ink)
                    .padding(.horizontal, 9).padding(.vertical, 3)
                    .background(Color.lilac.opacity(0.75), in: Capsule())
            }.buttonStyle(StoryButtonStyle()).fixedSize()
        }
        .padding(.horizontal, 14).padding(.vertical, 5)
        .background(Color.card.opacity(0.85))
        .overlay(alignment: .bottom) { Divider().overlay(Color.lilacEdge.opacity(0.16)) }
    }

    private func courseMenuLabel(_ title: String) -> some View {
        HStack(spacing: 7) {
            Text(title).lineLimit(1).minimumScaleFactor(0.88)
            Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
        }
        .font(.system(size: 13, weight: .bold, design: .rounded))
        .foregroundStyle(Color.ink)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Color.card, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.lilacEdge.opacity(0.65)))
        .contentShape(Capsule())
    }

    @ViewBuilder
    func cardBody(unit: PowerUpUnit, lesson: PowerUpLesson, card: PowerUpCard, stageSize: CGSize) -> some View {
        switch card.type {
        case "videoPlayer":
            videoPlayerCard(unit: unit, card: card, stageSize: stageSize)
        case "studyPage":
            studyPage(unit: unit, card: card, size: stageSize)
        case "pageExplore":
            pageExploreCard(unit: unit, card: card, stageSize: stageSize)
        case "flashcardSpeak":
            legacyFlashcardSpeakCard(unit: unit, stageSize: stageSize)
        case "readAloud":
            readAloudCard(unit: unit, card: card, stageSize: stageSize)
                .frame(maxWidth: engine.activeReadItem?.image == nil ? PowerUpStageLayout(size: stageSize).textExerciseWidth : 1020)
        case "wordSpell":
            wordSpellCard(unit: unit, card: card, stageSize: stageSize)
        case "sentenceBuild":
            sentenceBuildCard(unit: unit, card: card, stageSize: stageSize)
                .frame(maxWidth: engine.activeSentenceItem?.image == nil ? PowerUpStageLayout(size: stageSize).textExerciseWidth : .infinity)
        case "officialActivity":
            if card.isFillInExercise {
                fillInCard(card: card, layout: PowerUpStageLayout(size: stageSize))
            } else if card.usesSpokenChoices {
                spokenChoiceCard(unit: unit, card: card, layout: PowerUpStageLayout(size: stageSize))
            } else {
                officialActivityCard(unit: unit, card: card, stageSize: stageSize)
            }
        case "rolePlayMission":
            rolePlayMissionCard(unit: unit, card: card, stageSize: stageSize)
        default:
            Text(card.titleEn)
        }
    }

    private func inlineNextStepButton(label: String = "下一步 →") -> some View {
        Button { engine.nextCardOrLesson() } label: {
            Text(label)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 15).padding(.vertical, 8)
                .background(courseHeroGradient, in: Capsule())
        }.buttonStyle(StoryButtonStyle())
    }

    // MARK: Card 1 · Cinematic 16:9 Video Player + VTT Subtitles + Karaoke Toggle

    private func videoPlayerCard(unit: PowerUpUnit, card: PowerUpCard, stageSize: CGSize) -> some View {
        let layout = PowerUpStageLayout(size: stageSize)
        return VStack(alignment: .leading, spacing: layout.gap) {
            HStack {
                Text(card.titleEn)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                Spacer()
                Button { engine.showSubtitles.toggle() } label: {
                    Label(engine.showSubtitles ? "英文字幕：开" : "英文字幕：关", systemImage: "captions.bubble.fill")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(engine.showSubtitles ? Color.sky.opacity(0.65) : Color.paper, in: Capsule())
                }.buttonStyle(StoryButtonStyle())
            }

            if let player = engine.videoPlayer {
                ZStack {
                    NativeVideoPlayerView(player: player)
                    if !engine.videoIsPlaying && engine.activeSubtitle.isEmpty {
                        Button { engine.toggleVideoPlayPause() } label: {
                            VStack(spacing: 10) {
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 68))
                                    .foregroundStyle(.white)
                                    .shadow(color: .black.opacity(0.4), radius: 10)
                                Text("播放动画")
                                    .font(.system(size: 15, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 16).padding(.vertical, 7)
                                    .background(.black.opacity(0.5), in: Capsule())
                            }
                        }
                        .buttonStyle(StoryButtonStyle())
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: layout.videoHeight)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.lilacEdge.opacity(0.45), lineWidth: 1.2))
            } else {
                Text("找不到这段视频")
                    .frame(maxWidth: .infinity, minHeight: 280)
                    .background(Color.paper, in: RoundedRectangle(cornerRadius: 16))
            }

            if engine.showSubtitles {
                Text(engine.activeSubtitle)
                    .lineLimit(2).minimumScaleFactor(0.85)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(engine.activeSubtitle.isEmpty ? Color.quiet : Color.ink)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(Color.paper, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.lilacEdge.opacity(0.35)))
            }

            HStack(spacing: 10) {
                Button { engine.toggleVideoPlayPause() } label: {
                    Label(engine.videoIsPlaying ? "暂停动画" : "播放动画", systemImage: engine.videoIsPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18).padding(.vertical, 8)
                        .background(courseHeroGradient, in: Capsule())
                }.buttonStyle(StoryButtonStyle())

                Button { engine.restartVideo() } label: {
                    Label("重头播放", systemImage: "arrow.counterclockwise")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .padding(.horizontal, 13).padding(.vertical, 8)
                        .background(Color.paper, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.lilacEdge.opacity(0.45)))
                }.buttonStyle(StoryButtonStyle())

                if let altFile = card.altAudioFile, let altTitle = card.altAudioTitleZh {
                    let playingAlt = engine.playingAudioID == altFile
                    Button { engine.toggleAudio(relativePath: altFile) } label: {
                        Label(playingAlt ? "停止：\(altTitle)" : altTitle, systemImage: playingAlt ? "stop.fill" : "music.mic")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(playingAlt ? .white : Color.ink)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(playingAlt ? Color.peachEdge : Color.peach.opacity(0.75), in: Capsule())
                    }.buttonStyle(StoryButtonStyle())
                }
                Spacer(minLength: 0)
                inlineNextStepButton()
            }
        }
        .padding(layout.inset)
        .toyCard(Color.card, Color.lilacEdge.opacity(0.45), radius: 20)
    }

    // MARK: Card 2 · Tap-to-Read-English Textbook Page Explore (PUC-014)

    private func listeningExercise(_ cue: String, track: PowerUpAudioTrack, compact: Bool) -> some View {
        let active = engine.playingAudioID == "track:\(track.id)"
        return VStack(spacing: compact ? 14 : 22) {
            Image(systemName: "headphones")
                .font(.system(size: compact ? 36 : 52, weight: .medium))
                .foregroundStyle(Color.sage)
                .padding(18)
                .background(Color.mint.opacity(0.7), in: Circle())
                .accessibilityHidden(true)
            Text(cue)
                .font(.system(size: compact ? 24 : 32, weight: .bold, design: .rounded))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button { engine.toggleAudioTrack(track) } label: {
                Label((active ? "停止 " : "听原声 ") + track.titleZh, systemImage: active ? "stop.fill" : "play.fill")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20).padding(.vertical, 12)
                    .background(courseHeroGradient, in: Capsule())
            }.buttonStyle(StoryButtonStyle()).disabled(engine.recording)
        }
        .padding(compact ? 20 : 36)
        .frame(maxWidth: .infinity)
        .toyCard(Color.card, Color.lilacEdge.opacity(0.5), radius: 20)
    }

    // Printed activities share a page and sometimes a scene. A child can look
    // back at the whole page without leaving the current question or recording.
    @ViewBuilder
    private func studyPage(unit: PowerUpUnit, card: PowerUpCard, size: CGSize) -> some View {
        if let parts = card.studyParts, let part = engine.activeStudyPart,
           let path = card.pageImages?.first, let url = unit.assetURL(for: path) {
            let layout = PowerUpStageLayout(size: size)
            let area = PowerUpPageRegion(image: path, top: part.top, bottom: part.bottom)
            let whole = wholeStudyPage == part.id
            let showOriginal = whole || part.listeningCueEn != nil
            let sources = PowerUpPageReference.sources(in: unit, lessonIndex: engine.activeLessonIndex, card: card)
                .filter { unit.assetURL(for: $0.image) != nil }
            let tracks = (card.audioTracks ?? []).filter { track in
                whole || part.trackIDs.contains(track.id)
            }
            let allSpots = card.hotspots ?? []
            let spots = whole ? allSpots : allSpots.filter { area.bounds.contains(CGPoint(x: $0.x, y: $0.y)) }
            HStack(spacing: layout.gap) {
                if !whole, let cue = part.listeningCueEn, let track = tracks.first {
                    listeningExercise(cue, track: track, compact: layout.compact)
                } else if let image = CourseImageCache.image(for: url, region: whole ? nil : area) {
                    interactivePageCanvas(image: image, hotspots: whole ? allSpots : spots.map(area.project),
                                          maxHeight: size.height - 8, overText: true)
                        .frame(maxWidth: .infinity)
                }
                VStack(alignment: .leading, spacing: layout.compact ? 10 : 16) {
                    HStack(spacing: 6) {
                        Text(sources.isEmpty ? card.titleEn : card.titleZh)
                            .font(.system(size: 15, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.85)
                        Spacer(minLength: 0)
                        if !sources.isEmpty {
                            Button("对照") { comparingPages = true }
                                .disabled(engine.recording)
                                .help("并排查看" + sources.map(\.title).joined(separator: "或"))
                        }
                        if area.top > 0 || area.bottom < 100 || part.listeningCueEn != nil {
                            Button(whole ? "看本题" : "看整页") {
                                if whole { engine.leaveWholeStudyPage() }
                                wholeStudyPage = whole ? nil : part.id
                            }
                        }
                        Button("放大") { studyZoom = true }
                    }
                    .buttonStyle(.bordered)
                    .sheet(isPresented: $studyZoom) {
                        enlargedPage(url, region: showOriginal ? nil : area, title: card.titleZh, size: size)
                    }
                    .sheet(isPresented: $comparingPages) {
                        let focus = showOriginal ? PowerUpPageRegion(image: path, top: 0, bottom: 100) : area
                        CoursePageComparison(sources: sources, unit: unit, taskURL: url, taskArea: focus,
                                             taskTitle: "\(card.titleZh) · 本题", stage: size, presented: $comparingPages)
                    }
                    subItemStepperBar(count: parts.count, activeIndex: engine.activeSubItemIndex, label: "活动") { i in
                        engine.isSpokenCompleted("response:" + parts[i].id)
                    }
                    Text(part.actionZh)
                        .font(.system(size: layout.compact ? 17 : 20, weight: .bold, design: .rounded))
                        .fixedSize(horizontal: false, vertical: true)
                    if let prompts = part.questionsEn {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(prompts.indices, id: \.self) { index in
                                let playing = engine.isPlayingOrSpeaking("prompt:\(part.id)-q\(index)")
                                Button { engine.toggleStudyQuestion(index) } label: {
                                    Label(prompts[index], systemImage: playing ? "stop.fill" : "speaker.wave.2.fill")
                                        .font(.system(size: layout.compact ? 14 : 16, weight: .semibold, design: .rounded))
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .padding(8)
                                        .background(playing ? Color.mint : Color.sky.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
                                }.buttonStyle(StoryButtonStyle()).disabled(engine.recording || engine.evaluatingSpeech)
                            }
                        }
                    }
                    if !tracks.isEmpty && (whole || part.listeningCueEn == nil) {
                        CourseWrapLayout(spacing: 6) {
                            ForEach(tracks) { track in
                                let active = engine.playingAudioID == "track:\(track.id)"
                                let current = part.trackIDs.contains(track.id)
                                Button { engine.toggleAudioTrack(track) } label: {
                                    Label(active ? "停止 " + track.titleZh : track.titleZh,
                                          systemImage: active ? "stop.fill" : "speaker.wave.2.fill")
                                        .font(.system(size: 13, weight: .bold, design: .rounded))
                                        .padding(.vertical, 7).padding(.horizontal, 10)
                                        .background(current || active ? Color.sage : Color.sky.opacity(0.65), in: Capsule())
                                        .foregroundStyle(current || active ? .white : Color.ink)
                                }.buttonStyle(StoryButtonStyle()).disabled(engine.recording)
                            }
                        }
                    }
                    if !spots.isEmpty {
                        CourseWrapLayout(spacing: 6) {
                            ForEach(spots) { spot in
                                Button { engine.tapHotspot(spot) } label: {
                                    Label(spot.labelEn, systemImage: "speaker.wave.1")
                                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                                        .padding(.horizontal, 9).padding(.vertical, 6)
                                        .background(Color.lemon.opacity(0.66), in: Capsule())
                                }.buttonStyle(StoryButtonStyle()).disabled(engine.recording)
                            }
                        }
                    }
                    if let ids = card.cardIDs, !ids.isEmpty {
                        Button("查看人物卡") { showPeople = true }
                            .disabled(engine.recording)
                            .popover(isPresented: $showPeople) {
                                VStack(alignment: .leading, spacing: 12) {
                                    Text("点一下人物，听听名字").bold()
                                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(92)), count: 4)) {
                                        ForEach(unit.vocabulary.filter { ids.contains($0.id) }) { person in
                                            if let url = unit.assetURL(for: person.image) {
                                                let speaking = engine.isPlayingOrSpeaking("fc:\(person.id)")
                                                Button { engine.toggleFlashcardAudio(person) } label: {
                                                    VStack(spacing: 3) {
                                                        WarmCourseImage(url: url).frame(width: 76, height: 64)
                                                        HStack(spacing: 3) {
                                                            if speaking {
                                                                Image(systemName: "speaker.wave.2.fill").font(.caption2).foregroundStyle(Color.sage)
                                                            }
                                                            Text(person.word).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                                                        }
                                                        Text(person.zh).font(.caption2).foregroundStyle(Color.quiet).lineLimit(1).minimumScaleFactor(0.75)
                                                    }
                                                    .padding(4)
                                                    .frame(width: 92)
                                                    .background(speaking ? Color.mint.opacity(0.45) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                                                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(speaking ? Color.sage : Color.clear, lineWidth: 1.5))
                                                }.buttonStyle(.plain)
                                            }
                                        }
                                    }
                                }.frame(width: 410).padding()
                            }
                    }
                    if let id = engine.studyRecordID {
                        recordingControls("", id: id, replying: true)
                    }
                    if let key = card.reviewText {
                        Button("核对本页答案") { studyAnswers = true }
                            .buttonStyle(.bordered)
                            .popover(isPresented: $studyAnswers) {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("本页参考答案").bold()
                                    ScrollView { Text(key).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                                        .frame(width: 360, height: 230)
                                }.padding()
                            }
                    }
                    if parts.count > 1 {
                        subItemFooterButtons(count: parts.count, activeIndex: engine.activeSubItemIndex,
                                             emphasizeNext: engine.isSpokenCompleted("response:" + part.id), noun: "项")
                    } else if let lesson = engine.activeLesson,
                              let pages = PowerUpCourseOutline.examPages(engine.activeCardIndex, in: lesson) {
                        HStack(spacing: 12) {
                            if engine.activeCardIndex > pages.lowerBound {
                                Button { engine.previousCardOrLesson() } label: {
                                    Label("上一页", systemImage: "chevron.left")
                                        .padding(.horizontal, 12).padding(.vertical, 8)
                                        .background(Color.paper, in: Capsule())
                                        .overlay(Capsule().strokeBorder(Color.lilacEdge.opacity(0.45)))
                                }.buttonStyle(StoryButtonStyle())
                            }
                            let more = engine.activeCardIndex + 1 < pages.upperBound
                            let next = engine.activeCardIndex + 1 < lesson.cards.count ? "下一步 →" : "下一课 →"
                            inlineNextStepButton(label: more ? "下一页 →" : (engine.atUnitEnd ? "查看进度" : next))
                        }
                    } else { inlineNextStepButton() }
                }
                .frame(width: min(435, size.width * 0.40), alignment: .leading)
                .padding(layout.inset)
                .toyCard(Color.card, Color.lilacEdge.opacity(0.5), radius: 18)
            }
        }
    }

    private func pageExploreCard(unit: PowerUpUnit, card: PowerUpCard, stageSize: CGSize) -> some View {
        let images = card.pageImages ?? []
        let layout = PowerUpStageLayout(size: stageSize)
        let safePageIdx = min(max(0, explorePageSelection), max(0, images.count - 1))
        let region = card.pageRegion(for: images.indices.contains(safePageIdx) ? images[safePageIdx] : nil)
        let spots = (card.hotspots ?? []).map { region?.project($0) ?? $0 }
        let tracks = card.audioTracks ?? []
        return HStack(alignment: .center, spacing: 16) {
            VStack(spacing: 8) {
                if images.count > 1 {
                    Picker("页", selection: $explorePageSelection) {
                        ForEach(images.indices, id: \.self) { idx in Text("第 \(idx+1) 页").tag(idx) }
                    }.pickerStyle(.segmented).labelsHidden()
                }
                if images.indices.contains(safePageIdx),
                   let url = unit.assetURL(for: images[safePageIdx]), let page = CourseImageCache.image(for: url, region: region) {
                    interactivePageCanvas(image: page, hotspots: safePageIdx == 0 ? spots : [],
                                          maxHeight: stageSize.height - (images.count > 1 ? 40 : 4))
                }
            }
            .frame(maxWidth: .infinity)

            VStack(alignment: .leading, spacing: layout.gap) {
                HStack {
                    Text(tracks.isEmpty ? "看图说一说" : "教材原声").font(.system(size: 14, weight: .bold, design: .rounded))
                    Spacer()
                    inlineNextStepButton()
                }
                if !tracks.isEmpty {
                    CourseWrapLayout(spacing: 6) {
                        ForEach(tracks) { track in
                            let playing = engine.playingAudioID == "track:\(track.id)"
                            Button { engine.toggleAudioTrack(track) } label: {
                                Label(track.titleZh, systemImage: playing ? "stop.fill" : "play.fill")
                                    .font(.system(size: layout.compact ? 12 : 13, weight: .semibold, design: .rounded))
                                    .foregroundStyle(playing ? .white : Color.ink)
                                    .padding(.horizontal, layout.compact ? 8 : 10).padding(.vertical, layout.compact ? 4 : 7)
                                    .background(playing ? AnyShapeStyle(courseHeroGradient) : AnyShapeStyle(Color.sky.opacity(0.60)), in: Capsule())
                            }
                            .buttonStyle(StoryButtonStyle()).help(track.titleEn)
                        }
                    }
                }
                if !spots.isEmpty {
                    let count = spots.filter { engine.isHotspotFound($0.id) }.count
                    Text("点读词句 · \(count)/\(spots.count)")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 2), spacing: layout.compact ? 4 : 6) {
                        ForEach(spots) { spot in
                            let selected = engine.activeHotspot?.id == spot.id
                            let found = engine.isHotspotFound(spot.id)
                            Button { engine.tapHotspot(spot) } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: selected ? "speaker.wave.2.fill" : (found ? "checkmark.circle.fill" : "speaker.wave.1"))
                                    Text(spot.effectiveSpokenEn)
                                        .lineLimit(2).minimumScaleFactor(0.84)
                                        .multilineTextAlignment(.leading)
                                }
                                .font(.system(size: layout.compact ? 12 : 15, weight: .bold, design: .rounded))
                                .frame(maxWidth: .infinity, minHeight: layout.compact ? 18 : 22, alignment: .leading)
                                .foregroundStyle(selected ? .white : Color.ink)
                                .padding(.horizontal, layout.compact ? 7 : 8).padding(.vertical, layout.compact ? 4 : 6)
                                .background(selected ? AnyShapeStyle(courseHeroGradient) : AnyShapeStyle(found ? Color.mint.opacity(0.5) : Color.paper), in: RoundedRectangle(cornerRadius: 10))
                            }
                            .buttonStyle(StoryButtonStyle()).help("\(spot.effectiveSpokenEn) · \(spot.labelZh)")
                        }
                    }
                }
                if let spot = engine.activeHotspot {
                    spotlight(spot, compact: layout.compact)
                } else if !spots.isEmpty {
                    Label("点图或词条，听一听，跟着读。", systemImage: "hand.tap.fill")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.quiet)
                        .padding(.vertical, layout.compact ? 4 : 6)
                }
            }
            .frame(width: layout.readingWidth - 2 * layout.inset)
            .padding(layout.inset)
            .toyCard(Color.card, Color.lilacEdge.opacity(0.45), radius: 18)
        }
    }

    private func spotlight(_ spot: PowerUpHotspot, compact: Bool) -> some View {
        let playing = engine.isPlayingOrSpeaking("hs:\(spot.id)")
        return VStack(alignment: .leading, spacing: compact ? 5 : 8) {
            spokenText(spot.effectiveSpokenEn, fontSize: compact ? 17 : 25)
            Text(spot.labelZh).font(.system(size: compact ? 12 : 13, weight: .medium, design: .rounded)).foregroundStyle(Color.quiet)
            HStack(spacing: 8) {
                Button { engine.toggleHotspotAudio(spot) } label: {
                    Label(playing ? "停止" : "再听一次", systemImage: playing ? "stop.fill" : "speaker.wave.2.fill")
                        .padding(.horizontal, 11).padding(.vertical, compact ? 5 : 8)
                        .background(Color.sky.opacity(0.8), in: Capsule())
                }.buttonStyle(StoryButtonStyle())
                Button { engine.toggleSpeakingRecording(expectedText: spot.effectiveSpokenEn, trackingID: spot.id) } label: {
                    Label(engine.recording ? "停止录音" : "跟着读", systemImage: engine.recording ? "stop.circle.fill" : "mic.fill")
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11).padding(.vertical, compact ? 5 : 8)
                        .background(courseHeroGradient, in: Capsule())
                }.buttonStyle(StoryButtonStyle())
                if engine.recordedAudioData != nil {
                    Button { engine.toggleMyRecordingReplay() } label: {
                        Image(systemName: engine.playingMyRecording ? "stop.fill" : "waveform")
                            .padding(compact ? 6 : 9).background(Color.mint, in: Circle())
                    }.buttonStyle(StoryButtonStyle()).help("听我的录音").accessibilityLabel("听我的录音")
                }
            }.font(.system(size: 13, weight: .bold, design: .rounded))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(compact ? 8 : 10)
        .background(Color.mint.opacity(0.28), in: RoundedRectangle(cornerRadius: 14))
    }

    private func interactivePageCanvas(image: NSImage, hotspots: [PowerUpHotspot], maxHeight: CGFloat,
                                       overText: Bool = false) -> some View {
        let aspect = max(0.5, image.size.width / max(1, image.size.height))
        return ZStack {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(aspect, contentMode: .fit)
                .overlay {
                    Rectangle().fill(Color.bookPaperTint).blendMode(.multiply).allowsHitTesting(false)
                }
                .overlay {
                    GeometryReader { geo in
                        ForEach(hotspots) { hs in
                            let selected = engine.activeHotspot?.id == hs.id
                            let found = engine.isHotspotFound(hs.id)
                            let d = max(36, min(geo.size.width, geo.size.height) * hs.radius * 1.45)
                            Button { engine.tapHotspot(hs) } label: {
                                ZStack {
                                    Circle()
                                        .fill(selected ? Color.sage.opacity(0.35) : (found ? Color.mint.opacity(0.35) : Color.white.opacity(0.28)))
                                        .overlay(
                                            Circle().strokeBorder(
                                                selected ? Color.sage : (found ? courseAccentGreen : Color.peachEdge),
                                                style: StrokeStyle(lineWidth: selected ? 3.2 : (found ? 2.6 : 2.2), dash: (selected || found) ? [] : [5, 4])
                                            )
                                        )
                                    // On a printed word, keep the letters visible inside the tap target.
                                    if !overText {
                                        Image(systemName: selected ? "speaker.wave.2.fill" : (found ? "checkmark.circle.fill" : "speaker.wave.1.fill"))
                                            .font(.system(size: selected ? 18 : 15, weight: .bold))
                                            .foregroundStyle(selected ? .white : (found ? courseAccentGreen : Color.ink.opacity(0.82)))
                                            .padding(4)
                                            .background(selected ? Color.sage : Color.white.opacity(0.9), in: Circle())
                                    }
                                }
                                .frame(width: d, height: d)
                            }
                            .buttonStyle(.plain)
                            .position(x: geo.size.width * hs.x, y: geo.size.height * hs.y)
                            .help("\(hs.effectiveSpokenEn) · \(hs.labelZh)")
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .shadow(color: Color.lilacEdge.opacity(0.22), radius: 10, y: 4)
        }
        .frame(maxWidth: .infinity)
        .frame(maxHeight: maxHeight)
    }

    // MARK: Card 3 · Unified Word->Sentence Read-Aloud Card (Zero Duplication! PUC-015)

    private func readAloudCard(unit: PowerUpUnit, card: PowerUpCard, stageSize: CGSize) -> some View {
        let items = card.readItems ?? []
        let centered = engine.activeReadItem?.image == nil
        let safeIdx = min(max(0, engine.activeSubItemIndex), max(0, items.count - 1))
        let compact = stageSize.height < 590 || stageSize.width < 840
        let imgSize = floor(min(420, stageSize.width * 0.395, stageSize.height * (compact ? 0.60 : 0.66)))

        return VStack(alignment: centered ? .center : .leading, spacing: compact ? 10 : 14) {
            // Named word/sentence selector pills (clicking immediately pronounces exact English!)
            if items.count > 1 {
                CourseWrapLayout(spacing: 6, centered: centered) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { idx, it in
                        let active = idx == safeIdx
                        let done = engine.isReadSentenceCompleted(it.id)
                        let pillText = it.isWord ? it.sentenceEn : "句 \(items[...idx].filter { !$0.isWord }.count)"
                        Button { engine.selectSubItem(idx) } label: {
                            HStack(spacing: 4) {
                                if done {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 11))
                                        .foregroundStyle(active ? .white : courseAccentGreen)
                                }
                                Text(pillText)
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(active ? .white : Color.ink)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(active ? AnyShapeStyle(courseHeroGradient) : AnyShapeStyle(it.isWord ? Color.paper : Color.lilac.opacity(0.5)), in: Capsule())
                            .overlay(Capsule().strokeBorder(active ? Color.clear : Color.lilacEdge.opacity(0.45)))
                        }.buttonStyle(StoryButtonStyle())
                    }
                }
            }

            if items.indices.contains(safeIdx) {
                let item = items[safeIdx]
                let done = engine.isReadSentenceCompleted(item.id)
                let playKey = "read:\(item.id)"
                let playing = engine.isPlayingOrSpeaking(playKey)

                HStack(alignment: .center, spacing: 28) {
                    if let img = item.image, let url = unit.assetURL(for: img) {
                        WarmCourseImage(url: url, cornerRadius: 20, region: card.pageRegion(for: img, itemID: item.id))
                            .frame(width: imgSize, height: imgSize)
                            .padding(10)
                            .background(Color.paper, in: RoundedRectangle(cornerRadius: 24))
                            .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(done ? courseAccentGreen : Color.lilacEdge.opacity(0.4), lineWidth: done ? 2 : 1))
                    }

                    VStack(alignment: centered ? .center : .leading, spacing: compact ? 11 : 16) {
                        HStack(spacing: 8) {
                            Text(item.isWord ? "核心词认读" : "核心句朗读")
                                .font(.system(size: 12, weight: .heavy, design: .rounded))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10).padding(.vertical, 4)
                                .background(item.isWord ? AnyShapeStyle(courseHeroGradient) : AnyShapeStyle(Color.sage), in: Capsule())
                            if done {
                                Label("已过关", systemImage: "checkmark.seal.fill")
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .foregroundStyle(courseAccentGreen)
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(Color.mint.opacity(0.6), in: Capsule())
                            }
                        }

                        if let result = engine.speechResult {
                            CourseWrapLayout(spacing: compact ? 6 : 8, centered: centered) {
                                ForEach(result.words) { w in
                                    Text(w.word)
                                        .font(.system(size: item.isWord ? (compact ? 36 : 44) : (compact ? 26 : 36), weight: .heavy, design: .rounded))
                                        .foregroundStyle(w.matched ? courseAccentGreen : Color.peachEdge)
                                        .padding(.horizontal, compact ? 9 : 12).padding(.vertical, compact ? 4 : 6)
                                        .background(w.matched ? Color.mint.opacity(0.65) : Color.peach.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
                                }
                            }
                        } else {
                            Text(item.sentenceEn)
                                .font(.system(size: item.isWord ? (compact ? 42 : 50) : (compact ? 32 : 40), weight: .heavy, design: .rounded))
                                .lineLimit(item.isWord ? 1 : nil)
                                .minimumScaleFactor(0.72)
                                .foregroundStyle(Color.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Text("含义：\(item.meaningZh)")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.quiet)

                        CourseWrapLayout(spacing: 10, centered: centered) {
                            Button { engine.toggleActiveReadAudio() } label: {
                                Label(playing ? "停止发音" : "听示范", systemImage: playing ? "stop.fill" : "speaker.wave.2.fill")
                                    .font(.system(size: 15, weight: .bold, design: .rounded))
                                    .padding(.horizontal, 16).padding(.vertical, 11)
                                    .background(Color.sky.opacity(0.8), in: Capsule())
                            }.buttonStyle(StoryButtonStyle())

                            Button {
                                engine.toggleSpeakingRecording(expectedText: item.sentenceEn, trackingID: item.id)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: engine.recording ? "stop.circle.fill" : "mic.fill")
                                    Text(engine.recording ? "读完点我停止" : "我来大声读")
                                    if engine.recording {
                                        CourseRecordingLevelBar(level: engine.recordingLevel)
                                    }
                                }
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 18).padding(.vertical, 11)
                                .background(engine.recording ? AnyShapeStyle(Color(PlayfulSurfaces.micStart)) : AnyShapeStyle(courseHeroGradient), in: Capsule())
                            }.buttonStyle(StoryButtonStyle())

                            if engine.recordedAudioData != nil {
                                Button { engine.toggleMyRecordingReplay() } label: {
                                    Label(engine.playingMyRecording ? "停止回放" : "听我的录音", systemImage: engine.playingMyRecording ? "stop.fill" : "waveform")
                                        .font(.system(size: 15, weight: .bold, design: .rounded))
                                        .padding(.horizontal, 15).padding(.vertical, 11)
                                        .background(Color.mint.opacity(0.85), in: Capsule())
                                }.buttonStyle(StoryButtonStyle())
                            }
                        }

                        subItemFooterButtons(count: items.count, activeIndex: safeIdx, emphasizeNext: done)
                    }
                }
            }
        }
        .multilineTextAlignment(centered ? .center : .leading)
        .padding(compact ? 14 : 18)
        .toyCard(Color.card, Color.lilacEdge.opacity(0.45), radius: 20)
    }

    // Legacy fallback if an external fixture uses flashcardSpeak directly
    private func legacyFlashcardSpeakCard(unit: PowerUpUnit, stageSize: CGSize) -> some View {
        let imgSize = max(250, min(380, stageSize.height * 0.66))
        return VStack(spacing: 14) {
            if let fc = engine.activeFlashcard {
                HStack(spacing: 24) {
                    if let url = unit.assetURL(for: fc.image) {
                        WarmCourseImage(url: url, cornerRadius: 18).frame(width: imgSize, height: imgSize)
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        Text(fc.word).font(.system(size: 46, weight: .heavy, design: .rounded))
                        Text(fc.zh).font(.system(size: 16)).foregroundStyle(Color.quiet)
                        HStack(spacing: 10) {
                            Button { engine.toggleFlashcardAudio(fc) } label: {
                                Label(engine.isPlayingOrSpeaking("fc:\(fc.id)") ? "停止" : "听示范", systemImage: "speaker.wave.2.fill")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .padding(.horizontal, 15).padding(.vertical, 10)
                                    .background(Color.sky.opacity(0.8), in: Capsule())
                            }.buttonStyle(StoryButtonStyle())
                            Button { engine.toggleSpeakingRecording(expectedText: fc.word, trackingID: fc.id) } label: {
                                Label(engine.recording ? "停下" : "跟着读", systemImage: "mic.fill")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 16).padding(.vertical, 10)
                                    .background(courseHeroGradient, in: Capsule())
                            }.buttonStyle(StoryButtonStyle())
                        }
                    }
                    Spacer()
                }
            }
        }
        .padding(18)
        .toyCard(Color.card, Color.lilacEdge.opacity(0.45), radius: 20)
    }

    // MARK: Card 4 · Official Stepped Multi-Part Activities (HUGE Reference Image + Per-Question Sliced Audio)

    private func enlargedPage(_ url: URL, region: PowerUpPageRegion?, title: String, size: CGSize) -> some View {
        VStack {
            HStack {
                Text(title).bold()
                Spacer()
                Button("收起") { studyZoom = false }.keyboardShortcut(.cancelAction)
            }
            ScrollView([.horizontal, .vertical]) {
                WarmCourseImage(url: url, region: region).frame(width: max(900, size.width))
            }.frame(width: min(940, size.width - 40), height: min(690, size.height - 80))
        }.padding(16)
    }

    private func readingReference(unit: PowerUpUnit, card: PowerUpCard, stage: CGSize) -> some View {
        let pages = card.readingPages
        let index = min(readingPage ?? engine.activeSubItemIndex, pages.count - 1)
        let page = pages[index]
        let region = card.pageRegion(for: page)
        return VStack(spacing: 8) {
            if let url = unit.assetURL(for: page) {
                WarmCourseImage(url: url, cornerRadius: 16, region: region)
                    .frame(maxWidth: .infinity, maxHeight: stage.height - 56)
                HStack(spacing: 6) {
                    if pages.count > 1 {
                        Button(index == 0 ? "看续文" : "看前文") { readingPage = index == 0 ? 1 : 0 }
                    }
                    Button("放大") { studyZoom = true }
                        .sheet(isPresented: $studyZoom) {
                            enlargedPage(url, region: region, title: index == 0 ? "原文" : "续文", size: stage)
                        }
                    if let track = card.audioTracks?.first {
                        let playing = engine.playingAudioID == "track:\(track.id)"
                        Button { engine.toggleAudioTrack(track) } label: {
                            Label(playing ? "停止" : "听原声", systemImage: playing ? "stop.fill" : "speaker.wave.2.fill")
                        }
                    }
                }.buttonStyle(.bordered)
            }
        }
    }

    private func scoreLabel(_ items: [PowerUpActivityItem]) -> some View {
        let score = engine.activityScore(items)
        let examples = score.examples == 0 ? "" : " · 例题 \(score.examples)"
        return Text("练习已对 \(score.solved)/\(score.total)\(examples)")
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .lineLimit(1).minimumScaleFactor(0.85)
            .foregroundStyle(score.solved == score.total ? courseAccentGreen : Color.quiet)
    }

    @ViewBuilder
    private var retryButton: some View {
        if let item = engine.activeActivityItem, engine.isActivityItemSolved(item) {
            Button { engine.retryActivityItem() } label: {
                Label("再练一次", systemImage: "arrow.counterclockwise")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(Color.sky.opacity(0.65), in: Capsule())
            }.buttonStyle(StoryButtonStyle()).disabled(engine.recording || engine.evaluatingSpeech)
        }
    }

    private func fillInCard(card: PowerUpCard, layout: PowerUpStageLayout) -> some View {
        let items = card.items ?? []
        let index = engine.activeSubItemIndex
        return VStack(spacing: layout.compact ? 18 : 25) {
            if items.indices.contains(index) {
                let item = items[index]
                let solved = engine.isActivityItemSolved(item)
                HStack {
                    subItemStepperBar(count: items.count, activeIndex: index, label: "选词") {
                        engine.isActivityItemSolved(items[$0])
                    }
                    Spacer()
                    scoreLabel(items)
                }
                VStack(spacing: 12) {
                    Text(item.promptZh)
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.quiet)
                    Text(solved ? item.promptEn.replacingOccurrences(of: "____", with: item.options[item.correctIndex]) : item.promptEn)
                        .font(.system(size: layout.compact ? 28 : 34, weight: .bold, design: .rounded))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(solved ? courseAccentGreen : Color.ink)
                }
                HStack(spacing: 16) {
                    ForEach(item.optionOrder, id: \.self) { choice in
                        let correct = solved && item.correctIndex == choice
                        Button { engine.answerActivityItem(item, choiceIndex: choice) } label: {
                            HStack(spacing: 8) {
                                if correct { Image(systemName: "checkmark.circle.fill") }
                                Text(item.options[choice])
                            }
                            .font(.system(size: 23, weight: .bold, design: .rounded))
                            .foregroundStyle(correct ? Color.white : Color.ink)
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .background(correct ? courseAccentGreen : Color.paper, in: RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(
                                correct ? Color.clear : Color.lilacEdge.opacity(0.7), lineWidth: 1.5))
                        }.buttonStyle(StoryButtonStyle()).disabled(solved)
                    }
                }.frame(maxWidth: 480)
                subItemFooterButtons(count: items.count, activeIndex: index, emphasizeNext: solved)
            }
        }
        .padding(layout.compact ? 24 : 32)
        .frame(width: layout.textExerciseWidth)
        .toyCard(engine.activityWrongItemID == nil ? Color.card : Color.peach.opacity(0.30), Color.lilacEdge.opacity(0.5), radius: 22)
    }

    private func officialActivityCard(unit: PowerUpUnit, card: PowerUpCard, stageSize: CGSize) -> some View {
        let mode = card.activityMode ?? "chooseNumber"
        let reference = card.activityPicture(for: engine.activeActivityItem)
        let hasRef = unit.assetURL(for: reference) != nil
        let layout = PowerUpStageLayout(size: stageSize)
        let hasControls = !card.usesSteppedActivityItems && (card.activityAudio != nil || card.activityAudio2 != nil)
        let refMaxH = stageSize.height - (hasControls ? 52 : 4)

        return HStack(alignment: .center, spacing: PowerUpStageLayout.referenceGap) {
            if !card.readingPages.isEmpty {
                readingReference(unit: unit, card: card, stage: stageSize)
                    .frame(width: layout.referenceWidth)
            } else if let ref = reference, let url = unit.assetURL(for: ref) {
                VStack(spacing: 8) {
                    WarmCourseImage(url: url, cornerRadius: 16, region: card.pageRegion(for: ref, itemID: engine.activeActivityItem?.id))
                        .frame(maxWidth: .infinity, maxHeight: refMaxH)
                        .shadow(color: Color.lilacEdge.opacity(0.22), radius: 10, y: 4)
                    if hasControls {
                        fullTrackAudioControls(card: card)
                    }
                }
                .frame(width: layout.referenceWidth)
            }

            VStack(alignment: .leading, spacing: layout.gap) {
                HStack {
                    Text(card.titleEn)
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                    Spacer()
                    if !hasRef && hasControls {
                        fullTrackAudioControls(card: card)
                    }
                }

                switch mode {
                case "matchPairs":
                    matchPairsView(unit: unit, card: card)
                case "multiPick":
                    multiPickView(unit: unit, card: card)
                default:
                    steppedActivityQuestionView(unit: unit, card: card, mode: mode, layout: layout)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(layout.inset)
            .toyCard(Color.card, Color.lilacEdge.opacity(0.45), radius: 20)
        }
    }

    @ViewBuilder
    private func fullTrackAudioControls(card: PowerUpCard) -> some View {
        HStack(spacing: 8) {
            if let a2 = card.activityAudio2 {
                let playing2 = engine.playingAudioID == a2
                Button { engine.toggleAudio(relativePath: a2) } label: {
                    Label(playing2 ? "停止前导" : "先听前导录音", systemImage: playing2 ? "stop.fill" : "play.fill")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Color.sky.opacity(0.7), in: Capsule())
                }.buttonStyle(StoryButtonStyle())
            }
            if let a1 = card.activityAudio {
                let playing = engine.playingAudioID == a1
                Button { engine.toggleAudio(relativePath: a1) } label: {
                    Label(playing ? "停止播放原声" : "播放本题原声", systemImage: playing ? "stop.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(courseHeroGradient, in: Capsule())
                }.buttonStyle(StoryButtonStyle())
            }
        }
    }

    private func steppedActivityQuestionView(unit: PowerUpUnit, card: PowerUpCard, mode: String, layout: PowerUpStageLayout) -> some View {
        let items = card.items ?? []
        let safeIdx = min(max(0, engine.activeSubItemIndex), max(0, items.count - 1))

        return VStack(alignment: .leading, spacing: layout.gap) {
            if items.count > 1 {
                HStack {
                    Text("第 \(safeIdx + 1) / \(items.count) 题")
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(courseHeroGradient, in: Capsule())
                    Spacer()
                    scoreLabel(items)
                }
                subItemNumbers(count: items.count, activeIndex: safeIdx) { engine.isActivityItemSolved(items[$0]) }
            }

            if items.indices.contains(safeIdx) {
                let item = items[safeIdx]
                let solved = engine.isActivityItemSolved(item)
                let wrong = engine.activityWrongItemID == item.id
                let countingAnswer = engine.activeCountingAnswer
                let hasSlice = item.audioStart != nil && item.audioEnd != nil
                let slicePlayKey = "item:\(item.id)"
                let playingSlice = engine.isPlayingOrSpeaking(slicePlayKey)
                let playingFull = card.activityAudio != nil && engine.playingAudioID == card.activityAudio

                VStack(alignment: .leading, spacing: layout.gap) {
                    if card.activityAudio != nil || card.activityAudio2 != nil {
                        CourseWrapLayout(spacing: 8) {
                            if card.activityAudio != nil {
                                Button { engine.toggleActiveActivityItemAudio() } label: {
                                    Label(
                                        playingSlice ? "停止第 \(safeIdx + 1) 题录音" : (hasSlice ? "听第 \(safeIdx + 1) 题原声" : "播放本题原声"),
                                        systemImage: playingSlice ? "stop.fill" : "speaker.wave.2.fill"
                                    )
                                    .font(.system(size: 15, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 13).padding(.vertical, 8)
                                    .background(courseHeroGradient, in: Capsule())
                                    .shadow(color: Color.sage.opacity(0.24), radius: 5, y: 2)
                                }.buttonStyle(StoryButtonStyle())
                            }

                            if hasSlice, card.activityAudio != nil {
                                Button { engine.toggleFullActivityAudio() } label: {
                                    Label(playingFull ? "停止整段" : "听整段原声", systemImage: playingFull ? "stop.fill" : "waveform")
                                        .font(.system(size: 12, weight: .bold, design: .rounded))
                                        .foregroundStyle(Color.ink)
                                        .padding(.horizontal, 11).padding(.vertical, 8)
                                        .background(Color.paper, in: Capsule())
                                        .overlay(Capsule().strokeBorder(Color.lilacEdge.opacity(0.45)))
                                }.buttonStyle(StoryButtonStyle())
                            }

                            if let a2 = card.activityAudio2 {
                                let playing2 = engine.playingAudioID == a2
                                Button { engine.toggleAudio(relativePath: a2) } label: {
                                    Label(playing2 ? "停止前导" : "先听前导录音", systemImage: playing2 ? "stop.fill" : "play.fill")
                                        .font(.system(size: 12, weight: .bold, design: .rounded))
                                        .foregroundStyle(Color.ink)
                                        .padding(.horizontal, 11).padding(.vertical, 8)
                                        .background(Color.sky.opacity(0.7), in: Capsule())
                                }.buttonStyle(StoryButtonStyle())
                            }
                        }
                    }

                    HStack(spacing: layout.gap) {
                        if let img = item.image, img != card.activityPicture(for: item), let url = unit.assetURL(for: img) {
                            let side = mode == "pictureMatch" ? layout.matchingPictureSide : (layout.compact ? 60 : 82)
                            // The circular cat illustrations share a page. Hide corners of neighboring pictures.
                            WarmCourseImage(url: url, cornerRadius: card.id == "hello-cats" ? side * 0.38 : 14)
                                .frame(width: side, height: side)
                                .padding(4)
                                .background(Color.card, in: RoundedRectangle(cornerRadius: 16))
                                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.lilacEdge.opacity(0.35)))
                        }
                        VStack(alignment: .leading, spacing: countingAnswer == nil ? 4 : layout.gap) {
                            Text(item.promptZh)
                                .font(.system(size: layout.compact ? 17 : 19, weight: .bold, design: .rounded))
                                .fixedSize(horizontal: false, vertical: true)
                            let english = item.englishPrompt(solved: solved)
                            if !english.isEmpty {
                                Text(english)
                                    .font(.system(size: countingAnswer == nil ? 14 : 17, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Color.quiet)
                                    .lineLimit(countingAnswer == nil ? nil : 1)
                                    .minimumScaleFactor(countingAnswer == nil ? 1 : 0.85)
                            }
                            if let countingAnswer {
                                if solved {
                                    Label(countingAnswer, systemImage: "checkmark.seal.fill")
                                        .font(.system(size: layout.matchingPictureSide < 200 ? 19 : 24, weight: .heavy, design: .rounded))
                                        .lineLimit(1).minimumScaleFactor(0.85)
                                        .foregroundStyle(courseAccentGreen)
                                }
                                Button { engine.toggleActiveActivityItemAudio() } label: {
                                    Label(playingSlice ? "停止朗读" : (solved ? "再听一遍" : "听题目"),
                                          systemImage: playingSlice ? "stop.fill" : "speaker.wave.2.fill")
                                        .font(.system(size: 14, weight: .bold, design: .rounded))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 13).padding(.vertical, 8)
                                        .background(courseHeroGradient, in: Capsule())
                                }.buttonStyle(StoryButtonStyle()).fixedSize()
                            }
                        }
                        if countingAnswer == nil {
                            Spacer(minLength: 0)
                            if solved {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.system(size: 28))
                                    .foregroundStyle(courseAccentGreen)
                            }
                        }
                    }

                    FlowOptionsRow(
                        order: card.presentationOrder(for: item),
                        item: item,
                        unit: unit,
                        mode: mode,
                        counting: countingAnswer != nil,
                        compact: layout.compact,
                        solved: solved
                    ) { idx in
                        engine.answerActivityItem(item, choiceIndex: idx)
                    }

                    if solved && engine.statusBanner != item.feedbackZh {
                        HStack(spacing: 6) {
                            Image(systemName: "star.fill").foregroundStyle(Color.starGold)
                            Text(item.feedbackZh)
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(courseAccentGreen)
                        }
                    }
                }
                .padding(layout.inset)
                .background(solved ? Color.mint.opacity(0.35) : (wrong ? Color.peach.opacity(0.45) : Color.paper), in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(solved ? courseAccentGreen.opacity(0.65) : Color.lilacEdge.opacity(0.35), lineWidth: solved ? 1.8 : 1))

                HStack {
                    if items.count > 1 {
                        Button { engine.previousSubItem() } label: {
                            Label("上一题", systemImage: "chevron.left")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background(Color.paper, in: Capsule())
                                .overlay(Capsule().strokeBorder(Color.lilacEdge.opacity(0.45)))
                        }.buttonStyle(StoryButtonStyle()).disabled(safeIdx == 0).opacity(safeIdx == 0 ? 0.45 : 1)
                    }
                    retryButton
                    Spacer(minLength: 0)
                    Button { engine.nextSubItem() } label: {
                        Label(safeIdx + 1 < items.count ? "下一题" : "下一步", systemImage: "chevron.right")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(solved ? .white : Color.ink)
                            .padding(.horizontal, 16).padding(.vertical, 8)
                            .background(solved ? AnyShapeStyle(courseHeroGradient) : AnyShapeStyle(Color.paper), in: Capsule())
                            .overlay(Capsule().strokeBorder(solved ? Color.clear : Color.lilacEdge.opacity(0.45)))
                    }.buttonStyle(StoryButtonStyle())
                }
            }
        }
    }

    @ViewBuilder
    private func matchLabel(word: String, image: URL?, pictureOnly: Bool) -> some View {
        if let image, pictureOnly {
            WarmCourseImage(url: image, cornerRadius: 7)
                .frame(maxWidth: .infinity).frame(height: 48)
        } else {
            if let image {
                WarmCourseImage(url: image, cornerRadius: 10).frame(width: 48, height: 48)
            }
            Text(word).font(.system(size: 16, weight: .bold, design: .rounded))
            Spacer()
        }
    }

    private func matchPairsView(unit: PowerUpUnit, card: PowerUpCard) -> some View {
        let pairs = card.pairs ?? []
        let rightOrder = card.derangedPairs
        return VStack(alignment: .leading, spacing: 12) {
            Text(card.titleZh.contains("首音") ? "先选左边，再选右边首音相同的词。" : "先点左边，再点右边配对的项。")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.quiet)
            HStack(alignment: .top, spacing: 10) {
                VStack(spacing: 10) {
                    ForEach(pairs) { pair in
                        let matched = engine.matchedPairIDs.contains(pair.id)
                        let selected = engine.selectedLeftPairID == pair.id
                        Button { engine.tapMatchLeft(pair.id) } label: {
                            HStack(spacing: 5) {
                                matchLabel(word: pair.leftEn, image: unit.assetURL(for: pair.leftImage),
                                           pictureOnly: !matched && card.pictureOnlySide == "left")
                                if matched { Image(systemName: "checkmark.circle.fill").foregroundStyle(courseAccentGreen) }
                            }
                            .padding(8)
                            .background(matched ? Color.mint.opacity(0.55) : (selected ? Color.sky.opacity(0.75) : Color.paper), in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(selected ? Color.sage : Color.lilacEdge.opacity(0.45), lineWidth: selected ? 2.2 : 1))
                        }.buttonStyle(StoryButtonStyle()).disabled(matched)
                    }
                }
                VStack(spacing: 10) {
                    ForEach(Array(rightOrder)) { pair in
                        let matched = engine.matchedPairIDs.contains(pair.id)
                        Button { engine.tapMatchRight(pair.id) } label: {
                            HStack(spacing: 5) {
                                matchLabel(word: pair.rightEn, image: unit.assetURL(for: pair.rightImage),
                                           pictureOnly: !matched && card.pictureOnlySide == "right")
                                if matched { Image(systemName: "checkmark.circle.fill").foregroundStyle(courseAccentGreen) }
                            }
                            .padding(8)
                            .background(matched ? Color.mint.opacity(0.55) : Color.paper, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.lilacEdge.opacity(0.45)))
                        }.buttonStyle(StoryButtonStyle()).disabled(matched)
                    }
                }
            }
            HStack { Spacer(); inlineNextStepButton() }
        }
    }

    private func multiPickView(unit: PowerUpUnit, card: PowerUpCard) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
                ForEach(card.items ?? []) { item in
                    let selected = engine.multiPickSelected.contains(item.id)
                    Button { engine.toggleMultiPick(item.id) } label: {
                        VStack(spacing: 3) {
                            if let img = item.image, let url = unit.assetURL(for: img) {
                                WarmCourseImage(url: url, cornerRadius: 12).frame(width: 60, height: 60)
                            }
                            Text(item.promptEn).font(.system(size: 13, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.85)
                            Text(item.promptZh).font(.system(size: 12, design: .rounded)).foregroundStyle(Color.quiet)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(6)
                        .background(selected ? Color.mint.opacity(0.6) : Color.paper, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(selected ? courseAccentGreen : Color.lilacEdge.opacity(0.4), lineWidth: selected ? 2.4 : 1))
                    }.buttonStyle(StoryButtonStyle())
                }
            }
            HStack(spacing: 12) {
                Button { engine.submitMultiPick() } label: {
                    Text(card.id == "u01-l03-c5" ? "检查听到的称呼" : "检查我的选择")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16).padding(.vertical, 9)
                        .background(courseHeroGradient, in: Capsule())
                }.buttonStyle(StoryButtonStyle())
                if !engine.multiPickFeedback.isEmpty {
                    Text(engine.multiPickFeedback)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.ink)
                }
                Spacer()
                inlineNextStepButton()
            }
        }
    }

    // MARK: Card 5 · Active Word Spelling (Exact Word Audio + Text-Free Flashcard + Tiles + Keyboard)

    private func wordSpellCard(unit: PowerUpUnit, card: PowerUpCard, stageSize: CGSize) -> some View {
        let items = card.spellItems ?? []
        let safeIdx = min(max(0, engine.activeSubItemIndex), max(0, items.count - 1))
        let compact = stageSize.height < 590 || stageSize.width < 840

        return VStack(alignment: .leading, spacing: compact ? 9 : 14) {
            subItemStepperBar(
                count: items.count,
                activeIndex: safeIdx,
                label: "拼词",
                isDone: { idx in engine.isWordSpelled(items[idx].id) }
            )

            if items.indices.contains(safeIdx) {
                let item = items[safeIdx]
                let solved = engine.spellSolved
                let targetCount = item.word.count
                let image = unit.assetURL(for: item.image)
                let layout = PowerUpSpellingLayout(stage: stageSize, letters: targetCount, hasImage: image != nil)
                let tileSide = layout.letterSide
                let letterFont = min(34, tileSide * 0.57)
                let playKey = "spell:\(item.id)"
                let playing = engine.isPlayingOrSpeaking(playKey)

                HStack(alignment: .top, spacing: PowerUpSpellingLayout.columnGap) {
                    if let url = image {
                        WarmCourseImage(url: url, cornerRadius: 18)
                            .frame(width: layout.imageSide, height: layout.imageSide)
                            .padding(PowerUpSpellingLayout.imagePadding)
                            .background(Color.paper, in: RoundedRectangle(cornerRadius: 22))
                            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(solved ? courseAccentGreen : Color.lilacEdge.opacity(0.45), lineWidth: solved ? 2.2 : 1))
                    }

                    VStack(alignment: .leading, spacing: compact ? 9 : 14) {
                        HStack(spacing: 8) {
                            let instruction = image == nil ? "听音，亲手拼出这个单词" : "看图听音，亲手拼出这个单词"
                            Text(solved ? "拼写成功！" : (card.isSpellingTest ? "看图拼出这个单词" : instruction))
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(solved ? courseAccentGreen : Color.sage)
                            if engine.isWordSpelled(item.id) {
                                Image(systemName: "checkmark.seal.fill")
                                    .foregroundStyle(courseAccentGreen)
                            }
                        }

                        if let frame = item.frame(solved: solved) {
                            Text(frame)
                                .font(.system(size: compact ? 22 : 28, weight: .heavy, design: .rounded))
                                .lineLimit(2).minimumScaleFactor(0.82)
                                .foregroundStyle(Color.ink)
                        }

                        Text("线索提示：\(item.hintZh)")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.quiet)

                        CourseWrapLayout(spacing: 8) {
                            Button { engine.toggleActiveSpellAudio() } label: {
                                Label(playing ? "停止发音" : "听单词", systemImage: playing ? "stop.fill" : "speaker.wave.2.fill")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .padding(.horizontal, 14).padding(.vertical, 8)
                                    .background(Color.sky.opacity(0.8), in: Capsule())
                            }.buttonStyle(StoryButtonStyle())

                            if !solved {
                                Button { engine.requestSpellClue() } label: {
                                    Label(engine.spellUsedClue ? "已用小提示" : "给一个字母提示", systemImage: "lightbulb.fill")
                                        .font(.system(size: 13, weight: .bold, design: .rounded))
                                        .padding(.horizontal, 13).padding(.vertical, 8)
                                        .background(Color.lemon, in: Capsule())
                                        .overlay(Capsule().strokeBorder(Color.lemonEdge.opacity(0.6)))
                                }.buttonStyle(StoryButtonStyle()).disabled(engine.spellUsedClue)

                                if !engine.spellTypedLetters.isEmpty {
                                    Button { engine.backspaceSpell() } label: {
                                        Label("退格", systemImage: "delete.left")
                                            .font(.system(size: 13, weight: .bold, design: .rounded))
                                            .padding(.horizontal, 12).padding(.vertical, 8)
                                            .background(Color.paper, in: Capsule())
                                    }.buttonStyle(StoryButtonStyle())
                                }
                            } else {
                                Button { engine.resetSpell() } label: {
                                    Label("再拼一次", systemImage: "arrow.counterclockwise")
                                        .font(.system(size: 13, weight: .bold, design: .rounded))
                                        .padding(.horizontal, 12).padding(.vertical, 8)
                                        .background(Color.paper, in: Capsule())
                                }.buttonStyle(StoryButtonStyle())
                            }
                        }

                        HStack(spacing: layout.gap) {
                            ForEach(0..<targetCount, id: \.self) { slot in
                                let filled = slot < engine.spellTypedLetters.count
                                let isNext = slot == engine.spellTypedLetters.count && !solved
                                let wrongHere = engine.spellWrongLetter != nil && isNext
                                let letter = filled ? String(engine.spellTypedLetters[slot].letter) : ""
                                Text(letter)
                                    .font(.system(size: letterFont, weight: .heavy, design: .rounded))
                                    .foregroundStyle(solved ? courseAccentGreen : Color.ink)
                                    .frame(width: tileSide, height: tileSide)
                                    .background(
                                        (solved ? Color.mint : (wrongHere ? Color.peach : (filled ? Color.mint.opacity(0.65) : Color.paper)))
                                            .clipShape(RoundedRectangle(cornerRadius: 14))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14)
                                            .strokeBorder(
                                                solved ? courseAccentGreen : (wrongHere ? Color.peachEdge : (isNext ? Color.sage : Color.lilacEdge.opacity(0.5))),
                                                lineWidth: isNext || solved ? 2.4 : 1.3
                                            )
                                    )
                            }
                        }

                        if !engine.spellClueText.isEmpty && !solved {
                            Text(engine.spellClueText)
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(Color.sage)
                        }

                        if !solved {
                            Text("点下面彩色字母块，或直接用键盘敲出字母")
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                .foregroundStyle(Color.quiet)
                            HStack(spacing: layout.gap) {
                                ForEach(engine.spellLetterBank) { tile in
                                    let tint = PlayfulTint.badges[tile.id % PlayfulTint.badges.count]
                                    Button {
                                        spellFocused = true
                                        engine.tapSpellTile(id: tile.id)
                                    } label: {
                                        Text(String(tile.letter))
                                            .font(.system(size: letterFont - 2, weight: .heavy, design: .rounded))
                                            .foregroundStyle(tile.used ? Color.quiet.opacity(0.25) : Color.ink)
                                            .frame(width: tileSide, height: tileSide)
                                            .background(tile.used ? Color.card.opacity(0.45) : tint.fill, in: RoundedRectangle(cornerRadius: 14))
                                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(tile.used ? Color.lilacEdge.opacity(0.2) : tint.edge.opacity(0.65), lineWidth: 1.5))
                                    }
                                    .buttonStyle(StoryButtonStyle())
                                    .disabled(tile.used || solved)
                                }
                            }
                        } else {
                            CourseWrapLayout(spacing: 10) {
                                Button {
                                    engine.toggleSpeakingRecording(expectedText: item.word, trackingID: item.id)
                                } label: {
                                    HStack(spacing: 7) {
                                        Image(systemName: engine.recording ? "stop.circle.fill" : "mic.fill")
                                        Text(engine.recording ? "读完点停止" : "大声读出 \(item.word)")
                                        if engine.recording { CourseRecordingLevelBar(level: engine.recordingLevel) }
                                    }
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 16).padding(.vertical, 9)
                                    .background(engine.recording ? AnyShapeStyle(Color(PlayfulSurfaces.micStart)) : AnyShapeStyle(courseHeroGradient), in: Capsule())
                                }.buttonStyle(StoryButtonStyle())

                                if engine.recordedAudioData != nil {
                                    Button { engine.toggleMyRecordingReplay() } label: {
                                        Label(engine.playingMyRecording ? "停止回放" : "听我的录音", systemImage: engine.playingMyRecording ? "stop.fill" : "waveform")
                                            .font(.system(size: 14, weight: .bold, design: .rounded))
                                            .padding(.horizontal, 14).padding(.vertical, 9)
                                            .background(Color.mint.opacity(0.85), in: Capsule())
                                    }.buttonStyle(StoryButtonStyle())
                                }
                            }
                        }

                        subItemFooterButtons(count: items.count, activeIndex: safeIdx, emphasizeNext: solved)
                    }
                }
            }
        }
        .padding(.horizontal, PowerUpSpellingLayout.inset)
        .padding(.vertical, compact ? 12 : PowerUpSpellingLayout.inset)
        .toyCard(Color.card, engine.spellSolved ? courseAccentGreen.opacity(0.75) : Color.lilacEdge.opacity(0.45), radius: 20)
        .focusable()
        .focused($spellFocused)
        .focusEffectDisabled()
        .onAppear { spellFocused = true }
        .onChange(of: engine.activeSubItemIndex) { _, _ in spellFocused = true }
        .onKeyPress { press in
            guard press.modifiers.intersection([.command, .control, .option]).isEmpty else { return .ignored }
            if engine.spellSolved && (press.key == .return || press.key == .space) {
                engine.nextSubItem()
                return .handled
            }
            if press.key == .delete {
                engine.backspaceSpell()
                return .handled
            }
            if let ch = press.characters.first, ch.isASCII && (ch.isLetter || ch == "-") {
                engine.handleSpellKey(ch)
                return .handled
            }
            return .ignored
        }
    }

    // MARK: Card 6 · Active Sentence Building (Word Tiles + Keyboard Full Sentence + Read Aloud)

    private func sentenceBuildCard(unit: PowerUpUnit, card: PowerUpCard, stageSize: CGSize) -> some View {
        let items = card.sentenceItems ?? []
        let phrase = card.isPhraseBuild
        let centered = engine.activeSentenceItem?.image == nil
        let safeIdx = min(max(0, engine.activeSubItemIndex), max(0, items.count - 1))
        let imgSize = min(360, stageSize.width * 0.37, stageSize.height * 0.60)

        return VStack(alignment: centered ? .center : .leading, spacing: 14) {
            subItemStepperBar(
                count: items.count,
                activeIndex: safeIdx,
                label: phrase ? "组词" : "组句",
                isDone: { idx in engine.isSentenceBuilt(items[idx].id) }
            )

            if items.indices.contains(safeIdx) {
                let item = items[safeIdx]
                let solved = engine.sentenceSolved
                let playKey = "sent:\(item.id)"
                let playing = engine.isPlayingOrSpeaking(playKey)

                HStack(alignment: .top, spacing: 24) {
                    if let img = item.image, let url = unit.assetURL(for: img) {
                        WarmCourseImage(url: url, cornerRadius: 18, region: card.pageRegion(for: img, itemID: item.id))
                            .frame(width: imgSize, height: imgSize)
                            .padding(10)
                            .background(Color.paper, in: RoundedRectangle(cornerRadius: 22))
                            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(solved ? courseAccentGreen : Color.lilacEdge.opacity(0.45), lineWidth: solved ? 2.2 : 1))
                    }

                    VStack(alignment: centered ? .center : .leading, spacing: 14) {
                        Text(item.hintZh)
                            .font(.system(size: 19, weight: .bold, design: .rounded))
                            .fixedSize(horizontal: false, vertical: true)

                        CourseWrapLayout(spacing: 8, centered: centered) {
                            Button { engine.toggleActiveSentenceAudio() } label: {
                                Label(playing ? "停止发音" : (phrase ? "听短语" : "听整句"), systemImage: playing ? "stop.fill" : "speaker.wave.2.fill")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .padding(.horizontal, 14).padding(.vertical, 8)
                                    .background(Color.sky.opacity(0.8), in: Capsule())
                            }.buttonStyle(StoryButtonStyle())

                            Button {
                                engine.sentenceKeyboardMode.toggle()
                            } label: {
                                Label(
                                    engine.sentenceKeyboardMode ? "切换词块" : (phrase ? "键盘拼短语" : "切换键盘拼整句"),
                                    systemImage: engine.sentenceKeyboardMode ? "rectangle.3.group.fill" : "keyboard"
                                )
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(Color.sage)
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(Color.lilac.opacity(0.8), in: Capsule())
                            }.buttonStyle(StoryButtonStyle()).disabled(solved)

                            if !solved {
                                Button { engine.requestSentenceClue() } label: {
                                    Label(engine.sentenceUsedClue ? "已看提示" : "小提示", systemImage: "lightbulb.fill")
                                        .font(.system(size: 13, weight: .bold, design: .rounded))
                                        .padding(.horizontal, 12).padding(.vertical, 8)
                                        .background(Color.lemon, in: Capsule())
                                        .overlay(Capsule().strokeBorder(Color.lemonEdge.opacity(0.6)))
                                }.buttonStyle(StoryButtonStyle()).disabled(engine.sentenceUsedClue)
                            } else {
                                Button { engine.resetSentenceBuild() } label: {
                                    Label(phrase ? "重新组词" : "重新组句", systemImage: "arrow.counterclockwise")
                                        .font(.system(size: 13, weight: .bold, design: .rounded))
                                        .padding(.horizontal, 12).padding(.vertical, 8)
                                        .background(Color.paper, in: Capsule())
                                }.buttonStyle(StoryButtonStyle())
                            }
                        }

                        if !engine.sentenceClueText.isEmpty && !solved {
                            Text(engine.sentenceClueText)
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(Color.sage)
                        }

                        if engine.sentenceKeyboardMode {
                            VStack(alignment: .leading, spacing: 10) {
                                TextField(phrase ? "用空格分开每个词…" : "试着用键盘把完整的英文句子写出来…", text: $engine.sentenceTypedInput)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 22, weight: .bold, design: .rounded))
                                    .padding(.horizontal, 14).padding(.vertical, 12)
                                    .background(Color.paper, in: RoundedRectangle(cornerRadius: 14))
                                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(solved ? courseAccentGreen : Color.lilacEdge, lineWidth: 1.8))
                                    .onSubmit { engine.checkTypedSentence() }
                                    .disabled(solved)

                                if !solved {
                                    Button { engine.checkTypedSentence() } label: {
                                        Label(phrase ? "检查短语" : "检查我写的句子", systemImage: "checkmark.circle.fill")
                                            .font(.system(size: 14, weight: .bold, design: .rounded))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 16).padding(.vertical, 9)
                                            .background(courseHeroGradient, in: Capsule())
                                    }
                                    .buttonStyle(StoryButtonStyle())
                                    .disabled(engine.sentenceTypedInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                }

                                if !engine.sentenceSlotChecks.isEmpty && !solved {
                                    CourseWrapLayout(spacing: 6) {
                                        ForEach(Array(item.words.enumerated()), id: \.offset) { idx, _ in
                                            let ok = idx < engine.sentenceSlotChecks.count && engine.sentenceSlotChecks[idx]
                                            Text("第 \(idx + 1) 词 \(ok ? "✓" : "?")")
                                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                                .foregroundStyle(ok ? courseAccentGreen : Color.peachEdge)
                                                .padding(.horizontal, 9).padding(.vertical, 4)
                                                .background((ok ? Color.mint : Color.peach).opacity(0.75), in: Capsule())
                                        }
                                    }
                                }
                            }
                        } else {
                            CourseWrapLayout(spacing: 8, centered: centered) {
                                ForEach(0..<item.words.count, id: \.self) { slot in
                                    if slot < engine.sentencePlacedWords.count {
                                        let tile = engine.sentencePlacedWords[slot]
                                        let checked = slot < engine.sentenceSlotChecks.count
                                        let isRight = solved || (checked && engine.sentenceSlotChecks[slot])
                                        let isWrong = checked && !engine.sentenceSlotChecks[slot]
                                        Button { engine.removeSentenceWord(at: slot) } label: {
                                            Text(tile.word)
                                                .font(.system(size: 21, weight: .bold, design: .rounded))
                                                .foregroundStyle(Color.ink)
                                                .padding(.horizontal, 15).padding(.vertical, 10)
                                                .background(isRight ? Color.mint : (isWrong ? Color.peach : Color.sky.opacity(0.85)), in: RoundedRectangle(cornerRadius: 14))
                                                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(isRight ? courseAccentGreen : (isWrong ? Color.peachEdge : Color.skyEdge), lineWidth: 1.8))
                                        }.buttonStyle(StoryButtonStyle()).disabled(solved)
                                    } else {
                                        RoundedRectangle(cornerRadius: 14)
                                            .strokeBorder(style: StrokeStyle(lineWidth: 1.8, dash: [6, 4]))
                                            .foregroundStyle(Color.lilacEdge.opacity(0.75))
                                            .frame(width: 78, height: 46)
                                    }
                                }
                                Text(item.punctuation)
                                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                                    .foregroundStyle(Color.sage)
                            }
                            .padding(.vertical, 4)

                            if !solved {
                                Text(phrase ? "按顺序点词块，组成短语。" : "按正确顺序点击下面的词块组出整句话（点已放上的词块可撤回）")
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .foregroundStyle(Color.quiet)
                                CourseWrapLayout(spacing: 8, centered: centered) {
                                    ForEach(engine.sentenceWordBank) { tile in
                                        let tint = PlayfulTint.badges[tile.id % PlayfulTint.badges.count]
                                        Button { engine.tapSentenceTile(id: tile.id) } label: {
                                            Text(tile.word)
                                                .font(.system(size: 21, weight: .bold, design: .rounded))
                                                .foregroundStyle(tile.used ? Color.quiet.opacity(0.25) : Color.ink)
                                                .padding(.horizontal, 16).padding(.vertical, 10)
                                                .background(tile.used ? Color.card.opacity(0.45) : tint.fill, in: RoundedRectangle(cornerRadius: 14))
                                                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(tile.used ? Color.lilacEdge.opacity(0.2) : tint.edge.opacity(0.65), lineWidth: 1.5))
                                        }
                                        .buttonStyle(StoryButtonStyle())
                                        .disabled(tile.used || solved)
                                    }
                                }
                            }
                        }

                        if solved {
                            Label(phrase ? "短语组好啦！\(item.sentenceEn)" : "整句组好啦：\(item.sentenceEn)", systemImage: "star.fill")
                                .font(.system(size: 18, weight: .bold, design: .rounded))
                                .foregroundStyle(courseAccentGreen)

                            CourseWrapLayout(spacing: 10, centered: centered) {
                                Button {
                                    engine.toggleSpeakingRecording(expectedText: item.sentenceEn, trackingID: item.id)
                                } label: {
                                    HStack(spacing: 7) {
                                        Image(systemName: engine.recording ? "stop.circle.fill" : "mic.fill")
                                        Text(engine.recording ? "读完点停止" : "大声读出这句")
                                        if engine.recording { CourseRecordingLevelBar(level: engine.recordingLevel) }
                                    }
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 16).padding(.vertical, 9)
                                    .background(engine.recording ? AnyShapeStyle(Color(PlayfulSurfaces.micStart)) : AnyShapeStyle(courseHeroGradient), in: Capsule())
                                }.buttonStyle(StoryButtonStyle())

                                if engine.recordedAudioData != nil {
                                    Button { engine.toggleMyRecordingReplay() } label: {
                                        Label(engine.playingMyRecording ? "停止回放" : "听我的录音", systemImage: engine.playingMyRecording ? "stop.fill" : "waveform")
                                            .font(.system(size: 14, weight: .bold, design: .rounded))
                                            .padding(.horizontal, 14).padding(.vertical, 9)
                                            .background(Color.mint.opacity(0.85), in: Capsule())
                                    }.buttonStyle(StoryButtonStyle())
                                }
                            }
                        }

                        subItemFooterButtons(count: items.count, activeIndex: safeIdx, emphasizeNext: solved)
                    }
                }
            }
        }
        .padding(18)
        .toyCard(Color.card, engine.sentenceSolved ? courseAccentGreen.opacity(0.75) : Color.lilacEdge.opacity(0.45), radius: 20)
    }

    // MARK: Spoken activities and optional paper work

    @ViewBuilder
    private func paperButton(_ card: PowerUpCard) -> some View {
        if card.hasPaperActivity {
            Button { showingPaper = true } label: {
                Label("纸上选做", systemImage: "doc.text")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Color.peach.opacity(0.72), in: Capsule())
            }
            .buttonStyle(StoryButtonStyle())
            .fixedSize()
            .popover(isPresented: $showingPaper, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("纸上选做").font(.headline)
                    if let guide = card.paperGuideZh {
                        Text(guide).fixedSize(horizontal: false, vertical: true)
                    }
                    if let url = engine.activeUnit?.assetURL(for: card.paperImage ?? card.referenceImage) {
                        WarmCourseImage(url: url).frame(maxWidth: .infinity, maxHeight: 245)
                    }
                    if engine.printableURL != nil {
                        Button {
                            showingPaper = false
                            engine.openPrintable()
                        } label: {
                            Label("打开打印页", systemImage: "printer.fill")
                        }
                    }
                }
                .frame(width: 258, alignment: .leading)
                .padding(16).foregroundStyle(Color.ink).background(Color.paper)
            }
        }
    }

    private func recordingControls(_ sentence: String, id: String, replying: Bool = false, centered: Bool = false) -> some View {
        CourseWrapLayout(spacing: 8, centered: centered) {
            Button { engine.toggleSpeakingRecording(expectedText: sentence, trackingID: id) } label: {
                HStack(spacing: 6) {
                    Label(engine.recording ? "停止录音" : (replying ? "我来回答" : "跟着读"), systemImage: engine.recording ? "stop.circle.fill" : "mic.fill")
                    if engine.recording { CourseRecordingLevelBar(level: engine.recordingLevel) }
                }
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(engine.recording ? AnyShapeStyle(Color(PlayfulSurfaces.micStart)) : AnyShapeStyle(courseHeroGradient), in: Capsule())
            }.buttonStyle(StoryButtonStyle())
            if engine.recordedAudioData != nil {
                Button { engine.toggleMyRecordingReplay() } label: {
                    Label(engine.playingMyRecording ? "停止回放" : "听我的录音", systemImage: "waveform")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Color.mint.opacity(0.85), in: Capsule())
                }.buttonStyle(StoryButtonStyle())
            }
        }
    }

    @ViewBuilder
    private func spokenText(_ text: String, fontSize: CGFloat) -> some View {
        if let result = engine.speechResult {
            CourseWrapLayout(spacing: 6) {
                ForEach(result.words) { word in
                    Text(word.word)
                        .font(.system(size: fontSize * 0.86, weight: .heavy, design: .rounded))
                        .foregroundStyle(word.matched ? courseAccentGreen : Color.ink)
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(word.matched ? Color.mint.opacity(0.7) : Color.peach, in: RoundedRectangle(cornerRadius: 9))
                }
            }
        } else {
            Text(text).font(.system(size: fontSize, weight: .bold, design: .rounded))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func spokenChoiceCard(unit: PowerUpUnit, card: PowerUpCard, layout: PowerUpStageLayout) -> some View {
        let items = card.items ?? []
        let index = min(max(0, engine.activeSubItemIndex), max(0, items.count - 1))
        let tile = layout.pictureTile
        return HStack(alignment: .center, spacing: 16) {
            if items.indices.contains(index), let images = items[index].optionImages {
                let item = items[index]
                let solved = engine.isActivityItemSolved(item)
                let playing = engine.isPlayingOrSpeaking("item:\(item.id)")
                let order = item.optionOrder
                // Keep the pictures in the same locations between questions. Reveal the sentence after the match.
                Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                    ForEach(0..<2, id: \.self) { row in
                        GridRow {
                            ForEach(0..<2, id: \.self) { col in
                                let slot = row * 2 + col
                                if order.indices.contains(slot), images.indices.contains(order[slot]),
                                   let url = unit.assetURL(for: images[order[slot]]) {
                                    let choice = order[slot]
                                    let matched = solved && choice == item.correctIndex
                                    Button { engine.answerActivityItem(item, choiceIndex: choice) } label: {
                                        WarmCourseImage(url: url, cornerRadius: 12)
                                            .padding(8)
                                            .frame(width: tile, height: tile)
                                            .background(Color.card, in: RoundedRectangle(cornerRadius: 18))
                                            .overlay(RoundedRectangle(cornerRadius: 18)
                                                .strokeBorder(matched ? courseAccentGreen : Color.lilacEdge.opacity(0.5), lineWidth: matched ? 3 : 1))
                                            .overlay(alignment: .topTrailing) {
                                                if matched {
                                                    Image(systemName: "checkmark.circle.fill").font(.title2)
                                                        .foregroundStyle(courseAccentGreen).background(.white, in: Circle()).padding(8)
                                                }
                                            }
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(StoryButtonStyle())
                                    .accessibilityLabel("图 \(slot + 1) · \(item.options[choice])")
                                    .disabled(solved)
                                }
                            }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 18) {
                    subItemStepperBar(count: items.count, activeIndex: index, label: "听选") { i in
                        engine.isActivityItemSolved(items[i])
                    }
                    Text(solved ? "跟着读一读" : item.promptZh)
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                    Button { engine.toggleActiveActivityItemAudio() } label: {
                        Label(playing ? "停止" : (engine.selectedLevel == 0 ? "听句子" : "听词语"), systemImage: playing ? "stop.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .padding(.horizontal, 18).padding(.vertical, 10)
                            .background(Color.sky.opacity(0.85), in: Capsule())
                    }.buttonStyle(StoryButtonStyle())
                    if solved {
                        spokenText(item.promptEn, fontSize: layout.promptSize)
                        recordingControls(item.promptEn, id: item.id)
                    }
                    subItemFooterButtons(count: items.count, activeIndex: index, emphasizeNext: solved)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(layout.inset)
                .toyCard(Color.card, Color.lilacEdge.opacity(0.5), radius: 20)
            }
        }
    }

    private func rolePlayMissionCard(unit: PowerUpUnit, card: PowerUpCard, stageSize: CGSize) -> some View {
        let layout = PowerUpStageLayout(size: stageSize)
        let count = card.oralCount
        let index = min(max(0, engine.activeSubItemIndex), max(0, count - 1))
        let images = card.previewImages ?? []
        let standalone = images.isEmpty && card.wordChoices == nil && count == 1
        return HStack(alignment: .center, spacing: 18) {
            if let words = card.wordChoices {
                CourseWordBoard(engine: engine, words: words, bingo: card.activityMode == "bingo",
                                page: unit.assetURL(for: images.first), region: card.pageRegion(for: images.first), layout: layout)
                    .id(card.id)
            } else if let section = card.missionPage, let image = images.first, let url = unit.assetURL(for: image) {
                let region = card.pageRegion(for: image)
                let picture = CourseImageCache.image(for: url, region: region)?.size ?? .zero
                let height = min(stageSize.height - 52, layout.referenceWidth * picture.height / max(1, picture.width))
                let fullSheet = unit.courseID != "powerup-0" && region != nil
                VStack(spacing: 10) {
                    WarmCourseImage(url: url, cornerRadius: 16, region: region)
                        .frame(width: layout.referenceWidth, height: max(1, height))
                        .shadow(color: Color.lilacEdge.opacity(0.2), radius: 8, y: 4)
                    Button { studyZoom = true } label: {
                        Label(fullSheet ? "放大整页" : "放大", systemImage: "plus.magnifyingglass")
                    }.buttonStyle(.bordered)
                    .sheet(isPresented: $studyZoom) {
                        enlargedPage(url, region: fullSheet ? nil : region, title: card.titleZh, size: stageSize)
                    }
                }
                .id(section.index)
                .frame(width: layout.referenceWidth)
            } else if !images.isEmpty {
                let columns = images.count > 3 ? 2 : images.count
                let rows = (images.count + columns - 1) / columns
                let height = (stageSize.height - 6 - CGFloat(rows - 1) * 8) / CGFloat(rows)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
                    // Repeated cards in counting and matching must stay side by side.
                    ForEach(images.indices, id: \.self) { i in
                        if let url = unit.assetURL(for: images[i]) {
                            WarmCourseImage(url: url, cornerRadius: 16, region: card.pageRegion(for: images[i]))
                                .frame(maxWidth: .infinity, maxHeight: height)
                                .shadow(color: Color.lilacEdge.opacity(0.2), radius: 8, y: 4)
                        }
                    }
                }.frame(width: layout.referenceWidth)
            }

            VStack(alignment: standalone ? .center : .leading, spacing: standalone ? 21 : (layout.compact ? 10 : 18)) {
                Text(card.titleEn).font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.quiet)
                if let file = card.missionAudio {
                    let playing = engine.playingAudioID == file
                    Button { engine.toggleAudio(relativePath: file) } label: {
                        Label(playing ? "停止播放" : (card.replyTurns != nil ? "听整段" : "听原声"), systemImage: playing ? "stop.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Color.peach.opacity(0.8), in: Capsule())
                    }.buttonStyle(StoryButtonStyle()).disabled(engine.recording)
                }
                if let prompt = engine.activeMissionPrompt {
                    let sentence = prompt.text
                    let id = prompt.id
                    let playing = engine.isPlayingOrSpeaking("prompt:\(id)")
                    subItemStepperBar(count: count, activeIndex: index, label: "口语") { i in
                        guard let step = card.oralPrompt(at: i) else { return false }
                        return engine.isSpokenCompleted(step.id)
                    }
                    spokenText(sentence, fontSize: standalone ? (layout.compact ? 30 : 36) : layout.promptSize)
                        .multilineTextAlignment(standalone ? .center : .leading)
                    if prompt.reply != nil {
                        let asking = engine.isPlayingOrSpeaking("question:\(id)")
                        CourseWrapLayout(spacing: 8, centered: standalone) {
                            Button { engine.toggleReplyAudio() } label: {
                                Label(asking ? "停止提问" : "听问题", systemImage: asking ? "stop.fill" : "speaker.wave.2.fill")
                            }
                            Button { engine.toggleReplyAudio(sample: true) } label: {
                                Label(playing ? "停止示范" : "听回答示范", systemImage: playing ? "stop.fill" : "text.bubble")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .disabled(engine.recording)
                    } else {
                        Button { engine.togglePromptEnglish(sentence, id: id) } label: {
                            Label(playing ? "停止" : "听示范", systemImage: playing ? "stop.fill" : "speaker.wave.2.fill")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .padding(.horizontal, 16).padding(.vertical, 10)
                                .background(Color.sky.opacity(0.82), in: Capsule())
                        }.buttonStyle(StoryButtonStyle())
                    }
                    recordingControls(sentence, id: id, replying: prompt.reply != nil, centered: standalone)
                }
                if model.cloudAvailable, card.cloudStarterZh != nil {
                    Button { engine.sendRolePlayToCloudLily() } label: {
                        Label("和莉莉用英文继续演一演", systemImage: "sparkles")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16).padding(.vertical, 8)
                            .background(Color.sage, in: Capsule())
                    }.buttonStyle(StoryButtonStyle())
                }
                if card.missionPage != nil {
                    missionFooter(count: count, index: index)
                } else if count > 1 {
                    subItemFooterButtons(count: count, activeIndex: index,
                                         emphasizeNext: engine.activeMissionPrompt.map { engine.isSpokenCompleted($0.id) } ?? false)
                } else {
                    inlineNextStepButton()
                }
            }
            .frame(maxWidth: .infinity, alignment: standalone ? .center : .leading)
            .padding(standalone ? 32 : layout.inset + 6)
            .toyCard(Color.card, Color.lilacEdge.opacity(0.45), radius: 20)
        }
        .frame(maxWidth: standalone ? layout.textExerciseWidth : .infinity)
    }

    private func missionFooter(count: Int, index: Int) -> some View {
        let lastLine = index + 1 == count
        let nextLabel = lastLine
            ? (engine.nextMissionStepTitle.map { "下一步 · " + $0 } ?? (engine.atUnitEnd ? "完成练习" : "下一步"))
            : "下一句"
        return HStack(spacing: 8) {
            Button {
                if index > 0 { engine.previousSubItem() } else { engine.previousCardOrLesson() }
            } label: {
                Label(index > 0 ? "上一句" : "上一步", systemImage: "chevron.left")
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Color.paper, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.lilacEdge.opacity(0.45)))
            }
            .disabled(index == 0 && engine.activeCardIndex == 0 && engine.activeLessonIndex == 0)
            Button { engine.nextSubItem() } label: {
                HStack(spacing: 5) {
                    Text(nextLabel).lineLimit(1).minimumScaleFactor(0.8)
                    Image(systemName: lastLine && engine.atUnitEnd ? "checkmark" : "chevron.right")
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 13).padding(.vertical, 9)
                .background(courseHeroGradient, in: Capsule())
            }
        }
        .font(.system(size: 14, weight: .bold, design: .rounded))
        .buttonStyle(StoryButtonStyle())
    }

    // MARK: Shared Sub-Item Stepper & Footer Helpers

    @ViewBuilder
    private func subItemStepperBar(count: Int, activeIndex: Int, label: String, isDone: @escaping (Int) -> Bool) -> some View {
        if count > 1 {
            HStack(spacing: 8) {
                Text("\(label) \(activeIndex + 1) / \(count)")
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11).padding(.vertical, 5)
                    .background(courseHeroGradient, in: Capsule())
                subItemNumbers(count: count, activeIndex: activeIndex, isDone: isDone)
            }
        }
    }

    private func subItemNumbers(count: Int, activeIndex: Int, isDone: @escaping (Int) -> Bool) -> some View {
        CourseWrapLayout(spacing: 5, balanced: true) {
            ForEach(0..<count, id: \.self) { idx in
                let active = idx == activeIndex
                let done = isDone(idx)
                Button { engine.selectSubItem(idx) } label: {
                    HStack(spacing: 3) {
                        if done {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .heavy))
                        }
                        Text("\(idx + 1)")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(active ? .white : (done ? courseAccentGreen : Color.ink))
                    .frame(minWidth: 28, minHeight: 28)
                    .padding(.horizontal, 3)
                    .background(active ? AnyShapeStyle(Color.sage) : AnyShapeStyle(done ? Color.mint.opacity(0.7) : Color.paper), in: Capsule())
                    .overlay(Capsule().strokeBorder(active ? Color.clear : Color.lilacEdge.opacity(0.45)))
                }.buttonStyle(StoryButtonStyle())
            }
        }
    }

    @ViewBuilder
    private func subItemFooterButtons(count: Int, activeIndex: Int, emphasizeNext: Bool, noun: String = "题") -> some View {
        HStack(spacing: 10) {
            if count > 1 {
                Button { engine.previousSubItem() } label: {
                    Label(engine.activeCard?.type == "rolePlayMission" ? "上一句" : "上一" + noun, systemImage: "chevron.left")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Color.paper, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.lilacEdge.opacity(0.45)))
                }.buttonStyle(StoryButtonStyle()).disabled(activeIndex == 0).opacity(activeIndex == 0 ? 0.45 : 1)
            }

            retryButton
            Button { engine.nextSubItem() } label: {
                Label(activeIndex + 1 < count ? (engine.activeCard?.type == "rolePlayMission" ? "下一句" : "下一" + noun) : "进入下一步", systemImage: "chevron.right")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(emphasizeNext ? .white : Color.ink)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(emphasizeNext ? AnyShapeStyle(courseHeroGradient) : AnyShapeStyle(Color.paper), in: Capsule())
                    .overlay(Capsule().strokeBorder(emphasizeNext ? Color.clear : Color.lilacEdge.opacity(0.45)))
            }.buttonStyle(StoryButtonStyle())
        }
        .padding(.top, 2)
    }
}

// MARK: - Helper Option Chips for Colour / Tick-Cross / Number / Avatar Activities

private struct FlowOptionsRow: View {
    let order: [Int]
    let item: PowerUpActivityItem
    let unit: PowerUpUnit
    let mode: String
    let counting: Bool
    let compact: Bool
    let solved: Bool
    let onTap: (Int) -> Void

    var body: some View {
        let options = item.options
        let optionImages = item.optionImages
        let hasLongLabels = options.contains { $0.count > 8 }
        let minTileWidth: CGFloat = {
            if optionImages != nil { return hasLongLabels ? 146 : 124 }
            if hasLongLabels { return options.allSatisfy { $0.allSatisfy(\.isASCII) } ? 120 : 155 }
            if mode == "tickOrCross" { return 110 }
            if (mode == "chooseNumber" || mode == "pictureMatch" || mode == "listenAndFind"),
               options.allSatisfy({ $0.count <= 2 }) { return 68 }
            return 104
        }()
        let columns = counting ? Array(repeating: GridItem(.flexible(), spacing: 8), count: options.count)
                               : [GridItem(.adaptive(minimum: minTileWidth), spacing: 8)]
        return LazyVGrid(columns: columns, alignment: .leading, spacing: compact ? 6 : 8) {
            ForEach(order, id: \.self) { idx in
                let label = options[idx]
                let isRight = solved && idx == item.correctIndex
                Button { onTap(idx) } label: {
                    HStack(spacing: 8) {
                        if mode == "colourPick", let swatch = crayonColor(for: label) {
                            Circle()
                                .fill(swatch)
                                .frame(width: 20, height: 20)
                                .overlay(Circle().strokeBorder(.black.opacity(0.2), lineWidth: 1))
                        }
                        if let imgs = optionImages, imgs.indices.contains(idx), !imgs[idx].isEmpty,
                           let url = unit.assetURL(for: imgs[idx]) {
                            WarmCourseImage(url: url, cornerRadius: 8)
                                .frame(width: compact ? 34 : 38, height: compact ? 34 : 38)
                        }
                        Text(label)
                            .font(.system(size: (!hasLongLabels && (counting || mode == "tickOrCross" || mode == "chooseNumber")) ? 20 : 14, weight: .bold, design: .rounded))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(isRight ? .white : Color.ink)
                    .padding(.horizontal, compact ? 8 : 12)
                    .padding(.vertical, compact ? 6 : 9)
                    .background(isRight ? courseAccentGreen : Color.card, in: Capsule())
                    .overlay(Capsule().strokeBorder(isRight ? Color.clear : Color.lilacEdge.opacity(0.55), lineWidth: 1.2))
                }.buttonStyle(StoryButtonStyle()).disabled(solved && !(counting && isRight))
            }
        }
    }

    private func crayonColor(for name: String) -> Color? {
        switch name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "red": return Color(red: 0.88, green: 0.25, blue: 0.24)
        case "blue": return Color(red: 0.22, green: 0.50, blue: 0.86)
        case "green": return Color(red: 0.25, green: 0.68, blue: 0.36)
        case "yellow": return Color(red: 0.96, green: 0.80, blue: 0.18)
        case "orange": return Color(red: 0.95, green: 0.52, blue: 0.18)
        case "purple": return Color(red: 0.58, green: 0.35, blue: 0.78)
        case "brown": return Color(red: 0.52, green: 0.32, blue: 0.17)
        case "black": return Color(red: 0.16, green: 0.16, blue: 0.18)
        case "white": return Color(red: 0.98, green: 0.98, blue: 0.98)
        case "pink": return Color(red: 0.94, green: 0.48, blue: 0.66)
        case "grey", "gray": return Color(red: 0.58, green: 0.60, blue: 0.64)
        default: return nil
        }
    }
}
