import SceneKit
import UIKit

/// منطقة قابلة للضغط داخل لوحة (بإحداثيات اللوحة بالنقاط)
struct Hotspot {
    let rect: CGRect
    let action: () -> Void
}

/// لوحة ثلاثية الأبعاد (مسطحة أو منحنية)
class Panel: SCNNode {
    private(set) var meters: CGSize = .zero
    private(set) var canvas: CGSize = .zero
    private var radius: CGFloat = 0
    var hotspots: [Hotspot] = []
    var onClick: ((CGPoint) -> Void)?
    var onDragBegan: ((Ray) -> Void)?
    var onDrag: ((Ray) -> Void)?
    var onScroll: ((CGFloat, CGFloat, CGPoint) -> Void)?
    private var highlight: SCNNode?
    private var highlighted = CGRect.null

    /// إضاءة الزر الذي تحت المؤشر (مثل Vision Pro)
    func hover(at p: CGPoint?) {
        let spot = p.flatMap { q in hotspot(near: q) }
        let rect = spot?.rect ?? .null
        if rect == highlighted { return }
        highlighted = rect
        highlight?.removeFromParentNode()
        highlight = nil
        guard !rect.isNull, canvas.width > 0, canvas.height > 0 else { return }
        let w = rect.width / canvas.width * meters.width
        let h = rect.height / canvas.height * meters.height
        let plane = SCNPlane(width: w, height: h)
        plane.cornerRadius = min(w, h) / 2
        plane.firstMaterial?.lightingModel = .constant
        plane.firstMaterial?.diffuse.contents = UIColor(white: 1, alpha: 0.22)
        plane.firstMaterial?.writesToDepthBuffer = false
        let node = SCNNode(geometry: plane)
        var x = (rect.midX / canvas.width - 0.5) * meters.width
        var z: CGFloat = 0
        if radius > 0 {
            let a = x / radius
            x = radius * sin(a)
            z = radius * (1 - cos(a))
            node.eulerAngles.y = Float(-a)
        }
        let y = (0.5 - rect.midY / canvas.height) * meters.height
        node.position = SCNVector3(Float(x), Float(y), Float(z) + 0.004)
        node.renderingOrder = 50
        addChildNode(node)
        highlight = node
    }

    init(meters: CGSize, canvas: CGSize, radius: CGFloat = 0) {
        super.init()
        resize(meters: meters, canvas: canvas, radius: radius)
    }
    required init?(coder: NSCoder) { fatalError() }

    func resize(meters: CGSize, canvas: CGSize, radius: CGFloat) {
        self.meters = meters
        self.canvas = canvas
        self.radius = radius
        let old = geometry?.firstMaterial
        let g = Panel.mesh(size: meters, radius: radius)
        let m = old ?? SCNMaterial()
        m.lightingModel = .constant
        m.isDoubleSided = true
        m.blendMode = .alpha
        g.materials = [m]
        geometry = g
    }

    var contents: Any? {
        get { geometry?.firstMaterial?.diffuse.contents }
        set { geometry?.firstMaterial?.diffuse.contents = newValue }
    }

    func draw(_ block: (CGContext, CGSize) -> Void) {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 2
        f.opaque = false
        let r = UIGraphicsImageRenderer(size: canvas, format: f)
        contents = r.image { block($0.cgContext, canvas) }
    }

    func point(fromUV uv: CGPoint) -> CGPoint {
        CGPoint(x: uv.x * canvas.width, y: uv.y * canvas.height)
    }

    /// الزر الذي تحت النقطة، أو الأقرب إليها بهامش صغير (حتى لا تحتاج لإصابة الزر بدقة)
    func hotspot(near p: CGPoint, slop: CGFloat = 16) -> Hotspot? {
        if let h = hotspots.first(where: { $0.rect.contains(p) }) { return h }
        var best: Hotspot?
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for h in hotspots where h.rect.insetBy(dx: -slop, dy: -slop).contains(p) {
            let d = hypot(p.x - h.rect.midX, p.y - h.rect.midY)
            if d < bestDistance { best = h; bestDistance = d }
        }
        return best
    }

    func click(at p: CGPoint) {
        if let h = hotspot(near: p) { h.action() }
        else { onClick?(p) }
    }

    static func mesh(size: CGSize, radius: CGFloat, centerX: CGFloat = 0) -> SCNGeometry {
        let steps = radius > 0 ? 32 : 1
        var v: [SCNVector3] = []
        var t: [CGPoint] = []
        var idx: [Int32] = []
        for i in 0...steps {
            let u = CGFloat(i) / CGFloat(steps)
            var x = centerX + (u - 0.5) * size.width
            var z: CGFloat = 0
            if radius > 0 {
                let a = x / radius
                x = radius * sin(a)
                z = radius * (1 - cos(a))
            }
            v.append(SCNVector3(Float(x), Float(size.height / 2), Float(z)))
            t.append(CGPoint(x: u, y: 0))
            v.append(SCNVector3(Float(x), Float(-size.height / 2), Float(z)))
            t.append(CGPoint(x: u, y: 1))
        }
        for i in 0..<steps {
            let a = Int32(i * 2)
            idx += [a, a + 1, a + 2, a + 2, a + 1, a + 3]
        }
        return SCNGeometry(sources: [SCNGeometrySource(vertices: v),
                                     SCNGeometrySource(textureCoordinates: t)],
                           elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
    }
}

struct Ray {
    var origin: simd_float3
    var dir: simd_float3
}

enum UIKitDraw {
    static func rounded(_ r: CGRect, _ radius: CGFloat, _ color: UIColor) {
        color.setFill()
        UIBezierPath(roundedRect: r, cornerRadius: radius).fill()
    }
    /// خلفية زجاجية نصف شفافة بحافة مضيئة
    static func glass(_ r: CGRect, _ radius: CGFloat) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let path = UIBezierPath(roundedRect: r.insetBy(dx: 1.5, dy: 1.5), cornerRadius: radius)
        ctx.saveGState()
        path.addClip()
        gradient(r, UIColor(white: 0.55, alpha: 0.72), UIColor(white: 0.22, alpha: 0.80))
        ctx.restoreGState()
        UIColor(white: 1, alpha: 0.35).setStroke()
        path.lineWidth = 2
        path.stroke()
    }
    static func gradient(_ r: CGRect, _ top: UIColor, _ bottom: UIColor) {
        guard let ctx = UIGraphicsGetCurrentContext(),
              let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                 colors: [top.cgColor, bottom.cgColor] as CFArray, locations: nil) else { return }
        ctx.drawLinearGradient(g, start: CGPoint(x: r.midX, y: r.minY), end: CGPoint(x: r.midX, y: r.maxY),
                               options: [])
    }
    static func text(_ s: String, in r: CGRect, size: CGFloat, color: UIColor = .white, bold: Bool = false) {
        let p = NSMutableParagraphStyle()
        p.alignment = .center
        p.lineBreakMode = .byTruncatingTail
        let font = UIFont.systemFont(ofSize: size, weight: bold ? .bold : .medium)
        let box = CGRect(x: r.minX, y: r.midY - font.lineHeight / 2, width: r.width, height: font.lineHeight)
        (s as NSString).draw(in: box, withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: p])
    }
    static func symbol(_ name: String, center: CGPoint, size: CGFloat, color: UIColor = .white) {
        let cfg = UIImage.SymbolConfiguration(pointSize: size, weight: .semibold)
        guard let img = UIImage(systemName: name, withConfiguration: cfg)?
            .withTintColor(color, renderingMode: .alwaysOriginal) else { return }
        img.draw(at: CGPoint(x: center.x - img.size.width / 2, y: center.y - img.size.height / 2))
    }
}

/// شريط أزرار أفقي (أزرار كبيرة حتى يسهل لمسها)
final class Toolbar: Panel {
    static let pitch: CGFloat = 78
    static let height: CGFloat = 96

    init(items: [(String, () -> Void)]) {
        let w = CGFloat(items.count) * Toolbar.pitch + 20
        super.init(meters: CGSize(width: w / 1000, height: Toolbar.height / 1000),
                   canvas: CGSize(width: w, height: Toolbar.height))
        set(items)
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ items: [(String, () -> Void)]) {
        let pitch = Toolbar.pitch, height = Toolbar.height
        let width = CGFloat(items.count) * pitch + 20
        resize(meters: CGSize(width: width / 1000, height: height / 1000),
               canvas: CGSize(width: width, height: height), radius: 0)
        hotspots = items.enumerated().map { i, item in
            Hotspot(rect: CGRect(x: 10 + CGFloat(i) * pitch, y: 4, width: pitch, height: height - 8), action: item.1)
        }
        draw { _, size in
            UIKitDraw.glass(CGRect(origin: .zero, size: size), 46)
            for (i, item) in items.enumerated() {
                UIKitDraw.symbol(item.0, center: CGPoint(x: 10 + pitch / 2 + CGFloat(i) * pitch, y: height / 2), size: 30)
            }
        }
    }
}
