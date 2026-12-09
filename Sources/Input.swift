import Vision
import ARKit
import Speech
import AVFoundation

/// تتبع اليد: مؤشر + قرصة (إبهام مع سبابة)
final class HandTracker {
    private let queue = DispatchQueue(label: "hand")
    private var busy = false
    private var pinching = false
    /// النقطة بإحداثيات Vision (0...1، الأصل أسفل اليسار)
    var onUpdate: ((CGPoint?, Bool) -> Void)?

    func process(_ buffer: CVPixelBuffer, orientation: CGImagePropertyOrientation) {
        guard !busy else { return }
        busy = true
        queue.async { [weak self] in
            guard let self else { return }
            let request = VNDetectHumanHandPoseRequest()
            request.maximumHandCount = 1
            try? VNImageRequestHandler(cvPixelBuffer: buffer, orientation: orientation).perform([request])
            let aspect = CGFloat(CVPixelBufferGetWidth(buffer)) / CGFloat(max(1, CVPixelBufferGetHeight(buffer)))
            var point: CGPoint?
            if let hand = request.results?.first,
               let all = try? hand.recognizedPoints(.all) {
                func get(_ n: VNHumanHandPoseObservation.JointName) -> CGPoint? {
                    guard let p = all[n], p.confidence > 0.25 else { return nil }
                    return p.location
                }
                func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
                    hypot((a.x - b.x) * aspect, a.y - b.y)
                }
                if let index = get(.indexTip), let thumb = get(.thumbTip) {
                    // حجم اليد: يعمل حتى لو كان المعصم خارج الصورة
                    var palm: CGFloat = 0.14
                    if let k = get(.indexMCP) {
                        if let w = get(.wrist) { palm = dist(k, w) }
                        else if let l = get(.littleMCP) { palm = dist(k, l) * 1.4 }
                    }
                    let gap = dist(index, thumb) / max(0.04, palm)
                    self.pinching = self.pinching ? gap < 0.6 : gap < 0.38
                    // مفصل السبابة لا يتحرك كثيراً أثناء القرص
                    point = get(.indexMCP) ?? index
                } else {
                    self.pinching = false
                }
            } else {
                self.pinching = false
            }
            let pinch = self.pinching
            DispatchQueue.main.async {
                self.onUpdate?(point, pinch)
                self.busy = false
            }
        }
    }
}

/// الإدخال الصوتي بالعربية
final class VoiceInput {
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ar-SA"))
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var active = false

    func listen(seconds: Double = 5, done: @escaping (String) -> Void) {
        guard !active else { return }
        active = true
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                DispatchQueue.main.async {
                    guard status == .authorized, granted else { self?.active = false; return }
                    self?.start(seconds, done)
                }
            }
        }
    }

    private func start(_ seconds: Double, _ done: @escaping (String) -> Void) {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
        try? session.setActive(true)
        let req = SFSpeechAudioBufferRecognitionRequest()
        request = req
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, let recognizer, recognizer.isAvailable else { active = false; return }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in req.append(buffer) }
        engine.prepare()
        do { try engine.start() } catch { input.removeTap(onBus: 0); active = false; return }

        var text = ""
        var finished = false
        let finish = { [weak self] in
            guard !finished else { return }
            finished = true
            self?.task?.cancel()
            self?.active = false
            try? session.setCategory(.playback)
            if !text.isEmpty { done(text) }
        }
        task = recognizer.recognitionTask(with: req) { result, error in
            DispatchQueue.main.async {
                if let result { text = result.bestTranscription.formattedString }
                if error != nil || result?.isFinal == true { finish() }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            self?.engine.stop()
            input.removeTap(onBus: 0)
            req.endAudio()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { finish() }
        }
    }
}
