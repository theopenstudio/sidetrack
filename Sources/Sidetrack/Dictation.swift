import AVFoundation
import Speech

/// Talk instead of type. Speech is turned into text on this Mac when it supports that.
@MainActor
final class Dictation {
    private(set) var listening = false
    var onText: ((String) -> Void)?
    var onStop: (() -> Void)?
    /// macOS says no to the mic or to speech recognition. Says which one, so it can be shown instead of failing silently.
    var onDenied: ((String) -> Void)?
    /// Loudness of each slice of audio, 0 to 1 (see `VoiceMeter`). Runs on the main actor.
    var onLevel: ((Float) -> Void)?

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var finishTimer: Task<Void, Never>?

    func start() {
        guard !listening else { return }
        listening = true
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard status == .authorized else {
                        Log.write("speech recognition not allowed (\(status.rawValue))")
                        self.onDenied?("Speech recognition")
                        self.finish()
                        return
                    }
                    AVCaptureDevice.requestAccess(for: .audio) { granted in
                        DispatchQueue.main.async {
                            MainActor.assumeIsolated {
                                if granted { self.begin() } else {
                                    Log.write("microphone not allowed")
                                    self.onDenied?("The microphone")
                                    self.finish()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// Stops the mic and lets the recognizer say its last words, then ends. Cutting it off at once drops the
    /// end of the sentence, which is the part you just said before letting go.
    func stop() {
        guard listening else { return }
        guard request != nil else { return finish() }
        stopEngine()
        request?.endAudio()
        finishTimer?.cancel()
        finishTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.9))
            guard !Task.isCancelled else { return }
            self?.finish()
        }
    }

    /// Ends at once and keeps nothing more.
    func cancel() {
        guard listening else { return }
        finish()
    }

    private func begin() {
        guard listening else { return }
        guard let recognizer = SFSpeechRecognizer(locale: .current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              recognizer.isAvailable else {
            Log.write("speech recognizer unavailable")
            return finish()
        }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }

        let input = engine.inputNode
        let level = onLevel
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0), block: Self.feed(req, level))
        engine.prepare()
        do {
            try engine.start()
        } catch {
            Log.write("microphone failed to start: \(error)")
            input.removeTap(onBus: 0)
            return finish()
        }
        request = req
        task = recognizer.recognitionTask(with: req, resultHandler: Self.results { [weak self] text, done in
            guard let self else { return }
            if let text { self.onText?(text) }
            if done { self.finish() }
        })
    }

    private func stopEngine() {
        if engine.isRunning {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
    }

    private func finish() {
        finishTimer?.cancel()
        finishTimer = nil
        stopEngine()
        task?.finish()
        task = nil
        request = nil
        let was = listening
        listening = false
        if was { onStop?() }
    }

    /// Built outside the main actor: the audio tap runs on a realtime thread.
    nonisolated private static func feed(_ req: SFSpeechAudioBufferRecognitionRequest,
                                         _ level: ((Float) -> Void)?) -> AVAudioNodeTapBlock {
        { buffer, _ in
            req.append(buffer)
            guard let level, let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            var sum: Float = 0
            for i in 0..<Int(buffer.frameLength) { sum += samples[i] * samples[i] }
            let rms = (sum / Float(buffer.frameLength)).squareRoot()
            DispatchQueue.main.async { level(rms) }
        }
    }

    nonisolated private static func results(
        _ handle: @escaping @MainActor (String?, Bool) -> Void
    ) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in
            let text = result?.bestTranscription.formattedString
            let done = error != nil || (result?.isFinal ?? false)
            DispatchQueue.main.async { MainActor.assumeIsolated { handle(text, done) } }
        }
    }
}
