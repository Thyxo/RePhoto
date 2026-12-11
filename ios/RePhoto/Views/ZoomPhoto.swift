// Ét billede i fremviseren, som i Fotos: knib for at zoome ind og ud, dobbelttryk, tryk for knapperne.
// Billedet med kortet har kortet som et lag ovenpå (`overlayView`); zoomes der ind, følger kortet med.
// Swipe over kortet (maske på kortets lag): standard er "erase": det valgte kort (fake) forsvinder bag fingeren som en
// blød kant, og det ægte foto kommer frem; når fingeren løftes, toner resten væk. "reveal" er omvendt. Swipe op/ned
// må starte over eller under kortet. Starter fingeren på kortet, virker swipe i alle retninger. Imens står billedet helt stille: rulning,
// bladring og træk-ned venter, til swipet er udelukket (`holdingCard`).
import UIKit
import UIKit.UIGestureRecognizerSubclass

final class ZoomPhotoUIView: UIScrollView, UIScrollViewDelegate {
    let content = UIView()
    let baseView = UIImageView()
    let overlayView = UIImageView()

    var onTap: () -> Void = {}
    var onZoom: (Bool) -> Void = { _ in }
    /// Swipet er færdigt (kortet helt frem / helt væk)
    var onRevealed: () -> Void = {}
    /// En finger er sat på det skjulte kort (billedet må ikke flytte sig)
    var holdingCard: Bool { rub.holding }

    var isZoomed: Bool { zoomScale > 1.01 }

    private var aspect: CGFloat = 1
    private var overlayRect: CGRect = .zero
    private var laidOut: (CGSize, CGFloat) = (.zero, 0)
    private var zoomed = false

    // afsløring
    private var kind = SwipeKind.none
    private var armed: Bool { kind != .none }
    private let revealMask = CALayer()
    private let wipe = CAGradientLayer()
    private let fill = CALayer()
    private var vertical = true      // swipets akse
    private var forward = true       // ned/højre (true) eller op/venstre
    private var edge: CGFloat = 0    // hvor langt kortet er kommet frem (overlayets koordinater)
    private var swiping = false
    private var finishing = false
    private let rub = RubRecognizer(target: nil, action: nil)
    private let rubDelegate = RubDelegate()

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        minimumZoomScale = 1
        maximumZoomScale = 6
        bouncesZoom = true
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        decelerationRate = .fast
        backgroundColor = .clear
        addSubview(content)
        baseView.contentMode = .scaleToFill
        baseView.clipsToBounds = true
        content.addSubview(baseView)
        overlayView.contentMode = .scaleToFill
        content.addSubview(overlayView)

        let dbl = UITapGestureRecognizer(target: self, action: #selector(doubleTap(_:)))
        dbl.numberOfTapsRequired = 2
        addGestureRecognizer(dbl)
        let single = UITapGestureRecognizer(target: self, action: #selector(singleTap(_:)))
        single.require(toFail: dbl)
        addGestureRecognizer(single)

        fill.backgroundColor = UIColor.black.cgColor
        fill.opacity = 0
        wipe.isHidden = true
        revealMask.addSublayer(wipe)
        revealMask.addSublayer(fill)

        rub.addTarget(self, action: #selector(rubbed(_:)))
        rub.delegate = rubDelegate
        rub.zone = { [weak self] p in self?.rubZone(at: p) ?? .none }
        addGestureRecognizer(rub)
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Indhold

    /// Sæt billederne. `swipe`: hvad et swipe over kortet gør. Samme billeder igen ændrer intet.
    private var volumeObserver: NSObjectProtocol?
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, volumeObserver == nil {
            NotificationCenter.default.addObserver(self, selector: #selector(volumeReveal), name: VolumeButton.down, object: nil)
            volumeObserver = NSObject()
        }
    }

    func set(base: CGImage?, aspect a: CGFloat, overlay: Overlay?, swipe m: SwipeKind = .none) {
        if baseView.image?.cgImage !== base { baseView.image = base.map { UIImage(cgImage: $0) } }
        if a != aspect { aspect = a; setNeedsLayout() }
        var fresh = false
        if overlayView.image?.cgImage !== overlay?.image {
            overlayView.image = overlay.map { UIImage(cgImage: $0.image) }
            fresh = true
        }
        let r = overlay?.rect ?? .zero
        if r != overlayRect { overlayRect = r; layoutOverlay(); fresh = true }
        let mk: SwipeKind = overlay == nil ? .none : m
        if mk != kind || (mk != .none && fresh) {
            kind = mk
            resetReveal()
            overlayView.layer.mask = mk == .none ? nil : revealMask
        }
    }

    func resetZoom() {
        if zoomScale != 1 { setZoomScale(1, animated: false) }
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { content }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }
        if laidOut.0 != bounds.size || laidOut.1 != aspect {
            laidOut = (bounds.size, aspect)
            zoomScale = 1
            let a = max(0.05, aspect)
            let w = min(bounds.width, bounds.height * a), h = w / a
            content.transform = .identity
            content.frame = CGRect(x: 0, y: 0, width: w, height: h)
            baseView.frame = content.bounds
            contentSize = content.frame.size
            layoutOverlay()
            centerContent()
            contentOffset = CGPoint(x: -contentInset.left, y: -contentInset.top)
        }
    }

    private func layoutOverlay() {
        let b = content.bounds
        let f = CGRect(x: overlayRect.minX * b.width, y: overlayRect.minY * b.height,
                       width: overlayRect.width * b.width, height: overlayRect.height * b.height)
        guard f != overlayView.frame else { return }
        overlayView.frame = f
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        revealMask.frame = CGRect(origin: .zero, size: f.size)
        fill.frame = revealMask.bounds
        CATransaction.commit()
        if armed { resetReveal() }
    }

    /// Billedets egen rulning (zoomet ind) venter, mens en finger er på det skjulte kort
    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        if g === panGestureRecognizer && rub.holding { return false }
        return super.gestureRecognizerShouldBegin(g)
    }

    private func centerContent() {
        let s = content.frame.size
        let dx = max(0, (bounds.width - s.width) / 2), dy = max(0, (bounds.height - s.height) / 2)
        let inset = UIEdgeInsets(top: dy, left: dx, bottom: dy, right: dx)
        if contentInset != inset { contentInset = inset }
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerContent()
        let z = zoomScale > 1.01
        if z != zoomed { zoomed = z; onZoom(z) }
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        let z = scale > 1.01
        if z != zoomed { zoomed = z; onZoom(z) }
    }

    // MARK: Tryk

    @objc private func doubleTap(_ g: UITapGestureRecognizer) {
        if zoomScale > 1.01 {
            setZoomScale(1, animated: true)
        } else {
            let p = g.location(in: content)
            let s: CGFloat = 2.5
            let size = CGSize(width: bounds.width / s, height: bounds.height / s)
            zoom(to: CGRect(x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height), animated: true)
        }
    }

    @objc private func singleTap(_ g: UITapGestureRecognizer) { onTap() }

    // MARK: Swipe → kortet

    /// Hvor starter fingeren? På kortet, i kortets "kolonne" (over/under kortet) eller udenfor.
    private func rubZone(at p: CGPoint) -> RubRecognizer.Zone {
        guard armed, !finishing, overlayView.image != nil, zoomScale <= 1.01 else { return .none }
        let c = convert(p, to: content)
        let f = overlayView.frame
        if f.insetBy(dx: -f.width * 0.08, dy: -f.height * 0.08).contains(c) { return .card }
        if c.x > f.minX - f.width * 0.3 && c.x < f.maxX + f.width * 0.3 { return .column }
        return .none
    }

    @objc private func rubbed(_ g: RubRecognizer) {
        let p = g.location(in: overlayView)
        let size = overlayView.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        switch g.state {
        case .began:
            vertical = g.vertical
            let t = g.translation
            forward = vertical ? t.y >= 0 : t.x >= 0
            let ext = vertical ? size.height : size.width
            edge = forward ? -soft / 2 : ext + soft / 2
            swiping = true
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            fill.opacity = 0
            wipe.isHidden = false
            CATransaction.commit()
            move(to: p)
        case .changed:
            move(to: p)
        case .ended, .cancelled:
            swiping = false
            if progress > 0.08 { finishReveal() } else { resetReveal() }
        default: break
        }
    }

    private var soft: CGFloat {
        let s = overlayView.bounds.size
        return max(8, (vertical ? s.height : s.width) * 0.14)
    }

    /// Hvor stor en del af kortet er fremme (0…1)
    private var progress: CGFloat {
        let s = overlayView.bounds.size
        let ext = vertical ? s.height : s.width
        guard ext > 0 else { return 0 }
        return max(0, min(1, forward ? edge / ext : (ext - edge) / ext))
    }

    /// Kanten følger fingeren (kun fremad: kortet går ikke i skjul igen)
    private func move(to p: CGPoint) {
        guard swiping, !finishing else { return }
        let pos = vertical ? p.y : p.x
        edge = forward ? max(edge, pos) : min(edge, pos)
        layoutWipe()
        if progress > 0.85 { finishReveal() }
    }

    private func layoutWipe() {
        let s = overlayView.bounds.size
        let ext = vertical ? s.height : s.width
        let k = soft
        let origin: CGFloat, length: CGFloat
        // det synlige af kortet: fra start til fingeren (kortet kommer frem) eller fra fingeren til slut (forsvinder)
        let showsStart = (kind == .reveal) == forward
        if showsStart {
            origin = -k
            length = max(1, edge + k / 2 + k)
            wipe.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
            wipe.locations = [0, NSNumber(value: Double(max(0, min(1, (edge - k / 2 + k) / length)))), 1]
        } else {
            origin = edge - k / 2
            length = max(1, ext + k - origin)
            wipe.colors = [UIColor.clear.cgColor, UIColor.black.cgColor, UIColor.black.cgColor]
            wipe.locations = [0, NSNumber(value: Double(min(1, k / length))), 1]
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if vertical {
            wipe.frame = CGRect(x: 0, y: origin, width: s.width, height: length)
            wipe.startPoint = CGPoint(x: 0.5, y: 0)
            wipe.endPoint = CGPoint(x: 0.5, y: 1)
        } else {
            wipe.frame = CGRect(x: origin, y: 0, width: length, height: s.height)
            wipe.startPoint = CGPoint(x: 0, y: 0.5)
            wipe.endPoint = CGPoint(x: 1, y: 0.5)
        }
        CATransaction.commit()
    }

    /// Resten toner frem (reveal) eller væk (erase)
    private func finishReveal() {
        guard armed, !finishing else { return }
        finishing = true
        swiping = false
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, self.finishing else { return }
            self.onRevealed()
        }
        let layer: CALayer = kind == .reveal ? fill : wipe
        let to: Float = kind == .reveal ? 1 : 0
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = layer.opacity
        a.toValue = to
        a.duration = 0.28
        a.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.opacity = to
        layer.add(a, forKey: "fade")
        CATransaction.commit()
    }

    /// Lyd ned: kortet skifter med det samme (som et færdigt swipe)
    @objc func volumeReveal() {
        guard armed, !finishing, !swiping, window != nil, !overlayView.isHidden else { return }
        finishing = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wipe.isHidden = true
        fill.opacity = kind == .reveal ? 1 : 0
        CATransaction.commit()
        onRevealed()
    }

    /// Hvile: "reveal" = kortet skjult, "erase" = kortet helt synligt
    private func resetReveal() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fill.removeAllAnimations()
        wipe.removeAllAnimations()
        fill.opacity = kind == .erase ? 1 : 0
        wipe.opacity = 1
        wipe.isHidden = true
        CATransaction.commit()
        swiping = false
        finishing = false
    }
}

/// Swipe på kortet vinder over rulning, bladring og træk-for-at-lukke (de venter, til swipe er udelukket).
/// Starter fingeren ikke på kortet, giver swipe op med det samme, så alt andet virker som normalt.
final class RubDelegate: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        other is UIPanGestureRecognizer
    }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        other is UITapGestureRecognizer
    }
}

/// Én finger, der swiper over det skjulte kort. Starter den på kortet, tæller alle retninger; starter den over eller
/// under kortet, kun op/ned (vandret = bladring som normalt). `holding` er sand, fra fingeren sættes, til swipet
/// er afgjort, så billedet ikke flytter sig.
final class RubRecognizer: UIGestureRecognizer {
    enum Zone { case none, card, column }
    var zone: (CGPoint) -> Zone = { _ in .none }
    private(set) var holding = false
    private(set) var vertical = true
    private var start: CGPoint?
    private var startZone = Zone.none

    /// Fra start til nu (i view'ets koordinater)
    var translation: CGPoint {
        guard let v = view, let s = start else { return .zero }
        let p = location(in: v)
        return CGPoint(x: p.x - s.x, y: p.y - s.y)
    }

    private func fail() {
        holding = false
        state = .failed
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let v = view else { fail(); return }
        if (event.allTouches?.count ?? 1) > 1 {
            if state == .possible { fail() } else { holding = false; state = .ended }
            return
        }
        guard state == .possible, let t = touches.first else { return }
        let p = t.location(in: v)
        let z = zone(p)
        guard z != .none else { fail(); return }
        start = p
        startZone = z
        holding = true
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let v = view, let t = touches.first else { return }
        let p = t.location(in: v)
        if state == .possible {
            guard let s = start else { return }
            let dx = p.x - s.x, dy = p.y - s.y
            guard hypot(dx, dy) > 6 else { return }
            vertical = abs(dy) >= abs(dx)
            // kun oppefra og ned (fra kortet eller over/under det)
            if vertical && dy > 0 { state = .began } else { fail() }
        } else if state == .began || state == .changed {
            state = .changed
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        holding = false
        state = (state == .began || state == .changed) ? .ended : .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        holding = false
        state = (state == .began || state == .changed) ? .cancelled : .failed
    }

    override func reset() {
        super.reset()
        start = nil
        startZone = .none
        holding = false
    }
}
