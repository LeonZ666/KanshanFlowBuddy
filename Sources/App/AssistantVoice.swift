import AVFoundation
import Speech

@MainActor
final class AssistantVoice: NSObject, AVSpeechSynthesizerDelegate {
    private enum CaptureMode {
        case conversation
        case interruption(spoken: String)
    }

    // The request is configured before capture and appended to exclusively by
    // the audio tap. The recognition service owns consumption of its buffers.
    private struct AudioCaptureRequest: @unchecked Sendable {
        let value: SFSpeechAudioBufferRecognitionRequest
    }

    // The renderer's buffer is copied before crossing its callback queue.
    private struct RenderedBuffer: @unchecked Sendable {
        let value: AVAudioPCMBuffer

        nonisolated init?(copying input: AVAudioPCMBuffer) {
            guard let output = AVAudioPCMBuffer(pcmFormat: input.format, frameCapacity: input.frameLength) else {
                return nil
            }
            output.frameLength = input.frameLength
            let source = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input.audioBufferList))
            let destination = UnsafeMutableAudioBufferListPointer(output.mutableAudioBufferList)
            guard source.count == destination.count else { return nil }
            for index in source.indices {
                guard let from = source[index].mData, let to = destination[index].mData else { return nil }
                to.copyMemory(from: from, byteCount: Int(source[index].mDataByteSize))
            }
            value = output
        }
    }

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let synthesizer = AVSpeechSynthesizer()
    private var recognition: SFSpeechRecognitionTask?
    private var timeout: Task<Void, Never>?
    private var generation = UUID()
    private var lastText = ""
    private var utterance: AVSpeechUtterance?
    private var speakingFinished: (() -> Void)?
    private var renderTask: Task<Void, Never>?
    private var renderDeadline: Task<Void, Never>?
    private var bufferedSpeech = false
    private var queuedBuffers = 0
    private var synthesisFinished = false
    private var hasTap = false
    private let hasAudioInputDevice: @MainActor () -> Bool
    private let hasValidInputFormats: @MainActor (AVAudioInputNode) -> Bool
    var onPartial: ((String) -> Void)?
    var onTurn: ((String) -> Void)?
    var onError: ((String) -> Void)?

    init(
        hasAudioInputDevice: @escaping @MainActor () -> Bool = { AVCaptureDevice.default(for: .audio) != nil },
        hasValidInputFormats: @escaping @MainActor (AVAudioInputNode) -> Bool = { input in
            AssistantVoice.isValidAudioFormat(input.inputFormat(forBus: 0))
                && AssistantVoice.isValidAudioFormat(input.outputFormat(forBus: 0))
        }
    ) {
        self.hasAudioInputDevice = hasAudioInputDevice
        self.hasValidInputFormats = hasValidInputFormats
        super.init()
        synthesizer.delegate = self
        engine.attach(player)
    }

    static func isValidAudioFormat(_ format: AVAudioFormat) -> Bool {
        format.sampleRate > 0 && format.channelCount > 0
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
        guard beginCapture(recognizer, mode: .conversation) else {
            return
        }
        scheduleTimeout(seconds: 45, generation: generation)
    }

    func validateAudioInputForCapture() -> Bool {
        guard hasAudioInputDevice() else { return false }
        let input = engine.inputNode
        return Self.isValidAudioFormat(input.inputFormat(forBus: 0))
            && Self.isValidAudioFormat(input.outputFormat(forBus: 0))
            && hasValidInputFormats(input)
    }

    private func beginCapture(_ recognizer: SFSpeechRecognizer, mode: CaptureMode) -> Bool {
        guard validateAudioInputForCapture() else {
            if case .conversation = mode {
                onError?("未检测到可用的麦克风输入设备，请检查音频输入后重试")
            }
            return false
        }

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        switch mode {
        case .conversation:
            request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
            request.contextualStrings = ["看山", "知乎", "Markdown", "纯文本", "确认保存", "结束对话"]
        case .interruption:
            guard recognizer.supportsOnDeviceRecognition else { return false }
            request.requiresOnDeviceRecognition = true
            request.contextualStrings = Self.interruptionPhrases
        }

        let capture = AudioCaptureRequest(value: request)
        var tapError: NSError?
        let installed = KFBInstallAudioTapSafely(input, 0, 1024, format, { @Sendable buffer, _ in
            capture.value.append(buffer)
        }, &tapError)
        guard installed else {
            if case .conversation = mode {
                onError?("找不到可用的麦克风，或麦克风启动失败。")
            }
            return false
        }
        hasTap = true
        do {
            engine.prepare()
            try engine.start()
        } catch {
            stopListening()
            if case .conversation = mode {
                onError?("找不到可用的麦克风，或麦克风启动失败。")
            }
            return false
        }

        let id = generation
        recognition = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor [weak self] in
                guard let self, id == self.generation else { return }
                switch mode {
                case .conversation:
                    self.receive(text, isFinal: isFinal, failed: failed, generation: id)
                case let .interruption(spoken):
                    self.receiveInterruption(text, spoken: spoken, isFinal: isFinal, failed: failed, generation: id)
                }
            }
        }
        return true
    }

    private func receive(_ text: String?, isFinal: Bool, failed: Bool, generation id: UUID) {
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

    private static let interruptionPhrases = ["停一下", "停止播报", "暂停播报", "看山停一下", "看山停止播报"]

    static func isInterruption(_ transcript: String, spoken: String) -> Bool {
        let ignored = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)
        func normalized(_ text: String) -> String {
            String(String.UnicodeScalarView(text.unicodeScalars.filter { !ignored.contains($0) }))
        }
        let candidate = normalized(transcript)
        guard Self.interruptionPhrases.contains(candidate) else { return false }
        return !normalized(spoken).contains(candidate)
    }

    private func receiveInterruption(_ text: String?, spoken: String, isFinal: Bool, failed: Bool, generation id: UUID) {
        guard let text, Self.isInterruption(text, spoken: spoken) else {
            lastText = ""
            timeout?.cancel()
            timeout = nil
            if failed || isFinal { stopListening(keepEngine: true) }
            return
        }
        if isFinal {
            finishSpeaking()
        } else if text != lastText {
            lastText = text
            timeout?.cancel()
            timeout = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(280)) } catch { return }
                guard let self, self.generation == id, self.lastText == text else { return }
                self.finishSpeaking()
            }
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
        stopListening(keepEngine: false)
    }

    private func stopListening(keepEngine: Bool) {
        generation = UUID()
        timeout?.cancel()
        timeout = nil
        if !keepEngine { engine.stop() }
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
        let message = makeUtterance(text)
        utterance = message
        speakingFinished = completion

        // Keep interruption recognition local. Without on-device Chinese speech
        // or a voice-processing route, use ordinary playback and manual stop.
        guard let recognizer, recognizer.isAvailable, recognizer.supportsOnDeviceRecognition,
              SFSpeechRecognizer.authorizationStatus() == .authorized,
              AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
              validateAudioInputForCapture() else {
            synthesizer.speak(message)
            return
        }
        do {
            try engine.inputNode.setVoiceProcessingEnabled(true)
        } catch {
            synthesizer.speak(message)
            return
        }

        bufferedSpeech = true
        let id = ObjectIdentifier(message)
        let (stream, continuation) = AsyncStream<RenderedBuffer>.makeStream()
        renderDeadline = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            self?.fallbackPlayback(id: id)
        }
        renderTask = Task { [weak self] in
            var converter: AVAudioConverter?
            var started = false
            for await rendered in stream {
                guard let self, !Task.isCancelled, self.utterance.map(ObjectIdentifier.init) == id else { return }
                if converter == nil {
                    guard let format = AVAudioFormat(standardFormatWithSampleRate: rendered.value.format.sampleRate,
                                                     channels: rendered.value.format.channelCount),
                          let audioConverter = AVAudioConverter(from: rendered.value.format, to: format) else {
                        self.fallbackPlayback(id: id)
                        return
                    }
                    converter = audioConverter
                    self.engine.connect(self.player, to: self.engine.mainMixerNode, format: format)
                    guard self.beginCapture(recognizer, mode: .interruption(spoken: text)) else {
                        self.fallbackPlayback(id: id)
                        return
                    }
                }
                guard let converter, converter.inputFormat == rendered.value.format,
                      let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat,
                                                   frameCapacity: rendered.value.frameLength) else {
                    self.fallbackPlayback(id: id)
                    return
                }
                do {
                    try converter.convert(to: output, from: rendered.value)
                } catch {
                    self.fallbackPlayback(id: id)
                    return
                }
                self.queuedBuffers += 1
                self.player.scheduleBuffer(output, completionCallbackType: .dataPlayedBack) { @Sendable [weak self] _ in
                    Task { @MainActor [weak self] in self?.playedBuffer(id: id) }
                }
                if !started {
                    self.renderDeadline?.cancel()
                    self.renderDeadline = nil
                    self.player.play()
                    started = true
                }
            }
            guard let self, !Task.isCancelled, self.utterance.map(ObjectIdentifier.init) == id else { return }
            if started {
                self.synthesisFinished = true
                if self.queuedBuffers == 0 { self.finishSpeaking() }
            } else {
                self.fallbackPlayback(id: id)
            }
        }
        synthesizer.write(message) { @Sendable audio in
            guard let pcm = audio as? AVAudioPCMBuffer, pcm.frameLength > 0,
                  let copied = RenderedBuffer(copying: pcm) else {
                continuation.finish()
                return
            }
            continuation.yield(copied)
        }
    }

    private func makeUtterance(_ text: String) -> AVSpeechUtterance {
        let message = AVSpeechUtterance(string: text)
        message.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        return message
    }

    private func playedBuffer(id: ObjectIdentifier) {
        guard bufferedSpeech, utterance.map(ObjectIdentifier.init) == id else { return }
        queuedBuffers -= 1
        if queuedBuffers == 0, synthesisFinished { finishSpeaking() }
    }

    private func fallbackPlayback(id: ObjectIdentifier) {
        guard bufferedSpeech, let message = utterance, ObjectIdentifier(message) == id else { return }
        let completion = speakingFinished
        stopSpeaking()
        let fallback = makeUtterance(message.speechString)
        utterance = fallback
        speakingFinished = completion
        synthesizer.speak(fallback)
    }

    private func finishSpeaking() {
        let completion = speakingFinished
        stopSpeaking()
        completion?()
    }

    func stopSpeaking() {
        utterance = nil
        speakingFinished = nil
        renderTask?.cancel()
        renderTask = nil
        renderDeadline?.cancel()
        renderDeadline = nil
        if bufferedSpeech {
            bufferedSpeech = false
            player.stop()
            stopListening()
            engine.disconnectNodeOutput(player)
            try? engine.inputNode.setVoiceProcessingEnabled(false)
        }
        queuedBuffers = 0
        synthesisFinished = false
        synthesizer.stopSpeaking(at: .immediate)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, !self.bufferedSpeech, self.utterance.map(ObjectIdentifier.init) == id else { return }
            self.finishSpeaking()
        }
    }
}
