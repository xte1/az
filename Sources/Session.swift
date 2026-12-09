import WebKit

/// يحفظ جلسات تسجيل الدخول (الكوكيز) ويرجعها عند فتح التطبيق مرة ثانية
final class SessionStore {
    static let shared = SessionStore()
    private static let key = "azawy.cookies.v2"
    private var restored = false
    private var waiting: [() -> Void] = []
    private var pending: DispatchWorkItem?

    private var store: WKHTTPCookieStore { WKWebsiteDataStore.default().httpCookieStore }

    /// ينفذ الكود بعد استرجاع الجلسات (حتى لا تُفتح الصفحة قبل رجوع تسجيل الدخول)
    func whenReady(_ block: @escaping () -> Void) {
        if restored { block() } else { waiting.append(block) }
    }

    func restore() {
        let saved = (UserDefaults.standard.array(forKey: SessionStore.key) as? [[String: Any]]) ?? []
        store.getAllCookies { [weak self] existing in
            guard let self else { return }
            // لا نكتب فوق كوكي موجود وأحدث
            let have = Set(existing.map { "\($0.domain)|\($0.path)|\($0.name)" })
            let cookies = saved.compactMap(SessionStore.cookie(from:)).filter {
                !have.contains("\($0.domain)|\($0.path)|\($0.name)")
            }
            let group = DispatchGroup()
            for c in cookies {
                group.enter()
                self.store.setCookie(c) { group.leave() }
            }
            group.notify(queue: .main) { [weak self] in
                guard let self else { return }
                self.restored = true
                let blocks = self.waiting
                self.waiting = []
                blocks.forEach { $0() }
            }
        }
    }

    func save() {
        store.getAllCookies { cookies in
            // كوكيز الجلسة تنتهي عند إغلاق التطبيق، فنمدد عمرها سنة حتى تبقى مسجلاً دخولك
            let year = Date().addingTimeInterval(365 * 24 * 3600)
            let list: [[String: Any]] = cookies.map { c in
                var d: [String: Any] = [
                    "name": c.name, "value": c.value, "domain": c.domain, "path": c.path,
                    "secure": c.isSecure, "http": c.isHTTPOnly,
                    "expires": (c.expiresDate ?? year).timeIntervalSince1970
                ]
                if let s = c.sameSitePolicy?.rawValue { d["same"] = s }
                return d
            }
            UserDefaults.standard.set(list, forKey: SessionStore.key)
        }
    }

    /// حفظ بعد ثوانٍ من آخر تحميل صفحة (لتثبيت تسجيل الدخول فوراً)
    func saveSoon() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.save() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    private static func cookie(from d: [String: Any]) -> HTTPCookie? {
        guard let name = d["name"] as? String, let value = d["value"] as? String,
              let domain = d["domain"] as? String, let path = d["path"] as? String else { return nil }
        var p: [HTTPCookiePropertyKey: Any] = [.name: name, .value: value, .domain: domain, .path: path]
        if let t = d["expires"] as? Double {
            let date = Date(timeIntervalSince1970: t)
            if date < Date() { return nil }
            p[.expires] = date
        }
        if (d["secure"] as? Bool) == true { p[.secure] = "TRUE" }
        if (d["http"] as? Bool) == true { p[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
        if let s = d["same"] as? String { p[.sameSitePolicy] = s }
        return HTTPCookie(properties: p)
    }
}
