import SceneKit
import UIKit
import WebKit
import AVFoundation

// MARK: - نافذة المتصفح

final class BrowserWindow: FloatingWindow, WKNavigationDelegate, WKUIDelegate {
    let web: WKWebView

    private static let mobileUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
    // واتساب ويب وتيليجرام وغيرها ترفض متصفح الهاتف وتطلب متصفح الكمبيوتر
    private static let desktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
    private static let portraitSize = CGSize(width: 430, height: 800)
    private static let landscapeSize = CGSize(width: 1000, height: 640)

    private static func meters(for size: CGSize) -> CGSize {
        CGSize(width: size.width * 0.00116, height: size.height * 0.00116)
    }

    /// يمنع كيبورد الهاتف ويبقي الفيديو داخل الصفحة
    private static let pageScript = #"""
    (function(){
      var sel='input,textarea,[contenteditable]';
      function fix(e){ if(e&&e.setAttribute){ e.setAttribute('inputmode','none'); } }
      function inline(v){ v.setAttribute('playsinline',''); v.setAttribute('webkit-playsinline',''); }
      function scan(){
        document.querySelectorAll(sel).forEach(fix);
        document.querySelectorAll('video').forEach(inline);
      }
      document.addEventListener('focusin',function(ev){ fix(ev.composedPath()[0]); },true);
      new MutationObserver(scan).observe(document,{childList:true,subtree:true});
      scan();
    })();
    """#

    /// أدوات التحكم: ضغط ولمس وتمرير وسحب حقيقي الشكل (تيك توك وغيره يحتاجون أحداث لمس لا مجرد click)
    private static let toolsScript = #"""
    (function(){
      if(window.__azy) return;
      var A = window.__azy = {};
      var acc = 0, lastFlip = 0;

      function mouseLike(el, type, x, y, ctor, extra){
        var down = (type.indexOf('down') >= 0);
        var o = {bubbles:true, cancelable:true, composed:true, view:window,
                 clientX:x, clientY:y, screenX:x, screenY:y, button:0, buttons:down?1:0, detail:1};
        if(extra){ for(var k in extra){ o[k] = extra[k]; } }
        try{
          var C = ctor || window.MouseEvent;
          return el.dispatchEvent(new C(type, o));
        }catch(err){ return true; }
      }

      function touch(type, el, x, y){
        var ending = (type === 'touchend' || type === 'touchcancel');
        try{
          if(typeof Touch === 'function' && typeof TouchEvent === 'function'){
            var t = new Touch({identifier:7, target:el, clientX:x, clientY:y, screenX:x, screenY:y,
                               pageX:x+window.pageXOffset, pageY:y+window.pageYOffset,
                               radiusX:2, radiusY:2, force:1});
            var list = ending ? [] : [t];
            return el.dispatchEvent(new TouchEvent(type, {bubbles:true, cancelable:true, composed:true,
                   view:window, touches:list, targetTouches:list, changedTouches:[t]}));
          }
        }catch(e1){}
        try{
          if(document.createTouch && document.createTouchList){
            var t2 = document.createTouch(window, el, 7, x, y, x, y);
            var one = document.createTouchList(t2), none = document.createTouchList();
            var ev = document.createEvent('TouchEvent');
            ev.initTouchEvent(type, true, true, window, 1, x, y, x, y, false, false, false, false,
                              ending ? none : one, ending ? none : one, one, 1, 0);
            return el.dispatchEvent(ev);
          }
        }catch(e2){}
        return true;
      }

      // ضغطة كاملة كما يفعلها الإصبع. ترجع 1 إذا كانت على حقل إدخال
      A.tap = function(x, y){
        var el = document.elementFromPoint(x, y);
        if(!el) return 0;
        var field = el.closest ? el.closest('input,textarea,[contenteditable=""],[contenteditable="true"]') : null;
        var PE = window.PointerEvent;
        var pe = {pointerId:7, pointerType:'touch', isPrimary:true, width:2, height:2, pressure:0.5};
        mouseLike(el, 'pointerover', x, y, PE, pe);
        mouseLike(el, 'pointerdown', x, y, PE, pe);
        touch('touchstart', el, x, y);
        mouseLike(el, 'pointerup', x, y, PE, pe);
        var ok = touch('touchend', el, x, y);
        if(ok !== false){
          mouseLike(el, 'mouseover', x, y);
          mouseLike(el, 'mousemove', x, y);
          mouseLike(el, 'mousedown', x, y);
          if(field){ field.setAttribute('inputmode', 'none'); field.focus(); }
          mouseLike(el, 'mouseup', x, y);
          mouseLike(el, 'click', x, y);
        }
        if(field){ try{ field.focus(); }catch(e){} return 1; }
        return 0;
      };

      A.swipe = function(d){
        var w = innerWidth, h = innerHeight, x = w / 2;
        var y0 = h * (d > 0 ? 0.75 : 0.25), y1 = h * (d > 0 ? 0.25 : 0.75);
        var el = document.elementFromPoint(x, h / 2) || document.body;
        var PE = window.PointerEvent;
        var pe = {pointerId:8, pointerType:'touch', isPrimary:true, pressure:0.5};
        mouseLike(el, 'pointerdown', x, y0, PE, pe);
        touch('touchstart', el, x, y0);
        var i = 0, n = 8;
        (function step(){
          i++;
          var y = y0 + (y1 - y0) * i / n;
          mouseLike(el, 'pointermove', x, y, PE, pe);
          touch('touchmove', el, x, y);
          if(i < n){ setTimeout(step, 16); }
          else {
            mouseLike(el, 'pointerup', x, y1, PE, pe);
            touch('touchend', el, x, y1);
          }
        })();
      };

      A.wheel = function(x, y, dy){
        var el = document.elementFromPoint(x, y) || document.body;
        try{
          el.dispatchEvent(new WheelEvent('wheel', {bubbles:true, cancelable:true, composed:true,
            deltaY:dy, deltaMode:0, clientX:x, clientY:y, view:window}));
        }catch(e){}
      };

      A.key = function(d){
        var k = d > 0 ? 'ArrowDown' : 'ArrowUp', c = d > 0 ? 40 : 38;
        var t = document.activeElement || document.body;
        ['keydown', 'keyup'].forEach(function(type){
          try{ t.dispatchEvent(new KeyboardEvent(type, {key:k, code:k, keyCode:c, which:c, bubbles:true})); }catch(e){}
        });
      };

      function bigScroller(){
        var best = null, area = 0;
        var els = document.querySelectorAll('div,main,section,ul');
        for(var i = 0; i < els.length; i++){
          var e = els[i];
          if(e.scrollHeight > e.clientHeight + 50 && e.clientHeight > innerHeight * 0.5){
            var o = getComputedStyle(e).overflowY;
            if(o !== 'visible'){
              var a = e.clientWidth * e.clientHeight;
              if(a > area){ best = e; area = a; }
            }
          }
        }
        return best;
      }

      function nativeScroller(x, y){
        var e = document.elementFromPoint(x, y);
        while(e && e !== document.body && e !== document.documentElement){
          var s = getComputedStyle(e);
          if(e.scrollHeight > e.clientHeight + 5 && /(auto|scroll)/.test(s.overflowY)) return e;
          if(e.scrollWidth > e.clientWidth + 5 && /(auto|scroll)/.test(s.overflowX)) return e;
          e = e.parentElement;
        }
        var d = document.scrollingElement || document.documentElement;
        return d.scrollHeight > innerHeight + 5 ? d : null;
      }

      // الفيديو التالي/السابق: ننتقل بالتمرير، وإن لم يتغير شيء نجرب السحب ثم العجلة ثم الأسهم
      A.flip = function(d, given){
        var sc = given || bigScroller() || document.scrollingElement || document.documentElement;
        var whole = (sc === document.scrollingElement || sc === document.documentElement);
        var step = whole ? innerHeight * 0.85 : sc.clientHeight;
        function sig(){
          var v = document.querySelector('video');
          return location.href + '|' + (v ? (v.currentSrc || v.src || '') : '') + '|' + sc.scrollTop;
        }
        var s0 = sig();
        try{ sc.scrollBy({top: d * step, behavior: 'smooth'}); }catch(e){ sc.scrollTop += d * step; }
        var steps = [
          function(){ A.swipe(d); },
          function(){ A.wheel(innerWidth / 2, innerHeight / 2, d * innerHeight * 0.6); },
          function(){ A.key(d); }
        ];
        var i = 0;
        (function next(){
          setTimeout(function(){
            if(sig() !== s0 || i >= steps.length) return;
            steps[i++]();
            next();
          }, i === 0 ? 650 : 750);
        })();
      };

      // سحب الإصبع على الصفحة
      A.scrollAt = function(x, y, dx, dy){
        var sc = nativeScroller(x, y);
        var now = Date.now();
        var snaps = !!sc && (getComputedStyle(sc).scrollSnapType || 'none') !== 'none';
        if(sc && !snaps){ sc.scrollBy(dx, dy); return; }
        // صفحات تتقلب مقطعاً مقطعاً (تيك توك وشبهه): نجمع السحب ثم نقلب
        acc += dy;
        if(Math.abs(acc) > 50 && now - lastFlip > 700){
          var dir = acc > 0 ? 1 : -1;
          acc = 0; lastFlip = now;
          A.flip(dir, sc || undefined);
        }
      };

      A.enter = function(){
        var e = document.activeElement;
        if(!e) return;
        var o = {key:'Enter', code:'Enter', keyCode:13, which:13, bubbles:true, cancelable:true};
        var go = e.dispatchEvent(new KeyboardEvent('keydown', o));
        e.dispatchEvent(new KeyboardEvent('keypress', o));
        e.dispatchEvent(new KeyboardEvent('keyup', o));
        if(go && e.form){ try{ e.form.requestSubmit(); }catch(x){ try{ e.form.submit(); }catch(y){} } }
        // بحث تيك توك: إن لم تتغير الصفحة نفتح نتائج البحث مباشرة
        var q = (e.value || e.textContent || '').trim(), href = location.href;
        if(q && /tiktok\.com/.test(location.hostname)){
          setTimeout(function(){
            if(location.href === href){ location.href = '/search?q=' + encodeURIComponent(q); }
          }, 800);
        }
      };
    })();
    """#

    /// يزيل طبقة "افتح التطبيق" الرمادية في تيك توك
    private static let cleanScript = #"""
    (function(){
      if(location.hostname.indexOf('tiktok.com')<0)return;
      var promo=/فتح التطبيق|افتح التطبيق|فتح تيك|Open app|Open TikTok|Get app/i;
      function clean(){
        document.querySelectorAll('div').forEach(function(e){
          var s=getComputedStyle(e);
          if(s.position!=='fixed'||e.querySelector('video,input'))return;
          var r=e.getBoundingClientRect();
          var m=s.backgroundColor.match(/rgba\([^)]*,\s*([0-9.]+)\)/);
          var dim=m&&+m[1]>0.15&&+m[1]<0.95;
          var big=r.width>innerWidth*0.9&&r.height>innerHeight*0.9;
          var text=(e.innerText||'').trim();
          if((big&&dim&&(text===''||promo.test(text)))||(text.length<200&&promo.test(text))){
            e.style.setProperty('display','none','important');
            document.body.style.overflow='auto';
          }
        });
      }
      setInterval(clean,800);
    })();
    """#

    /// يلتقط الإطار الحالي للفيديو ويعيد حالته
    private static let frameScript = #"""
    (function(){
      var best=null,area=0;
      document.querySelectorAll('video').forEach(function(v){
        var r=v.getBoundingClientRect(), a=r.width*r.height;
        if(v.readyState>=2&&v.videoWidth>0&&a>area&&r.bottom>0&&r.top<innerHeight){best=v;area=a;}
      });
      window.__best=best;
      if(!best)return null;
      var r=best.getBoundingClientRect();
      var s=Math.min(r.width/best.videoWidth,r.height/best.videoHeight);
      var w=best.videoWidth*s,h=best.videoHeight*s;
      var p=document.getElementById('movie_player');
      var out={x:r.left+(r.width-w)/2,y:r.top+(r.height-h)/2,w:w,h:h,vw:innerWidth,
               src:best.currentSrc||'',paused:best.paused,
               t:best.currentTime||0,d:isFinite(best.duration)?best.duration:0,
               q:(p&&p.getPlaybackQuality)?p.getPlaybackQuality():'',data:''};
      var c=window.__vc||(window.__vc=document.createElement('canvas'));
      var cw=Math.min(__WIDTH__,best.videoWidth), ch=Math.round(cw*best.videoHeight/best.videoWidth);
      if(c.width!==cw||c.height!==ch){c.width=cw;c.height=ch;}
      try{
        c.getContext('2d').drawImage(best,0,0,cw,ch);
        out.data=c.toDataURL('image/jpeg',0.6).split(',')[1];
      }catch(e){}
      return out;
    })()
    """#

    private let desktop: Bool
    private let videoNode = SCNNode()
    // مشغّل آيفون للمواقع التي تمنع نقل الصورة
    private var direct: AVPlayer?
    private var directSource = ""
    private var directFailed = ""
    private var directMuted = false
    private let videoBar: Toolbar
    private let progress = Panel(meters: CGSize(width: 0.6, height: 0.045), canvas: CGSize(width: 600, height: 45))
    private var grabbing = false
    private var grabStarted = Date.distantPast
    private var theater = false
    private var playing = false
    private var duration: Double = 0
    private var videoSize = CGSize(width: 16, height: 9)
    private var progressText = ""
    private var qualityIndex = 0
    private var ticks = 0
    private var portrait = true
    private var busy = false
    /// التقاط الصفحة كلها بما فيها الفيديو (للمواقع التي تمنع نقل صورة الفيديو مثل تيك توك)
    private var useHierarchy = false
    private var videoFailures = 0
    private var bar: Toolbar?

    private static func makeConfiguration() -> WKWebViewConfiguration {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = WKWebsiteDataStore.default() // الجلسات تبقى محفوظة
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true // نوافذ تسجيل الدخول
        let ucc = cfg.userContentController
        ucc.addUserScript(WKUserScript(source: pageScript, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        ucc.addUserScript(WKUserScript(source: toolsScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        ucc.addUserScript(WKUserScript(source: cleanScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        return cfg
    }

    init(url: URL?, site: Site?, configuration: WKWebViewConfiguration?, desktop: Bool,
         host: UIView, controller: MainViewController) {
        let size = desktop ? BrowserWindow.landscapeSize : BrowserWindow.portraitSize
        web = WKWebView(frame: CGRect(origin: .zero, size: size),
                        configuration: configuration ?? BrowserWindow.makeConfiguration())
        self.desktop = desktop
        videoBar = Toolbar(items: [("playpause.fill", {})])
        super.init(meters: BrowserWindow.meters(for: size), canvas: size, controller: controller)
        portrait = !desktop
        useHierarchy = site?.live ?? false
        web.customUserAgent = desktop ? BrowserWindow.desktopUA : BrowserWindow.mobileUA
        web.navigationDelegate = self
        web.uiDelegate = self
        host.insertSubview(web, at: 0) // خلف الواجهة حتى يستمر WebKit بالرسم
        if let url {
            // ننتظر رجوع الجلسات المحفوظة قبل فتح الصفحة
            SessionStore.shared.whenReady { [weak self] in self?.web.load(URLRequest(url: url)) }
        }
        screen.contents = UIColor.white

        toolbar.removeFromParentNode()
        let bar = Toolbar(items: [
            ("xmark", { [weak self] in self?.close() }),
            ("chevron.left", { [weak self] in _ = self?.web.goBack() }),
            ("chevron.right", { [weak self] in _ = self?.web.goForward() }),
            ("arrow.clockwise", { [weak self] in self?.web.reload() }),
            ("chevron.up", { [weak self] in self?.flip(-1) }),
            ("chevron.down", { [weak self] in self?.flip(1) }),
            ("rectangle.portrait.rotate", { [weak self] in self?.rotate() }),
            ("mic.fill", { [weak self] in
                guard let self else { return }
                self.controller?.voiceInput(for: self) }),
            ("keyboard", { [weak self] in
                guard let self else { return }
                self.controller?.toggleKeyboard(for: self) })
        ])
        bar.simdPosition = toolbar.simdPosition
        addChildNode(bar)
        self.bar = bar

        videoBar.set([
            ("gobackward.10", { [weak self] in self?.video("v.currentTime-=10") }),
            ("playpause.fill", { [weak self] in self?.video("v.paused?v.play():v.pause()") }),
            ("goforward.10", { [weak self] in self?.video("v.currentTime+=10") }),
            ("forward.end.fill", { [weak self] in self?.next() }),
            ("speedometer", { [weak self] in self?.video("v.playbackRate=v.playbackRate>=2?0.5:v.playbackRate+0.5") }),
            ("gearshape.fill", { [weak self] in self?.quality() }),
            ("speaker.wave.2.fill", { [weak self] in
                guard let self else { return }
                if let p = self.direct {
                    self.directMuted.toggle()
                    p.isMuted = self.directMuted
                } else {
                    self.video("v.muted=!v.muted")
                }
            }),
            ("arrow.up.left.and.arrow.down.right", { [weak self] in self?.toggleTheater() })
        ])
        [videoNode, videoBar, progress].forEach { addChildNode($0); $0.isHidden = true }
        progress.onClick = { [weak self] p in
            guard let self, self.duration > 0 else { return }
            self.video("v.currentTime=\(Double(p.x / 600) * self.duration)")
        }
        placeVideoControls()

        screen.onClick = { [weak self] p in
            guard let self else { return }
            if self.theater { self.video("v.paused?v.play():v.pause()") } else { self.tap(p) }
        }
        screen.onScroll = { [weak self] dx, dy, p in self?.scroll(dx, dy, at: p) }
    }
    required init?(coder: NSCoder) { fatalError() }

    private func rotate() {
        if theater { toggleTheater() }
        portrait.toggle()
        web.frame = CGRect(origin: .zero, size: portrait ? BrowserWindow.portraitSize : BrowserWindow.landscapeSize)
        applySize()
    }

    private func applySize() {
        if theater {
            let a = videoSize.width / max(1, videoSize.height)
            let m = a >= 1 ? CGSize(width: 1.4, height: 1.4 / a) : CGSize(width: 1.0 * a, height: 1.0)
            setSize(meters: m, canvas: CGSize(width: m.width * 700, height: m.height * 700))
        } else {
            setSize(meters: BrowserWindow.meters(for: web.bounds.size), canvas: web.bounds.size)
        }
        bar?.simdPosition = toolbar.simdPosition
        placeVideoControls()
    }

    private func placeVideoControls() {
        let top = Float(screen.meters.height / 2)
        videoBar.simdPosition = simd_float3(0, top + 0.065, 0.04)
        progress.simdPosition = simd_float3(0, top + 0.145, 0.04)
    }

    override func layout() {
        super.layout()
        videoNode.isHidden = true // يعاد وضعه مع الإطار التالي
    }

    private func toggleTheater() {
        if useHierarchy { return }
        theater.toggle()
        screen.contents = theater ? UIColor.black : UIColor.white
        applySize()
    }

    /// تستدعى 20 مرة في الثانية
    func refresh() {
        ticks += 1
        if useHierarchy {
            captureHierarchy()
            return
        }
        grabVideo()
        // أثناء تشغيل الفيديو نقلل لقطات الصفحة لتخفيف الحمل
        guard !theater, !busy, ticks % (playing ? 10 : 3) == 0 else { return }
        busy = true
        let cfg = WKSnapshotConfiguration()
        cfg.afterScreenUpdates = false
        cfg.snapshotWidth = NSNumber(value: Double(web.bounds.width))
        web.takeSnapshot(with: cfg) { [weak self] image, _ in
            if let image, self?.theater == false, self?.useHierarchy == false { self?.screen.contents = image }
            self?.busy = false
        }
    }

    /// لقطة للصفحة كلها (تشمل الفيديو لأنها تُرسم كما تظهر على الشاشة)
    private func captureHierarchy() {
        let size = web.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: f).image { _ in
            _ = web.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: false)
        }
        screen.contents = image
    }

    private func enterHierarchyMode() {
        useHierarchy = true
        videoNode.isHidden = true
        videoBar.isHidden = true
        progress.isHidden = true
        playing = false
        if theater { theater = false; applySize() }
        stopDirect()
        video("v.muted=false")
    }

    private func grabVideo() {
        if grabbing {
            // إن علّق الطلب السابق لا نبقى منتظرين إلى الأبد (كان يسبب تجمّد الصورة)
            if Date().timeIntervalSince(grabStarted) > 2 { grabbing = false } else { return }
        }
        grabbing = true
        grabStarted = Date()
        let script = BrowserWindow.frameScript.replacingOccurrences(of: "__WIDTH__", with: theater ? "640" : "426")
        web.evaluateJavaScript(script) { [weak self] result, _ in
            guard let self else { return }
            self.grabbing = false
            self.show(result as? [String: Any])
        }
    }

    private func show(_ d: [String: Any]?) {
        guard !useHierarchy else { return }
        guard let d,
              let x = d["x"] as? Double, let y = d["y"] as? Double,
              let w = d["w"] as? Double, let h = d["h"] as? Double,
              let vw = d["vw"] as? Double, vw > 0, w > 1, h > 1 else {
            playing = false
            videoFailures = 0
            videoNode.isHidden = true
            videoBar.isHidden = !theater
            progress.isHidden = true
            stopDirect()
            return
        }
        let time = d["t"] as? Double ?? 0
        duration = d["d"] as? Double ?? 0
        videoSize = CGSize(width: w, height: h)
        videoBar.isHidden = false
        progress.isHidden = false
        drawProgress(time, d["q"] as? String ?? "")

        let source = d["src"] as? String ?? ""
        var content: Any?
        if let b64 = d["data"] as? String, !b64.isEmpty,
           let data = Data(base64Encoded: b64), let img = UIImage(data: data) {
            stopDirect()
            videoFailures = 0
            content = img
        } else if source.hasPrefix("http"), source != directFailed {
            if source != directSource { startDirect(source, at: time) }
            if let p = direct {
                syncDirect(p, time: time, paused: d["paused"] as? Bool ?? false)
                content = p
            }
        }
        guard let content else {
            videoNode.isHidden = true
            // فيديو ظاهر لكن لا يمكن نقل صورته: نعرض الصفحة كاملة مع الفيديو
            videoFailures += 1
            if videoFailures > 10 { enterHierarchyMode() }
            return
        }
        playing = true
        let k = Double(web.bounds.width) / vw
        var rect = CGRect(x: x * k, y: y * k, width: w * k, height: h * k)
        if theater {
            rect = CGRect(origin: .zero, size: screen.canvas)
        } else {
            // نعرض الفيديو إذا كان معظمه ظاهراً
            let inside = rect.intersection(web.bounds)
            if inside.isNull || inside.height < rect.height * 0.6 {
                videoNode.isHidden = true
                direct?.pause()
                return
            }
            if direct != nil { rect = inside }
        }
        let mx = screen.meters.width / screen.canvas.width
        let my = screen.meters.height / screen.canvas.height
        let size = CGSize(width: rect.width * mx, height: rect.height * my)
        let key = "\(Int(rect.minX)),\(Int(size.width * 1000)),\(Int(size.height * 1000)),\(curved)"
        if videoNode.name != key {
            videoNode.name = key
            let g = Panel.mesh(size: size, radius: curved ? 1.4 : 0,
                               centerX: rect.midX * mx - screen.meters.width / 2)
            let m = SCNMaterial()
            m.lightingModel = .constant
            m.isDoubleSided = true
            g.materials = [m]
            videoNode.geometry = g
        }
        videoNode.position = SCNVector3(0, Float(screen.meters.height / 2 - rect.midY * my), 0.004)
        if let img = content as? UIImage {
            videoNode.geometry?.firstMaterial?.diffuse.contents = img
        } else if let p = content as? AVPlayer,
                  (videoNode.geometry?.firstMaterial?.diffuse.contents as AnyObject?) !== p {
            videoNode.geometry?.firstMaterial?.diffuse.contents = p
        }
        videoNode.isHidden = false
    }

    private func startDirect(_ source: String, at time: Double) {
        stopDirect()
        directSource = source
        guard let url = URL(string: source) else { return }
        web.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
            guard let self, self.directSource == source, self.direct == nil else { return }
            let headers = ["Referer": self.web.url?.absoluteString ?? "",
                           "User-Agent": self.web.customUserAgent ?? ""]
            let asset = AVURLAsset(url: url, options: [AVURLAssetHTTPCookiesKey: cookies,
                                                       "AVURLAssetHTTPHeaderFieldsKey": headers])
            let p = AVPlayer(playerItem: AVPlayerItem(asset: asset))
            p.isMuted = self.directMuted
            p.seek(to: CMTime(seconds: time, preferredTimescale: 600))
            self.direct = p
        }
    }

    private func syncDirect(_ p: AVPlayer, time: Double, paused: Bool) {
        if p.currentItem?.status == .failed {
            directFailed = directSource
            stopDirect()
            video("v.muted=false")
            return
        }
        guard p.currentItem?.status == .readyToPlay else { return }
        video("v.muted=true") // الصوت من مشغّل آيفون
        if paused {
            p.pause()
        } else {
            if abs(p.currentTime().seconds - time) > 1.5 {
                p.seek(to: CMTime(seconds: time, preferredTimescale: 600))
            }
            if p.timeControlStatus == .paused { p.play() }
        }
    }

    private func stopDirect() {
        direct?.pause()
        direct = nil
        directSource = ""
    }

    private func drawProgress(_ time: Double, _ q: String) {
        func clock(_ s: Double) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }
        let names = ["small": "240p", "medium": "360p", "large": "480p", "hd720": "720p", "hd1080": "1080p"]
        let label = "\(clock(time)) / \(clock(duration))  \(names[q] ?? "")"
        if label == progressText { return }
        progressText = label
        let fraction = duration > 0 ? CGFloat(min(1, time / duration)) : 0
        progress.draw { _, size in
            UIKitDraw.glass(CGRect(origin: .zero, size: size), 22)
            UIKitDraw.rounded(CGRect(x: 0, y: 35, width: max(8, size.width * fraction), height: 8), 4, .systemRed)
            UIKitDraw.text(label, in: CGRect(x: 0, y: 0, width: size.width, height: 34), size: 22)
        }
    }

    /// تنفيذ أمر على الفيديو الحالي
    private func video(_ command: String) {
        js("(function(){var v=window.__best||document.querySelector('video');if(v){\(command)}})()")
    }

    private func quality() {
        let levels = ["large", "hd720", "hd1080", "medium"]
        let q = levels[qualityIndex % levels.count]
        qualityIndex += 1
        js("(function(){var p=document.getElementById('movie_player');if(p&&p.setPlaybackQualityRange){p.setPlaybackQualityRange('\(q)','\(q)');}})()")
    }

    private func next() {
        js("""
        (function(){
          var b=document.querySelector('.ytp-next-button,[aria-label="Next video"],[aria-label="الفيديو التالي"]');
          if(b){b.click();return;}
          var cur=new URLSearchParams(location.search).get('v');
          var a=Array.from(document.querySelectorAll('a[href*="/watch?v="]')).find(function(l){
            return new URL(l.href).searchParams.get('v')!==cur;});
          if(a){a.click();}
        })()
        """)
    }

    /// الصفحة/المقطع التالي أو السابق (تيك توك وغيره)
    private func flip(_ direction: Int) {
        js("window.__azy&&window.__azy.flip(\(direction))")
    }

    // لا شيء يفتح تطبيقات الهاتف: كل الروابط تبقى هنا
    @MainActor
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 preferences: WKWebpagePreferences) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        preferences.preferredContentMode = desktop ? .desktop : .mobile
        guard let url = action.request.url, let scheme = url.scheme?.lowercased(),
              ["http", "https", "about", "blob", "data"].contains(scheme) else { return (.cancel, preferences) }
        if let host = url.host, host == "apps.apple.com" || host == "itunes.apple.com" { return (.cancel, preferences) }
        // allow + 2 = السماح مع منع Universal Links من فتح التطبيق الأصلي
        let policy = WKNavigationActionPolicy(rawValue: WKNavigationActionPolicy.allow.rawValue + 2) ?? .allow
        return (policy, preferences)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        SessionStore.shared.saveSoon()
    }

    private func js(_ s: String) { web.evaluateJavaScript(s, completionHandler: nil) }

    private func quoted(_ s: String) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: [s]),
              let j = String(data: d, encoding: .utf8) else { return "''" }
        return "(\(j))[0]"
    }

    private func tap(_ p: CGPoint) {
        let script = "(window.__azy ? window.__azy.tap(\(p.x),\(p.y)) : (function(){var e=document.elementFromPoint(\(p.x),\(p.y));if(e){e.click();}return 0;})())"
        web.evaluateJavaScript(script) { [weak self] result, _ in
            if let self, (result as? NSNumber)?.intValue == 1 { self.controller?.showKeyboard(for: self) }
        }
    }

    private func scroll(_ dx: CGFloat, _ dy: CGFloat, at p: CGPoint) {
        js("window.__azy&&window.__azy.scrollAt(\(p.x),\(p.y),\(dx),\(dy))")
    }

    func type(_ s: String) { js("document.execCommand('insertText',false,\(quoted(s)))") }
    func backspace() { js("document.execCommand('delete')") }
    func enter() { js("window.__azy&&window.__azy.enter()") }

    // النوافذ المنبثقة (مثل تسجيل الدخول بجوجل/فيسبوك/آبل) تُفتح كنافذة حقيقية مرتبطة بالصفحة
    // حتى ترجع نتيجة الدخول للموقع، والروابط العادية تُفتح في نفس النافذة
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.navigationType == .linkActivated {
            webView.load(navigationAction.request)
            return nil
        }
        guard let c = controller else { return nil }
        let popup = BrowserWindow(url: nil, site: nil, configuration: configuration, desktop: desktop,
                                  host: c.browserHost, controller: c)
        c.add(popup)
        return popup.web
    }

    func webViewDidClose(_ webView: WKWebView) {
        close()
    }

    // السماح للمواقع باستخدام الكاميرا والميكروفون (مكالمات واتساب/تيليجرام)
    func webView(_ webView: WKWebView,
                 requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.grant)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        completionHandler()
    }

    override func close() {
        stopDirect()
        web.stopLoading()
        web.removeFromSuperview()
        SessionStore.shared.save()
        super.close()
    }
}
