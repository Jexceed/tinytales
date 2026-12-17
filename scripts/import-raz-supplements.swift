#!/usr/bin/env swift
// Run after the PDF import. The six video-only editions have no local PDF.
// swift scripts/import-raz-supplements.swift --root /tmp/tt-bcd-staged [--level C] [--quizzes DIR] [--merge]
// Without --merge, C/D only write their new folders and extra-?.json.
// --level A updates only the existing A23 audio. A full --merge also handles
// A23 when both the complete A catalog and its matching video are present.
// All pages, original audio and transcribed text stay in the local import directory.

import Foundation
import CryptoKit
import AVFoundation
import AppKit
import Vision

typealias Record = [String: Any]

struct ImportIssue: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

// The measured speech windows use the original MP4 timeline, independent of any MP3.
// The frame is taken shortly before the next turn, after word highlighting stops.
struct Edition {
    let level: String
    let order: Int
    let name: String
    let videoDigest: String
    let textDigest: String
    let titleSpan: (Double, Double)
    let pages: [(start: Double, end: Double, turn: Double, lines: Int)]

    var id: String { "raz-\(level.lowercased())-\(order)" }
    var title: String {
        name.dropLast(4).drop(while: { $0 != "_" && $0 != "-" }).dropFirst().trimmingCharacters(in: .whitespaces)
    }
}

let editions: [Edition] = [
    Edition(level: "C", order: 101, name: "C101_We Are All People.mp4",
        videoDigest: "1cc1a692a71a93849c1556fe1f461385d6693d370d792c25b19c7be2a4cc335c",
        textDigest: "5ad744da3af7e37d58ee3db418ed7d9c268dd7e215b72d7ecb1c3a39159ea16e",
        titleSpan: (1.12, 4.00), pages: [
            (20.48, 25.04, 27.06, 2), (26.96, 29.44, 31.41, 2), (31.36, 34.32, 36.23, 2),
            (36.24, 39.68, 41.64, 2), (41.56, 44.68, 46.66, 2), (46.56, 49.52, 51.41, 2),
            (51.40, 54.08, 56.03, 2), (55.92, 62.24, 64.02, 2)
        ]),
    Edition(level: "C", order: 102, name: "C102_Making Music.mp4",
        videoDigest: "60af54b87a23337b9bf15691d92d1bfbfcb83bdb8ec857a95738d8fe764abff7",
        textDigest: "f692c717ccb0dd6794bd4a89e4fb9adbfd1010ffddec44c43c4b03d14d335874",
        titleSpan: (2.04, 3.44), pages: [
            (18.08, 20.72, 22.64, 1), (22.56, 25.48, 27.46, 1), (27.32, 30.28, 32.01, 1),
            (32.04, 34.64, 36.63, 1), (36.60, 39.56, 41.45, 1), (41.32, 44.56, 46.46, 1),
            (46.52, 49.52, 51.41, 1), (51.40, 58.24, 60.26, 3)
        ]),
    Edition(level: "C", order: 103, name: "C103_Learning About the Past.mp4",
        videoDigest: "dd827200505b9ad075c5a611d85e25ed20d1fda8352bb830b6d6b5b7e3300baf",
        textDigest: "c7e60e3d392b640fbab73cdc5dfdc2bcd815a12efa8e7e21a01286082f0f153a",
        titleSpan: (1.16, 4.32), pages: [
            (19.32, 27.92, 30.03, 4), (30.04, 33.08, 35.04, 2), (35.20, 38.56, 40.65, 2),
            (40.76, 44.36, 46.46, 2), (46.48, 50.08, 52.20, 2), (52.32, 55.76, 57.81, 2),
            (57.92, 61.00, 63.03, 2), (63.08, 66.36, 68.24, 2)
        ]),
    Edition(level: "D", order: 91, name: "91_These Bees.mp4",
        videoDigest: "0baab14decc26b4decd4ab7efd01a5a8827ca03734010b84f34433e107558b3a",
        textDigest: "7f49d8c347a952a98f9cbdd0d6604f810fbb706dc12d258932fb0a5ad357a7aa",
        titleSpan: (1.92, 3.68), pages: [
            (25.40, 31.08, 32.80, 3), (32.80, 39.24, 41.25, 3), (41.16, 47.80, 51.61, 3),
            (51.92, 58.40, 62.83, 3), (63.72, 69.88, 74.05, 3), (74.92, 81.08, 84.81, 3),
            (85.08, 91.08, 95.04, 3), (95.44, 100.92, 102.63, 3)
        ]),
    Edition(level: "D", order: 92, name: "92_So Many Fish .mp4",
        videoDigest: "1a96ffbd6bcd001fad26b605a23069fd76271408947e6263f07b43b19ea464fa",
        textDigest: "f8a3918a6554099c643543c60f719f4e460f9d00124f30305698cea572a67211",
        titleSpan: (1.08, 3.00), pages: [
            (19.52, 23.16, 25.41, 2), (25.84, 30.24, 32.60, 2), (33.12, 37.40, 39.86, 2),
            (40.32, 44.60, 47.45, 2), (48.00, 53.00, 56.03, 2), (56.32, 61.44, 63.82, 2),
            (64.48, 69.64, 72.00, 2), (72.56, 77.60, 80.45, 2), (81.00, 85.64, 88.24, 2),
            (88.68, 93.28, 95.04, 2)
        ]),
    Edition(level: "D", order: 93, name: "93-We Go Out to Eat.mp4",
        videoDigest: "25a03f4dfda1f696e6a39388535513ed3e16dbace838903504bf56f29c7c5010",
        textDigest: "6dfe420159bf173d44346c41891896c0e40926584414e2343f97050ce5d57ded",
        titleSpan: (1.00, 3.84), pages: [
            (17.80, 21.36, 23.23, 2), (23.12, 27.72, 29.63, 2), (29.52, 34.52, 36.43, 2),
            (36.28, 41.40, 43.23, 2), (43.16, 47.96, 49.83, 2), (49.68, 54.92, 56.82, 2),
            (56.64, 61.92, 63.82, 2), (63.72, 68.48, 70.22, 2), (70.32, 72.84, 74.64, 1),
            (74.64, 78.48, 80.25, 2)
        ])
]

func digest(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

func write(_ object: Record, to url: URL) throws {
    try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
        .write(to: url, options: .atomic)
}

func read(_ url: URL) throws -> Record {
    guard let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? Record else {
        throw ImportIssue("Invalid JSON: \(url.lastPathComponent)")
    }
    return json
}

func textAndCrop(_ frame: CGImage, lineCount: Int) throws -> (String, Double) {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["en-US"]
    request.usesLanguageCorrection = false
    request.minimumTextHeight = 0.022
    // Ignore the footer, page number and any labels inside the illustration.
    let region = CGRect(x: 0.055, y: 0.088, width: 0.89, height: 0.264)
    request.regionOfInterest = region
    try VNImageRequestHandler(cgImage: frame).perform([request])
    let lines = (request.results ?? []).sorted { $0.boundingBox.midY > $1.boundingBox.midY }.suffix(lineCount)
    guard lines.count == lineCount, let top = lines.first?.boundingBox.maxY else {
        throw ImportIssue("Incomplete caption, check this edition's video")
    }
    let caption = lines.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
    let crop = 1 - (region.minY + top * region.height) - 0.018
    return (caption, crop)
}

// The course importer parses the original supplementary quizzes. There are no
// PDF quizzes in the local Level D video collection. Keep existing archives
// if a later re-import only updates the source video.
func archivedQuiz(for book: Edition, quizzes: URL?, existing: Record?) throws -> [Record] {
    guard let quizzes else { return existing?["quiz"] as? [Record] ?? [] }
    let json = quizzes.appendingPathComponent("\(book.id).json")
    if book.level == "D" && !FileManager.default.fileExists(atPath: json.path) {
        return existing?["quiz"] as? [Record] ?? []
    }
    guard let records = try JSONSerialization.jsonObject(with: Data(contentsOf: json)) as? [Record],
          !records.isEmpty, records.allSatisfy({ item in
              guard let choices = item["choices"] as? [Record], let answer = item["correctIndex"] as? Int else { return false }
              return choices.indices.contains(answer) && choices.allSatisfy { $0["label"] is String && $0["hintZh"] is String }
                  && ["id", "promptZh", "promptEn", "skill", "praiseZh", "retryHintZh"].allSatisfy { item[$0] is String }
          }) else { throw ImportIssue("Invalid quiz archive for \(book.id)") }
    return records
}

func exportAudio(_ asset: AVAsset, to audio: URL, id: String) async throws -> Double {
    guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
        throw ImportIssue("No original audio for \(id)")
    }
    if #available(macOS 15.0, *) {
        try await export.export(to: audio, as: .m4a)
    } else {
        export.outputURL = audio
        export.outputFileType = .m4a
        await export.export()
        if let error = export.error { throw error }
    }
    return try AVAudioPlayer(contentsOf: audio).duration
}

func importBook(_ book: Edition, source: URL, directory: URL, quizzes: URL?) async throws -> Record {
    let file = source.appendingPathComponent("Level \(book.level)/supplemental/\(book.name)")
    guard digest(try Data(contentsOf: file, options: .mappedIfSafe)) == book.videoDigest else {
        throw ImportIssue("Unverified video for \(book.id), refusing to reuse this edition's timings")
    }

    let fm = FileManager.default
    let target = directory.appendingPathComponent(book.id)
    var existing: Record?
    if fm.fileExists(atPath: target.path) {
        let old = try read(target.appendingPathComponent("book.json"))
        guard old["sourceVideoSHA256"] as? String == book.videoDigest else {
            throw ImportIssue("Refusing to overwrite a different edition at \(target.path)")
        }
        existing = old
    }
    let quiz = try archivedQuiz(for: book, quizzes: quizzes, existing: existing)
    let tmp = directory.appendingPathComponent(".video-import-\(UUID().uuidString)")
    try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }
    let asset = AVURLAsset(url: file)
    let generator = AVAssetImageGenerator(asset: asset)
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = .zero
    let audioName = "audio.m4a"
    let audio = tmp.appendingPathComponent(audioName)
    let duration = try await exportAudio(asset, to: audio, id: book.id)
    var pages: [Record] = []
    var captions: [String] = []
    var lastEnd = 0.0
    for index in 0...book.pages.count {
        let cover = index == 0
        let frameTime = cover ? 0.45 : book.pages[index - 1].turn - 0.75
        let (start, end) = cover ? book.titleSpan : (book.pages[index - 1].start, book.pages[index - 1].end)
        let clipStart = start - 0.22, clipEnd = end + 0.32
        guard clipStart >= lastEnd, clipEnd <= duration else {
            throw ImportIssue("Invalid source clip for \(book.id) page \(index)")
        }
        lastEnd = clipEnd
        let frame = try await generator.image(at: CMTime(seconds: frameTime, preferredTimescale: 600)).image
        let page = cover ? 1 : index + 2
        let imageName = String(format: "p%02d.jpg", page)
        guard let data = NSBitmapImageRep(cgImage: frame).representation(using: .jpeg, properties: [.compressionFactor: 0.95]) else {
            throw ImportIssue("Cannot render \(book.id) page \(index)")
        }
        try data.write(to: tmp.appendingPathComponent(imageName))
        var entry: Record = [
            "index": index, "bookPage": page, "role": cover ? "cover" : "story", "image": imageName,
            "audioStart": clipStart, "audioEnd": clipEnd, "autoGuide": true,
            "lilyGuide": cover ? "一起听一听书名吧。" : "轮到你了，指着图读一遍吧。",
            "visualCue": "《\(book.title)》第\(page)页", "cloudHint": "按这页的画面和原句陪孩子读。"
        ]
        if cover {
            entry["text"] = book.title
        } else {
            let (text, crop) = try textAndCrop(frame, lineCount: book.pages[index - 1].lines)
            entry["text"] = text
            entry["illustrationBottom"] = crop
            captions.append(text)
        }
        pages.append(entry)
    }
    guard digest(Data(captions.joined(separator: "\n").utf8)) == book.textDigest else {
        throw ImportIssue("Caption check failed for \(book.id). Check the OCR result against each original page.")
    }
    let info: Record = [
        "id": book.id, "series": "RAZ", "level": book.level, "order": book.order,
        "title": book.title, "titleZh": book.title, "coverImage": "p01.jpg"
    ]
    let manifest = info.merging([
        "textType": "", "focusQuestion": "", "bookSummary": "", "highFrequencyWords": [], "vocabulary": [],
        "audioFile": audioName, "audioAligned": true, "openingGuide": "一起听一听书名吧。",
        "closingGuide": "挑一张你喜欢的图，试着用英语说一句。", "phonicsTip": "",
        "pages": pages, "quiz": quiz, "sourceVideoSHA256": book.videoDigest
    ] as Record) { _, new in new }
    try write(manifest, to: tmp.appendingPathComponent("book.json"))
    if existing != nil {
        // Update only this script's images, audio and manifest. Leave other files alone.
        for file in try fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil) {
            try Data(contentsOf: file).write(to: target.appendingPathComponent(file.lastPathComponent), options: .atomic)
        }
    } else {
        try fm.moveItem(at: tmp, to: target)
    }
    return info.merging(["pageCount": pages.count, "hasAudio": true, "quizCount": quiz.count]) { _, new in new }
}

// This edition has the normal PDF pages but no individual original MP3.
// Use the checked video only for audio. The controls visible in its frames
// never replace the higher-resolution images already in the book.
let a23Path = "Level A/A 视频/23_Mom And I.mp4"

func fullLevelA(_ catalog: Record) -> Bool {
    guard catalog["series"] as? String == "RAZ", catalog["level"] as? String == "A",
          let books = catalog["books"] as? [Record], books.count == 99 else { return false }
    return Set(books.compactMap { $0["id"] as? String }) == Set((1...99).map { String(format: "raz-a-%02d", $0) })
}

func importA23Audio(root: URL, source: URL) async throws {
    let file = source.appendingPathComponent(a23Path)
    let hash = "d2fb75bfc23aa81ee800ba9f8b8b74d628c14cd947f0c86c960c8e3822f9e8ab"
    guard FileManager.default.fileExists(atPath: file.path) else {
        throw ImportIssue("Missing original A23 video: \(file.path)")
    }
    guard digest(try Data(contentsOf: file, options: .mappedIfSafe)) == hash else {
        throw ImportIssue("Unverified A23 video, refusing to reuse page timings")
    }
    let catalogURL = root.appendingPathComponent("raz-a/catalog.json")
    let directory = root.appendingPathComponent("raz-a/raz-a-23")
    let bookURL = directory.appendingPathComponent("book.json")
    let audioURL = directory.appendingPathComponent("audio.m4a")
    var catalog = try read(catalogURL)
    var book = try read(bookURL)
    // Speech onset, offset and a stable frame showing each corresponding line.
    let timings: [(start: Double, end: Double, frame: Double)] = [
        (2.85, 4.53, 3.31), (11.37, 15.63, 11.75), (17.91, 22.35, 18.35),
        (24.33, 28.65, 24.76), (30.84, 34.53, 31.16), (36.66, 40.32, 37.16),
        (42.81, 47.40, 43.23), (49.59, 53.40, 49.83), (56.01, 60.18, 56.24)
    ]
    guard catalog["series"] as? String == "RAZ", catalog["level"] as? String == "A",
          var books = catalog["books"] as? [Record],
          let position = books.firstIndex(where: { $0["id"] as? String == "raz-a-23" }),
          books[position]["pageCount"] as? Int == timings.count,
          book["id"] as? String == "raz-a-23", book["level"] as? String == "A",
          book["order"] as? Int == 23, var pages = book["pages"] as? [Record],
          pages.count == timings.count, pages[0]["text"] as? String == "Mom And I",
          digest(Data(pages.dropFirst().compactMap { $0["text"] as? String }.joined(separator: "\n").utf8))
             == "0f7727df5328b6ae92c2db223d8b99e203df4c1b7490194ae67b6d5aec4ffaee" else {
        throw ImportIssue("A23 catalog or page transcript is from a different edition")
    }
    if let old = book["audioFile"] as? String,
       old != audioURL.lastPathComponent || book["sourceVideoSHA256"] as? String != hash {
        throw ImportIssue("A23 already has a different recording")
    }
    let asset = AVURLAsset(url: file)
    let generator = AVAssetImageGenerator(asset: asset)
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = .zero
    let tmp = directory.appendingPathComponent(".audio-\(UUID().uuidString).m4a")
    defer { try? FileManager.default.removeItem(at: tmp) }
    let duration = try await exportAudio(asset, to: tmp, id: "raz-a-23")
    var previousEnd = 0.0
    for (index, timing) in timings.enumerated() {
        let start = timing.start - 0.22, end = timing.end + 0.32
        guard pages[index]["index"] as? Int == index,
              let text = pages[index]["text"] as? String,
              let image = pages[index]["image"] as? String,
              FileManager.default.fileExists(atPath: directory.appendingPathComponent(image).path),
              start >= previousEnd, end <= duration else {
            throw ImportIssue("Invalid A23 page or timing at index \(index)")
        }
        let frame = try await generator.image(at: CMTime(seconds: timing.frame, preferredTimescale: 600)).image
        let request = VNRecognizeTextRequest()
        request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: frame).perform([request])
        let match = (request.results ?? []).contains { $0.topCandidates(1).first?.string.lowercased() == text.lowercased() }
        guard match else { throw ImportIssue("Video caption mismatch on A23 page \(index)") }
        pages[index]["audioStart"] = start
        pages[index]["audioEnd"] = end
        previousEnd = end
    }
    book["pages"] = pages
    book["audioFile"] = audioURL.lastPathComponent
    book["audioAligned"] = true
    book["sourceVideoSHA256"] = hash
    books[position]["hasAudio"] = true
    catalog["books"] = books
    try Data(contentsOf: tmp).write(to: audioURL, options: .atomic)
    try write(book, to: bookURL)
    try write(catalog, to: catalogURL)
    print("raz-a-23: \(timings.count) original video clips verified against existing pages")
}

func run() async throws {
    let args = CommandLine.arguments
    func option(_ name: String) throws -> String? {
        guard let i = args.firstIndex(of: name) else { return nil }
        guard args.indices.contains(i + 1), !args[i + 1].hasPrefix("--") else { throw ImportIssue("Missing \(name) value") }
        return args[i + 1]
    }
    guard let path = try option("--root") else {
        throw ImportIssue("Supply --root <books directory> [--source resources] [--level A|C|D] [--quizzes DIR] [--merge]")
    }
    let root = URL(fileURLWithPath: path, isDirectory: true)
    let source = URL(fileURLWithPath: try option("--source") ?? "resources", isDirectory: true)
    let quizzes = try option("--quizzes").map { URL(fileURLWithPath: $0, isDirectory: true) }
    let selected = try option("--level")?.uppercased()
    var levels = selected.map { [$0] } ?? ["C", "D"]
    if selected == nil, args.contains("--merge"),
       FileManager.default.fileExists(atPath: source.appendingPathComponent(a23Path).path),
       let a = try? read(root.appendingPathComponent("raz-a/catalog.json")), fullLevelA(a) {
        levels.append("A")
    }
    for level in levels {
        if level == "A" {
            try await importA23Audio(root: root, source: source)
            continue
        }
        guard ["C", "D"].contains(level) else { throw ImportIssue("Only A, C and D have video supplements") }
        let directory = root.appendingPathComponent("raz-\(level.lowercased())")
        let catalog = directory.appendingPathComponent("catalog.json")
        var manifest: Record = [
            "series": "RAZ", "level": level, "version": 1,
            "generatedAt": ISO8601DateFormatter().string(from: Date())
        ]
        var existing: [Record] = []
        if args.contains("--merge") {
            manifest = try read(catalog)
            guard manifest["series"] as? String == "RAZ", manifest["level"] as? String == level,
                  let books = manifest["books"] as? [Record] else { throw ImportIssue("Wrong catalog for \(level)") }
            existing = books
        }
        var extras: [Record] = []
        for book in editions where book.level == level {
            extras.append(try await importBook(book, source: source, directory: directory, quizzes: quizzes))
            print("\(book.id): \(book.pages.count + 1) illustrated pages and original audio clips")
        }
        manifest["books"] = extras
        try write(manifest, to: root.appendingPathComponent("extra-\(level.lowercased()).json"))
        if args.contains("--merge") {
            let ids = Set(extras.compactMap { $0["id"] as? String })
            manifest["books"] = (existing.filter { !ids.contains($0["id"] as? String ?? "") } + extras)
                .sorted { ($0["order"] as? Int ?? 0) < ($1["order"] as? Int ?? 0) }
            try write(manifest, to: catalog)
        }
    }
}

do { try await run() }
catch {
    FileHandle.standardError.write(Data("Import failed: \(error.localizedDescription)\n".utf8))
    exit(1)
}
