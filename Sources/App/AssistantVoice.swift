import AVFoundation
import Speech

@MainActor
final class AssistantVoice: NSObject, AVSpeechSynthesizerDelegate {
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private let engine = AVAudioEngine()
    private let synthesizer = AVSpeechSynthesizer()
    private var recognition: SFSpeechRecognitionTask?
    private var timeout: Task<Void, Never>?
    private var generation = UUID()
    private var lastText = ""
    private var utterance: AVSpeechUtterance?
    private var speakingFinished: (() -> Void)?
    private var hasTap = false
    var onPartial: ((String) -> Void)?
    var onTurn: ((String) -> Void)?
    var onError: ((String) -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func authorize() async -> Bool {
        guard await AVCaptureDevice.requestAccess(for: .audio) else { return false }
        return await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { @Sendable status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    func listen() {
        stopListening()
        guard let recognizer, recognizer.isAvailable else {
            onError?("中文语音识别暂不可用。")
            return
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        request.contextualStrings = ["看山", "知乎", "Markdown", "纯文本", "确认保存", "结束对话"]
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            onError?("找不到可用的麦克风。")
            return
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { @Sendable buffer, _ in
            request.append(buffer)
        }
        hasTap = true
        do {
            engine.prepare()
            try engine.start()
        } catch {
            stopListening()
            onError?("麦克风启动失败。")
            return
        }
        let id = generation
        recognition = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor [weak self] in
                self?.receive(text, isFinal: isFinal, failed: failed, generation: id)
            }
        }
        scheduleTimeout(seconds: 45, generation: id)
    }

    private func receive(_ text: String?, isFinal: Bool, failed: Bool, generation id: UUID) {
        guard id == generation else { return }
        if let text, !text.isEmpty, text != lastText {
            lastText = text
            onPartial?(text)
            scheduleTimeout(seconds: 1.65, generation: id)
        }
        if isFinal, !lastText.isEmpty {
            submit()
        } else if failed {
            stopListening()
            onError?("语音识别中断。可以重新开口或输入文字。")
        }
    }

    private func scheduleTimeout(seconds: Double, generation id: UUID) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard let self, self.generation == id else { return }
            if self.lastText.isEmpty {
                self.stopListening()
                self.onError?("暂未听到语音。点击继续聆听可恢复会话。")
            } else {
                self.submit()
            }
        }
    }

    private func submit() {
        let text = lastText
        stopListening()
        onTurn?(text)
    }

    func stopListening() {
        generation = UUID()
        timeout?.cancel()
        timeout = nil
        engine.stop()
        if hasTap {
            engine.inputNode.removeTap(onBus: 0)
            hasTap = false
        }
        recognition?.cancel()
        recognition = nil
        lastText = ""
    }

    func speak(_ text: String, completion: @escaping () -> Void) {
        stopListening()
        stopSpeaking()
        let message = AVSpeechUtterance(string: text)
        message.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        utterance = message
        speakingFinished = completion
        synthesizer.speak(message)
    }

    func stopSpeaking() {
        utterance = nil
        speakingFinished = nil
        synthesizer.stopSpeaking(at: .immediate)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, self.utterance.map(ObjectIdentifier.init) == id else { return }
            let completion = self.speakingFinished
            self.utterance = nil
            self.speakingFinished = nil
            completion?()
        }
    }
}
