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
        engine.startLocalRecording = { ready in ready(RealtimeNarrator.wave(Data(repeating: 0, count: 2048))) }
        let screen = PowerUpUnitStageView(model: model, engine: engine)
        let windows = [CGSize(width: 1000, height: 600), CGSize(width: 1440, height: 600),
                       CGSize(width: 1060, height: 720), CGSize(width: 1120, height: 700),
                       CGSize(width: 1000, height: 840), CGSize(width: 1440, height: 840)]
        var checks = 0, failures = 0, cards = 0
        guard let manifest = engine.manifest, !manifest.availableUnits.isEmpty else {
            throw PartnerError.message("No imported course")
        }
        for summary in manifest.availableUnits {
            guard engine.openUnit(summary), let unit = engine.activeUnit else { throw PartnerError.message(summary.id) }
            for (i, lesson) in unit.lessons.enumerated() {
                engine.selectLesson(i)
                for (j, card) in lesson.cards.enumerated() {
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
                    func recorded(_ text: String, _ key: String) async throws {
                        engine.toggleSpeakingRecording(expectedText: text, trackingID: key)
                        for _ in 0..<200 where engine.recording || engine.evaluatingSpeech {
                            try await Task.sleep(nanoseconds: 1_000_000)
                        }
                        guard engine.speechResult != nil, engine.recordedAudioData != nil else {
                            throw PartnerError.message("No simulated recording: \(key)")
                        }
                        measure("recorded-\(key)")
                    }
                    measure("initial")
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
                    if card.activityMode == "multiPick" {
                        _ = engine.submitMultiPick()
                        measure("feedback")
                    }
                    for (k, line) in (card.speakingPromptsEn ?? []).enumerated() {
                        engine.selectSubItem(k)
                        measure("prompt-\(k)")
                        try await recorded(line, "\(card.id)-p\(k)")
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
                        try await recorded(item.sentenceEn, item.id)
                    }
                }
            }
        }
        print("Power Up layout: \(cards) cards, \(windows.count) sizes, \(checks) measurements, \(failures) overflows")
        if failures > 0 { exit(1) }
    }
}
