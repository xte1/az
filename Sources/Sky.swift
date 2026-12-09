import SceneKit
import AVFoundation
import UIKit

/// كرة كبيرة حول المستخدم تعرض المنظر
final class Sky: SCNNode {
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private let material = SCNMaterial()

    override init() {
        super.init()
        let sphere = SCNSphere(radius: 30)
        sphere.segmentCount = 96
        material.lightingModel = .constant
        material.isDoubleSided = true
        material.writesToDepthBuffer = false
        material.diffuse.wrapS = .repeat
        material.diffuse.mipFilter = .linear
        sphere.materials = [material]
        geometry = sphere
        scale = SCNVector3(-1, 1, 1) // حتى لا تظهر الصورة معكوسة من الداخل
        renderingOrder = -100
        isHidden = true
    }
    required init?(coder: NSCoder) { fatalError() }

    // ملاحظة: أُزيل شيدر الحركة القديم (كان مكتوباً بلغة GLSL ولا يعمل على Metal،
    // فكان يعطي لوناً واحداً بدل الصورة).
    func show(_ environment: VREnvironment) {
        player?.pause()
        player = nil
        looper = nil
        if environment == .room {
            material.diffuse.contents = nil
            isHidden = true
            return
        }
        isHidden = false
        // السينما: كرة سوداء (بدل خلفية المشهد التي كانت تخرب عرض الواجهة)
        if environment == .cinema {
            material.diffuse.contents = UIColor(white: 0.015, alpha: 1)
            return
        }
        // فيديو 360 خاص بك (مثل lake.mp4) له الأولوية
        if let url = Bundle.main.url(forResource: "\(environment)", withExtension: "mp4") {
            let q = AVQueuePlayer()
            q.isMuted = true
            looper = AVPlayerLooper(player: q, templateItem: AVPlayerItem(url: url))
            player = q
            material.diffuse.contents = q
            q.play()
            return
        }
        material.diffuse.contents = environment.background
    }
}
