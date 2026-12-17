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
    private let emit: ([String: Any]) -> Void
    init(emit: @escaping ([String: Any]) -> Void) { self.emit = emit }
    func start(_ id: String, completion: @escaping (Bool) -> Void) {
        guard token == nil else { completion(false); return }
        token = id
        SFSpeechRecognizer.requestAuthorization { [weak self] auth in
            DispatchQueue.main.async {
                guard let self, self.token == id else { completion(false); return }
                guard auth == .authorized else { self.finish(id, error: true); completion(false); return }
                AVAudioSession.sharedInstance().requestRecordPermission { allowed in
                    DispatchQueue.main.async {
                        guard self.token == id else { completion(false); return }
                        guard allowed else { self.finish(id, error: true); completion(false); return }
                        do { try self.listen(id); completion(true) }
                        catch { self.finish(id, error: true); completion(false) }
                    }
                }
            }
        }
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
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
        tapInstalled = true
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, self.token == id else { return }
                if let result {
                    self.emit(["token": id, "text": result.bestTranscription.formattedString, "final": result.isFinal])
                    if result.isFinal { self.finish(id); return }
                }
                if error != nil { self.finish(id, error: true) }
            }
        }
        engine.prepare()
        try engine.start()
        emit(["token": id, "ready": true])
        timer = Timer.scheduledTimer(withTimeInterval: 55, repeats: false) { [weak self] _ in self?.stop(id) }
    }
    func stop(_ id: String) {
        guard token == id else { return }
        guard let request else { finish(id); return } // permission still pending
        engine?.stop(); request.endAudio()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in self?.finish(id) }
    }
    func cancel(_ id: String) { guard token == id else { return }; finish(id) }
    func interrupt() { if let id = token { finish(id, error: true) } }
    private func finish(_ id: String, error: Bool = false) {
        guard token == id else { return }
        token = nil
        timer?.invalidate(); timer = nil
        engine?.stop()
        if tapInstalled { engine?.inputNode.removeTap(onBus: 0); tapInstalled = false }
        engine = nil
        request?.endAudio(); request = nil
        task?.cancel(); task = nil; recognizer = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        emit(["token": id, "done": true, "error": error])
    }
}
