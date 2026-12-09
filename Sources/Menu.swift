import SceneKit
import UIKit

struct Site {
    let name: String
    let symbol: String
    let color: UIColor
    let url: String?   // nil = المعرض
    var icon = ""      // اسم أيقونة مخصصة اختيارية: icon-<الاسم>.png في مجلد Environments
    var desktop = false // يفتح كمتصفح كمبيوتر (واتساب ويب وتيليجرام وغيرها)
    var live = false    // يلتقط الصفحة مع الفيديو (للمواقع التي تمنع نقل صورة الفيديو)

    var image: UIImage? { UIImage(named: "icon-\(icon.isEmpty ? "gallery" : icon).png") }
}

private func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> UIColor {
    UIColor(red: r / 255, green: g / 255, blue: b / 255, alpha: 1)
}

let sites: [Site] = [
    Site(name: "يوتيوب", symbol: "play.rectangle.fill", color: .systemRed, url: "https://m.youtube.com", icon: "youtube"),
    Site(name: "إنستغرام", symbol: "camera.fill", color: rgb(214, 41, 118), url: "https://www.instagram.com", icon: "instagram", live: true),
    Site(name: "تيك توك", symbol: "music.note", color: .black, url: "https://www.tiktok.com", icon: "tiktok", live: true),
    Site(name: "واتساب", symbol: "phone.fill", color: rgb(37, 180, 90), url: "https://web.whatsapp.com", icon: "whatsapp", desktop: true),
    Site(name: "تيليجرام", symbol: "paperplane.fill", color: rgb(36, 150, 215), url: "https://web.telegram.org/k/", icon: "telegram", desktop: true),
    Site(name: "سناب شات", symbol: "face.smiling.fill", color: rgb(250, 200, 0), url: "https://web.snapchat.com", icon: "snapchat", desktop: true),
    Site(name: "فيسبوك", symbol: "person.2.fill", color: rgb(24, 119, 242), url: "https://m.facebook.com", icon: "facebook", live: true),
    Site(name: "ماسنجر", symbol: "message.fill", color: rgb(0, 132, 255), url: "https://www.messenger.com", icon: "messenger", desktop: true),
    Site(name: "X", symbol: "quote.bubble.fill", color: rgb(20, 20, 20), url: "https://x.com", icon: "x", live: true),
    Site(name: "بينترست", symbol: "pin.fill", color: rgb(230, 0, 35), url: "https://www.pinterest.com", icon: "pinterest"),
    Site(name: "سبوتيفاي", symbol: "headphones", color: rgb(30, 185, 84), url: "https://open.spotify.com", icon: "spotify", desktop: true),
    Site(name: "GitHub", symbol: "chevron.left.forwardslash.chevron.right", color: rgb(40, 44, 52), url: "https://github.com", icon: "github"),
    Site(name: "ريديت", symbol: "bubble.left.and.bubble.right.fill", color: rgb(255, 87, 0), url: "https://www.reddit.com", icon: "reddit"),
    Site(name: "ثريدز", symbol: "at", color: rgb(30, 30, 30), url: "https://www.threads.net", icon: "threads"),
    Site(name: "ديسكورد", symbol: "gamecontroller.fill", color: rgb(88, 101, 242), url: "https://discord.com/app", icon: "discord", desktop: true),
    Site(name: "تويتش", symbol: "tv.fill", color: rgb(145, 70, 255), url: "https://m.twitch.tv", icon: "twitch", live: true),
    Site(name: "لينكدإن", symbol: "briefcase.fill", color: rgb(10, 102, 194), url: "https://www.linkedin.com", icon: "linkedin"),
    Site(name: "جيميل", symbol: "envelope.fill", color: rgb(217, 48, 37), url: "https://mail.google.com", icon: "gmail"),
    Site(name: "الخرائط", symbol: "map.fill", color: rgb(52, 168, 83), url: "https://www.google.com/maps", icon: "maps"),
    Site(name: "درايف", symbol: "icloud.fill", color: rgb(251, 188, 4), url: "https://drive.google.com", icon: "drive"),
    Site(name: "الترجمة", symbol: "character.book.closed.fill", color: rgb(66, 133, 244), url: "https://translate.google.com", icon: "translate"),
    Site(name: "ساوند كلاود", symbol: "music.note.list", color: rgb(255, 85, 0), url: "https://m.soundcloud.com", icon: "soundcloud"),
    Site(name: "يوتيوب ميوزك", symbol: "play.circle.fill", color: rgb(255, 0, 51), url: "https://music.youtube.com", icon: "ytmusic"),
    Site(name: "أمازون", symbol: "cart.fill", color: rgb(255, 153, 0), url: "https://www.amazon.com", icon: "amazon"),
    Site(name: "ويكيبيديا", symbol: "book.fill", color: rgb(90, 90, 90), url: "https://ar.m.wikipedia.org", icon: "wikipedia"),
    Site(name: "الجزيرة", symbol: "newspaper.fill", color: rgb(190, 130, 20), url: "https://www.aljazeera.net", icon: "aljazeera"),
    Site(name: "ChatGPT", symbol: "bubble.left.fill", color: .darkGray, url: "https://chatgpt.com", icon: "chatgpt"),
    Site(name: "Gemini", symbol: "sparkles", color: .systemBlue, url: "https://gemini.google.com", icon: "gemini"),
    Site(name: "Claude", symbol: "asterisk", color: .systemOrange, url: "https://claude.ai", icon: "claude"),
    Site(name: "المتصفح", symbol: "safari", color: .darkGray, url: "https://www.google.com", icon: "google"),
    Site(name: "المعرض", symbol: "photo", color: .darkGray, url: nil)
]

/// القائمة الرئيسية: المواقع / البيئات / الإعدادات
final class MainMenu: Panel {
    enum Tab { case apps, environments, settings }
    private var tab = Tab.apps
    private var appPage = 0
    private let perPage = 10
    private weak var controller: MainViewController?

    init(controller: MainViewController) {
        self.controller = controller
        super.init(meters: CGSize(width: 0.9, height: 0.675), canvas: CGSize(width: 800, height: 600))
        reload()
    }
    required init?(coder: NSCoder) { fatalError() }

    func reload() {
        guard let c = controller else { return }
        var spots: [Hotspot] = []

        draw { _, _ in
            UIKitDraw.glass(CGRect(x: 270, y: 10, width: 260, height: 80), 40)
            let tabs: [(Tab, String)] = [(.settings, "slider.horizontal.3"),
                                         (.environments, "mountain.2.fill"),
                                         (.apps, "square.grid.2x2.fill")]
            for (i, t) in tabs.enumerated() {
                let r = CGRect(x: 280 + CGFloat(i) * 80, y: 15, width: 80, height: 70)
                if t.0 == tab { UIKitDraw.rounded(r, 35, UIColor(white: 1, alpha: 0.25)) }
                UIKitDraw.symbol(t.1, center: CGPoint(x: r.midX, y: r.midY), size: 28)
                spots.append(Hotspot(rect: r) { [weak self] in self?.tab = t.0; self?.reload() })
            }

            func circle(_ i: Int, of total: Int, _ name: String, _ symbol: String, _ color: UIColor,
                        selected: Bool, image: UIImage? = nil, action: @escaping () -> Void) {
                let row = i / 5, col = i % 5
                let count = max(1, min(5, total - row * 5))
                let x = 400 + (CGFloat(col) - CGFloat(count - 1) / 2) * 140
                let y = 175 + CGFloat(row) * 160
                let r = CGRect(x: x - 52, y: y - 52, width: 104, height: 104)
                if let ctx = UIGraphicsGetCurrentContext() {
                    var h: CGFloat = 0, sat: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
                    color.getHue(&h, saturation: &sat, brightness: &v, alpha: &a)
                    ctx.saveGState()
                    ctx.setShadow(offset: CGSize(width: 0, height: 8), blur: 16,
                                  color: UIColor(white: 0, alpha: 0.45).cgColor)
                    color.setFill()
                    ctx.fillEllipse(in: r)
                    ctx.restoreGState()
                    ctx.saveGState()
                    ctx.addEllipse(in: r)
                    ctx.clip()
                    UIKitDraw.gradient(r, UIColor(hue: h, saturation: sat * 0.6, brightness: min(1, v + 0.3), alpha: 1),
                                       UIColor(hue: h, saturation: sat, brightness: v * 0.8, alpha: 1))
                    UIColor(white: 1, alpha: 0.16).setFill()
                    ctx.fillEllipse(in: CGRect(x: r.minX + 10, y: r.minY - 30, width: r.width - 20, height: 70))
                    ctx.restoreGState()
                    UIColor(white: 1, alpha: 0.4).setStroke()
                    let rim = UIBezierPath(ovalIn: r.insetBy(dx: 1, dy: 1))
                    rim.lineWidth = 2
                    rim.stroke()
                }
                if selected {
                    UIColor.white.setStroke()
                    let ring = UIBezierPath(ovalIn: r.insetBy(dx: 3, dy: 3))
                    ring.lineWidth = 6
                    ring.stroke()
                }
                if let image, let ctx = UIGraphicsGetCurrentContext() {
                    ctx.saveGState()
                    ctx.addEllipse(in: r)
                    ctx.clip()
                    image.draw(in: r)
                    ctx.restoreGState()
                } else {
                    UIKitDraw.symbol(symbol, center: CGPoint(x: x, y: y), size: 44)
                }
                                UIKitDraw.text(name, in: CGRect(x: x - 65, y: y + 58, width: 130, height: 32), size: 20)
                spots.append(Hotspot(rect: r, action: action))
            }

            func button(_ title: String, _ r: CGRect, action: @escaping () -> Void) {
                UIKitDraw.glass(r, r.height / 2)
                UIKitDraw.text(title, in: r, size: 26)
                spots.append(Hotspot(rect: r, action: action))
            }

            switch tab {
            case .apps:
                let pages = max(1, (sites.count + perPage - 1) / perPage)
                if appPage >= pages { appPage = 0 }
                let start = appPage * perPage
                let slice = Array(sites[start..<min(start + perPage, sites.count)])
                for (i, s) in slice.enumerated() {
                    circle(i, of: slice.count, s.name, s.symbol, s.color, selected: false, image: s.image) { [weak c] in c?.open(s) }
                }
                if pages > 1 {
                    // أزرار التنقل بين صفحات التطبيقات
                    let prev = CGRect(x: 250, y: 435, width: 110, height: 56)
                    let next = CGRect(x: 440, y: 435, width: 110, height: 56)
                    UIKitDraw.glass(prev, 28)
                    UIKitDraw.symbol("chevron.right", center: CGPoint(x: prev.midX, y: prev.midY), size: 26)
                    UIKitDraw.glass(next, 28)
                    UIKitDraw.symbol("chevron.left", center: CGPoint(x: next.midX, y: next.midY), size: 26)
                    UIKitDraw.text("\(appPage + 1) / \(pages)", in: CGRect(x: 360, y: 435, width: 80, height: 56), size: 24)
                    spots.append(Hotspot(rect: prev) { [weak self] in
                        guard let self else { return }
                        self.appPage = (self.appPage + pages - 1) % pages
                        self.reload()
                    })
                    spots.append(Hotspot(rect: next) { [weak self] in
                        guard let self else { return }
                        self.appPage = (self.appPage + 1) % pages
                        self.reload()
                    })
                }
                button("رتّب قدامي", CGRect(x: 180, y: 510, width: 210, height: 66)) { [weak c] in c?.recenter() }
                button("إغلاق الكل", CGRect(x: 410, y: 510, width: 210, height: 66)) { [weak c] in c?.closeAll() }
            case .environments:
                let all = VREnvironment.allCases.map { $0 }
                for (i, e) in all.enumerated() {
                    circle(i, of: all.count, e.title, e.symbol, e.color, selected: c.environment == e) { [weak self, weak c] in
                        c?.environment = e
                        self?.reload()
                    }
                }
            case .settings:
                button(c.stereo ? "وضع النظارة: مفعّل" : "وضع النظارة: متوقف",
                       CGRect(x: 180, y: 130, width: 440, height: 75)) { [weak self, weak c] in
                    c?.stereo.toggle(); self?.reload() }
                button(c.gazeEnabled ? "التحديد بالنظر: مفعّل" : "التحديد بالنظر: متوقف",
                       CGRect(x: 180, y: 220, width: 440, height: 75)) { [weak self, weak c] in
                    c?.gazeEnabled.toggle(); self?.reload() }
                button(c.handEnabled ? "تتبع اليد: مفعّل" : "تتبع اليد: متوقف",
                       CGRect(x: 180, y: 310, width: 440, height: 75)) { [weak self, weak c] in
                    c?.handEnabled.toggle(); self?.reload() }
                button(c.curvedScreens ? "انحناء الشاشات: مفعّل" : "انحناء الشاشات: متوقف",
                       CGRect(x: 180, y: 400, width: 440, height: 75)) { [weak self, weak c] in
                    c?.curvedScreens.toggle(); self?.reload() }
                button("رتّب قدامي", CGRect(x: 295, y: 495, width: 210, height: 70)) { [weak c] in c?.recenter() }
            }
        }
        hotspots = spots
    }
}

/// لوحة مفاتيح عربية / إنجليزية (كبير وصغير) مع الرموز
final class Keyboard: Panel {
    weak var target: BrowserWindow?
    private var arabic = true
    private var symbols = false
    private var shift = 0 // 0 صغير، 1 حرف واحد كبير، 2 كابتل ثابت

    init() {
        super.init(meters: CGSize(width: 0.8, height: 0.35), canvas: CGSize(width: 960, height: 420))
        reload()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func press(_ k: String) {
        target?.type(k)
        if shift == 1 {
            shift = 0
            reload()
        }
    }

    private func reload() {
        let digits = "1234567890".map(String.init)
        let rows: [String]
        if symbols {
            rows = ["@#$&%*-+()", "!\"':;/?_=~", ".,<>[]{}\\|^€"]
        } else if arabic {
            rows = ["ضصثقفغعهخحج", "شسيبلاتنمكط", "ئءؤرىةوزظذد"]
        } else {
            let english = ["qwertyuiop", "asdfghjkl", "zxcvbnm.@"]
            rows = shift > 0 ? english.map { $0.uppercased() } : english
        }
        let letters = rows.map { $0.map(String.init) }
        let rtl = arabic && !symbols
        var spots: [Hotspot] = []
        draw { _, size in
            UIKitDraw.glass(CGRect(origin: .zero, size: size), 40)
            func key(_ label: String, _ r: CGRect, active: Bool = false, _ action: @escaping () -> Void) {
                UIKitDraw.rounded(r.insetBy(dx: 4, dy: 4), 12, UIColor(white: 1, alpha: active ? 0.45 : 0.14))
                UIKitDraw.text(label, in: r, size: 32)
                spots.append(Hotspot(rect: r, action: action))
            }
            for (row, keys) in ([digits] + letters).enumerated() {
                let w = 940 / CGFloat(keys.count)
                for (i, k) in keys.enumerated() {
                    // العربية تبدأ من اليمين
                    let col = (rtl && row > 0) ? keys.count - 1 - i : i
                    key(k, CGRect(x: 10 + CGFloat(col) * w, y: 10 + CGFloat(row) * 80, width: w, height: 80)) {
                        [weak self] in self?.press(k) }
                }
            }
            key(arabic ? "EN" : "ع", CGRect(x: 10, y: 330, width: 100, height: 80)) { [weak self] in
                self?.arabic.toggle(); self?.symbols = false; self?.reload() }
            key(symbols ? "ABC" : "@#$", CGRect(x: 110, y: 330, width: 120, height: 80), active: symbols) {
                [weak self] in self?.symbols.toggle(); self?.reload() }
            key(shift == 2 ? "⇪" : "⇧", CGRect(x: 230, y: 330, width: 100, height: 80), active: shift > 0) {
                [weak self] in
                guard let self else { return }
                if self.arabic { self.arabic = false }
                self.symbols = false
                self.shift = (self.shift + 1) % 3
                self.reload() }
            key("مسافة", CGRect(x: 330, y: 330, width: 320, height: 80)) { [weak self] in self?.target?.type(" ") }
            key("⌫", CGRect(x: 650, y: 330, width: 100, height: 80)) { [weak self] in self?.target?.backspace() }
            key("⏎", CGRect(x: 750, y: 330, width: 100, height: 80)) { [weak self] in self?.target?.enter() }
            key("✕", CGRect(x: 850, y: 330, width: 100, height: 80)) { [weak self] in self?.removeFromParentNode() }
        }
        hotspots = spots
    }
}
