import AVFoundation
import Speech

final class VoiceBridge {
    private var token: String?
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var tapInstalled = false
    private var timer: Timer?
    private var stopAnalyzer: (() -> Void)?
    private var cancelAnalyzer: (() -> Void)?
    private var preparing: Task<Void, Never>?
    private var ending = false
    private var speaking = false
    private var lastHypothesis: TimeInterval = 0
    private func activity(_ id: String, _ value: Bool) {
        guard token == id, !ending, speaking != value else { return }
        speaking = value
        emit(["token": id, "speaking": value])
    }
    private func started(_ id: String, _ seconds: TimeInterval) {
        emit(["token": id, "ready": true])
        timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.stop(id) }
    }
    private let emit: ([String: Any]) -> Void
    init(emit: @escaping ([String: Any]) -> Void) { self.emit = emit }
    func start(_ id: String, remainingMs: Int, longForm: Bool, completion: @escaping (Bool) -> Void) {
        guard token == nil else { completion(false); return }
        token = id
        ending = false
        speaking = false
        lastHypothesis = 0
        let seconds = Double(max(1, min(remainingMs, longForm ? 300000 : 60000))) / 1000
        SFSpeechRecognizer.requestAuthorization { [weak self] auth in
            DispatchQueue.main.async {
                guard let self, self.token == id else { completion(false); return }
                guard auth == .authorized else { self.finish(id, error: true); completion(false); return }
                AVAudioSession.sharedInstance().requestRecordPermission { allowed in
                    DispatchQueue.main.async {
                        guard self.token == id else { completion(false); return }
                        guard allowed else { self.finish(id, error: true); completion(false); return }
                        self.preparing = Task { @MainActor [weak self] in
                            guard let self, self.token == id else { completion(false); return }
                            if longForm, #available(iOS 26.0, *), let analyzer = await VoiceAnalyzer.available() {
                                guard self.token == id else { completion(false); return }
                                self.cancelAnalyzer = { analyzer.cancel() }
                                do {
                                    try await analyzer.prepare()
                                    guard self.token == id else { analyzer.cancel(); completion(false); return }
                                    try self.listenLong(id, analyzer: analyzer)
                                    self.started(id, seconds)
                                    completion(true)
                                    return
                                } catch {
                                    guard self.token == id else { completion(false); return }
                                    self.releaseAudio()
                                }
                            }
                            guard self.token == id else { completion(false); return }
                            do {
                                try self.listen(id)
                                self.started(id, min(seconds, 60))
                                completion(true)
                            } catch { self.finish(id, error: true); completion(false) }
                        }
                    }
                }
            }
        }
    }
    @available(iOS 26.0, *)
    private func listenLong(_ id: String, analyzer: VoiceAnalyzer) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: [])
        try session.setActive(true)
        let engine = AVAudioEngine()
        self.engine = engine
        stopAnalyzer = { analyzer.stop() }
        try analyzer.install(engine.inputNode, text: { [weak self, weak analyzer] words, final in
            guard let self, self.token == id, analyzer != nil, self.stopAnalyzer != nil else { return }
            self.emit(["token": id, "text": words, "final": final])
        }, speech: { [weak self] value in
            if self?.stopAnalyzer != nil { self?.activity(id, value) }
        }, ended: { [weak self] error in
            if self?.stopAnalyzer != nil { self?.finish(id, error: error) }
        })
        tapInstalled = true
        engine.prepare()
        try engine.start()
    }
    private func listen(_ id: String) throws {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ja-JP")), recognizer.isAvailable else { throw LegacyReadError.invalid }
        self.recognizer = recognizer
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: [])
        try session.setActive(true)
        let engine = AVAudioEngine()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        self.engine = engine; self.request = request
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw LegacyReadError.invalid }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            request.append(buffer)
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            var energy: Float = 0
            for i in 0..<Int(buffer.frameLength) { energy += samples[i] * samples[i] }
            let audible = energy / Float(buffer.frameLength) > 0.00008
            DispatchQueue.main.async {
                guard let self, self.token == id else { return }
                self.activity(id, audible && ProcessInfo.processInfo.systemUptime - self.lastHypothesis < 0.8)
            }
        }
        tapInstalled = true
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, self.token == id else { return }
                if let result {
                    self.lastHypothesis = ProcessInfo.processInfo.systemUptime
                    self.emit(["token": id, "text": result.bestTranscription.formattedString, "final": result.isFinal])
                    if result.isFinal { self.finish(id); return }
                }
                if error != nil { self.finish(id, error: true) }
            }
        }
        engine.prepare()
        try engine.start()
    }
    func stop(_ id: String) {
        guard token == id, !ending else { return }
        guard engine != nil else { finish(id); return }
        ending = true
        emit(["token": id, "ending": true])
        engine?.stop()
        removeTap()
        request?.endAudio()
        stopAnalyzer?()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 4.5, repeats: false) { [weak self] _ in self?.finish(id) }
    }
    private func removeTap() {
        if tapInstalled { engine?.inputNode.removeTap(onBus: 0); tapInstalled = false }
    }
    private func releaseAudio() {
        engine?.stop()
        removeTap()
        engine = nil
        stopAnalyzer = nil
        cancelAnalyzer?()
        cancelAnalyzer = nil
    }
    func cancel(_ id: String) { guard token == id else { return }; finish(id) }
    func interrupt() { if let id = token { finish(id, error: true) } }
    private func finish(_ id: String, error: Bool = false) {
        guard token == id else { return }
        token = nil
        timer?.invalidate(); timer = nil
        preparing?.cancel()
        preparing = nil
        releaseAudio()
        request?.endAudio(); request = nil
        task?.cancel(); task = nil; recognizer = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        emit(["token": id, "done": true, "error": error])
    }
}

// No file, model download, or replay. Only use an installed Japanese model.
@available(iOS 26.0, *)
private final class VoiceAnalyzer {
    private let analyzer: SpeechAnalyzer
    private let transcriber: SpeechTranscriber
    private let detector: SpeechDetector
    private let format: AVAudioFormat
    private let stream = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingOldest(120))
    private var reader: Task<Void, Never>?
    private var activity: Task<Void, Never>?
    private var finishing: Task<Void, Never>?

    static func available() async -> VoiceAnalyzer? {
        guard SpeechTranscriber.isAvailable,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "ja-JP")),
              await SpeechTranscriber.installedLocales.contains(locale) else { return nil }
        let text = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        let detector = SpeechDetector(detectionOptions: .init(sensitivityLevel: .medium), reportResults: true)
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [text, detector]) else { return nil }
        return VoiceAnalyzer(text, detector, format)
    }

    private init(_ text: SpeechTranscriber, _ detector: SpeechDetector, _ format: AVAudioFormat) {
        transcriber = text
        self.detector = detector
        self.format = format
        analyzer = SpeechAnalyzer(modules: [text, detector])
    }

    func prepare() async throws {
        try await analyzer.start(inputSequence: stream.stream)
    }

    func install(_ input: AVAudioInputNode, text: @escaping (String, Bool) -> Void,
                 speech: @escaping (Bool) -> Void, ended: @escaping (Bool) -> Void) throws {
        let source = input.outputFormat(forBus: 0)
        guard source.sampleRate > 0, source.channelCount > 0,
              let converter = AVAudioConverter(from: source, to: format) else { throw LegacyReadError.invalid }
        let sink = stream.continuation
        let output = format
        // The tap owns conversion. Do not pass the engine's reusable memory
        // to the asynchronous consumer or silently drop a full queue.
        input.installTap(onBus: 0, bufferSize: 2048, format: source) { buffer, _ in
            let capacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * output.sampleRate / source.sampleRate)) + 32
            guard let converted = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else {
                DispatchQueue.main.async { ended(true) }
                return
            }
            var supplied = false
            let state = converter.convert(to: converted, error: nil) { _, status in
                if supplied { status.pointee = .noDataNow; return nil }
                supplied = true
                status.pointee = .haveData
                return buffer
            }
            if state == .error { DispatchQueue.main.async { ended(true) }; return }
            if converted.frameLength > 0, case .dropped = sink.yield(AnalyzerInput(buffer: converted)) {
                DispatchQueue.main.async { ended(true) }
            }
        }
        reader = Task { @MainActor [transcriber] in
            var committed = ""
            var preview = ""
            do {
                for try await result in transcriber.results {
                    if Task.isCancelled { return }
                    let words = String(result.text.characters)
                    if words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
                    if result.isFinal {
                        committed += words
                        preview = ""
                    } else {
                        preview = words
                    }
                    text(committed + preview, result.isFinal)
                }
                if !Task.isCancelled { ended(false) }
            } catch {
                if !Task.isCancelled { ended(true) }
            }
        }
        activity = Task { @MainActor [detector] in
            do {
                for try await result in detector.results {
                    if Task.isCancelled { return }
                    speech(result.speechDetected)
                }
            } catch { speech(false) }
        }
    }

    func stop() {
        stream.continuation.finish()
        finishing = Task { [analyzer] in
            do { try await analyzer.finalizeAndFinishThroughEndOfInput() }
            catch { await analyzer.cancelAndFinishNow() }
        }
    }

    func cancel() {
        stream.continuation.finish()
        reader?.cancel()
        activity?.cancel()
        finishing?.cancel()
        Task { [analyzer] in await analyzer.cancelAndFinishNow() }
    }
}
