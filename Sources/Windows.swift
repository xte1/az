import SceneKit
import UIKit
import AVFoundation
import CoreImage
import ImageIO

/// نافذة: محتوى + شريط أزرار + مقبض تحريك + زاوية تكبير
class FloatingWindow: SCNNode {
    let screen: Panel
    let toolbar: Toolbar
    private let mover = Panel(meters: CGSize(width: 0.3, height: 0.06), canvas: CGSize(width: 300, height: 60))
    private let corner = Panel(meters: CGSize(width: 0.12, height: 0.12), canvas: CGSize(width: 120, height: 120))
    var curved = true
    private var meters: CGSize
    private var canvas: CGSize
    weak var controller: MainViewController?
    private var dragDistance: Float = 1.3
    private var startScale: Float = 1
    private var startLength: Float = 1

    init(meters: CGSize, canvas: CGSize, controller: MainViewController) {
        self.meters = meters
        self.canvas = canvas
        self.controller = controller
        screen = Panel(meters: meters, canvas: canvas, radius: 1.4)
        toolbar = Toolbar(items: [("xmark", {})])
        super.init()
        [screen, toolbar, mover, corner].forEach { addChildNode($0) }

        mover.draw { _, s in UIKitDraw.rounded(CGRect(x: 25, y: 24, width: s.width - 50, height: 12), 6, .white) }
        corner.draw { _, _ in
            let p = UIBezierPath(arcCenter: CGPoint(x: 40, y: 40), radius: 45, startAngle: 0,
                                 endAngle: .pi / 2, clockwise: true)
            p.lineWidth = 10
            p.lineCapStyle = .round
            UIColor.white.setStroke()
            p.stroke()
        }

        mover.onDragBegan = { [weak self] ray in
            guard let self else { return }
            self.dragDistance = simd_distance(ray.origin, self.simdWorldPosition)
        }
        mover.onDrag = { [weak self] ray in
            guard let self, let c = self.controller else { return }
            let offset = Float(self.meters.height / 2 + 0.15) * self.simdScale.x
            self.simdWorldPosition = ray.origin + ray.dir * self.dragDistance + simd_float3(0, offset, 0)
            c.face(self)
        }
        corner.onDragBegan = { [weak self] ray in
            guard let self else { return }
            self.startScale = self.simdScale.x
            self.startLength = max(0.05, self.planeDistance(ray) ?? 0.5)
        }
        corner.onDrag = { [weak self] ray in
            guard let self, let d = self.planeDistance(ray) else { return }
            let s = min(3, max(0.4, self.startScale * d / self.startLength))
            self.simdScale = simd_float3(repeating: s)
        }
        layout()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func planeDistance(_ ray: Ray) -> Float? {
        let normal = simd_normalize(simd_act(simdWorldOrientation, simd_float3(0, 0, 1)))
        let denom = simd_dot(ray.dir, normal)
        if abs(denom) < 0.001 { return nil }
        let t = simd_dot(simdWorldPosition - ray.origin, normal) / denom
        return simd_distance(ray.origin + ray.dir * t, simdWorldPosition)
    }

    func layout() {
        let h = Float(meters.height / 2)
        screen.resize(meters: meters, canvas: canvas, radius: curved ? 1.4 : 0)
        toolbar.simdPosition = simd_float3(0, -h - 0.07, 0.03)
        mover.simdPosition = simd_float3(0, -h - 0.15, 0.03)
        let edge = curved ? Float(1.4 * (1 - cos(meters.width / 2 / 1.4))) : 0
        corner.simdPosition = simd_float3(Float(meters.width / 2) + 0.02, -h - 0.02, edge + 0.01)
    }

    func setSize(meters: CGSize, canvas: CGSize) {
        self.meters = meters
        self.canvas = canvas
        layout()
    }

    func close() {
        removeFromParentNode()
        controller?.didClose(self)
    }
}

// MARK: - نافذة الصور والفيديو

/// يحوّل إطارات الفيديو إلى صور مع تدويرها حسب اتجاه التصوير
/// (SceneKit يتجاهل اتجاه الفيديو المحفوظ، فكانت فيديوهات الهاتف تظهر مقلوبة 90 درجة)
final class VideoPump {
    private let output: AVPlayerItemVideoOutput
    private weak var item: AVPlayerItem?
    private var link: CADisplayLink?
    private let context = CIContext()
    private let orientation: CGImagePropertyOrientation
    private let onFrame: (CGImage) -> Void

    init(item: AVPlayerItem, orientation: CGImagePropertyOrientation, onFrame: @escaping (CGImage) -> Void) {
        output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
        ])
        self.item = item
        self.orientation = orientation
        self.onFrame = onFrame
        item.add(output)
        let l = CADisplayLink(target: self, selector: #selector(tick))
        l.preferredFramesPerSecond = 30
        l.add(to: .main, forMode: .common)
        link = l
    }

    @objc private func tick() {
        let time = output.itemTime(forHostTime: CACurrentMediaTime())
        guard output.hasNewPixelBuffer(forItemTime: time),
              let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) else { return }
        var image = CIImage(cvPixelBuffer: buffer).oriented(orientation)
        let longest = max(image.extent.width, image.extent.height)
        if longest > 1280 {
            let s = 1280 / longest
            image = image.transformed(by: CGAffineTransform(scaleX: s, y: s))
        }
        if let cg = context.createCGImage(image, from: image.extent) { onFrame(cg) }
    }

    func stop() {
        link?.invalidate()
        link = nil
        item?.remove(output)
    }
}

final class MediaWindow: FloatingWindow {
    private var player: AVPlayer?
    private var rate: Float = 1
    private var observer: NSObjectProtocol?
    private var pump: VideoPump?

    init(image: UIImage, controller: MainViewController) {
        let size = MediaWindow.fit(image.size)
        super.init(meters: size, canvas: CGSize(width: size.width * 800, height: size.height * 800),
                   controller: controller)
        screen.contents = image
        toolbar.removeFromParentNode()
        let bar = Toolbar(items: [("xmark", { [weak self] in self?.close() })])
        bar.simdPosition = toolbar.simdPosition
        addChildNode(bar)
    }

    init(item: AVPlayerItem, aspect: CGSize, controller: MainViewController) {
        let size = MediaWindow.fit(aspect)
        super.init(meters: size, canvas: CGSize(width: size.width * 800, height: size.height * 800),
                   controller: controller)
        let p = AVPlayer(playerItem: item)
        player = p
        toolbar.removeFromParentNode()
        let bar = Toolbar(items: [
            ("xmark", { [weak self] in self?.close() }),
            ("gobackward.10", { [weak self] in self?.seek(-10) }),
            ("playpause.fill", { [weak self] in self?.toggle() }),
            ("goforward.10", { [weak self] in self?.seek(10) }),
            ("speedometer", { [weak self] in self?.speed() }),
            ("speaker.wave.2.fill", { [weak self] in self?.player?.isMuted.toggle() })
        ])
        bar.simdPosition = toolbar.simdPosition
        addChildNode(bar)
        observer = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak p] _ in
            p?.seek(to: .zero)
            p?.play()
        }
        prepare(item, player: p)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// نقرأ اتجاه الفيديو الحقيقي ثم نضبط الشاشة والصورة عليه
    private func prepare(_ item: AVPlayerItem, player p: AVPlayer) {
        let asset = item.asset
        asset.loadValuesAsynchronously(forKeys: ["tracks"]) { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                guard let track = asset.tracks(withMediaType: .video).first else {
                    self.screen.contents = p
                    p.play()
                    return
                }
                let orientation = MediaWindow.orientation(for: track.preferredTransform)
                let natural = track.naturalSize
                let sideways = orientation == .right || orientation == .left
                let shown = sideways ? CGSize(width: natural.height, height: natural.width) : natural
                if shown.width > 0, shown.height > 0 {
                    let m = MediaWindow.fit(shown)
                    self.setSize(meters: m, canvas: CGSize(width: m.width * 800, height: m.height * 800))
                }
                if orientation == .up {
                    self.screen.contents = p
                } else {
                    self.pump = VideoPump(item: item, orientation: orientation) { [weak self] image in
                        self?.screen.contents = image
                    }
                }
                p.play()
            }
        }
    }

    private static func orientation(for t: CGAffineTransform) -> CGImagePropertyOrientation {
        let a = Int(t.a.rounded()), b = Int(t.b.rounded()), c = Int(t.c.rounded()), d = Int(t.d.rounded())
        switch (a, b, c, d) {
        case (0, 1, -1, 0): return .right
        case (0, -1, 1, 0): return .left
        case (-1, 0, 0, -1): return .down
        default: return .up
        }
    }

    private static func fit(_ s: CGSize) -> CGSize {
        let a = s.height > 0 ? s.width / s.height : 16.0 / 9.0
        return a >= 1 ? CGSize(width: 1.1, height: 1.1 / a) : CGSize(width: 0.9 * a, height: 0.9)
    }
    private func toggle() {
        guard let p = player else { return }
        if p.timeControlStatus == .paused { p.playImmediately(atRate: rate) } else { p.pause() }
    }
    private func seek(_ s: Double) {
        guard let p = player else { return }
        p.seek(to: p.currentTime() + CMTime(seconds: s, preferredTimescale: 600))
    }
    private func speed() {
        rate = rate >= 2 ? 0.5 : rate + 0.5
        player?.playImmediately(atRate: rate)
    }
    override func close() {
        pump?.stop()
        player?.pause()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        super.close()
    }
}
