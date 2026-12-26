import AppKit
import SwiftUI

// The layout executable builds the real views without launching a desktop pet or a chat window.
@MainActor enum AppDelegate {
    static func showMainWindow() {}
}

@MainActor private final class LayoutRecognizer: EnglishReadAloudRecognizing {
    func recognizeEnglish(wavData: Data, contextualWords: [String]) async -> String? {
        contextualWords.joined(separator: " ")
    }
}

// PUC-023 / PUC-024. Optional local check using the same SwiftUI card bodies as the app.
// Measure the content before the outer frame constrains it. A clipped card must fail too.
@main @MainActor struct PowerUpCourseLayoutTests {
    static func main() async throws {
        _ = NSApplication.shared
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("tinytales-layout-\(UUID())")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let root = CommandLine.arguments.dropFirst().first.map { URL(fileURLWithPath: $0) } ?? PowerUpLibrary.defaultDirectory
        let store = try LocalStore(url: tmp.appendingPathComponent("fixture.sqlite"))
        let model = AppModel(store: store, keyProvider: { nil }, replySpeaker: { _ in }, booksDirectory: tmp,
                             englishRecognizer: LayoutRecognizer(), coursesDirectory: root)
        model.cloudAvailable = true // Include the optional conversation button without connecting.
        let engine = model.courseEngine
        engine.quietMode = true
        func option(_ flag: String) -> Int? {
            let args = CommandLine.arguments
            guard let i = args.firstIndex(of: flag), args.indices.contains(i + 1) else { return nil }
            return Int(args[i + 1])
        }
        if let level = option("--level"), !engine.selectLevel(level) { throw PartnerError.message("Unknown level") }
        engine.startLocalRecording = { ready in ready(RealtimeNarrator.wave(Data(repeating: 0, count: 2048))) }
        let screen = PowerUpUnitStageView(model: model, engine: engine)
        // PUC-077. Keep the three measured maximized content sizes in the
        // regression set even if the Dock moves or a monitor is unplugged.
        var windows = [CGSize(width: 1000, height: 600), CGSize(width: 1440, height: 600),
                       CGSize(width: 1060, height: 720), CGSize(width: 1120, height: 700),
                       CGSize(width: 1000, height: 840), CGSize(width: 1440, height: 840),
                       CGSize(width: 1512, height: 839), CGSize(width: 1512, height: 917),
                       CGSize(width: 1920, height: 940)]
        for display in NSScreen.screens {
            let size = NSWindow.contentRect(forFrameRect: display.visibleFrame, styleMask: [.titled, .closable, .miniaturizable, .resizable]).size
            if size.width >= 1000 && size.height >= 600 && !windows.contains(size) { windows.append(size) }
        }
        print("Content sizes:", windows)
        var checks = 0, failures = 0, cards = 0
        guard let manifest = engine.manifest, !manifest.availableUnits.isEmpty else {
            throw PartnerError.message("No imported course")
        }
        for summary in manifest.availableUnits {
            if let requested = option("--unit"), summary.unitNumber != requested { continue }
            guard engine.openUnit(summary), let unit = engine.activeUnit else { throw PartnerError.message(summary.id) }
            for (i, lesson) in unit.lessons.enumerated() {
                engine.selectLesson(i)
                for (j, card) in lesson.cards.enumerated() {
                    if CommandLine.arguments.contains("--mission-pages") && card.missionPage == nil { continue }
                    engine.selectCard(j)
                    cards += 1
                    func measure(_ state: String) {
                        for window in windows {
                            autoreleasepool {
                                let width = window.width - 237 // MainView's 236 pt sidebar and divider
                                let header = NSHostingController(rootView: screen.stageHeader(card: card).fixedSize(horizontal: false, vertical: true))
                                let bar = header.sizeThatFits(in: CGSize(width: width, height: window.height))
                                let stage = CGSize(width: width - 32, height: window.height - ceil(bar.height) - 16)
                                let contents = screen.cardBody(unit: unit, lesson: lesson, card: card, stageSize: stage)
                                let view = NSHostingController(rootView: contents.fixedSize(horizontal: false, vertical: true))
                                let size = view.sizeThatFits(in: CGSize(width: stage.width, height: 3000))
                                checks += 1
                                if bar.width > width + 0.5 || size.width > stage.width + 0.5 || size.height > stage.height + 0.5 {
                                    failures += 1
                                    print("FAIL", card.id, state, "window", window, "header", bar, "available", stage, "actual", size)
                                }
                            }
                        }
                    }
                    func recorded(_ text: String, _ key: String, freeReply: Bool = false) async throws {
                        engine.toggleSpeakingRecording(expectedText: text, trackingID: key)
                        for _ in 0..<200 where engine.recording || engine.evaluatingSpeech {
                            try await Task.sleep(nanoseconds: 1_000_000)
                        }
                        guard (engine.speechResult == nil) == freeReply, engine.recordedAudioData != nil else {
                            throw PartnerError.message("No simulated recording: \(key)")
                        }
                        measure("recorded-\(key)")
                    }
                    measure("initial")
                    if engine.currentSubItemCount > 1 {
                        for k in 1..<engine.currentSubItemCount {
                            engine.selectSubItem(k)
                            measure("initial-\(k)")
                        }
                        engine.selectSubItem(0)
                    }
                    for k in (card.studyParts ?? []).indices {
                        engine.selectSubItem(k)
                        guard let track = engine.studyRecordID else { throw PartnerError.message(card.id) }
                        measure("task-\(k)")
                        try await recorded("", track, freeReply: true)
                    }
                    if let spot = card.hotspots?.max(by: { $0.effectiveSpokenEn.count < $1.effectiveSpokenEn.count }) {
                        engine.activeHotspot = spot
                        measure("focused")
                        try await recorded(spot.effectiveSpokenEn, spot.id)
                    }
                    if let list = card.items, card.usesSteppedActivityItems {
                        for (k, item) in list.enumerated() {
                            engine.selectSubItem(k)
                            _ = engine.answerActivityItem(item, choiceIndex: (item.correctIndex + 1) % item.options.count)
                            measure("retry-\(k)")
                            _ = engine.answerActivityItem(item, choiceIndex: item.correctIndex)
                            measure("solved-\(k)")
                            if card.usesSpokenChoices { try await recorded(item.promptEn, item.id) }
                            engine.selectSubItem(k)
                            measure("revisit-\(k)")
                        }
                    }
                    if card.pictureOnlySide != nil {
                        for pair in card.pairs ?? [] {
                            engine.tapMatchLeft(pair.id)
                            _ = engine.tapMatchRight(pair.id)
                        }
                        measure("revealed-pairs")
                    }
                    if card.activityMode == "multiPick" {
                        _ = engine.submitMultiPick()
                        measure("feedback")
                    }
                    for k in 0..<card.oralCount {
                        engine.selectSubItem(k)
                        guard let prompt = engine.activeMissionPrompt else { throw PartnerError.message(card.id) }
                        measure("prompt-\(k)")
                        try await recorded(prompt.text, prompt.id, freeReply: prompt.reply != nil)
                    }
                    for (k, item) in (card.readItems ?? []).enumerated() {
                        engine.selectSubItem(k)
                        measure("read-\(k)")
                        try await recorded(item.sentenceEn, item.id)
                    }
                    for (k, item) in (card.spellItems ?? []).enumerated() {
                        engine.selectSubItem(k)
                        engine.requestSpellClue()
                        for letter in item.word.dropLast() { engine.handleSpellKey(letter) }
                        measure("spelling-\(k)")
                        if let last = item.word.last { engine.handleSpellKey(last) }
                        guard engine.spellSolved else { throw PartnerError.message("Cannot spell \(item.id)") }
                        measure("spelled-\(k)")
                        try await recorded(item.word, item.id)
                    }
                    for (k, item) in (card.sentenceItems ?? []).enumerated() {
                        engine.selectSubItem(k)
                        engine.requestSentenceClue()
                        for index in item.words.indices.dropLast() { engine.tapSentenceTile(id: index) }
                        measure("tiles-\(k)")
                        engine.sentenceKeyboardMode = true
                        engine.sentenceTypedInput = "Try again"
                        _ = engine.checkTypedSentence()
                        measure("keyboard-\(k)")
                        engine.sentenceKeyboardMode = false
                        engine.tapSentenceTile(id: item.words.count - 1)
                        guard engine.sentenceSolved else { throw PartnerError.message("Cannot assemble \(item.id)") }
                        measure("solved-tiles-\(k)")
                        engine.resetSentenceBuild()
                        engine.sentenceKeyboardMode = true
                        engine.sentenceTypedInput = item.sentenceEn
                        guard engine.checkTypedSentence() else { throw PartnerError.message("Cannot type \(item.id)") }
                        engine.sentenceKeyboardMode = false
                        try await recorded(item.sentenceEn, item.id)
                    }
                }
            }
        }
        print("Power Up layout: \(cards) cards, \(windows.count) sizes, \(checks) measurements, \(failures) overflows")
        if failures > 0 { exit(1) }
    }
}
