import UIKit
import SceneKit
import ARKit
import AVFoundation

private struct Hit {
    let panel: Panel
    let point: CGPoint
    let world: simd_float3
}

final class MainViewController: UIViewController, ARSessionDelegate {
    private let session = ARSession()
    private let scene = SCNScene()
    private let content = UIView()
    private let ciContext = CIContext()
    private var cameraLayers: [CALayer] = []
    private var views: [SCNView] = []
    private let head = SCNNode()
    private let sky = Sky()
    private var eyes: [SCNNode] = []
    private let cursor = SCNNode()
    private let hand = HandTracker()
    private let voice = VoiceInput()
    private let keyboard = Keyboard()
    private var menu: MainMenu!
    private var windows: [FloatingWindow] = []
    private var timer: Timer?
    private var intrinsics = simd_float3x3(1)
    private var imageSize = CGSize(width: 1920, height: 1440)
    private var needsRecenter = true
    private var frameCount = 0

    // حالة الإدخال: الماوس يبقى في مكانه ولا يضغط إلا بالقرص
    private var mouse = CGPoint(x: 0.5, y: 0.5)
    private var mouseTarget = CGPoint(x: 0.5, y: 0.5)
    private var pinchAnchor: CGPoint?
    private var handSeen = Date.distantPast
    private var pinched = false
    private var touching = false
    private var pressed: Panel?
    private var hovered: Panel?
    private var pressPoint = CGPoint.zero
    private var lastPoint = CGPoint.zero
    private var scrolled = false
    private var gazeKey = ""
    private var gazeStart = Date()
    private var gazeFired = false
    private var flipped = false

    var gazeEnabled = false
    var handEnabled = true
    var stereo = false { didSet { view.setNeedsLayout() } }
    var curvedScreens = true {
        didSet { windows.forEach { $0.curved = curvedScreens; $0.layout() } }
    }
    var environment = VREnvironment.room {
        didSet {
            sky.show(environment)
            updateCameraLayers()
        }
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    // يمنع النظام من تأخير اللمس عند حواف الشاشة (كان يجعل أزرار الحواف تحتاج أكثر من محاولة)
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }

    override func viewDidLoad() {
        super.viewDidLoad()
        content.backgroundColor = .black
        view.addSubview(content)

        for i in 0..<2 {
            let layer = CALayer()
            layer.contentsGravity = .resizeAspectFill
            layer.masksToBounds = true
            content.layer.insertSublayer(layer, at: 0) // دائماً خلف عروض المشهد
            cameraLayers.append(layer)

            let camera = SCNCamera()
            camera.zNear = 0.01
            camera.projectionDirection = .vertical
            let eye = SCNNode()
            eye.camera = camera
            eye.simdPosition = simd_float3(i == 0 ? -0.032 : 0.032, 0, 0)
            head.addChildNode(eye)
            eyes.append(eye)

            let v = SCNView()
            v.scene = scene
            v.pointOfView = eye
            v.backgroundColor = .clear
            v.antialiasingMode = .none
            v.rendersContinuously = true
            v.isPlaying = true
            content.addSubview(v)
            views.append(v)
        }
        scene.rootNode.addChildNode(head)
        scene.rootNode.addChildNode(sky)

        let ball = SCNSphere(radius: 0.007)
        ball.firstMaterial?.lightingModel = .constant
        ball.firstMaterial?.diffuse.contents = UIColor.white
        ball.firstMaterial?.readsFromDepthBuffer = false
        cursor.geometry = ball
        cursor.renderingOrder = 100
        scene.rootNode.addChildNode(cursor)

        menu = MainMenu(controller: self)
        scene.rootNode.addChildNode(menu)

        // اللمس: يضغط مكان إصبعك، والسحب يمرر أو يحرك
        let touch = UILongPressGestureRecognizer(target: self, action: #selector(touched(_:)))
        touch.minimumPressDuration = 0
        touch.cancelsTouchesInView = false
        view.addGestureRecognizer(touch)

        hand.onUpdate = { [weak self] point, pinch in self?.handUpdate(point, pinch) }
        try? AVAudioSession.sharedInstance().setCategory(.playback)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
        session.delegate = self
        let config = ARWorldTrackingConfiguration()
        // دقة كاميرا أقل = حمل أقل
        if let format = ARWorldTrackingConfiguration.supportedVideoFormats
            .filter({ $0.imageResolution.width >= 1280 })
            .min(by: { $0.imageResolution.width < $1.imageResolution.width }) {
            config.videoFormat = format
        }
        session.run(config)
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 20, repeats: true) { [weak self] _ in
            self?.windows.forEach { ($0 as? BrowserWindow)?.refresh() }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        content.frame = view.bounds
        let b = view.bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for i in 0..<2 {
            let w = stereo ? b.width / 2 : b.width
            let r = CGRect(x: stereo ? CGFloat(i) * w : 0, y: 0, width: w, height: b.height)
            views[i].frame = r
            cameraLayers[i].frame = r
            views[i].isHidden = !stereo && i == 1
        }
        updateCameraLayers()
        CATransaction.commit()
        eyes[0].simdPosition.x = stereo ? -0.032 : 0
        updateProjection()
    }

    /// طبقة الكاميرا الثانية تظهر فقط في وضع النظارة (كانت تظهر خطأً وتغطي الواجهة)
    private func updateCameraLayers() {
        guard cameraLayers.count == 2 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for i in 0..<2 {
            cameraLayers[i].isHidden = (!stereo && i == 1) || environment != .room
        }
        CATransaction.commit()
    }

    private func updateProjection() {
        let size = views[0].bounds.size
        guard size.width > 0, intrinsics[0][0] > 1 else { return }
        let scale = max(size.width / imageSize.width, size.height / imageSize.height)
        let focal = CGFloat(intrinsics[1][1]) * scale
        let fov = 2 * atan(size.height / 2 / focal) * 180 / .pi
        eyes.forEach { $0.camera?.fieldOfView = fov }
    }

    // MARK: ARKit

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        // دعم مسك الهاتف أفقياً من الجهتين
        flipped = view.window?.windowScene?.interfaceOrientation == .landscapeLeft
        let roll = simd_float4x4(simd_quatf(angle: flipped ? .pi : 0, axis: simd_float3(0, 0, 1)))
        head.simdTransform = frame.camera.transform * roll
        sky.simdPosition = head.simdPosition
        intrinsics = frame.camera.intrinsics
        imageSize = frame.camera.imageResolution
        if flipped {
            intrinsics[2][0] = Float(imageSize.width) - intrinsics[2][0]
            intrinsics[2][1] = Float(imageSize.height) - intrinsics[2][1]
        }
        frameCount += 1
        if frameCount % 60 == 1 { updateProjection() }
        if needsRecenter, frameCount > 15 { recenter() }

        if environment == .room, frameCount % 2 == 0 {
            var image = CIImage(cvPixelBuffer: frame.capturedImage)
            if flipped { image = image.oriented(.down) }
            let shrink = min(1, 1280 / image.extent.width)
            image = image.transformed(by: CGAffineTransform(scaleX: shrink, y: shrink))
            if let cg = ciContext.createCGImage(image, from: image.extent) {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                cameraLayers.forEach { $0.contents = cg }
                CATransaction.commit()
            }
        }
        if handEnabled, frameCount % 3 == 0 {
            hand.process(frame.capturedImage, orientation: flipped ? .down : .up)
        }
        updatePointer()
    }

    // MARK: المؤشر

    private var gazeRay: Ray {
        Ray(origin: head.simdWorldPosition, dir: simd_normalize(head.simdWorldFront))
    }

    private var mouseRay: Ray {
        let px = Float(mouse.x * imageSize.width), py = Float((1 - mouse.y) * imageSize.height)
        let local = simd_float3((px - intrinsics[2][0]) / intrinsics[0][0],
                                -(py - intrinsics[2][1]) / intrinsics[1][1], -1)
        let dir = simd_act(head.simdWorldOrientation, local)
        return Ray(origin: head.simdWorldPosition, dir: simd_normalize(dir))
    }

    private func hit(_ ray: Ray) -> Hit? {
        let from = SCNVector3(ray.origin)
        let to = SCNVector3(ray.origin + ray.dir * 10)
        let results = scene.rootNode.hitTestWithSegment(from: from, to: to,
            options: [SCNHitTestOption.searchMode.rawValue: SCNHitTestSearchMode.all.rawValue,
                      SCNHitTestOption.backFaceCulling.rawValue: false])
        let sorted = results.filter { $0.node is Panel }.sorted {
            simd_distance(simd_float3($0.worldCoordinates), ray.origin) <
            simd_distance(simd_float3($1.worldCoordinates), ray.origin)
        }
        guard let r = sorted.first, let panel = r.node as? Panel else { return nil }
        let uv = r.textureCoordinates(withMappingChannel: 0)
        return Hit(panel: panel, point: panel.point(fromUV: uv), world: simd_float3(r.worldCoordinates))
    }

    private func updatePointer() {
        if touching { return }
        // حركة ناعمة: ثابتة عند الحركة الصغيرة وسريعة عند الكبيرة
        let d = hypot(mouseTarget.x - mouse.x, mouseTarget.y - mouse.y)
        let k = min(0.8, max(0.15, d * 10))
        mouse.x += (mouseTarget.x - mouse.x) * k
        mouse.y += (mouseTarget.y - mouse.y) * k

        let useGaze = gazeEnabled && Date().timeIntervalSince(handSeen) > 1
        let ray = useGaze ? gazeRay : mouseRay
        let target = hit(ray)
        cursor.simdPosition = target.map { $0.world - ray.dir * 0.01 } ?? ray.origin + ray.dir * 1.2
        cursor.isHidden = !handEnabled && !gazeEnabled
        cursor.opacity = useGaze || Date().timeIntervalSince(handSeen) < 0.5 ? 1 : 0.4

        if hovered !== target?.panel { hovered?.hover(at: nil) }
        hovered = target?.panel
        target?.panel.hover(at: target?.point)

        if useGaze {
            gaze(target)
        } else {
            gazeKey = ""
            cursor.simdScale = simd_float3(repeating: pinched ? 0.6 : 1)
            if pinched { pointerMove(ray) }
        }
    }

    // MARK: الضغط والسحب (مشترك بين اليد واللمس)

    /// إذا أخطأ الضغط الأزرار بقليل نبحث حوله بمخروط صغير (يسهل ضغط أزرار الحواف)
    private func nearbyHit(_ ray: Ray) -> Hit? {
        let up = abs(ray.dir.y) > 0.95 ? simd_float3(1, 0, 0) : simd_float3(0, 1, 0)
        let u = simd_normalize(simd_cross(ray.dir, up))
        let v = simd_cross(ray.dir, u)
        let radius = tan(Float(3.0) * .pi / 180)
        for step in 0..<8 {
            let a = Float(step) * .pi / 4
            let dir = simd_normalize(ray.dir + (u * cos(a) + v * sin(a)) * radius)
            if let h = hit(Ray(origin: ray.origin, dir: dir)),
               h.panel.onDrag != nil || !h.panel.hotspots.isEmpty { return h }
        }
        return nil
    }

    private func pointerDown(_ ray: Ray) {
        guard let h = hit(ray) ?? nearbyHit(ray) else { return }
        pressed = h.panel
        pressPoint = h.point
        lastPoint = h.point
        scrolled = false
        h.panel.onDragBegan?(ray)
    }

    private func pointerMove(_ ray: Ray) {
        guard let pressed else { return }
        if pressed.onDrag != nil {
            pressed.onDrag?(ray)
        } else if let t = hit(ray), t.panel === pressed {
            if hypot(t.point.x - pressPoint.x, t.point.y - pressPoint.y) > 28 { scrolled = true }
            if scrolled, let scroll = pressed.onScroll {
                scroll((lastPoint.x - t.point.x) * 1.5, (lastPoint.y - t.point.y) * 1.5, t.point)
                lastPoint = t.point
            }
        }
    }

    private func pointerUp() {
        if let pressed, pressed.onDrag == nil, !scrolled { pressed.click(at: pressPoint) }
        pressed = nil
    }

    /// تثبيت النظر على زر لمدة ثانية ونصف يضغطه
    private func gaze(_ target: Hit?) {
        guard gazeEnabled, pressed == nil, let target else {
            gazeKey = ""
            cursor.simdScale = simd_float3(repeating: 1)
            return
        }
        // فقط الأزرار، حتى لا يضغط على صفحات الويب من تلقاء نفسه
        let panel = target.panel
        guard let spot = panel.hotspots.first(where: { $0.rect.contains(target.point) }) else {
            gazeKey = ""
            cursor.simdScale = simd_float3(repeating: 1)
            return
        }
        let key = "\(ObjectIdentifier(panel).hashValue)-\(spot.rect)"
        if key != gazeKey {
            gazeKey = key
            gazeStart = Date()
            gazeFired = false
        }
        let progress = Float(Date().timeIntervalSince(gazeStart) / 1.5)
        cursor.simdScale = simd_float3(repeating: gazeFired ? 1 : 1 + min(progress, 1) * 1.5)
        if progress >= 1, !gazeFired {
            gazeFired = true
            spot.action()
        }
    }

    private func handUpdate(_ point: CGPoint?, _ pinch: Bool) {
        guard handEnabled, !touching else { return }
        if let point {
            handSeen = Date()
            // تكبير الحركة حتى تصل للأطراف دون مد اليد كثيراً
            let p = CGPoint(x: min(0.99, max(0.01, 0.5 + (point.x - 0.5) * 1.7)),
                            y: min(0.99, max(0.01, 0.5 + (point.y - 0.5) * 1.7)))
            // أثناء القرص يبقى الماوس ثابتاً حتى تسحب بوضوح
            if let a = pinchAnchor {
                if hypot(p.x - a.x, p.y - a.y) > 0.05 { pinchAnchor = nil; mouseTarget = p }
            } else {
                mouseTarget = p
            }
        }
        if pinch == pinched { return }
        pinched = pinch
        if pinch {
            pinchAnchor = mouseTarget
            mouseTarget = mouse
            pointerDown(mouseRay)
        } else {
            pinchAnchor = nil
            pointerUp()
        }
    }

    private func screenRay(_ p: CGPoint) -> Ray? {
        let index = stereo && p.x > view.bounds.width / 2 ? 1 : 0
        let v = views[index]
        let q = view.convert(p, to: v)
        let near = simd_float3(v.unprojectPoint(SCNVector3(Float(q.x), Float(q.y), 0)))
        let far = simd_float3(v.unprojectPoint(SCNVector3(Float(q.x), Float(q.y), 1)))
        if simd_distance(near, far) < 0.0001 { return nil }
        return Ray(origin: near, dir: simd_normalize(far - near))
    }

    @objc private func touched(_ g: UILongPressGestureRecognizer) {
        let ray = screenRay(g.location(in: view))
        switch g.state {
        case .began:
            touching = true
            pressed = nil
            if let ray { pointerDown(ray) }
        case .changed:
            if let ray { pointerMove(ray) }
        case .ended:
            pointerUp()
            touching = false
        default:
            pressed = nil
            touching = false
        }
    }

    // MARK: ترتيب النوافذ

    func face(_ node: SCNNode) {
        let d = node.simdWorldPosition - head.simdWorldPosition
        node.simdEulerAngles = simd_float3(0, atan2(-d.x, -d.z), 0)
    }

    private func place(_ node: SCNNode, distance: Float, y: Float, side: Float = 0) {
        var f = head.simdWorldFront
        f.y = 0
        f = simd_length(f) < 0.01 ? simd_float3(0, 0, -1) : simd_normalize(f)
        let right = simd_normalize(simd_cross(f, simd_float3(0, 1, 0)))
        node.simdPosition = head.simdWorldPosition + f * distance + right * side + simd_float3(0, y, 0)
        face(node)
    }

    func recenter() {
        needsRecenter = false
        if windows.isEmpty {
            place(menu, distance: 1.2, y: 0)
        } else {
            place(menu, distance: 1.1, y: -0.2, side: -1.0)
        }
        for (i, w) in windows.enumerated() {
            let side: Float = [0, 0.95, -0.95, 0.5][i % 4]
            place(w, distance: 1.4, y: i % 4 == 3 ? 0.75 : 0.1, side: side)
        }
        if keyboard.parent != nil { placeKeyboard() }
    }

    func add(_ window: FloatingWindow) {
        window.curved = curvedScreens
        window.layout()
        windows.append(window)
        window.opacity = 0
        window.runAction(.fadeIn(duration: 0.3))
        scene.rootNode.addChildNode(window)
        recenter()
    }

    func didClose(_ window: FloatingWindow) {
        windows.removeAll { $0 === window }
        if keyboard.target === window { keyboard.removeFromParentNode() }
        if windows.isEmpty { place(menu, distance: 1.2, y: 0) }
    }

    /// الحاوية التي توضع فيها صفحات الويب (تستعملها النوافذ المنبثقة أيضاً)
    var browserHost: UIView { view.viewForBrowsers(below: content) }

    func open(_ site: Site) {
        if let s = site.url, let url = URL(string: s) {
            add(BrowserWindow(url: url, site: site, configuration: nil, desktop: site.desktop,
                              host: browserHost, controller: self))
        } else {
            add(GalleryWindow(controller: self))
        }
    }

    func closeAll() {
        windows.forEach { $0.close() }
    }

    private func placeKeyboard() {
        place(keyboard, distance: 0.85, y: -0.5)
        keyboard.simdEulerAngles.x = -0.5
    }

    func toggleKeyboard(for window: BrowserWindow) {
        if keyboard.parent != nil, keyboard.target === window {
            keyboard.removeFromParentNode()
            return
        }
        showKeyboard(for: window)
    }

    func showKeyboard(for window: BrowserWindow) {
        keyboard.target = window
        if keyboard.parent != nil { return }
        scene.rootNode.addChildNode(keyboard)
        placeKeyboard()
    }

    /// يكتب كلامك في الحقل المحدد (اضغط على حقل البحث أولاً)
    func voiceInput(for window: BrowserWindow) {
        cursor.geometry?.firstMaterial?.diffuse.contents = UIColor.systemRed
        voice.listen { [weak window] text in window?.type(text) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            self?.cursor.geometry?.firstMaterial?.diffuse.contents = UIColor.white
        }
    }
}

private extension UIView {
    /// حاوية خلف شاشة العرض توضع فيها صفحات الويب
    func viewForBrowsers(below top: UIView) -> UIView {
        if let v = viewWithTag(77) { return v }
        let v = UIView(frame: bounds)
        v.tag = 77
        v.isUserInteractionEnabled = false
        insertSubview(v, belowSubview: top)
        return v
    }
}
