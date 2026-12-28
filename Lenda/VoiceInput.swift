import AVFoundation
import Speech

/// Turns speech into text on the phone, with the models behind system dictation.
@MainActor
final class VoiceInput: ObservableObject {
    /// `finishing`: the sound has ended, and the last words are on their way.
    enum State { case off, starting, listening, finishing }

    @Published private(set) var state = State.off
    /// What has been said since `start`.
    @Published private(set) var text = ""
    @Published private(set) var problem: String?
    /// How loud it was lately, 0 to 1, latest last.
    @Published private(set) var levels = VoiceInput.silence

    private static let silence = [Float](repeating: 0, count: 32)
    private var session: Task<Void, Never>?
    /// Ends the sound, after which the last words still come in.
    private var endSound: (() -> Void)?

    /// Older systems have dictation on the keyboard.
    static var isSupported: Bool { if #available(iOS 26.0, *) { true } else { false } }

    var isOn: Bool { state == .starting || state == .listening }

    func start() {
        guard #available(iOS 26.0, *), state == .off else { return }
        (state, text, problem, levels) = (.starting, "", nil, Self.silence)
        session = Task {
            do {
                try await listen()
            } catch is CancellationError {
            } catch {
                problem = (error as? Problem)?.errorDescription ?? String(localized: "Couldn't listen. You can type instead.")
            }
            endSound?()
            endSound = nil
            session = nil
            state = .off
        }
    }

    func stop() {
        guard isOn else { return }
        if let endSound {
            endSound()
            self.endSound = nil
            state = .finishing
        } else {
            session?.cancel()
        }
    }

    private enum Problem: LocalizedError {
        case microphone, language

        var errorDescription: String? {
            switch self {
            case .microphone: String(localized: "Allow the microphone for Lancetta in Settings to speak events.")
            case .language: String(localized: "This phone can't listen in English yet. You can type instead.")
            }
        }
    }

    @available(iOS 26.0, *)
    private func listen() async throws {
        // ponytail: English only, like the reader.
        let here = Locale.current
        let english = here.language.languageCode == .english ? here : Locale(identifier: "en_GB")
        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: english) else { throw Problem.language }
        guard await SoundSource.mayListen() else { throw Problem.microphone }
        let transcriber = DictationTranscriber(locale: locale, preset: .progressiveShortDictation)
        // The first time, the system may have to fetch the language.
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { throw Problem.language }
        try Task.checkCancellation()

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let (sound, feed) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let (loudness, meter) = AsyncStream.makeStream(of: Float.self, bufferingPolicy: .bufferingNewest(4))
        let source = try SoundSource(format: format, receive: { buffer in
            feed.yield(AnalyzerInput(buffer: buffer))
            meter.yield(buffer.loudness)
        }, ended: { [weak self] in self?.stop() })
        endSound = {
            source.close()
            feed.finish()
            meter.finish()
            Task { [weak self] in
                // Ends the results below.
                do { try await analyzer.finalizeAndFinishThroughEndOfInput() } catch { self?.session?.cancel() }
            }
        }
        try await analyzer.start(inputSequence: sound)
        if endSound != nil { state = .listening }    // or it was stopped meanwhile
        Task {
            for await level in loudness { levels = levels.dropFirst() + [level] }
            levels = Self.silence
        }

        var settled = ""
        for try await result in transcriber.results {
            let words = String(result.text.characters)
            if result.isFinal { settled += words }
            text = (result.isFinal ? settled : settled + words).trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}

/// Where the sound comes from. Hands it over in the format asked for, on a thread of its own.
private final class SoundSource {
    private let engine = AVAudioEngine()
    private let isMicrophone: Bool
    private var observer: NSObjectProtocol?

    static func mayListen() async -> Bool {
        #if DEBUG
        if recording != nil { return true }
        #endif
        return await AVAudioApplication.requestRecordPermission()
    }

    /// - Parameter ended: called on the main thread when the sound stops by itself.
    init(format: AVAudioFormat, receive: @escaping (AVAudioPCMBuffer) -> Void, ended: @escaping @MainActor () -> Void) throws {
        #if DEBUG
        if let recording = Self.recording {
            isMicrophone = false
            try Self.play(recording, as: format, to: receive)
            return
        }
        #endif
        isMicrophone = true
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.record, mode: .default, options: .duckOthers)
            try audio.setAllowHapticsAndSystemSoundsDuringRecording(true)
            try audio.setActive(true)
            let input = engine.inputNode.outputFormat(forBus: 0)
            guard input.sampleRate > 0, let converter = AVAudioConverter(from: input, to: format) else {
                throw CocoaError(.featureUnsupported)
            }
            engine.inputNode.installTap(onBus: 0, bufferSize: 2048, format: input) { buffer, _ in
                if let converted = buffer.converted(by: converter) { receive(converted) }
            }
            try engine.start()
        } catch {
            close()
            throw error
        }
        // Another microphone, such as headphones being connected, stops the engine.
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak engine] _ in
            MainActor.assumeIsolated { if engine?.isRunning == false { ended() } }
        }
    }

    func close() {
        guard isMicrophone else { return }
        observer.map(NotificationCenter.default.removeObserver)
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    #if DEBUG
    /// `-voiceFile path` speaks for the microphone, for checks in the simulator.
    private static var recording: String? { UserDefaults.standard.string(forKey: "voiceFile") }

    private static func play(_ path: String, as format: AVAudioFormat, to receive: @escaping (AVAudioPCMBuffer) -> Void) throws {
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
        guard let converter = AVAudioConverter(from: file.processingFormat, to: format) else { return }
        Thread.detachNewThread {
            while let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 2048),
                  (try? file.read(into: buffer)) != nil, buffer.frameLength > 0 {
                if let converted = buffer.converted(by: converter) { receive(converted) }
                Thread.sleep(forTimeInterval: Double(buffer.frameLength) / file.processingFormat.sampleRate)
            }
        }
    }
    #endif
}

private extension AVAudioPCMBuffer {
    func converted(by converter: AVAudioConverter) -> AVAudioPCMBuffer? {
        let ratio = converter.outputFormat.sampleRate / format.sampleRate
        guard let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat,
                                            frameCapacity: AVAudioFrameCount(Double(frameLength) * ratio) + 32) else { return nil }
        var isTaken = false
        converter.convert(to: output, error: nil) { _, status in
            status.pointee = isTaken ? .noDataNow : .haveData
            defer { isTaken = true }
            return isTaken ? nil : self
        }
        return output.frameLength > 0 ? output : nil
    }

    /// 0 for a quiet room, 1 for a voice close by.
    var loudness: Float {
        guard frameLength > 0 else { return 0 }
        let count = Int(frameLength)
        var sum: Float = 0
        if let samples = floatChannelData?[0] {
            for i in 0..<count { sum += samples[i] * samples[i] }
        } else if let samples = int16ChannelData?[0] {
            for i in 0..<count { let value = Float(samples[i]) / 32_768; sum += value * value }
        }
        let decibels = 10 * log10(max(sum / Float(count), 1e-7))
        return min(1, max(0, (decibels + 55) / 50))
    }
}
