import Foundation
import AVFoundation
import Combine

/// Pure voice-activity end detector so a child does not have to stare at a long
/// countdown after finishing a sentence (PBK-034).
struct SpeechEndDetector {
    var speechThreshold: Double = 0.012
    var warmupSeconds: TimeInterval = 0.18
    var minSpeechSeconds: TimeInterval = 0.22
    var silenceAfterSpeech: TimeInterval = 1.85
    var minRecordingSeconds: TimeInterval = 1.5

    private(set) var elapsed: TimeInterval = 0
    private(set) var speechDuration: TimeInterval = 0
    private(set) var trailingSilence: TimeInterval = 0
    var heardSpeech: Bool { speechDuration >= minSpeechSeconds }

    mutating func reset() {
        elapsed = 0
        speechDuration = 0
        trailingSilence = 0
    }

    /// Returns true once the child has spoken and then paused continuously.
    mutating func observe(rms: Double, duration: TimeInterval) -> Bool {
        guard duration > 0 else { return false }
        elapsed += duration
        guard elapsed > warmupSeconds else { return false }
        if rms >= speechThreshold {
            speechDuration += duration
            trailingSilence = 0
            return false
        }
        if heardSpeech {
            trailingSilence += duration
            return elapsed >= minRecordingSeconds && trailingSilence >= silenceAfterSpeech
        }
        return false
    }
}

/// Streams 24 kHz mono Int16 PCM chunks from local TeacherSpeech without waiting
/// for full-utterance synthesis (PBK-033).
@MainActor protocol StreamPCMPlaying: AnyObject {
    func begin() throws
    func enqueue(_ pcm: Data)
    func finish() async throws
    func stop()
}

@MainActor final class NativeStreamPCMPlayer: StreamPCMPlaying {
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24000, channels: 1, interleaved: false)!
    private var generation = UUID()
    private var pending = 0
    private var ended = false
    private var continuation: CheckedContinuation<Void, Error>?

    func begin() throws {
        stop()
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.prepare()
        try engine.start()
        player.play()
        self.engine = engine
        self.player = player
        self.pending = 0
        self.ended = false
    }

    func enqueue(_ pcm: Data) {
        guard let player, pcm.count >= 2,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(pcm.count / 2)),
              let samples = buffer.floatChannelData?[0] else { return }
        let frameCount = pcm.count / 2
        buffer.frameLength = AVAudioFrameCount(frameCount)
        pcm.withUnsafeBytes { raw in
            guard let ptr = raw.bindMemory(to: Int16.self).baseAddress else { return }
            for i in 0..<frameCount {
                samples[i] = Float(Int16(littleEndian: ptr[i])) / 32768.0
            }
        }
        pending += 1
        let captured = generation
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.generation == captured else { return }
                self.pending = max(0, self.pending - 1)
                if self.pending == 0 && self.ended {
                    let waiter = self.continuation
                    self.continuation = nil
                    waiter?.resume(returning: ())
                }
            }
        }
        if !player.isPlaying { player.play() }
    }

    func finish() async throws {
        ended = true
        if pending == 0 {
            teardownAudio()
            return
        }
        let captured = generation
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                if self.generation != captured {
                    cont.resume(throwing: CancellationError())
                } else if self.pending == 0 {
                    cont.resume(returning: ())
                } else {
                    self.continuation = cont
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                guard let self, self.generation == captured else { return }
                self.stop()
            }
        }
        if generation == captured { teardownAudio() }
    }

    func stop() {
        generation = UUID()
        let waiter = continuation
        continuation = nil
        teardownAudio()
        waiter?.resume(throwing: CancellationError())
    }

    private func teardownAudio() {
        player?.stop()
        engine?.stop()
        player = nil
        engine = nil
        pending = 0
        ended = false
    }
}

final class RecordingBuffer {
    private let lock = NSLock()
    private var bytes = Data()
    private var sampleRate: UInt32 = 48000
    private var peak: Float = 0

    func configure(rate: Double) {
        lock.lock(); defer { lock.unlock() }
        bytes.removeAll(keepingCapacity: false)
        sampleRate = UInt32(max(8000, rate.rounded()))
        peak = 0
    }

    /// Appends mono float samples and returns the chunk's RMS energy and duration.
    @discardableResult
    func append(_ buffer: AVAudioPCMBuffer) -> (rms: Double, duration: TimeInterval) {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return (0, 0) }
        let count = Int(buffer.frameLength)
        var chunk = Data(capacity: count * 2)
        var sumSq: Double = 0
        var localPeak: Float = 0
        for index in 0..<count {
            let s = max(-1, min(1, samples[index]))
            let absS = abs(s)
            if absS > localPeak { localPeak = absS }
            sumSq += Double(s) * Double(s)
            var value = Int16(s * 32767).littleEndian
            withUnsafeBytes(of: &value) { chunk.append(contentsOf: $0) }
        }
        let rms = sqrt(sumSq / Double(count))
        let duration = Double(count) / max(1, buffer.format.sampleRate)
        lock.lock(); defer { lock.unlock() }
        if localPeak > peak { peak = localPeak }
        if bytes.count + chunk.count <= 7_900_000 { bytes.append(chunk) }
        return (rms, duration)
    }

    func wav() -> Data {
        lock.lock(); defer { lock.unlock() }
        let pcm = Self.normalizeQuietVoice(bytes, peak: peak)
        let data = Self.wrapWAV(pcm: pcm, sampleRate: sampleRate)
        bytes.removeAll(keepingCapacity: false)
        peak = 0
        return data
    }

    func clear() {
        lock.lock(); defer { lock.unlock() }
        bytes.removeAll(keepingCapacity: false)
        peak = 0
    }

    /// Softly boosts quiet child voices (e.g. sitting back from a MacBook mic)
    /// without amplifying near-silent room noise (PBK-034).
    static func normalizeQuietVoice(_ pcm: Data, peak: Float) -> Data {
        guard pcm.count >= 2, peak >= 0.014, peak < 0.38 else { return pcm }
        let gain = min(4.5, 0.65 / peak)
        guard gain > 1.15 else { return pcm }
        var out = Data(count: pcm.count)
        let sampleCount = pcm.count / 2
        pcm.withUnsafeBytes { srcRaw in
            out.withUnsafeMutableBytes { dstRaw in
                guard let src = srcRaw.bindMemory(to: Int16.self).baseAddress,
                      let dst = dstRaw.bindMemory(to: Int16.self).baseAddress else { return }
                for i in 0..<sampleCount {
                    let scaled = Float(Int16(littleEndian: src[i])) * gain
                    let clamped = Int16(max(-32767, min(32767, scaled.rounded())))
                    dst[i] = clamped.littleEndian
                }
            }
        }
        return out
    }

    static func wrapWAV(pcm: Data, sampleRate: UInt32 = 48000) -> Data {
        var data = Data()
        func str(_ s: String) { data.append(Data(s.utf8)) }
        func u16(_ n: UInt16) { var n = n.littleEndian; withUnsafeBytes(of: &n) { data.append(contentsOf: $0) } }
        func u32(_ n: UInt32) { var n = n.littleEndian; withUnsafeBytes(of: &n) { data.append(contentsOf: $0) } }
        str("RIFF"); u32(UInt32(pcm.count + 36)); str("WAVEfmt "); u32(16); u16(1); u16(1)
        u32(sampleRate); u32(sampleRate * 2); u16(2); u16(16); str("data"); u32(UInt32(pcm.count))
        data.append(pcm)
        return data
    }

    /// Inspects real RIFF WAV payloads so pure-silence captures are caught before
    /// ASR and do not enable meaningless replay. Non-WAV unit fixtures stay valid.
    static func hasAudibleSpeech(in data: Data) -> Bool {
        guard data.count > 100 else { return false }
        guard data.count >= 46,
              data[data.startIndex] == 0x52, data[data.startIndex + 1] == 0x49,
              data[data.startIndex + 2] == 0x46, data[data.startIndex + 3] == 0x46 else {
            return true
        }
        let payload = data.dropFirst(44)
        let samples = payload.count / 2
        guard samples > 0 else { return false }
        var peak: Int32 = 0
        var sumSq: Double = 0
        payload.withUnsafeBytes { raw in
            guard let ptr = raw.bindMemory(to: Int16.self).baseAddress else { return }
            let strideStep = max(1, samples / 16000)
            var counted = 0
            var i = 0
            while i < samples {
                let v = abs(Int32(Int16(littleEndian: ptr[i])))
                if v > peak { peak = v }
                let norm = Double(v) / 32768.0
                sumSq += norm * norm
                counted += 1
                i += strideStep
            }
            if counted > 0 { sumSq /= Double(counted) }
        }
        let rms = sqrt(sumSq)
        return peak >= 320 || rms >= 0.0045
    }
}
@MainActor final class NativeVoice: NSObject, ObservableObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    @Published var recording = false
    @Published var recordingLevel: Double = 0
    @Published var speaking = false
    @Published var preparing = false
    @Published var backendStatus = "macOS 系统声音"
    @Published var voiceNotice = ""
    var cloudSpeech: (@MainActor (String) async throws -> Data)?
    var teacherSpeech:TeacherSpeech?
    var onRecordingLevel: ((Double) -> Void)?
    private var style="shimmer"
    private var local: LocalTTSClient?
    private var backend = "auto"
    private var speechTask: Task<Void, Never>?
    private var player: AVAudioPlayer?
    private var playback: CheckedContinuation<Void, Error>?
    private var speechGeneration = UUID()
    private let synthesizer: AVSpeechSynthesizer
    private let streamPlayer: StreamPCMPlaying
    private var currentUtterance: AVSpeechUtterance?
    private var engine: AVAudioEngine?
    private let buffer = RecordingBuffer()
    private var endDetector = SpeechEndDetector()
    private var recordingGeneration = UUID()
    private var timer: Task<Void, Never>?
    private var onReady: ((Data) -> Void)?
    init(synthesizer: AVSpeechSynthesizer = AVSpeechSynthesizer(), streamPlayer: StreamPCMPlaying? = nil) {
        self.synthesizer = synthesizer
        self.streamPlayer = streamPlayer ?? NativeStreamPCMPlayer()
        super.init()
        synthesizer.delegate = self
    }
    func configure(backend: String, warm: Bool = false, style:String="shimmer") {
        self.backend = backend;self.style=style
        if backend == "system" { local?.shutdown(); local = nil }
        if backend != "system", let root = LocalTTSClient.discover(), let resources = Bundle.main.resourceURL {
            if local?.engineRoot != root || local?.resources != resources {
                local?.shutdown()
                let client = LocalTTSClient(engineRoot: root, resources: resources)
                client.onStatus = { [weak self] status in self?.backendStatus = status }
                local = client
            }
            if local?.ready != true { backendStatus = "本地 F5 可用，正在等待预热" }
            if warm { do { try local?.start() } catch { backendStatus = "本地 F5 未能启动，使用系统优质声音" } }
        } else { local?.shutdown(); local = nil; backendStatus = backend == "local-f5" ? "本机未找到 F5 模型，使用系统优质声音" : "macOS 系统优质声音" }
        if backend != "system" && backend != "local-f5" && cloudSpeech != nil { backendStatus = VoiceStyle.title(style) + " · 云端声音" }
        if backend=="auto",VoiceStyle.speaker(style) != nil {
            backendStatus = teacherSpeech != nil ? VoiceStyle.title(style)+" · 本机中文声音" : VoiceStyle.title(style)+" · 本机中文声音未就绪"
        }
    }
    func speak(_ text: String, forBookGuide: Bool = false) {
        stopSpeaking()
        voiceNotice = ""
        if backend=="auto",let speaker=VoiceStyle.speaker(style) {
            guard let teacherSpeech else {
                if forBookGuide { systemSpeak(text) }
                else { voiceNotice = "中文声音还没准备好，请重新打开应用。" }
                return
            }
            let captured = speechGeneration; preparing = true
            speechTask = Task { [weak self] in
                guard let self else { return }
                var startedStream = false
                var receivedBytes = 0
                var streamBeginError: Error?
                do {
                    try await teacherSpeech.speak(text, speaker: speaker) { [weak self] chunk in
                        guard let self, self.speechGeneration == captured, streamBeginError == nil, chunk.count >= 2 else { return }
                        if !startedStream {
                            do {
                                try self.streamPlayer.begin()
                                startedStream = true
                                // Keep the active reading target through the first audio chunk.
                                self.speaking = true
                                self.preparing = false
                            } catch {
                                streamBeginError = error
                                return
                            }
                        }
                        receivedBytes += chunk.count
                        self.streamPlayer.enqueue(chunk)
                    }
                    try Task.checkCancellation(); guard captured == self.speechGeneration else { return }
                    if let streamBeginError { throw streamBeginError }
                    guard receivedBytes > 0 else { throw PartnerError.message("这句话的中文声音没有生成好，请再试一次。") }
                    if startedStream { try await self.streamPlayer.finish() }
                    if captured == self.speechGeneration { self.preparing = false; self.speaking = false }
                } catch {
                    guard captured == self.speechGeneration else { return }
                    if startedStream { self.streamPlayer.stop() }
                    self.preparing = false; self.speaking = false
                    if !(error is CancellationError) { self.voiceNotice = error.localizedDescription }
                }
            }
            return
        }
        if backend != "system", (backend != "local-f5" && cloudSpeech != nil) || local != nil {
            let useCloud = backend != "local-f5" && cloudSpeech != nil
            let cloud = cloudSpeech, local = local
            let captured = speechGeneration
            preparing = true
            speechTask = Task {
                do {
                    for chunk in SpeechSegments.requests(text,cloud:useCloud) {
                        try Task.checkCancellation(); guard captured == speechGeneration else { return }
                        preparing = true
                        let data: Data
                        if useCloud, let cloud { data = try await cloud(chunk) }
                        else if let local { data = try await local.synthesize(chunk) }
                        else { throw PartnerError.message("声音暂时没有准备好。") }
                        try Task.checkCancellation(); guard captured == speechGeneration else { return }
                        try await play(data,generation:captured)
                    }
                    if captured == speechGeneration { speaking = false; preparing = false }
                } catch {
                    guard captured == speechGeneration else { return }
                    if error is CancellationError { preparing = false; speaking = false; return }
                    voiceNotice = error.localizedDescription
                    systemSpeak(text)
                }
            }
            return
        }
        systemSpeak(text)
    }
    private func play(_ data:Data,generation:UUID) async throws {
        try Task.checkCancellation();guard generation==speechGeneration else{throw CancellationError()}
        speaking=true;preparing=false
        let audio=try AVAudioPlayer(data:data);audio.delegate=self;player=audio
        try await withCheckedThrowingContinuation { (continuation:CheckedContinuation<Void,Error>) in
            playback=continuation
            if !audio.play() {playback=nil;continuation.resume(throwing:PartnerError.message("这段声音暂时无法播放。"))}
        }
    }
    private func systemSpeak(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "zh-CN" }.sorted { $0.quality.rawValue > $1.quality.rawValue }
        utterance.voice = voices.first ?? AVSpeechSynthesisVoice(language: "zh-CN")
        utterance.rate = 0.47; utterance.pitchMultiplier = 1.03
        currentUtterance = utterance
        speaking = true; preparing = false
        synthesizer.speak(utterance)
    }
    func stopSpeaking() {
        speechGeneration = UUID(); speechTask?.cancel(); speechTask = nil; local?.cancelPending()
        streamPlayer.stop()
        player?.stop(); player = nil; playback?.resume(throwing: CancellationError()); playback = nil
        currentUtterance = nil
        synthesizer.stopSpeaking(at: .immediate); speaking = false; preparing = false
    }
    func shutdown() { stopSpeaking(); cancelRecording(); local?.shutdown() }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) { Task { @MainActor in guard self.player === player else { return }; self.playback?.resume(returning: ()); self.playback = nil } }
    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) { Task { @MainActor in guard self.player === player else { return }; self.playback?.resume(throwing: PartnerError.message("本地声音播放暂时中断。")); self.playback = nil } }
    private func finishSystemSpeech(_ utterance: AVSpeechUtterance) {
        guard utterance === currentUtterance else { return }
        currentUtterance = nil
        speaking = false
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { Task { @MainActor in self.finishSystemSpeech(utterance) } }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) { Task { @MainActor in self.finishSystemSpeech(utterance) } }
    func startRecording(onReady: @escaping (Data) -> Void) async throws {
        cancelRecording(); stopSpeaking()
        let allowed = await MicrophoneAuthorization.shared.obtain()
        try Task.checkCancellation()
        guard allowed else { throw PartnerError.message("麦克风还没有打开。可以在系统设置 → 隐私与安全性 → 麦克风中允许“小小故事屋”，也可以先用文字聊聊。") }
        let engine = AVAudioEngine(), input = engine.inputNode, format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw PartnerError.message("暂时没有找到可用的麦克风。") }
        buffer.configure(rate: format.sampleRate)
        endDetector.reset()
        let generation = UUID()
        recordingGeneration = generation
        let capture = buffer
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] pcm, _ in
            let stats = capture.append(pcm)
            let level = min(1.0, stats.rms * 6.0)
            Task { @MainActor [weak self] in
                guard let self, self.recording, self.recordingGeneration == generation else { return }
                self.recordingLevel = level
                self.onRecordingLevel?(level)
                if self.endDetector.observe(rms: stats.rms, duration: stats.duration) {
                    self.finishRecording()
                }
            }
        }
        do { engine.prepare(); try engine.start() } catch { input.removeTap(onBus: 0); buffer.clear(); throw PartnerError.message("麦克风暂时没有准备好，请检查输入设备。") }
        self.engine = engine; self.onReady = onReady; recording = true; recordingLevel = 0
        timer = Task { try? await Task.sleep(nanoseconds: 45_000_000_000); if !Task.isCancelled { finishRecording() } }
    }
    func finishRecording() {
        guard recording else { return }
        recordingGeneration = UUID()
        timer?.cancel(); timer = nil
        engine?.inputNode.removeTap(onBus: 0); engine?.stop(); engine = nil; recording = false
        recordingLevel = 0; onRecordingLevel?(0)
        let result = buffer.wav(), callback = onReady; onReady = nil
        callback?(result)
    }
    func cancelRecording() {
        recordingGeneration = UUID()
        timer?.cancel(); timer = nil; onReady = nil
        if recording { engine?.inputNode.removeTap(onBus: 0) }
        engine?.stop(); engine = nil; recording = false; recordingLevel = 0; onRecordingLevel?(0); buffer.clear()
    }
}
