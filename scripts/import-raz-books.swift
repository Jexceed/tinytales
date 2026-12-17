#!/usr/bin/env swift
import Foundation
import CryptoKit
import PDFKit
import AVFoundation
import AppKit
import Vision

// Batch-imports local RAZ A–D source assets into TinyTales' managed
// Application Support books directory:
//   ~/Library/Application Support/com.jexceed.tinytales/books/raz-<level>/
// Example: swift scripts/import-raz-books.swift --level B --output /tmp/import/raz-b
// Commercial source files stay outside Git and outside the app bundle.

struct VocabEntry: Codable {
    var word: String
    var zh: String
    var page: Int?
}

struct BookPageData: Codable {
    var index: Int
    var bookPage: Int
    var role: String // "cover" | "story"
    var image: String
    var text: String // Pure English text displayed on the book page
    var audioStart: Double?
    var audioEnd: Double?
    var visualCue: String
    var lilyGuide: String
    var autoGuide: Bool
    var cloudHint: String
    // Unit coordinates within the rendered image, measured from its top left.
    var illustrationLeft: Double? = nil
    var illustrationTop: Double? = nil
    var illustrationRight: Double? = nil
    var illustrationBottom: Double? = nil
}

struct QuizChoiceData: Codable {
    var label: String
    var hintZh: String
    var image: String?
}

struct QuizQuestionData: Codable {
    var id: String
    var promptZh: String
    var promptEn: String
    var choices: [QuizChoiceData]
    var correctIndex: Int
    var relatedPageIndex: Int?
    var skill: String
    var praiseZh: String
    var retryHintZh: String
    var answerNote: String? = nil
}

struct BookManifest: Codable {
    var id: String
    var series: String
    var level: String
    var order: Int
    var title: String
    var titleZh: String
    var textType: String
    var focusQuestion: String
    var bookSummary: String
    var highFrequencyWords: [String]
    var vocabulary: [VocabEntry]
    var audioFile: String?
    var audioAligned: Bool
    var coverImage: String
    var openingGuide: String
    var closingGuide: String
    var phonicsTip: String
    var pages: [BookPageData]
    var quiz: [QuizQuestionData]
}

struct CatalogEntry: Codable {
    var id: String
    var series: String
    var level: String
    var order: Int
    var title: String
    var titleZh: String
    var coverImage: String
    var pageCount: Int
    var hasAudio: Bool
    var quizCount: Int
}

struct CatalogManifest: Codable {
    var version: Int
    var series: String
    var level: String
    var generatedAt: String
    var books: [CatalogEntry]
}

// MARK: - Complete Chinese titles for RAZ Level A (01–99)
let titleZhMap: [Int: String] = [
    1: "蔬菜", 2: "我去了好多地方", 3: "小鸟回家", 4: "水果", 5: "我的房间",
    6: "他跑呀跑", 7: "动物宝宝", 8: "进进出出", 9: "我的头发", 10: "我能行",
    11: "去旅行", 12: "我的脸", 13: "我的身体", 14: "穿衣服", 15: "玛丽亚去上学",
    16: "卡洛斯数小猫", 17: "我们会发出声音", 18: "热和冷", 19: "我的小狗", 20: "我喜欢什么",
    21: "春天的天气", 22: "上和下", 23: "妈妈和我", 24: "池塘里的小动物", 25: "反义词",
    26: "各种各样的表情", 27: "我来存零花钱", 28: "卡洛斯去上学", 29: "玛丽亚数南瓜", 30: "谁住在这里",
    31: "水果的颜色", 32: "大森林", 33: "仓鼠的家", 34: "这是我的小熊", 35: "我看见的颜色",
    36: "这些鞋子", 37: "大猫咪", 38: "睡前数一数", 39: "我爱花朵", 40: "你会跳舞",
    41: "水里真好玩", 42: "你好，蝴蝶", 43: "小鱼看见了什么", 44: "闻起来怎么样", 45: "我爱海盗",
    46: "我们来烘焙", 47: "大商场", 48: "哦，小浣熊", 49: "我会滑冰", 50: "冰淇淋圣代时间",
    51: "我的复活节彩蛋", 52: "去放风筝", 53: "小小运动员", 54: "干净与不干净", 55: "我听到了什么",
    56: "什么让我开心", 57: "我的小弟弟", 58: "我的肌肉", 59: "我的万圣节", 60: "安全与不安全",
    61: "友好与不友好", 62: "谁拿着它", 63: "蛇的颜色", 64: "热闹的游行", 65: "我的房子",
    66: "汽车的部件", 67: "大自然里的形状", 68: "我画一只小兔子", 69: "小鸟的颜色", 70: "暴风雨来啦",
    71: "小兔子们", 72: "我来摆餐桌", 73: "笑一笑", 74: "爷爷奶奶真棒", 75: "春天和秋天",
    76: "尝起来什么味道", 77: "搭积木", 78: "这只小昆虫", 79: "它们藏在哪里", 80: "摸起来什么感觉",
    81: "送给妈妈", 82: "爸爸和我", 83: "我做梦了", 84: "去哪里玩", 85: "万圣节小屋",
    86: "感恩节的香味", 87: "圣诞小饼干", 88: "写一写", 89: "听起来怎么样", 90: "鸡蛋时间",
    91: "看起来怎么样", 92: "我们的公寓楼", 93: "各种各样的纽扣", 94: "万圣节南瓜", 95: "逗我笑",
    96: "动起来", 97: "做一份沙拉", 98: "吓人与不吓人", 99: "这只小蜥蜴"
]

// Common Level A vocabulary Chinese hints (for local Scheme A companion & word cards)
let commonWordZh: [String: String] = [
    "potato": "土豆", "broccoli": "西兰花", "lettuce": "生菜", "corn": "玉米",
    "chile pepper": "辣椒", "cabbage": "卷心菜", "carrots": "胡萝卜", "carrot": "胡萝卜", "vegetables": "蔬菜",
    "park": "公园", "store": "商店", "movies": "电影院", "zoo": "动物园", "library": "图书馆", "room": "房间", "ice cream shop": "冰淇淋店", "sleep": "睡觉",
    "bird": "小鸟", "tree": "大树", "farm": "农场", "city": "城市", "street": "街道", "streets": "街道", "tables": "桌子", "cars": "汽车", "mountains": "高山", "home": "家",
    "fruit": "水果", "cherry": "樱桃", "pear": "梨", "banana": "香蕉", "tomato": "番茄", "apple": "苹果", "orange": "橙子", "lemon": "柠檬",
    "bed": "床", "desk": "书桌", "fish": "小鱼", "books": "书本", "toys": "玩具", "shoes": "鞋子", "clothes": "衣服",
    "boat": "小船", "plane": "飞机", "pool": "泳池", "school": "学校", "train": "火车", "bike": "自行车", "bus": "公交车", "car": "汽车", "horse": "马", "skateboard": "滑板",
    "calf": "小牛", "chick": "小鸡", "cub": "小熊/幼兽", "foal": "小马", "kid": "小山羊", "kitten": "小猫", "lamb": "小羊", "puppy": "小狗",
    "cats": "猫咪", "cows": "奶牛", "dogs": "小狗", "pigs": "小猪", "mud": "泥巴", "in": "里面", "out": "外面",
    "hair": "头发", "black": "黑色", "blond": "金色", "curly": "卷卷的", "straight": "直直的", "long": "长长的", "short": "短短的",
    "climb": "爬", "crawl": "爬行", "hop": "单脚跳", "jump": "跳", "play": "玩", "ride": "骑", "run": "跑", "swing": "荡秋千",
    "eye": "眼睛", "nose": "鼻子", "mouth": "嘴巴", "cheek": "脸颊", "chin": "下巴", "eyebrow": "眉毛", "face": "脸",
    "arm": "手臂", "belly": "肚子", "body": "身体", "chest": "胸口", "foot": "脚", "hand": "手", "head": "头", "leg": "腿",
    "red": "红色", "yellow": "黄色", "blue": "蓝色", "green": "绿色", "purple": "紫色", "pink": "粉色", "brown": "棕色", "white": "白色", "gray": "灰色",
    "sun": "太阳", "rain": "雨", "wind": "风", "clouds": "云朵", "flowers": "花朵", "spring": "春天", "fall": "秋天",
    "happy": "开心", "sad": "难过", "mad": "生气", "scared": "害怕", "sleepy": "困了", "shy": "害羞",
    "big": "大的", "small": "小的", "fast": "快的", "slow": "慢的", "up": "上面", "down": "下面", "open": "打开", "closed": "关上", "hot": "热的", "cold": "冷的"
]

// MARK: - Helpers
func cleanRegex(_ text: String, _ pattern: String, with replacement: String = "") -> String {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return text }
    let range = NSRange(text.startIndex..<text.endIndex, in: text)
    return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: replacement)
}

func extractCroppedText(from page: PDFPage) -> String {
    let crop = page.bounds(for: .cropBox)
    // Shrink slightly inside cropBox so adjacent bleed from 4-up spreads is excluded.
    let inset = crop.insetBy(dx: 4, dy: 4)
    if let sel = page.selection(for: inset), let s = sel.string, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return s
    }
    return page.selection(for: crop)?.string ?? page.string ?? ""
}

// Use physical lines instead of the flat PDF string. On some editions
// the page number or running title is glued to the last sentence, and
// labels printed inside a photo may come before or after the caption.
func captionText(_ page: PDFPage, id: String) -> String {
    let crop = page.bounds(for: .cropBox).insetBy(dx: 4, dy: 4)
    guard let selection = page.selection(for: crop) else { return extractCroppedText(from: page) }
    let lines = selection.selectionsByLine().compactMap { line -> String? in
        guard let text = line.string, text.contains(where: \.isLetter) else { return nil }
        if text.lowercased().contains("• level") { return nil }
        // In these books the photo labels are 12–14 pt, story text is larger.
        if line.bounds(for: page).height < 16 { return nil }
        // B03 prints large animal sounds above the actual sentence.
        if id == "raz-b-03" && !text.contains(".") { return nil }
        if id == "raz-d-37" && line.bounds(for: page).height < 24 { return nil }
        return text
    }
    // PDFKit sometimes emits the same glyph several times for styled runs.
    var text = lines.joined(separator: " ")
    text = cleanRegex(text, "[\\x{0007}\\x{00AD}]", with: " ")
    text = cleanRegex(text, "“\\s+", with: "“")
    if id == "raz-b-05" { text = cleanRegex(text, "(?<=my)(?:\\s+y)+\\s+", with: " ") }
    if id == "raz-c-20" { text = cleanRegex(text, "^“(?=Out )") }
    if id == "raz-d-19" { text = cleanRegex(text, "“(?=Polly flew)") }
    return text
}

func cleanStoryText(_ raw: String, bookTitle: String, level: String) -> String {
    var lines = raw
        .replacingOccurrences(of: "\r", with: "\n")
        .components(separatedBy: "\n")
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
    let escapedTitle = NSRegularExpression.escapedPattern(for: bookTitle)
    lines = lines.compactMap { line in
        var s = line
        // Remove running footer attached on same line: "Title • Level A ..."
        s = cleanRegex(s, "\(escapedTitle)\\s*[•·\\-–]\\s*Level\\s*\(level).*$")
        s = cleanRegex(s, "[^.!?]*[•·]\\s*Level\\s*\(level)(?:\\s+Benchmark(?:\\s+Book)?)?\\s*\\d*$")
        s = cleanRegex(s, "www\\.readinga-z\\.com")
        s = cleanRegex(s, "^\\d{1,2}$")
        s = cleanRegex(s, "\\s+\\d{1,2}$")
        s = cleanRegex(s, "^\\d{1,2}\\s+")
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if s.lowercased().contains("level " + level.lowercased()) && s.count < 40 { return nil }
        if s.lowercased().contains("learning a-z") || s.lowercased().contains("all rights reserved") { return nil }
        return s
    }
    var joined = lines.joined(separator: " ")
    joined = cleanRegex(joined, "\\s{2,}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    return joined
}

func isMetadataOrBlankPage(_ raw: String, cleaned: String) -> Bool {
    let lower = raw.lowercased()
    if lower.contains("photo credits") || lower.contains("all rights reserved") || lower.contains("word count:") || lower.contains("correlation") || lower.contains("fountas & pinnell") || lower.contains("connections") {
        return true
    }
    let letters = cleaned.filter { $0.isLetter }
    return letters.count < 2
}

func ocrImageText(at url: URL) -> String {
    guard let nsImg = NSImage(contentsOf: url),
          let cgImg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return "" }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["en-US"]
    request.usesLanguageCorrection = true
    request.regionOfInterest = CGRect(x: 0, y: 0.04, width: 1.0, height: 0.24)
    let handler = VNImageRequestHandler(cgImage: cgImg, options: [:])
    try? handler.perform([request])
    let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    return lines.joined(separator: "\n")
}

// PBK-015. Some landscape sheets carry an extra quarter turn. PDFKit applies
// it while drawing, although cropBox describes the unrotated landscape sheet.
func readingRotation(_ page: PDFPage) -> Int {
    let crop = page.bounds(for: .cropBox)
    let angle = (page.rotation + 360) % 360
    return crop.width > crop.height && angle % 180 != 0 ? (angle + 90) % 360 : angle
}

// Keep only the illustration for listening and spelling. Higher levels can
// have several lines of print. Transform text bounds to the rendered orientation.
func illustrationRect(_ page: PDFPage, id: String, index: Int) -> CGRect {
    // Some pictures themselves have labels: Valentine cards, coins, and a
    // contact sheet of sharks. Keep the subject and omit the printed answer.
    if id == "raz-b-01" { return CGRect(x: 0, y: 0.03, width: 1, height: 0.57) }
    if id == "raz-d-37", index <= 6 { return CGRect(x: 0.12, y: 0.11, width: 0.76, height: 0.16) }
    if id == "raz-c-43", index == 8 { return CGRect(x: 0.04, y: 0.18, width: 0.8, height: 0.30) }

    let box = page.bounds(for: .cropBox)
    let angle = readingRotation(page)
    let lines = page.selection(for: box.insetBy(dx: 4, dy: 4))?.selectionsByLine() ?? []
    var printArea = CGRect.null
    for line in lines {
        guard let text = line.string, text.contains(where: \.isLetter), !text.lowercased().contains("• level") else { continue }
        let bounds = line.bounds(for: page)
        guard bounds.height >= 16, id != "raz-b-03" || text.contains(".") else { continue }
        let x = (bounds.minX - box.minX) / box.width, y = (box.maxY - bounds.maxY) / box.height
        let w = bounds.width / box.width, h = bounds.height / box.height
        let rect: CGRect
        switch angle {
        case 90: rect = CGRect(x: 1-y-h, y: x, width: h, height: w)
        case 180: rect = CGRect(x: 1-x-w, y: 1-y-h, width: w, height: h)
        case 270: rect = CGRect(x: y, y: 1-x-w, width: h, height: w)
        default: rect = CGRect(x: x, y: y, width: w, height: h)
        }
        printArea = printArea.union(rect)
    }
    guard !printArea.isNull else { return CGRect(x: 0, y: 0, width: 1, height: 0.65) }
    let text = printArea.insetBy(dx: -0.01, dy: -0.01)
    // Some spreads put the text beside or above the picture.
    let areas = [
        CGRect(x: 0, y: 0, width: 1, height: min(0.81, max(0, text.minY))),
        CGRect(x: 0, y: text.maxY, width: 1, height: max(0, 0.89 - text.maxY)),
        CGRect(x: 0, y: 0, width: max(0, text.minX), height: 0.89),
        CGRect(x: text.maxX, y: 0, width: max(0, 1 - text.maxX), height: 0.89)
    ]
    return areas.max { $0.width * $0.height < $1.width * $1.height }!
}

@discardableResult
func renderPDFPage(_ page: PDFPage, to url: URL, scale: CGFloat = 2.0) throws -> Int {
    let crop = page.bounds(for: .cropBox)
    let originalRotation = page.rotation
    let angle = readingRotation(page)
    if angle != originalRotation { page.rotation = angle }
    defer { if angle != originalRotation { page.rotation = originalRotation } }
    let width = max(200, Int((crop.width * scale).rounded()))
    let height = max(200, Int((crop.height * scale).rounded()))
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: width,
        pixelsHigh: height,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        throw NSError(domain: "ImportRAZ", code: 1, userInfo: [NSLocalizedDescriptionKey: "Cannot allocate bitmap"])
    }
    NSGraphicsContext.saveGraphicsState()
    if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
        NSGraphicsContext.current = ctx
        let cg = ctx.cgContext
        cg.setFillColor(NSColor.white.cgColor)
        cg.fill(CGRect(x: 0, y: 0, width: width, height: height))
        cg.scaleBy(x: CGFloat(width) / crop.width, y: CGFloat(height) / crop.height)
        // PDFPage.draw(with: .cropBox, to:) already translates by (-crop.origin.x, -crop.origin.y).
        // Do NOT subtract crop.origin again or odd-page spreads shift off-canvas into blank white!
        page.draw(with: .cropBox, to: cg)
    }
    NSGraphicsContext.restoreGraphicsState()
    var nonWhiteSamples = 0
    for y in stride(from: 0, to: height, by: 12) {
        for x in stride(from: 0, to: width, by: 12) {
            if let c = rep.colorAt(x: x, y: y), c.redComponent < 0.96 || c.greenComponent < 0.96 || c.blueComponent < 0.96 {
                nonWhiteSamples += 1
            }
        }
    }
    guard let jpg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85]) else {
        throw NSError(domain: "ImportRAZ", code: 2, userInfo: [NSLocalizedDescriptionKey: "Cannot encode JPEG"])
    }
    try jpg.write(to: url, options: .atomic)
    return nonWhiteSamples
}

// MARK: - Audio Silence Segmentation
func sha256(_ bytes: Data) -> String {
    SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
}

// Some recordings include author credits, pauses inside a page or spoken
// appendices. Timing overrides are valid only for the matching local edition.
struct PageTimings: Decodable {
    let sourceDigest: String
    let pagesDigest: String
    let clips: [[Double]]

    func verified(audio: URL, pages: [String]) -> [(Double, Double)?]? {
        guard clips.count == pages.count,
              sha256(Data(pages.joined(separator: "\n").utf8)) == pagesDigest,
              let data = try? Data(contentsOf: audio), sha256(data) == sourceDigest,
              let duration = try? AVAudioPlayer(contentsOf: audio).duration else { return nil }
        var end = 0.0
        var result = [(Double, Double)?]()
        for span in clips {
            // An explicitly silent diagram is not the start of the next sentence.
            if span.isEmpty { result.append(nil); continue }
            guard span.count == 2, span[0] >= end, span[0] < span[1], span[1] <= duration else { return nil }
            result.append((span[0], span[1]))
            end = span[1]
        }
        return result
    }
}

let timingFile = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("raz-page-timings.json")
let reviewedTimings = try JSONDecoder().decode([String: PageTimings].self, from: Data(contentsOf: timingFile))

func detectAudioSegments(at url: URL, pages: [String], level: String, hasAppendix: Bool) -> ([(Double, Double)], Bool) {
    let expectedCount = pages.count
    guard let file = try? AVAudioFile(forReading: url) else { return ([], false) }
    let format = file.processingFormat
    guard let frameCount = AVAudioFrameCount(exactly: file.length),
          frameCount > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else { return ([], false) }
    do { try file.read(into: buffer) } catch { return ([], false) }
    guard let samples = buffer.floatChannelData?[0] else { return ([], false) }
    let sr = format.sampleRate
    let totalDuration = Double(buffer.frameLength) / sr
    let win = max(1, Int(sr * 0.05)) // 50ms windows
    var rms: [Float] = []
    rms.reserveCapacity(Int(frameCount) / win + 1)
    var i = 0
    while i + win <= Int(buffer.frameLength) {
        var sum: Float = 0
        for j in 0..<win {
            let s = samples[i + j]
            sum += s * s
        }
        rms.append(sqrt(sum / Float(win)))
        i += win
    }

    func segment(rmsThreshold: Float, mergeGap: Double, minDur: Double) -> [(Double, Double)] {
        var raw: [(Double, Double)] = []
        var active = false
        var start = 0.0
        for (idx, v) in rms.enumerated() {
            let t = Double(idx) * 0.05
            if v > rmsThreshold && !active { active = true; start = t }
            else if v <= rmsThreshold && active { active = false; raw.append((start, t)) }
        }
        if active { raw.append((start, Double(rms.count) * 0.05)) }
        var merged: [(Double, Double)] = []
        for s in raw {
            if let last = merged.last, s.0 - last.1 < mergeGap {
                merged[merged.count - 1].1 = s.1
            } else {
                merged.append(s)
            }
        }
        return merged.filter { $0.1 - $0.0 >= minDur }
    }

    // Try standard RAZ thresholds first, then adaptive fallbacks to match expectedCount.
    let candidates: [(Float, Double, Double)] = [
        (0.010, 0.75, 0.35),
        (0.010, 0.65, 0.35),
        (0.010, 0.95, 0.35),
        (0.008, 0.75, 0.30),
        (0.015, 0.75, 0.35),
        (0.010, 0.55, 0.30),
        (0.010, 1.15, 0.35),
        (0.006, 0.60, 0.25),
        (0.018, 0.65, 0.30),
        (0.010, 0.45, 0.25)
    ]
    // Longer pages often contain several spoken sentences. Keep them
    // together when their pauses are shorter than the gaps between pages.
    let longerPauses: [(Float, Double, Double)] = [
        (0.010, 1.85, 0.35), (0.010, 1.60, 0.35), (0.010, 2.05, 0.35),
        (0.010, 1.35, 0.35), (0.008, 1.85, 0.35), (0.015, 1.85, 0.35)
    ]
    let wordCounts = pages.map { $0.split(whereSeparator: \.isWhitespace).count }
    var best: [(Double, Double)] = []
    for (thr, gap, minDur) in (level == "A" ? candidates : longerPauses + candidates) {
        var segs = segment(rmsThreshold: thr, mergeGap: gap, minDur: minDur)
        if hasAppendix {
            // These editions have one long extra track beyond the last story page.
            // Remove it only when both printed back-matter sections are present
            // and all page breaks are distinct, regularly spaced pauses.
            guard segs.count == expectedCount + 1, let end = segs.last,
                  end.1 - end.0 >= 20,
                  zip(segs.dropFirst(), segs).allSatisfy({ (1.8...3.1).contains($0.0.0 - $0.1.1) }) else { continue }
            segs.removeLast()
        }
        if segs.count == expectedCount {
            let padded = segs.map { (max(0, $0.0 - 0.08), min(totalDuration, $0.1 + 0.14)) }
            if level != "A" {
                // The right number of segments alone can hide a split word
                // and a merged page. Reject implausibly short/long fragments.
                let valid = zip(padded.dropFirst(), wordCounts.dropFirst()).allSatisfy { span, count in
                    let duration = span.1 - span.0
                    return duration >= max(0.6, Double(count) * 0.22) && duration <= Double(count) * 2.6 + 2
                }
                if !valid { continue }
            }
            return (padded, true)
        }
        if best.isEmpty || abs(segs.count - expectedCount) < abs(best.count - expectedCount) {
            best = segs
        }
    }
    // If count is expectedCount + 1 (e.g. author credit read separately after title), merge segments 0 & 1!
    if level == "A" && best.count == expectedCount + 1 {
        var fixed = best
        fixed[0] = (fixed[0].0, fixed[1].1)
        fixed.remove(at: 1)
        let padded = fixed.map { (max(0, $0.0 - 0.08), min(totalDuration, $0.1 + 0.14)) }
        return (padded, true)
    }
    return (best.map { (max(0, $0.0 - 0.08), min(totalDuration, $0.1 + 0.14)) }, false)
}

// MARK: - Word list PDF parser
func parseWordListPDF(_ url: URL, level: String, books: [Int: URL]) -> [Int: [String]] {
    guard let doc = PDFDocument(url: url) else { return [:] }
    var full = ""
    for i in 0..<doc.pageCount {
        guard let page = doc.page(at: i)?.string else { continue }
        // Skip the reading log by its header. Its length varies by level.
        if page.contains("阅读记录") && !page.contains("单词表") { continue }
        if level != "A", let p = doc.page(at: i), let selection = p.selection(for: p.bounds(for: .cropBox)) {
            // Respect the table's column boundary. A lowercase word in the title
            // (e.g. "and") must not become the first word in the vocabulary list.
            let left = p.bounds(for: .cropBox).minX
            let lines = selection.selectionsByLine().compactMap { line -> String? in
                guard let raw = line.string else { return nil }
                if line.bounds(for: p).minX > left + 100 { return raw }
                // Use the title if two numbers are interchanged in the word
                // list (e.g. C99 and C100). Omit a wrapped title's second line.
                let parts = raw.split(separator: "_", maxSplits: 1)
                guard parts.count == 2, let number = Int(parts[0]) else { return nil }
                let name = titleKey(String(parts[1]))
                let order = books.first { titleKey(cleanBookTitle(from: $0.value)) == name }?.key ?? number
                return "\(order)_"
            }
            full += "\n" + lines.joined(separator: "\n")
        } else {
            full += "\n" + page
        }
    }
    var result: [Int: [String]] = [:]
    let lines = full.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    var currentOrder: Int?
    var buf = ""
    func flush() {
        guard let ord = currentOrder else { return }
        let words = buf.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && !$0.contains("单词表") && !$0.contains("书名") }
        if !words.isEmpty { result[ord] = words }
    }
    // Detect the next row independently of punctuation in the book title.
    let rx = try! NSRegularExpression(pattern: #"^(\d{1,3})_"#)
    let titleMatch = try! NSRegularExpression(pattern: #"^(\d{1,3}_[A-Za-z0-9 ,!?']+?)\s+([a-z][a-zA-Z(),' -]+(?:,\s*[a-zA-Z(),' -]+)+)$"#)
    for line in lines {
        if line.hasPrefix("Level " + level) || line == "书名 词汇" || line == "书名" || line == "词汇" { continue }
        let ns = line as NSString
        if let m = rx.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
            flush()
            currentOrder = Int(ns.substring(with: m.range(at: 1)))
            // Separate title words from vocab words when they share a line.
            if level == "A", let tm = titleMatch.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
                buf = ns.substring(with: tm.range(at: 2))
            } else {
                buf = ""
            }
        } else if currentOrder != nil {
            buf += (buf.isEmpty ? "" : " ") + line
        }
    }
    flush()
    return result
}

// MARK: - Lesson Plan parser
struct ParsedLessonPlan {
    var textType = "Fiction / Nonfiction"
    var focusQuestion = ""
    var bookSummary = ""
    var highFrequencyWords: [String] = []
    var phonicsTip = ""
    var duringQuestions: [String] = []
}

func parseLessonPlan(_ url: URL) -> ParsedLessonPlan {
    var lp = ParsedLessonPlan()
    guard let doc = PDFDocument(url: url) else { return lp }
    let full = (0..<doc.pageCount).compactMap { doc.page(at: $0)?.string }.joined(separator: "\n")

    if let m = try? NSRegularExpression(pattern: "Focus Question:\\s*\\n?([^\\n]+)", options: [.caseInsensitive]).firstMatch(in: full, range: NSRange(full.startIndex..<full.endIndex, in: full)),
       let r = Range(m.range(at: 1), in: full) {
        lp.focusQuestion = String(full[r]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    if let m = try? NSRegularExpression(pattern: "Text Type:\\s*([^\\n]+)", options: [.caseInsensitive]).firstMatch(in: full, range: NSRange(full.startIndex..<full.endIndex, in: full)),
       let r = Range(m.range(at: 1), in: full) {
        let raw = String(full[r]).components(separatedBy: "Page Count").first ?? String(full[r])
        lp.textType = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    if let m = try? NSRegularExpression(pattern: "Book Summary\\s*\\n(?:Text Type:[^\\n]+\\n)?([\\s\\S]{20,450}?)(?:\\nGuiding the Reading|\\nAbout the Lesson|\\nLesson Essentials)", options: []).firstMatch(in: full, range: NSRange(full.startIndex..<full.endIndex, in: full)),
       let r = Range(m.range(at: 1), in: full) {
        lp.bookSummary = cleanRegex(String(full[r]), "\\s+", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    if let m = try? NSRegularExpression(pattern: "High-frequency words:\\s*([^\\n]+)", options: [.caseInsensitive]).firstMatch(in: full, range: NSRange(full.startIndex..<full.endIndex, in: full)),
       let r = Range(m.range(at: 1), in: full) {
        lp.highFrequencyWords = String(full[r]).components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
    if let m = try? NSRegularExpression(pattern: "Initial consonant\\s+(/[a-z]+/|\\w+)", options: [.caseInsensitive]).firstMatch(in: full, range: NSRange(full.startIndex..<full.endIndex, in: full)),
       let r = Range(m.range(at: 1), in: full) {
        lp.phonicsTip = "注意听书里单词开头的 \(full[r]) 发音哦！"
    }
    // Extract Text-Dependent Questions if present
    if let m = try? NSRegularExpression(pattern: "Text-Dependent Questions[\\s\\S]{0,1200}?(?=\\nText Features|\\nSkill Review|\\nAfter Reading)", options: []).firstMatch(in: full, range: NSRange(full.startIndex..<full.endIndex, in: full)),
       let r = Range(m.range(at: 0), in: full) {
        let block = String(full[r])
        let qs = block.components(separatedBy: "•").dropFirst().map {
            cleanRegex($0, "\\s+", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { $0.count > 10 && $0.count < 160 }
        lp.duringQuestions = Array(qs.prefix(5))
    }
    return lp
}

// MARK: - Geometric Quiz Parser (handles both 1-col and 2-col Quick Check PDFs)
// The C/D quick checks have three choices and two independent columns.
// Keep the source questions as reference only. Do not guess an answer for
// the ungraded "Extended Response", or fabricate an image from a substring.
func parseThreeChoiceQuiz(questions: PDFPage, answers: PDFPage, pages: [BookPageData], source url: URL) -> [QuizQuestionData] {
    func rows(_ page: PDFPage) -> [String] {
        let box = page.bounds(for: .cropBox)
        let lines = page.selection(for: box)?.selectionsByLine() ?? []
        var columns = [[(Int, CGFloat, String)]](repeating: [], count: 2)
        for line in lines {
            let bounds = line.bounds(for: page)
            let y = (bounds.midY - box.minY) / box.height
            guard (0.13...0.855).contains(y), let raw = line.string else { continue }
            let text = raw.replacingOccurrences(of: "\u{7}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            let column = bounds.minX < box.midX ? 0 : 1
            columns[column].append((Int((bounds.midY / 6).rounded()), bounds.minX, text))
        }
        return columns.flatMap { column in
            let groups = Dictionary(grouping: column, by: \.0)
            // Adjacent lines within a prompt or option are 18 pt apart.
            // Choices start on a separate baseline 24 pt below the previous
            // item. Merge wraps first, so an article "a" cannot become a choice.
            var paragraphs: [String] = []
            var previous: Int?
            for y in groups.keys.sorted(by: >) {
                let fragments = groups[y, default: []].sorted { $0.1 < $1.1 }
                let merged = fragments.map(\.2).joined(separator: " ")
                let text = cleanRegex(merged, "^([1-6])[.\\s]+", with: "$1. ")
                    .split(whereSeparator: \.isWhitespace).joined(separator: " ")
                if let previous, previous - y <= 3 {
                    paragraphs[paragraphs.count - 1] += " " + text
                } else {
                    paragraphs.append(text)
                }
                previous = y
            }
            return paragraphs
        }
    }
    func groups(_ page: PDFPage) -> [Int: [String]] {
        var current = 0
        var result = [Int: [String]]()
        for line in rows(page) {
            var text = line
            if text.count >= 2, let n = text.first?.wholeNumberValue, text.dropFirst().first == "." {
                current = n
                text = String(text.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            }
            if !text.isEmpty && (1...5).contains(current) { result[current, default: []].append(text) }
        }
        return result
    }
    func marker(_ line: String) -> Int? {
        guard line.count == 1 || line.dropFirst().first?.isWhitespace == true else { return nil }
        return ["A", "B", "C"].firstIndex(of: line.prefix(1).uppercased())
    }
    let key = groups(answers)
    let prompts = groups(questions)
    return (1...5).compactMap { n -> QuizQuestionData? in
        guard let source = prompts[n], let answerRows = key[n],
              let answer = answerRows.last(where: { marker($0) != nil }), let index = marker(answer) else { return nil }
        var chunks = [""]
        var repeated: Int?
        for (i, line) in source.enumerated() {
            var text = line
            // A few originals repeat the first or second bubble on option 3.
            // Retain the printed order only if the answer is unambiguous.
            if i == source.count - 1, chunks.count == 3, let label = marker(line), label < 2 {
                repeated = label
            }
            if !chunks[0].isEmpty && (marker(line) == chunks.count - 1 || repeated != nil) {
                chunks.append("")
                text = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
            }
            if !text.isEmpty {
                let i = chunks.count - 1
                if !chunks[i].isEmpty { chunks[i] += " " }
                chunks[i] += text
            }
        }
        guard chunks.count == 4, chunks.allSatisfy({ !$0.isEmpty }) else { return nil }
        var answerNote: String?
        if let repeated {
            if index == 2 { return nil }
            if index == repeated {
                // An ambiguous key needs exact support from a story page.
                let words = pages.filter { $0.role == "story" }.map { $0.text.lowercased() }.joined(separator: " ")
                let tokens = " " + words.split { !$0.isLetter }.joined(separator: " ") + " "
                let label = chunks[index+1].lowercased(), duplicate = chunks[3].lowercased()
                if !tokens.contains(" \(label) ") || tokens.contains(" \(duplicate) ") {
                    // In this printing only, D04's inference question repeats A.
                    // Keep the reviewed correction separate from the publisher's key.
                    guard n == 4, index == 0, label.hasSuffix("heads safe"), duplicate.hasSuffix("them warm"),
                          let data = try? Data(contentsOf: url),
                          sha256(data) == "cac0f1e15065f564ce7365cc8bf60ba54bb797635783277991caad0ba9e46510" else {
                        fputs("WARN: Omitted quiz question \(n), ambiguous repeated answer label.\n", stderr)
                        return nil
                    }
                    answerNote = "本机校订。原题第一和第三项都标 A，答案页写 A。根据题意，头盔用来保护头部，选第一项。"
                }
            }
        }
        let choices = chunks.dropFirst().map { QuizChoiceData(label: $0, hintZh: "", image: nil) }
        var skill = String(answer.dropFirst()).trimmingCharacters(in: .whitespaces)
        if skill.hasPrefix(chunks[index + 1]) { skill.removeFirst(chunks[index + 1].count) }
        return QuizQuestionData(id: "q\(n)", promptZh: "", promptEn: chunks[0].replacingOccurrences(of: " .", with: " ____."), choices: choices,
                                correctIndex: index, relatedPageIndex: nil, skill: skill.trimmingCharacters(in: .whitespaces),
                                praiseZh: "答对了！", retryHintZh: "回到书里看看吧。", answerNote: answerNote)
    }
}

// In six editions the final choices are pictures instead of text. These
// rectangles are in the original 612×792 pt quiz page, from the top left.
// Crop each choice from its own PDF rather than guessing a story-page match.
func quizPictures(_ page: PDFPage, directory: URL) -> [QuizChoiceData]? {
    let frames: [String: CGRect] = [
        "raz-a-08": CGRect(x: 106, y: 606, width: 104, height: 80),
        "raz-a-11": CGRect(x: 106, y: 569, width: 137, height: 82),
        "raz-a-15": CGRect(x: 106, y: 590, width: 148, height: 82),
        "raz-a-29": CGRect(x: 106, y: 614, width: 54, height: 66),
        "raz-b-03": CGRect(x: 106, y: 568, width: 70, height: 88),
        "raz-b-26": CGRect(x: 107, y: 550, width: 78, height: 87)
    ]
    guard let first = frames[directory.lastPathComponent] else { return nil }
    let preview = page.thumbnail(of: NSSize(width: 1224, height: 1584), for: .cropBox)
    guard let bitmap = preview.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
    let scale = CGAffineTransform(scaleX: CGFloat(bitmap.width)/612, y: CGFloat(bitmap.height)/792)
    var choices = [QuizChoiceData]()
    for (offset, label) in ["A", "B"].enumerated() {
        let rect = first.offsetBy(dx: CGFloat(offset) * 240, dy: 0).applying(scale)
        let name = "quiz-5-\(label.lowercased()).jpg"
        guard let crop = bitmap.cropping(to: rect),
              let data = NSBitmapImageRep(cgImage: crop).representation(using: .jpeg, properties: [.compressionFactor: 0.90]),
              (try? data.write(to: directory.appendingPathComponent(name), options: .atomic)) != nil else { return nil }
        choices.append(QuizChoiceData(label: "图 \(label)", hintZh: "", image: name))
    }
    return choices
}

func parseQuizPDF(_ url: URL, pages: [BookPageData], level: String, bookDirectory: URL? = nil) -> [QuizQuestionData] {
    guard let doc = PDFDocument(url: url), doc.pageCount >= 2,
          let qPage = doc.page(at: 0), let aPage = doc.page(at: doc.pageCount - 1) else { return [] }

    if level == "C" || level == "D" { return parseThreeChoiceQuiz(questions: qPage, answers: aPage, pages: pages, source: url) }

    // A/B have two choices on the same baseline. PDFKit can concatenate
    // "a large" and "b small" as "a largeb small". Read the two physical
    // columns separately, never split inside an answer based on spelling.
    struct Line {
        let x: CGFloat
        let maxX: CGFloat
        let y: CGFloat
        let text: String
    }
    func clean(_ value: String) -> String {
        value.replacingOccurrences(of: "\u{7}", with: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    func blocks(_ page: PDFPage) -> [Int: [Line]] {
        let box = page.bounds(for: .cropBox)
        let all = page.selection(for: box)?.selectionsByLine() ?? []
        let lines = all.compactMap { part -> Line? in
            let bounds = part.bounds(for: page), relative = (bounds.midY - box.minY) / box.height
            guard (0.13...0.85).contains(relative), let raw = part.string else { return nil }
            return Line(x: bounds.minX, maxX: bounds.maxX, y: bounds.midY, text: clean(raw))
        }.sorted { left, right in
            let a = Int((left.y / 6).rounded()), b = Int((right.y / 6).rounded())
            return a == b ? left.x < right.x : a > b
        }
        var result = [Int: [Line]]()
        var n = 0
        for line in lines {
            if line.x < box.minX + box.width * 0.115, let number = line.text.first?.wholeNumberValue,
               (1...5).contains(number) {
                n = number
                result[n] = [Line(x: line.x, maxX: line.maxX, y: line.y, text: clean(String(line.text.dropFirst())))]
            } else if n > 0 {
                result[n, default: []].append(line)
            }
        }
        return result
    }
    func option(_ text: String, letter: String) -> Bool {
        text.prefix(1).lowercased() == letter && (text.count == 1 || text.dropFirst().first == " ")
    }
    let body = blocks(qPage), key = blocks(aPage)
    let box = qPage.bounds(for: .cropBox)
    let split = box.midX + 10
    let skills = ["Main Idea and Details", "Classify Information", "Sequence Events", "Compare and Contrast",
                  "Make Inferences / Draw Conclusions", "Story Elements", "Author’s Purpose", "Vocabulary",
                  "Cause and Effect", "Reality and Fantasy", "Fact or Opinion", "Analyze Character"]
    return (1...5).compactMap { number -> QuizQuestionData? in
        guard let question = body[number], let answers = key[number],
              let pair = question.indices.first(where: { i in
                  // Continuations sit 21 pt below the prompt. The two
                  // answer columns begin together on a separate, lower row.
                  i > 0 && question[i].x < split && question[i-1].y - question[i].y > 25 &&
                      option(question[i].text, letter: "a")
              }),
              let answer = answers.dropFirst().last(where: { l in
                  l.x < box.minX + box.width * 0.16 && (option(l.text, letter: "a") || option(l.text, letter: "b"))
              }) else { return nil }
        var prompt = ""
        for i in 0..<pair {
            let line = question[i]
            if i > 0 && abs(question[i-1].y - line.y) < 5 && line.x - question[i-1].maxX > 25 {
                prompt += " ____"
            }
            prompt += " " + line.text
        }
        prompt = clean(prompt).replacingOccurrences(of: " .", with: " ____.")
        let choiceY = question[pair].y
        let bottom = question[pair...].map(\.y).min() ?? choiceY
        func column(_ start: CGFloat, _ end: CGFloat) -> String {
            let area = CGRect(x: start, y: bottom - 6, width: end-start, height: choiceY-bottom+12)
            let raw = qPage.selection(for: area)?.string ?? ""
            let text = clean(raw)
            if raw.contains("\u{7}") && (text.hasPrefix("A A ") || text.hasPrefix("B B ")) {
                return String(text.dropFirst(2))
            }
            return text
        }
        var first = column(box.minX, split)
        let second = column(split, box.maxX)
        guard !prompt.isEmpty, option(first, letter: "a") else { return nil }
        let correctIndex = option(answer.text, letter: "a") ? 0 : 1
        if number == 5, (first + second).lowercased().filter(\.isLetter) == "ab",
           let bookDirectory, let choices = quizPictures(qPage, directory: bookDirectory) {
            return QuizQuestionData(id: "q5", promptZh: "", promptEn: prompt, choices: choices,
                                    correctIndex: correctIndex, relatedPageIndex: nil, skill: "Vocabulary",
                                    praiseZh: "答对了！", retryHintZh: "看看这两幅图吧。")
        }
        first = clean(String(first.dropFirst()))
        var last = second
        if option(second, letter: "b") {
            last = clean(String(second.dropFirst()))
        } else if first.lowercased().hasSuffix("b") {
            first = clean(String(first.dropLast()))
        } else { return nil }
        guard !first.isEmpty && !last.isEmpty else { return nil }
        let labels = [first, last]
        let answerBlock = answers.map(\.text).joined(separator: " ")
        let skill = skills.first(where: { answerBlock.contains($0) }) ?? "Comprehension"
        let choices = labels.map { label -> QuizChoiceData in
            let phrase = " " + label.lowercased().split { !$0.isLetter }.joined(separator: " ") + " "
            let matching = pages.filter { page in
                let words = page.text.lowercased().split { !$0.isLetter }.joined(separator: " ")
                return page.role == "story" && phrase.count >= 5 && (" " + words + " ").contains(phrase)
            }
            return QuizChoiceData(label: label, hintZh: level == "A" ? translateShortChoice(label) : "",
                                  image: matching.count == 1 ? matching[0].image : nil)
        }
        let related = pages.first { $0.image == choices[correctIndex].image }?.index
        return QuizQuestionData(id: "q\(number)", promptZh: "小闯关第 \(number) 题：\(prompt)", promptEn: prompt,
                                choices: choices, correctIndex: correctIndex, relatedPageIndex: related, skill: skill,
                                praiseZh: "答对啦！你看得真仔细，棒极了！",
                                retryHintZh: "差一点点哦，我们再想想，也可以点下面翻回书里看一眼呀！")
    }
}

func translateShortChoice(_ label: String) -> String {
    let low = label.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    if let exact = commonWordZh[low] { return exact }
    for (k, v) in commonWordZh where low == "a \(k)" || low == "an \(k)" || low == "the \(k)" || low == "to the \(k)" {
        return v
    }
    return ""
}

// MARK: - Hand-crafted Scheme A Companion Scripts for Lessons 01–05
func applyCuratedEnhancements(order: Int, manifest: inout BookManifest) {
    switch order {
    case 1: // 01_Vegetables
        manifest.openingGuide = "今天我们一起看《Vegetables》，蔬菜！先听书名，试试跟着读一遍，或者翻开下一页吧！"
        manifest.closingGuide = "太棒啦！我们把《Vegetables》全部读完啦！进入读写拼闯关，试试读句子、拼单词和拼句子吧！"
        manifest.phonicsTip = "听听看，vegetable 开头有一个像小蜜蜂嗡嗡震动的 /v/ 音——vvv-vegetable！"
        let pageGuides: [Int: (cue: String, guide: String, auto: Bool, cloud: String)] = [
            0: ("一篮新鲜蔬菜：青椒、红番茄、胡萝卜、土豆、玉米、小红萝卜", "今天我们一起看《蔬菜》这本英文绘本！先跟着原声读一遍书名，再翻开下一页吧！", true, "封面热身：联系孩子日常吃蔬菜的经验，聊最喜欢或最常见的一种。"),
            1: ("一颗圆润带斑点的黄皮土豆", "圆圆的小土豆！轮到你啦，大声跟着读一遍吧！", true, "第3页土豆：鼓励准确跟读 This is a potato. 并认识 potato 拼写。"),
            2: ("一朵翠绿蓬松、像小树一样的西兰花", "绿油油的西兰花像棵绿色小树！轮到你大声跟着读一遍吧！", true, "第4页西兰花：引导孩子准确读出 broccoli，并可对比土豆和西兰花。"),
            3: ("一整棵脆绿皱叶的生菜", "脆脆的生菜叶！轮到你大声读出来吧！", true, "第5页生菜：练习跟读 This is lettuce.。"),
            4: ("一根颗粒饱满金黄色的甜玉米", "金黄色的甜玉米！试试跟着读一遍吧！", true, "第6页玉米：练习跟读 This is corn. 并记住短词 corn。"),
            5: ("一根细长发亮的绿色辣椒", "长长的青辣椒！轮到你大声读这一句啦！", true, "第7页辣椒：注意 a chile pepper 里的冠词 a。"),
            6: ("一颗紫甘蓝和切开的一半，里面一层层像花纹", "切开的紫甘蓝像小迷宫！轮到你跟着读一遍吧！", true, "第8页卷心菜：观察紫甘蓝并练习跟读 cabbage。"),
            7: ("一大把带着绿叶的橙色细长胡萝卜", "注意听哦，变成一大把胡萝卜啦！大声跟着读一遍吧！", true, "第9页胡萝卜：重点体会 This is 到 These are 的单复数变化并准确跟读。"),
            8: ("满桌色彩丰富的蔬菜大合照", "蔬菜大合照！大声读出最后一句吧！", true, "第10页总结：读准复数 These are vegetables.。")
        ]
        for idx in manifest.pages.indices {
            if let g = pageGuides[idx] {
                manifest.pages[idx].visualCue = g.cue
                manifest.pages[idx].lilyGuide = g.guide
                manifest.pages[idx].autoGuide = g.auto
                manifest.pages[idx].cloudHint = g.cloud
            }
        }
    case 2: // 02_I Go
        manifest.openingGuide = "今天我们一起看《I Go》！先跟着读一遍书名，再去看看小女孩去了哪些地方吧！"
        manifest.closingGuide = "读完《I Go》啦！进入读写拼闯关，练一练读句子、拼单词和拼句子吧！"
        let guides: [Int: String] = [
            0: "今天我们一起看《I Go》！先跟着读一遍书名，再翻开下一页吧！",
            1: "去公园玩啦！轮到你跟着读一遍：I go to the park.",
            2: "去商店买东西！大声跟着读一遍：I go to the store.",
            3: "去看电影咯！轮到你读这一句：I go to the movies.",
            4: "哇，动物园！跟着读一遍：I go to the zoo.",
            5: "好吃的冰淇淋店！大声读出来吧：I go to the ice cream shop.",
            6: "安静的图书馆！轮到你跟着读：I go to the library.",
            7: "回到自己的小房间啦！跟着读一遍：I go to my room.",
            8: "玩累了该睡啦！轻轻读出最后一句：I go to sleep."
        ]
        for (idx, g) in guides where idx < manifest.pages.count {
            manifest.pages[idx].lilyGuide = g; manifest.pages[idx].autoGuide = true
        }

    case 3: // 03_Bird Goes Home
        manifest.openingGuide = "今天我们一起看《Bird Goes Home》，小鸟回家！先跟着读一遍书名吧！"
        manifest.closingGuide = "小鸟平安回家啦！来挑战读写拼闯关吧！"
        let guides: [Int: String] = [
            0: "今天看《Bird Goes Home》，小鸟准备回家啦！跟着读一遍书名吧！",
            1: "飞过大树啦！轮到你跟着读：The bird goes over the tree.",
            2: "飞过红谷仓农场！跟着读一遍：The bird goes over the farm.",
            3: "飞过高楼城市啦！轮到你大声读：The bird goes over the city.",
            4: "飞过长长的街道！跟着读一遍：The bird goes over the street.",
            5: "飞过野餐桌上面！来读这一句：The bird goes over the tables.",
            6: "飞过好多小汽车！跟着读一遍：The bird goes over the cars.",
            7: "飞过高高的大山！轮到你读啦：The bird goes over the mountains.",
            8: "小鸟回到温暖的鸟窝啦！大声读出最后一句：The bird goes home."
        ]
        for (idx, g) in guides where idx < manifest.pages.count {
            manifest.pages[idx].lilyGuide = g; manifest.pages[idx].autoGuide = true
        }

    case 4: // 04_Fruit
        manifest.openingGuide = "今天我们一起看《Fruit》，甜甜的水果！先跟着读一遍书名吧！"
        manifest.closingGuide = "认识了这么多水果！进入读写拼闯关，试试读和拼吧！"
        let guides: [Int: String] = [
            0: "今天一起看《Fruit》，甜甜的水果！先跟着读一遍书名吧！",
            1: "红红的小樱桃！轮到你跟着读：This is a cherry.",
            2: "甜甜的大鸭梨！跟着读一遍：This is a pear.",
            3: "弯弯黄黄的香蕉！大声读出来吧：This is a banana.",
            4: "咦，番茄也是果实呢！跟着读一遍：This is a tomato.",
            5: "脆脆的大苹果！注意这里是 an apple，跟着读一遍：This is an apple.",
            6: "圆圆的甜橙子！这里也是 an orange，来跟着读：This is an orange.",
            7: "酸酸的黄柠檬！跟着读一遍：This is a lemon.",
            8: "水果大集合！大声读出最后一句：This is fruit."
        ]
        for (idx, g) in guides where idx < manifest.pages.count {
            manifest.pages[idx].lilyGuide = g; manifest.pages[idx].autoGuide = true
        }

    case 5: // 05_My Room
        manifest.openingGuide = "今天我们一起逛逛《My Room》，我的小房间！先跟着读一遍书名吧！"
        manifest.closingGuide = "把小房间全部读完啦！来玩读写拼闯关吧！"
        let guides: [Int: String] = [
            0: "今天一起看《My Room》，去参观小房间吧！先跟着读一遍书名！",
            1: "这就是我的房间！轮到你跟着读：Here is my room.",
            2: "软软的小床！跟着读一遍：Here is my bed.",
            3: "学习的小书桌！大声读出来：Here is my desk.",
            4: "游来游去的小鱼！轮到你读啦：Here is my fish.",
            5: "注意变成好多书啦，Here are！跟着读一遍：Here are my books.",
            6: "好多好玩的玩具！跟着读一遍：Here are my toys.",
            7: "一双双小鞋子！轮到你大声读：Here are my shoes.",
            8: "整整齐齐的衣服！读出最后一句吧：Here are my clothes."
        ]
        for (idx, g) in guides where idx < manifest.pages.count {
            manifest.pages[idx].lilyGuide = g; manifest.pages[idx].autoGuide = true
        }
    default:
        break
    }
}

// MARK: - Main Import Runner
func stopImport(_ message: String) -> Never {
    fputs("Import failed: \(message)\n", stderr)
    exit(1)
}

let args = CommandLine.arguments
func argument(_ flag: String) -> String? {
    guard let i = args.firstIndex(of: flag) else { return nil }
    guard i + 1 < args.count, !args[i+1].hasPrefix("--") else { stopImport("Missing value for \(flag)") }
    return args[i + 1]
}

let fm = FileManager.default
let levels = ["A", "B", "C", "D"]
let sourceArgument = argument("--source").map { URL(fileURLWithPath: $0, isDirectory: true) }
let sourceName = sourceArgument?.lastPathComponent.lowercased()
let inferredLevel = levels.first { "level " + $0.lowercased() == sourceName }
let level = argument("--level")?.uppercased() ?? inferredLevel ?? "A"
guard levels.contains(level), inferredLevel == nil || inferredLevel == level else {
    stopImport("Specify A, B, C or D and the matching source directory.")
}
let levelID = "raz-" + level.lowercased()
let sourceURL = sourceArgument ?? URL(fileURLWithPath: "resources/Level \(level)", isDirectory: true)
let outputURL = argument("--output").map { URL(fileURLWithPath: $0, isDirectory: true) }
    ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("com.jexceed.tinytales/books/" + levelID, isDirectory: true)
let supplementQuizzes = argument("--supplement-quizzes").map { URL(fileURLWithPath: $0, isDirectory: true) }
let limit = argument("--limit").map { value -> Int in
    guard let n = Int(value), n > 0 else { stopImport("--limit must be a positive integer.") }
    return n
}
if let previous = try? Data(contentsOf: outputURL.appendingPathComponent("catalog.json")),
   let manifest = try? JSONDecoder().decode(CatalogManifest.self, from: previous), manifest.level != level {
    stopImport("The output catalog already contains Level \(manifest.level).")
}

let top = (try? fm.contentsOfDirectory(at: sourceURL, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
func sourceFolder(_ name: String) -> URL {
    top.first { $0.lastPathComponent.lowercased() == name.lowercased() }
        ?? sourceURL.appendingPathComponent(name, isDirectory: true)
}
let hdPDFDir = sourceFolder(level + "级别pdf")
let fallbackPDFDir = sourceFolder("pdf")
func nestedFolder(_ folder: URL, name: String) -> URL {
    let nested = folder.appendingPathComponent(name, isDirectory: true)
    return fm.fileExists(atPath: nested.path) ? nested : folder
}
func companionFolder(_ name: String) -> URL {
    let prefixed = sourceFolder(level + " " + name)
    return fm.fileExists(atPath: prefixed.path) ? prefixed : sourceFolder(name)
}
let audioRoot = nestedFolder(companionFolder("音频"), name: level + "级别原版音频")
let audioDir = nestedFolder(nestedFolder(audioRoot, name: "原版音频"), name: "音频")
let lpDir = nestedFolder(level == "D" ? sourceFolder("D级别_教案Lesson plan") : companionFolder("教案Lesson plan"), name: "教案Lesson plan")
let cqDir = companionFolder("小测试quiz")
let wordListURL = top.first {
    $0.pathExtension.lowercased() == "pdf" && $0.lastPathComponent.uppercased().hasPrefix(level) &&
    $0.lastPathComponent.contains("单词表")
}

func indexByNumber(_ dir: URL, ext: String) -> [Int: URL] {
    guard let files = try? fm.contentsOfDirectory(atPath: dir.path) else { return [:] }
    var map: [Int: URL] = [:]
    let rx = try! NSRegularExpression(pattern: "^\(level)?0*(\\d+)", options: [.caseInsensitive])
    for f in files.sorted() where f.lowercased().hasSuffix(ext) && !f.hasPrefix(".") {
        let ns = f as NSString
        if let m = rx.firstMatch(in: f, range: NSRange(location: 0, length: ns.length)),
           let n = Int(ns.substring(with: m.range(at: 1))), map[n] == nil {
            map[n] = dir.appendingPathComponent(f)
        }
    }
    return map
}

let hdPDFs = indexByNumber(hdPDFDir, ext: ".pdf")
let fallbackPDFs = indexByNumber(fallbackPDFDir, ext: ".pdf")
let audios = indexByNumber(audioDir, ext: ".mp3")
let lessonPlans = indexByNumber(lpDir, ext: ".pdf")
let quizzes = indexByNumber(cqDir, ext: ".pdf")
let wordLists = wordListURL.map { parseWordListPDF($0, level: level, books: hdPDFs.merging(fallbackPDFs) { hd, _ in hd }) } ?? [:]

func cleanBookTitle(from url: URL) -> String {
    var name = url.deletingPathExtension().lastPathComponent
    name = cleanRegex(name, "_Password_Removed$")
    name = cleanRegex(name, "^\(level)?\\d+[_\\.\\s]+")
    name = cleanRegex(name, "(?:新更新)?无点读$")
    name = cleanRegex(name, "\\s*\\[(?:64|128)k\\]$")
    name = cleanRegex(name, "_(?:cq|lblp|lp)(?:\\s*\\(1\\))?$")
    name = cleanRegex(name, "^定级\\d+\\.")
    return name.trimmingCharacters(in: .whitespacesAndNewlines)
}

// In different editions the same number can be attached to different books.
// Permit harmless punctuation and casing differences in companion filenames.
func titleKey(_ title: String) -> String {
    title.lowercased().filter { $0.isLetter || $0.isNumber }
}

func companion(_ files: [Int: URL], order: Int, title: String) -> URL? {
    let key = titleKey(title)
    if let same = files[order] {
        let other = titleKey(cleanBookTitle(from: same))
        if key == other || other.isEmpty || level == "A" { return same }
        // D03's lesson plan and Quick Check use a shortened filename. Both
        // documents identify the full book title on their first page.
        if same.pathExtension.lowercased() == "pdf", let page = PDFDocument(url: same)?.page(at: 0),
           titleKey(page.string ?? "").contains(key) { return same }
    }
    let matches = files.values.filter { titleKey(cleanBookTitle(from: $0)) == key }
    if matches.count == 1 { return matches.first }
    if let file = files[order] { fputs("WARN: \(level) \(order) companion title mismatch, skipping \(file.lastPathComponent)\n", stderr) }
    return nil
}

var catalogEntries: [CatalogEntry] = []
var alignedAudioCount = 0
var totalQuizCount = 0
var totalPagesCount = 0
var blankPagesCount = 0
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

let allOrders = Set(hdPDFs.keys).union(fallbackPDFs.keys).sorted()
let orders = allOrders.prefix(limit ?? allOrders.count)
guard !orders.isEmpty else { stopImport("No numbered reading PDFs in \(sourceURL.path)") }
try fm.createDirectory(at: outputURL, withIntermediateDirectories: true)
for order in orders {
    guard let pdfURL = hdPDFs[order] ?? fallbackPDFs[order],
          let doc = PDFDocument(url: pdfURL) else {
        fputs("WARN: Missing PDF for order \(order)\n", stderr)
        continue
    }
    let id = levelID + String(format: "-%02d", order)
    let title = cleanBookTitle(from: pdfURL)
    let titleZh = level == "A" ? (titleZhMap[order] ?? title) : title
    let bookDir = outputURL.appendingPathComponent(id, isDirectory: true)
    try fm.createDirectory(at: bookDir, withIntermediateDirectories: true)

    // Extract Cover (page 0) + valid story pages (skip page 1 title page & last 2 copyright/back cover)
    var keptPageIndices: [Int] = [0]
    var pageTexts: [String] = [title]
    var bookPageNumbers: [Int] = [1]

    let imageOnly = !(0..<doc.pageCount).contains { !(doc.page(at: $0)?.string?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) }
    // The scan-only edition omits the extra copyright sheet.
    let storyEnd = max(2, doc.pageCount - (imageOnly ? 1 : 2))
    for pIdx in 2..<storyEnd {
        guard let page = doc.page(at: pIdx) else { continue }
        let raw = extractCroppedText(from: page)
        if raw.lowercased().contains("notes") && raw.filter(\.isLetter).lowercased() == "notes" { continue }
        let caption = level == "A" ? raw : captionText(page, id: id)
        let cleaned = cleanStoryText(caption, bookTitle: title, level: level)
        // Inspect the text layer page by page. Some editions mix scans and text.
        // Level A's text edition includes intentional blank end sheets (e.g. A15).
        let endSheet = doc.pageCount == 16 && pIdx >= storyEnd - 2
        let scanned = imageOnly || (!endSheet && raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        if !scanned && isMetadataOrBlankPage(raw, cleaned: cleaned) { continue }
        keptPageIndices.append(pIdx)
        pageTexts.append(cleaned)
        bookPageNumbers.append(pIdx + 1)
    }

    // Render pages to crisp 2x JPEGs
    var imageNames: [String] = []
    for (slot, pdfIndex) in keptPageIndices.enumerated() {
        let bookPageNum = bookPageNumbers[slot]
        let imgName = String(format: "p%02d.jpg", bookPageNum)
        let dst = bookDir.appendingPathComponent(imgName)
        if let page = doc.page(at: pdfIndex) {
            let nonWhite = try renderPDFPage(page, to: dst, scale: 2.0)
            if nonWhite < 25 {
                blankPagesCount += 1
                fputs("WARN: Near-blank render for \(id) \(imgName) (nonWhite=\(nonWhite))\n", stderr)
            }
            if pageTexts[slot].isEmpty && slot > 0 {
                let ocrRaw = ocrImageText(at: dst)
                let cleaned = cleanStoryText(ocrRaw, bookTitle: title, level: level)
                guard !cleaned.isEmpty else { stopImport("No readable text in \(id) \(imgName)") }
                pageTexts[slot] = cleaned
            }
        }
        imageNames.append(imgName)
    }

    guard keptPageIndices.count > 1 else { stopImport("No story pages in \(id)") }

    // Audio alignment & copy
    var audioFileName: String? = nil
    var audioAligned = false
    var segments: [(Double, Double)?] = []
    if let srcAudio = companion(audios, order: order, title: title) {
        let dstAudio = bookDir.appendingPathComponent("audio.mp3")
        if fm.fileExists(atPath: dstAudio.path) { try? fm.removeItem(at: dstAudio) }
        try fm.copyItem(at: srcAudio, to: dstAudio)
        audioFileName = "audio.mp3"
        let hasAppendix = level == "D" &&
            doc.page(at: doc.pageCount - 2)?.string?.localizedCaseInsensitiveContains("Words to Know") == true &&
            doc.page(at: doc.pageCount - 1)?.string?.localizedCaseInsensitiveContains("Connections") == true
        if let timings = reviewedTimings[id] {
            if let verified = timings.verified(audio: srcAudio, pages: pageTexts) {
                segments = verified
                audioAligned = true
            } else {
                fputs("WARN: \(id) recording or text has changed. Skipping unverified clips.\n", stderr)
            }
        } else {
            let detected = detectAudioSegments(at: srcAudio, pages: pageTexts, level: level, hasAppendix: hasAppendix)
            segments = detected.0.map(Optional.some)
            audioAligned = detected.1
        }
        if audioAligned { alignedAudioCount += 1 }
    }

    // Lesson plan & vocabulary
    let lp = companion(lessonPlans, order: order, title: title).map(parseLessonPlan) ?? ParsedLessonPlan()
    let rawVocab = wordLists[order] ?? []
    let vocabEntries: [VocabEntry] = rawVocab.map { w in
        let low = w.lowercased()
        let zh = level == "A" ? (commonWordZh[low] ?? "") : ""
        let pattern = #"\b"# + NSRegularExpression.escapedPattern(for: low) + #"\b"#
        let matchedSlot = pageTexts.enumerated().dropFirst().first {
            $0.element.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }?.offset
        return VocabEntry(word: w, zh: zh, page: matchedSlot.map { bookPageNumbers[$0] })
    }

    // Build per-page data: EVERY story page defaults to prompting the child to read aloud!
    // Native English audio handles the English pronunciation; local Mandarin teacher gives crisp Chinese read-aloud cues.
    let openingGuide = "今天我们一起看《\(titleZh)》这本英文绘本！先跟着原声读一遍书名，再翻开下一页吧！"
    let closingGuide = "哇，我们把《\(titleZh)》读完啦！进入读写拼闯关，练一练读句子、拼单词和拼句子吧！"
    let shortPrompts = [
        "轮到你啦！大声跟着读一遍吧！",
        "听清楚了吗？来大声跟着读一遍吧！",
        "现在轮到你读这一句啦，试试看！",
        "声音响亮一点，跟着原声读一遍吧！"
    ]
    var pages: [BookPageData] = []
    let lastSlot = keptPageIndices.count - 1

    for slot in 0..<keptPageIndices.count {
        let isCover = slot == 0
        let text = pageTexts[slot]
        let audioSpan: (Double, Double)? = (audioAligned && slot < segments.count) ? segments[slot] : nil

        let guide: String
        if isCover {
            guide = openingGuide
        } else if id == "raz-a-25", slot == 1, audioSpan == nil {
            guide = "看看这两张面具，哪张开心，哪张难过？试着读读图里的两个词。"
        } else if id == "raz-a-25", slot == lastSlot {
            guide = "看看两个人在做什么，想一对意思相反的词，把两句话补完整吧。"
        } else if slot == lastSlot {
            guide = "最后一页啦！大声跟着读出这一句吧！"
        } else {
            let keyWord = vocabEntries.first { $0.page == bookPageNumbers[slot] }
            if let kw = keyWord, !kw.zh.isEmpty {
                guide = "这一页讲的是\(kw.zh)，轮到你大声跟着读一遍吧！"
            } else {
                guide = shortPrompts[(slot - 1) % shortPrompts.count]
            }
        }
        let autoGuide = true

        let cloudHint = isCover
            ? "封面热身：围绕《\(title)》（\(titleZh)）\(lp.focusQuestion.isEmpty ? "" : "和核心问题 \(lp.focusQuestion)")，用生活例子自然引入。"
            : "第\(bookPageNumbers[slot])页纯英原句：\(text)。\(lp.duringQuestions.isEmpty ? "" : "教案参考：" + lp.duringQuestions[min(slot - 1, lp.duringQuestions.count - 1)])"

        let region = isCover || level == "A" ? nil : doc.page(at: keptPageIndices[slot]).map {
            illustrationRect($0, id: id, index: slot)
        }
        pages.append(BookPageData(
            index: slot,
            bookPage: bookPageNumbers[slot],
            role: isCover ? "cover" : "story",
            image: imageNames[slot],
            text: text,
            audioStart: audioSpan?.0,
            audioEnd: audioSpan?.1,
            visualCue: isCover ? "《\(title)》（\(titleZh)）封面画面" : "绘本第\(bookPageNumbers[slot])页画面，对应英文句：\(text)",
            lilyGuide: guide,
            autoGuide: autoGuide,
            cloudHint: cloudHint,
            illustrationLeft: region.map { Double($0.minX) },
            illustrationTop: region.map { Double($0.minY) },
            illustrationRight: region.map { Double($0.maxX) },
            illustrationBottom: region.map { Double($0.maxY) }
        ))
    }

    let quiz = companion(quizzes, order: order, title: title).map { parseQuizPDF($0, pages: pages, level: level, bookDirectory: bookDir) } ?? []
    var manifest = BookManifest(
        id: id,
        series: "RAZ",
        level: level,
        order: order,
        title: title,
        titleZh: titleZh,
        textType: lp.textType,
        focusQuestion: lp.focusQuestion,
        bookSummary: lp.bookSummary,
        highFrequencyWords: lp.highFrequencyWords,
        vocabulary: vocabEntries,
        audioFile: audioFileName,
        audioAligned: audioAligned,
        coverImage: imageNames.first ?? "p01.jpg",
        openingGuide: openingGuide,
        closingGuide: closingGuide,
        phonicsTip: lp.phonicsTip,
        pages: pages,
        quiz: quiz
    )
    if level == "A" { applyCuratedEnhancements(order: order, manifest: &manifest) }
    try encoder.encode(manifest).write(to: bookDir.appendingPathComponent("book.json"), options: .atomic)
    totalQuizCount += manifest.quiz.count
    totalPagesCount += manifest.pages.count
    catalogEntries.append(CatalogEntry(
        id: manifest.id,
        series: manifest.series,
        level: manifest.level,
        order: manifest.order,
        title: manifest.title,
        titleZh: manifest.titleZh,
        coverImage: manifest.coverImage,
        pageCount: manifest.pages.count,
        hasAudio: manifest.audioFile != nil && manifest.audioAligned,
        quizCount: manifest.quiz.count
    ))
}

guard catalogEntries.count == orders.count, blankPagesCount == 0 else {
    stopImport("Unreadable books or blank page images. Check the source before publishing the catalog.")
}
let catalog = CatalogManifest(
    version: 1,
    series: "RAZ",
    level: level,
    generatedAt: ISO8601DateFormatter().string(from: Date()),
    books: catalogEntries
)
try encoder.encode(catalog).write(to: outputURL.appendingPathComponent("catalog.json"), options: .atomic)

// Optional handoff for additional readers available only as locally owned
// videos. Keep their source quiz arrays out of the PDF-only catalog.
if let supplementQuizzes {
    try fm.createDirectory(at: supplementQuizzes, withIntermediateDirectories: true)
    for order in Set(quizzes.keys).subtracting(allOrders).sorted() {
        guard let pdf = quizzes[order] else { continue }
        let questions = parseQuizPDF(pdf, pages: [], level: level)
        let file = levelID + String(format: "-%02d.json", order)
        try encoder.encode(questions).write(to: supplementQuizzes.appendingPathComponent(file), options: .atomic)
        print("Supplement \(file): \(questions.count) source questions")
    }
}

print("Imported \(catalogEntries.count) books -> \(outputURL.path)")
print("  Total rendered pages: \(totalPagesCount) (blank pages: \(blankPagesCount))")
print("  Exact page-aligned audio: \(alignedAudioCount)/\(catalogEntries.count)")
print("  Source quiz questions: \(totalQuizCount) (practice is built from pages by the app)")
