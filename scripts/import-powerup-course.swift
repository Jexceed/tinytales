#!/usr/bin/env swift
import Foundation
import PDFKit
import AppKit
import AVFoundation

// Official Power Up 0 (Second Edition · Start Smart) course importer.
// Strictly reads ONLY verified Cambridge University Press & Assessment 2025 official files
// listed in specs/014-power-up-course/spec.md (Tier 1 & Tier 2).
//
// Pedagogical & audio guarantees (2026-12-18 v2 revision):
// - Dialogue tracks skip long environmental/music preambles via [audioStart, audioEnd].
// - Every hotspot carries exact English speech (`spokenEn`) and optional exact character voice slice.
// - Single words & single sentences NEVER attach unrelated 30–130s dialogues/songs:
//   only clean isolated official utterances carry `audio + [audioStart, audioEnd]`;
//   others leave `audio = nil` so the app's offline British English speaker reads ONLY that exact text.
// - Eliminates `flashcardSpeak` + `readAloud` duplication by unifying into progressive `readAloud` (word -> sentence).
// - Use NativeTests --check-power-up after import to audit playback paths and the per-lesson inventory.

let fileManager = FileManager.default
let args = CommandLine.arguments

func argValue(_ flag: String) -> String? {
    guard let idx = args.firstIndex(of: flag), args.indices.contains(idx + 1) else { return nil }
    return args[idx + 1]
}

let repoRoot = URL(fileURLWithPath: fileManager.currentDirectoryPath)
let sourceDir = URL(fileURLWithPath: argValue("--source") ?? repoRoot
    .appendingPathComponent("resources/Power up/第二版 power up 教材等资料/Power UP 2nd 0").path)
let defaultOut = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("com.jexceed.tinytales/courses/powerup-0", isDirectory: true)
let outputDir = URL(fileURLWithPath: argValue("--output") ?? defaultOut.path, isDirectory: true)

func fail(_ message: String) -> Never {
    fputs("ERROR: \(message)\n", stderr)
    exit(1)
}

func ensureDir(_ url: URL) {
    do { try fileManager.createDirectory(at: url, withIntermediateDirectories: true) }
    catch { fail("Cannot create directory \(url.path): \(error.localizedDescription)") }
}

func unzipBytes(zip: URL, entry: String) -> Data {
    guard fileManager.fileExists(atPath: zip.path) else { fail("Missing archive: \(zip.path)") }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
    p.arguments = ["-p", zip.path, entry]
    let outPipe = Pipe()
    let errPipe = Pipe()
    p.standardOutput = outPipe
    p.standardError = errPipe
    do { try p.run() } catch { fail("Failed to run unzip: \(error.localizedDescription)") }
    let data = outPipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    if p.terminationStatus != 0 || data.isEmpty {
        let err = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        fail("Failed extracting '\(entry)' from '\(zip.lastPathComponent)': \(err)")
    }
    return data
}

func renderPDFPage(_ page: PDFPage, to outURL: URL, scale: CGFloat = 1.9, cropNorm: CGRect? = nil,
                   outline: [CGPoint] = [], clockwise: Bool = false) {
    let box = page.bounds(for: .cropBox)
    let fullW = Int(((clockwise ? box.height : box.width) * scale).rounded())
    let fullH = Int(((clockwise ? box.width : box.height) * scale).rounded())
    guard let fullRep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: fullW, pixelsHigh: fullH,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ) else { fail("Cannot allocate bitmap for \(outURL.lastPathComponent)") }

    NSGraphicsContext.saveGraphicsState()
    guard let ctx = NSGraphicsContext(bitmapImageRep: fullRep) else { fail("No graphics context") }
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    cg.setFillColor(NSColor.white.cgColor)
    cg.fill(CGRect(x: 0, y: 0, width: fullW, height: fullH))
    cg.scaleBy(x: scale, y: scale)
    if clockwise {
        cg.translateBy(x: 0, y: box.width)
        cg.rotate(by: -.pi / 2)
    }
    if !outline.isEmpty {
        // Page coordinates are measured from the upper left. PDF drawing starts at the lower left.
        cg.addLines(between: outline.map { CGPoint(x: $0.x * box.width, y: (1 - $0.y) * box.height) })
        cg.closePath()
        cg.clip()
    }
    page.draw(with: .cropBox, to: cg)
    NSGraphicsContext.restoreGraphicsState()

    guard let cgFull = fullRep.cgImage else { fail("Cannot extract CGImage") }
    let finalCG: CGImage
    if let norm = cropNorm {
        let rect = CGRect(
            x: max(0, Int((norm.origin.x * CGFloat(cgFull.width)).rounded())),
            y: max(0, Int((norm.origin.y * CGFloat(cgFull.height)).rounded())),
            width: min(cgFull.width, Int((norm.width * CGFloat(cgFull.width)).rounded())),
            height: min(cgFull.height, Int((norm.height * CGFloat(cgFull.height)).rounded()))
        )
        guard let cropped = cgFull.cropping(to: rect) else { fail("Failed cropping \(outURL.lastPathComponent)") }
        finalCG = cropped
    } else {
        finalCG = cgFull
    }

    let outRep = NSBitmapImageRep(cgImage: finalCG)
    var nonWhite = 0
    let stepX = max(1, outRep.pixelsWide / 24)
    let stepY = max(1, outRep.pixelsHigh / 24)
    for y in stride(from: 0, to: outRep.pixelsHigh, by: stepY) {
        for x in stride(from: 0, to: outRep.pixelsWide, by: stepX) {
            if let c = outRep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) {
                if c.redComponent < 0.96 || c.greenComponent < 0.96 || c.blueComponent < 0.96 {
                    nonWhite += 1
                }
            }
        }
    }
    guard nonWhite >= 6 else { fail("Rendered image looks blank: \(outURL.lastPathComponent)") }

    guard let jpeg = outRep.representation(using: .jpeg, properties: [.compressionFactor: 0.87]) else {
        fail("Failed encoding JPEG for \(outURL.lastPathComponent)")
    }
    do { try jpeg.write(to: outURL) }
    catch { fail("Failed writing \(outURL.path): \(error.localizedDescription)") }
}

// MARK: - Shared Manifest Structures (must mirror macos/Sources/PowerUpCourse.swift)

struct PowerUpCourseManifest: Codable {
    var courseID: String
    var title: String
    var titleZh: String
    var edition: String
    var units: [PowerUpUnitSummary]
}

struct PowerUpUnitSummary: Codable {
    var id: String
    var unitNumber: Int
    var title: String
    var titleZh: String
    var subtitleZh: String
    var literacyStage: String
    var coverImage: String?
    var folder: String?
    var available: Bool
    var lessonCount: Int
    var videoCount: Int
    var vocabPreview: [String]
}

struct PowerUpFlashcard: Codable {
    var id: String
    var number: Int
    var group: String
    var word: String
    var zh: String
    var image: String
    var audio: String?
    var audioStart: Double?
    var audioEnd: Double?
}

struct PowerUpHotspot: Codable {
    var id: String
    var labelEn: String
    var labelZh: String
    var x: Double
    var y: Double
    var radius: Double
    var isBonus: Bool? = nil
    var spokenEn: String? = nil
    var audio: String? = nil
    var audioStart: Double? = nil
    var audioEnd: Double? = nil
}

struct PowerUpAudioTrack: Codable {
    var id: String
    var titleEn: String
    var titleZh: String
    var file: String
    var scriptEn: String?
    var audioStart: Double? = nil
    var audioEnd: Double? = nil
}

struct PowerUpActivityItem: Codable {
    var id: String
    var promptEn: String
    var reviewEn: String? = nil
    var promptZh: String
    var image: String?
    var options: [String]
    var optionImages: [String]?
    var correctIndex: Int
    var feedbackZh: String
    var audioStart: Double? = nil
    var audioEnd: Double? = nil
}

struct PowerUpMatchPair: Codable {
    var id: String
    var leftEn: String
    var leftImage: String?
    var rightEn: String
    var rightImage: String?
}

struct PowerUpReadItem: Codable {
    var id: String
    var kind: String? = nil // "word" | "sentence"
    var sentenceEn: String
    var meaningZh: String
    var image: String?
    var audio: String?
    var audioStart: Double? = nil
    var audioEnd: Double? = nil
}

struct PowerUpSpellItem: Codable {
    var id: String
    var word: String
    var hintZh: String
    var sentenceFrameEn: String?
    var image: String?
    var audio: String?
    var audioStart: Double? = nil
    var audioEnd: Double? = nil
}

struct PowerUpSentenceItem: Codable {
    var id: String
    var sentenceEn: String
    var words: [String]
    var punctuation: String
    var hintZh: String
    var image: String?
    var audio: String?
    var audioStart: Double? = nil
    var audioEnd: Double? = nil
}

struct PowerUpReplyTurn: Codable, Equatable {
    var questionEn: String
    var sampleEn: String
    var audioStart: Double? = nil
    var audioEnd: Double? = nil
}

// Edges are percentages of the original page, measured from the top left.
struct PowerUpPageRegion: Codable, Equatable {
    var image: String
    var top: Double
    var bottom: Double
    var left: Double? = nil
    var right: Double? = nil
    var items: [String]? = nil

    var isValid: Bool {
        0 <= top && top < bottom && bottom <= 100 &&
        0 <= (left ?? 0) && (left ?? 0) < (right ?? 100) && (right ?? 100) <= 100
    }
}

struct PowerUpCard: Codable {
    var id: String
    var type: String
    var titleEn: String
    var titleZh: String
    var lilyGuideZh: String
    var videoFile: String? = nil
    var vttFile: String? = nil
    var altAudioTitleZh: String? = nil
    var altAudioFile: String? = nil
    var pageImages: [String]? = nil
    var audioTracks: [PowerUpAudioTrack]? = nil
    var hotspots: [PowerUpHotspot]? = nil
    var cardIDs: [String]? = nil
    var chantAudio: String? = nil
    var activityMode: String? = nil
    var referenceImage: String? = nil
    var activityAudio: String? = nil
    var activityAudio2: String? = nil
    var items: [PowerUpActivityItem]? = nil
    var pairs: [PowerUpMatchPair]? = nil
    var pictureOnlySide: String? = nil
    var multiPickTargetIDs: [String]? = nil
    var readItems: [PowerUpReadItem]? = nil
    var spellItems: [PowerUpSpellItem]? = nil
    var sentenceItems: [PowerUpSentenceItem]? = nil
    var speakingPromptsEn: [String]? = nil
    var replyTurns: [PowerUpReplyTurn]? = nil
    var missionAudio: String? = nil
    var printablePdf: String? = nil
    var previewImages: [String]? = nil
    var cloudStarterZh: String? = nil
    var paperGuideZh: String? = nil
    var paperImage: String? = nil
    var pageRegions: [PowerUpPageRegion]? = nil
    var wordChoices: [String]? = nil
}

struct PowerUpLesson: Codable {
    var id: String
    var order: Int
    var kind: String
    var badge: String
    var title: String
    var titleZh: String
    var pbPage: Int
    var abPage: Int
    var outcomeZh: String
    var lilyOpeningZh: String
    var cards: [PowerUpCard]
}

struct PowerUpUnit: Codable {
    var id: String
    var courseID: String
    var unitNumber: Int
    var title: String
    var titleZh: String
    var literacyStage: String
    var outcomesZh: [String]
    var keyPatterns: [String]
    var phonicsFocus: String
    var crossCurricularTopic: String
    var vocabulary: [PowerUpFlashcard]
    var lessons: [PowerUpLesson]
    var homeBookletPages: [String]
    var craftPdf: String?
    var craftPreviewImage: String?
}

// MARK: - Open Verified Official Archives

let pbPDFURL = sourceDir.appendingPathComponent("Power Up 第二版starter学生用书.pdf")
let abPDFURL = sourceDir.appendingPathComponent("Power Up 第二版starter练习册（学生课后练习书）.pdf")
let videoZip = sourceDir.appendingPathComponent("Power Up 第二版视频动画文件.zip")
let audioZip = sourceDir.appendingPathComponent("课堂音频压缩包，上课听力录音，课文朗读音频.zip")
let flashcardZip = sourceDir.appendingPathComponent("闪卡，单词卡压缩包，单词教具卡片，课堂认读游戏用.zip")
let craftZip = sourceDir.appendingPathComponent("手工练习工作表压缩包，课堂手工活动素材.zip")
let homeZip = sourceDir.appendingPathComponent("家庭小册子压缩包，课后家庭学习，亲子任务资料.zip")
let vocabWSZip = sourceDir.appendingPathComponent("词汇练习工作表压缩包.zip")
let lpWSZip = sourceDir.appendingPathComponent("语言专项练习，语法，句型专项练习题.zip")
let testZip = sourceDir.appendingPathComponent("单元测试试卷压缩包，单元检测，阶段测验题.zip")

guard let pbDoc = PDFDocument(url: pbPDFURL), let abDoc = PDFDocument(url: abPDFURL) else {
    fail("Cannot open official Pupil's Book or Activity Book PDF")
}
guard pbDoc.pageCount == 105, abDoc.pageCount == 105 else {
    fail("Unexpected PB/AB page counts: PB=\(pbDoc.pageCount), AB=\(abDoc.pageCount)")
}
let fcPDFData = unzipBytes(zip: flashcardZip, entry: "Flashcards and Wordcards/Power Up Second Edition 0_Flashcards.pdf")
guard let fcDoc = PDFDocument(data: fcPDFData) else { fail("Cannot open Flashcards PDF") }
let fcCrop = CGRect(x: 0.07, y: 0.16, width: 0.86, height: 0.69)

func renderFlashcards(_ range: ClosedRange<Int>, into cardsDir: URL) {
    for num in range {
        guard let page = fcDoc.page(at: num - 1) else { fail("Missing flashcard \(num)") }
        renderPDFPage(page, to: cardsDir.appendingPathComponent(String(format: "fc-%02d.jpg", num)), scale: 1.7, cropNorm: fcCrop)
    }
}

// The same printed page may support several different tasks. Assign the framing
// by stable card and item IDs, never by a lesson's current position.
let framingFile = repoRoot.appendingPathComponent("scripts/powerup-units/page-regions.json")
var framing = try JSONDecoder().decode([String: [PowerUpPageRegion]].self, from: Data(contentsOf: framingFile))

func applyFraming(to unit: inout PowerUpUnit) {
    for i in unit.lessons.indices {
        for j in unit.lessons[i].cards.indices {
            let card = unit.lessons[i].cards[j]
            guard let regions = framing.removeValue(forKey: card.id) else { continue }
            var paths = Set((card.pageImages ?? []) + (card.previewImages ?? []))
            if let page = card.referenceImage { paths.insert(page) }
            paths.formUnion((card.readItems ?? []).compactMap(\.image))
            paths.formUnion((card.sentenceItems ?? []).compactMap(\.image))
            for area in regions {
                guard area.isValid, paths.contains(area.image) else { fail("Wrong page region for \(card.id)") }
            }
            unit.lessons[i].cards[j].pageRegions = regions
        }
    }
}

func verifyUnit(_ unit: PowerUpUnit, in unitDir: URL) -> Int {
    func checkFile(_ rel: String?) {
        guard let rel, !rel.isEmpty else { return }
        let url = unitDir.appendingPathComponent(rel)
        guard fileManager.fileExists(atPath: url.path),
              let sz = (try? fileManager.attributesOfItem(atPath: url.path)[.size] as? Int), sz > 0 else {
            fail("Missing or empty asset in \(unit.id): \(rel)")
        }
    }
    func checkSlice(_ s: Double?, _ e: Double?, ctx: String) {
        if s == nil && e == nil { return }
        guard let s, let e, s >= 0, e > s else { fail("Invalid audio slice in \(ctx)") }
    }
    for v in unit.vocabulary { checkFile(v.image); checkFile(v.audio); checkSlice(v.audioStart, v.audioEnd, ctx: v.id) }
    for p in unit.homeBookletPages { checkFile(p) }
    checkFile(unit.craftPdf); checkFile(unit.craftPreviewImage)
    var cardCount = 0
    var cardIDs = Set<String>()
    var questionIDs = Set<String>()
    for lesson in unit.lessons {
        for card in lesson.cards {
            cardCount += 1
            guard cardIDs.insert(card.id).inserted else { fail("Duplicate step \(card.id)") }
            if let words = card.wordChoices {
                guard card.type == "rolePlayMission", ["bingo", "reviewWords"].contains(card.activityMode ?? ""),
                      (6...12).contains(words.count), Set(words).count == words.count,
                      !words.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
                    fail("Invalid six-word activity \(card.id)")
                }
            }
            if card.type == "pageExplore" && card.pageImages?.count != 1 {
                fail("Each tappable page needs its own hotspots: \(card.id)")
            }
            if card.type == "flashcardSpeak" {
                fail("Legacy duplicate flashcardSpeak card found in \(lesson.id): \(card.id)")
            }
            guard card.activityMode != "selfEval" else { fail("Retired self-evaluation in \(lesson.id)") }
            checkFile(card.videoFile); checkFile(card.vttFile); checkFile(card.altAudioFile)
            card.pageImages?.forEach { checkFile($0) }
            card.audioTracks?.forEach { t in checkFile(t.file); checkSlice(t.audioStart, t.audioEnd, ctx: t.id) }
            card.hotspots?.forEach { h in checkFile(h.audio); checkSlice(h.audioStart, h.audioEnd, ctx: h.id) }
            checkFile(card.chantAudio); checkFile(card.referenceImage); checkFile(card.paperImage)
            checkFile(card.activityAudio); checkFile(card.activityAudio2)
            card.items?.forEach { item in
                guard questionIDs.insert(item.id).inserted else { fail("Duplicate question \(item.id)") }
                if card.activityMode != "multiPick" {
                    guard item.options.indices.contains(item.correctIndex), item.options.count >= 2,
                          item.optionImages == nil || item.optionImages?.count == item.options.count,
                          !item.options.contains(where: { $0.contains("✓") && $0 != "✓" }),
                          (card.activityAudio == nil) == (item.audioStart == nil) else {
                        fail("Invalid answer or missing audio cut for \(item.id)")
                    }
                }
                checkFile(item.image)
                item.optionImages?.forEach { checkFile($0) }
                checkSlice(item.audioStart, item.audioEnd, ctx: item.id)
            }
            card.pairs?.forEach { pair in checkFile(pair.leftImage); checkFile(pair.rightImage) }
            card.readItems?.forEach { r in checkFile(r.image); checkFile(r.audio); checkSlice(r.audioStart, r.audioEnd, ctx: r.id) }
            card.spellItems?.forEach { s in checkFile(s.image); checkFile(s.audio); checkSlice(s.audioStart, s.audioEnd, ctx: s.id) }
            card.sentenceItems?.forEach { s in checkFile(s.image); checkFile(s.audio); checkSlice(s.audioStart, s.audioEnd, ctx: s.id) }
            var priorEnd = 0.0
            for turn in card.replyTurns ?? [] {
                checkSlice(turn.audioStart, turn.audioEnd, ctx: card.id)
                guard card.type == "rolePlayMission", !turn.questionEn.isEmpty, !turn.sampleEn.isEmpty,
                      (turn.audioStart == nil) == (card.missionAudio == nil),
                      (turn.audioStart ?? 0) >= priorEnd else { fail("Invalid question in \(card.id)") }
                priorEnd = turn.audioEnd ?? 0
            }
            checkFile(card.missionAudio); checkFile(card.printablePdf)
            card.previewImages?.forEach { checkFile($0) }
        }
    }
    return cardCount
}

// Paper activities use individual pages. Never export unrelated units or teacher keys.
func renderSupplement(_ data: Data, names: [String], into directory: URL, clockwise: Bool = false) {
    guard let document = PDFDocument(data: data), document.pageCount == names.count else {
        fail("Unexpected page count for \(names)")
    }
    for (index, name) in names.enumerated() {
        guard let page = document.page(at: index) else { fail("Missing worksheet \(name)") }
        renderPDFPage(page, to: directory.appendingPathComponent("pages/\(name).jpg"), clockwise: clockwise)
        savePrintable(document, pages: [index], name: name, into: directory)
    }
}

func savePrintable(_ source: PDFDocument, pages: [Int], name: String, into directory: URL) {
    let subset = PDFDocument()
    for index in pages {
        guard let page = source.page(at: index)?.copy() as? PDFPage else { fail("Missing page for \(name)") }
        subset.insert(page, at: subset.pageCount)
    }
    let docs = directory.appendingPathComponent("docs")
    ensureDir(docs)
    guard subset.write(to: docs.appendingPathComponent("\(name).pdf")) else { fail("Cannot save \(name)") }
}

// Normalized crop coordinates refer to the printed page, measured from the top left.
func renderDetails(_ document: PDFDocument, page index: Int, into directory: URL,
                   prefix: String, regions: [CGRect]) {
    guard let page = document.page(at: index) else { fail("Missing page for \(prefix)") }
    for (n, region) in regions.enumerated() {
        renderPDFPage(page, to: directory.appendingPathComponent("\(prefix)-\(n + 1).jpg"),
                      scale: 2.6, cropNorm: region)
    }
}

// The end-of-film questions refer to the film, often showing different people
// and actions from the next book exercise. These instants are inside the two
// questions, before the countdown and answers, in the local second edition.
@MainActor func exportFilmQuestions(_ unit: inout PowerUpUnit, into directory: URL) async throws {
    let scenes: [Int: (String, [Int])] = [
        1: ("tree-video", [136, 151]), 2: ("school-video-colours", [170, 192]),
        3: ("u03-l08-c2", [155, 180]), 4: ("u04-l08-c2", [158, 177]),
        5: ("u05-l08-c2", [155, 173]), 6: ("u06-l08-video-q", [123, 147]),
        7: ("u07-l08-vq", [127, 144]), 8: ("u08-l08-video-q", [136, 153]),
        9: ("u09-l08-c2", [124, 149])
    ]
    guard let (id, seconds) = scenes[unit.unitNumber],
          let lesson = unit.lessons.firstIndex(where: { $0.cards.contains { $0.id == id } }),
          let step = unit.lessons[lesson].cards.firstIndex(where: { $0.id == id }),
          step > 0, let file = unit.lessons[lesson].cards[step - 1].videoFile,
          file == "videos/u\(unit.unitNumber)-05-clil.mp4",
          var questions = unit.lessons[lesson].cards[step].items, questions.count == seconds.count
    else { fail("Mismatched end-of-film questions in \(unit.id)") }
    let generator = AVAssetImageGenerator(asset: AVURLAsset(url: directory.appendingPathComponent(file)))
    generator.maximumSize = CGSize(width: 1280, height: 720)
    generator.appliesPreferredTrackTransform = true
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = .zero
    for i in questions.indices {
        let time = CMTime(seconds: Double(seconds[i]), preferredTimescale: 600)
        let frame = try await generator.image(at: time).image
        guard let data = NSBitmapImageRep(cgImage: frame).representation(using: .jpeg, properties: [.compressionFactor: 0.94])
        else { fail("Cannot render question \(questions[i].id)") }
        let path = "cards/film-question-\(i + 1).jpg"
        try data.write(to: directory.appendingPathComponent(path), options: .atomic)
        questions[i].image = path
    }
    unit.lessons[lesson].cards[step].referenceImage = nil
    unit.lessons[lesson].cards[step].items = questions
}

typealias Clip = (start: Double, end: Double)

// Each question has an independent ID, even if two parts use the same recording.
func question(_ id: String, _ english: String, _ chinese: String, choices: [String], answer: String,
              feedback: String, image: String? = nil, optionImages: [String]? = nil,
              clip: Clip? = nil) -> PowerUpActivityItem {
    guard let index = choices.firstIndex(of: answer) else { fail("No matching option for \(id)") }
    return PowerUpActivityItem(id: id, promptEn: english, promptZh: chinese, image: image, options: choices,
                               optionImages: optionImages, correctIndex: index, feedbackZh: feedback,
                               audioStart: clip?.start, audioEnd: clip?.end)
}

let numbers = ["1", "2", "3", "4", "5", "6"]

func activity(_ id: String, _ english: String, _ chinese: String, guide: String, page: String,
              mode: String = "chooseNumber", track: String? = nil, printable: Bool = false,
              printablePdf: String? = nil,
              items: [PowerUpActivityItem]) -> PowerUpCard {
    PowerUpCard(id: id, type: "officialActivity", titleEn: english, titleZh: chinese, lilyGuideZh: guide,
                activityMode: mode, referenceImage: "pages/\(page).jpg",
                activityAudio: track.map { "audio/\($0).mp3" }, items: items,
                printablePdf: printablePdf ?? (printable ? "docs/\(page).pdf" : nil))
}

func practice(_ id: String, _ text: String, _ meaning: String, _ image: String? = nil,
              word: Bool = false, track: String? = nil, clip: Clip? = nil) -> PowerUpReadItem {
    PowerUpReadItem(id: id, kind: word ? "word" : "sentence", sentenceEn: text, meaningZh: meaning,
                    image: image, audio: track.map { "audio/\($0).mp3" }, audioStart: clip?.start, audioEnd: clip?.end)
}

func point(_ id: String, _ text: String, _ meaning: String, _ x: Double, _ y: Double,
           track: String? = nil, clip: Clip? = nil) -> PowerUpHotspot {
    PowerUpHotspot(id: id, labelEn: text, labelZh: meaning, x: x, y: y, radius: 0.075,
                   spokenEn: text, audio: track.map { "audio/\($0).mp3" }, audioStart: clip?.start, audioEnd: clip?.end)
}

func recording(_ file: String, _ title: String, id: String? = nil, clip: Clip? = nil) -> PowerUpAudioTrack {
    PowerUpAudioTrack(id: id ?? file, titleEn: file.uppercased(), titleZh: title, file: "audio/\(file).mp3",
                      scriptEn: nil, audioStart: clip?.start, audioEnd: clip?.end)
}

func speakAbout(_ id: String, _ english: String, _ chinese: String, guide: String,
                page: String, prompts: [String], paper: String, previews: [String]? = nil) -> PowerUpCard {
    PowerUpCard(id: id, type: "rolePlayMission", titleEn: english, titleZh: chinese, lilyGuideZh: guide,
                referenceImage: previews == nil ? nil : "pages/\(page).jpg", speakingPromptsEn: prompts, printablePdf: "docs/\(page).pdf",
                previewImages: previews ?? ["pages/\(page).jpg"], paperGuideZh: paper)
}

// MARK: - Export UNIT 0 (Hello, PB/AB p.4–7)

print("Importing Power Up 0 -> \(outputDir.path)")
let u0Dir = outputDir.appendingPathComponent("unit-00", isDirectory: true)
let u0Pages = u0Dir.appendingPathComponent("pages", isDirectory: true)
let u0Cards = u0Dir.appendingPathComponent("cards", isDirectory: true)
let u0Videos = u0Dir.appendingPathComponent("videos", isDirectory: true)
let u0Audio = u0Dir.appendingPathComponent("audio", isDirectory: true)
for d in [outputDir, u0Dir, u0Pages, u0Cards, u0Videos, u0Audio] { ensureDir(d) }

for p in 4...7 {
    guard let pbPage = pbDoc.page(at: p), let abPage = abDoc.page(at: p) else { fail("Missing Unit 0 page \(p)") }
    let tag = String(format: "%02d", p)
    renderPDFPage(pbPage, to: u0Pages.appendingPathComponent("pb-\(tag).jpg"), scale: 1.9)
    renderPDFPage(abPage, to: u0Pages.appendingPathComponent("ab-\(tag).jpg"), scale: 1.9)
}
renderFlashcards(1...25, into: u0Cards)

let u0VideoMap: [(String, String)] = [
    ("Unit 0/Power Up Second Edition 0_Chant 1 Page 5_video", "u0-01-objects"),
    ("Unit 0/Power Up Second Edition 0_Chant 2 Page 6_video", "u0-02-numbers"),
    ("Unit 0/Power Up Second Edition 0_Chant 3 Page 7_video", "u0-03-colours"),
]
for (src, dst) in u0VideoMap {
    try! unzipBytes(zip: videoZip, entry: "\(src).mp4").write(to: u0Videos.appendingPathComponent("\(dst).mp4"))
    try! unzipBytes(zip: videoZip, entry: "\(src).vtt").write(to: u0Videos.appendingPathComponent("\(dst).vtt"))
}
for n in 1...7 {
    let t = String(format: "0.%02d", n)
    try! unzipBytes(zip: audioZip, entry: "Class Audio/Pupil's Book audio/Power Up Second Edition 0_Unit 0_Class Audio_\(t).mp3")
        .write(to: u0Audio.appendingPathComponent("pb-\(t).mp3"))
}
for n in 1...3 {
    let t = String(format: "0.%02d", n)
    try! unzipBytes(zip: audioZip, entry: "Class Audio/Activity Book audio/Power Up Second Edition 0_Unit 0_Class Audio_\(t).mp3")
        .write(to: u0Audio.appendingPathComponent("ab-\(t).mp3"))
}

// Note: Only words with a verified isolated single-word official clip carry `audio + [start, end]`.
// Others keep `audio = nil` so the app's offline British English speaker pronounces ONLY that exact word!
let unit0Vocab: [PowerUpFlashcard] = [
    PowerUpFlashcard(id: "fc-21", number: 21, group: "objects", word: "bird", zh: "小鸟", image: "cards/fc-21.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-22", number: 22, group: "objects", word: "boat", zh: "小船", image: "cards/fc-22.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-23", number: 23, group: "objects", word: "book", zh: "书本", image: "cards/fc-23.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-24", number: 24, group: "objects", word: "bus", zh: "公交车", image: "cards/fc-24.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-25", number: 25, group: "objects", word: "cat", zh: "小猫", image: "cards/fc-25.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    // Numbers 1–6 (exact isolated adult British voice slices in PB 0.04)
    PowerUpFlashcard(id: "fc-07", number: 7, group: "numbers", word: "one", zh: "一", image: "cards/fc-07.jpg", audio: "audio/pb-0.04.mp3", audioStart: 0.85, audioEnd: 2.00),
    PowerUpFlashcard(id: "fc-08", number: 8, group: "numbers", word: "two", zh: "二", image: "cards/fc-08.jpg", audio: "audio/pb-0.04.mp3", audioStart: 3.55, audioEnd: 4.70),
    PowerUpFlashcard(id: "fc-09", number: 9, group: "numbers", word: "three", zh: "三", image: "cards/fc-09.jpg", audio: "audio/pb-0.04.mp3", audioStart: 6.25, audioEnd: 7.50),
    PowerUpFlashcard(id: "fc-10", number: 10, group: "numbers", word: "four", zh: "四", image: "cards/fc-10.jpg", audio: "audio/pb-0.04.mp3", audioStart: 9.15, audioEnd: 10.30),
    PowerUpFlashcard(id: "fc-11", number: 11, group: "numbers", word: "five", zh: "五", image: "cards/fc-11.jpg", audio: "audio/pb-0.04.mp3", audioStart: 11.95, audioEnd: 13.05),
    PowerUpFlashcard(id: "fc-12", number: 12, group: "numbers", word: "six", zh: "六", image: "cards/fc-12.jpg", audio: "audio/pb-0.04.mp3", audioStart: 14.65, audioEnd: 15.85),
    // Colours
    PowerUpFlashcard(id: "fc-01", number: 1, group: "colours", word: "blue", zh: "蓝色", image: "cards/fc-01.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-02", number: 2, group: "colours", word: "red", zh: "红色", image: "cards/fc-02.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-03", number: 3, group: "colours", word: "green", zh: "绿色", image: "cards/fc-03.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-04", number: 4, group: "colours", word: "yellow", zh: "黄色", image: "cards/fc-04.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-05", number: 5, group: "colours", word: "orange", zh: "橙色", image: "cards/fc-05.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-06", number: 6, group: "colours", word: "purple", zh: "紫色", image: "cards/fc-06.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    // Characters
    PowerUpFlashcard(id: "fc-13", number: 13, group: "character", word: "Jim", zh: "吉姆", image: "cards/fc-13.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-14", number: 14, group: "character", word: "Jenny", zh: "珍妮", image: "cards/fc-14.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-17", number: 17, group: "character", word: "Mum", zh: "妈妈（弗兰德利太太）", image: "cards/fc-17.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-18", number: 18, group: "character", word: "Dad", zh: "爸爸（弗兰德利先生）", image: "cards/fc-18.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-19", number: 19, group: "character", word: "Cameron", zh: "小橘猫卡梅隆", image: "cards/fc-19.jpg", audio: nil, audioStart: nil, audioEnd: nil),
]

savePrintable(abDoc, pages: [5], name: "ab-05", into: u0Dir)
// AB 7 shows an orange cat. The generic cat flashcard is grey.
renderDetails(pbDoc, page: 5, into: u0Cards, prefix: "orange-cat",
              regions: [CGRect(x: 0.316, y: 0.395, width: 0.112, height: 0.067)])
renderDetails(pbDoc, page: 6, into: u0Cards, prefix: "cats",
              regions: [0.162, 0.44, 0.716, 0.302, 0.574, 0.837].enumerated().map { i, center in
                  CGRect(x: center - 0.094, y: i < 3 ? 0.565 : 0.687, width: 0.188, height: 0.156)
              })
renderDetails(abDoc, page: 6, into: u0Cards, prefix: "dots",
              regions: (0..<6).map { CGRect(x: 0.094 + Double($0) * 0.1425, y: 0.257, width: 0.13, height: 0.172) })

let soundCues: [(String, String, Clip)] = [
    ("bus", "公交车", (0.8, 10.2)), ("bird", "小鸟", (12.0, 17.5)), ("cat", "小猫", (19.3, 22.9)),
    ("book", "翻书", (24.6, 30.5)), ("boat", "船", (31.7, 38.9))
]
let soundGame = activity("hello-sounds", "Listen and point · PB 5", "听声音找物品",
    guide: "听一听，找出发出声音的东西。", page: "pb-05", mode: "listenAndFind", track: "pb-0.02",
    items: soundCues.enumerated().map { i, cue in
        question("sound-\(i)", "Sound \(i + 1)", "你听到了什么？",
                 choices: ["bird", "bus", "boat", "book", "cat"], answer: cue.0, feedback: "听出来了，是\(cue.1)的声音。",
                 optionImages: [21, 24, 22, 23, 25].map { "cards/fc-\($0).jpg" }, clip: cue.2)
    })

let numberPage = PowerUpCard(
    id: "hello-numbers", type: "pageExplore", titleEn: "Listen, point and say · PB 6", titleZh: "数字气球",
    lilyGuideZh: "从一数到六，再点气球跟着读。", pageImages: ["pages/pb-06.jpg"],
    audioTracks: [recording("pb-0.04", "听一到六"), recording("pb-0.05", "跟唱数猫歌")],
    hotspots: unit0Vocab.filter { $0.group == "numbers" }.enumerated().map { i, number in
        PowerUpHotspot(id: "balloon-\(i)", labelEn: number.word, labelZh: number.zh,
                       x: [0.217, 0.50, 0.796][i % 3], y: i < 3 ? 0.201 : 0.398, radius: 0.10,
                       spokenEn: number.word, audio: number.audio, audioStart: number.audioStart, audioEnd: number.audioEnd)
    })
let countCats = activity("hello-cats", "Count and match · PB 6", "数小猫，找数字",
    guide: "看看放大的小图，数数有几只猫，再找出相应的数字。", page: "pb-06", mode: "pictureMatch",
    items: [3, 6, 4, 1, 5, 2].enumerated().map { i, count in
        question("cats-\(i)", "How many cats?", i == 0 ? "例题 · 鱼缸旁边有几只猫？" : "小图里有几只猫？",
                 choices: numbers, answer: String(count), feedback: "数对了，有 \(count) 只！", image: "cards/cats-\(i + 1).jpg")
    })
let countDots = activity("hello-dots", "Match and say · AB 6", "数圆点，读数字",
    guide: "数一数小卡片上的圆点，选好数字再用英语读出来。", page: "ab-06", mode: "pictureMatch",
    items: [2, 1, 3, 5, 6, 4].enumerated().map { i, count in
        question("dots-\(i)", "How many dots?", count == 1 ? "例题 · 卡片上有几个点？" : "卡片上有几个点？",
                 choices: numbers, answer: String(count), feedback: "数对了，有 \(count) 个圆点！", image: "cards/dots-\(i + 1).jpg")
    })

// AB 5. The oar, the bus and the tail on the next picture overlap rectangular crops.
// Trace the spaces between pictures on a 714 × 900 reference page. The printable stays intact.
guard let catPage = abDoc.page(at: 5) else { fail("Missing AB 5") }
let catRegions: [[(CGFloat, CGFloat)]] = [
    [(47, 101), (386, 101), (386, 338), (343, 385), (47, 385)],
    [(10, 407), (350, 407), (365, 438), (364, 527), (440, 539), (440, 652), (10, 652)],
    [(342, 389), (414, 263), (701, 263), (701, 560), (445, 560), (357, 496), (355, 415)],
    [(342, 730), (438, 641), (443, 596), (692, 596), (692, 850), (342, 850)]
]
for (i, corners) in catRegions.enumerated() {
    let path = corners.map { CGPoint(x: $0.0 / 714, y: $0.1 / 900) }
    let border = CGMutablePath()
    border.addLines(between: path)
    renderPDFPage(catPage, to: u0Cards.appendingPathComponent("cat-scene-\(i + 1).jpg"),
                  scale: 2.6, cropNorm: border.boundingBoxOfPath, outline: path)
}
let catPartners = ["bus", "boat", "bird", "book"]
let catGame = PowerUpCard(
    id: "hello-draw", type: "officialActivity", titleEn: "A cat and …", titleZh: "小猫的伙伴",
    lilyGuideZh: "听一句，点出对应的图，再跟着读一遍。", activityMode: "listenAndSay", referenceImage: "pages/ab-05.jpg",
    items: catPartners.enumerated().map { i, partner in
        question("hello-draw-p\(i)", "A cat and a \(partner).", "小猫和谁在一起？",
                 choices: catPartners, answer: partner, feedback: "选对了，跟着读一读。",
                 optionImages: (1...4).map { "cards/cat-scene-\($0).jpg" })
    },
    printablePdf: "docs/ab-05.pdf", paperGuideZh: "沿虚线描出小猫身边的物品，再说说每幅图里有什么。"
)

let unit0Lessons: [PowerUpLesson] = [
    // Unit 0 · L01: Hello! Meet the Friendly family (PB p.4 / AB p.4)
    PowerUpLesson(
        id: "u00-l01", order: 1, kind: "hello", badge: "Hello · Lesson 1",
        title: "Hello! Meet the Friendly Family", titleZh: "打招呼", pbPage: 4, abPage: 4,
        outcomeZh: "会问候、介绍自己和道别，能指认吉姆一家。",
        lilyOpeningZh: "欢迎登船！先点画面里的人物听他们用英文打招呼，再依次完成词句朗读、单词拼写和句型拼装！",
        cards: [
            PowerUpCard(
                id: "u00-l01-c1", type: "pageExplore",
                titleEn: "Listen and point (PB p.4)", titleZh: "点图听英文 · 认识水上咖啡船一家",
                lilyGuideZh: "点击画面上的人物或公交车，会直接用英文读出他们的台词，点麦克风就能马上跟着读！",
                pageImages: ["pages/pb-04.jpg"],
                audioTracks: [
                    // Trimmed past the seagull/violin/bus-engine preamble while preserving Cameron's outro purr!
                    PowerUpAudioTrack(id: "pb-0.01", titleEn: "0.01 Hello dialogue (trimmed)", titleZh: "听完整问候对话", file: "audio/pb-0.01.mp3", scriptEn: "Hello! Hello! Hello, Mum. Hello, Jim. Hello, Dad. Hello, Jenny. Hello. I'm Cameron.", audioStart: 17.50, audioEnd: 42.00)
                ],
                hotspots: [
                    PowerUpHotspot(id: "u0-bus", labelEn: "Hello!", labelZh: "公交车司机", x: 0.25, y: 0.64, radius: 0.10, isBonus: false, spokenEn: "Hello!", audio: "audio/pb-0.01.mp3", audioStart: 17.50, audioEnd: 18.65),
                    PowerUpHotspot(id: "u0-jenny", labelEn: "Jenny · Hello, Dad!", labelZh: "珍妮：你好，爸爸！", x: 0.45, y: 0.75, radius: 0.08, isBonus: false, spokenEn: "Hello, Dad!", audio: "audio/pb-0.01.mp3", audioStart: 27.90, audioEnd: 29.50),
                    PowerUpHotspot(id: "u0-jim", labelEn: "Jim · Hello, Mum!", labelZh: "吉姆：你好，妈妈！", x: 0.61, y: 0.75, radius: 0.08, isBonus: false, spokenEn: "Hello, Mum!", audio: "audio/pb-0.01.mp3", audioStart: 23.62, audioEnd: 25.31),
                ]
            ),
            PowerUpCard(
                id: "hello-boat", type: "pageExplore", titleEn: "On the boat · PB 5", titleZh: "听听船上的回应",
                lilyGuideZh: "爸爸妈妈在船上！找找谁在回应吉姆和珍妮，再找找小猫。",
                pageImages: ["pages/pb-05.jpg"],
                audioTracks: [recording("pb-0.01", "从头听问候", clip: (17.5, 42.0))],
                hotspots: [
                    point("u0-parents", "Hello, Jim!", "妈妈回应吉姆", 0.40, 0.69, track: "pb-0.01", clip: (25.37, 27.04)),
                    point("u0-dad", "Hello, Jenny!", "爸爸回应珍妮", 0.245, 0.648, track: "pb-0.01", clip: (30.15, 32.05)),
                    point("u0-cameron", "Hello. I'm Cameron.", "卡梅隆", 0.364, 0.43, track: "pb-0.01", clip: (36.9, 40.55))
                ]
            ),
            PowerUpCard(
                id: "hello-names", type: "pageExplore", titleEn: "Point and say · AB 4", titleZh: "指一指，说出名字",
                lilyGuideZh: "先说一说四个人的名字，再点头像听听看。", pageImages: ["pages/ab-04.jpg"],
                hotspots: [
                    point("name-jim", "Jim", "吉姆", 0.28, 0.39), point("name-jenny", "Jenny", "珍妮", 0.72, 0.39),
                    point("name-mum", "Mum", "妈妈", 0.28, 0.73), point("name-dad", "Dad", "爸爸", 0.72, 0.73)
                ]
            ),
            PowerUpCard(
                id: "u00-l01-c2", type: "readAloud",
                titleEn: "Read & Speak · Characters & Greetings", titleZh: "词句朗读 · 主角名与问候句",
                lilyGuideZh: "从主角名字到问候句子一步步读！每张卡片只播这一词或这一句的清晰英文，再按麦克风大声读出来。",
                readItems: [
                    PowerUpReadItem(id: "u0-w-jim", kind: "word", sentenceEn: "Jim", meaningZh: "吉姆", image: "cards/fc-13.jpg", audio: nil, audioStart: nil, audioEnd: nil),
                    PowerUpReadItem(id: "u0-w-jenny", kind: "word", sentenceEn: "Jenny", meaningZh: "珍妮", image: "cards/fc-14.jpg", audio: nil, audioStart: nil, audioEnd: nil),
                    PowerUpReadItem(id: "u0-w-mum", kind: "word", sentenceEn: "Mum", meaningZh: "妈妈", image: "cards/fc-17.jpg", audio: nil, audioStart: nil, audioEnd: nil),
                    PowerUpReadItem(id: "u0-w-dad", kind: "word", sentenceEn: "Dad", meaningZh: "爸爸", image: "cards/fc-18.jpg", audio: nil, audioStart: nil, audioEnd: nil),
                    PowerUpReadItem(id: "u0-w-cameron", kind: "word", sentenceEn: "Cameron", meaningZh: "卡梅隆（小橘猫）", image: "cards/fc-19.jpg", audio: nil, audioStart: nil, audioEnd: nil),
                    PowerUpReadItem(id: "u0-r1", kind: "sentence", sentenceEn: "Hello, Mum.", meaningZh: "你好，妈妈。", image: "cards/fc-17.jpg", audio: "audio/pb-0.01.mp3", audioStart: 23.62, audioEnd: 25.31),
                    PowerUpReadItem(id: "u0-r2", kind: "sentence", sentenceEn: "Hello, Dad.", meaningZh: "你好，爸爸。", image: "cards/fc-18.jpg", audio: "audio/pb-0.01.mp3", audioStart: 27.90, audioEnd: 29.50),
                    PowerUpReadItem(id: "u0-r3", kind: "sentence", sentenceEn: "Hello. I'm Cameron.", meaningZh: "你好，我是卡梅隆。", image: "cards/fc-19.jpg", audio: "audio/pb-0.01.mp3", audioStart: 36.90, audioEnd: 40.55),
                    practice("hello-bye", "Goodbye!", "挥挥手说再见！", "pages/ab-04.jpg"),
                ]
            ),
            PowerUpCard(
                id: "u00-l01-c3", type: "wordSpell",
                titleEn: "Spell the Hello words", titleZh: "主动拼词 · 拼出问候与家人词",
                lilyGuideZh: "先听清晰英文发音，再点字母块或直接敲键盘把词拼出来！",
                spellItems: [
                    PowerUpSpellItem(id: "sp-u0-hello", word: "hello", hintZh: "见面打招呼说「你好」（5 个字母）", sentenceFrameEn: "____, Mum!", image: "cards/fc-19.jpg", audio: "audio/pb-0.01.mp3", audioStart: 17.50, audioEnd: 18.65),
                    PowerUpSpellItem(id: "sp-u0-mum", word: "mum", hintZh: "温柔的妈妈（3 个字母）", sentenceFrameEn: "Hello, ____.", image: "cards/fc-17.jpg", audio: nil, audioStart: nil, audioEnd: nil),
                    PowerUpSpellItem(id: "sp-u0-dad", word: "dad", hintZh: "慈爱的爸爸（3 个字母）", sentenceFrameEn: "Hello, ____.", image: "cards/fc-18.jpg", audio: nil, audioStart: nil, audioEnd: nil),
                    PowerUpSpellItem(id: "sp-u0-jim", word: "Jim", hintZh: "戴绿框眼镜的吉姆（3 个字母）", sentenceFrameEn: "Hello, I'm ____.", image: "cards/fc-13.jpg", audio: nil, audioStart: nil, audioEnd: nil),
                ]
            ),
            PowerUpCard(
                id: "u00-l01-c4", type: "sentenceBuild",
                titleEn: "Build & Read greetings", titleZh: "句型拼装 · 组出自我介绍句",
                lilyGuideZh: "把打乱的英文词块按顺序排好，也可以切到键盘直接写完整句，拼好后大声读出来！",
                sentenceItems: [
                    PowerUpSentenceItem(id: "u0-s1", sentenceEn: "Hello, I'm Jim.", words: ["Hello,", "I'm", "Jim"], punctuation: ".", hintZh: "打招呼说「你好，我是吉姆。」", image: "cards/fc-13.jpg", audio: nil, audioStart: nil, audioEnd: nil),
                    PowerUpSentenceItem(id: "u0-s2", sentenceEn: "Hello, I'm Jenny.", words: ["Hello,", "I'm", "Jenny"], punctuation: ".", hintZh: "打招呼说「你好，我是珍妮。」", image: "cards/fc-14.jpg", audio: nil, audioStart: nil, audioEnd: nil),
                    PowerUpSentenceItem(id: "u0-s3", sentenceEn: "Hello, I'm Cameron.", words: ["Hello,", "I'm", "Cameron"], punctuation: ".", hintZh: "打招呼说「你好，我是卡梅隆。」", image: "cards/fc-19.jpg", audio: "audio/pb-0.01.mp3", audioStart: 36.90, audioEnd: 40.55),
                ]
            )
        ]
    ),

    // Unit 0 · L02: Everyday objects & animals (PB p.5 / AB p.5)
    PowerUpLesson(
        id: "u00-l02", order: 2, kind: "vocabulary1", badge: "Hello · Lesson 2",
        title: "Bird, boat, book, bus, cat", titleZh: "身边的物品和动物", pbPage: 5, abPage: 5,
        outcomeZh: "看动画学韵律、点图听读 5 个高频词、完成词句朗读、拼写与造句。",
        lilyOpeningZh: "跟着节奏拍手，找找巴士、小鸟、小船、书和小猫。",
        cards: [
            PowerUpCard(
                id: "u00-l02-c1", type: "videoPlayer",
                titleEn: "Hello Chant 1 Animation (PB p.5)", titleZh: "韵律动画 1 · Bus, bird, boat, book, cat",
                lilyGuideZh: "一起拍手，念到小猫时学一声喵呜！",
                videoFile: "videos/u0-01-objects.mp4", vttFile: "videos/u0-01-objects.vtt",
                altAudioTitleZh: "纯音频韵律 (0.03)", altAudioFile: "audio/pb-0.03.mp3"
            ),
            PowerUpCard(
                id: "u00-l02-c2", type: "pageExplore",
                titleEn: "Listen and point (PB p.5)", titleZh: "点图听读 · 5 个高频词与真实音效",
                lilyGuideZh: "点圆圈听物品的英文名字，再听原声猜猜是什么声音。",
                pageImages: ["pages/pb-05.jpg"],
                audioTracks: [
                    PowerUpAudioTrack(id: "pb-0.02", titleEn: "0.02 Sound effects", titleZh: "听 5 种真实音效", file: "audio/pb-0.02.mp3", scriptEn: "[bus, bird, cat, book, boat]"),
                    PowerUpAudioTrack(id: "pb-0.03", titleEn: "0.03 Chant", titleZh: "听完整韵律", file: "audio/pb-0.03.mp3", scriptEn: "A bus, a bird, a boat, a book, a cat, a cat, a cat!")
                ],
                hotspots: [
                    PowerUpHotspot(id: "u0p5-bird", labelEn: "bird", labelZh: "小鸟", x: 0.15, y: 0.16, radius: 0.08, spokenEn: "a bird"),
                    PowerUpHotspot(id: "u0p5-bus", labelEn: "bus", labelZh: "公交车", x: 0.32, y: 0.16, radius: 0.08, spokenEn: "a bus"),
                    PowerUpHotspot(id: "u0p5-boat", labelEn: "boat", labelZh: "小船", x: 0.49, y: 0.16, radius: 0.08, spokenEn: "a boat"),
                    PowerUpHotspot(id: "u0p5-book", labelEn: "book", labelZh: "书本", x: 0.66, y: 0.16, radius: 0.08, spokenEn: "a book"),
                    PowerUpHotspot(id: "u0p5-cat", labelEn: "cat", labelZh: "小猫", x: 0.83, y: 0.16, radius: 0.08, spokenEn: "a cat"),
                ]
            ),
            soundGame,
            catGame,
            PowerUpCard(
                id: "u00-l02-c3", type: "readAloud",
                titleEn: "Read & Speak · 5 Hello Words", titleZh: "词句朗读 · 读准 5 个词和句型",
                lilyGuideZh: "先听清晰单词示范再跟着大声读，接着挑战读出完整的 It's a ... 句子！",
                readItems: [
                    PowerUpReadItem(id: "u0-o-bus", kind: "word", sentenceEn: "bus", meaningZh: "公交车", image: "cards/fc-24.jpg", audio: nil),
                    PowerUpReadItem(id: "u0-o-cat", kind: "word", sentenceEn: "cat", meaningZh: "小猫", image: "cards/fc-25.jpg", audio: nil),
                    PowerUpReadItem(id: "u0-o-bird", kind: "word", sentenceEn: "bird", meaningZh: "小鸟", image: "cards/fc-21.jpg", audio: nil),
                    PowerUpReadItem(id: "u0-o-boat", kind: "word", sentenceEn: "boat", meaningZh: "小船", image: "cards/fc-22.jpg", audio: nil),
                    PowerUpReadItem(id: "u0-o-book", kind: "word", sentenceEn: "book", meaningZh: "书本", image: "cards/fc-23.jpg", audio: nil),
                    PowerUpReadItem(id: "u0-os-1", kind: "sentence", sentenceEn: "It's a bus.", meaningZh: "这是一辆公交车。", image: "cards/fc-24.jpg", audio: nil),
                    PowerUpReadItem(id: "u0-os-2", kind: "sentence", sentenceEn: "It's a cat.", meaningZh: "这是一只小猫。", image: "cards/fc-25.jpg", audio: nil),
                    practice("hello-what", "What's this?", "这是什么？", "pages/pb-05.jpg"),
                    practice("hello-yes", "Yes.", "是的。"),
                    practice("hello-no", "No.", "不是。"),
                ]
            ),
            PowerUpCard(
                id: "u00-l02-c4", type: "wordSpell",
                titleEn: "Spell the 5 Hello words", titleZh: "主动拼词 · 拼写 5 个高频词",
                lilyGuideZh: "看图卡、听清晰单词读音，点字母块或敲键盘把 5 个词拼出来！",
                spellItems: [
                    PowerUpSpellItem(id: "sp-u0-bus", word: "bus", hintZh: "马路上载着小朋友的公交车（3 个字母）", sentenceFrameEn: "It's a ____.", image: "cards/fc-24.jpg", audio: nil),
                    PowerUpSpellItem(id: "sp-u0-cat", word: "cat", hintZh: "会喵喵叫的可爱小猫（3 个字母）", sentenceFrameEn: "It's a ____.", image: "cards/fc-25.jpg", audio: nil),
                    PowerUpSpellItem(id: "sp-u0-bird", word: "bird", hintZh: "会在天空飞翔的小鸟（4 个字母）", sentenceFrameEn: "It's a ____.", image: "cards/fc-21.jpg", audio: nil),
                    PowerUpSpellItem(id: "sp-u0-boat", word: "boat", hintZh: "浮在水面上的小船（4 个字母）", sentenceFrameEn: "It's a ____.", image: "cards/fc-22.jpg", audio: nil),
                    PowerUpSpellItem(id: "sp-u0-book", word: "book", hintZh: "可以翻页看故事的书本（4 个字母）", sentenceFrameEn: "It's a ____.", image: "cards/fc-23.jpg", audio: nil),
                ]
            ),
            PowerUpCard(
                id: "u00-l02-c5", type: "sentenceBuild",
                titleEn: "Build & Read · It's a ...", titleZh: "句型拼装 · 介绍身边物品",
                lilyGuideZh: "把词块排成完整英文句，也可以切换键盘直接写整句，拼完后读出来！",
                sentenceItems: [
                    PowerUpSentenceItem(id: "sb-u0-1", sentenceEn: "It's a bus.", words: ["It's", "a", "bus"], punctuation: ".", hintZh: "表达「这是一辆公交车。」", image: "cards/fc-24.jpg", audio: nil),
                    PowerUpSentenceItem(id: "sb-u0-2", sentenceEn: "It's a cat.", words: ["It's", "a", "cat"], punctuation: ".", hintZh: "表达「这是一只小猫。」", image: "cards/fc-25.jpg", audio: nil),
                    PowerUpSentenceItem(id: "sb-u0-3", sentenceEn: "This is a book.", words: ["This", "is", "a", "book"], punctuation: ".", hintZh: "表达「这是一本书。」", image: "cards/fc-23.jpg", audio: nil),
                ]
            )
        ]
    ),

    // Unit 0 · L03: Numbers 1–6 (PB p.6 / AB p.6)
    PowerUpLesson(
        id: "u00-l03", order: 3, kind: "numbers", badge: "Hello · Lesson 3",
        title: "Numbers 1–6", titleZh: "数字 1–6", pbPage: 6, abPage: 6,
        outcomeZh: "数到六，说出物品的数量，练习数字的拼读。",
        lilyOpeningZh: "伸出手指，跟着动画数数有几只小猫。",
        cards: [
            PowerUpCard(
                id: "u00-l03-c1", type: "videoPlayer",
                titleEn: "Hello Chant 2 Animation: Numbers 1–6", titleZh: "韵律动画 2 · 数小猫 1 到 6",
                lilyGuideZh: "大屏看动画伸手指一起数，一直数到 6 只小猫！",
                videoFile: "videos/u0-02-numbers.mp4", vttFile: "videos/u0-02-numbers.vtt",
                altAudioTitleZh: "纯音频韵律 (0.05)", altAudioFile: "audio/pb-0.05.mp3"
            ),
            numberPage,
            countCats,
            PowerUpCard(
                id: "u00-l03-c2", type: "readAloud",
                titleEn: "Read & Speak · Numbers 1–6 & Plurals", titleZh: "词句朗读 · 数字 1 到 6 与数量短语",
                lilyGuideZh: "先读数字。听到起立的口令就站起来，再读一读数量短语。",
                readItems: [
                    PowerUpReadItem(id: "u0-n1", kind: "word", sentenceEn: "one", meaningZh: "数字 1", image: "cards/fc-07.jpg", audio: "audio/pb-0.04.mp3", audioStart: 0.85, audioEnd: 2.00),
                    PowerUpReadItem(id: "u0-n2", kind: "word", sentenceEn: "two", meaningZh: "数字 2", image: "cards/fc-08.jpg", audio: "audio/pb-0.04.mp3", audioStart: 3.55, audioEnd: 4.70),
                    PowerUpReadItem(id: "u0-n3", kind: "word", sentenceEn: "three", meaningZh: "数字 3", image: "cards/fc-09.jpg", audio: "audio/pb-0.04.mp3", audioStart: 6.25, audioEnd: 7.50),
                    PowerUpReadItem(id: "u0-n4", kind: "word", sentenceEn: "four", meaningZh: "数字 4", image: "cards/fc-10.jpg", audio: "audio/pb-0.04.mp3", audioStart: 9.15, audioEnd: 10.30),
                    PowerUpReadItem(id: "u0-n5", kind: "word", sentenceEn: "five", meaningZh: "数字 5", image: "cards/fc-11.jpg", audio: "audio/pb-0.04.mp3", audioStart: 11.95, audioEnd: 13.05),
                    PowerUpReadItem(id: "u0-n6", kind: "word", sentenceEn: "six", meaningZh: "数字 6", image: "cards/fc-12.jpg", audio: "audio/pb-0.04.mp3", audioStart: 14.65, audioEnd: 15.85),
                    PowerUpReadItem(id: "u0-nr1", kind: "sentence", sentenceEn: "Three cats.", meaningZh: "三只小猫。", image: "cards/fc-09.jpg", audio: "audio/ab-0.01.mp3", audioStart: 1.05, audioEnd: 3.00),
                    PowerUpReadItem(id: "u0-nr2", kind: "sentence", sentenceEn: "Two buses.", meaningZh: "两辆公交车。", image: "cards/fc-08.jpg", audio: "audio/ab-0.01.mp3", audioStart: 6.10, audioEnd: 7.80),
                    PowerUpReadItem(id: "u0-nr3", kind: "sentence", sentenceEn: "Five boats.", meaningZh: "五艘小船。", image: "cards/fc-11.jpg", audio: "audio/ab-0.01.mp3", audioStart: 10.90, audioEnd: 12.70),
                    practice("hello-one-cat", "One cat.", "一只猫。", "cards/fc-07.jpg", track: "ab-0.01", clip: (15.75, 17.35)),
                    PowerUpReadItem(id: "u0-nr4", kind: "sentence", sentenceEn: "Six books.", meaningZh: "六本书。", image: "cards/fc-12.jpg", audio: "audio/ab-0.01.mp3", audioStart: 20.50, audioEnd: 22.15),
                    practice("hello-four-birds", "Four birds.", "四只鸟。", "cards/fc-10.jpg", track: "ab-0.01", clip: (25.25, 26.95)),
                    practice("hello-up", "Stand up!", "站起来！", "pages/pb-06.jpg"),
                ]
            ),
            PowerUpCard(
                id: "u00-l03-c3", type: "wordSpell",
                titleEn: "Spell numbers 1–6", titleZh: "主动拼词 · 拼出数字 1 到 6",
                lilyGuideZh: "听一听，把数字拼出来。",
                spellItems: [
                    PowerUpSpellItem(id: "sp-num-1", word: "one", hintZh: "数字 1（3 个字母）", sentenceFrameEn: "____ cat.", image: "cards/fc-07.jpg", audio: "audio/pb-0.04.mp3", audioStart: 0.85, audioEnd: 2.00),
                    PowerUpSpellItem(id: "sp-num-2", word: "two", hintZh: "数字 2（3 个字母）", sentenceFrameEn: "____ buses.", image: "cards/fc-08.jpg", audio: "audio/pb-0.04.mp3", audioStart: 3.55, audioEnd: 4.70),
                    PowerUpSpellItem(id: "sp-num-3", word: "three", hintZh: "数字 3（5 个字母）", sentenceFrameEn: "____ cats.", image: "cards/fc-09.jpg", audio: "audio/pb-0.04.mp3", audioStart: 6.25, audioEnd: 7.50),
                    PowerUpSpellItem(id: "sp-num-4", word: "four", hintZh: "数字 4（4 个字母）", sentenceFrameEn: "____ birds.", image: "cards/fc-10.jpg", audio: "audio/pb-0.04.mp3", audioStart: 9.15, audioEnd: 10.30),
                    PowerUpSpellItem(id: "sp-num-5", word: "five", hintZh: "数字 5（4 个字母）", sentenceFrameEn: "____ boats.", image: "cards/fc-11.jpg", audio: "audio/pb-0.04.mp3", audioStart: 11.95, audioEnd: 13.05),
                    PowerUpSpellItem(id: "sp-num-6", word: "six", hintZh: "数字 6（3 个字母）", sentenceFrameEn: "____ books.", image: "cards/fc-12.jpg", audio: "audio/pb-0.04.mp3", audioStart: 14.65, audioEnd: 15.85),
                ]
            ),
            countDots,
            PowerUpCard(
                id: "u00-l03-c4", type: "officialActivity",
                titleEn: "Listen and choose the number (AB p.6)", titleZh: "数一数，有几个？",
                lilyGuideZh: "听一听，选出听到的数字！",
                activityMode: "chooseNumber", referenceImage: "pages/ab-06.jpg", activityAudio: "audio/ab-0.01.mp3",
                items: [
                    PowerUpActivityItem(id: "u0-ab6-1", promptEn: "1. Cats", promptZh: "例题 · 听到有几只橘猫？", image: "cards/orange-cat-1.jpg", options: ["1", "2", "3", "4", "5", "6"], optionImages: nil, correctIndex: 2, feedbackZh: "答对啦！Three cats，3 只猫！", audioStart: 1.05, audioEnd: 3.00),
                    PowerUpActivityItem(id: "u0-ab6-2", promptEn: "2. Buses", promptZh: "第 2 题：听到有几辆公交车？", image: nil, options: ["1", "2", "3", "4", "5", "6"], optionImages: nil, correctIndex: 1, feedbackZh: "答对啦！Two buses，2 辆车！", audioStart: 6.10, audioEnd: 7.80),
                    PowerUpActivityItem(id: "u0-ab6-3", promptEn: "3. Boats", promptZh: "第 3 题：听到有几艘小船？", image: "cards/fc-22.jpg", options: ["1", "2", "3", "4", "5", "6"], optionImages: nil, correctIndex: 4, feedbackZh: "听得真准！Five boats，5 艘船！", audioStart: 10.90, audioEnd: 12.70),
                    PowerUpActivityItem(id: "u0-ab6-4", promptEn: "4. Cat (grey)", promptZh: "第 4 题：听到有几只小灰猫？", image: "cards/fc-25.jpg", options: ["1", "2", "3", "4", "5", "6"], optionImages: nil, correctIndex: 0, feedbackZh: "没错！One cat，1 只猫！", audioStart: 15.75, audioEnd: 17.35),
                    PowerUpActivityItem(id: "u0-ab6-5", promptEn: "5. Books", promptZh: "第 5 题：听到有几本书？", image: "cards/fc-23.jpg", options: ["1", "2", "3", "4", "5", "6"], optionImages: nil, correctIndex: 5, feedbackZh: "真棒！Six books，6 本书！", audioStart: 20.50, audioEnd: 22.15),
                    PowerUpActivityItem(id: "u0-ab6-6", promptEn: "6. Birds", promptZh: "第 6 题：听到有几只小鸟？", image: "cards/fc-21.jpg", options: ["1", "2", "3", "4", "5", "6"], optionImages: nil, correctIndex: 3, feedbackZh: "答对了！Four birds，4 只鸟！", audioStart: 25.25, audioEnd: 26.95),
                ]
            )
        ]
    ),

    // Unit 0 · L04: Colours & Review (PB p.7 / AB p.7 — includes BOTH AB Act 1 ab-0.02 AND Act 2 ab-0.03!)
    PowerUpLesson(
        id: "u00-l04", order: 4, kind: "colours", badge: "Hello · Lesson 4",
        title: "Colours & Hello Review", titleZh: "六种颜色", pbPage: 7, abPage: 7,
        outcomeZh: "掌握 6 种颜色的认读、拼写与造句，完整通关 PB p.7 与 AB p.7 全部三组听力练习。",
        lilyOpeningZh: "看看巴士和蜡笔都有哪些颜色。",
        cards: [
            PowerUpCard(
                id: "u00-l04-c1", type: "videoPlayer",
                titleEn: "Hello Chant 3 Animation: Colours", titleZh: "韵律动画 3 · 六种颜色",
                lilyGuideZh: "跟着动画按节奏念出黄、橙、紫、红、蓝、绿六种颜色吧！",
                videoFile: "videos/u0-03-colours.mp4", vttFile: "videos/u0-03-colours.vtt",
                altAudioTitleZh: "纯音频韵律 (0.06)", altAudioFile: "audio/pb-0.06.mp3"
            ),
            PowerUpCard(
                id: "hello-crayons", type: "pageExplore", titleEn: "Listen and point · PB 7", titleZh: "彩色蜡笔",
                lilyGuideZh: "边唱边指上面一排蜡笔，再换到下一排试一次。", pageImages: ["pages/pb-07.jpg"],
                audioTracks: [recording("pb-0.06", "唱一唱颜色歌")],
                hotspots: [
                    point("crayon-yellow", "yellow", "黄色", 0.14, 0.18), point("crayon-orange", "orange", "橙色", 0.28, 0.18),
                    point("crayon-purple", "purple", "紫色", 0.42, 0.18), point("crayon-red", "red", "红色", 0.56, 0.18),
                    point("crayon-blue", "blue", "蓝色", 0.70, 0.18), point("crayon-green", "green", "绿色", 0.84, 0.18)
                ]
            ),
            PowerUpCard(
                id: "u00-l04-c2", type: "readAloud",
                titleEn: "Read & Speak · 6 Colours", titleZh: "词句朗读 · 六种颜色与句子",
                lilyGuideZh: "逐个听准并读出六种颜色和颜色描述句，再进入拼写闯关！",
                readItems: [
                    PowerUpReadItem(id: "u0-c-red", kind: "word", sentenceEn: "red", meaningZh: "红色", image: "cards/fc-02.jpg", audio: nil),
                    PowerUpReadItem(id: "u0-c-blue", kind: "word", sentenceEn: "blue", meaningZh: "蓝色", image: "cards/fc-01.jpg", audio: nil),
                    PowerUpReadItem(id: "u0-c-green", kind: "word", sentenceEn: "green", meaningZh: "绿色", image: "cards/fc-03.jpg", audio: nil),
                    PowerUpReadItem(id: "u0-c-yellow", kind: "word", sentenceEn: "yellow", meaningZh: "黄色", image: "cards/fc-04.jpg", audio: nil),
                    PowerUpReadItem(id: "u0-c-orange", kind: "word", sentenceEn: "orange", meaningZh: "橙色", image: "cards/fc-05.jpg", audio: nil),
                    PowerUpReadItem(id: "u0-c-purple", kind: "word", sentenceEn: "purple", meaningZh: "紫色", image: "cards/fc-06.jpg", audio: nil),
                    practice("hello-crayon", "crayon", "蜡笔", "pages/pb-07.jpg", word: true),
                    practice("hello-number", "What number's this?", "这是几号？", "pages/pb-07.jpg"),
                    practice("hello-colour", "What colour's this?", "这是什么颜色？", "pages/pb-07.jpg"),
                    PowerUpReadItem(id: "u0-cs-1", kind: "sentence", sentenceEn: "The cat's orange.", meaningZh: "小猫是橙色的。", image: "cards/orange-cat-1.jpg", audio: "audio/ab-0.02.mp3", audioStart: 10.45, audioEnd: 12.50),
                    PowerUpReadItem(id: "u0-cs-2", kind: "sentence", sentenceEn: "The boat's green.", meaningZh: "小船是绿色的。", image: "cards/fc-22.jpg", audio: "audio/ab-0.02.mp3", audioStart: 39.90, audioEnd: 41.70),
                ]
            ),
            PowerUpCard(
                id: "u00-l04-c3", type: "wordSpell",
                titleEn: "Spell the 6 colours", titleZh: "主动拼词 · 拼出 6 种颜色",
                lilyGuideZh: "看着颜色闪卡、听清晰单词发音，把红、蓝、绿、黄、橙、紫拼出来！",
                spellItems: [
                    PowerUpSpellItem(id: "sp-col-red", word: "red", hintZh: "红苹果的红色（3 个字母）", sentenceFrameEn: "The bus is ____.", image: "cards/fc-02.jpg", audio: nil),
                    PowerUpSpellItem(id: "sp-col-blue", word: "blue", hintZh: "晴朗天空的蓝色（4 个字母）", sentenceFrameEn: "The boat is ____.", image: "cards/fc-01.jpg", audio: nil),
                    PowerUpSpellItem(id: "sp-col-green", word: "green", hintZh: "草地树叶的绿色（5 个字母）", sentenceFrameEn: "The boat is ____.", image: "cards/fc-03.jpg", audio: nil),
                    PowerUpSpellItem(id: "sp-col-yellow", word: "yellow", hintZh: "向日葵的黄色（6 个字母）", sentenceFrameEn: "The bird is ____.", image: "cards/fc-04.jpg", audio: nil),
                    PowerUpSpellItem(id: "sp-col-orange", word: "orange", hintZh: "橘子和小猫的橙色（6 个字母）", sentenceFrameEn: "The cat is ____.", image: "cards/fc-05.jpg", audio: nil),
                    PowerUpSpellItem(id: "sp-col-purple", word: "purple", hintZh: "葡萄的紫色（6 个字母）", sentenceFrameEn: "The bus is ____.", image: "cards/fc-06.jpg", audio: nil),
                ]
            ),
            PowerUpCard(
                id: "u00-l04-c4", type: "officialActivity",
                titleEn: "Bus colours · Listen and say yes or no (PB p.7)", titleZh: "彩色巴士判对错（6 题）",
                lilyGuideZh: "对照左边 6 辆带数字的彩色巴士，逐题听单句录音判对错！",
                activityMode: "tickOrCross", referenceImage: "pages/pb-07.jpg", activityAudio: "audio/pb-0.07.mp3",
                items: [
                    PowerUpActivityItem(id: "u0-pb7-1", promptEn: "Bus number 3", promptZh: "第 1 句说的颜色和图中一样吗？", image: nil, options: ["✓", "✗"], optionImages: nil, correctIndex: 0, feedbackZh: "答对啦！3 号巴士正是紫色的。", audioStart: 0.75, audioEnd: 3.50),
                    PowerUpActivityItem(id: "u0-pb7-2", promptEn: "Bus number 6", promptZh: "第 2 句说的颜色和图中一样吗？", image: nil, options: ["✓", "✗"], optionImages: nil, correctIndex: 1, feedbackZh: "判断正确！6 号巴士是黄色的。", audioStart: 6.65, audioEnd: 9.75),
                    PowerUpActivityItem(id: "u0-pb7-3", promptEn: "Bus number 2", promptZh: "第 3 句说的颜色和图中一样吗？", image: nil, options: ["✓", "✗"], optionImages: nil, correctIndex: 0, feedbackZh: "对啦！2 号双层巴士是红色的。", audioStart: 12.95, audioEnd: 15.85),
                    PowerUpActivityItem(id: "u0-pb7-4", promptEn: "Bus number 5", promptZh: "第 4 句说的颜色和图中一样吗？", image: nil, options: ["✓", "✗"], optionImages: nil, correctIndex: 0, feedbackZh: "真棒！5 号巴士是绿色的。", audioStart: 19.10, audioEnd: 22.30),
                    PowerUpActivityItem(id: "u0-pb7-5", promptEn: "Bus number 4", promptZh: "第 5 句说的颜色和图中一样吗？", image: nil, options: ["✓", "✗"], optionImages: nil, correctIndex: 1, feedbackZh: "没错！4 号巴士是蓝色的。", audioStart: 25.60, audioEnd: 28.50),
                    PowerUpActivityItem(id: "u0-pb7-6", promptEn: "Bus number 1", promptZh: "第 6 句说的颜色和图中一样吗？", image: nil, options: ["✓", "✗"], optionImages: nil, correctIndex: 1, feedbackZh: "答对了！1 号巴士是橙色的。", audioStart: 31.70, audioEnd: 34.70),
                ]
            ),
            PowerUpCard(
                id: "u00-l04-c5", type: "officialActivity",
                titleEn: "Listen and choose ✓ or ✗ (AB p.7 Act 1)", titleZh: "物品颜色说对了吗？（6 题）",
                lilyGuideZh: "听录音，看看说的颜色和图里的一样吗？",
                activityMode: "tickOrCross", referenceImage: "pages/ab-07.jpg", activityAudio: "audio/ab-0.02.mp3",
                items: [
                    PowerUpActivityItem(id: "u0-ab7t-1", promptEn: "1. The bus", promptZh: "例题 · 第 1 幅图的颜色和录音一样吗？", image: nil, options: ["✓", "✗"], optionImages: nil, correctIndex: 1, feedbackZh: "判断正确！图里的公交车是红色的。", audioStart: 0.75, audioEnd: 5.00),
                    PowerUpActivityItem(id: "u0-ab7t-2", promptEn: "2. The cat", promptZh: "第 2 幅图的颜色和录音一样吗？", image: nil, options: ["✓", "✗"], optionImages: nil, correctIndex: 0, feedbackZh: "答对啦！图里的小猫正是橙色的。", audioStart: 8.30, audioEnd: 12.50),
                    PowerUpActivityItem(id: "u0-ab7t-3", promptEn: "3. The bird", promptZh: "第 3 幅图的颜色和录音一样吗？", image: nil, options: ["✓", "✗"], optionImages: nil, correctIndex: 0, feedbackZh: "没错！图里的小鸟就是黄色的。", audioStart: 15.85, audioEnd: 20.00),
                    PowerUpActivityItem(id: "u0-ab7t-4", promptEn: "4. The book", promptZh: "第 4 幅图的颜色和录音一样吗？", image: nil, options: ["✓", "✗"], optionImages: nil, correctIndex: 1, feedbackZh: "眼睛真尖！图里的书是紫色的。", audioStart: 23.40, audioEnd: 27.30),
                    PowerUpActivityItem(id: "u0-ab7t-5", promptEn: "5. The crayon", promptZh: "第 5 幅图的颜色和录音一样吗？", image: nil, options: ["✓", "✗"], optionImages: nil, correctIndex: 1, feedbackZh: "对啦！图里的蜡笔是蓝色的。", audioStart: 30.60, audioEnd: 34.50),
                    PowerUpActivityItem(id: "u0-ab7t-6", promptEn: "6. The boat", promptZh: "第 6 幅图的颜色和录音一样吗？", image: nil, options: ["✓", "✗"], optionImages: nil, correctIndex: 0, feedbackZh: "答对了！图里的小船正是绿色的。", audioStart: 37.75, audioEnd: 41.70),
                ]
            ),
            PowerUpCard(
                id: "u00-l04-c6", type: "officialActivity",
                titleEn: "Choose the colours (AB p.7 Act 2)", titleZh: "给 6 艘帆船选颜色（6 题）",
                lilyGuideZh: "听一听，依次给六艘小船选颜色。",
                activityMode: "colourPick", referenceImage: "pages/ab-07.jpg", activityAudio: "audio/ab-0.03.mp3",
                items: [
                    PowerUpActivityItem(id: "u0-ab7-1", promptEn: "1. Boat number 1", promptZh: "例题 · 1 号帆船是什么颜色？", image: nil, options: ["purple", "green", "red", "orange", "yellow", "blue"], optionImages: nil, correctIndex: 0, feedbackZh: "答对啦！1 号船是紫色的。", audioStart: 0.90, audioEnd: 7.35),
                    PowerUpActivityItem(id: "u0-ab7-2", promptEn: "2. Boat number 2", promptZh: "第 2 题：2 号帆船是什么颜色？", image: nil, options: ["purple", "green", "red", "orange", "yellow", "blue"], optionImages: nil, correctIndex: 1, feedbackZh: "答对啦！2 号船是绿色的。", audioStart: 11.10, audioEnd: 17.40),
                    PowerUpActivityItem(id: "u0-ab7-3", promptEn: "3. Boat number 3", promptZh: "第 3 题：3 号帆船是什么颜色？", image: nil, options: ["purple", "green", "red", "orange", "yellow", "blue"], optionImages: nil, correctIndex: 2, feedbackZh: "答对啦！3 号船是红色的。", audioStart: 21.10, audioEnd: 27.50),
                    PowerUpActivityItem(id: "u0-ab7-4", promptEn: "4. Boat number 4", promptZh: "第 4 题：4 号帆船是什么颜色？", image: nil, options: ["purple", "green", "red", "orange", "yellow", "blue"], optionImages: nil, correctIndex: 3, feedbackZh: "答对啦！4 号船是橙色的。", audioStart: 31.25, audioEnd: 38.00),
                    PowerUpActivityItem(id: "u0-ab7-5", promptEn: "5. Boat number 5", promptZh: "第 5 题：5 号帆船是什么颜色？", image: nil, options: ["purple", "green", "red", "orange", "yellow", "blue"], optionImages: nil, correctIndex: 4, feedbackZh: "答对啦！5 号船是黄色的。", audioStart: 41.80, audioEnd: 48.50),
                    PowerUpActivityItem(id: "u0-ab7-6", promptEn: "6. Boat number 6", promptZh: "第 6 题：6 号帆船是什么颜色？", image: nil, options: ["purple", "green", "red", "orange", "yellow", "blue"], optionImages: nil, correctIndex: 5, feedbackZh: "6 号帆船是蓝色的。", audioStart: 52.30, audioEnd: 58.85),
                ]
            ),
            PowerUpCard(
                id: "u00-l04-c7", type: "sentenceBuild",
                titleEn: "Build & Read colour sentences", titleZh: "句型拼装 · 用英文描述颜色",
                lilyGuideZh: "把词块组成完整的颜色句子，拼好后再点击麦克风大声朗读！",
                sentenceItems: [
                    PowerUpSentenceItem(id: "sb-u0c-1", sentenceEn: "The cat's orange.", words: ["The", "cat's", "orange"], punctuation: ".", hintZh: "描述「小猫是橙色的。」", image: "cards/orange-cat-1.jpg", audio: "audio/ab-0.02.mp3", audioStart: 10.45, audioEnd: 12.50),
                    PowerUpSentenceItem(id: "sb-u0c-2", sentenceEn: "The bird's yellow.", words: ["The", "bird's", "yellow"], punctuation: ".", hintZh: "描述「小鸟是黄色的。」", image: "cards/fc-21.jpg", audio: "audio/ab-0.02.mp3", audioStart: 18.05, audioEnd: 20.00),
                    PowerUpSentenceItem(id: "sb-u0c-3", sentenceEn: "The boat's green.", words: ["The", "boat's", "green"], punctuation: ".", hintZh: "描述「小船是绿色的。」", image: "cards/fc-22.jpg", audio: "audio/ab-0.02.mp3", audioStart: 39.90, audioEnd: 41.70),
                ]
            ),
            PowerUpCard(
                id: "hello-poster", type: "rolePlayMission", titleEn: "Hello!", titleZh: "颜色和数量",
                lilyGuideZh: "看图说说颜色和数量。试着把数字换一换。",
                speakingPromptsEn: ["Hello!", "One red bus.", "Two green boats."], previewImages: ["cards/fc-24.jpg", "cards/fc-22.jpg", "cards/fc-22.jpg"],
                paperGuideZh: "在纸上画出喜欢的物品，写上问候语和数量，涂上颜色。"
            ),
            PowerUpCard(
                id: "hello-preview", type: "rolePlayMission", titleEn: "Meet our friends", titleZh: "选学 · 下次见到的新朋友",
                lilyGuideZh: "从左到右，试着和安娜、马特、海鸥弗里达打个招呼，再挥手道别。",
                speakingPromptsEn: ["Hello, Anna!", "Hello, Matt!", "Hello, Frida!", "Goodbye!"],
                previewImages: ["cards/fc-15.jpg", "cards/fc-16.jpg", "cards/fc-20.jpg"]
            )
        ]
    ),
]

var unit0 = PowerUpUnit(
    id: "unit-00",
    courseID: "powerup-0",
    unitNumber: 0,
    title: "Hello",
    titleZh: "启程问候",
    literacyStage: "active_read_spell",
    outcomesZh: [
        "学会问好、介绍自己和道别，认识吉姆一家和小猫卡梅隆",
        "听辨、朗读并主动拼写 bird, boat, book, bus, cat 五个核心词",
        "掌握数字 1–6 和简单复数",
        "掌握红黄蓝绿橙紫 6 种颜色，通关 PB/AB p.7 全部听辨与组句"
    ],
    keyPatterns: [
        "Hello. I'm (Jim/Jenny).",
        "What's this? It's a (bus/cat).",
        "What number's this? / What colour's this?"
    ],
    phonicsFocus: "启程语音感知与高频词拼读",
    crossCurricularTopic: "Numbers 1–6 & Colours",
    vocabulary: unit0Vocab,
    lessons: unit0Lessons,
    homeBookletPages: [],
    craftPdf: nil,
    craftPreviewImage: nil
)

// MARK: - Export UNIT 1 (Friends and family, PB/AB p.8–17 + Official Extension Test)

let u1Dir = outputDir.appendingPathComponent("unit-01", isDirectory: true)
let pagesDir = u1Dir.appendingPathComponent("pages", isDirectory: true)
let cardsDir = u1Dir.appendingPathComponent("cards", isDirectory: true)
let audioDir = u1Dir.appendingPathComponent("audio", isDirectory: true)
let docsDir = u1Dir.appendingPathComponent("docs", isDirectory: true)

// Regular units use the same six video roles, one printed page per lesson
// and independent sequences of tracks for the pupil's book and activity book.
let videoRoles = [
    ("Vocabulary 1 Chant Animation", "chant"), ("Language Practice 1", "lp1"),
    ("Vocabulary 2 Song Animation", "song"), ("Language Practice 2", "lp2"),
    ("Cross-curricular", "clil"), ("Story Animation", "story")
]
func exportClassroom(unit: Int, pages: ClosedRange<Int>, pbCount: Int, abCount: Int,
                     flashcards: ClosedRange<Int>, into directory: URL) throws {
    for sub in ["pages", "cards", "audio", "videos", "docs"] { ensureDir(directory.appendingPathComponent(sub)) }
    for p in pages {
        guard let pbPage = pbDoc.page(at: p), let abPage = abDoc.page(at: p) else { fail("Missing Unit \(unit) page \(p)") }
        let tag = String(format: "%02d", p)
        renderPDFPage(pbPage, to: directory.appendingPathComponent("pages/pb-\(tag).jpg"))
        renderPDFPage(abPage, to: directory.appendingPathComponent("pages/ab-\(tag).jpg"))
    }
    let cards = directory.appendingPathComponent("cards")
    renderFlashcards(flashcards, into: cards)
    for (index, role) in videoRoles.enumerated() {
        let stem = "Unit \(unit)/Power Up Second Edition 0_0\(index + 1)_U\(unit)_\(role.0)_video"
        for ext in ["mp4", "vtt"] {
            let dest = "videos/u\(unit)-0\(index + 1)-\(role.1).\(ext)"
            try unzipBytes(zip: videoZip, entry: "\(stem).\(ext)").write(to: directory.appendingPathComponent(dest))
        }
    }
    for (book, short, count) in [("Pupil's", "pb", pbCount), ("Activity", "ab", abCount)] {
        for n in 1...count {
            let tag = String(format: "%d.%02d", unit, n)
            let src = "Class Audio/\(book) Book audio/Power Up Second Edition 0_Unit \(unit)_Class Audio_\(tag).mp3"
            try unzipBytes(zip: audioZip, entry: src).write(to: directory.appendingPathComponent("audio/\(short)-\(tag).mp3"))
        }
    }
}

func exportWorksheets(unit: Int, vocabulary: [Int], language: [Int], into directory: URL) throws {
    for (zip, group, prefix, tracks) in [(vocabWSZip, "Vocabulary", "vocab", vocabulary),
                                         (lpWSZip, "Language Practice", "language", language)] {
        let base = "Power Up Second Edition 0_\(group) Worksheets"
        let folder = "\(group) Worksheets/\(base)_Unit \(unit)"
        // Units 7-9 have no Vocabulary Worksheet audio, so their PDF sits directly inside "Vocabulary Worksheets/".
        let pdfEntry = (group == "Vocabulary" && tracks.isEmpty)
            ? "\(group) Worksheets/\(base)_Unit \(unit).pdf"
            : "\(folder)/\(base)_Unit \(unit).pdf"
        let data = unzipBytes(zip: zip, entry: pdfEntry)
        renderSupplement(data, names: ["\(prefix)-1", "\(prefix)-2"], into: directory)
        if unit == 9 && group == "Vocabulary" {
            // The second column of worksheet 2 shows pairs in action. FC 111–115 show only one animal.
            guard let worksheet = PDFDocument(data: data) else { fail("Missing animal worksheet") }
            renderDetails(worksheet, page: 1, into: directory.appendingPathComponent("cards"), prefix: "farm-pair",
                          regions: [0, 3, 4, 1, 2].map { row in
                              CGRect(x: 0.296, y: 0.146 + CGFloat(row) * 0.156, width: 0.195, height: 0.142)
                          })
        }
        for track in tracks {
            let tag = String(format: "%02d", track)
            try unzipBytes(zip: zip, entry: "\(folder)/\(base)_Audio_Track \(tag).mp3")
                .write(to: directory.appendingPathComponent("audio/ws-\(tag).mp3"))
        }
    }
}

try exportClassroom(unit: 1, pages: 8...17, pbCount: 20, abCount: 14, flashcards: 1...35, into: u1Dir)
try exportWorksheets(unit: 1, vocabulary: [1], language: [2, 3], into: u1Dir)
try! unzipBytes(zip: testZip, entry: "Tests/Unit Tests/Extension Tests/Unit 1/Power Up Second Edition 0_U1_Ex2_TR01_extension.mp3")
    .write(to: audioDir.appendingPathComponent("ext-tr01.mp3"))

// Render Official Unit 1 Extension Test pages (Writing Ex1 + Listening Ex2)
let extTestData = unzipBytes(zip: testZip, entry: "Tests/Unit Tests/Extension Tests/Unit 1/Power Up Second Edition 0_Unit1_Extension.pdf")
if let extDoc = PDFDocument(data: extTestData) {
    if let p1 = extDoc.page(at: 0) { renderPDFPage(p1, to: pagesDir.appendingPathComponent("ext-01.jpg"), scale: 1.8) }
    if let p2 = extDoc.page(at: 1) { renderPDFPage(p2, to: pagesDir.appendingPathComponent("ext-02.jpg"), scale: 1.8) }
}

let craftData = unzipBytes(zip: craftZip, entry: "Crafts Worksheets/Power Up Second Edition 0_Craft Worksheet_Unit 1.pdf")
try! craftData.write(to: docsDir.appendingPathComponent("craft-01.pdf"))
if let craftDoc = PDFDocument(data: craftData), let cp = craftDoc.page(at: 0) {
    renderPDFPage(cp, to: pagesDir.appendingPathComponent("craft-01.jpg"), scale: 1.7)
}
let hbData = unzipBytes(zip: homeZip, entry: "Home Booklet/Power Up Second Edition 0_Home Booklet.pdf")
if let hbDoc = PDFDocument(data: hbData) {
    if let p2 = hbDoc.page(at: 1) { renderPDFPage(p2, to: pagesDir.appendingPathComponent("hb-02.jpg"), scale: 1.7) }
    if let p3 = hbDoc.page(at: 2) { renderPDFPage(p3, to: pagesDir.appendingPathComponent("hb-03.jpg"), scale: 1.7) }
}

for p in [12, 15] { savePrintable(abDoc, pages: [p], name: "ab-\(p)", into: u1Dir) }
guard let booklet = PDFDocument(data: hbData) else { fail("Missing Home Booklet") }
savePrintable(booklet, pages: [1, 2], name: "home", into: u1Dir)
try! extTestData.write(to: docsDir.appendingPathComponent("ext-01.pdf"))

let vocabNumbers: [(String, String, Clip)] = [
    ("woman", "女士", (7.2, 10.25)), ("boy", "男孩", (11.05, 14.55)),
    ("girl", "女孩", (15.6, 19.05)), ("man", "男士", (19.97, 23.53))
]
let vocabularySheet = activity("ws-v1", "Vocabulary 1 · Track 01", "听音给家人标号",
    guide: "听到谁，就给谁选一个数字。", page: "vocab-1", track: "ws-01", printable: true,
    items: [0, 3, 1, 2].map { i in
        let cue = vocabNumbers[i]
        return question("ws-v1-\(i)", "The \(cue.0)", (i == 0 ? "例题 · " : "") + "\(cue.1)是几号？",
                 choices: ["1", "2", "3", "4"], answer: String(i + 1), feedback: "\(cue.1)是 \(i + 1) 号。", clip: cue.2)
    })
let balloonAges: [(String, String, Clip)] = [
    ("Sam", "5", (7.7, 19.3)), ("Grace", "2", (20.8, 32.7)), ("Alex", "4", (34.8, 46.4)),
    ("Anna", "6", (47.45, 58.63)), ("Tony", "3", (59.8, 70.92))
]
let balloonSheet = activity("ws-l1", "Language practice 1 · Track 02", "听年龄，选气球",
    guide: "给每个人挑一个年龄气球，再说说自己几岁了。", page: "language-1",
    track: "ws-02", printable: true, items: balloonAges.enumerated().map { i, cue in
        question("ws-l1-\(i)", cue.0, (i == 0 ? "例题 · " : "") + "哪个气球是\(cue.0)的？",
                 choices: ["2", "3", "4", "5", "6"], answer: cue.1, feedback: "\(cue.0) 今年 \(cue.1) 岁。", clip: cue.2)
    })
let trueOrFalse: [(String, String, Clip)] = [
    ("✓", "是妈妈。", (4.8, 11.65)), ("✗", "录音中是鸟，图中是猫。", (12.7, 22.12)),
    ("✓", "这是一只鸟。", (23.45, 29.95)), ("✗", "录音中是男士，图中是男孩。", (31.35, 38.78)),
    ("✓", "是爸爸。", (40.28, 48.25)), ("✗", "录音中是公交车，图中是船。", (49.6, 56.90))
]
let listeningSheet = activity("ws-l2", "Language practice 2 · Track 03", "听句子，核对图片",
    guide: "注意听清楚否定词。听到的内容和图画相符吗？", page: "language-2", mode: "tickOrCross", track: "ws-03",
    printable: true, items: trueOrFalse.enumerated().map { i, cue in
        question("ws-l2-\(i)", "Picture \(i + 1)", (i == 0 ? "例题 · " : "") + "第 \(i + 1) 幅图对吗？",
                 choices: ["✓", "✗"], answer: cue.0, feedback: cue.1, clip: cue.2)
    })

// Picture choices for PB 17. These are matching details, not the absent sticker sheet.
let stickerDetails: [(PDFDocument, Int, CGRect)] = [
    (pbDoc, 7, CGRect(x: 0.072, y: 0.496, width: 0.288, height: 0.194)),  // red bus
    (pbDoc, 8, CGRect(x: 0.629, y: 0.665, width: 0.066, height: 0.059)), // yellow book
    (pbDoc, 7, CGRect(x: 0.096, y: 0.116, width: 0.408, height: 0.143)), // crayons
    (pbDoc, 8, CGRect(x: 0.064, y: 0.645, width: 0.170, height: 0.103)),  // orange cat
    (abDoc, 17, CGRect(x: 0.705, y: 0.135, width: 0.152, height: 0.125))    // baby
]
let stickerPictures = stickerDetails.enumerated().map { index, detail -> String in
    let name = "cards/sticker-\(index).jpg"
    guard let page = detail.0.page(at: detail.1) else { fail("Missing source for \(name)") }
    renderPDFPage(page, to: u1Dir.appendingPathComponent(name), scale: 3.0, cropNorm: detail.2)
    return name
}

let objectMatches: [(String, String, String, Clip)] = [
    ("man", "男士", "book", (0.55, 4.7)), ("woman", "女士", "cat", (11.50, 15.85)),
    ("girl", "女孩", "boat", (23.15, 27.5)), ("boy", "男孩", "bird", (34.35, 38.72))
]
let matchObjects = activity("ab8-match", "Listen and match · AB 8", "先听一听，帮他们找东西",
    guide: "看清人物编号，先配对，再听第二遍选颜色。", page: "ab-08", mode: "listenAndFind", track: "ab-1.01",
    items: objectMatches.enumerated().map { i, cue in
        question("ab8-object-\(i)", "\(i + 1). A \(cue.0)", (i == 0 ? "例题 · " : "") + "\(cue.1)和什么连在一起？",
                 choices: ["book", "bird", "cat", "boat", "bus"], answer: cue.2, feedback: "A \(cue.0) with a \(cue.2).",
                 optionImages: [23, 21, 25, 22, 24].map { "cards/fc-\($0).jpg" }, clip: cue.3)
    })

// TB12 numbers the eight panels but PB 1.13 does not announce them. The scene button
// plays the exchange. Tapping a character plays only the line that will be repeated.
let homeTime: [Clip] = [(6.0, 24.85), (35.9, 39.05), (39.75, 57.92), (59.07, 65.82),
                       (69.45, 81.0), (82.0, 95.1), (96.24, 105.9), (107.0, 128.45)]
func panelAudio(_ index: Int) -> PowerUpAudioTrack {
    recording("pb-1.13", "第 \(index + 1) 格", id: "home-time-\(index + 1)", clip: homeTime[index])
}
let homeTimeFirst = PowerUpCard(
    id: "u01-l05-c1", type: "pageExplore", titleEn: "Home time · PB 12", titleZh: "放学啦 · 第 1–4 格",
    lilyGuideZh: "听听谁来接梅了。点图跟读一句，点右边的格号听整段对话。", pageImages: ["pages/pb-12.jpg"],
    audioTracks: [recording("pb-1.13", "听完整故事")] + (0..<4).map(panelAudio),
    hotspots: [
        point("ht-1", "Boys and girls! Sit down, please.", "老师请大家坐下", 0.78, 0.26, track: "pb-1.13", clip: (6.0, 10.6)),
        point("ht-family", "My family!", "梅看到了家人", 0.84, 0.60, track: "pb-1.13", clip: homeTime[1]),
        point("ht-2", "Mum, this is my new friend.", "梅介绍新朋友", 0.43, 0.85, track: "pb-1.13", clip: (39.75, 45.7)),
        point("ht-3", "My name's Ben. I'm six.", "本介绍自己", 0.34, 0.85),
        point("ht-eva", "This is Eva. She's two.", "伊娃两岁", 0.84, 0.85, track: "pb-1.13", clip: (59.07, 63.35))
    ])
let homeTimeSecond = PowerUpCard(
    id: "home-time-2", type: "pageExplore", titleEn: "Home time · PB 13", titleZh: "放学啦 · 第 5–8 格",
    lilyGuideZh: "本的家人在哪里？听听他最后怎么介绍自己的妈妈。", pageImages: ["pages/pb-13.jpg"],
    audioTracks: (4..<8).map(panelAudio),
    hotspots: [
        point("ht-tom", "He's Tom's dad.", "汤姆的爸爸", 0.45, 0.16, track: "pb-1.13", clip: (78.72, 80.99)),
        point("ht-kim", "She's Kim's mum.", "金的妈妈", 0.82, 0.16, track: "pb-1.13", clip: (92.62, 95.06)),
        point("ht-may", "Are you OK, Ben?", "梅担心本", 0.80, 0.45, track: "pb-1.13", clip: (96.24, 99.62)),
        point("ht-reunion", "This is my mum.", "本介绍妈妈", 0.18, 0.70, track: "pb-1.13", clip: (107.0, 110.55))
    ])
let homeFamilies = PowerUpCard(
    id: "home-families", type: "pageExplore", titleEn: "Point and say · AB 12", titleZh: "本和梅的家人",
    lilyGuideZh: "先说出每个人是谁，再点头像核对。找一找，谁也是班上的老师？", pageImages: ["pages/ab-12.jpg"],
    hotspots: [
        point("ben-dad", "Ben's dad", "本的爸爸", 0.16, 0.18), point("ben-mum", "Ben's mum", "本的妈妈，也是老师", 0.39, 0.18),
        point("ben", "Ben", "本", 0.61, 0.18), point("ben-brother", "Ben's brother", "本的兄弟", 0.84, 0.18),
        point("may", "May", "梅", 0.28, 0.34), point("eva", "Eva", "梅的妹妹", 0.50, 0.34),
        point("may-mum", "May's mum", "梅的妈妈", 0.72, 0.34)
    ])

// AB 14: sounds (1.10) and the independent listen-and-repeat recording (1.11).
let echoWords: [(String, String, Int, Clip)] = [
    ("A bird.", "一只小鸟", 5, (10.19, 11.6)), ("A café.", "一家咖啡馆", 1, (22.55, 23.88)),
    ("A cat.", "一只猫", 2, (32.62, 34.02)), ("Fish. Four fish.", "鱼，四条鱼", 4, (47.28, 50.48)),
    ("A boy and a mum.", "一个男孩和一位妈妈", 3, (63.0, 65.8)),
    ("A boy. A book.", "一个男孩，一本书", 6, (75.87, 78.94))
]
// Match generations rather than imposing a left/right order on siblings. The person
// circled in the book is the worked example. Children can draw the individual lines on paper.
savePrintable(pbDoc, pages: [15], name: "pb-15", into: u1Dir)
let people: [(Double, Double, String)] = [
    (0.294, 0.763, "grandma"), (0.363, 0.753, "grandpa"), (0.132, 0.765, "mum"), (0.256, 0.680, "dad"),
    (0.180, 0.711, "girl"), (0.322, 0.712, "girl"), (0.221, 0.758, "girl"), (0.415, 0.780, "boy")
]
renderDetails(pbDoc, page: 15, into: cardsDir, prefix: "person",
              regions: people.map { CGRect(x: $0.0 - 0.033, y: $0.1 - 0.029, width: 0.066, height: 0.058) })
let treeMatch = activity("tree-match", "Look and match · PB 15", "照片和家庭树",
    guide: "看合照，找出头像在家庭树的哪一层。", page: "pb-15", mode: "pictureMatch",
    printable: true, items: [0, 6, 2, 1, 5, 3, 7, 4].map { i in
        let rows = ["上层", "中层", "下层"]
        let row = rows[i < 2 ? 0 : i < 4 ? 1 : 2]
        return question("tree-person-\(i)", "Where on the tree?", (i == 0 ? "例题 · " : "") + "这个人在哪一层？",
                        choices: rows, answer: row, feedback: "\(people[i].2) 在\(row)。", image: "cards/person-\(i + 1).jpg")
    })

let testWords = ["cat", "woman", "boy", "man", "girl", "family"]
let testPositions = [6, 4, 2, 3, 5, 1]
let testPictures = [25, 30, 26, 29, 28, 27]
let testNumbers = activity("extension-find", "Find the number and say · 1b", "测验 1 · 找编号，读单词",
    guide: "在原卷客厅大图中找到对应编号，选好后读出单词。第一项是例题。", page: "ext-01", mode: "pictureMatch", printable: true,
    items: testWords.enumerated().map { i, word in
        let letter = ["a", "b", "c", "d", "e", "f"][i]
        return question("ext-position-\(word)", "\(letter). \(word)", (i == 0 ? "例题 · " : "") + "图中对应几号？",
                        choices: numbers, answer: String(testPositions[i]), feedback: "Number \(testPositions[i]). 读一读 \(word)！",
                        image: "cards/fc-\(testPictures[i]).jpg")
    })

// The second test task has two operations. Select the picture in recording order,
// then choose its printed sentence letter. The picture column itself is not in audio order.
let testListening: [(Int, String, Clip)] = [
    (3, "e", (12.4, 23)), (6, "c", (24.3, 35)), (1, "f", (36.4, 44)),
    (4, "b", (45, 53)), (5, "a", (54, 65.5)), (2, "d", (66.5, 77.65))
]
let testImages = activity("extension-lines", "Listen and match · 2a", "测验 2 · 听音找图",
    guide: "中间的图片从上往下数，第一段连到第三幅。听听每段话说的是哪幅图。", page: "ext-02",
    mode: "listenAndFind", track: "ext-tr01", printablePdf: "docs/ext-01.pdf", items: testListening.enumerated().map { i, cue in
        question("ext-picture-\(i)", "Picture?", (i == 0 ? "例题 · " : "") + "第 \(i + 1) 段对应中间第几幅图？",
                 choices: numbers, answer: String(cue.0), feedback: "对应从上往下第 \(cue.0) 幅。", clip: cue.2)
    })

// Use the same 35 picture cards for the two poster headings in TB17.
// The word-free sheets are a drawing prompt, not a second flashcard drill.
func posterSheet(numbers: [Int], title: String, cardsDir: URL) -> PDFPage {
    let size = NSSize(width: 720, height: 900)
    let sheet = NSImage(size: size)
    sheet.lockFocus()
    NSColor.white.setFill()
    NSRect(origin: .zero, size: size).fill()
    (title as NSString).draw(at: NSPoint(x: 30, y: 836), withAttributes: [
        .font: NSFont.boldSystemFont(ofSize: 32), .foregroundColor: NSColor.black
    ])
    for (index, number) in numbers.enumerated() {
        let url = cardsDir.appendingPathComponent(String(format: "fc-%02d.jpg", number))
        guard let image = NSImage(contentsOf: url) else { fail("Cannot load \(url.lastPathComponent)") }
        let scale = min(154 / image.size.width, 139 / image.size.height)
        let w = image.size.width * scale, h = image.size.height * scale
        let x = 102 + CGFloat(index % 4) * 172, y = 742 - CGFloat(index / 4) * 160
        image.draw(in: NSRect(x: x - w / 2, y: y - h / 2, width: w, height: h))
    }
    sheet.unlockFocus()
    guard let result = PDFPage(image: sheet) else { fail("Cannot create poster") }
    return result
}
let poster = PDFDocument()
poster.insert(posterSheet(numbers: Array(1...12) + Array(21...25), title: "Hello!", cardsDir: cardsDir), at: 0)
poster.insert(posterSheet(numbers: Array(13...20) + Array(26...35), title: "Friends and family", cardsDir: cardsDir), at: 1)
for index in 0..<poster.pageCount {
    guard let page = poster.page(at: index) else { fail("Missing poster page") }
    renderPDFPage(page, to: pagesDir.appendingPathComponent("poster-\(index + 1).jpg"), scale: 1.2)
}
guard poster.write(to: docsDir.appendingPathComponent("poster.pdf")) else { fail("Cannot save poster") }

let unit1Vocab: [PowerUpFlashcard] = [
    // Vocab 1: exact 1.2s isolated British voice word slices from PB 1.02!
    PowerUpFlashcard(id: "fc-29", number: 29, group: "vocab1", word: "man", zh: "男士", image: "cards/fc-29.jpg", audio: "audio/pb-1.02.mp3", audioStart: 46.98, audioEnd: 47.98),
    PowerUpFlashcard(id: "fc-30", number: 30, group: "vocab1", word: "woman", zh: "女士", image: "cards/fc-30.jpg", audio: "audio/pb-1.02.mp3", audioStart: 61.85, audioEnd: 63.00),
    PowerUpFlashcard(id: "fc-26", number: 26, group: "vocab1", word: "boy", zh: "男孩", image: "cards/fc-26.jpg", audio: "audio/pb-1.02.mp3", audioStart: 84.74, audioEnd: 85.72),
    PowerUpFlashcard(id: "fc-28", number: 28, group: "vocab1", word: "girl", zh: "女孩", image: "cards/fc-28.jpg", audio: "audio/pb-1.02.mp3", audioStart: 102.07, audioEnd: 103.20),
    PowerUpFlashcard(id: "fc-27", number: 27, group: "vocab1", word: "family", zh: "家庭", image: "cards/fc-27.jpg", audio: "audio/pb-1.02.mp3", audioStart: 19.14, audioEnd: 20.27),
    // Vocab 2 (clean offline British English TTS, never full 76s song!)
    PowerUpFlashcard(id: "fc-33", number: 33, group: "vocab2", word: "mum", zh: "妈妈", image: "cards/fc-33.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-32", number: 32, group: "vocab2", word: "dad", zh: "爸爸", image: "cards/fc-32.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-31", number: 31, group: "vocab2", word: "brother", zh: "哥哥/弟弟", image: "cards/fc-31.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-35", number: 35, group: "vocab2", word: "sister", zh: "姐姐/妹妹", image: "cards/fc-35.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-34", number: 34, group: "vocab2", word: "pet", zh: "宠物", image: "cards/fc-34.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    // Characters
    PowerUpFlashcard(id: "fc-13", number: 13, group: "character", word: "Jim", zh: "吉姆", image: "cards/fc-13.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-14", number: 14, group: "character", word: "Jenny", zh: "珍妮", image: "cards/fc-14.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-15", number: 15, group: "character", word: "Anna", zh: "安娜", image: "cards/fc-15.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-16", number: 16, group: "character", word: "Matt", zh: "马特", image: "cards/fc-16.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-17", number: 17, group: "character", word: "Mrs Friendly", zh: "妈妈", image: "cards/fc-17.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-18", number: 18, group: "character", word: "Mr Friendly", zh: "爸爸", image: "cards/fc-18.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-19", number: 19, group: "character", word: "Cameron", zh: "卡梅隆", image: "cards/fc-19.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-20", number: 20, group: "character", word: "Frida", zh: "海鸥弗里达", image: "cards/fc-20.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    // Phonics
    PowerUpFlashcard(id: "fc-25", number: 25, group: "phonics", word: "cat", zh: "小猫", image: "cards/fc-25.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-23", number: 23, group: "phonics", word: "book", zh: "书本", image: "cards/fc-23.jpg", audio: nil, audioStart: nil, audioEnd: nil),
    PowerUpFlashcard(id: "fc-22", number: 22, group: "phonics", word: "boat", zh: "小船", image: "cards/fc-22.jpg", audio: nil, audioStart: nil, audioEnd: nil),
]

let positions = ["左上", "右上", "左下", "右下"]
let unit1Lessons: [PowerUpLesson] = [
    // L01: Vocabulary 1 (PB/AB p.8)
    PowerUpLesson(
        id: "u01-l01", order: 1, kind: "vocabulary1", badge: "Vocabulary 1",
        title: "Friends and family", titleZh: "认识朋友和家人", pbPage: 8, abPage: 8,
        outcomeZh: "看动画、点读咖啡船新朋友、读准并拼写 man, woman, boy, girl, family，完成 AB p.8 涂色。",
        lilyOpeningZh: "看看咖啡船上都有谁，跟着节奏说一说。",
        cards: [
            PowerUpCard(
                id: "u01-l01-c1", type: "videoPlayer",
                titleEn: "Vocabulary 1 Chant Animation", titleZh: "韵律动画 · 拍手学 5 词",
                lilyGuideZh: "大屏看动画一起拍手念出 man, woman, boy, girl, family！",
                videoFile: "videos/u1-01-chant.mp4", vttFile: "videos/u1-01-chant.vtt",
                altAudioTitleZh: "纯音频韵律 (1.03)", altAudioFile: "audio/pb-1.03.mp3"
            ),
            PowerUpCard(
                id: "u01-l01-c2", type: "pageExplore",
                titleEn: "Look, listen and point (PB p.8)", titleZh: "点图听读 · 水上咖啡船新朋友",
                lilyGuideZh: "画里有一只藏起来的小鸟。找到它，再听原声，点一点一家人。",
                pageImages: ["pages/pb-08.jpg"],
                audioTracks: [
                    // Trimmed past the 7.8s duck/violin intro!
                    PowerUpAudioTrack(id: "pb-1.01", titleEn: "1.01 Scene dialogue", titleZh: "听咖啡船场景对话", file: "audio/pb-1.01.mp3", scriptEn: "Look, Jenny, a family in the café!", audioStart: 7.80, audioEnd: 75.20),
                    recording("pb-1.02", "听指令，找出五个词"),
                ],
                hotspots: [
                    PowerUpHotspot(id: "hs-family", labelEn: "family", labelZh: "幸福的一家人", x: 0.458, y: 0.605, radius: 0.085, spokenEn: "family", audio: "audio/pb-1.02.mp3", audioStart: 19.14, audioEnd: 20.27),
                    PowerUpHotspot(id: "hs-man", labelEn: "man", labelZh: "男士（拿着黄色书本）", x: 0.632, y: 0.597, radius: 0.085, spokenEn: "man", audio: "audio/pb-1.02.mp3", audioStart: 46.98, audioEnd: 47.98),
                    PowerUpHotspot(id: "hs-woman", labelEn: "woman", labelZh: "女士（妈妈）", x: 0.284, y: 0.618, radius: 0.085, spokenEn: "woman", audio: "audio/pb-1.02.mp3", audioStart: 61.85, audioEnd: 63.00),
                    PowerUpHotspot(id: "hs-boy", labelEn: "boy", labelZh: "男孩（拿着绿色小船）", x: 0.421, y: 0.718, radius: 0.08, spokenEn: "boy", audio: "audio/pb-1.02.mp3", audioStart: 84.74, audioEnd: 85.72),
                    PowerUpHotspot(id: "hs-girl", labelEn: "girl", labelZh: "女孩（拿着蜡笔）", x: 0.572, y: 0.716, radius: 0.08, spokenEn: "girl", audio: "audio/pb-1.02.mp3", audioStart: 102.07, audioEnd: 103.20),
                    PowerUpHotspot(id: "hs-bird", labelEn: "bird", labelZh: "找找隐藏的小鸟", x: 0.28, y: 0.44, radius: 0.08, isBonus: true, spokenEn: "a bird"),
                ]
            ),
            PowerUpCard(
                id: "u01-l01-c3", type: "readAloud",
                titleEn: "Read & Speak · Vocabulary 1", titleZh: "词句朗读 · 朋友和家人",
                lilyGuideZh: "先听一遍，再按麦克风，读出图里的人物。",
                readItems: [
                    PowerUpReadItem(id: "u1-v1-man", kind: "word", sentenceEn: "man", meaningZh: "男士", image: "cards/fc-29.jpg", audio: "audio/pb-1.02.mp3", audioStart: 46.98, audioEnd: 47.98),
                    PowerUpReadItem(id: "u1-v1-woman", kind: "word", sentenceEn: "woman", meaningZh: "女士", image: "cards/fc-30.jpg", audio: "audio/pb-1.02.mp3", audioStart: 61.85, audioEnd: 63.00),
                    PowerUpReadItem(id: "u1-v1-boy", kind: "word", sentenceEn: "boy", meaningZh: "男孩", image: "cards/fc-26.jpg", audio: "audio/pb-1.02.mp3", audioStart: 84.74, audioEnd: 85.72),
                    PowerUpReadItem(id: "u1-v1-girl", kind: "word", sentenceEn: "girl", meaningZh: "女孩", image: "cards/fc-28.jpg", audio: "audio/pb-1.02.mp3", audioStart: 102.07, audioEnd: 103.20),
                    PowerUpReadItem(id: "u1-v1-family", kind: "word", sentenceEn: "family", meaningZh: "家庭", image: "cards/fc-27.jpg", audio: "audio/pb-1.02.mp3", audioStart: 19.14, audioEnd: 20.27),
                    PowerUpReadItem(id: "u1-v1-s1", kind: "sentence", sentenceEn: "A man with a book.", meaningZh: "一位拿着书的男士。", image: "cards/fc-29.jpg", audio: nil),
                    PowerUpReadItem(id: "u1-v1-s2", kind: "sentence", sentenceEn: "A boy with a boat.", meaningZh: "一个拿着小船的男孩。", image: "cards/fc-26.jpg", audio: nil),
                    practice("friends-find", "Find the café.", "找一找咖啡馆。", "pages/pb-08.jpg"),
                    practice("friends-who", "Who's this?", "这是谁？", "cards/fc-14.jpg"),
                    practice("friends-is", "Is Jenny a girl?", "珍妮是女孩吗？", "cards/fc-14.jpg"),
                    practice("friends-new", "New friends!", "新朋友！", "pages/pb-08.jpg"),
                ]
            ),
            PowerUpCard(
                id: "u01-l01-c4", type: "wordSpell",
                titleEn: "Spell Vocabulary 1", titleZh: "主动拼词 · 拼出 5 个新词",
                lilyGuideZh: "看图听单词，点字母或用键盘拼出来。",
                spellItems: [
                    PowerUpSpellItem(id: "sp-u1-man", word: "man", hintZh: "男士（3 个字母）", sentenceFrameEn: "A ____ with a book.", image: "cards/fc-29.jpg", audio: "audio/pb-1.02.mp3", audioStart: 46.98, audioEnd: 47.98),
                    PowerUpSpellItem(id: "sp-u1-woman", word: "woman", hintZh: "女士（5 个字母）", sentenceFrameEn: "A ____ with a boy.", image: "cards/fc-30.jpg", audio: "audio/pb-1.02.mp3", audioStart: 61.85, audioEnd: 63.00),
                    PowerUpSpellItem(id: "sp-u1-boy", word: "boy", hintZh: "男孩（3 个字母）", sentenceFrameEn: "A ____ with a boat.", image: "cards/fc-26.jpg", audio: "audio/pb-1.02.mp3", audioStart: 84.74, audioEnd: 85.72),
                    PowerUpSpellItem(id: "sp-u1-girl", word: "girl", hintZh: "女孩（4 个字母）", sentenceFrameEn: "A ____ with crayons.", image: "cards/fc-28.jpg", audio: "audio/pb-1.02.mp3", audioStart: 102.07, audioEnd: 103.20),
                    PowerUpSpellItem(id: "sp-u1-family", word: "family", hintZh: "温馨的一家人（6 个字母）", sentenceFrameEn: "A ____ in the café.", image: "cards/fc-27.jpg", audio: "audio/pb-1.02.mp3", audioStart: 19.14, audioEnd: 20.27),
                ]
            ),
            matchObjects,
            PowerUpCard(
                id: "u01-l01-c5", type: "officialActivity",
                titleEn: "Listen and choose the colour (AB p.8)", titleZh: "听音配色（4 题）",
                lilyGuideZh: "听一听，给每件物品选颜色。",
                activityMode: "colourPick", referenceImage: "pages/ab-08.jpg", activityAudio: "audio/ab-1.01.mp3",
                items: [
                    PowerUpActivityItem(id: "ab8-1", promptEn: "1. A man with a book", promptZh: "例题 · 书本是什么颜色？", image: "cards/fc-23.jpg", options: ["purple", "orange", "yellow", "green"], optionImages: nil, correctIndex: 0, feedbackZh: "答对啦！书本是紫色的！", audioStart: 0.55, audioEnd: 7.65),
                    PowerUpActivityItem(id: "ab8-2", promptEn: "2. A woman with a cat", promptZh: "第 2 题：小猫是什么颜色？", image: "cards/fc-25.jpg", options: ["purple", "orange", "yellow", "green"], optionImages: nil, correctIndex: 1, feedbackZh: "太棒啦！小猫是橙色的！", audioStart: 11.50, audioEnd: 19.25),
                    PowerUpActivityItem(id: "ab8-3", promptEn: "3. A girl with a boat", promptZh: "第 3 题：小船是什么颜色？", image: "cards/fc-22.jpg", options: ["purple", "orange", "yellow", "green"], optionImages: nil, correctIndex: 2, feedbackZh: "听得真准！小船是黄色的！", audioStart: 23.15, audioEnd: 30.55),
                    PowerUpActivityItem(id: "ab8-4", promptEn: "4. A boy with a bird", promptZh: "第 4 题：小鸟是什么颜色？", image: "cards/fc-21.jpg", options: ["purple", "orange", "yellow", "green"], optionImages: nil, correctIndex: 3, feedbackZh: "答对了！小鸟是绿色的！", audioStart: 34.35, audioEnd: 41.85),
                ]
            ),
            vocabularySheet
        ]
    ),

    // L02: Language Practice 1 (PB/AB p.9 — includes PB 1.05 + AB 1.02 + AB 1.03!)
    PowerUpLesson(
        id: "u01-l02", order: 2, kind: "language1", badge: "Language Practice 1",
        title: "What's your name? How old are you?", titleZh: "问姓名和年龄", pbPage: 9, abPage: 9,
        outcomeZh: "互问姓名和年龄，试着自己组句并朗读。",
        lilyOpeningZh: "听听小伙伴叫什么名字，今年几岁。",
        cards: [
            PowerUpCard(
                id: "u01-l02-c1", type: "videoPlayer",
                titleEn: "Language Practice 1 Rhyme Video", titleZh: "说唱短片 · 姓名与年龄",
                lilyGuideZh: "跟着视频里的两位小朋友大声问名字和年龄吧！",
                videoFile: "videos/u1-02-lp1.mp4", vttFile: "videos/u1-02-lp1.vtt",
                altAudioTitleZh: "纯音频说唱 (1.04)", altAudioFile: "audio/pb-1.04.mp3"
            ),
            PowerUpCard(
                id: "u01-l02-c2", type: "officialActivity",
                titleEn: "Listen and choose the number (PB p.9)", titleZh: "选出每位小伙伴的年龄（4 题）",
                lilyGuideZh: "逐题听对应小朋友的年龄片段，选出正确数字！",
                activityMode: "chooseNumber", referenceImage: "pages/pb-09.jpg", activityAudio: "audio/pb-1.05.mp3",
                items: [
                    PowerUpActivityItem(id: "pb9-anna", promptEn: "1. Anna", promptZh: "例题 · 安娜几岁了？", image: "cards/fc-15.jpg", options: ["4", "6"], optionImages: nil, correctIndex: 1, feedbackZh: "答对啦！安娜六岁了。", audioStart: 15.80, audioEnd: 21.00),
                    PowerUpActivityItem(id: "pb9-matt", promptEn: "2. Matt", promptZh: "第 2 题：马特（Matt）几岁了？", image: "cards/fc-16.jpg", options: ["2", "4"], optionImages: nil, correctIndex: 1, feedbackZh: "听得很仔细！马特四岁了。", audioStart: 23.80, audioEnd: 31.6),
                    PowerUpActivityItem(id: "pb9-jim", promptEn: "3. Jim", promptZh: "第 3 题：吉姆（Jim）几岁了？", image: "cards/fc-13.jpg", options: ["3", "5"], optionImages: nil, correctIndex: 1, feedbackZh: "真聪明！吉姆五岁了。", audioStart: 31.80, audioEnd: 38.20),
                    PowerUpActivityItem(id: "pb9-jenny", promptEn: "4. Jenny", promptZh: "第 4 题：珍妮（Jenny）几岁了？", image: "cards/fc-14.jpg", options: ["5", "6"], optionImages: nil, correctIndex: 0, feedbackZh: "没错！珍妮和吉姆是五岁双胞胎。", audioStart: 38.08, audioEnd: 41.46),
                ]
            ),
            PowerUpCard(
                id: "u01-l02-c3", type: "officialActivity",
                titleEn: "Listen to the questions and answers · AB 9", titleZh: "问名字，还是问年龄？",
                lilyGuideZh: "听前两段，分清在问什么。再听后两段，说说小朋友几岁。",
                activityMode: "listenAndFind", referenceImage: "pages/ab-09.jpg", activityAudio: "audio/ab-1.02.mp3",
                items: [
                    question("ab9-talk-1", "", "例题 · 听对话，问的是什么？", choices: ["名字", "年龄"], answer: "名字",
                             feedback: "What’s your name? 问的是名字。", clip: (0.65, 11.2)),
                    question("ab9-talk-2", "", "这次问的是什么？", choices: ["名字", "年龄"], answer: "年龄",
                             feedback: "How old are you? 问的是年龄。", clip: (14.25, 22.8)),
                    question("ab9-talk-3", "", "两个人说自己都是几岁？", choices: ["4", "5", "6"], answer: "5",
                             feedback: "两个人都说 five，都是五岁。", clip: (25.9, 36.9)),
                    question("ab9-talk-4", "", "回答问题的小朋友几岁了？", choices: ["4", "5", "6"], answer: "6",
                             feedback: "I’m six. 我六岁了。", clip: (40.15, 47.7))
                ],
                paperGuideZh: "熟悉人物后，也可以给原页上的四幅对话图标号。"
            ),
            PowerUpCard(
                id: "u01-l02-c4", type: "officialActivity",
                titleEn: "Listen and choose ✓ or ✗ (AB p.9 Act 2)", titleZh: "年龄牌举对了吗？（5 题）",
                lilyGuideZh: "对照题目里的数字，听小朋友说自己几岁。一样选勾，不一样选叉。",
                activityMode: "tickOrCross", referenceImage: "pages/ab-09.jpg", activityAudio: "audio/ab-1.03.mp3",
                items: [
                    PowerUpActivityItem(id: "ab9-jim", promptEn: "3", promptZh: "例题 · 录音里的年龄和举牌的数字相同吗？", image: "cards/fc-13.jpg", options: ["✓", "✗"], optionImages: nil, correctIndex: 1, feedbackZh: "判断正确！吉姆五岁，不是三岁。", audioStart: 0.75, audioEnd: 5.30),
                    PowerUpActivityItem(id: "ab9-jenny", promptEn: "5", promptZh: "录音里的年龄和举牌的数字相同吗？", image: "cards/fc-14.jpg", options: ["✓", "✗"], optionImages: nil, correctIndex: 0, feedbackZh: "答对啦！珍妮五岁。", audioStart: 6.65, audioEnd: 11.45),
                    PowerUpActivityItem(id: "ab9-matt", promptEn: "2", promptZh: "录音里的年龄和举牌的数字相同吗？", image: "cards/fc-16.jpg", options: ["✓", "✗"], optionImages: nil, correctIndex: 1, feedbackZh: "对啦！马特四岁，不是两岁。", audioStart: 12.80, audioEnd: 17.30),
                    PowerUpActivityItem(id: "ab9-anna", promptEn: "6", promptZh: "录音里的年龄和举牌的数字相同吗？", image: "cards/fc-15.jpg", options: ["✓", "✗"], optionImages: nil, correctIndex: 0, feedbackZh: "真棒！安娜六岁。", audioStart: 18.60, audioEnd: 22.80),
                    PowerUpActivityItem(id: "ab9-cameron", promptEn: "4", promptZh: "录音里的年龄和举牌的数字相同吗？", image: "cards/fc-19.jpg", options: ["✓", "✗"], optionImages: nil, correctIndex: 1, feedbackZh: "答对了！卡梅隆才一岁呢。", audioStart: 24.05, audioEnd: 28.50),
                ]
            ),
            PowerUpCard(
                id: "u01-l02-c5", type: "sentenceBuild",
                titleEn: "Build & Read · Name and Age", titleZh: "句型拼装与朗读 · 问姓名与年龄",
                lilyGuideZh: "把打乱的词块组成核心问答句，也可以切到键盘整句拼写，拼完再大声读一遍！",
                sentenceItems: [
                    PowerUpSentenceItem(id: "sb-u1l2-1", sentenceEn: "What's your name?", words: ["What's", "your", "name"], punctuation: "?", hintZh: "问别人「你叫什么名字？」", image: "cards/fc-14.jpg", audio: nil),
                    PowerUpSentenceItem(id: "sb-u1l2-2", sentenceEn: "My name's Anna.", words: ["My", "name's", "Anna"], punctuation: ".", hintZh: "回答「我的名字是安娜。」", image: "cards/fc-15.jpg", audio: nil),
                    PowerUpSentenceItem(id: "sb-u1l2-3", sentenceEn: "How old are you?", words: ["How", "old", "are", "you"], punctuation: "?", hintZh: "问别人「你今年几岁了？」", image: "cards/fc-13.jpg", audio: nil),
                    PowerUpSentenceItem(id: "sb-u1l2-4", sentenceEn: "I'm five.", words: ["I'm", "five"], punctuation: ".", hintZh: "回答「我今年五岁。」", image: "cards/fc-13.jpg", audio: nil),
                ]
            ),
            PowerUpCard(
                id: "twins", type: "readAloud", titleEn: "We’re twins!", titleZh: "自我介绍与双胞胎",
                lilyGuideZh: "听一听谁的年龄相同，再试试用英语介绍自己。",
                readItems: [
                    practice("friends-twins", "twins", "双胞胎", "pages/pb-09.jpg", word: true),
                    practice("friends-five", "Jenny's five.", "珍妮五岁了。", "cards/fc-14.jpg"),
                    practice("friends-we", "We're twins!", "我们是双胞胎！", "pages/pb-09.jpg", track: "pb-1.05", clip: (41.58, 46.39))
                ]
            ),
            balloonSheet,
            PowerUpCard(
                id: "u01-l02-c6", type: "rolePlayMission",
                titleEn: "Talk to Cameron (PB p.9)", titleZh: "开口任务 · 和小猫卡梅隆聊聊天",
                lilyGuideZh: "听卡梅隆问你叫什么、几岁了。每次回答一个问题，可以用喜欢的名字。",
                replyTurns: [
                    PowerUpReplyTurn(questionEn: "What's your name?", sampleEn: "My name's Sam.", audioStart: 12.13, audioEnd: 14.4),
                    PowerUpReplyTurn(questionEn: "How old are you?", sampleEn: "I'm six.", audioStart: 19.83, audioEnd: 22.54)
                ],
                missionAudio: "audio/pb-1.06.mp3",
                previewImages: ["cards/fc-19.jpg"],
                cloudStarterZh: "我刚学完 Power Up 0 第一单元第 2 课，能像小猫 Cameron 一样用简单的英文问问我的名字和年龄吗？"
            )
        ]
    ),

    // L03: Vocabulary 2 and Song (PB/AB p.10 — includes AB 1.04 + AB 1.05!)
    PowerUpLesson(
        id: "u01-l03", order: 3, kind: "vocabulary2", badge: "Vocabulary 2 & Song",
        title: "More family & Song", titleZh: "家庭成员歌", pbPage: 10, abPage: 10,
        outcomeZh: "会唱家庭歌与 K 歌伴奏，读准并拼写 mum, dad, brother, sister, pet，通关 AB p.10 全部两题。",
        lilyOpeningZh: "跟唱家庭歌，看看照片里有哪些家人。",
        cards: [
            PowerUpCard(
                id: "u01-l03-c1", type: "videoPlayer",
                titleEn: "Vocabulary 2 Song Animation", titleZh: "家庭歌曲动画 · 原唱与 K 歌伴奏",
                lilyGuideZh: "大屏跟着动画学唱，唱熟后点纯伴奏按钮自己当主唱！",
                videoFile: "videos/u1-03-song.mp4", vttFile: "videos/u1-03-song.vtt",
                altAudioTitleZh: "K 歌纯伴奏版 (1.08)", altAudioFile: "audio/pb-1.08.mp3"
            ),
            PowerUpCard(
                id: "family-song", type: "pageExplore", titleEn: "Sing, point and say · PB 10", titleZh: "家庭歌 · 看编号说家人",
                lilyGuideZh: "先听原唱，照着一到五的编号说出家人，再点他们核对。", pageImages: ["pages/pb-10.jpg"],
                audioTracks: [recording("pb-1.07", "听家庭歌原唱"), recording("pb-1.08", "跟伴奏唱")],
                hotspots: [
                    point("family-1", "pet", "1 · 宠物", 0.17, 0.49), point("family-2", "dad", "2 · 爸爸", 0.462, 0.423),
                    point("family-3", "mum", "3 · 妈妈", 0.65, 0.466), point("family-4", "brother", "4 · 兄弟", 0.38, 0.72),
                    point("family-5", "sister", "5 · 姐妹", 0.60, 0.72)
                ]
            ),
            PowerUpCard(
                id: "u01-l03-c2", type: "readAloud",
                titleEn: "Read & Speak · More Family Words", titleZh: "词句朗读 · 5 个家庭词与介绍句",
                lilyGuideZh: "先听一遍，再试着介绍家人。",
                readItems: [
                    PowerUpReadItem(id: "u1-v2-mum", kind: "word", sentenceEn: "mum", meaningZh: "妈妈", image: "cards/fc-33.jpg", audio: nil),
                    PowerUpReadItem(id: "u1-v2-dad", kind: "word", sentenceEn: "dad", meaningZh: "爸爸", image: "cards/fc-32.jpg", audio: nil),
                    PowerUpReadItem(id: "u1-v2-brother", kind: "word", sentenceEn: "brother", meaningZh: "哥哥/弟弟", image: "cards/fc-31.jpg", audio: nil),
                    PowerUpReadItem(id: "u1-v2-sister", kind: "word", sentenceEn: "sister", meaningZh: "姐姐/妹妹", image: "cards/fc-35.jpg", audio: nil),
                    PowerUpReadItem(id: "u1-v2-pet", kind: "word", sentenceEn: "pet", meaningZh: "宠物", image: "cards/fc-34.jpg", audio: nil),
                    PowerUpReadItem(id: "u1-v2-s1", kind: "sentence", sentenceEn: "This is our family.", meaningZh: "这是我们的家。", image: "cards/fc-27.jpg", audio: nil),
                    PowerUpReadItem(id: "u1-v2-s2", kind: "sentence", sentenceEn: "Jenny's my sister.", meaningZh: "珍妮是我的姐妹。", image: "cards/fc-35.jpg", audio: nil),
                    PowerUpReadItem(id: "u1-v2-s3", kind: "sentence", sentenceEn: "Jim's my brother.", meaningZh: "吉姆是我的兄弟。", image: "cards/fc-31.jpg", audio: nil),
                ]
            ),
            PowerUpCard(
                id: "u01-l03-c3", type: "wordSpell",
                titleEn: "Spell Vocabulary 2", titleZh: "主动拼词 · 拼出 5 个家人词",
                lilyGuideZh: "看着图卡、听清晰单词读音，把 5 个家庭成员词拼出来！",
                spellItems: [
                    PowerUpSpellItem(id: "sp-u1-mum", word: "mum", hintZh: "温柔的妈妈（3 个字母）", sentenceFrameEn: "This is our ____.", image: "cards/fc-33.jpg", audio: nil),
                    PowerUpSpellItem(id: "sp-u1-dad", word: "dad", hintZh: "慈爱的爸爸（3 个字母）", sentenceFrameEn: "This is our ____.", image: "cards/fc-32.jpg", audio: nil),
                    PowerUpSpellItem(id: "sp-u1-pet", word: "pet", hintZh: "图里的猫和鸟都可以做宠物（3 个字母）", sentenceFrameEn: "This is our ____.", image: "cards/fc-34.jpg", audio: nil),
                    PowerUpSpellItem(id: "sp-u1-sister", word: "sister", hintZh: "珍妮是吉姆的姐姐/妹妹（6 个字母）", sentenceFrameEn: "Jenny's my ____.", image: "cards/fc-35.jpg", audio: nil),
                    PowerUpSpellItem(id: "sp-u1-brother", word: "brother", hintZh: "吉姆是珍妮的哥哥/弟弟（7 个字母）", sentenceFrameEn: "Jim's my ____.", image: "cards/fc-31.jpg", audio: nil),
                ]
            ),
            PowerUpCard(
                id: "u01-l03-c4", type: "officialActivity",
                titleEn: "Listen and number (AB p.10 Act 1)", titleZh: "给四张家庭照编号（4 题）",
                lilyGuideZh: "听家人和物品的描述，选出对应的照片。",
                activityMode: "chooseNumber", referenceImage: "pages/ab-10.jpg", activityAudio: "audio/ab-1.04.mp3",
                items: [
                    PowerUpActivityItem(id: "ab10n-1", promptEn: "Recording 1", promptZh: "例题 · 第 1 段对应哪幅图？", image: nil, options: positions, optionImages: nil, correctIndex: 2, feedbackZh: "答对啦！左下是爸爸和橘猫（编号 1）。", audioStart: 7.65, audioEnd: 13.60),
                    PowerUpActivityItem(id: "ab10n-2", promptEn: "Recording 2", promptZh: "第 2 段对应哪幅图？", image: nil, options: positions, optionImages: nil, correctIndex: 0, feedbackZh: "没错！左上是哥哥和黄鸟（编号 2）。", audioStart: 16.75, audioEnd: 22.80),
                    PowerUpActivityItem(id: "ab10n-3", promptEn: "Recording 3", promptZh: "第 3 段对应哪幅图？", image: nil, options: positions, optionImages: nil, correctIndex: 1, feedbackZh: "听得真准！右上是姐姐和红书（编号 3）。", audioStart: 26.05, audioEnd: 32.10),
                    PowerUpActivityItem(id: "ab10n-4", promptEn: "Recording 4", promptZh: "第 4 段对应哪幅图？", image: nil, options: positions, optionImages: nil, correctIndex: 3, feedbackZh: "答对了！右下是妈妈和绿书（编号 4）。", audioStart: 35.35, audioEnd: 41.00),
                ]
            ),
            PowerUpCard(
                id: "u01-l03-c5", type: "officialActivity",
                titleEn: "Who is in Jim's family? (AB p.10 Act 2)", titleZh: "听称呼，找家人和宠物",
                lilyGuideZh: "听一听，选出录音里提到的四个称呼。",
                activityMode: "multiPick", referenceImage: "pages/ab-10.jpg", activityAudio: "audio/ab-1.05.mp3",
                items: [
                    PowerUpActivityItem(id: "jim-dad", promptEn: "dad", promptZh: "爸爸", image: "cards/fc-32.jpg", options: [], optionImages: nil, correctIndex: 0, feedbackZh: ""),
                    PowerUpActivityItem(id: "jim-matt", promptEn: "boy", promptZh: "男孩", image: "cards/fc-26.jpg", options: [], optionImages: nil, correctIndex: 0, feedbackZh: ""),
                    PowerUpActivityItem(id: "jim-self", promptEn: "brother", promptZh: "兄弟", image: "cards/fc-31.jpg", options: [], optionImages: nil, correctIndex: 0, feedbackZh: ""),
                    PowerUpActivityItem(id: "jim-anna", promptEn: "girl", promptZh: "女孩", image: "cards/fc-28.jpg", options: [], optionImages: nil, correctIndex: 0, feedbackZh: ""),
                    PowerUpActivityItem(id: "jim-sister", promptEn: "sister", promptZh: "姐妹", image: "cards/fc-35.jpg", options: [], optionImages: nil, correctIndex: 0, feedbackZh: ""),
                    PowerUpActivityItem(id: "jim-pet", promptEn: "pet", promptZh: "宠物", image: "cards/fc-34.jpg", options: [], optionImages: nil, correctIndex: 0, feedbackZh: ""),
                    PowerUpActivityItem(id: "jim-mum", promptEn: "mum", promptZh: "妈妈", image: "cards/fc-33.jpg", options: [], optionImages: nil, correctIndex: 0, feedbackZh: ""),
                ],
                multiPickTargetIDs: ["jim-dad", "jim-sister", "jim-pet", "jim-mum"]
            ),
            speakAbout("family-snap", "Family Snap!", "找相同的家人", guide: "找找哪两张是兄弟，哪两张是宠物。跟着说一说。",
               page: "vocab-2", prompts: ["Two brothers. Snap!", "Two pets. Snap!"],
               paper: "剪下两组卡片，背面朝上。两人同时翻一张，说出家人称呼。一样时喊一声，收下这一对。",
               previews: ["cards/fc-31.jpg", "cards/fc-34.jpg", "cards/fc-34.jpg", "cards/fc-31.jpg"])
        ]
    ),

    // L04: Language Practice 2 (PB/AB p.11 — includes PB 1.10 + PB 1.11 + PB 1.12 + AB 1.06 + AB 1.07!)
    PowerUpLesson(
        id: "u01-l04", order: 4, kind: "language2", badge: "Language Practice 2",
        title: "He's / She's ...", titleZh: "他和她几岁", pbPage: 11, abPage: 11,
        outcomeZh: "掌握 He's / She's / isn't，完整通关 PB p.11 与 AB p.11 全部五组听力题并主动组句朗读。",
        lilyOpeningZh: "看动画，猜猜他们几岁。",
        cards: [
            PowerUpCard(
                id: "u01-l04-c1", type: "videoPlayer",
                titleEn: "Language Practice 2 Rhyme Video", titleZh: "说唱短片 · 拍手与跺脚",
                lilyGuideZh: "说到肯定回答拍拍手，说到否定回答跺跺脚！",
                videoFile: "videos/u1-04-lp2.mp4", vttFile: "videos/u1-04-lp2.vtt",
                altAudioTitleZh: "纯音频说唱 (1.09)", altAudioFile: "audio/pb-1.09.mp3"
            ),
            PowerUpCard(
                id: "u01-l04-c2", type: "officialActivity",
                titleEn: "Listen and point (PB p.11 Act 2)", titleZh: "听年龄，找图号",
                lilyGuideZh: "听听是男孩还是女孩、几岁了，再找衣服上有这个数字的人。",
                activityMode: "chooseNumber", referenceImage: "pages/pb-11.jpg", activityAudio: "audio/pb-1.10.mp3",
                items: [
                    PowerUpActivityItem(id: "pb10-1", promptEn: "1. Which picture?", promptZh: "听年龄和人物，选出对应的图号。", image: nil, options: ["4", "3", "2", "1"], optionImages: nil, correctIndex: 0, feedbackZh: "答对啦！Look at this boy. He's six.", audioStart: 0.85, audioEnd: 4.40),
                    PowerUpActivityItem(id: "pb10-2", promptEn: "2. Which picture?", promptZh: "听年龄和人物，选出对应的图号。", image: nil, options: ["4", "3", "2", "1"], optionImages: nil, correctIndex: 1, feedbackZh: "听得真准！Look at this girl. She's five.", audioStart: 7.65, audioEnd: 11.80),
                    PowerUpActivityItem(id: "pb10-3", promptEn: "3. Which picture?", promptZh: "听年龄和人物，选出对应的图号。", image: nil, options: ["4", "3", "2", "1"], optionImages: nil, correctIndex: 2, feedbackZh: "没错！Look at this boy. He's four.", audioStart: 15.10, audioEnd: 19.20),
                    PowerUpActivityItem(id: "pb10-4", promptEn: "4. Which picture?", promptZh: "听年龄和人物，选出对应的图号。", image: nil, options: ["4", "3", "2", "1"], optionImages: nil, correctIndex: 3, feedbackZh: "答对了！Look at this girl. She's six.", audioStart: 22.50, audioEnd: 26.40),
                ]
            ),
            PowerUpCard(
                id: "u01-l04-c3", type: "officialActivity",
                titleEn: "Listen and choose the number (PB p.11 Act 3)", titleZh: "萨姆和金几岁？（2 题）",
                lilyGuideZh: "两段对话已经分开啦！逐段听，选出萨姆和金的年龄。",
                activityMode: "chooseNumber", referenceImage: "pages/pb-11.jpg", activityAudio: "audio/pb-1.11.mp3",
                items: [
                    PowerUpActivityItem(id: "pb11-sam", promptEn: "1. Sam (brother)", promptZh: "第 1 段：左图男孩萨姆（Sam）几岁？", image: nil, options: ["2", "4", "5", "6"], optionImages: nil, correctIndex: 1, feedbackZh: "答对啦！萨姆四岁了。", audioStart: 0.40, audioEnd: 18.80),
                    PowerUpActivityItem(id: "pb11-kim", promptEn: "2. Kim (friend)", promptZh: "第 2 段：右图女孩金（Kim）几岁？", image: nil, options: ["2", "4", "5", "6"], optionImages: nil, correctIndex: 3, feedbackZh: "听得真准！金六岁了。", audioStart: 20.75, audioEnd: 51.50),
                ]
            ),
            PowerUpCard(
                id: "u01-l04-c4", type: "officialActivity",
                titleEn: "Look, listen and say yes or no (PB p.11 Act 4)", titleZh: "教材练习 4 · 6 句快问快答判对错",
                lilyGuideZh: "照片里的男孩四岁，女孩六岁。听听录音说得对不对。",
                activityMode: "tickOrCross", referenceImage: "pages/pb-11.jpg", activityAudio: "audio/pb-1.12.mp3",
                items: [
                    PowerUpActivityItem(id: "pb11-q1", promptEn: "Sentence 1", promptZh: "男孩 4 岁，女孩 6 岁。录音说得对吗？", image: nil, options: ["✓", "✗"], optionImages: nil, correctIndex: 1, feedbackZh: "判断正确！萨姆是四岁。", audioStart: 0.55, audioEnd: 4.85),
                    PowerUpActivityItem(id: "pb11-q2", promptEn: "Sentence 2", promptZh: "男孩 4 岁，女孩 6 岁。录音说得对吗？", image: nil, options: ["✓", "✗"], optionImages: nil, correctIndex: 1, feedbackZh: "判断正确！萨姆不是六岁。", audioStart: 8.00, audioEnd: 13.05),
                    PowerUpActivityItem(id: "pb11-q3", promptEn: "Sentence 3", promptZh: "男孩 4 岁，女孩 6 岁。录音说得对吗？", image: nil, options: ["✓", "✗"], optionImages: nil, correctIndex: 0, feedbackZh: "答对啦！萨姆正好四岁。", audioStart: 16.10, audioEnd: 21.00),
                    PowerUpActivityItem(id: "pb11-q4", promptEn: "Sentence 4", promptZh: "男孩 4 岁，女孩 6 岁。录音说得对吗？", image: nil, options: ["✓", "✗"], optionImages: nil, correctIndex: 0, feedbackZh: "没错！金就是六岁。", audioStart: 24.10, audioEnd: 29.20),
                    PowerUpActivityItem(id: "pb11-q5", promptEn: "Sentence 5", promptZh: "男孩 4 岁，女孩 6 岁。录音说得对吗？", image: nil, options: ["✓", "✗"], optionImages: nil, correctIndex: 1, feedbackZh: "很棒！金不是两岁。", audioStart: 32.30, audioEnd: 37.00),
                    PowerUpActivityItem(id: "pb11-q6", promptEn: "Sentence 6", promptZh: "男孩 4 岁，女孩 6 岁。录音说得对吗？", image: nil, options: ["✓", "✗"], optionImages: nil, correctIndex: 1, feedbackZh: "小女孩六岁了。", audioStart: 40.20, audioEnd: 45.10),
                ]
            ),
            PowerUpCard(
                id: "u01-l04-c5", type: "officialActivity",
                titleEn: "Listen and choose the right person (AB p.11 Act 1)", titleZh: "听否定句选出正确家人（4 题）",
                lilyGuideZh: "听清楚哪一位才是录音介绍的家人，在每组图里选一个。",
                activityMode: "chooseNumber", referenceImage: "pages/ab-11.jpg", activityAudio: "audio/ab-1.06.mp3",
                items: [
                    PowerUpActivityItem(id: "ab11t-1", promptEn: "1. Left (mum) or Right (sister)?", promptZh: "例题 · 录音说的是左边妈妈还是右边姐妹？", image: nil, options: ["左 · mum", "右 · sister"], optionImages: nil, correctIndex: 1, feedbackZh: "答对啦！This isn't my mum, this is my sister.", audioStart: 0.60, audioEnd: 7.50),
                    PowerUpActivityItem(id: "ab11t-2", promptEn: "2. Left (brother) or Right (dad)?", promptZh: "第 2 组：录音说的是左边弟弟还是右边爸爸？", image: nil, options: ["左 · brother", "右 · dad"], optionImages: nil, correctIndex: 1, feedbackZh: "听得真准！This isn't my brother, this is my dad.", audioStart: 10.55, audioEnd: 17.40),
                    PowerUpActivityItem(id: "ab11t-3", promptEn: "3. Left (sister) or Right (mum)?", promptZh: "第 3 组：录音说的是左边姐妹还是右边妈妈？", image: nil, options: ["左 · sister", "右 · mum"], optionImages: nil, correctIndex: 1, feedbackZh: "没错！This isn't my sister, this is my mum.", audioStart: 20.60, audioEnd: 27.50),
                    PowerUpActivityItem(id: "ab11t-4", promptEn: "4. Left (brother) or Right (dad)?", promptZh: "第 4 组：录音说的是左边弟弟还是右边爸爸？", image: nil, options: ["左 · brother", "右 · dad"], optionImages: nil, correctIndex: 0, feedbackZh: "答对了！This isn't my dad, this is my brother.", audioStart: 30.60, audioEnd: 37.30),
                ]
            ),
            activity("ab11-frames", "Find the family · AB 11", "先听描述，找到照片",
                     guide: "注意听谁和谁在一起，再找出对应的照片。", page: "ab-11", mode: "listenAndFind", track: "ab-1.07",
                     items: [
                         question("frame-1", "1", "例题 · 哪张照片？", choices: positions, answer: "左下", feedback: "小妹妹和爸爸妈妈在一起。", clip: (4.16, 15.35)),
                         question("frame-2", "2", "哪张照片？", choices: positions, answer: "右下", feedback: "四岁的男孩和爸爸在一起。", clip: (21.9, 31.6)),
                         question("frame-3", "3", "哪张照片？", choices: positions, answer: "左上", feedback: "六岁的女孩和妈妈、小猫在一起。", clip: (38.71, 47.55)),
                         question("frame-4", "4", "哪张照片？", choices: positions, answer: "右上", feedback: "妈妈和两个孩子在一起。", clip: (54.4, 62.15))
                     ]),
            PowerUpCard(
                id: "u01-l04-c6", type: "officialActivity",
                titleEn: "Choose the frame colours (AB p.11 Act 2)", titleZh: "给相框选颜色",
                lilyGuideZh: "逐题听 4 段家庭描述，给对应的相框选颜色！",
                activityMode: "colourPick", referenceImage: "pages/ab-11.jpg", activityAudio: "audio/ab-1.07.mp3",
                items: [
                    PowerUpActivityItem(id: "ab11-bl", promptEn: "Recording 1", promptZh: "例题 · 给左下的相框选颜色。", image: nil, options: ["green", "red", "purple", "blue"], optionImages: nil, correctIndex: 0, feedbackZh: "对了！是绿色相框。", audioStart: 0.65, audioEnd: 15.35),
                    PowerUpActivityItem(id: "ab11-br", promptEn: "Recording 2", promptZh: "给右下的相框选颜色。", image: nil, options: ["green", "red", "purple", "blue"], optionImages: nil, correctIndex: 1, feedbackZh: "对了！是红色相框。", audioStart: 18.40, audioEnd: 31.60),
                    PowerUpActivityItem(id: "ab11-tl", promptEn: "Recording 3", promptZh: "给左上的相框选颜色。", image: nil, options: ["green", "red", "purple", "blue"], optionImages: nil, correctIndex: 2, feedbackZh: "对了！是紫色相框。", audioStart: 34.75, audioEnd: 47.55),
                    PowerUpActivityItem(id: "ab11-tr", promptEn: "Recording 4", promptZh: "给右上的相框选颜色。", image: nil, options: ["green", "red", "purple", "blue"], optionImages: nil, correctIndex: 3, feedbackZh: "答对了！是蓝色相框。", audioStart: 50.65, audioEnd: 62.15),
                ]
            ),
            PowerUpCard(
                id: "u01-l04-c7", type: "sentenceBuild",
                titleEn: "Build & Read · He's / She's ...", titleZh: "句型拼装与朗读 · 介绍他/她",
                lilyGuideZh: "把词块组成介绍他或她的英文句，拼好后再大声读一遍！",
                sentenceItems: [
                    PowerUpSentenceItem(id: "sb-u1l4-1", sentenceEn: "He's my brother.", words: ["He's", "my", "brother"], punctuation: ".", hintZh: "介绍「他是我的哥哥/弟弟。」", image: "cards/fc-31.jpg", audio: nil),
                    PowerUpSentenceItem(id: "sb-u1l4-2", sentenceEn: "She's my friend.", words: ["She's", "my", "friend"], punctuation: ".", hintZh: "介绍「她是我的朋友。」", image: "cards/fc-28.jpg", audio: nil),
                    PowerUpSentenceItem(id: "sb-u1l4-3", sentenceEn: "She isn't three.", words: ["She", "isn't", "three"], punctuation: ".", hintZh: "否定句「她不是三岁。」", image: "cards/fc-15.jpg", audio: nil),
                ]
            ),
            PowerUpCard(
                id: "ask-age", type: "rolePlayMission", titleEn: "How old is she?", titleZh: "换角色问年龄",
                lilyGuideZh: "轮流扮演提问和回答的人。猜错了，试着说出正确年龄。",
                speakingPromptsEn: ["How old is he?", "He's four.", "Is he four?", "Yes, he is.", "Is she four?", "No, she isn't.", "She's six.", "How old is she?"],
                previewImages: ["pages/pb-11.jpg"]
            ),
            listeningSheet
        ]
    ),

    // L05: Literature 1 (PB p.12–13 / AB p.12)
    PowerUpLesson(
        id: "u01-l05", order: 5, kind: "literature1", badge: "Literature · Part 1",
        title: "Home time (Story)", titleZh: "放学啦", pbPage: 12, abPage: 12,
        outcomeZh: "听懂放学故事 Home time，完成故事理解判断，并大声朗读故事重点台词。",
        lilyOpeningZh: "放学时间到啦！梅和新朋友本在教室里等家人来接，点画面听故事台词、做判断，再大声读出来！",
        cards: [
            homeTimeFirst,
            homeTimeSecond,
            PowerUpCard(
                id: "u01-l05-c2", type: "officialActivity",
                titleEn: "Story Check · Tick or Cross (TB12)", titleZh: "故事小侦探 · 逐题判断（4 题）",
                lilyGuideZh: "逐题回答这 4 道故事小判断，对了点勾，错了点叉！",
                activityMode: "tickOrCross", referenceImage: "pages/pb-13.jpg", activityAudio: "audio/pb-1.13.mp3",
                items: [
                    PowerUpActivityItem(id: "ht-q1", promptEn: "1. Ben and May are friends.", promptZh: "第 1 题：本和梅是好朋友，对吗？", image: nil, options: ["✓", "✗"], optionImages: nil, correctIndex: 0, feedbackZh: "答对啦！他们是新认识的好朋友。", audioStart: homeTime[2].start, audioEnd: homeTime[2].end),
                    PowerUpActivityItem(id: "ht-q2", promptEn: "2. Ben is six. May is five.", promptZh: "第 2 题：本六岁，梅五岁，对吗？", image: nil, options: ["✓", "✗"], optionImages: nil, correctIndex: 0, feedbackZh: "对了，本六岁，梅五岁。", audioStart: homeTime[2].start, audioEnd: homeTime[2].end),
                    PowerUpActivityItem(id: "ht-q3", promptEn: "3. Tom's dad is Ben's dad.", promptZh: "第 3 题：先走进门的叔叔是本的爸爸吗？", image: nil, options: ["✓", "✗"], optionImages: nil, correctIndex: 1, feedbackZh: "没错，那是汤姆的爸爸，不是本的爸爸。", audioStart: homeTime[4].start, audioEnd: homeTime[4].end),
                    PowerUpActivityItem(id: "ht-q4", promptEn: "4. The teacher is Ben's mum!", promptZh: "第 4 题：原来班上的老师就是本的妈妈，对吗？", image: nil, options: ["✓", "✗"], optionImages: nil, correctIndex: 0, feedbackZh: "太棒啦！原来本的妈妈一直在身边！", audioStart: homeTime[7].start, audioEnd: homeTime[7].end),
                ]
            ),
            PowerUpCard(
                id: "u01-l05-c3", type: "readAloud",
                titleEn: "Read the story lines", titleZh: "词句朗读 · 放学啦",
                lilyGuideZh: "每句只读当前这一句清晰英文，听完按麦克风大声配音吧！",
                readItems: [
                    practice("home-school", "school", "学校", "pages/pb-12.jpg", word: true),
                    practice("home-teacher", "teacher", "老师", "pages/pb-12.jpg", word: true),
                    practice("home-time", "home time", "放学时间", "pages/pb-12.jpg", word: true),
                    practice("home-name", "My name's Ben.", "我叫本。", "pages/pb-12.jpg", track: "pb-1.13", clip: (48.51, 50.86)),
                    practice("home-where", "Are they at school?", "他们在学校吗？", "pages/pb-12.jpg"),
                    practice("home-there", "They're at school.", "他们在学校。", "pages/pb-12.jpg"),
                    PowerUpReadItem(id: "ht-r1", kind: "sentence", sentenceEn: "This is my new friend.", meaningZh: "这是我的新朋友。", image: "pages/pb-12.jpg", audio: nil),
                    PowerUpReadItem(id: "ht-r2", kind: "sentence", sentenceEn: "This is my mum.", meaningZh: "这是我的妈妈。", image: "pages/pb-13.jpg", audio: nil),
                    PowerUpReadItem(id: "ht-r3", kind: "sentence", sentenceEn: "Your family is here at school!", meaningZh: "你的家人就在学校里呢！", image: "pages/pb-13.jpg", audio: nil),
                ]
            ),
            homeFamilies,
            speakAbout("home-draw", "Who is in the family?", "介绍两家人", guide: "找一找本的哥哥和两岁的伊娃。听听他们怎么介绍家人，再跟着说。",
               page: "ab-12", prompts: ["This is Ben's brother.", "This is Eva. She's two.", "It's home time."],
               paper: "左边画上本，右边画上梅，介绍他们的家人。你放学时和他们一样吗？")
        ]
    ),

    // L06: Literature 2 (PB p.13 / AB p.13 — includes BOTH AB 1.08 What's this? AND AB 1.09 Colouring!)
    PowerUpLesson(
        id: "u01-l06", order: 6, kind: "literature2", badge: "Literature · Part 2",
        title: "Happy & Worried · Act it out", titleZh: "开心和担心", pbPage: 13, abPage: 13,
        outcomeZh: "识别 happy / worried，完整通关 AB p.13 听音辨物（1.08）与涂色（1.09），完成角色扮演。",
        lilyOpeningZh: "看看谁开心，谁在担心。猜一猜物品，再选出它的颜色。",
        cards: [
            PowerUpCard(
                id: "u01-l06-c1", type: "pageExplore",
                titleEn: "Who is happy? Who is worried? (PB p.13)", titleZh: "情绪点读 · 谁开心？谁担心？",
                lilyGuideZh: "点画面里的情绪瞬间听英文句子，感受故事里大家心情的变化！",
                pageImages: ["pages/pb-13.jpg"],
                audioTracks: [PowerUpAudioTrack(id: "pb-1.13", titleEn: "1.13 Listen again", titleZh: "重温故事配音", file: "audio/pb-1.13.mp3", scriptEn: nil)],
                hotspots: [
                    PowerUpHotspot(id: "emo-1", labelEn: "happy", labelZh: "汤姆看到爸爸来接，好开心！", x: 0.29, y: 0.21, radius: 0.11, spokenEn: "Tom is happy!"),
                    PowerUpHotspot(id: "emo-2", labelEn: "Are you OK?", labelZh: "梅问本还好吗，有点担心他。", x: 0.72, y: 0.44, radius: 0.12, spokenEn: "Are you OK, Ben?"),
                    PowerUpHotspot(id: "emo-3", labelEn: "Everyone is happy!", labelZh: "本的家人团聚，大家都笑了！", x: 0.45, y: 0.72, radius: 0.14, spokenEn: "This is my mum. Everyone is happy!"),
                ]
            ),
            PowerUpCard(
                id: "home-feelings", type: "readAloud", titleEn: "How do they feel?", titleZh: "开心还是担心？",
                lilyGuideZh: "梅为什么担心本？模仿他们的表情，说说自己的感受。", readItems: [
                    practice("feel-happy", "happy", "开心", "pages/pb-13.jpg", word: true),
                    practice("feel-worried", "worried", "担心", "pages/pb-13.jpg", word: true),
                    practice("feel-may", "May is worried.", "梅有点担心。", "pages/pb-13.jpg"),
                    practice("feel-ben", "Ben is happy.", "本很开心。", "pages/pb-13.jpg")
                ]
            ),
            PowerUpCard(
                id: "u01-l06-c2", type: "officialActivity",
                titleEn: "What's this? Listen and check (AB p.13 Act 1)", titleZh: "听音辨认 6 件物品（6 题）",
                lilyGuideZh: "先看图猜一猜再听当前这一题的录音，选出正确的英文单词！",
                activityMode: "chooseNumber", referenceImage: "pages/ab-13.jpg", activityAudio: "audio/ab-1.08.mp3",
                items: [
                    PowerUpActivityItem(id: "ab13w-1", promptEn: "1. What's this?", promptZh: "第 1 题：听到的是什么物品？", image: nil, options: ["bus", "crayon", "bird", "book", "cat", "boat"], optionImages: nil, correctIndex: 0, feedbackZh: "答对啦！It's a bus.", audioStart: 0.55, audioEnd: 6.20),
                    PowerUpActivityItem(id: "ab13w-2", promptEn: "2. What's this?", promptZh: "第 2 题：听到的是什么物品？", image: nil, options: ["bus", "crayon", "bird", "book", "cat", "boat"], optionImages: nil, correctIndex: 1, feedbackZh: "答对啦！It's a crayon.", audioStart: 9.40, audioEnd: 15.10),
                    PowerUpActivityItem(id: "ab13w-3", promptEn: "3. What's this?", promptZh: "第 3 题：听到的是什么物品？", image: nil, options: ["bus", "crayon", "bird", "book", "cat", "boat"], optionImages: nil, correctIndex: 2, feedbackZh: "答对啦！It's a bird.", audioStart: 18.45, audioEnd: 24.40),
                    PowerUpActivityItem(id: "ab13w-4", promptEn: "4. What's this?", promptZh: "第 4 题：听到的是什么物品？", image: nil, options: ["bus", "crayon", "bird", "book", "cat", "boat"], optionImages: nil, correctIndex: 3, feedbackZh: "答对啦！It's a book.", audioStart: 27.80, audioEnd: 33.70),
                    PowerUpActivityItem(id: "ab13w-5", promptEn: "5. What's this?", promptZh: "第 5 题：听到的是什么物品？", image: nil, options: ["bus", "crayon", "bird", "book", "cat", "boat"], optionImages: nil, correctIndex: 4, feedbackZh: "答对啦！It's a cat.", audioStart: 37.00, audioEnd: 42.60),
                    PowerUpActivityItem(id: "ab13w-6", promptEn: "6. What's this?", promptZh: "第 6 题：听到的是什么物品？", image: nil, options: ["bus", "crayon", "bird", "book", "cat", "boat"], optionImages: nil, correctIndex: 5, feedbackZh: "答对了！It's a boat.", audioStart: 45.90, audioEnd: 51.50),
                ]
            ),
            PowerUpCard(
                id: "u01-l06-c3", type: "officialActivity",
                titleEn: "Listen and choose the colour (AB p.13 Act 2)", titleZh: "听音选颜色",
                lilyGuideZh: "听当前这一段录音，给 1 到 6 号物品选出正确颜色！",
                activityMode: "colourPick", referenceImage: "pages/ab-13.jpg", activityAudio: "audio/ab-1.09.mp3",
                items: [
                    PowerUpActivityItem(id: "ab13-1", promptEn: "1. Bus", promptZh: "第 1 题：1 号公交车是什么颜色？", image: "cards/fc-24.jpg", options: ["red", "green", "purple", "yellow", "orange", "blue"], optionImages: nil, correctIndex: 0, feedbackZh: "红色公交车，答对啦！", audioStart: 0.50, audioEnd: 11.15),
                    PowerUpActivityItem(id: "ab13-2", promptEn: "2. Crayon", promptZh: "第 2 题：2 号蜡笔是什么颜色？", image: nil, options: ["red", "green", "purple", "yellow", "orange", "blue"], optionImages: nil, correctIndex: 1, feedbackZh: "绿色蜡笔，真准！", audioStart: 14.20, audioEnd: 24.60),
                    PowerUpActivityItem(id: "ab13-3", promptEn: "3. Bird", promptZh: "第 3 题：3 号小鸟是什么颜色？", image: "cards/fc-21.jpg", options: ["red", "green", "purple", "yellow", "orange", "blue"], optionImages: nil, correctIndex: 2, feedbackZh: "紫色小鸟，答对啦！", audioStart: 27.70, audioEnd: 38.00),
                    PowerUpActivityItem(id: "ab13-4", promptEn: "4. Book", promptZh: "第 4 题：4 号书本是什么颜色？", image: "cards/fc-23.jpg", options: ["red", "green", "purple", "yellow", "orange", "blue"], optionImages: nil, correctIndex: 3, feedbackZh: "黄色书本，太棒了！", audioStart: 41.10, audioEnd: 51.20),
                    PowerUpActivityItem(id: "ab13-5", promptEn: "5. Cat", promptZh: "第 5 题：5 号小猫是什么颜色？", image: "cards/fc-25.jpg", options: ["red", "green", "purple", "yellow", "orange", "blue"], optionImages: nil, correctIndex: 4, feedbackZh: "橙色小猫，真厉害！", audioStart: 54.30, audioEnd: 64.70),
                    PowerUpActivityItem(id: "ab13-6", promptEn: "6. Boat", promptZh: "第 6 题：6 号小船是什么颜色？", image: "cards/fc-22.jpg", options: ["red", "green", "purple", "yellow", "orange", "blue"], optionImages: nil, correctIndex: 5, feedbackZh: "蓝色小船，答对了！", audioStart: 67.75, audioEnd: 78.05),
                ]
            ),
            PowerUpCard(
                id: "u01-l06-c4", type: "rolePlayMission",
                titleEn: "Act the last picture", titleZh: "小小演员 · 演一演最后一格",
                lilyGuideZh: "像本一样笑着说出最后一格台词，录下来听听自己演得像不像！",
                speakingPromptsEn: ["This is my mum!", "And that man is my dad.", "I'm happy!"],
                missionAudio: nil, previewImages: ["pages/pb-13.jpg"],
                cloudStarterZh: "我刚听完 Home time 放学故事，想和你一起分角色演一演最后见到家人的那一幕！"
            ),
        ]
    ),

    // L07: Phonics and Literacy (PB/AB p.14 — includes AB 1.10 sound effects!)
    PowerUpLesson(
        id: "u01-l07", order: 7, kind: "phonics", badge: "Phonics & Literacy",
        title: "Initial sounds: b, c, m", titleZh: "首音 b、c、m", pbPage: 14, abPage: 14,
        outcomeZh: "听出开头相同的音，找出对应的图片和单词。",
        lilyOpeningZh: "今天做声音小侦探！点图听三组首音，通关全部连连看与听声辨图，再亲手拼写首音词！",
        cards: [
            PowerUpCard(
                id: "u01-l07-c1", type: "pageExplore",
                titleEn: "Listen, point and repeat (PB p.14)", titleZh: "首音点读 · 听故事找 b / c / m",
                lilyGuideZh: "点画面里的三处场景直接播该组首音原版录音，感受相同的开头音！",
                pageImages: ["pages/pb-14.jpg"],
                audioTracks: [
                    PowerUpAudioTrack(id: "pb-1.14", titleEn: "1.14 Phonics story", titleZh: "听完整首音故事", file: "audio/pb-1.14.mp3", scriptEn: "c: Cameron, cat, café; m: Matt, mum, menu; b: brother, blue, book."),
                    PowerUpAudioTrack(id: "pb-1.15", titleEn: "1.15 Listen and repeat", titleZh: "逐组跟读首音词", file: "audio/pb-1.15.mp3", scriptEn: nil)
                ],
                hotspots: [
                    point("phonics-menu", "menu", "菜单", 0.503, 0.309, track: "pb-1.15", clip: (34.56, 35.92)),
                    PowerUpHotspot(id: "ph-c", labelEn: "c · Cameron, cat, café", labelZh: "首音 /k/：小猫卡梅隆在咖啡馆", x: 0.60, y: 0.22, radius: 0.09, spokenEn: "Cameron, cat, café", audio: "audio/pb-1.14.mp3", audioStart: 29.00, audioEnd: 41.20),
                    PowerUpHotspot(id: "ph-m", labelEn: "m · Matt, mum, menu", labelZh: "首音 /m/：马特和妈妈看菜单", x: 0.69, y: 0.34, radius: 0.11, spokenEn: "Matt, mum, menu", audio: "audio/pb-1.14.mp3", audioStart: 61.50, audioEnd: 74.00),
                    PowerUpHotspot(id: "ph-b", labelEn: "b · brother, blue, book", labelZh: "首音 /b/：弟弟拿着蓝色书", x: 0.34, y: 0.34, radius: 0.10, spokenEn: "brother, blue, book", audio: "audio/pb-1.14.mp3", audioStart: 91.50, audioEnd: 104.00),
                ]
            ),
            PowerUpCard(
                id: "u01-l07-c2", type: "officialActivity",
                titleEn: "Listen and match initial sounds (PB p.14)", titleZh: "同首音连连看",
                lilyGuideZh: "左边从上到下是卡梅隆、马特和哥哥。听一听，找出开头声音一样的词。",
                activityMode: "matchPairs", referenceImage: "pages/pb-14.jpg", activityAudio: "audio/pb-1.16.mp3",
                pairs: [
                    PowerUpMatchPair(id: "mp-c", leftEn: "Cameron", leftImage: "cards/fc-19.jpg", rightEn: "café", rightImage: nil),
                    PowerUpMatchPair(id: "mp-m", leftEn: "Matt", leftImage: "cards/fc-16.jpg", rightEn: "mum", rightImage: "cards/fc-33.jpg"),
                    PowerUpMatchPair(id: "mp-b", leftEn: "brother", leftImage: "cards/fc-13.jpg", rightEn: "book", rightImage: "cards/fc-23.jpg"),
                ], pictureOnlySide: "left"
            ),
            PowerUpCard(
                id: "u01-l07-c3", type: "officialActivity",
                titleEn: "Listen to sounds and choose the picture (AB p.14 Act 1)", titleZh: "听声音选图片编号（6 题）",
                lilyGuideZh: "听一段声音，选出对应的小图编号。",
                activityMode: "chooseNumber", referenceImage: "pages/ab-14.jpg", activityAudio: "audio/ab-1.10.mp3",
                items: [
                    PowerUpActivityItem(id: "ab14s-1", promptEn: "Sound 1", promptZh: "第 1 段声音对应哪号图？", image: nil, options: ["1", "2", "3", "4", "5", "6"], optionImages: nil, correctIndex: 4, feedbackZh: "答对啦！是 5 号小鸟（a bird）。", audioStart: 0.50, audioEnd: 8.00),
                    PowerUpActivityItem(id: "ab14s-2", promptEn: "Sound 2", promptZh: "第 2 段声音对应哪号图？", image: nil, options: ["1", "2", "3", "4", "5", "6"], optionImages: nil, correctIndex: 0, feedbackZh: "听得真准！是 1 号咖啡馆（a café）。", audioStart: 11.00, audioEnd: 17.50),
                    PowerUpActivityItem(id: "ab14s-3", promptEn: "Sound 3", promptZh: "第 3 段声音对应哪号图？", image: nil, options: ["1", "2", "3", "4", "5", "6"], optionImages: nil, correctIndex: 1, feedbackZh: "没错！是 2 号小猫（a cat）。", audioStart: 20.50, audioEnd: 25.00),
                    PowerUpActivityItem(id: "ab14s-4", promptEn: "Sound 4", promptZh: "第 4 段声音对应哪号图？", image: nil, options: ["1", "2", "3", "4", "5", "6"], optionImages: nil, correctIndex: 3, feedbackZh: "答对啦！是 4 号鱼缸里的鱼（four fish）。", audioStart: 28.00, audioEnd: 36.20),
                    PowerUpActivityItem(id: "ab14s-5", promptEn: "Sound 5", promptZh: "第 5 段声音对应哪号图？", image: nil, options: ["1", "2", "3", "4", "5", "6"], optionImages: nil, correctIndex: 2, feedbackZh: "真棒！是 3 号男孩和妈妈吃饭（Delicious!）。", audioStart: 39.80, audioEnd: 49.50),
                    PowerUpActivityItem(id: "ab14s-6", promptEn: "Sound 6", promptZh: "第 6 段声音对应哪号图？", image: nil, options: ["1", "2", "3", "4", "5", "6"], optionImages: nil, correctIndex: 5, feedbackZh: "答对了！是 6 号看书的男孩（a book）。", audioStart: 52.20, audioEnd: 56.50),
                ]
            ),
            PowerUpCard(
                id: "ab14-say", type: "pageExplore", titleEn: "Listen again · AB 14", titleZh: "听音跟读 · 先听声音再说词",
                lilyGuideZh: "听听每种声音后面的词。也可以直接点图跟读。", pageImages: ["pages/ab-14.jpg"],
                audioTracks: [recording("ab-1.11", "听声音和英文原词")],
                hotspots: echoWords.map { cue in
                    point("ab14-say-\(cue.2)", cue.0, "第 \(cue.2) 幅图", [0.228, 0.525, 0.821][(cue.2 - 1) % 3],
                          cue.2 <= 3 ? 0.215 : 0.406, track: "ab-1.11", clip: cue.3)
                }
            ),
            PowerUpCard(
                id: "u01-l07-c4", type: "officialActivity",
                titleEn: "Listen and match silhouettes (AB p.14 Act 2)", titleZh: "听首音连影子",
                lilyGuideZh: "先选左边的开头音，再找右边对应的图。",
                activityMode: "matchPairs", referenceImage: "pages/ab-14.jpg", activityAudio: "audio/ab-1.12.mp3",
                pairs: [
                    PowerUpMatchPair(id: "ab14-c", leftEn: "c - c - c", leftImage: nil, rightEn: "cat", rightImage: "cards/fc-25.jpg"),
                    PowerUpMatchPair(id: "ab14-b", leftEn: "b - b - b", leftImage: nil, rightEn: "boy", rightImage: "cards/fc-26.jpg"),
                    PowerUpMatchPair(id: "ab14-m", leftEn: "m - m - m", leftImage: nil, rightEn: "mum", rightImage: "cards/fc-33.jpg"),
                ], pictureOnlySide: "right"
            ),
            PowerUpCard(
                id: "u01-l07-c5", type: "wordSpell",
                titleEn: "Spell b / c / m words", titleZh: "首音拼词挑战 · b / c / m",
                lilyGuideZh: "听清晰单词发音，一边注意第一个字母的音，一边拼写出来！",
                spellItems: [
                    PowerUpSpellItem(id: "sp-ph-cat", word: "cat", hintZh: "以 /k/（c）开头的小猫", sentenceFrameEn: "Cameron is a ____.", image: "cards/fc-25.jpg", audio: nil),
                    PowerUpSpellItem(id: "sp-ph-mum", word: "mum", hintZh: "以 /m/（m）开头的妈妈", sentenceFrameEn: "Matt and his ____.", image: "cards/fc-33.jpg", audio: nil),
                    PowerUpSpellItem(id: "sp-ph-book", word: "book", hintZh: "以 /b/（b）开头的书本", sentenceFrameEn: "A big ____.", image: "cards/fc-23.jpg", audio: nil),
                    PowerUpSpellItem(id: "sp-ph-boy", word: "boy", hintZh: "以 /b/（b）开头的男孩", sentenceFrameEn: "Jim is a ____.", image: "cards/fc-26.jpg", audio: "audio/pb-1.02.mp3", audioStart: 84.74, audioEnd: 85.72),
                ]
            )
        ]
    ),

    // L08: Cross-curricular & Craft (PB/AB p.15)
    PowerUpLesson(
        id: "u01-l08", order: 8, kind: "crossCurricular", badge: "Cross-curricular",
        title: "Family trees", titleZh: "家庭树", pbPage: 15, abPage: 15,
        outcomeZh: "认识家庭树与 grandma / grandpa，完成红蓝家庭归类、朗读与拼写并制作苹果家庭树。",
        lilyOpeningZh: "大屏看跨学科实拍短片，点读萨姆的家庭树，再来介绍你的家人。",
        cards: [
            PowerUpCard(
                id: "u01-l08-c1", type: "videoPlayer",
                titleEn: "Cross-curricular Video: Family trees", titleZh: "跨学科实拍短片 · 认识不同的家庭树",
                lilyGuideZh: "认真看短片里的 4 棵不同家庭树，片尾还有小主持人的互动问答哦！",
                videoFile: "videos/u1-05-clil.mp4", vttFile: "videos/u1-05-clil.vtt"
            ),
            activity("tree-video", "Family trees · Watch and answer", "片尾小问答",
                     guide: "回想短片最后的两个问题，选出画面中出现的人。", page: "pb-15", mode: "pictureMatch", items: [
                         question("tree-video-1", "Grandma or grandpa?", "第一个问题问的是谁？", choices: ["grandma", "grandpa"], answer: "grandpa", feedback: "第一次是爷爷。"),
                         question("tree-video-2", "Mum or dad?", "第二个问题问的是谁？", choices: ["mum", "dad"], answer: "mum", feedback: "第二次是妈妈。")
                     ]),
            PowerUpCard(
                id: "u01-l08-c2", type: "pageExplore",
                titleEn: "Sam's Family Tree (PB p.15)", titleZh: "点读萨姆的家庭树",
                lilyGuideZh: "点树上每一位家人，直接听英文读音并跟着大声念出来！",
                pageImages: ["pages/pb-15.jpg"],
                audioTracks: [PowerUpAudioTrack(id: "pb-1.17", titleEn: "1.17 Sam's family tree", titleZh: "听萨姆完整介绍", file: "audio/pb-1.17.mp3", scriptEn: "This is my family tree: grandma, grandpa, mum, dad, sister, brother and me.")],
                hotspots: [
                    PowerUpHotspot(id: "ft-gm", labelEn: "grandma", labelZh: "奶奶/外婆", x: 0.21, y: 0.30, radius: 0.055, spokenEn: "This is my grandma."),
                    PowerUpHotspot(id: "ft-gp", labelEn: "grandpa", labelZh: "爷爷/外公", x: 0.33, y: 0.30, radius: 0.055, spokenEn: "This is my grandpa."),
                    PowerUpHotspot(id: "ft-m", labelEn: "mum", labelZh: "妈妈", x: 0.27, y: 0.38, radius: 0.055, spokenEn: "This is my mum."),
                    PowerUpHotspot(id: "ft-d", labelEn: "dad", labelZh: "爸爸", x: 0.39, y: 0.38, radius: 0.055, spokenEn: "This is my dad."),
                    PowerUpHotspot(id: "ft-s", labelEn: "sister", labelZh: "姐姐罗丝", x: 0.23, y: 0.47, radius: 0.055, spokenEn: "This is my sister."),
                    PowerUpHotspot(id: "ft-me", labelEn: "me", labelZh: "我（萨姆）", x: 0.33, y: 0.47, radius: 0.055, spokenEn: "This is me!"),
                    PowerUpHotspot(id: "ft-b", labelEn: "brother", labelZh: "哥哥杰克", x: 0.43, y: 0.47, radius: 0.055, spokenEn: "This is my brother."),
                ]
            ),
            treeMatch,
            PowerUpCard(
                id: "u01-l08-c3", type: "officialActivity",
                titleEn: "Blue family or Red family? (AB p.15)", titleZh: "红蓝家庭归类（6 题）",
                lilyGuideZh: "仔细看蓝框和红框两张大照片，逐题判断小头像属于哪个家庭！",
                activityMode: "colourPick", referenceImage: "pages/ab-15.jpg", activityAudio: nil,
                items: [
                    PowerUpActivityItem(id: "ab15-1", promptEn: "1. Mum (example)", promptZh: "例题 · 第 1 张小头像属于哪个框？", image: nil, options: ["blue", "red"], optionImages: nil, correctIndex: 0, feedbackZh: "对啦，是蓝色家庭的妈妈！"),
                    PowerUpActivityItem(id: "ab15-2", promptEn: "2. Brother", promptZh: "第 2 张小男孩属于哪个框？", image: nil, options: ["blue", "red"], optionImages: nil, correctIndex: 1, feedbackZh: "火眼金睛！是红色家庭的小男孩。"),
                    PowerUpActivityItem(id: "ab15-3", promptEn: "3. Sister", promptZh: "第 3 张小女孩属于哪个框？", image: nil, options: ["blue", "red"], optionImages: nil, correctIndex: 0, feedbackZh: "没错！是蓝色家庭的小女孩。"),
                    PowerUpActivityItem(id: "ab15-4", promptEn: "4. Grandma", promptZh: "第 4 张戴眼镜的奶奶属于哪个框？", image: nil, options: ["blue", "red"], optionImages: nil, correctIndex: 1, feedbackZh: "答对啦！属于红色大家庭。"),
                    PowerUpActivityItem(id: "ab15-5", promptEn: "5. Dad", promptZh: "第 5 张微笑的爸爸属于哪个框？", image: nil, options: ["blue", "red"], optionImages: nil, correctIndex: 0, feedbackZh: "对啦！属于蓝色家庭。"),
                    PowerUpActivityItem(id: "ab15-6", promptEn: "6. Grandpa", promptZh: "第 6 张小头像属于哪个框？", image: nil, options: ["blue", "red"], optionImages: nil, correctIndex: 1, feedbackZh: "爷爷在红框里。"),
                ]
            ),
            PowerUpCard(
                id: "u01-l08-c4", type: "readAloud",
                titleEn: "Read & Speak · My Family Tree", titleZh: "词句朗读 · 介绍家庭树",
                lilyGuideZh: "先读准 grandma 和 grandpa，再大声读出完整的家庭树介绍句！",
                readItems: [
                    PowerUpReadItem(id: "ft-w1", kind: "word", sentenceEn: "grandma", meaningZh: "奶奶/外婆", image: "pages/pb-15.jpg", audio: nil),
                    PowerUpReadItem(id: "ft-w2", kind: "word", sentenceEn: "grandpa", meaningZh: "爷爷/外公", image: "pages/pb-15.jpg", audio: nil),
                    PowerUpReadItem(id: "ft-r1", kind: "sentence", sentenceEn: "This is my family tree.", meaningZh: "这是我的家庭树。", image: "pages/pb-15.jpg", audio: "audio/pb-1.17.mp3", audioStart: 5.20, audioEnd: 8.60),
                    PowerUpReadItem(id: "ft-r2", kind: "sentence", sentenceEn: "This is my grandma.", meaningZh: "这是我的奶奶/外婆。", image: "pages/pb-15.jpg", audio: nil),
                    PowerUpReadItem(id: "ft-r3", kind: "sentence", sentenceEn: "This is my grandpa.", meaningZh: "这是我的爷爷/外公。", image: "pages/pb-15.jpg", audio: nil),
                ]
            ),
            PowerUpCard(
                id: "u01-l08-c5", type: "wordSpell",
                titleEn: "Spell grandma & grandpa", titleZh: "主动拼词 · 拼写爷爷和奶奶",
                lilyGuideZh: "这两个词前面都是 grand-，试着用字母块或键盘拼出来吧！",
                spellItems: [
                    PowerUpSpellItem(id: "sp-u1-grandma", word: "grandma", hintZh: "奶奶/外婆（7 个字母）", sentenceFrameEn: "This is my ____.", image: "pages/pb-15.jpg", audio: nil),
                    PowerUpSpellItem(id: "sp-u1-grandpa", word: "grandpa", hintZh: "爷爷/外公（7 个字母）", sentenceFrameEn: "This is my ____.", image: "pages/pb-15.jpg", audio: nil),
                ]
            ),
            speakAbout("tree-draw", "My family", "我和我的家人", guide: "看这棵家庭树，先说说自己，再介绍家人。",
               page: "ab-15", prompts: ["This is me.", "This is my family."],
               paper: "在紫圈里画自己，添上家人，再把家庭树介绍给朋友。"),
            PowerUpCard(
                id: "u01-l08-c6", type: "rolePlayMission",
                titleEn: "My family tree", titleZh: "介绍家庭树",
                lilyGuideZh: "看着家庭树，学着说出图中的人物，再试着介绍你的家人。",
                referenceImage: "pages/craft-01.jpg", speakingPromptsEn: ["This is my family tree.", "This is my mum and my dad.", "We are a happy family."],
                missionAudio: nil, printablePdf: "docs/craft-01.pdf", previewImages: ["pages/pb-15.jpg"],
                cloudStarterZh: "我想用英文向你介绍我的家庭树，里面有爸爸、妈妈，还有爷爷奶奶！",
                paperGuideZh: "把家人的头像画在苹果上，剪下来贴在树上，再介绍你的家庭树。"
            )
        ]
    ),

    // L09: Story (PB/AB p.16)
    PowerUpLesson(
        id: "u01-l09", order: 9, kind: "story", badge: "Story",
        title: "The Friendly Family", titleZh: "抢鱼风波", pbPage: 16, abPage: 16,
        outcomeZh: "看懂 6 格动画故事，逐格点读台词，听懂 AB p.16 的台词并朗读配音。",
        lilyOpeningZh: "最搞笑的抢鱼动画来啦！大屏看完故事，点读六格漫画，听懂对话里的意思，再来给卡梅隆配音！",
        cards: [
            PowerUpCard(
                id: "u01-l09-c1", type: "videoPlayer",
                titleEn: "The Friendly Family Story Animation", titleZh: "卡通故事动画 · 主题曲与 6 格剧情",
                lilyGuideZh: "先挥手跟唱主题曲，再看卡梅隆和海鸥弗里达的抢鱼大战！",
                videoFile: "videos/u1-06-story.mp4", vttFile: "videos/u1-06-story.vtt",
                altAudioTitleZh: "纯音频故事 (1.18)", altAudioFile: "audio/pb-1.18.mp3"
            ),
            PowerUpCard(
                id: "u01-l09-c2", type: "pageExplore",
                titleEn: "6-Frame Comic Review (PB p.16)", titleZh: "六格漫画逐格点读",
                lilyGuideZh: "点任意一格漫画，直接听这一格的英文台词并跟着模仿！",
                pageImages: ["pages/pb-16.jpg"],
                audioTracks: [PowerUpAudioTrack(id: "pb-1.18", titleEn: "1.18 Full story", titleZh: "播放完整故事音频", file: "audio/pb-1.18.mp3", scriptEn: "Friendly family story.")],
                hotspots: [
                    PowerUpHotspot(id: "st-1", labelEn: "New friends!", labelZh: "第 1 格：卡梅隆看见新朋友", x: 0.27, y: 0.27, radius: 0.11, spokenEn: "A boy and a girl. New friends!"),
                    PowerUpHotspot(id: "st-2", labelEn: "An orange cat. Nice!", labelZh: "第 2 格：安娜夸橙色小猫", x: 0.73, y: 0.27, radius: 0.11, spokenEn: "Ooh! An orange cat. Nice!", audio: "audio/ab-1.13.mp3", audioStart: 2.20, audioEnd: 8.20),
                    PowerUpHotspot(id: "st-3", labelEn: "He's one. Here you are!", labelZh: "第 3 格：吉姆端鱼给卡梅隆", x: 0.27, y: 0.52, radius: 0.11, spokenEn: "He's one. Here you are, Cameron!", audio: "audio/ab-1.13.mp3", audioStart: 30.80, audioEnd: 36.65),
                    PowerUpHotspot(id: "st-4", labelEn: "One fish, two fish, three fish, four fish.", labelZh: "第 4 格：卡梅隆数四条鱼", x: 0.73, y: 0.52, radius: 0.11, spokenEn: "One fish, two fish, three fish, four fish."),
                    PowerUpHotspot(id: "st-5", labelEn: "This is my fish!", labelZh: "第 5 格：海鸥抢鱼啦！", x: 0.27, y: 0.78, radius: 0.11, spokenEn: "This is my fish!"),
                    PowerUpHotspot(id: "st-6", labelEn: "Come here! It's my fish!", labelZh: "第 6 格：海鸥叼着鱼飞走啦！", x: 0.73, y: 0.78, radius: 0.11, spokenEn: "Come here! That isn't your fish! It's my fish!"),
                ]
            ),
            PowerUpCard(
                id: "u01-l09-c3", type: "officialActivity",
                titleEn: "Listen to the story · AB 16", titleZh: "听懂小猫的故事",
                lilyGuideZh: "每段听一个细节。看看小猫，再听听大家怎么说它。",
                activityMode: "listenAndFind", referenceImage: "pages/pb-16.jpg", activityAudio: "audio/ab-1.13.mp3",
                items: [
                    question("ab16-meaning-1", "", "例题 · 听到的小猫是什么颜色？", choices: ["orange", "green", "blue"], answer: "orange",
                             feedback: "An orange cat! 一只橙色的小猫。", clip: (0.65, 8.25)),
                    question("ab16-meaning-2", "", "说话的人把小猫当作什么？", choices: ["朋友的猫", "家里的一员"], answer: "家里的一员",
                             feedback: "He’s one of the family. 它是家里的一员。", clip: (11.5, 18.25)),
                    question("ab16-meaning-3", "", "这句是在问小猫的什么？", choices: ["名字", "年龄"], answer: "年龄",
                             feedback: "How old is he? 问的是年龄。", clip: (21.5, 25.95)),
                    question("ab16-meaning-4", "", "听听回答，小猫几岁？", choices: ["1", "2", "3"], answer: "1",
                             feedback: "He’s one. 它一岁了。", clip: (29.35, 38.95))
                ],
                paperGuideZh: "想挑战认声音时，可以再听原声，在练习册里找说话的人。", paperImage: "pages/ab-16.jpg"
            ),
            PowerUpCard(
                id: "u01-l09-c4", type: "readAloud",
                titleEn: "Read the cartoon lines aloud", titleZh: "词句朗读 · 给卡通故事配音",
                lilyGuideZh: "试着像动画里的主角一样有感情地读出这些词和台词吧！",
                readItems: [
                    practice("story-fish", "fish", "鱼", "pages/pb-16.jpg", word: true),
                    practice("story-pet", "He's one of the family.", "他是家里的一员。", "cards/fc-19.jpg", track: "ab-1.13", clip: (15.87, 18.24)),
                    practice("story-give", "Here you are, Cameron.", "给你，卡梅隆。", "pages/pb-16.jpg", track: "ab-1.13", clip: (34.16, 36.55)),
                    practice("story-call", "Come here!", "到这里来！", "pages/pb-16.jpg"),
                    PowerUpReadItem(id: "st-r1", kind: "sentence", sentenceEn: "He's our pet.", meaningZh: "他是我们的宠物。", image: "cards/fc-19.jpg", audio: "audio/ab-1.13.mp3", audioStart: 12.50, audioEnd: 15.80),
                    PowerUpReadItem(id: "st-r2", kind: "sentence", sentenceEn: "How old is he?", meaningZh: "他几岁了？", image: "cards/fc-16.jpg", audio: "audio/ab-1.13.mp3", audioStart: 23.54, audioEnd: 25.95),
                    PowerUpReadItem(id: "st-r3", kind: "sentence", sentenceEn: "It's my fish!", meaningZh: "那是我的鱼！", image: "cards/fc-19.jpg", audio: nil),
                ]
            ),
            activity("fish-check", "The Friendly family · Story check", "故事小问答",
                     guide: "看看六格漫画，想想小猫的心情发生了什么变化。", page: "pb-16", mode: "tickOrCross", items: [
                         question("fish-anna", "Is Cameron Anna's cat?", "卡梅隆是安娜的小猫吗？", choices: ["✓", "✗"], answer: "✗", feedback: "卡梅隆是吉姆和珍妮家的猫。"),
                         question("fish-age", "Is he one?", "小猫一岁了吗？", choices: ["✓", "✗"], answer: "✓", feedback: "吉姆说小猫一岁。"),
                         question("fish-four", "Four fish?", "小猫数到了四条鱼吗？", choices: ["✓", "✗"], answer: "✓", feedback: "小猫数到了四条鱼。"),
                         question("fish-happy", "Is Cameron happy at the end?", "最后小猫还开心吗？", choices: ["✓", "✗"], answer: "✗", feedback: "海鸥叼走了鱼，小猫生气了。")
                     ])
        ]
    ),

    // L10: Review & Official Unit 1 Extension Test (PB/AB p.17 + Official Extension Test p.1–2 TR01!)
    PowerUpLesson(
        id: "u01-l10", order: 10, kind: "review", badge: "Review & Unit Test",
        title: "Review and Test", titleZh: "复习与测验", pbPage: 17, abPage: 17,
        outcomeZh: "复习家人、年龄和颜色，完成拼词和听力。",
        lilyOpeningZh: "听一听，选出物品的位置。",
        cards: [
            PowerUpCard(
                id: "u01-l10-c1", type: "officialActivity",
                titleEn: "Listen and find (PB p.17 Act 1)", titleZh: "总复习 1 · 听音配图（5 题）",
                lilyGuideZh: "逐段听录音，给客厅的虚线框选出合适的图片。",
                activityMode: "stickerPlace", referenceImage: "pages/pb-17.jpg", activityAudio: "audio/pb-1.19.mp3",
                items: [
                    PowerUpActivityItem(id: "st-sister", promptEn: "1. Sister (girl on rug)", promptZh: "第 1 段：地毯上的女孩旁边放什么？", image: nil, options: ["red bus", "yellow book", "crayons", "orange cat", "baby brother"], optionImages: stickerPictures, correctIndex: 0, feedbackZh: "配对了！红色公交车贴在地毯上！", audioStart: 0.45, audioEnd: 13.60),
                    PowerUpActivityItem(id: "st-dad", promptEn: "2. Dad (man on sofa)", promptZh: "第 2 段：沙发上的爸爸旁边是什么？", image: nil, options: ["red bus", "yellow book", "crayons", "orange cat", "baby brother"], optionImages: stickerPictures, correctIndex: 1, feedbackZh: "配对了！爸爸拿着黄色书本！", audioStart: 15.40, audioEnd: 25.15),
                    PowerUpActivityItem(id: "st-friend", promptEn: "3. Friend (boy at table)", promptZh: "第 3 段：桌子旁边的朋友用什么画画？", image: nil, options: ["red bus", "yellow book", "crayons", "orange cat", "baby brother"], optionImages: stickerPictures, correctIndex: 2, feedbackZh: "配对了！桌上是彩色蜡笔！", audioStart: 27.05, audioEnd: 44.25),
                    PowerUpActivityItem(id: "st-mum", promptEn: "4. Mum (woman in armchair)", promptZh: "第 4 段：扶手椅旁边选哪张图？", image: nil, options: ["red bus", "yellow book", "crayons", "orange cat", "baby brother"], optionImages: stickerPictures, correctIndex: 3, feedbackZh: "配对了！橙色小猫宠物在妈妈身边！", audioStart: 46.25, audioEnd: 60.40),
                    PowerUpActivityItem(id: "st-brother", promptEn: "5. Next to Dad", promptZh: "第 5 段：坐在沙发上爸爸旁边的是谁？", image: nil, options: ["red bus", "yellow book", "crayons", "orange cat", "baby brother"], optionImages: stickerPictures, correctIndex: 4, feedbackZh: "爸爸身旁坐着弟弟。", audioStart: 62.20, audioEnd: 77.85),
                ]
            ),
            PowerUpCard(
                id: "u01-l10-c2", type: "officialActivity",
                titleEn: "How old? Listen and choose (PB p.17 Act 2)", titleZh: "总复习 2 · 选出三位小朋友几岁（3 题）",
                lilyGuideZh: "听一听，地毯上的女孩、画画的男孩和小弟弟各有几岁？",
                activityMode: "chooseNumber", referenceImage: "pages/pb-17.jpg", activityAudio: "audio/pb-1.20.mp3",
                items: [
                    PowerUpActivityItem(id: "pb17-sister", promptEn: "1. Sister", promptZh: "例题 · 地毯上的女孩几岁了？", image: nil, options: ["2", "4", "5", "6"], optionImages: nil, correctIndex: 3, feedbackZh: "答对啦！姐姐六岁。", audioStart: 0.40, audioEnd: 13.55),
                    PowerUpActivityItem(id: "pb17-friend", promptEn: "2. Friend", promptZh: "第 2 段：桌旁的朋友几岁了？", image: nil, options: ["2", "4", "5", "6"], optionImages: nil, correctIndex: 2, feedbackZh: "答对啦！朋友五岁。", audioStart: 15.35, audioEnd: 32.60),
                    PowerUpActivityItem(id: "pb17-brother", promptEn: "3. Brother", promptZh: "第 3 段：沙发上的弟弟几岁了？", image: nil, options: ["2", "4", "5", "6"], optionImages: nil, correctIndex: 0, feedbackZh: "弟弟两岁。", audioStart: 34.50, audioEnd: 50.10),
                ]
            ),
            PowerUpCard(
                id: "u01-l10-c3", type: "officialActivity",
                titleEn: "Listen and choose the colour (AB p.17 Act 1)", titleZh: "总复习 3 · 听录音选颜色（AB p.17）",
                lilyGuideZh: "逐段听汤姆的家庭照介绍，给每件物品选出正确颜色！",
                activityMode: "colourPick", referenceImage: "pages/ab-17.jpg", activityAudio: "audio/ab-1.14.mp3",
                items: [
                    PowerUpActivityItem(id: "ab17-1", promptEn: "1. Mum's book (example)", promptZh: "例题 · 妈妈的书", image: nil, options: ["blue", "green", "yellow", "purple", "orange", "red"], optionImages: nil, correctIndex: 0, feedbackZh: "蓝色书本，答对啦！", audioStart: 0.25, audioEnd: 42.00),
                    PowerUpActivityItem(id: "ab17-2", promptEn: "2. Brother's bus", promptZh: "第 2 段：哥哥的公交车", image: nil, options: ["blue", "green", "yellow", "purple", "orange", "red"], optionImages: nil, correctIndex: 1, feedbackZh: "绿色公交车，真准！", audioStart: 43.40, audioEnd: 65.50),
                    PowerUpActivityItem(id: "ab17-3", promptEn: "3. Baby brother's boat", promptZh: "第 3 段：小弟弟的小船", image: nil, options: ["blue", "green", "yellow", "purple", "orange", "red"], optionImages: nil, correctIndex: 2, feedbackZh: "黄色小船，真棒！", audioStart: 67.00, audioEnd: 83.80),
                    PowerUpActivityItem(id: "ab17-4", promptEn: "4. Sister's cat", promptZh: "第 4 段：姐姐的小猫", image: nil, options: ["blue", "green", "yellow", "purple", "orange", "red"], optionImages: nil, correctIndex: 3, feedbackZh: "紫色小猫，答对啦！", audioStart: 85.40, audioEnd: 101.80),
                    PowerUpActivityItem(id: "ab17-5", promptEn: "5. Friend's bird", promptZh: "第 5 段：朋友的小鸟", image: nil, options: ["blue", "green", "yellow", "purple", "orange", "red"], optionImages: nil, correctIndex: 4, feedbackZh: "橙色小鸟，太厉害了！", audioStart: 103.20, audioEnd: 123.80),
                    PowerUpActivityItem(id: "ab17-6", promptEn: "6. Dad's book", promptZh: "第 6 段：爸爸的书", image: nil, options: ["blue", "green", "yellow", "purple", "orange", "red"], optionImages: nil, correctIndex: 5, feedbackZh: "红色书本，答对了！", audioStart: 125.30, audioEnd: 140.40),
                ]
            ),
            PowerUpCard(
                id: "u01-l10-c4", type: "wordSpell",
                titleEn: "Official Unit 1 Test · Part 1: Write the words", titleZh: "测验 1 · 看图拼词",
                lilyGuideZh: "第一项是例题。拼出单词并大声读出来，下一步到客厅里找编号。",
                spellItems: [
                    PowerUpSpellItem(id: "ext-sp-cat", word: "cat", hintZh: "例题 · 看图拼词，读出这个词。", sentenceFrameEn: "a. ____", image: "cards/fc-25.jpg", audio: nil),
                    PowerUpSpellItem(id: "ext-sp-woman", word: "woman", hintZh: "看图拼词，读出这个词。", sentenceFrameEn: "b. ____", image: "cards/fc-30.jpg", audio: "audio/pb-1.02.mp3", audioStart: 61.85, audioEnd: 63.00),
                    PowerUpSpellItem(id: "ext-sp-boy", word: "boy", hintZh: "看图拼词，读出这个词。", sentenceFrameEn: "c. ____", image: "cards/fc-26.jpg", audio: "audio/pb-1.02.mp3", audioStart: 84.74, audioEnd: 85.72),
                    PowerUpSpellItem(id: "ext-sp-man", word: "man", hintZh: "看图拼词，读出这个词。", sentenceFrameEn: "d. ____", image: "cards/fc-29.jpg", audio: "audio/pb-1.02.mp3", audioStart: 46.98, audioEnd: 47.98),
                    PowerUpSpellItem(id: "ext-sp-girl", word: "girl", hintZh: "看图拼词，读出这个词。", sentenceFrameEn: "e. ____", image: "cards/fc-28.jpg", audio: "audio/pb-1.02.mp3", audioStart: 102.07, audioEnd: 103.20),
                    PowerUpSpellItem(id: "ext-sp-family", word: "family", hintZh: "看图拼词，读出这个词。", sentenceFrameEn: "f. ____", image: "cards/fc-27.jpg", audio: "audio/pb-1.02.mp3", audioStart: 19.14, audioEnd: 20.27),
                ]
            ),
            testNumbers,
            testImages,
            activity("u01-l10-c5", "Listen and choose the letter · 2b", "测验 2 · 选出句子字母",
                     guide: "听录音，在原卷右边找出对应的句子。第一项是例题。", page: "ext-02",
                     mode: "listenAndFind", track: "ext-tr01", printablePdf: "docs/ext-01.pdf", items: testListening.enumerated().map { i, cue in
                         question("ext-q\(i + 1)", "Choose a–f", (i == 0 ? "例题 · " : "") + "第 \(i + 1) 段是哪一句？",
                                  choices: ["a", "b", "c", "d", "e", "f"], answer: cue.1,
                                  feedback: "第 \(cue.0) 幅图对应句子 \(cue.1)。", clip: cue.2)
                     }),
            PowerUpCard(
                id: "u01-l10-c6", type: "sentenceBuild",
                titleEn: "Unit 1 Mastery · Sentence Build", titleZh: "总复习组句与朗读",
                lilyGuideZh: "用本单元最常用的三句话收个漂亮尾，组好后大声读出来！",
                sentenceItems: [
                    PowerUpSentenceItem(id: "sb-u1r-1", sentenceEn: "This is my family.", words: ["This", "is", "my", "family"], punctuation: ".", hintZh: "介绍「这是我的家庭。」", image: "cards/fc-27.jpg", audio: nil),
                    PowerUpSentenceItem(id: "sb-u1r-2", sentenceEn: "She's my sister.", words: ["She's", "my", "sister"], punctuation: ".", hintZh: "介绍「她是我的姐姐/妹妹。」", image: "cards/fc-35.jpg", audio: nil),
                    PowerUpSentenceItem(id: "sb-u1r-3", sentenceEn: "He's my dad.", words: ["He's", "my", "dad"], punctuation: ".", hintZh: "介绍「他是我的爸爸。」", image: "cards/fc-32.jpg", audio: nil),
                ]
            ),
            PowerUpCard(
                id: "review-poster", type: "rolePlayMission", titleEn: "Hello! · Friends and family", titleZh: "看图说词",
                lilyGuideZh: "听一听，找找图里的物品、数字、颜色和人物。试着自己说一遍。",
                speakingPromptsEn: ["A book.", "Five.", "Yellow.", "A girl.", "This is my dad."],
                printablePdf: "docs/poster.pdf", previewImages: ["pages/poster-1.jpg", "pages/poster-2.jpg"],
                paperGuideZh: "拿出上次的海报。左边画学过的物品、数字和颜色，右边画朋友和家人，指着图逐个说出英文。"
            ),
            activity("home-balloons", "Follow and choose · Home Booklet 2", "沿线找到气球的颜色",
                     guide: "沿着气球的线找到帽子，选出和帽子一样的颜色。", page: "hb-02", mode: "colourPick",
                     printablePdf: "docs/home.pdf",
                     items: [(3, "blue"), (6, "yellow"), (2, "red"), (5, "orange"), (4, "purple")].map { number, colour in
                         question("hb-\(number)", "Balloon \(number)", (number == 3 ? "例题 · " : "") + "\(number) 号气球是什么颜色？",
                                  choices: ["red", "orange", "yellow", "blue", "purple"], answer: colour, feedback: "Balloon \(number) is \(colour).")
                     }),
            activity("home-grow", "Match and number · Home Booklet 3", "长大以后",
                     guide: "看看左边的小宝宝，长大后变成右边的谁？选一选原来的编号。", page: "hb-03", mode: "pictureMatch",
                     printablePdf: "docs/home.pdf",
                     items: [("man", "男士", 1), ("dog", "狗", 5), ("chicken", "鸡", 3), ("frog", "青蛙", 2), ("cat", "猫", 4)].map { word, label, number in
                         question("hb-\(word)", word, (number == 1 ? "例题 · " : "") + "\(label)小时候是几号？",
                                  choices: ["1", "2", "3", "4", "5"], answer: String(number), feedback: "对了，小时候是 \(number) 号。")
                     }),
            PowerUpCard(
                id: "u01-l10-c8", type: "rolePlayMission",
                titleEn: "Red pet", titleZh: "绕口令和自我介绍",
                lilyGuideZh: "试试快速说出绕口令，再用英语介绍自己和家人。",
                speakingPromptsEn: ["red pet", "This is my family."],
                replyTurns: [PowerUpReplyTurn(questionEn: "What's your name?", sampleEn: "Hello! My name's Sam.")],
                printablePdf: "docs/home.pdf",
                previewImages: ["pages/hb-02.jpg", "pages/hb-03.jpg"],
                cloudStarterZh: "我刚刚通关了 Power Up 0 第一单元 Friends and family 和结课测验！你能和我一起用英文复习家人词汇和问年龄吗？",
                paperGuideZh: "给家人和影子连线，再按一到十连点，涂出卡梅隆。最后试试绕口令！"
            )
        ]
    ),
]

var unit1 = PowerUpUnit(
    id: "unit-01",
    courseID: "powerup-0",
    unitNumber: 1,
    title: "Friends and family",
    titleZh: "朋友和家人",
    literacyStage: "active_read_spell",
    outcomesZh: [
        "听懂、朗读并主动拼写朋友与家庭成员 10 个核心词及 grandma / grandpa",
        "会用英文问候、互问姓名与年龄，主动组句并朗读 He's / She's / isn't",
        "听懂家庭介绍，能回答家人和年龄的问题",
        "练习首音 b、c、m，认识家庭树并介绍自己的家人"
    ],
    keyPatterns: [
        "What's your name? My name's ... / I'm ...",
        "How old are you? I'm ...",
        "He's / She's ...  Is he / she ...? Yes / No."
    ],
    phonicsFocus: "Initial sounds: b, c, m",
    crossCurricularTopic: "Family trees（家庭树）",
    vocabulary: unit1Vocab,
    lessons: unit1Lessons,
    homeBookletPages: ["pages/hb-02.jpg", "pages/hb-03.jpg"],
    craftPdf: "docs/craft-01.pdf",
    craftPreviewImage: "pages/craft-01.jpg"
)

// MARK: - Unit 2 · At school (PB/AB 18–27)

let u2Dir = outputDir.appendingPathComponent("unit-02", isDirectory: true)
let schoolCards = u2Dir.appendingPathComponent("cards")
try exportClassroom(unit: 2, pages: 18...27, pbCount: 21, abCount: 12, flashcards: 36...45, into: u2Dir)
try exportWorksheets(unit: 2, vocabulary: [4, 5], language: [6], into: u2Dir)
renderFlashcards(23...23, into: schoolCards) // book in the AB 18 pattern
let schoolTest = "Tests/Unit Tests/Extension Tests/Unit 2/Power Up Second Edition 0_"
try unzipBytes(zip: testZip, entry: schoolTest + "U2_Ex1_TR02_extension.mp3")
    .write(to: u2Dir.appendingPathComponent("audio/ext-tr02.mp3"))
renderSupplement(unzipBytes(zip: testZip, entry: schoolTest + "Unit2_Extension.pdf"),
                 names: ["ext-01", "ext-02"], into: u2Dir)
renderSupplement(unzipBytes(zip: craftZip, entry: "Crafts Worksheets/Power Up Second Edition 0_Craft Worksheet_Unit 2.pdf"),
                 names: ["craft-02"], into: u2Dir)
for p in [18, 20, 21, 23, 25, 27] { savePrintable(abDoc, pages: [p], name: "ab-\(p)", into: u2Dir) }
for p in 4...5 {
    guard let page = booklet.page(at: p - 1) else { fail("Missing Home Booklet page \(p)") }
    renderPDFPage(page, to: u2Dir.appendingPathComponent("pages/hb-0\(p).jpg"))
    savePrintable(booklet, pages: [p - 1], name: "hb-0\(p)", into: u2Dir)
}
let schoolPoster = PDFDocument()
schoolPoster.insert(posterSheet(numbers: Array(36...45), title: "At school", cardsDir: schoolCards), at: 0)
guard let schoolPosterPage = schoolPoster.page(at: 0) else { fail("Missing school poster") }
renderPDFPage(schoolPosterPage, to: u2Dir.appendingPathComponent("pages/poster.jpg"), scale: 1.2)
savePrintable(schoolPoster, pages: [0], name: "poster", into: u2Dir)

// FC 36–45 follow the Wordcards order, which differs from both the recording and PB 20.
// PB 2.02 has single words after “Say”. The other five occur in a song or full sentences.
let schoolWords: [(name: String, meaning: String, clip: Clip?)] = [
    ("bag", "书包", (85.90, 87.08)), ("classroom", "教室", (41.84, 43.36)),
    ("pencil", "铅笔", (106.34, 107.64)), ("playground", "操场", (19.96, 21.54)),
    ("teacher", "老师", (65.22, 66.45)), ("board", "黑板", nil), ("bookcase", "书架", nil),
    ("chair", "椅子", nil), ("cupboard", "柜子", nil), ("table", "桌子", nil)
]
let unit2Vocab = schoolWords.enumerated().map { index, word in
    let n = 36 + index
    return PowerUpFlashcard(id: "fc-\(n)", number: n, group: n < 41 ? "vocab1" : "vocab2",
                            word: word.name, zh: word.meaning, image: "cards/fc-\(n).jpg",
                            audio: word.clip == nil ? nil : "audio/pb-2.02.mp3",
                            audioStart: word.clip?.start, audioEnd: word.clip?.end)
}

func schoolPoint(_ n: Int, _ x: Double, _ y: Double) -> PowerUpHotspot {
    let word = schoolWords[n - 36]
    return point("school-\(n)", word.name, word.meaning, x, y,
                 track: word.clip == nil ? nil : "pb-2.02", clip: word.clip)
}

func schoolLesson(_ n: Int, _ kind: String, _ title: String, _ zh: String, _ goal: String,
                  _ cards: [PowerUpCard]) -> PowerUpLesson {
    PowerUpLesson(id: String(format: "u02-l%02d", n), order: n, kind: kind, badge: title,
                  title: title, titleZh: zh, pbPage: 17 + n, abPage: 17 + n, outcomeZh: goal,
                  lilyOpeningZh: cards[0].lilyGuideZh, cards: cards)
}

func schoolVideo(_ n: Int, _ title: String, _ zh: String, _ guide: String) -> PowerUpCard {
    let stem = "videos/u2-0\(n)-\(videoRoles[n - 1].1)"
    return PowerUpCard(id: "school-video-\(n)", type: "videoPlayer", titleEn: title, titleZh: zh, lilyGuideZh: guide,
                       videoFile: "\(stem).mp4", vttFile: "\(stem).vtt",
                       altAudioTitleZh: n == 3 ? "伴奏" : nil, altAudioFile: n == 3 ? "audio/pb-2.08.mp3" : nil)
}

func schoolPage(_ p: Int, _ title: String, _ zh: String, _ guide: String,
                tracks: [PowerUpAudioTrack], points: [PowerUpHotspot]) -> PowerUpCard {
    PowerUpCard(id: "school-page-\(p)", type: "pageExplore", titleEn: title, titleZh: zh, lilyGuideZh: guide,
                pageImages: ["pages/pb-\(p).jpg"], audioTracks: tracks, hotspots: points)
}

func schoolReading(_ id: String, _ title: String, _ items: [PowerUpReadItem], group: String? = nil) -> PowerUpCard {
    let words = unit2Vocab.filter { $0.group == group }.map { fc in
        PowerUpReadItem(id: "\(id)-\(fc.id)", kind: "word", sentenceEn: fc.word, meaningZh: fc.zh, image: fc.image,
                        audio: fc.audio, audioStart: fc.audioStart, audioEnd: fc.audioEnd)
    }
    return PowerUpCard(id: id, type: "readAloud", titleEn: "Listen and say", titleZh: title,
                       lilyGuideZh: "听一遍，跟着读，再听听自己的声音。", readItems: words + items)
}

func schoolSpelling(_ group: String, _ title: String) -> PowerUpCard {
    let items = unit2Vocab.filter { $0.group == group }.map { fc in
        PowerUpSpellItem(id: "spell-\(fc.id)", word: fc.word, hintZh: fc.zh, sentenceFrameEn: nil,
                         image: fc.image, audio: fc.audio, audioStart: fc.audioStart, audioEnd: fc.audioEnd)
    }
    return PowerUpCard(id: "school-spell-\(group)", type: "wordSpell", titleEn: "Spell the words", titleZh: title,
                       lilyGuideZh: "看图听单词，点字母或用键盘拼出来。", spellItems: items)
}

func schoolSentences(_ id: String, _ title: String, _ pairs: [(String, String)],
                     image: String? = nil, printablePdf: String? = nil) -> PowerUpCard {
    let items = pairs.enumerated().map { index, pair in
        PowerUpSentenceItem(id: "\(id)-\(index + 1)", sentenceEn: pair.0,
                            words: pair.0.dropLast().split(separator: " ").map(String.init),
                            punctuation: String(pair.0.suffix(1)), hintZh: pair.1, image: image, audio: nil)
    }
    return PowerUpCard(id: id, type: "sentenceBuild", titleEn: "Make a sentence", titleZh: title,
                       lilyGuideZh: "把词块排成句子，或用键盘写出来，再读给我听。", sentenceItems: items,
                       printablePdf: printablePdf)
}

// Each row supplies the visible cue and the answer separately. The cut is nil for picture questions.
typealias SchoolRow = (cue: String, answer: String, clip: Clip?)
let ticks = ["✓", "✗"]
let colours = ["red", "blue", "yellow", "green", "orange", "purple"]
func schoolExercise(_ id: String, _ title: String, _ zh: String, _ guide: String, page: String,
                    mode: String, track: String? = nil, printPage: Bool = false,
                    choices: [String], pictures: [Int]? = nil, rows: [SchoolRow]) -> PowerUpCard {
    let items = rows.enumerated().map { i, row in
        question("\(id)-\(i + 1)", "", row.cue, choices: choices, answer: row.answer,
                 feedback: "选对了！", optionImages: pictures?.map { "cards/fc-\($0).jpg" }, clip: row.clip)
    }
    return activity(id, title, zh, guide: guide, page: page, mode: mode, track: track, printable: printPage, items: items)
}

// PB / AB 18. The bird is a small outline on the playground wall.
let schoolLesson1 = schoolLesson(1, "vocabulary1", "My new school", "新学校", "认识操场、教室、老师和学习用品。", [
    schoolVideo(1, "At school", "校园韵律", "听到书包和铅笔时，指指自己的文具。"),
    schoolPage(18, "My new school", "找找校园里的小鸟", "听安娜介绍新学校。点一点图里的物品，看看墙边还藏着什么。",
               tracks: [recording("pb-2.01", "安娜和马特的新学校"), recording("pb-2.02", "听一听，指一指"),
                        recording("pb-2.03", "跟着节奏念")],
               points: [schoolPoint(39, 0.17, 0.775), schoolPoint(37, 0.18, 0.34), schoolPoint(40, 0.417, 0.38),
                        schoolPoint(36, 0.343, 0.627), schoolPoint(38, 0.51, 0.67),
                        point("school-bird", "Here it is!", "找到小鸟了！", 0.81, 0.55)]),
    schoolReading("school-read-1", "新学校里的五个词", [
        practice("new-school", "This is the playground.", "这是操场。", "cards/fc-39.jpg", track: "pb-2.01", clip: (7.94, 10.92)),
        practice("your-teacher", "She's your teacher.", "她是你的老师。", "cards/fc-40.jpg", track: "pb-2.01", clip: (23.62, 26.4)),
        practice("here-bag", "Here's your bag.", "这是你的书包。", "cards/fc-36.jpg", track: "pb-2.01", clip: (33.79, 36.0)),
        practice("school-thanks", "Thank you.", "谢谢你。")
    ], group: "vocab1"),
    schoolSpelling("vocab1", "拼出校园里的五个词"),
    schoolExercise("school-colour", "Listen and choose the colour", "给学习用品选颜色", "找到听见的物品，选颜色，再说一遍。",
                   page: "ab-18", mode: "colourPick", track: "ab-2.01", printPage: true, choices: colours, rows: [
        ("例题 · 铅笔是什么颜色？", "orange", (0.10, 3.5)), ("书呢？", "purple", (5.9, 9.0)),
        ("教室是什么颜色？", "yellow", (11.7, 15.1)), ("蜡笔呢？", "blue", (17.7, 20.9)), ("书包呢？", "red", (23.2, 26.2))
    ]),
    schoolExercise("school-pattern", "What's missing?", "下一个是什么？", "第一行是例子。看看每行的规律，选出空格里缺的物品。",
                   page: "ab-18", mode: "pictureMatch", printPage: true, choices: ["bag", "book", "pencil", "teacher"], pictures: [36, 23, 38, 40],
                   rows: [("第 2 行", "pencil", nil), ("第 3 行", "book", nil), ("第 4 行", "bag", nil)]),
    schoolExercise("school-ws4", "Listen and choose", "操场和教室", "听录音，给指定的物品选颜色，再说一说。",
                   page: "vocab-1", mode: "colourPick", track: "ws-04", printPage: true, choices: colours, rows: [
        ("操场上的小鸟", "blue", (9.9, 19.6)), ("窗外的猫", "orange", (23.4, 31.1)), ("老师的书", "red", (34.6, 44.0)),
        ("女孩的书包", "purple", (47.6, 56.1)), ("男孩的铅笔", "green", (59.7, 68.0))
    ])
])

// PB 19, the six guesses, in the same order as the option bank.
renderDetails(pbDoc, page: 19, into: u2Dir.appendingPathComponent("cards"), prefix: "guess",
              regions: [
                  CGRect(x: 0.202, y: 0.251, width: 0.154, height: 0.133),
                  CGRect(x: 0.415, y: 0.213, width: 0.150, height: 0.136),
                  CGRect(x: 0.618, y: 0.241, width: 0.111, height: 0.098),
                  CGRect(x: 0.260, y: 0.380, width: 0.142, height: 0.096),
                  CGRect(x: 0.441, y: 0.387, width: 0.102, height: 0.120),
                  CGRect(x: 0.576, y: 0.359, width: 0.187, height: 0.120)
              ])
let schoolGuessImages = (1...6).map { "cards/guess-\($0).jpg" }
let schoolGuessWords = ["bags", "buses", "crayons", "books", "pencils", "birds"]
let schoolLesson2 = schoolLesson(2, "language1", "What are they?", "它们是什么", "用复数提问并肯定或否定猜测。", [
    schoolVideo(2, "Hats for cats", "小猫戴帽子", "听听他们猜的是老鼠、小猫，还是帽子。跟着唱一遍。"),
    schoolPage(19, "What are they?", "看图说复数", "听童谣，再点图看看哪组东西有两个，哪组有三个。",
               tracks: [recording("pb-2.04", "小猫和帽子")],
               points: [point("bags", "They're bags.", "书包", 0.28, 0.32),
                        point("buses", "They're buses.", "巴士", 0.49, 0.278),
                        point("crayons", "They're crayons.", "蜡笔", 0.67, 0.29),
                        point("books", "They're books.", "书", 0.33, 0.43),
                        point("pencils", "They're pencils.", "铅笔", 0.49, 0.45),
                        point("birds", "They're birds.", "小鸟", 0.666, 0.398)]),
    activity("school-guesses", "What are they?", "听听猜的是什么", guide: "听听小朋友猜的是哪样东西。就算没猜对，也选他说的那样。",
             page: "pb-19", mode: "listenAndFind", track: "pb-2.05", items: [
        question("school-object-1", "", "例题 · 小朋友猜的是什么？", choices: schoolGuessWords, answer: "birds",
                 feedback: "Are they birds? 听到了 birds。", optionImages: schoolGuessImages, clip: (0.6, 12)),
        question("school-object-2", "", "小朋友猜的是什么？", choices: schoolGuessWords, answer: "buses",
                 feedback: "Are they buses? 听到了 buses。", optionImages: schoolGuessImages, clip: (15.45, 31.95)),
        question("school-object-3", "", "小朋友猜的是什么？", choices: schoolGuessWords, answer: "crayons",
                 feedback: "Are they crayons? 听到了 crayons。", optionImages: schoolGuessImages, clip: (35.86, 50.1)),
        question("school-object-4", "", "小朋友猜的是什么？", choices: schoolGuessWords, answer: "bags",
                 feedback: "Are they bags? 听到了 bags。", optionImages: schoolGuessImages, clip: (50.7, 65.33)),
        question("school-object-5", "", "小朋友猜的是什么？", choices: schoolGuessWords, answer: "books",
                 feedback: "Are they books? 听到了 books。", optionImages: schoolGuessImages, clip: (65.4, 71.06)),
        question("school-object-6", "", "小朋友猜的是什么？", choices: schoolGuessWords, answer: "pencils",
                 feedback: "Are they pencils? 听到了 pencils。", optionImages: schoolGuessImages, clip: (71.15, 79.5))
    ]),
    PowerUpCard(id: "school-cameron", type: "rolePlayMission", titleEn: "Talk to Cameron", titleZh: "和卡梅隆聊天",
                lilyGuideZh: "用自己的话回答小猫。最后看看它身边有什么。",
                replyTurns: [
                    PowerUpReplyTurn(questionEn: "What's your name?", sampleEn: "My name's Sam.", audioStart: 11.02, audioEnd: 13.16),
                    PowerUpReplyTurn(questionEn: "How old are you?", sampleEn: "I'm six.", audioStart: 16.62, audioEnd: 19.12),
                    PowerUpReplyTurn(questionEn: "What's your favourite colour?", sampleEn: "My favourite colour is blue.", audioStart: 20.6, audioEnd: 23.32),
                    PowerUpReplyTurn(questionEn: "What are they?", sampleEn: "They're birds.", audioStart: 24.76, audioEnd: 26.46)
                ],
                missionAudio: "audio/pb-2.06.mp3", previewImages: ["pages/pb-19.jpg"]),
    schoolReading("school-plural", "一支和好几支", [
        practice("school-one", "It's a pencil.", "这是一支铅笔。", "cards/fc-38.jpg"),
        practice("school-ask", "What are they?", "它们是什么？", track: "ab-2.02", clip: (2.55, 4.36)),
        practice("school-many", "They're pencils.", "它们是铅笔。", track: "ab-2.02", clip: (20.20, 22.52)),
        practice("school-bags", "They're bags.", "它们是书包。", track: "ab-2.02", clip: (12.52, 14.63)),
        practice("school-books", "Are they books?", "它们是书吗？", track: "pb-2.05", clip: (65.44, 67.98)),
        practice("school-no", "No, they aren't.", "不是。"), practice("school-yes", "Yes, they are.", "是的。")
    ]),
    schoolSentences("school-make-plural", "猜一猜，答一答", [
        ("What are they?", "它们是什么？"), ("They're bags.", "它们是书包。"),
        ("Are they books?", "它们是书吗？"), ("No, they aren't.", "不是。"), ("Yes, they are.", "是的。")
    ]),
    schoolExercise("school-number", "Listen and number", "给四幅图编号", "听一听，选出对应的图。",
                   page: "ab-19", mode: "listenAndFind", track: "ab-2.02", choices: positions, rows: [
        ("例题 · 1 号是哪幅图？", "右上", (0.35, 7.1)), ("2 号呢？", "左上", (8.2, 14.8)),
        ("3 号呢？", "左下", (15.9, 22.7)), ("4 号呢？", "右下", (23.9, 30.6))
    ]),
    activity("school-count", "Listen and choose", "选出正确的数量", guide: "听一听，从每行的三幅图里选出数量相符的那幅。",
             page: "ab-19", track: "ab-2.03", items: [
        question("school-count-1", "", "例题 · 几艘船？", choices: ["1", "3", "4"], answer: "4", feedback: "Four green boats.", clip: (0.3, 10)),
        question("school-count-2", "", "几只猫？", choices: ["2", "4", "5"], answer: "5", feedback: "Five orange cats.", clip: (12.3, 22.1)),
        question("school-count-3", "", "几支铅笔？", choices: ["1", "3", "5"], answer: "3", feedback: "Three purple pencils.", clip: (24.5, 34.25)),
        question("school-count-4", "", "几本书？", choices: ["2", "4", "5"], answer: "2", feedback: "Two red books.", clip: (36.6, 45.8))
    ]),
    speakAbout("school-guess", "Guess the picture", "猜一猜是什么", guide: "先看图，听一听他们猜了什么。跟读问句和回答，再换一种东西问一问。",
               page: "language-1", prompts: ["What are they?", "Are they bags?", "No, they aren't.", "Are they buses?", "Yes, they are."],
               paper: "剪下六张图卡，翻过去。一个人偷看一张，另一个用英语猜，再交换。")
])

let schoolLesson3 = schoolLesson(3, "vocabulary2", "In the classroom", "教室里的歌", "看图说出五种教室物品。", [
    schoolVideo(3, "This is the classroom", "教室里的歌", "听听桌椅和柜子是什么颜色。学会后试试跟着伴奏唱。"),
    schoolPage(20, "Look and say", "按编号找物品", "听原唱，指一指。和家人轮流报数字，说出对应的物品。",
               tracks: [recording("pb-2.07", "教室歌原唱")],
               points: [point("school-41", "board", "白板", 0.57, 0.20), schoolPoint(44, 0.23, 0.265), schoolPoint(42, 0.903, 0.29),
                        schoolPoint(45, 0.37, 0.476), schoolPoint(43, 0.656, 0.646)]),
    schoolExercise("school-furniture", "Look and say", "这是几号？", "找到这个词对应的东西，说出图上的编号。",
                   page: "pb-20", mode: "chooseNumber", choices: Array(numbers.prefix(5)), rows: [
        ("chair", "5", nil), ("board", "1", nil), ("table", "4", nil), ("bookcase", "3", nil), ("cupboard", "2", nil)
    ]),
    schoolReading("school-read-2", "教室里的五个词", [
        practice("red-tables", "They're red tables.", "它们是红色的桌子。"),
        practice("green-cupboards", "They're green cupboards.", "它们是绿色的柜子。"),
        practice("yellow-chairs", "They're yellow chairs.", "它们是黄色的椅子。"),
        practice("a-board", "It's a board.", "这是一块黑板。", "cards/fc-41.jpg", track: "ws-05", clip: (32.35, 34.73)),
        practice("a-bookcase", "It's a bookcase.", "这是一个书架。", "cards/fc-42.jpg", track: "ws-05", clip: (39.36, 41.96))
    ], group: "vocab2"),
    schoolSpelling("vocab2", "拼出教室物品"),
    schoolExercise("school-furniture-check", "Listen and check", "说对了吗？", "看这五幅图，听到的和画的一样吗？",
                   page: "ab-20", mode: "tickOrCross", track: "ab-2.04", choices: ticks, rows: [
        ("例题 · 图 1", "✓", (0.1, 4.6)), ("图 2", "✓", (6.9, 11.4)), ("图 3", "✗", (13.9, 19)),
        ("图 4", "✗", (21.3, 26.1)), ("图 5", "✓", (28.7, 33.5))
    ]),
    schoolExercise("school-path", "Listen and follow", "走出教室迷宫", "从女孩旁边的椅子出发。每听一段，选出下一格的物品。",
                   page: "ab-20", mode: "listenAndFind", track: "ab-2.05", printPage: true,
                   choices: ["chairs", "books", "board", "classroom", "pencils", "cupboard", "tables", "bookcase"], rows: [
        ("例题 · 起点", "chairs", (0.3, 2.83)), ("例题 · 第 2 格", "classroom", (3.66, 6)),
        ("第 3 格", "bookcase", (6.96, 9.03)), ("第 4 格", "cupboard", (10.11, 12)),
        ("第 5 格", "books", (13, 15.5)), ("第 6 格", "board", (16.4, 18.35)),
        ("第 7 格", "tables", (19.3, 21.96)), ("终点", "pencils", (22.85, 25.6))
    ]),
    schoolExercise("school-ws5", "Listen and number", "听音找家具", "听听每个序号说的是什么，选出对应的图。",
                   page: "vocab-2", mode: "listenAndFind", track: "ws-05", printPage: true,
                   choices: ["左上", "右上", "中间", "左下", "右下"], rows: [
        ("例题 · 1 号", "右上", (7.34, 14.04)), ("2 号", "左下", (14.78, 21)),
        ("3 号", "左上", (21.88, 28.13)), ("4 号", "右下", (28.89, 34.84)), ("5 号", "中间", (35.7, 42))
    ])
])


let colourAndPosition: [Clip] = [(9.1, 17.85), (18.85, 26.93), (27.53, 35.56)]
let schoolLesson4 = schoolLesson(4, "language2", "Where is it?", "东西在哪里", "用 in、on、under 描述位置。", [
    schoolVideo(4, "Where's my bag?", "书包在哪里", "听听书包在椅子上还是后面。小鸟又在哪里？"),
    schoolExercise("school-crayon", "Where's the crayon?", "蜡笔藏在哪幅图？", "听录音，找到对应的图，再大声说出图号。",
                   page: "pb-21", mode: "chooseNumber", track: "pb-2.10", choices: ["1", "2", "3", "4"], rows: [
        ("第一句", "4", (0.1, 3.5)), ("第二句", "3", (5.85, 9.56)), ("第三句", "1", (12, 15.51)), ("第四句", "2", (17.9, 21.28))
    ]),
    schoolPage(21, "Sue's pencil", "帮苏找铅笔", "听苏和爸爸的对话。把一只手当桌子，用另一只手示范里面、上面和下面。",
               tracks: [recording("pb-2.09", "书包在哪里"), recording("pb-2.11", "苏和爸爸找铅笔")],
               points: [point("sue-table", "It's on the table.", "蜡笔在桌上。", 0.629, 0.806),
                        point("sue-book", "It's under the book.", "蓝铅笔在书下。", 0.13, 0.662),
                        point("sue-boat", "It's in the cupboard.", "小船在柜子里。", 0.515, 0.70),
                        point("sue-bag", "It's on the chair.", "书包在椅子上。", 0.312, 0.66)]),
    schoolExercise("school-sue", "Yes or no?", "听一听，对不对？", "看看苏身旁的人和物品，听听录音和图里的一样吗？",
                   page: "pb-21", mode: "tickOrCross", track: "pb-2.12", choices: ticks, rows: [
        ("录音说的那个人和图中陪着苏的人一样吗？", "✗", (0.1, 5.4)), ("绿色蜡笔的位置对吗？", "✓", (7.8, 14.1)),
        ("紫色书的位置对吗？", "✓", (16.38, 22.8)), ("铅笔的颜色对吗？", "✗", (25.25, 32.08)),
        ("书包的位置对吗？", "✗", (34.6, 40.98)), ("绿色铅笔的位置对吗？", "✓", (43.3, 49.72))
    ]),
    schoolReading("school-where", "位置问答", [
        practice("where-bag", "Where's my bag?", "我的书包在哪儿？"), practice("where-it", "Where is it?", "它在哪儿？"),
        practice("where-in", "The crayon's in the bag.", "蜡笔在书包里。", track: "pb-2.10", clip: (0.1, 3.5)),
        practice("where-on", "The crayon's on the bag.", "蜡笔在书包上。", track: "pb-2.10", clip: (17.9, 21.28)),
        practice("where-under", "The crayon's under the box.", "蜡笔在盒子下面。", track: "pb-2.10", clip: (5.85, 9.56))
    ]),
    schoolSentences("school-make-where", "说说它在哪里", [
        ("Where's my pencil?", "我的铅笔在哪儿？"), ("It's in the bag.", "在书包里。"),
        ("It's on the table.", "在桌子上。"), ("It's under the chair.", "在椅子下面。")
    ]),
    schoolExercise("school-crayon-place", "Listen and point", "指指哪支蜡笔", "听位置，找出这支蜡笔。",
                   page: "ab-21", mode: "listenAndFind", track: "ab-2.06", printPage: true, choices: positions, rows: [
        ("例题 · 第 1 支", "右下", (0.26, 4.35)), ("第 2 支", "右上", (6.72, 11.05)),
        ("第 3 支", "左上", (13.50, 17.33)), ("第 4 支", "左下", (19.76, 23.52))
    ]),
    schoolExercise("school-crayon-colour", "Listen and choose the colour", "给蜡笔选颜色", "再听一次，给刚才找到的蜡笔选颜色。",
                   page: "ab-21", mode: "colourPick", track: "ab-2.06", printPage: true, choices: colours, rows: [
        ("例题 · 书包里", "red", (0.26, 4.35)), ("盒子下面", "orange", (6.72, 11.05)),
        ("盒子里", "blue", (13.50, 17.33)), ("书包上面", "green", (19.76, 23.52))
    ]),
    schoolExercise("school-lines", "Listen and choose", "物品在哪里", "听清楚每件物品在哪里，选出位置。",
                   page: "ab-21", mode: "listenAndFind", track: "ab-2.07", printPage: true,
                   choices: ["书包里", "椅子上", "桌子上", "椅子下", "黑板下", "桌子下"], rows: [
        ("例题 · 蜡笔", "桌子上", (0.12, 5.55)), ("铅笔", "椅子下", (7.05, 12.42)),
        ("书", "书包里", (13.85, 19.04)), ("书包", "黑板下", (20.42, 25.85))
    ]),
    schoolExercise("school-ws6", "Listen and tick", "听位置，找图片", "听问答，每行选一幅图。",
                   page: "language-2", mode: "listenAndFind", track: "ws-06", printPage: true, choices: ["左图", "右图"], rows: [
        ("第 1 行", "左图", colourAndPosition[0]), ("第 2 行", "右图", colourAndPosition[1]), ("第 3 行", "左图", colourAndPosition[2])
    ]),
    schoolExercise("school-ws6-colour", "Listen and choose", "听物品选颜色", "再听一遍，给刚才选中的物品选颜色，再说说它在哪里。",
                   page: "language-2", mode: "colourPick", track: "ws-06", printPage: true, choices: colours, rows: [
        ("第 1 行的铅笔", "blue", colourAndPosition[0]), ("第 2 行的书包", "red", colourAndPosition[1]),
        ("第 3 行的书", "yellow", colourAndPosition[2])
    ])
])

// The printed story has eight pictures. The teacher's transcript groups some dialogue
// together. Keep the full recording and give each picture its own listening button.
let birdPanels: [Clip] = [(0.12, 15.73), (16.1, 29.1), (30.9, 56.05), (59.1, 71.5),
                          (73.0, 85.6), (86.4, 108.3), (109.55, 136.1), (137.05, 160)]
let friendPanels: [Clip] = [(17.6, 36.8), (40.1, 60.6), (64.7, 85.3), (89.4, 110), (113.5, 133.8), (135.2, 170)]
func storyTracks(_ file: String, _ clips: [Clip], _ range: Range<Int>) -> [PowerUpAudioTrack] {
    var tracks = range.lowerBound == 0 ? [recording(file, "听完整故事")] : []
    for n in range {
        tracks.append(recording(file, "第 \(n + 1) 格", id: "\(file)-scene-\(n + 1)", clip: clips[n]))
    }
    return tracks
}

let schoolLesson5 = schoolLesson(5, "literature1", "The bird and the cat", "小鸟和猫", "从画面和对白中找线索，按故事发生的顺序排图。", [
    PowerUpCard(id: "school-find", type: "rolePlayMission", titleEn: "Look, find and say", titleZh: "故事里有什么？",
                lilyGuideZh: "黄色小鸟已经打了勾。在两页画面里找找另外五样，再说出它们的颜色。",
                speakingPromptsEn: ["A yellow bird.", "A purple bag.", "A blue bookcase.", "A green chair.", "A black cat.", "A yellow cupboard."],
                previewImages: ["pages/pb-22.jpg", "pages/pb-23.jpg"]),
    schoolPage(22, "The bird and the cat", "小鸟和猫 · 前四格", "谁是雨果？点格号听故事，点画面跟读一句。",
               tracks: storyTracks("pb-2.13", birdPanels, 0..<4), points: [
        point("bird-1", "Draw and write.", "画一画，写一写。", 0.313, 0.455),
        point("bird-2", "It's in the window!", "它在窗边！", 0.72, 0.365),
        point("bird-3", "Hello, Hugo.", "你好，雨果。", 0.436, 0.834),
        point("bird-4", "Look at Hugo!", "看看雨果！", 0.784, 0.825)
    ]),
    schoolPage(23, "The bird and the cat", "小鸟和猫 · 后四格", "留心书包、蜡笔和小鸟的位置。最后老师怎么了？",
               tracks: storyTracks("pb-2.13", birdPanels, 4..<8), points: [
        point("bird-5", "The bag's on the floor.", "书包在地上。", 0.37, 0.22),
        point("bird-6", "The bird's on the cupboard.", "小鸟在柜子上。", 0.72, 0.18),
        point("bird-7", "It's in the window again.", "它又回到窗边了。", 0.10, 0.52),
        point("bird-8", "I'm angry!", "我生气了！", 0.85, 0.51)
    ]),
    activity("school-hugo", "Who is Hugo?", "雨果和小鸟", guide: "想想故事里的小动物，看看小鸟换了几次地方。",
             page: "pb-22", mode: "pictureMatch", items: [
        question("school-hugo-1", "Who is Hugo?", "雨果是谁？", choices: ["猫", "小鸟", "老师"], answer: "猫", feedback: "Hugo is the school cat."),
        question("school-hugo-2", "Where's the bird?", "小鸟一开始在哪儿？", choices: ["书架上", "老师的包上", "窗边"], answer: "窗边", feedback: "It's in the window."),
        question("school-hugo-3", "Where is it now?", "雨果进门时，小鸟停在哪儿？", choices: ["书架上", "老师的包上", "窗边"], answer: "老师的包上", feedback: "It's on the teacher's bag.")
    ]),
    schoolExercise("school-order", "Number the pictures", "故事排排队", "按故事顺序给小图选号码。右下角是第一个。",
                   page: "ab-22", mode: "chooseNumber", choices: Array(numbers.prefix(5)), rows: [
        ("上排左图排第几？", "4", nil), ("上排中图呢？", "2", nil), ("上排右图呢？", "3", nil),
        ("下排左图呢？", "5", nil), ("例题 · 下排右图", "1", nil)
    ]),
    schoolExercise("school-hugo-check", "Look and listen", "录音和画面一样吗？", "听一听，对照每幅图，一样选勾，不一样选叉。",
                   page: "ab-22", mode: "tickOrCross", track: "ab-2.08", choices: ticks, rows: [
        ("例题 · 门边的猫", "✗", (0.18, 4.1)), ("图 1", "✗", (6.53, 12.1)), ("图 2", "✗", (14.5, 20.5)),
        ("图 3", "✓", (22.95, 28.7)), ("图 4", "✗", (31.25, 37.3)), ("图 5", "✓", (39.9, 45.94))
    ])
])

let schoolLesson6 = schoolLesson(6, "literature2", "Who is happy?", "谁开心了", "从表情和动作推断开心、难过和生气。", [
    schoolExercise("school-happy", "Who is happy?", "谁开心了？", "看看结尾的表情。开心选勾，不开心选叉。",
                   page: "pb-23", mode: "tickOrCross", choices: ticks, rows: [
        ("例题 · 雨果开心吗？", "✗", nil), ("老师开心吗？", "✗", nil), ("小鸟开心吗？", "✓", nil)
    ]),
    schoolReading("school-feelings", "读出角色的心情", [
        practice("feeling-bird", "The bird is happy.", "小鸟很开心。"), practice("feeling-cat", "Hugo is sad.", "雨果很难过。"),
        practice("feeling-teacher", "The teacher is angry.", "老师生气了。")
    ]),
    PowerUpCard(id: "school-act", type: "rolePlayMission", titleEn: "Act it out", titleZh: "小鸟、猫和老师",
                lilyGuideZh: "选一个角色。录音里提到你时，做出它的动作。再换个角色试试。",
                speakingPromptsEn: ["Where's the bird?", "It's on the teacher's bag.", "Where's the bird now?", "It's in the window again."],
                missionAudio: "audio/pb-2.13.mp3", previewImages: ["pages/pb-22.jpg", "pages/pb-23.jpg"]),
    schoolExercise("school-books", "Listen and choose the colour", "找出教室里的书", "找准录音说的是哪本书，选出它的颜色。",
                   page: "ab-23", mode: "colourPick", track: "ab-2.09", printPage: true, choices: colours, rows: [
        ("例题 · 老师椅子下的书", "red", (0.45, 32.8)), ("黑板上画的书", "blue", (33.95, 48.65)),
        ("男孩书包里的书", "green", (49.77, 67.8)), ("书架里的书", "purple", (68.9, 81.8)),
        ("柜子下方照片里的书", "yellow", (83.17, 99.9))
    ]),
])

let schoolLesson7 = schoolLesson(7, "phonics", "The sound of b", "首音 b", "听出单词开头的音，找出不同的一项。", [
    schoolPage(24, "Can you remember?", "小男孩钓到了什么", "听儿歌，点点男孩、小船、小鸟和书。再试着自己念一遍。",
               tracks: [recording("pb-2.14", "男孩、小船、小鸟和书")],
               points: [point("sound-boy", "boy", "男孩", 0.628, 0.30, track: "pb-2.15", clip: (15.89, 17.17)),
                        point("sound-boat", "boat", "小船", 0.52, 0.404, track: "pb-2.15", clip: (0.19, 1.42)),
                        point("sound-bird", "bird", "小鸟", 0.53, 0.24),
                        point("sound-book", "book", "书", 0.4, 0.487, track: "pb-2.15", clip: (31.45, 32.64))]),
    schoolExercise("school-sound", "Listen for b", "开头的音一样吗？", "从上排左边开始听。和小船开头的音一样就选勾，不一样选叉。",
                   page: "pb-24", mode: "tickOrCross", track: "pb-2.15", choices: ticks, rows: [
        ("例题 · 上排第 1 幅", "✓", (0.14, 3.69)), ("上排第 2 幅", "✗", (5.13, 9.1)),
        ("上排第 3 幅", "✗", (10.45, 14.4)), ("上排第 4 幅", "✓", (15.84, 19.5)),
        ("下排第 1 幅", "✓", (20.91, 24.7)), ("下排第 2 幅", "✗", (25.95, 30.1)),
        ("下排第 3 幅", "✓", (31.42, 35.1)), ("下排第 4 幅", "✓", (36.24, 40.12))
    ]),
    PowerUpCard(id: "school-check-b", type: "rolePlayMission", titleEn: "Listen and check", titleZh: "听录音核对首音",
                lilyGuideZh: "再听一遍，核对刚才选的图，把开头音相同的词连起来说。",
                speakingPromptsEn: ["Boat, boy, bag, book, bus."], missionAudio: "audio/pb-2.16.mp3", previewImages: ["pages/pb-24.jpg"]),
    schoolExercise("school-sounds-ab", "Listen and point", "听词指图", "从左往右数，听到的是第几幅？",
                   page: "ab-24", mode: "chooseNumber", track: "ab-2.10", choices: ["1", "2", "3", "4"], rows: [
        ("听第一个词", "3", (4.65, 8.45)), ("听第二个词", "1", (9.76, 13.6)),
        ("听第三个词", "4", (14.96, 18.84)), ("听第四个词", "2", (20, 23.9))
    ]),
    schoolExercise("school-odd", "Find the odd one", "找出首音不同的图", "从左往右数，哪幅图的首音和另外三幅不同？",
                   page: "ab-24", mode: "chooseNumber", choices: ["1", "2", "3", "4"], rows: [
        ("例题 · 第 1 行", "3", nil), ("第 2 行", "2", nil), ("第 3 行", "1", nil), ("第 4 行", "4", nil)
    ]),
    schoolReading("school-say-b", "念念留下来的词", [
        practice("b-row-1", "Boat, bus, blue.", "小船、巴士、蓝色。"),
        practice("b-row-2", "Boy, bird, book.", "男孩、小鸟、书。"),
        practice("b-row-3", "Bag, boy, board.", "书包、男孩、黑板。"),
        practice("b-row-4", "Blue, box, bookcase.", "蓝色、盒子、书架。")
    ])
])

let schoolLesson8 = schoolLesson(8, "crossCurricular", "Primary and secondary colours", "混合颜色", "辨认三原色和间色，做一个彩色转盘。", [
    schoolVideo(5, "Primary and secondary colours", "颜色是怎么变的", "看看两种颜料混合后变成了什么颜色。"),
    schoolExercise("school-video-colours", "Primary or secondary?", "视频里的两个问题", "回想片尾的两个颜色，它们是原色还是间色？",
                   page: "pb-25", mode: "pictureMatch", choices: ["原色", "间色"], rows: [
        ("红书包的红色", "原色", nil), ("绿色", "间色", nil)
    ]),
    schoolPage(25, "Point and say", "调色盘", "先找红、黄、蓝三种颜料。点一点，说说颜色，听录音学调色。",
               tracks: [recording("pb-2.17", "听听颜色怎么调")], points: [
        point("mix-red", "red", "红色", 0.585, 0.34), point("mix-yellow", "yellow", "黄色", 0.46, 0.46),
        point("mix-blue", "blue", "蓝色", 0.78, 0.43), point("mix-orange", "orange", "橙色", 0.439, 0.37),
        point("mix-green", "green", "绿色", 0.632, 0.467), point("mix-purple", "purple", "紫色", 0.748, 0.346)
    ]),
    schoolExercise("school-mix", "Match the colours", "给物品找颜色", "听录音，选出能调出这种颜色的两种原色。",
                   page: "pb-25", mode: "listenAndFind", track: "pb-2.18", choices: ["红和黄", "蓝和黄", "蓝和红"], rows: [
        ("例题 · 蜡笔", "蓝和红", (0.21, 15.35)), ("铅笔", "红和黄", (17.49, 30.35)), ("书", "蓝和黄", (32.6, 49.27))
    ]),
    schoolExercise("school-paint", "Find the missing colour", "还缺什么颜色？", "看看每行的色块，选出缺少的颜色。第三行缺的是一种原色。",
                   page: "ab-25", mode: "colourPick", printPage: true, choices: colours, rows: [
        ("例题 · 红和黄调出什么？", "orange", nil), ("黄和蓝调出什么？", "green", nil), ("蓝和什么调出紫色？", "red", nil)
    ]),
    schoolExercise("school-circles", "Choose and say", "教室里的颜色", "看看教室里的东西，选出它的颜色属于原色还是间色。",
                   page: "ab-25", mode: "pictureMatch", printPage: true, choices: ["原色", "间色"], rows: [
        ("苹果的红色", "原色", nil), ("葡萄的绿色", "间色", nil), ("香蕉的黄色", "原色", nil),
        ("前排桌子的蓝色", "原色", nil), ("左边桌子的紫色", "间色", nil), ("右边桌子的橙色", "间色", nil)
    ]),
    schoolReading("school-mix-read", "说出调色的方法", [
        practice("make-orange", "Yellow and red make orange.", "黄和红调出橙色。", track: "pb-2.17", clip: (15.22, 20.10)),
        practice("make-green", "Yellow and blue make green.", "黄和蓝调出绿色。", track: "pb-2.17", clip: (21.31, 26.6)),
        practice("make-purple", "Red and blue make purple.", "红和蓝调出紫色。", track: "pb-2.17", clip: (27.77, 33.38))
    ]),
    speakAbout("school-spinner", "Mix two colours", "两种颜色变一变", guide: "看看调色盘，猜猜红色和黄色放在一起会变成什么颜色，再跟读答案。",
               page: "craft-02", prompts: ["What colour is it?", "Red and yellow make orange.", "Yellow and blue make green."],
               paper: "每个圆选两种原色，隔一格涂一种。剪下贴到纸盘两面，请大人帮忙穿线。转起来看看！", previews: ["pages/pb-25.jpg"])
])

let schoolLesson9 = schoolLesson(9, "story", "A new friend", "新朋友", "听懂卡梅隆找小鸟的故事，理解朋友分享的心情。", [
    schoolVideo(6, "The Friendly family", "卡梅隆找小鸟", "卡梅隆在哪些地方找过小鸟？看看最后来了谁。"),
    schoolPage(26, "A new friend", "一条鱼和一位朋友", "点格号听故事。数数鱼，想想卡梅隆的心情发生了什么变化。",
               tracks: storyTracks("pb-2.19", friendPanels, 0..<6), points: [
        point("frida-1", "Is it on the table?", "它在桌子上吗？", 0.17, 0.29),
        point("frida-2", "Is it under the chair?", "它在椅子下面吗？", 0.866, 0.346),
        point("frida-3", "Is it in the cupboard?", "它在柜子里吗？", 0.149, 0.54),
        point("frida-4", "Four fish!", "四条鱼！", 0.72, 0.59),
        point("frida-5", "They're my fish!", "那是我的鱼！", 0.32, 0.84),
        point("frida-6", "Thanks, Frida!", "谢谢你，弗里达！", 0.76, 0.83)
    ]),
    schoolExercise("school-friend", "Look at the story", "故事里的小细节", "跟着画面回忆故事，判断下面的说法。",
                   page: "pb-26", mode: "tickOrCross", choices: ticks, rows: [
        ("小鸟在桌上吗？", "✗", nil), ("小鸟躲在椅子下面吗？", "✗", nil), ("在柜子里吗？", "✗", nil),
        ("第 4 格里有四条鱼吗？", "✓", nil), ("小鸟飞来时，卡梅隆还很开心吗？", "✗", nil),
        ("弗里达最后送给他一条鱼吗？", "✓", nil)
    ]),
    schoolExercise("school-dialogue", "Listen and check", "台词说对了吗？", "听听每格的台词，和故事里一样吗？",
                   page: "ab-26", mode: "tickOrCross", track: "ab-2.11", choices: ticks, rows: [
        ("例题 · 第 1 格", "✗", (0.6, 6.15)), ("第 2 格", "✓", (8.26, 13.75)),
        ("第 3 格", "✓", (16.1, 21.65)), ("第 4 格", "✗", (24.1, 30.5)),
        ("第 5 格", "✓", (32.94, 40.12)), ("第 6 格", "✗", (42.4, 50.73))
    ]),
    PowerUpCard(id: "school-fish", type: "rolePlayMission", titleEn: "Where is the fish?", titleZh: "小鱼在哪里",
                lilyGuideZh: "先给最后一格配音。再想象小鱼藏起来了，听一听，跟着问它在哪里。",
                speakingPromptsEn: ["Here, a fish for you.", "Thanks, Frida!", "Where's the fish?", "Is it on the bookcase?"],
                previewImages: ["pages/pb-26.jpg"],
                paperGuideZh: "分角色演演最后一格。再画一条鱼，藏起来，让家人用英语猜它在哪里。"
            )
])


// Extension #1 uses the same six exchanges for the picture choice and the written response.
let schoolTestCuts: [Clip] = [(12.83, 19.31), (19.92, 26.42), (26.94, 34.09),
                              (34.83, 42.17), (43.05, 50.49), (50.93, 58.06)]
let schoolTestListen = schoolExercise("school-test-listen", "Listen and tick", "测验 · 听音选图",
    "听对话，在对应的一行选左边、中间或右边的图。第一行是例题。",
    page: "ext-01", mode: "listenAndFind", track: "ext-tr02", printPage: true, choices: ["左", "中", "右"],
    rows: [("例题 · 第 1 行", "中", schoolTestCuts[0]), ("第 2 行", "左", schoolTestCuts[1]),
           ("第 3 行", "右", schoolTestCuts[2]), ("第 4 行", "左", schoolTestCuts[3]),
           ("第 5 行", "右", schoolTestCuts[4]), ("第 6 行", "中", schoolTestCuts[5])])
let schoolTestAnswers = activity("school-test-ask", "Answer the questions", "测验 · 回答问题",
    guide: "再听对话，选出答案，然后试着用英语回答。", page: "ext-01",
    mode: "listenAndFind", track: "ext-tr02", printable: true, items: [
        question("ask-1", "What are they?", "例题 · 第 1 行", choices: ["chairs", "crayons", "pencils"],
                 answer: "chairs", feedback: "They're chairs.", clip: schoolTestCuts[0]),
        question("ask-2", "What are they?", "第 2 行", choices: ["bags", "tables", "teachers"],
                 answer: "bags", feedback: "They're bags.", clip: schoolTestCuts[1]),
        question("ask-3", "Are they crayons?", "第 3 行", choices: ["Yes", "No"],
                 answer: "Yes", feedback: "Yes, they are.", clip: schoolTestCuts[2]),
        question("ask-4", "Are they chairs?", "第 4 行", choices: ["Yes", "No"],
                 answer: "No", feedback: "No, they're tables.", clip: schoolTestCuts[3]),
        question("ask-5", "What are they?", "第 5 行", choices: ["bags", "crayons", "pencils"],
                 answer: "pencils", feedback: "They're pencils.", clip: schoolTestCuts[4]),
        question("ask-6", "Are they teachers?", "第 6 行", choices: ["Yes", "No"],
                 answer: "Yes", feedback: "Yes, they are.", clip: schoolTestCuts[5])
    ])
let schoolPlaces = ["黑板上", "柜子里", "书架上", "黄椅子上", "桌子下"]
let schoolLesson10 = schoolLesson(10, "review", "Review and test", "复习与测验", "复习学校词汇和物品位置，完成海报展示和测验。", [
    schoolExercise("school-stickers", "Listen and find", "把贴图放在哪里？", "听听两个孩子在说哪件东西，找到图中对应的空位。",
                   page: "pb-27", mode: "stickerPlace", track: "pb-2.20", choices: schoolPlaces, rows: [
        ("紫色书包", "黄椅子上", (0.31, 24.04)), ("铅笔", "柜子里", (26.37, 37.13)), ("蜡笔", "桌子下", (39.6, 58.25)),
        ("班里的鱼", "书架上", (60.65, 74.91)), ("小鸟", "黑板上", (77.43, 99.02))
    ]),
    schoolExercise("school-bus-boat", "Listen and match", "巴士和船", "听清颜色和位置，指一指应该把它们连到哪儿。",
                   page: "pb-27", mode: "listenAndFind", track: "pb-2.21", choices: ["黄色书包里", "橙色铅笔下方的柜子里", "绿色椅子上"], rows: [
        ("绿色巴士", "黄色书包里", (0.12, 10.94)), ("蓝色小船", "橙色铅笔下方的柜子里", (13.26, 26.6))
    ]),
    schoolExercise("school-review", "Listen and choose the colour", "萨莉的教室", "先看橙色书包的例子，再听对话，给教室里的东西选颜色。",
                   page: "ab-27", mode: "colourPick", track: "ab-2.12", printPage: true, choices: colours, rows: [
        ("例题 · 黑板下的书包", "orange", (0.15, 42.07)), ("书架", "purple", (43.2, 64.9)),
        ("紫色椅子前的桌子", "yellow", (66, 84.48)), ("红铅笔上方的椅子", "green", (85.63, 106.29)),
        ("柜子", "blue", (107.45, 131.54)), ("黑板上的巴士", "red", (132.67, 156.87))
    ]),
    speakAbout("school-poster", "At school", "教室里的物品", guide: "挑一张图，说说它是什么。再用铅笔和桌子练习问答。",
               page: "poster", prompts: ["What's this?", "Where is it?", "The pencil's on the table."],
               paper: "挑几样东西，画在另一件物品的上面、下面或里面。把新的一页加到上次的海报里。"),
    schoolTestListen,
    schoolTestAnswers,
    schoolExercise("school-test-find", "Find the number", "测验 · 找出细节", "在大图里找到圆圈中的细节，选出编号。第一幅是例题。",
                   page: "ext-02", mode: "chooseNumber", printPage: true, choices: numbers, rows: [
        ("例题 · a", "1", nil), ("b", "2", nil), ("c", "6", nil), ("d", "4", nil), ("e", "5", nil), ("f", "3", nil)
    ]),
    schoolSentences("school-test-write", "测验 · 写一写，说一说", [
        ("The pencil is in the bag.", "例题 a · 铅笔在包里。"), ("The bag is on the chair.", "b · 书包在椅子上。"),
        ("The crayon is on the table.", "c · 蜡笔在桌子上。"), ("The boat is in the cupboard.", "d · 小船在柜子里。"),
        ("The books are on the bookcase.", "e · 书在书架上。"), ("The pencil is under the book.", "f · 铅笔在书下面。")
    ], image: "pages/ext-02.jpg", printablePdf: "docs/ext-02.pdf"),
    speakAbout("school-home-find", "Find six things", "教室里找一找", guide: "在教室里找出下方的六件东西，听一听，再用英语问问它们在哪里。",
               page: "hb-04", prompts: ["Where's the cat?", "Where's the bird?", "Where's the bag?"],
               paper: "小猫已经连好了。圈出铅笔、书架、小鸟、书包和书，连到下方的小图。"),
    schoolExercise("school-home-count", "Count", "合起来有几个？", "数一数每行的物品，把两边的数量加起来，再用英语说出来。",
                   page: "hb-04", mode: "chooseNumber", printPage: true, choices: numbers, rows: [
        ("例题 · 蜡笔", "3", nil), ("铅笔", "5", nil), ("书", "6", nil)
    ]),
    schoolExercise("school-home-colour", "Our world", "按数字选颜色", "按右上方的颜色表，选出桌子、椅子和毛衣的颜色。",
                   page: "hb-05", mode: "colourPick", printPage: true, choices: ["blue", "yellow", "red"], rows: [
        ("桌子", "red", nil), ("椅子", "yellow", nil), ("毛衣", "blue", nil)
    ]),
    schoolExercise("school-home-hidden", "What can you see?", "藏在点点里的家具", "看看有圆点的格子连在一起像什么，选出对应的图片。",
                   page: "hb-05", mode: "pictureMatch", printPage: true, choices: ["chair", "cupboard", "bookcase", "table"], pictures: [43, 44, 42, 45], rows: [
        ("左边藏着什么？", "chair", nil), ("右边呢？", "cupboard", nil)
    ]),
    schoolReading("school-home-say", "说快一点试试", [practice("two-teachers", "Two teachers.", "两位老师。")]),
])

var unit2 = PowerUpUnit(
    id: "unit-02", courseID: "powerup-0", unitNumber: 2, title: "At school", titleZh: "在学校",
    literacyStage: "active_read_spell",
    outcomesZh: ["说出学校和教室里的物品", "用复数提问和回答，描述物品的位置", "听懂故事，辨认首音，尝试混色"],
    keyPatterns: ["What are they? They're ...", "Are they ...? Yes, they are. No, they aren't.",
                  "Where's my ...? Where is it? It's in / on / under ..."],
    phonicsFocus: "Initial sound b", crossCurricularTopic: "Primary and secondary colours",
    vocabulary: unit2Vocab,
    lessons: [schoolLesson1, schoolLesson2, schoolLesson3, schoolLesson4, schoolLesson5,
              schoolLesson6, schoolLesson7, schoolLesson8, schoolLesson9, schoolLesson10],
    homeBookletPages: ["pages/hb-04.jpg", "pages/hb-05.jpg"],
    craftPdf: "docs/craft-02.pdf", craftPreviewImage: "pages/craft-02.jpg"
)


// MARK: - Units 3–9 Modular Blueprint Loader (scripts/powerup-units/unit-03.json ... unit-09.json)

struct PowerUpUnitExportConfig: Codable {
    var unitNumber: Int
    var pagesStart: Int
    var pagesEnd: Int
    var pbCount: Int
    var abCount: Int
    var flashcardsStart: Int
    var flashcardsEnd: Int
    var extraFlashcards: [Int]
    var vocabWSTracks: [Int]
    var lpWSTracks: [Int]
    var extPdfEntry: String
    var extAudioEntry: String
    var extAudioName: String
    var revPdfEntry: String?
    var revAudioEntry: String?
    var revAudioName: String?
    var homeBookletPages: [Int]
    var printableABPages: [Int]
    var posterTitle: String
}

struct PowerUpUnitSummaryConfig: Codable {
    var subtitleZh: String
    var vocabPreview: [String]
}

struct PowerUpUnitBlueprint: Codable {
    var export: PowerUpUnitExportConfig
    var summary: PowerUpUnitSummaryConfig
    var unit: PowerUpUnit
}

let blueprintsDir = repoRoot.appendingPathComponent("scripts/powerup-units", isDirectory: true)
let decoder = JSONDecoder()
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

var manifestUnits: [PowerUpUnitSummary] = [
    PowerUpUnitSummary(id: "unit-00", unitNumber: 0, title: "Hello", titleZh: "启程问候", subtitleZh: "打招呼、数到六、说颜色", literacyStage: "active_read_spell", coverImage: "unit-00/pages/pb-04.jpg", folder: "unit-00", available: true, lessonCount: 4, videoCount: 3, vocabPreview: ["bus", "bird", "boat", "book", "cat", "one", "red", "blue"]),
    PowerUpUnitSummary(id: "unit-01", unitNumber: 1, title: "Friends and family", titleZh: "朋友和家人", subtitleZh: "介绍家人，问姓名和年龄", literacyStage: "active_read_spell", coverImage: "unit-01/pages/pb-08.jpg", folder: "unit-01", available: true, lessonCount: 10, videoCount: 6, vocabPreview: ["man", "woman", "boy", "girl", "family", "mum", "dad", "brother", "sister", "pet"]),
    PowerUpUnitSummary(id: "unit-02", unitNumber: 2, title: "At school", titleZh: "在学校", subtitleZh: "认教室物品，说方位，调颜色", literacyStage: "active_read_spell", coverImage: "unit-02/pages/pb-18.jpg", folder: unit2.id, available: true, lessonCount: unit2.lessons.count, videoCount: videoRoles.count, vocabPreview: ["bag", "pencil", "teacher", "chair", "table"]),
]

applyFraming(to: &unit0)
try await exportFilmQuestions(&unit1, into: u1Dir)
try await exportFilmQuestions(&unit2, into: u2Dir)
applyFraming(to: &unit1)
applyFraming(to: &unit2)
let u0CardsCount = verifyUnit(unit0, in: u0Dir)
let u1CardsCount = verifyUnit(unit1, in: u1Dir)
let u2CardsCount = verifyUnit(unit2, in: u2Dir)
try! encoder.encode(unit0).write(to: u0Dir.appendingPathComponent("unit.json"), options: .atomic)
try! encoder.encode(unit1).write(to: u1Dir.appendingPathComponent("unit.json"), options: .atomic)
try encoder.encode(unit2).write(to: u2Dir.appendingPathComponent("unit.json"), options: .atomic)
print("  [Unit 0: Hello] Verified \(unit0.lessons.count) lessons, \(u0CardsCount) interactive cards")
print("  [Unit 1: Friends and family] Verified \(unit1.lessons.count) lessons, \(u1CardsCount) interactive cards")
print("  [Unit 2: At school] Verified \(unit2.lessons.count) lessons, \(u2CardsCount) interactive cards")

for unitNum in 3...9 {
    let bpURL = blueprintsDir.appendingPathComponent(String(format: "unit-%02d.json", unitNum))
    guard fileManager.fileExists(atPath: bpURL.path) else {
        fail("Missing unit blueprint: \(bpURL.path)")
    }
    let bp = try decoder.decode(PowerUpUnitBlueprint.self, from: Data(contentsOf: bpURL))
    let cfg = bp.export
    var u = bp.unit
    applyFraming(to: &u)
    guard cfg.unitNumber == unitNum && u.unitNumber == unitNum else {
        fail("Blueprint unit number mismatch in \(bpURL.lastPathComponent)")
    }
    let uDir = outputDir.appendingPathComponent(u.id, isDirectory: true)
    let uCardsDir = uDir.appendingPathComponent("cards", isDirectory: true)
    try exportClassroom(unit: unitNum, pages: cfg.pagesStart...cfg.pagesEnd,
                        pbCount: cfg.pbCount, abCount: cfg.abCount,
                        flashcards: cfg.flashcardsStart...cfg.flashcardsEnd, into: uDir)
    try await exportFilmQuestions(&u, into: uDir)
    if (4...9).contains(unitNum) {
        // A portrait is enough when the dialogue is about the learner.
        renderFlashcards(19...19, into: uCardsDir)
    }
    if unitNum == 4 {
        // PB 41 and AB 41. Use the things named in the recording, not the speakers’ faces.
        renderDetails(pbDoc, page: 41, into: uCardsDir, prefix: "supplies", regions: [
            CGRect(x: 0.095, y: 0.203, width: 0.182, height: 0.140),
            CGRect(x: 0.393, y: 0.203, width: 0.184, height: 0.140),
            CGRect(x: 0.674, y: 0.203, width: 0.187, height: 0.140)
        ])
        renderDetails(abDoc, page: 41, into: uCardsDir, prefix: "things", regions: [
            CGRect(x: 0.063, y: 0.404, width: 0.159, height: 0.101),
            CGRect(x: 0.224, y: 0.405, width: 0.116, height: 0.101),
            CGRect(x: 0.371, y: 0.400, width: 0.114, height: 0.105),
            CGRect(x: 0.506, y: 0.403, width: 0.123, height: 0.102),
            CGRect(x: 0.646, y: 0.402, width: 0.137, height: 0.109),
            CGRect(x: 0.786, y: 0.407, width: 0.166, height: 0.099)
        ])
    }
    if unitNum == 5 {
        // AB 50, Hugo on the right. Use the monster described by the exercise, not the vocabulary dog.
        renderDetails(abDoc, page: 50, into: uCardsDir, prefix: "monster", regions: [
            CGRect(x: 0.711, y: 0.318, width: 0.043, height: 0.046), // ear
            CGRect(x: 0.638, y: 0.335, width: 0.080, height: 0.019), // three eyes
            CGRect(x: 0.576, y: 0.414, width: 0.226, height: 0.133), // six legs
            CGRect(x: 0.650, y: 0.353, width: 0.053, height: 0.025), // two mouths
            CGRect(x: 0.624, y: 0.286, width: 0.113, height: 0.044)  // hair
        ])
    }
    if unitNum == 6 {
        // AB 67 is a tracing worksheet. The matching exercise needs only the
        // five objects, without the material names printed below them.
        guard let page = abDoc.page(at: 67) else { fail("Missing AB 67") }
        let pictures = [
            CGRect(x: 0.120, y: 0.125, width: 0.118, height: 0.110),
            CGRect(x: 0.391, y: 0.142, width: 0.218, height: 0.094),
            CGRect(x: 0.690, y: 0.110, width: 0.230, height: 0.124),
            CGRect(x: 0.265, y: 0.300, width: 0.198, height: 0.100),
            CGRect(x: 0.535, y: 0.291, width: 0.235, height: 0.120)
        ]
        for (index, box) in pictures.enumerated() {
            // The plane and book overlap the x-coordinate of the number
            // badges. Exclude just those corners, not the tips of the objects.
            let x = box.minX, y = box.minY
            let outline: [CGPoint] = index == 2 || index == 4 ? [
                .init(x: x + 0.014, y: y), .init(x: box.maxX, y: y),
                .init(x: box.maxX, y: box.maxY), .init(x: x, y: box.maxY),
                .init(x: x, y: y + 0.033), .init(x: x + 0.014, y: y + 0.033)
            ] : []
            renderPDFPage(page, to: uCardsDir.appendingPathComponent("material-\(index + 1).jpg"),
                          scale: 5, cropNorm: box, outline: outline)
        }
    }
    for extraFC in cfg.extraFlashcards {
        renderFlashcards(extraFC...extraFC, into: uCardsDir)
    }
    try exportWorksheets(unit: unitNum, vocabulary: cfg.vocabWSTracks, language: cfg.lpWSTracks, into: uDir)
    try unzipBytes(zip: testZip, entry: cfg.extAudioEntry)
        .write(to: uDir.appendingPathComponent("audio/\(cfg.extAudioName)"))
    renderSupplement(unzipBytes(zip: testZip, entry: cfg.extPdfEntry), names: ["ext-01", "ext-02"], into: uDir)
    if let revPdf = cfg.revPdfEntry, let revAudio = cfg.revAudioEntry, let revName = cfg.revAudioName {
        try unzipBytes(zip: testZip, entry: revAudio)
            .write(to: uDir.appendingPathComponent("audio/\(revName)"))
        // Only the first review has landscape exercises printed sideways on portrait pages.
        renderSupplement(unzipBytes(zip: testZip, entry: revPdf), names: ["rev-01", "rev-02"],
                         into: uDir, clockwise: unitNum == 3)
    }
    let craftName = String(format: "craft-%02d", unitNum)
    renderSupplement(unzipBytes(zip: craftZip, entry: "Crafts Worksheets/Power Up Second Edition 0_Craft Worksheet_Unit \(unitNum).pdf"),
                     names: [craftName], into: uDir)
    for p in cfg.printableABPages {
        savePrintable(abDoc, pages: [p], name: String(format: "ab-%02d", p), into: uDir)
    }
    for hp in cfg.homeBookletPages {
        guard let page = booklet.page(at: hp - 1) else { fail("Missing Home Booklet page \(hp)") }
        let tag = String(format: "hb-%02d", hp)
        renderPDFPage(page, to: uDir.appendingPathComponent("pages/\(tag).jpg"))
        savePrintable(booklet, pages: [hp - 1], name: tag, into: uDir)
    }
    let unitPoster = PDFDocument()
    unitPoster.insert(posterSheet(numbers: Array(cfg.flashcardsStart...cfg.flashcardsEnd),
                                  title: cfg.posterTitle, cardsDir: uCardsDir), at: 0)
    guard let posterPage = unitPoster.page(at: 0) else { fail("Missing poster for \(u.id)") }
    renderPDFPage(posterPage, to: uDir.appendingPathComponent("pages/poster.jpg"), scale: 1.2)
    savePrintable(unitPoster, pages: [0], name: "poster", into: uDir)

    let cardsCount = verifyUnit(u, in: uDir)
    try encoder.encode(u).write(to: uDir.appendingPathComponent("unit.json"), options: .atomic)
    manifestUnits.append(PowerUpUnitSummary(
        id: u.id, unitNumber: u.unitNumber, title: u.title, titleZh: u.titleZh,
        subtitleZh: bp.summary.subtitleZh, literacyStage: u.literacyStage,
        coverImage: String(format: "%@/pages/pb-%02d.jpg", u.id, cfg.pagesStart),
        folder: u.id, available: true, lessonCount: u.lessons.count,
        videoCount: videoRoles.count, vocabPreview: bp.summary.vocabPreview
    ))
    print("  [Unit \(unitNum): \(u.title)] Verified \(u.lessons.count) lessons, \(cardsCount) interactive cards")
}

guard framing.isEmpty else { fail("Unknown activity IDs for page regions: \(framing.keys.sorted())") }
let courseManifest = PowerUpCourseManifest(
    courseID: "powerup-0",
    title: "Power Up 0 · Start Smart",
    titleZh: "剑桥启蒙英语 · Power Up 0",
    edition: "Second Edition (2025)",
    units: manifestUnits
)
try! encoder.encode(courseManifest).write(to: outputDir.appendingPathComponent("course.json"), options: .atomic)
