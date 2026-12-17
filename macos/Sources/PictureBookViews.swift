import SwiftUI
import AppKit

// Playful, offline-first picture book shelf, per-page read-aloud stage, and
// 3-part mastery drill views (Read Aloud + Word Spelling + Sentence Building) — spec 013.

typealias PictureBookShelfSheet = PictureBookShelfView

private struct BookStars: View {
    let score: Int
    var total: Int = BookPractice.maxStars
    var size: CGFloat = 14
    var showFraction = true

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<total, id: \.self) { i in
                Image(systemName: i < score ? "star.fill" : "star")
                    .foregroundStyle(i < score ? Color.starGold : Color.quiet.opacity(0.45))
            }
            if showFraction {
                Text("\(score)/\(total)").monospacedDigit().foregroundStyle(Color.ink).padding(.leading, 4)
            }
        }
        .font(.system(size: size, weight: .bold, design: .rounded))
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(total)颗星，得到\(score)颗")
    }
}

/// Renders book illustrations with a non-destructive warm-paper glaze so pure-white
/// PDF scans blend gently into Lily's plush-cream storybook surface (UI-023).
private struct SoftBookImage: View {
    let image: NSImage
    var cornerRadius: CGFloat = 14

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .overlay {
                Rectangle()
                    .fill(Color.bookPaperTint)
                    .blendMode(.multiply)
                    .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }
}

/// Gentle live voice-level bars while recording so pre-literate children see their
/// voice being heard (PBK-034).
private struct RecordingLevelBar: View {
    var level: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let clamped = reduceMotion ? 0.35 : max(0.12, min(1.0, level))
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

struct PictureBookShelfView: View {
    @ObservedObject var reader: PictureBookReader
    var onBackToChat: (() -> Void)? = nil
    private var reviewing: Bool { reader.shelfScope == .review }

    var body: some View {
        let section = reader.shelfSection
        let reviews = reader.dueReviews
        return VStack(spacing: 0) {
            shelfHeader(section, reviews: reviews)
            Divider().overlay(Color.lilacEdge.opacity(0.2))
            if reader.summaries.isEmpty {
                emptyShelf
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if !reader.notice.isEmpty { Text(reader.notice).foregroundStyle(Color.peachEdge) }
                        if reviewing {
                            reviewList(reviews)
                        } else {
                            if reader.isSearchingShelf {
                                Text("Level \(reader.selectedLevel)  ·  找到 \(section.books.count) 本")
                                    .font(.system(size: 16, weight: .bold, design: .rounded))
                            } else {
                                unitPicker(section)
                            }
                            if let book = section.featured { continueCard(book) }
                            if section.featured == nil && section.books.isEmpty {
                                Text(reader.isSearchingShelf ? "没找到这本书，换个书名或课号试试。" : "这里还没有符合条件的书，换个筛选试试。")
                                    .foregroundStyle(Color.quiet)
                            }
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 158, maximum: 196), spacing: 14)], spacing: 16) {
                                ForEach(section.books) { book in bookCard(book) }
                            }
                        }
                    }
                    .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 20)
                }
                .id(reader.shelfScope)
                .id(reader.selectedLevel)
                .id(reader.shelfReadFilter)
                .id(reader.shelfSearch)
            }
        }
        .foregroundStyle(Color.ink)
        .background(StorySkyBackdrop())
        .onAppear { reader.reloadLibrary() }
    }

    private func shelfHeader(_ section: BookShelfSection, reviews: [BookReview]) -> some View {
        let read = reader.levelBooks.filter { (reader.progressByID[$0.id]?.completedCount ?? 0) > 0 }.count
        let due = reviews.reduce(0) { $0 + $1.count }
        return VStack(spacing: 12) {
            HStack(spacing: 14) {
                if let onBackToChat {
                    Button(action: onBackToChat) {
                        Label("返回对话", systemImage: "chevron.left")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .fixedSize()
                            .foregroundStyle(Color.sage)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(Color.lilac.opacity(0.75), in: Capsule())
                    }
                    .buttonStyle(StoryButtonStyle())
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("绘本小书架").font(.system(size: 21, weight: .bold, design: .rounded))
                    Text("\(section.units.count) 个单元  ·  已读 \(read) / \(reader.levelBooks.count) 本")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.quiet)
                }.fixedSize()
                Spacer(minLength: 0)
                if !reviewing { shelfSearch }
                if !reader.summaries.isEmpty {
                    Button {
                        reader.shelfSearch = ""
                        reader.shelfReadFilter = .all
                        reader.shelfScope = reviewing ? .recommended : .review
                    } label: {
                        Label(reviewing ? "回到书架" : (due > 0 ? "复习 \(due) 题" : "复习"),
                              systemImage: reviewing ? "books.vertical.fill" : "arrow.clockwise.circle.fill")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .fixedSize()
                            .foregroundStyle(Color.ink)
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .background(Color.lemon, in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.lemonEdge.opacity(0.55)))
                    }.buttonStyle(StoryButtonStyle())
                }
            }
            if !reader.summaries.isEmpty {
                HStack(spacing: 10) {
                    ForEach(reader.levels, id: \.self) { level in
                        levelTab(level)
                    }
                }
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 13)
        .background(Color(PlayfulSurfaces.header).opacity(0.92))
    }

    private var shelfSearch: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.quiet)
            TextField("搜书名或课号，如 \(reader.selectedLevel)01", text: $reader.shelfSearch)
                .textFieldStyle(.plain)
                .font(.system(size: 14, design: .rounded))
            if !reader.shelfSearch.isEmpty {
                Button { reader.shelfSearch = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.quiet)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空搜索")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .frame(maxWidth: 330)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.lilacEdge.opacity(0.45)))
    }

    private func levelStyle(_ level: String) -> (icon: String, skill: String, color: Color, fill: Color) {
        switch level {
        case "A": return ("leaf.fill", "看图说短句", Color(PlayfulSurfaces.levelA), .mint)
        case "B": return ("paperplane.fill", "描述人和事", Color(PlayfulSurfaces.levelB), .sky)
        case "C": return ("sun.max.fill", "读懂一小段", Color(PlayfulSurfaces.levelC), .peach)
        case "D": return ("moon.stars.fill", "讲清小故事", .sage, .lilac)
        default: return ("book.fill", "自由阅读", .sage, .lilac)
        }
    }

    private func levelTab(_ level: String) -> some View {
        let selected = reader.selectedLevel == level
        let style = levelStyle(level)
        return Button { reader.selectLevel(level) } label: {
            HStack(spacing: 9) {
                Image(systemName: style.icon)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(style.color)
                    .frame(width: 34, height: 34)
                    .background(style.fill, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("Level \(level)")
                        .font(.system(size: 18, weight: .heavy, design: .rounded))
                        .foregroundStyle(selected ? Color.white : style.color)
                    Text(style.skill)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(selected ? Color.white : Color.quiet)
                }.lineLimit(1)
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? style.color : Color.card, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(style.color.opacity(selected ? 1 : 0.30)))
        }
        .buttonStyle(StoryButtonStyle())
        .accessibilityLabel("Level \(level)，\(style.skill)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help("Level \(level) · \(reader.summaries.filter { $0.level == level }.count) 本")
    }

    private func unitPicker(_ section: BookShelfSection) -> some View {
        HStack(spacing: 12) {
            Menu {
                ForEach(section.units, id: \.self) { unit in
                    Button(unitTitle(unit)) { reader.shelfScope = .unit(unit) }
                }
                Divider()
                Button("本级全部绘本") { reader.shelfScope = .wholeLevel }
            } label: {
                Label(section.activeUnit.map(unitTitle) ?? "本级全部绘本", systemImage: "map.fill")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.sage)
            }
            .menuStyle(.borderlessButton).fixedSize()
            ProgressView(value: Double(section.completed), total: Double(max(section.count, 1)))
                .tint(Color.mintEdge).frame(maxWidth: 110)
            Text("\(section.completed) / \(section.count) 本")
                .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.quiet).fixedSize()
            Spacer(minLength: 0)
            Menu {
                Picker("阅读进度", selection: $reader.shelfReadFilter) {
                    ForEach(BookReadFilter.allCases, id: \.self) { filter in
                        Text(filter.rawValue).tag(filter)
                    }
                }.pickerStyle(.inline)
            } label: {
                Label(reader.shelfReadFilter == .all ? "筛选" : reader.shelfReadFilter.rawValue, systemImage: "line.3.horizontal.decrease.circle")
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.quiet)
            }.menuStyle(.borderlessButton).fixedSize()
            if let unit = section.activeUnit, let index = section.units.firstIndex(of: unit) {
                ForEach([-1, 1], id: \.self) { offset in
                    Button { reader.shelfScope = .unit(section.units[index + offset]) } label: {
                        Image(systemName: offset < 0 ? "chevron.left" : "chevron.right")
                            .font(.system(size: 13, weight: .bold))
                            .frame(width: 32, height: 32).background(Color.card, in: Circle())
                    }
                    .buttonStyle(StoryButtonStyle())
                    .disabled(!section.units.indices.contains(index + offset))
                    .accessibilityLabel(offset < 0 ? "上一单元" : "下一单元")
                }
            }
        }
    }

    private func unitTitle(_ unit: String) -> String {
        guard let split = unit.range(of: " · "), let number = Int(unit[..<split.lowerBound]) else { return unit }
        return "第 \(number) 单元 · \(unit[split.upperBound...])"
    }

    private func reviewList(_ reviews: [BookReview]) -> some View {
        return VStack(alignment: .leading, spacing: 14) {
            Text(reviews.isEmpty ? "今天没有要复习的题啦" : "今天再试试")
                .font(.system(size: 21, weight: .bold, design: .rounded))
            Text("先练答错、跳过或看过提示的题。自己做对了，就隔几天再来试试。")
                .font(.system(size: 14, weight: .medium)).foregroundStyle(Color.quiet)
            ForEach(reviews) { task in
                Button { reader.startReview(task.book) } label: {
                    HStack(spacing: 16) {
                        bookCoverThumb(task.book, width: 58, height: 68)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(task.book.title).font(.system(size: 18, weight: .bold, design: .rounded))
                            Text(task.weak ? "再试一次 · 共 \(task.count) 题" : "隔几天再练 · 共 \(task.count) 题")
                                .font(.system(size: 13)).foregroundStyle(Color.quiet)
                        }
                        Spacer()
                        Label("复习 \(min(task.count, 3)) 题", systemImage: "arrow.right.circle.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Color.sage)
                    }
                    .padding(14).toyCard(.card, .mintEdge.opacity(0.6), radius: 20)
                }.buttonStyle(StoryButtonStyle())
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func continueCard(_ book: PictureBookSummary) -> some View {
        let prog = reader.progressByID[book.id]
        let resume = prog?.practice?.resumeKey != nil
        let started = prog != nil && (prog?.completedCount == 0 || (prog?.lastPageIndex ?? 0) < book.pageCount - 1)
        let action = resume ? "接着练" : (started ? "继续读" : (prog == nil ? "开始读" : "再读一遍"))
        return HStack(spacing: 14) {
            Button { reader.openBook(book) } label: {
                HStack(spacing: 14) {
                    bookCoverThumb(book, width: 74, height: 80)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            Text(book.bookCode).font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(levelStyle(book.level).color)
                            Text(book.titleZh).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.quiet)
                        }.lineLimit(1)
                        Text(book.title).font(.system(size: 22, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.75)
                        Text(book.learningPath.goal)
                            .font(.system(size: 15, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.ink)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help("打开原书")
            if resume {
                Button("读原书") { reader.openBook(book) }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.sage)
                    .buttonStyle(.plain)
            }
            Button { reader.continueLesson(book) } label: {
                VStack(spacing: 6) {
                    Label(action, systemImage: resume ? "pencil" : "book.pages.fill")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(.white).padding(.horizontal, 18).padding(.vertical, 11)
                        .background(lilyGradient, in: Capsule())
                    if let plan = prog?.practice, plan.scoredCount > 0 {
                        HStack(spacing: 5) {
                            BookStars(score: plan.stars, size: 12, showFraction: false)
                            if !plan.finished {
                                Text("\(plan.completed)/\(plan.total)")
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(Color.quiet)
                            }
                        }
                    } else if let reads = prog?.completedCount, reads > 0 {
                        Text("已读 \(reads) 次")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.mintEdge)
                    }
                }
            }.buttonStyle(StoryButtonStyle()).hoverLift()
        }
        .padding(13)
        .toyCard(.card, .peachEdge.opacity(0.45), radius: 20)
    }

    private func bookCard(_ book: PictureBookSummary) -> some View {
        let prog = reader.progress(for: book.id)
        let accent = levelStyle(book.level).color
        let plan = prog.practice
        let starScore = plan?.stars ?? 0
        return Button {
            reader.openBook(book)
        } label: {
            VStack(alignment: .leading, spacing: 9) {
                ZStack(alignment: .topLeading) {
                    bookCoverThumb(book, width: nil, height: 152)
                    Text(book.bookCode)
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(accent, in: Capsule())
                        .padding(7)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(book.title)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.ink)
                        .lineLimit(1).minimumScaleFactor(0.80)
                    HStack(spacing: 6) {
                        Text(book.titleZh)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.quiet)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 6) {
                        if let plan, plan.scoredCount > 0 {
                            BookStars(score: starScore, size: 11, showFraction: false)
                            if !plan.finished {
                                Text("\(plan.completed)/\(plan.total)")
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(Color.quiet)
                            }
                        } else if prog.completedCount > 0 {
                            Label("已读 \(prog.completedCount) 次", systemImage: "checkmark.circle.fill")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(Color.mintEdge)
                        } else {
                            Text("新绘本")
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundStyle(Color.quiet.opacity(0.8))
                        }
                    }
                    .frame(height: 15, alignment: .leading)
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .toyCard(.card, accent.opacity(0.28), radius: 18)
        }
        .buttonStyle(StoryButtonStyle()).hoverLift()
        .help(book.learningPath.goal)
        .accessibilityLabel("Level \(book.level)，第\(book.order)课，\(book.title)，\(book.titleZh)" + (starScore > 0 ? "，获得\(starScore)颗星" : ""))
    }

    private func bookCoverThumb(_ book: PictureBookSummary, width: CGFloat?, height: CGFloat) -> some View {
        Group {
            if let url = book.coverURL, let img = CachedImages.image(at: url) {
                SoftBookImage(image: img, cornerRadius: 12)
            } else {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.lilac.opacity(0.5))
                    .overlay { Image(systemName: "book.closed.fill").font(.system(size: 28)).foregroundStyle(Color.sage) }
            }
        }
        .frame(width: width, height: height)
        .frame(maxWidth: width == nil ? .infinity : width)
        .background(Color.paper.opacity(0.9), in: RoundedRectangle(cornerRadius: 12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var emptyShelf: some View {
        VStack(spacing: 14) {
            Spacer()
            StoryBooks()
            Text("小书架还是空的")
                .font(.system(size: 20, weight: .bold, design: .rounded))
            Text("把本地绘本资料导入到应用支持目录的 books 文件夹后，不用联网也能和莉莉一起读绘本。")
                .font(.system(size: 14, design: .rounded))
                .foregroundStyle(Color.quiet)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Interactive Picture Book Reader Stage
struct PictureBookStageView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var reader: PictureBookReader
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var chatDraft = ""
    @FocusState private var spellingFocused: Bool

    var body: some View {
        if let book = reader.activeBook {
            VStack(spacing: 0) {
                ViewThatFits(in: .horizontal) {
                    readerHeader(book)
                    readerHeader(book, compact: true).labelStyle(.titleOnly)
                }
                Divider().overlay(Color.lilacEdge.opacity(0.18))
                HStack(spacing: 0) {
                    mainBookCanvas(book)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Divider().overlay(Color.lilacEdge.opacity(0.18))
                    companionSidebar(book)
                        .frame(width: 246)
                        .frame(maxHeight: .infinity)
                }
            }
            .background(StorySkyBackdrop())
            .onExitCommand {
                // Only return to the shelf from idle reading so an accidental Esc while
                // typing letters or recording never throws away a child's drill session.
                guard reader.stage == .reading,
                      !reader.isPreparingFollowRead,
                      !reader.isRecordingFollowRead,
                      !reader.isCheckingReadAloud else { return }
                reader.returnToShelf()
            }
        }
    }

    private func readerHeader(_ book: PictureBook, compact: Bool = false) -> some View {
        let inReading = reader.stage == .reading
        return HStack(spacing: compact ? 5 : 8) {
            Button { reader.returnToShelf() } label: {
                Label("小书架", systemImage: "chevron.left")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(Color.sage)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Color.lilac.opacity(0.85), in: Capsule())
            }
            .buttonStyle(StoryButtonStyle())

            Button { reader.exitBookSpace() } label: {
                Label("回对话", systemImage: "bubble.left.fill")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(Color.ink)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Color.card, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.lilacEdge.opacity(0.55)))
            }
            .buttonStyle(StoryButtonStyle())
            .help("返回和莉莉对话")
            .accessibilityLabel("返回对话")

            VStack(alignment: .leading, spacing: 1) {
                Text(book.title)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text("Level \(book.level) · 第 \(book.order) 课")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .lineLimit(1)
                    .foregroundStyle(Color.quiet)
            }
            .frame(minWidth: 90, alignment: .leading)
            .help(book.title)
            .padding(.leading, 2)

            Spacer(minLength: 4)

            // Only show reading page dots during reading so a child cannot tap out of a drill by mistake.
            if inReading {
                HStack(spacing: compact ? 3 : 4) {
                    ForEach(book.pages) { page in
                        let active = reader.currentPageIndex == page.index
                        let passed = reader.isPageReadPassed(page.index)
                        Button { reader.goToPage(page.index) } label: {
                            Capsule()
                                .fill(active ? Color.sage : (passed ? Color.mintEdge : Color.lilacEdge.opacity(0.55)))
                                .frame(width: active ? 20 : 8, height: 8)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("第 \(page.index + 1) 页\(passed ? "，已跟读过关" : "")")
                    }
                }
                Spacer(minLength: 4)
            }

            if book.audioAligned && book.audioURL != nil && reader.stage != .finished {
                Button { reader.slowOriginalAudio.toggle() } label: {
                    Label(reader.slowOriginalAudio ? "0.8× 慢速" : "原速", systemImage: "tortoise.fill")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(reader.slowOriginalAudio ? .white : Color.skyDeep)
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .background(reader.slowOriginalAudio ? Color.skyDeep : Color.sky.opacity(0.8), in: Capsule())
                }
                .buttonStyle(StoryButtonStyle())
                .disabled(model.inCall)
                .help("放慢英文原声语速，听得更清楚")
            }

            if inReading {
                Button { reader.toggleContinuousPlay() } label: {
                    Label(reader.continuousPlay ? "连播中" : "连播", systemImage: reader.continuousPlay ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(reader.continuousPlay ? .white : Color.skyDeep)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(reader.continuousPlay ? Color.skyDeep : Color.sky.opacity(0.8), in: Capsule())
                }
                .buttonStyle(StoryButtonStyle())
                .disabled(!reader.canPlayCurrentOriginal || model.inCall)
                .help("连续自动朗读每一页英文原声")
            }

            Button {
                reader.autoLilyGuide.toggle()
            } label: {
                Label(reader.autoLilyGuide ? "伴读开" : "静默看书", systemImage: reader.autoLilyGuide ? "sparkles" : "speaker.slash")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(reader.autoLilyGuide ? .white : Color.quiet)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(reader.autoLilyGuide ? Color.sage : Color.card, in: Capsule())
                    .overlay(Capsule().strokeBorder(reader.autoLilyGuide ? Color.clear : Color.lilacEdge.opacity(0.5)))
            }
            .buttonStyle(StoryButtonStyle())
            .help("听完原声，和莉莉一起看图找词")

            if !reader.exercises.isEmpty {
                let inDrill = reader.stage != .reading && reader.stage != .finished
                Button {
                    if inDrill { reader.goToPage(reader.currentPageIndex) }
                    else { reader.startDrills() }
                } label: {
                    Label(inDrill ? "回到绘本" : (reader.practice.resumeKey == nil ? "读写拼闯关" : "接着练"), systemImage: inDrill ? "book.fill" : "star.circle.fill")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(inDrill ? .white : Color.ink)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(inDrill ? AnyShapeStyle(lilyGradient) : AnyShapeStyle(Color.lemon), in: Capsule())
                        .overlay(Capsule().strokeBorder(inDrill ? Color.clear : Color.lemonEdge.opacity(0.55)))
                }
                .buttonStyle(StoryButtonStyle())
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Color(PlayfulSurfaces.header).opacity(0.92))
    }

    @ViewBuilder
    private func mainBookCanvas(_ book: PictureBook) -> some View {
        switch reader.stage {
        case .reading:
            if let page = reader.currentPage {
                readingCanvas(book: book, page: page)
            }
        case .listen(let index):
            listeningCanvas(book, index: index)
        case .drill(let track, let idx):
            GeometryReader { pane in
                let layout = PictureBookDrillLayout(available: pane.size)
                ScrollView {
                    drillContainer(book: book, track: track, index: idx, layout: layout)
                        .frame(width: layout.width)
                        .frame(maxWidth: .infinity)
                }.id(reader.currentExercise?.key)
            }
        case .finished:
            ScrollView { finishedCanvas(book: book).frame(maxWidth: .infinity) }
        }
    }

    private func listeningCanvas(_ book: PictureBook, index: Int) -> some View {
        VStack(spacing: 20) {
            HStack {
                Label("听句找图", systemImage: "ear.fill")
                Spacer()
                Text("\(index + 1) / \(reader.listeningPages.count)")
            }.font(.system(size: 16, weight: .bold)).foregroundStyle(Color.sage)
            Text(reader.listeningCorrect ? reader.sourcePage?.text ?? "" : "你听到的是哪一张？")
                .font(.system(size: (reader.sourcePage?.text.count ?? 0) > 65 ? 19 : 23, weight: .bold, design: .rounded))
                .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                ForEach(Array(reader.listeningChoices.enumerated()), id: \.element.index) { i, page in
                    let selected = page.index == reader.listeningSelection
                    let correct = reader.listeningCorrect
                    Button { reader.choosePicture(page.index) } label: {
                        VStack(spacing: 12) {
                            if let img = illustration(book, image: page.image) {
                                SoftBookImage(image: img, cornerRadius: 10)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                            Image(systemName: selected ? (correct ? "checkmark.circle.fill" : "arrow.clockwise.circle.fill") : "\(i + 1).circle")
                                .font(.system(size: 24, weight: .bold))
                                .foregroundStyle(selected ? (correct ? Color.mintEdge : Color.peachEdge) : Color.sage)
                        }
                        .padding(9).frame(maxWidth: .infinity)
                        .toyCard(.card, selected ? (correct ? .mintEdge : .peachEdge) : .lilacEdge.opacity(0.6), radius: 18)
                    }
                    .buttonStyle(StoryButtonStyle())
                    .accessibilityLabel("第 \(i + 1) 张图")
                }
            }.frame(maxHeight: 240)
            HStack(spacing: 14) {
                bookActionButton(title: "再听一遍", icon: "speaker.wave.2.fill", fill: lilyGradient, disabled: !reader.canPlayCurrentOriginal) {
                    reader.playCurrentOriginalAudio()
                }
                bookActionButton(title: index + 1 == reader.listeningPages.count ? "回到绘本" : (reader.listeningCorrect ? "下一句" : "跳过"),
                                 icon: "arrow.right.circle.fill",
                                 fill: LinearGradient(colors: [Color.mintEdge, Color.sage], startPoint: .leading, endPoint: .trailing),
                                 disabled: false) { reader.nextPage() }
            }
        }
        .frame(maxWidth: 600)
        .padding(18)
    }

    // MARK: - Reading Page Canvas (Pure English + Per-Page Read-Aloud Prompt + Word Feedback)
    private func readingCanvas(book: PictureBook, page: PictureBookPage) -> some View {
        let passed = reader.latestReadResult?.passed ?? reader.isPageReadPassed(page.index)
        return VStack(spacing: 12) {
            if !reader.notice.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill").foregroundStyle(Color.peachEdge)
                    Text(reader.notice).font(.system(size: 13, weight: .medium, design: .rounded))
                    Spacer()
                    Button { reader.notice = "" } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Color.peach.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 22)
            }

            HStack(spacing: 14) {
                pageTurnButton(symbol: "chevron.left", enabled: reader.currentPageIndex > 0, label: "上一页") {
                    reader.previousPage()
                }

                VStack(spacing: 10) {
                    // Crisp pure-English picture book page image with gentle warm-paper glaze
                    Group {
                        if let url = book.imageURL(for: page.image), let img = CachedImages.image(at: url) {
                            SoftBookImage(image: img, cornerRadius: 14)
                        } else {
                            RoundedRectangle(cornerRadius: 14)
                                .fill(Color.lilac.opacity(0.35))
                                .overlay { Image(systemName: "photo").font(.system(size: 36)).foregroundStyle(Color.sage) }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { reader.playCurrentOriginalAudio(chainFollowReadPrompt: false) }

                    if let target = reader.studyTarget, !reader.hasFollowReadAudio {
                        studyWords(page.text, target: target)
                    } else {
                        Button { reader.playCurrentOriginalAudio() } label: {
                            wordFeedbackSentenceBar(text: page.text, result: reader.latestReadResult, isCover: page.role == "cover", isPlaying: reader.isPlayingOriginal, passed: passed)
                        }
                        .buttonStyle(StoryButtonStyle())
                        .help("点一下重听这页英文原声")
                    }

                    if reader.hasFollowReadAudio {
                        recordingFeedback
                    } else {
                        followReadBanner(page: page, passed: passed)
                    }
                }
                .padding(14)
                .frame(maxWidth: 536, maxHeight: .infinity)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 24))
                .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(passed ? Color.mintEdge.opacity(0.8) : Color.lilacEdge.opacity(0.55), lineWidth: passed ? 2 : 1.5))
                .shadow(color: Color.ink.opacity(0.11), radius: 14, x: 0, y: 6)
                .overlay {
                    if !reduceMotion, reader.latestReadResult?.passed == true, let start = reader.celebrationStart {
                        CelebrationBurst(start: start)
                    }
                }

                pageTurnButton(
                    symbol: reader.currentPageIndex + 1 < book.pages.count ? "chevron.right" : "star.fill",
                    enabled: true,
                    label: reader.currentPageIndex + 1 < book.pages.count ? "下一页" : "读写拼闯关"
                ) {
                    reader.nextPage()
                }
            }
            .padding(.horizontal, 16)
            .frame(maxHeight: .infinity)

            // Clear visual hierarchy: 1 warm primary action + 3 calm pastel secondary pills
            HStack(spacing: 10) {
                if reader.isPlayingOriginal {
                    bookActionButton(
                        title: "停原声",
                        icon: "stop.fill",
                        fill: LinearGradient(colors: [Color.skyDeep, Color.skyDeep], startPoint: .top, endPoint: .bottom),
                        disabled: false
                    ) { reader.stopAllMedia() }
                } else {
                    bookSoftActionButton(
                        title: "听原声",
                        icon: "speaker.wave.2.fill",
                        fill: Color.sky,
                        edge: Color.skyEdge,
                        textColor: Color.skyDeep,
                        disabled: !reader.canPlayCurrentOriginal
                    ) { reader.playCurrentOriginalAudio(chainFollowReadPrompt: false) }
                }

                bookActionButton(
                    title: microphoneTitle,
                    icon: reader.isRecordingFollowRead ? "stop.circle.fill" : "mic.fill",
                    fill: micPrimaryGradient,
                    disabled: reader.isPreparingFollowRead || reader.isCheckingReadAloud || model.inCall,
                    highlighted: reader.isRecordingFollowRead
                ) {
                    reader.toggleFollowRead()
                }

                bookSoftActionButton(
                    title: "莉莉提醒",
                    icon: "sparkles",
                    fill: Color.lilac,
                    edge: Color.lilacEdge,
                    textColor: Color.sage,
                    disabled: model.inCall
                ) {
                    reader.speakCurrentLilyGuide()
                }

                let isLast = reader.currentPageIndex + 1 >= book.pages.count
                if passed || isLast {
                    bookActionButton(
                        title: isLast ? "去闯关" : "下一页",
                        icon: isLast ? "star.fill" : "arrow.right.circle.fill",
                        fill: lilyGradient,
                        disabled: false
                    ) { reader.nextPage() }
                } else {
                    bookSoftActionButton(
                        title: "下一页",
                        icon: "arrow.right.circle.fill",
                        fill: Color.mint,
                        edge: Color.mintEdge,
                        textColor: Color.mintEdge,
                        disabled: false
                    ) { reader.nextPage() }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 16)
        }
        .padding(.top, 12)
    }

    private var microphoneTitle: String {
        if reader.isPreparingFollowRead { return "准备中…" }
        if reader.isRecordingFollowRead { return "读完啦" }
        if reader.isCheckingReadAloud { return "检查中…" }
        if reader.currentReadDrill != nil && reader.answered { return "读完了" }
        if reader.hasFollowReadAudio { return "再读一次" }
        return reader.currentReadDrill == nil ? "跟着读" : "开始读"
    }

    private var recordingFeedback: some View {
        let playing = reader.isReplayingFollowRead
        let heard = reader.latestReadResult?.heard.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return HStack(spacing: 10) {
            Button { reader.toggleFollowReadReplay() } label: {
                Label(playing ? "停止回放" : "听我的录音", systemImage: playing ? "stop.circle.fill" : "play.circle.fill")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 122, height: 38)
                    .background(playing ? Color.peachEdge : Color.sage, in: Capsule())
            }
            .buttonStyle(StoryButtonStyle())
            .disabled(model.inCall)
            .help("回听这一次的跟读")

            if reader.isCheckingReadAloud {
                BouncingDots(color: .sage, size: 5)
                Text("正在核对单词…")
            } else if heard.isEmpty {
                Text(reader.latestReadResult == nil ? "这次没法核对单词" : "没听清，可以再读一次")
            } else {
                Text("刚才听到「\(heard)」")
                    .lineLimit(3)
                    .help(heard)
            }
        }
        .font(.system(size: 14, weight: .medium, design: .rounded))
        .foregroundStyle(Color.ink)
    }

    private func studyWords(_ text: String, target: PictureBookWordSpellDrill) -> some View {
        let words = ReadAloudEvaluator.displayTokens(in: text)
        let long = words.count > 9
        return LessonTileLayout(spacing: long ? 4 : 7, centered: true) {
            ForEach(Array(words.enumerated()), id: \.offset) { idx, word in
                let picked = reader.studySelectionIndex != nil ? reader.studySelectionIndex == idx : reader.studySelection == word
                let color = picked ? (reader.studyWordFound ? Color.mint : Color.peach) : Color.sky
                Button { reader.chooseStudyWord(word, at: idx) } label: {
                    Text(word)
                        .font(.system(size: long ? 17 : 23, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.ink)
                        .padding(.horizontal, long ? 5 : 10).padding(.vertical, long ? 4 : 7)
                        .background(color.opacity(picked ? 1 : 0.72), in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(picked ? (reader.studyWordFound ? Color.mintEdge : Color.peachEdge) : Color.skyEdge.opacity(0.55)))
                }
                .buttonStyle(StoryButtonStyle())
                .accessibilityHint("找找表示\(target.hintZh)的词")
            }
        }
    }

    @ViewBuilder
    private func followReadBanner(page: PictureBookPage, passed: Bool) -> some View {
        if reader.isPreparingFollowRead {
            Label("等一下，麦克风正在准备", systemImage: "hourglass")
                .font(.system(size: 13, weight: .bold)).foregroundStyle(Color.sage)
        } else if reader.isRecordingFollowRead {
            HStack(spacing: 10) {
                RecordingLevelBar(level: reader.recordingLevel)
                Text("正在听你大声读… 停一下会自动结束，也可点「读完啦」").font(.system(size: 13, weight: .bold, design: .rounded))
            }
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(Color.peach.opacity(0.8), in: Capsule())
        } else if let target = reader.studyTarget, reader.latestReadResult == nil {
            Label(reader.studyWordFound ? "找到了！\(target.word) · \(target.hintZh)" :
                    (target.hintZh == "拼出空格里的词" ? "点一点 \(target.word)" : "找一找，哪个词是「\(target.hintZh)」？"),
                  systemImage: reader.studyWordFound ? "checkmark.circle.fill" : "hand.tap.fill")
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(Color.ink)
                .padding(.horizontal, 14).padding(.vertical, 6)
                .background(reader.studyWordFound ? Color.mint : Color.lemon, in: Capsule())
        } else if passed {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(Color.mintEdge)
                Text("太棒啦！这一页已经跟读过关！").font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(Color.mintEdge)
            }
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(Color.mint.opacity(0.8), in: Capsule())
        } else if reader.waitingForFollowRead {
            HStack(spacing: 7) {
                Image(systemName: "mic.fill").foregroundStyle(Color.peachEdge)
                Text(page.role == "cover" ? "听一听书名，猜猜书里有什么？" : "听听原声，看看图里发生了什么")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.ink)
            }
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(Color.lemon.opacity(0.75), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.lemonEdge.opacity(0.6)))
        }
    }

    private func wordFeedbackSentenceBar(text: String, result: ReadAloudResult?, isCover: Bool, isPlaying: Bool, passed: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isPlaying ? "waveform" : (passed ? "checkmark.circle.fill" : (reader.currentReadDrill == nil ? "speaker.wave.2.fill" : "text.book.closed.fill")))
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(passed ? Color.mintEdge : Color.skyDeep)
            if let result, !result.words.isEmpty {
                let long = result.words.count > 10
                LessonTileLayout(spacing: long ? 3 : 6) {
                    ForEach(result.words) { item in
                        HStack(spacing: 3) {
                            Text(item.word)
                                .font(.system(size: isCover ? 24 : (long ? 16 : 22), weight: .bold, design: .rounded))
                                .foregroundStyle(item.matched ? Color.mintEdge : Color.peachEdge)
                            if item.matched && !long {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 12, weight: .heavy))
                                    .foregroundStyle(Color.mintEdge)
                            }
                        }
                        .padding(.horizontal, long ? 3 : 7).padding(.vertical, long ? 1 : 3)
                        .background((item.matched ? Color.mint : Color.peach).opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            } else {
                Text(text)
                    .font(.system(size: isCover ? 26 : (text.count > 65 ? 19 : 24), weight: .bold, design: .rounded))
                    .foregroundStyle(Color.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(nil)
                    .minimumScaleFactor(0.78)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background((passed ? Color.mint : Color.sky).opacity(isPlaying ? 0.65 : 0.35), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder((passed ? Color.mintEdge : Color.skyEdge).opacity(isPlaying ? 0.9 : 0.5), lineWidth: 1.5))
    }

    // MARK: - 3-Part Mastery Drill Container (Read Aloud / Word Spelling / Sentence Building)
    private func drillContainer(book: PictureBook, track: PictureBookReader.DrillTrack, index: Int, layout: PictureBookDrillLayout) -> some View {
        VStack(spacing: layout.gap) {
            if reader.isReview {
                HStack {
                    Label("今天复习 · \(track.name)", systemImage: "arrow.clockwise.circle.fill")
                    Spacer()
                    Text("\(reader.reviewNumber) / \(reader.reviewQueue.count) 题")
                }
                .font(.system(size: layout.controlFont + 1, weight: .bold, design: .rounded))
                .foregroundStyle(Color.sage)
                .padding(.horizontal, layout.inset).padding(.top, 16)
            } else {
                HStack(spacing: 6) {
                    let tracks = PictureBookReader.DrillTrack.allCases.filter { (reader.drillCount(for: $0) ?? 0) > 0 }
                    ForEach(Array(tracks.enumerated()), id: \.element.id) { number, item in
                        let active = item == track
                        Button { reader.startDrills(track: item) } label: {
                            HStack(spacing: 6) {
                                Image(systemName: item.icon).font(.system(size: layout.controlFont - 1, weight: .bold))
                                Text("\(number + 1). \(item.name)").font(.system(size: layout.controlFont, weight: .bold, design: .rounded))
                            }
                            .foregroundStyle(active ? .white : Color.sage)
                            .padding(.horizontal, layout.gap + 2).padding(.vertical, layout.gap)
                            .background(active ? AnyShapeStyle(lilyGradient) : AnyShapeStyle(Color.card), in: Capsule())
                            .overlay(Capsule().strokeBorder(active ? Color.clear : Color.lilacEdge.opacity(0.55)))
                        }
                        .buttonStyle(StoryButtonStyle()).hoverLift()
                    }
                    Spacer()
                    if let total = reader.drillCount(for: track) {
                        Text("第 \(index + 1) / \(total) 题")
                            .font(.system(size: layout.controlFont, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.quiet)
                    }
                }
                .padding(.horizontal, layout.inset).padding(.top, 14)
            }

            if reader.answered {
                HStack(spacing: 8) {
                    BookStars(score: reader.earnedStars, size: layout.controlFont)
                    Spacer(minLength: 0)
                    Text(reader.earnedStars == BookPractice.maxStars ? "自己做到啦，真棒！" : "完成啦！再练一次，试试拿三颗星")
                }
                .font(.system(size: layout.controlFont - 2, weight: .bold, design: .rounded))
                .foregroundStyle(Color.ink)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Color.lemon.opacity(0.85), in: RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal, layout.inset)
            } else if let clue = reader.clue {
                HStack(spacing: 8) {
                    Image(systemName: "lightbulb.fill").foregroundStyle(Color.lemonEdge)
                    Text(clue).lineLimit(2).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                }
                .font(.system(size: layout.controlFont - 2, weight: .bold, design: .rounded))
                .foregroundStyle(Color.ink)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Color.lemon.opacity(0.75), in: RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal, layout.inset)
            } else if reader.usedHint {
                HStack(spacing: 8) {
                    Image(systemName: "ear.fill").foregroundStyle(Color.skyDeep)
                    Text("听过示范啦，试试自己读一遍吧！")
                    Spacer(minLength: 0)
                }
                .font(.system(size: layout.controlFont - 2, weight: .bold, design: .rounded))
                .foregroundStyle(Color.skyDeep)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Color.sky.opacity(0.75), in: RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal, layout.inset)
            }

            switch track {
            case .readAloud:
                if let drill = reader.currentReadDrill {
                    readAloudDrillCanvas(book: book, drill: drill, layout: layout)
                }
            case .wordSpelling:
                if let drill = reader.currentWordSpellDrill {
                    wordSpellingDrillCanvas(book: book, drill: drill, layout: layout)
                }
            case .sentenceBuild:
                if let drill = reader.currentSentenceDrill {
                    sentenceBuildDrillCanvas(book: book, drill: drill, layout: layout)
                }
            }
        }
        .padding(.bottom, layout.inset)
    }

    // Track 1: Read Aloud Mastery Drill
    private func readAloudDrillCanvas(book: PictureBook, drill: PictureBookReadDrill, layout: PictureBookDrillLayout) -> some View {
        let passed = reader.answered
        let pictureHeight: CGFloat = drill.sentence.count > 65 ? 136 : 184
        return VStack(spacing: 16) {
            VStack(spacing: 14) {
                HStack(spacing: 10) {
                    if reader.isRecordingFollowRead {
                        RecordingLevelBar(level: reader.recordingLevel)
                    }
                    Text(reader.isPreparingFollowRead ? "麦克风准备中，请稍等" :
                         (reader.isRecordingFollowRead ? "正在听… 读完停一下会自动结束，也可点「读完啦」" :
                         (passed ? "整页都读出来啦！" : "读出这一页的英文")))
                        .font(.system(size: layout.controlFont + 1, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.sage)
                }

                if let img = illustration(book, image: drill.image) {
                    SoftBookImage(image: img, cornerRadius: 14)
                        .frame(maxHeight: (pictureHeight - (reader.hasFollowReadAudio ? 32 : 0)) * layout.scale)
                }

                wordFeedbackSentenceBar(text: drill.sentence, result: reader.latestReadResult, isCover: false, isPlaying: reader.isPlayingOriginal, passed: passed)

                if reader.hasFollowReadAudio { recordingFeedback }
            }
            .padding(20)
            .frame(maxWidth: .infinity)
            .toyCard(.card, passed ? .mintEdge : .lilacEdge.opacity(0.65), radius: 24)
            .overlay {
                if !reduceMotion, passed, let start = reader.celebrationStart {
                    CelebrationBurst(start: start)
                }
            }

            HStack(spacing: 14) {
                bookSoftActionButton(
                    title: passed ? "听原声" : (reader.usedHint ? "再听示范" : "听示范 · 2星"),
                    icon: "speaker.wave.2.fill",
                    fill: Color.sky,
                    edge: Color.skyEdge,
                    textColor: Color.skyDeep,
                    fontSize: layout.controlFont,
                    disabled: !reader.canPlayCurrentOriginal || reader.isPreparingFollowRead || reader.isRecordingFollowRead || reader.isCheckingReadAloud || model.inCall
                ) { reader.playCurrentOriginalAudio(chainFollowReadPrompt: false) }

                bookActionButton(
                    title: microphoneTitle,
                    icon: reader.isRecordingFollowRead ? "stop.circle.fill" : "mic.fill",
                    fill: micPrimaryGradient,
                    fontSize: layout.controlFont, disabled: passed || reader.isCheckingReadAloud || reader.isPreparingFollowRead || model.inCall,
                    highlighted: !passed && !reader.isRecordingFollowRead
                ) { reader.toggleFollowRead() }

                if passed {
                    bookActionButton(
                        title: reader.nextActionLabel,
                        icon: "arrow.right.circle.fill",
                        fill: lilyGradient,
                        fontSize: layout.controlFont, disabled: false
                    ) { reader.nextPage() }
                } else {
                    bookSoftActionButton(
                        title: reader.nextActionLabel,
                        icon: "arrow.right.circle.fill",
                        fill: Color.card,
                        edge: Color.lilacEdge,
                        textColor: Color.quiet,
                        fontSize: layout.controlFont, disabled: reader.isPreparingFollowRead || reader.isRecordingFollowRead || reader.isCheckingReadAloud
                    ) { reader.nextPage() }
                }
            }
        }
        .padding(.horizontal, 16)
    }

    private func clueButton(_ layout: PictureBookDrillLayout) -> some View {
        Button { reader.requestClue() } label: {
            Label(reader.usedHint ? "已看提示" : "小提示 · 2星", systemImage: "lightbulb.fill")
                .font(.system(size: layout.controlFont - 1, weight: .bold, design: .rounded))
                .foregroundStyle(Color.ink)
                .padding(.horizontal, 14).padding(.vertical, layout.gap + 3)
                .background(Color.lemon, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.lemonEdge.opacity(0.6)))
        }
        .buttonStyle(StoryButtonStyle()).hoverLift()
        .disabled(reader.answered || reader.usedHint)
    }

    // Track 2: Word Spelling Mastery Drill (Letter Tiles + Direct Keyboard Typing)
    private func wordSpellingDrillCanvas(book: PictureBook, drill: PictureBookWordSpellDrill, layout: PictureBookDrillLayout) -> some View {
        let passed = reader.spellingFeedback == .passed
        let targetCount = drill.word.count
        let tileWidth = layout.letterWidth(count: targetCount)
        let letterFont = min(36 * layout.scale, tileWidth * 0.74)
        return VStack(spacing: layout.inset) {
            VStack(spacing: layout.inset - 2) {
                HStack(spacing: layout.inset) {
                    if let imgName = drill.image, let img = illustration(book, image: imgName) {
                        SoftBookImage(image: img, cornerRadius: 14)
                            .frame(width: layout.picture, height: layout.picture)
                            .background(Color.paper, in: RoundedRectangle(cornerRadius: 14))
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.lilacEdge.opacity(0.35)))
                    }
                    VStack(alignment: .leading, spacing: layout.gap) {
                        Text(passed ? "拼对了，再读一遍吧" : (drill.maskedSentence.hasSuffix(" …") ? "听整句，拼出重复的词" : "拼出空格里的词"))
                            .font(.system(size: layout.controlFont, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.sage)
                        Text(passed ? drill.sentence : drill.maskedSentence)
                            .font(.system(size: layout.sentenceFont, weight: .heavy, design: .rounded))
                            .minimumScaleFactor(0.72).lineLimit(4)
                            .foregroundStyle(Color.ink)
                        if drill.hintZh != "拼出空格里的词" {
                            Text(drill.hintZh).font(.system(size: layout.controlFont + 2, weight: .semibold)).foregroundStyle(Color.sage)
                        }
                        Button { reader.playCurrentOriginalAudio(chainFollowReadPrompt: false) } label: {
                            Label(reader.canPlayCurrentOriginal ? reader.exerciseAudioLabel : "本页无原声", systemImage: "speaker.wave.2.fill")
                                .font(.system(size: layout.controlFont, weight: .bold, design: .rounded))
                                .foregroundStyle(Color.skyDeep)
                                .padding(.horizontal, layout.inset).padding(.vertical, layout.gap)
                                .background(Color.sky.opacity(0.75), in: Capsule())
                        }
                        .buttonStyle(StoryButtonStyle())
                        .disabled(!reader.canPlayCurrentOriginal)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                // Target letter slots
                HStack(spacing: layout.letterGap(count: targetCount)) {
                    ForEach(0..<targetCount, id: \.self) { slot in
                        let filled = slot < reader.typedLetters.count
                        let isNext = slot == reader.typedLetters.count && !passed
                        let charStr = filled ? String(reader.typedLetters[slot].letter) : ""
                        let wrongHighlight: Bool = {
                            if case .wrongLetter = reader.spellingFeedback, isNext { return true }
                            return false
                        }()
                        Text(charStr)
                            .font(.system(size: letterFont, weight: .heavy, design: .rounded))
                            .foregroundStyle(passed ? Color.mintEdge : Color.ink)
                            .frame(width: tileWidth, height: layout.tileHeight)
                            .background(
                                (passed ? Color.mint : (wrongHighlight ? Color.peach : (filled ? Color.mint.opacity(0.65) : Color.paper)))
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14)
                                    .strokeBorder(passed ? Color.mintEdge : (wrongHighlight ? Color.peachEdge : (isNext ? Color.sage : Color.lilacEdge.opacity(0.5))), lineWidth: isNext || passed ? 2.2 : 1.3)
                            )
                    }
                }

                if passed {
                    Label("拼对了！按回车或点下一题", systemImage: "star.fill")
                        .font(.system(size: layout.controlFont + 2, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.mintEdge)
                } else {
                    Text("点字母块，或直接用键盘拼写")
                        .font(.system(size: layout.controlFont, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.quiet)
                }

                // Scrambled colorful letter tiles
                HStack(spacing: layout.letterGap(count: targetCount)) {
                    ForEach(reader.letterBank) { tile in
                        let tint = PlayfulTint.badges[tile.id % PlayfulTint.badges.count]
                        Button {
                            spellingFocused = true
                            reader.tapLetterTile(id: tile.id)
                        } label: {
                            Text(String(tile.letter))
                                .font(.system(size: letterFont - 2, weight: .heavy, design: .rounded))
                                .foregroundStyle(tile.used ? Color.quiet.opacity(0.25) : Color.ink)
                                .frame(width: tileWidth, height: layout.tileHeight)
                                .background(tile.used ? Color.card.opacity(0.45) : tint.fill, in: RoundedRectangle(cornerRadius: 14))
                                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(tile.used ? Color.lilacEdge.opacity(0.2) : tint.edge.opacity(0.65), lineWidth: 1.5))
                        }
                        .buttonStyle(StoryButtonStyle()).hoverLift()
                        .disabled(tile.used || passed)
                    }
                }
            }
            .padding(layout.inset)
            .frame(maxWidth: .infinity)
            .toyCard(.card, passed ? .mintEdge : .lilacEdge.opacity(0.65), radius: 24)
            .overlay {
                if !reduceMotion, passed, let start = reader.celebrationStart {
                    CelebrationBurst(start: start)
                }
            }

            HStack(spacing: 12) {
                if !passed { clueButton(layout) }

                if passed {
                    bookActionButton(
                        title: reader.nextActionLabel,
                        icon: "arrow.right.circle.fill",
                        fill: lilyGradient,
                        fontSize: layout.controlFont, disabled: false
                    ) { reader.nextPage() }
                } else {
                    bookSoftActionButton(
                        title: reader.nextActionLabel,
                        icon: "arrow.right.circle.fill",
                        fill: Color.card,
                        edge: Color.lilacEdge,
                        textColor: Color.quiet,
                        fontSize: layout.controlFont, disabled: reader.isPreparingFollowRead || reader.isRecordingFollowRead || reader.isCheckingReadAloud
                    ) { reader.nextPage() }
                }
            }
        }
        .padding(.horizontal, layout.inset)
        .focusable()
        .focused($spellingFocused)
        .focusEffectDisabled()
        .onAppear { spellingFocused = true }
        .onKeyPress { press in
            guard press.modifiers.intersection([.command, .control, .option]).isEmpty else { return .ignored }
            if passed && (press.key == .return || press.key == .space) {
                reader.nextPage()
                return .handled
            }
            if press.key == .delete {
                reader.backspaceSpelling()
                return .handled
            }
            if let ch = press.characters.first, ch.isASCII && (ch.isLetter || ch == "-") {
                reader.handleSpellingKey(ch)
                return .handled
            }
            return .ignored
        }
    }

    // Track 3: Sentence Building / Sentence Spelling Mastery Drill
    private func sentenceBuildDrillCanvas(book: PictureBook, drill: PictureBookSentenceDrill, layout: PictureBookDrillLayout) -> some View {
        let passed = reader.sentencePassed
        return VStack(spacing: 14) {
            VStack(spacing: 14) {
                HStack(spacing: 14) {
                    if let img = illustration(book, image: drill.image) {
                        SoftBookImage(image: img, cornerRadius: 14)
                            .frame(width: layout.picture, height: layout.picture)
                            .background(Color.paper, in: RoundedRectangle(cornerRadius: 14))
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.lilacEdge.opacity(0.35)))
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text(reader.sentenceKeyboardMode ? "记得图上那句话吗？试着写出来。" : drill.hintZh)
                            .font(.system(size: layout.controlFont + 1, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.ink)
                        HStack(spacing: 8) {
                            Button { reader.playCurrentOriginalAudio(chainFollowReadPrompt: false) } label: {
                                Label(reader.canPlayCurrentOriginal ? reader.exerciseAudioLabel : "无原声", systemImage: "speaker.wave.2.fill")
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .foregroundStyle(Color.skyDeep)
                                    .padding(.horizontal, 12).padding(.vertical, 6)
                                    .background(Color.sky.opacity(0.75), in: Capsule())
                            }
                            .buttonStyle(StoryButtonStyle())
                            .disabled(!reader.canPlayCurrentOriginal)

                            Button {
                                reader.sentenceKeyboardMode.toggle()
                            } label: {
                                Label(reader.sentenceKeyboardMode ? "切换词块拼句" : "切换键盘拼句", systemImage: reader.sentenceKeyboardMode ? "rectangle.3.group.fill" : "keyboard")
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Color.sage)
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(Color.lilac.opacity(0.8), in: Capsule())
                            }
                            .buttonStyle(StoryButtonStyle())
                            .disabled(passed)
                        }
                    }
                    Spacer()
                }

                if reader.sentenceKeyboardMode {
                    VStack(spacing: 10) {
                        TextField("把书上的英文句子写出来…", text: $reader.sentenceTypedInput)
                            .textFieldStyle(.plain)
                            .font(.system(size: layout.sentenceFont - 4, weight: .bold, design: .rounded))
                            .padding(.horizontal, 14).padding(.vertical, 12)
                            .background(Color.paper, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(passed ? Color.mintEdge : Color.lilacEdge, lineWidth: 1.8))
                            .onSubmit { reader.checkTypedSentence() }
                            .disabled(passed)
                        if !reader.sentenceSlotChecks.isEmpty && !passed {
                            LessonTileLayout(spacing: 6) {
                                ForEach(Array(drill.words.enumerated()), id: \.offset) { idx, _ in
                                    let ok = idx < reader.sentenceSlotChecks.count && reader.sentenceSlotChecks[idx]
                                    Text("第\(idx + 1)词 \(ok ? "✓" : "?")")
                                        .font(.system(size: 12, weight: .bold, design: .rounded))
                                        .foregroundStyle(ok ? Color.mintEdge : Color.peachEdge)
                                        .padding(.horizontal, 8).padding(.vertical, 4)
                                        .background((ok ? Color.mint : Color.peach).opacity(0.75), in: Capsule())
                                }
                            }
                        }
                    }
                } else {
                    // Sentence target word slots
                    LessonTileLayout(spacing: 6) {
                        ForEach(0..<drill.words.count, id: \.self) { slot in
                            if slot < reader.placedWords.count {
                                let tile = reader.placedWords[slot]
                                let checked = slot < reader.sentenceSlotChecks.count
                                let isRight = passed || (checked && reader.sentenceSlotChecks[slot])
                                let isWrong = checked && !reader.sentenceSlotChecks[slot]
                                Button { reader.removePlacedWord(at: slot) } label: {
                                    Text(tile.word)
                                        .font(.system(size: layout.controlFont + 6, weight: .bold, design: .rounded))
                                        .foregroundStyle(Color.ink)
                                        .padding(.horizontal, 14).padding(.vertical, 10)
                                        .background(isRight ? Color.mint : (isWrong ? Color.peach : Color.sky.opacity(0.85)), in: RoundedRectangle(cornerRadius: 14))
                                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(isRight ? Color.mintEdge : (isWrong ? Color.peachEdge : Color.skyEdge), lineWidth: 1.8))
                                }
                                .buttonStyle(StoryButtonStyle())
                                .disabled(passed)
                            } else {
                                RoundedRectangle(cornerRadius: 14)
                                    .strokeBorder(style: StrokeStyle(lineWidth: 1.8, dash: [6, 4]))
                                    .foregroundStyle(Color.lilacEdge.opacity(0.75))
                                    .frame(width: 58 * layout.scale, height: layout.controlFont + 30)
                            }
                        }
                        Text(drill.punctuation)
                            .font(.system(size: 26, weight: .heavy, design: .rounded))
                            .foregroundStyle(Color.sage)
                    }
                    .padding(.vertical, 6)

                    // Scrambled word bank
                    LessonTileLayout(spacing: 6) {
                        ForEach(reader.wordBank) { tile in
                            let tint = PlayfulTint.badges[tile.id % PlayfulTint.badges.count]
                            Button { reader.tapWordTile(id: tile.id) } label: {
                                Text(tile.word)
                                    .font(.system(size: layout.controlFont + 6, weight: .bold, design: .rounded))
                                    .foregroundStyle(tile.used ? Color.quiet.opacity(0.25) : Color.ink)
                                    .padding(.horizontal, 16).padding(.vertical, 10)
                                    .background(tile.used ? Color.card.opacity(0.45) : tint.fill, in: RoundedRectangle(cornerRadius: 14))
                                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(tile.used ? Color.lilacEdge.opacity(0.2) : tint.edge.opacity(0.65), lineWidth: 1.5))
                            }
                            .buttonStyle(StoryButtonStyle()).hoverLift()
                            .disabled(tile.used || passed)
                        }
                    }
                }

                if passed {
                    Label("整句话拼对啦：\(drill.sentence)", systemImage: "star.fill")
                        .font(.system(size: layout.controlFont + 1, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.mintEdge)
                }
            }
            .padding(layout.inset)
            .frame(maxWidth: .infinity)
            .toyCard(.card, passed ? .mintEdge : .lilacEdge.opacity(0.65), radius: 24)
            .overlay {
                if !reduceMotion, passed, let start = reader.celebrationStart {
                    CelebrationBurst(start: start)
                }
            }

            HStack(spacing: 12) {
                if !passed { clueButton(layout) }
                if reader.sentenceKeyboardMode && !passed {
                    Button { reader.checkTypedSentence() } label: {
                        Label("检查拼写", systemImage: "checkmark.circle.fill")
                            .font(.system(size: layout.controlFont, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .background(Color.skyDeep, in: Capsule())
                    }
                    .buttonStyle(StoryButtonStyle())
                    .disabled(reader.sentenceTypedInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if passed {
                    bookActionButton(
                        title: reader.nextActionLabel,
                        icon: "arrow.right.circle.fill",
                        fill: lilyGradient,
                        fontSize: layout.controlFont, disabled: false
                    ) { reader.nextPage() }
                } else {
                    bookSoftActionButton(
                        title: reader.nextActionLabel,
                        icon: "arrow.right.circle.fill",
                        fill: Color.card,
                        edge: Color.lilacEdge,
                        textColor: Color.quiet,
                        fontSize: layout.controlFont, disabled: reader.isPreparingFollowRead || reader.isRecordingFollowRead || reader.isCheckingReadAloud
                    ) { reader.nextPage() }
                }
            }
        }
        .padding(.horizontal, layout.inset)
    }

    // MARK: - Results and transfer to everyday speech
    private func finishedCanvas(book: PictureBook) -> some View {
        let plan = reader.practice
        let progress = reader.progress(for: book.id)
        let headlineScore = reader.isReview ? reader.reviewStars : plan.stars
        return VStack(spacing: 16) {
            VStack(spacing: 14) {
                Image(systemName: reader.isReview ? "arrow.clockwise.circle.fill" : (plan.finished ? "checkmark.seal.fill" : "sparkles"))
                    .font(.system(size: 36)).foregroundStyle(Color.sage)
                Text(reader.isReview ? "这次复习完成啦！" : (plan.finished ? "整课读写拼闯关成功！" : "太棒啦，练习有新进步！"))
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                if headlineScore > 0 {
                    BookStars(score: headlineScore, size: 24)
                }
                if !reader.isReview && plan.total > 0 {
                    Text("已完成 \(plan.completed) / \(plan.total) 题")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.sage)
                }
                HStack(spacing: 8) {
                    ForEach(PictureBookReader.DrillTrack.allCases) { track in
                        let set = (reader.isReview ? reader.reviewQueue : reader.exercises).filter { $0.track == track }
                        if !set.isEmpty {
                            let done = reader.isReview ? set.filter { reader.reviewScores[$0.key] != nil }.count : plan.completedCount(for: set)
                            let score = reader.isReview ? reader.reviewStars(for: set) : plan.stars(for: set)
                            Button {
                                if !reader.isReview { reader.startDrills(track: track) }
                            } label: {
                                VStack(spacing: 6) {
                                    Label(track.name, systemImage: track.icon)
                                        .font(.system(size: 13, weight: .bold, design: .rounded))
                                    if done > 0 {
                                        BookStars(score: score, size: 13, showFraction: false)
                                        Text("\(done)/\(set.count) 题")
                                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundStyle(Color.quiet)
                                    } else {
                                        Text("还没开始")
                                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                                            .foregroundStyle(Color.quiet)
                                    }
                                }
                                .padding(.vertical, 10).frame(maxWidth: .infinity)
                                .background(score == BookPractice.maxStars ? Color.mint : Color.sky.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
                                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder((score == BookPractice.maxStars ? Color.mintEdge : Color.skyEdge).opacity(0.45)))
                            }
                            .buttonStyle(StoryButtonStyle())
                            .disabled(reader.isReview)
                        }
                    }
                }
                if !reader.isReview && (progress.completedCount > 0 || !progress.readPassedPages.isEmpty) {
                    Text("读完 \(progress.completedCount) 次   ·   跟读通过 \(progress.readPassedPages.count) 页")
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(Color.quiet)
                }
                if reader.reviewCount > 0 {
                    Button { reader.startReview() } label: {
                        Label("再试试 · \(min(3, reader.reviewCount)) 题", systemImage: "arrow.clockwise.circle.fill")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.ink)
                            .padding(.horizontal, 18).padding(.vertical, 10)
                            .background(Color.lemon, in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.lemonEdge.opacity(0.5)))
                    }.buttonStyle(StoryButtonStyle())
                } else if let due = plan.results.values.compactMap(\.due).min() {
                    Text("下次复习 · \(due.formatted(.dateTime.month(.defaultDigits).day().locale(Locale(identifier: "zh_CN"))))")
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.sage)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Label("换你来说", systemImage: "bubble.left.and.bubble.right.fill")
                        .font(.system(size: 14, weight: .bold)).foregroundStyle(Color.sage)
                    Text(book.learningPath.activity).font(.system(size: 17, weight: .medium)).lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14).background(Color.lilac.opacity(0.6), in: RoundedRectangle(cornerRadius: 16))
            }
            .padding(18).toyCard(.card, .lemonEdge.opacity(0.55), radius: 24)
            .overlay {
                if !reduceMotion, let start = reader.celebrationStart { CelebrationBurst(start: start) }
            }
            HStack(spacing: 12) {
                Button("再读一遍") { reader.goToPage(0) }
                if !reader.exercises.isEmpty {
                    Button(plan.resumeKey == nil ? "再练一次" : "接着练") { reader.startDrills() }
                }
                if model.cloudAvailable {
                    Button("画一张绘本画") {
                        reader.onSendToCloudChat?("请帮我画一张绘本《\(book.title)》（\(book.titleZh)）主题的魔法绘本画吧！")
                        reader.closeBook()
                    }
                }
            }.buttonStyle(.bordered).controlSize(.large)
            if let next = reader.nextLesson {
                Button { reader.openBook(next) } label: {
                    Label("下一本 · \(next.title)", systemImage: "arrow.right.circle.fill")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(.white).padding(.horizontal, 20).padding(.vertical, 12)
                        .background(lilyGradient, in: Capsule())
                }.buttonStyle(StoryButtonStyle())
            }
        }
        .padding(20).frame(maxWidth: 560)
    }

    @ViewBuilder
    private func lessonGuide(_ book: PictureBook) -> some View {
        let words = reader.activeDrills?.wordSpelling ?? []
        VStack(alignment: .leading, spacing: 8) {
            Text(book.learningPath.unit).font(.system(size: 12, weight: .bold)).foregroundStyle(Color.sage)
            Text(book.learningPath.goal).font(.system(size: 16, weight: .bold, design: .rounded))
                .fixedSize(horizontal: false, vertical: true)
            if reader.stage == .reading || reader.stage == .finished {
                let grades = reader.fiveStarGrades
                if !grades.isEmpty {
                    DisclosureGroup("原五星成绩 · \(grades.count) 题") {
                        ForEach(grades) { grade in
                            HStack {
                                Text(grade.title)
                                Spacer(minLength: 4)
                                Text("\(grade.stars)/5 星").monospacedDigit()
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.ink)
                    .id(book.id)
                }
            }
            if case .drill(let track, _) = reader.stage {
                let tasks = (reader.isReview ? reader.reviewQueue : reader.exercises).filter { $0.track == track }
                let done = reader.isReview ? tasks.filter { reader.reviewScores[$0.key] != nil }.count : reader.practice.completedCount(for: tasks)
                let trackScore = reader.isReview ? reader.reviewStars(for: tasks) : reader.practice.stars(for: tasks)
                Divider()
                HStack {
                    Text(reader.isReview ? "本轮这关" : "本关进度").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text("\(done) / \(tasks.count) 题")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color.sage)
                }
                ProgressView(value: Double(done), total: Double(max(1, tasks.count)))
                    .tint(Color.mintEdge)
                if trackScore > 0 {
                    HStack {
                        Text("本关星光").font(.system(size: 13, weight: .medium))
                        Spacer()
                        BookStars(score: trackScore, size: 13, showFraction: false)
                    }
                }
                if reader.practice.total > 0 {
                    HStack {
                        Text("整课进度").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.quiet)
                        Spacer()
                        Text("\(reader.practice.completed) / \(reader.practice.total) 题")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color.quiet)
                    }
                }
            } else if case .listen = reader.stage {
                Text("先听原句，再找一张图。").font(.system(size: 14)).foregroundStyle(Color.quiet)
            } else if !words.isEmpty {
                if reader.stage == .reading && reader.listeningPages.count >= 2 && !model.inCall {
                    Button { reader.startListening() } label: {
                        Label("听句找图", systemImage: "ear.fill")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.ink)
                            .frame(maxWidth: .infinity).padding(.vertical, 9)
                            .background(Color.lemon, in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.lemonEdge.opacity(0.45)))
                    }.buttonStyle(StoryButtonStyle())
                }
                Text(book.audioAligned && book.audioURL != nil ? "点词回到书里听一听" : "点词回到书里看一看").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.quiet)
                let current = reader.studyTarget
                let ordered = words.filter { $0.id == current?.id } + words.filter { $0.id != current?.id }
                ForEach(ordered) { word in
                    let active = reader.stage == .reading && word.pageIndex == reader.currentPageIndex
                    let hideSpoiler = active && current?.id == word.id && !reader.studyWordFound
                    Button {
                        if let page = word.pageIndex { reader.goToPage(page, autoPlay: true) }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: hideSpoiler ? "questionmark.circle.fill" : (active && reader.canPlayCurrentOriginal ? "speaker.wave.2.fill" : "book.fill"))
                                .font(.system(size: 12)).foregroundStyle(Color.sage)
                            Text(hideSpoiler ? "本页目标词" : word.word)
                                .font(.system(size: hideSpoiler ? 14 : 16, weight: .bold, design: .rounded))
                            Spacer(minLength: 0)
                            if hideSpoiler {
                                Text("去书里找找")
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Color.sage)
                            } else if word.hintZh != "拼出空格里的词" {
                                Text(word.hintZh).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.quiet)
                            }
                        }
                        .lineLimit(1).minimumScaleFactor(0.78)
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .background(hideSpoiler ? Color.lemon.opacity(0.65) : (active ? Color.mint : Color.card), in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder((hideSpoiler ? Color.lemonEdge : Color.mintEdge).opacity(active ? 0.85 : 0.35)))
                    }.buttonStyle(StoryButtonStyle())
                }
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .toyCard(.card, .mintEdge.opacity(0.45), radius: 18)
    }

    // MARK: - Right Companion Sidebar (Scheme A Offline + Cloud Enhancement)
    private func companionSidebar(_ book: PictureBook) -> some View {
        let clueOnCard = reader.clue == reader.lilyCaption
        let showCaptionCard = !reader.lilyCaption.isEmpty && !(reader.stage == .finished && reader.lilyCaption == book.learningPath.activity)
            && !(clueOnCard && model.inCall)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                let pose = model.inCall
                    ? LilyStage.pose(activity: model.callVisualMode.stageActivity, cheering: false, elapsed: 0, reduceMotion: reduceMotion)
                    : (model.readingSpeaking ? .speaking : (reader.isRecordingFollowRead ? .listening : .idle))
                LilyAvatar(size: 46, pose: pose)
                VStack(alignment: .leading, spacing: 2) {
                    Text("莉莉伴读").font(.system(size: 16, weight: .bold, design: .rounded))
                    Text(reader.isReplayingFollowRead ? "正在播放你的录音" : (reader.statusHint.isEmpty ? (model.cloudAvailable ? "想说什么，随时问我" : "一起看图读英语") : reader.statusHint))
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.quiet)
                        .lineLimit(2)
                }
            }

            if !model.voiceNotice.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "speaker.slash").foregroundStyle(Color.peachEdge)
                    Text(model.voiceNotice)
                        .font(.system(size: 12, design: .rounded))
                        .foregroundStyle(Color.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button { model.dismissVoiceNotice() } label: {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .bold))
                    }.buttonStyle(.plain).accessibilityLabel("关闭声音提示")
                }
                .padding(9)
                .background(Color.peach.opacity(0.65), in: RoundedRectangle(cornerRadius: 12))
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Always place Lily's caption above the vocabulary list so it is never pushed off-screen (PBK-031).
                    if showCaptionCard {
                        VStack(alignment: .leading, spacing: 8) {
                            if !clueOnCard {
                                Text(reader.lilyCaption)
                                    .font(.system(size: 15, weight: .regular, design: .rounded))
                                    .lineSpacing(4)
                                    .foregroundStyle(Color.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if !model.inCall {
                                let busyReading = model.readingSpeaking || model.readingPreparing
                                Button {
                                    if busyReading { model.voice.stopSpeaking() }
                                    else { reader.speakCurrentLilyGuide() }
                                } label: {
                                    Label(model.readingPreparing ? "准备中…" : (model.readingSpeaking ? "停一下" : "听莉莉说"),
                                          systemImage: model.readingPreparing ? "ellipsis" : (model.readingSpeaking ? "stop.fill" : "speaker.wave.2.fill"))
                                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                                        .foregroundStyle(busyReading ? Color.white : Color.sage)
                                        .padding(.horizontal, 10).padding(.vertical, 5)
                                        .background(busyReading ? Color.sage : Color.lilac.opacity(0.8), in: Capsule())
                                }
                                .buttonStyle(StoryButtonStyle())
                            }
                        }
                        .padding(13)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .toyCard(.card, .lilacEdge.opacity(0.55), radius: 18)
                    }

                    lessonGuide(book)
                    if !reader.notice.isEmpty && reader.stage != .reading {
                        Text(reader.notice).font(.system(size: 13)).foregroundStyle(Color.peachEdge)
                    }

                    let recent = model.conversationMessages.suffix(4)
                    if !recent.isEmpty && model.isConversationStarted {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("刚才的聊天").font(.system(size: 12, weight: .bold, design: .rounded)).foregroundStyle(Color.quiet)
                            ForEach(Array(recent)) { msg in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(msg.isUser ? "我说" : "莉莉说")
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                        .foregroundStyle(msg.isUser ? Color.peachEdge : Color.sage)
                                    Text(msg.text)
                                        .font(.system(size: 13, design: .rounded))
                                        .lineSpacing(3)
                                        .foregroundStyle(Color.ink)
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(msg.isUser ? Color(PlayfulSurfaces.childBubble) : Color.card, in: RoundedRectangle(cornerRadius: 14))
                                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder((msg.isUser ? Color.peachEdge : Color.lilacEdge).opacity(0.45)))
                            }
                        }
                    }
                }
            }

            Divider().overlay(Color.lilacEdge.opacity(0.2))

            if model.cloudAvailable {
                VStack(spacing: 8) {
                    if model.inCall {
                        HStack(spacing: 8) {
                            Circle().fill(model.callVisualMode.color).frame(width: 10, height: 10)
                            Text(model.callBannerTitle)
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .lineLimit(1)
                            Spacer()
                            Button("挂断") { model.toggleCall() }
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(Color(PlayfulSurfaces.micEnd), in: Capsule())
                                .buttonStyle(StoryButtonStyle())
                        }
                        .padding(10)
                        .background(Color.card, in: RoundedRectangle(cornerRadius: 14))
                    } else {
                        HStack(spacing: 8) {
                            TextField("问问莉莉这页…", text: $chatDraft)
                                .textFieldStyle(.plain)
                                .font(.system(size: 14, design: .rounded))
                                .onSubmit { sendBookChat() }
                                .disabled(model.busy)
                            Button { sendBookChat() } label: {
                                Image(systemName: "arrow.up.circle.fill")
                                    .font(.system(size: 24))
                                    .foregroundStyle(chatDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.busy ? Color.quiet.opacity(0.4) : Color.sage)
                            }
                            .buttonStyle(.plain)
                            .disabled(chatDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.busy)
                        }
                        .padding(.horizontal, 11).padding(.vertical, 8)
                        .background(Color.card, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.lilacEdge.opacity(0.55)))

                        Button {
                            MainWindowActions.toggleCall(model, reveal: AppDelegate.showMainWindow)
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "phone.fill").font(.system(size: 14, weight: .bold))
                                Text("边看边和莉莉语音聊").font(.system(size: 14, weight: .bold, design: .rounded))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(lilyGradient, in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(StoryButtonStyle()).hoverLift()
                        .disabled(!model.canToggleCall)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Label("本机离线伴读模式", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.mintEdge)
                    Text("可离线看图、跟读、拼单词和拼句子。")
                        .font(.system(size: 12, design: .rounded))
                        .foregroundStyle(Color.quiet)
                    Button("连接云端解锁自由提问…") { model.showParent = true }
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.sage)
                        .buttonStyle(.plain)
                }
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.card.opacity(0.9), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.mintEdge.opacity(0.45)))
            }
        }
        .padding(14)
        .background(Color(PlayfulSurfaces.sidebarMiddle).opacity(0.45))
    }

    private func illustration(_ book: PictureBook, image file: String) -> NSImage? {
        guard let url = book.imageURL(for: file), let image = CachedImages.image(at: url),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        guard let sub = book.exerciseIllustration(cg, file: file) else { return nil }
        return NSImage(cgImage: sub, size: NSSize(width: sub.width, height: sub.height))
    }

    private func sendBookChat() {
        let text = chatDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !model.busy else { return }
        chatDraft = ""
        model.send(text)
    }

    private func pageTurnButton(symbol: String, enabled: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(enabled ? Color.sage : Color.quiet.opacity(0.35))
                .frame(width: 48, height: 64)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.lilacEdge.opacity(enabled ? 0.65 : 0.25), lineWidth: 1.4))
                .shadow(color: Color.ink.opacity(enabled ? 0.08 : 0), radius: 6, x: 0, y: 3)
        }
        .buttonStyle(StoryButtonStyle())
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private func bookActionButton(title: String, icon: String, fill: LinearGradient, fontSize: CGFloat = 14, disabled: Bool, highlighted: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: fontSize, weight: .bold))
                Text(title)
                    .font(.system(size: fontSize, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, fontSize - 1).padding(.vertical, fontSize * 0.7)
            .background(fill, in: Capsule())
            .overlay(Capsule().strokeBorder(highlighted ? Color.lemon : .white.opacity(0.28), lineWidth: highlighted ? 2.5 : 1))
            .shadow(color: (highlighted ? Color.peachEdge : Color.ink).opacity(disabled ? 0 : (highlighted ? 0.34 : 0.14)), radius: highlighted ? 8 : 5, x: 0, y: 3)
        }
        .buttonStyle(StoryButtonStyle()).hoverLift()
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
    }

    private func bookSoftActionButton(title: String, icon: String, fill: Color, edge: Color, textColor: Color, fontSize: CGFloat = 14, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: fontSize, weight: .bold))
                Text(title)
                    .font(.system(size: fontSize, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(textColor)
            .padding(.horizontal, fontSize - 1).padding(.vertical, fontSize * 0.7)
            .background(fill.opacity(0.82), in: Capsule())
            .overlay(Capsule().strokeBorder(edge.opacity(0.6), lineWidth: 1.3))
        }
        .buttonStyle(StoryButtonStyle()).hoverLift()
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
    }
}

/// Wrap long sentences between whole words, including after a child fills a slot.
private struct LessonTileLayout: Layout {
    var spacing: CGFloat
    var centered = false

    private func positions(_ width: CGFloat, _ views: Subviews) -> ([CGPoint], CGFloat) {
        var points = [CGPoint]()
        var x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 0
        var start = 0
        func centerRow() {
            guard centered, x > 0 else { return }
            let shift = max(0, (width - x + spacing) / 2)
            for i in start..<points.count { points[i].x += shift }
            start = points.count
        }
        for view in views {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                centerRow()
                y += height + spacing
                x = 0
                height = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            height = max(height, size.height)
        }
        centerRow()
        return (points, y + height)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.reduce(0) { $0 + $1.sizeThatFits(.unspecified).width + spacing }
        return CGSize(width: width, height: positions(width, subviews).1)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, positions(bounds.width, subviews).0) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), anchor: .topLeading, proposal: .unspecified)
        }
    }
}
