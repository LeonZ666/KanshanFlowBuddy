import AVFoundation
import Speech

@MainActor
final class AssistantVoice: NSObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    private enum CaptureMode {
        case conversation
        case interruption(spoken: String)
    }

    // The request is configured before capture and appended to exclusively by
    // the audio tap. The recognition service owns consumption of its buffers.
    private struct AudioCaptureRequest: @unchecked Sendable {
        let value: SFSpeechAudioBufferRecognitionRequest
    }

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private let engine = AVAudioEngine()
    private let synthesizer = AVSpeechSynthesizer()
    private let onlineSpeech = OnlineSpeechService()
    private var audioPlayer: AVAudioPlayer?
    private var speechTask: Task<Void, Never>?
    private var speechGeneration = UUID()
    private var recognition: SFSpeechRecognitionTask?
    private var timeout: Task<Void, Never>?
    private var generation = UUID()
    private var lastText = ""
    private var pendingUtteranceIDs: Set<ObjectIdentifier> = []
    private var speakingFinished: (() -> Void)?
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
            request.contextualStrings = ["看山", "知乎", "你好", "下午好", "早上好", "Markdown", "确认保存", "结束对话"]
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

    private func startInterruptionMonitorIfAvailable(spoken: String) {
        guard let recognizer,
              recognizer.isAvailable,
              recognizer.supportsOnDeviceRecognition,
              SFSpeechRecognizer.authorizationStatus() == .authorized,
              AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            return
        }
        _ = beginCapture(recognizer, mode: .interruption(spoken: spoken))
    }

    private func receiveInterruption(_ text: String?, spoken: String, isFinal: Bool, failed: Bool, generation id: UUID) {
        guard let text, Self.isInterruption(text, spoken: spoken) else {
            lastText = ""
            timeout?.cancel()
            timeout = nil
            if failed || isFinal { stopListening() }
            return
        }
        if isFinal {
            finishSpeaking()
        } else if text != lastText {
            lastText = text
            timeout?.cancel()
            timeout = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(260)) } catch { return }
                guard let self, self.generation == id, self.lastText == text else { return }
                self.finishSpeaking()
            }
        }
    }

    private func receive(_ text: String?, isFinal: Bool, failed: Bool, generation id: UUID) {
        if let text, !text.isEmpty, text != lastText {
            lastText = text
            onPartial?(text)
            let compactCount = ConversationRouter.normalize(text).count
            let silenceWindow = compactCount <= 6 ? 0.95 : 1.35
            scheduleTimeout(seconds: silenceWindow, generation: id)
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

    /// 优先使用在线神经语音 / OpenAI 兼容 TTS 播放自然音色，失败时自动无感回退到本机系统语音
    func speak(
        _ text: String,
        options: OnlineSpeechService.RequestOptions? = nil,
        onSourceResolved: ((String) -> Void)? = nil,
        completion: @escaping () -> Void
    ) {
        stopListening()
        stopSpeaking()
        let segments = Self.prepareSpeechSegments(text)
        guard !segments.isEmpty else {
            completion()
            return
        }
        let cleanText = segments.joined(separator: " ")
        let effectiveOptions = options ?? OnlineSpeechService.RequestOptions(engineMode: .system)
        speakingFinished = completion
        let currentGen = speechGeneration

        if effectiveOptions.engineMode == .system {
            onSourceResolved?("本机系统语音")
            startInterruptionMonitorIfAvailable(spoken: cleanText)
            speakLocally(segments: segments, speechRate: effectiveOptions.speechRate)
            return
        }

        speechTask = Task { [weak self] in
            guard let self else { return }
            do {
                let audioData = try await self.onlineSpeech.synthesize(text: cleanText, options: effectiveOptions)
                guard !Task.isCancelled, self.speechGeneration == currentGen else { return }
                let player = try AVAudioPlayer(data: audioData)
                player.delegate = self
                player.prepareToPlay()
                self.audioPlayer = player
                if !player.play() {
                    self.audioPlayer = nil
                    onSourceResolved?("在线播放失败，已回退本机语音")
                    self.startInterruptionMonitorIfAvailable(spoken: cleanText)
                    self.speakLocally(segments: segments, speechRate: effectiveOptions.speechRate)
                } else {
                    let label = effectiveOptions.engineMode == .edgeNeural
                        ? "在线神经语音（\(effectiveOptions.edgeVoice.displayName)）"
                        : "OpenAI 兼容 TTS"
                    onSourceResolved?(label)
                    self.startInterruptionMonitorIfAvailable(spoken: cleanText)
                }
            } catch {
                guard !Task.isCancelled, self.speechGeneration == currentGen else { return }
                onSourceResolved?("在线语音暂不可用，已回退本机语音")
                self.startInterruptionMonitorIfAvailable(spoken: cleanText)
                self.speakLocally(segments: segments, speechRate: effectiveOptions.speechRate)
            }
        }
    }

    private func speakLocally(segments: [String], speechRate: Double) {
        let voice = Self.preferredChineseVoice()
        for (index, segment) in segments.enumerated() {
            let utterance = makeUtterance(
                segment,
                voice: voice,
                speechRate: speechRate,
                isLast: index == segments.count - 1
            )
            pendingUtteranceIDs.insert(ObjectIdentifier(utterance))
            synthesizer.speak(utterance)
        }
    }

    /// 优先选择系统已下载的高品质 / 增强 / Siri 中文语音
    static func preferredChineseVoice(
        from voices: [AVSpeechSynthesisVoice] = AVSpeechSynthesisVoice.speechVoices()
    ) -> AVSpeechSynthesisVoice? {
        let chineseVoices = voices.filter { voice in
            let lang = voice.language.lowercased()
            let id = voice.identifier.lowercased()
            return lang.hasPrefix("zh") && !id.contains("eloquence") && !id.contains("novelty")
        }
        let best = chineseVoices.max { lhs, rhs in
            voiceScore(lhs) < voiceScore(rhs)
        }
        return best ?? AVSpeechSynthesisVoice(language: "zh-CN")
    }

    private static func voiceScore(_ voice: AVSpeechSynthesisVoice) -> Int {
        var score = 0
        let lang = voice.language.lowercased()
        let id = voice.identifier.lowercased()
        if lang == "zh-cn" || lang == "zh_cn" {
            score += 100
        } else if lang.hasPrefix("zh-tw") || lang.hasPrefix("zh-hk") {
            score += 20
        }
        switch voice.quality {
        case .premium:
            score += 80
        case .enhanced:
            score += 50
        default:
            break
        }
        if id.contains("siri") {
            score += 45
        }
        if id.contains("tingting") || id.contains("yuna") || id.contains("meijia") {
            score += 5
        }
        return score
    }

    /// 清洗 Markdown 符号、引用角标与裸链接，并按中文句末标点切分为自然短句
    static func prepareSpeechSegments(_ text: String) -> [String] {
        var cleaned = text
            .replacingOccurrences(of: #"(?i)https?://\S+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\[[0-9]+\]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "```", with: "")
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "__", with: "")
            .replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: #"(?m)^\s*#{1,6}\s*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?m)^\s*[-*•]\s+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"[ \t]+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleaned.isEmpty else { return [] }
        cleaned = cleaned.replacingOccurrences(of: "\r\n", with: "\n")

        let terminators: Set<Character> = ["。", "！", "？", "；", "!", "?", "\n"]
        var segments: [String] = []
        var current = ""

        for ch in cleaned {
            if ch == "\n" {
                let piece = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !piece.isEmpty { segments.append(piece) }
                current = ""
                continue
            }
            current.append(ch)
            if terminators.contains(ch) {
                let piece = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !piece.isEmpty { segments.append(piece) }
                current = ""
            }
        }
        let tail = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { segments.append(tail) }
        return segments
    }

    static func systemSpeechRate(for multiplier: Double) -> Float {
        let clamped = min(max(multiplier, 0.75), 1.35)
        let mapped = Float(0.48 * clamped)
        return min(max(mapped, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
    }

    private func makeUtterance(
        _ text: String,
        voice: AVSpeechSynthesisVoice?,
        speechRate: Double,
        isLast: Bool
    ) -> AVSpeechUtterance {
        let message = AVSpeechUtterance(string: text)
        message.voice = voice ?? AVSpeechSynthesisVoice(language: "zh-CN")
        message.rate = Self.systemSpeechRate(for: speechRate)
        message.pitchMultiplier = 1.0
        message.preUtteranceDelay = 0
        message.postUtteranceDelay = isLast ? 0 : 0.08
        return message
    }

    private func finishSpeaking() {
        let completion = speakingFinished
        stopSpeaking()
        completion?()
    }

    func stopSpeaking() {
        speechGeneration = UUID()
        speechTask?.cancel()
        speechTask = nil
        audioPlayer?.stop()
        audioPlayer = nil
        stopListening()
        pendingUtteranceIDs.removeAll()
        speakingFinished = nil
        synthesizer.stopSpeaking(at: .immediate)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let id = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, self.audioPlayer.map(ObjectIdentifier.init) == id else { return }
            self.finishSpeaking()
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) {
        let id = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, self.audioPlayer.map(ObjectIdentifier.init) == id else { return }
            self.finishSpeaking()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, self.pendingUtteranceIDs.remove(id) != nil else { return }
            if self.pendingUtteranceIDs.isEmpty {
                self.finishSpeaking()
            }
        }
    }
}
