// Ét billede i fremviseren, som i Fotos: knib for at zoome ind og ud, dobbelttryk, tryk for knapperne.
// Billedet med kortet har kortet som et lag ovenpå (`overlayView`); zoomes der ind, følger kortet med.
// Swipe-afsløring: kortet ligger skjult (maske). Swiper man med én finger på kortet, kommer det frem under
// fingeren, og når fingeren løftes, toner resten frem. Imens står billedet helt stille: rulning, bladring og
// træk-ned venter på, at swipet er udelukket (`holdingCard`).
import UIKit
import UIKit.UIGestureRecognizerSubclass

final class ZoomPhotoUIView: UIScrollView, UIScrollViewDelegate {
    let content = UIView()
    let baseView = UIImageView()
    let overlayView = UIImageView()

    var onTap: () -> Void = {}
    var onZoom: (Bool) -> Void = { _ in }
    /// Kortet er swipet helt frem
    var onRevealed: () -> Void = {}
    /// En finger er sat på det skjulte kort (billedet må ikke flytte sig)
    var holdingCard: Bool { rub.holding }

    var isZoomed: Bool { zoomScale > 1.01 }

    private var aspect: CGFloat = 1
    private var overlayRect: CGRect = .zero
    private var laidOut: (CGSize, CGFloat) = (.zero, 0)
    private var zoomed = false

    // afsløring
    private var masked = false
    private let revealMask = CALayer()
    private let strokes = CAShapeLayer()
    private let fill = CALayer()
    private var path = UIBezierPath()
    private var lastPoint: CGPoint?
    private var grid: [CGPoint] = []
    private var covered: [Bool] = []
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

        strokes.fillColor = nil
        strokes.strokeColor = UIColor.black.cgColor
        strokes.lineCap = .round
        strokes.lineJoin = .round
        strokes.shadowColor = UIColor.black.cgColor
        strokes.shadowOpacity = 1
        strokes.shadowOffset = .zero
        fill.backgroundColor = UIColor.black.cgColor
        fill.opacity = 0
        revealMask.addSublayer(strokes)
        revealMask.addSublayer(fill)

        rub.addTarget(self, action: #selector(rubbed(_:)))
        rub.delegate = rubDelegate
        rub.canStart = { [weak self] p in self?.canRub(at: p) ?? false }
        addGestureRecognizer(rub)
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Indhold

    /// Sæt billederne. `masked`: kortet ligger skjult og kommer frem ved swipe. Samme billeder igen ændrer intet.
    func set(base: CGImage?, aspect a: CGFloat, overlay: Overlay?, masked m: Bool = false) {
        if baseView.image?.cgImage !== base { baseView.image = base.map { UIImage(cgImage: $0) } }
        if a != aspect { aspect = a; setNeedsLayout() }
        var fresh = false
        if overlayView.image?.cgImage !== overlay?.image {
            overlayView.image = overlay.map { UIImage(cgImage: $0.image) }
            fresh = true
        }
        let r = overlay?.rect ?? .zero
        if r != overlayRect { overlayRect = r; layoutOverlay(); fresh = true }
        let mk = m && overlay != nil
        if mk != masked || (mk && fresh) {
            masked = mk
            resetReveal()
            overlayView.layer.mask = mk ? revealMask : nil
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
        strokes.frame = revealMask.bounds
        fill.frame = revealMask.bounds
        CATransaction.commit()
        if masked { resetReveal() }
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
}

    // MARK: Swipe → kortet

    /// Starter fingeren på det skjulte kort?
    private func canRub(at p: CGPoint) -> Bool {
        guard masked, !finishing, overlayView.image != nil, zoomScale <= 1.01 else { return false }
        let c = convert(p, to: content)
        let f = overlayView.frame
        return f.insetBy(dx: -f.width * 0.08, dy: -f.height * 0.08).contains(c)
    }

    @objc private func rubbed(_ g: RubRecognizer) {
        let p = g.location(in: overlayView)
        switch g.state {
        case .began:
            lastPoint = p
            path.move(to: p)
            path.addLine(to: p)
            paint(from: p, to: p)
        case .changed:
            if let l = lastPoint {
                path.addLine(to: p)
                paint(from: l, to: p)
            }
            lastPoint = p
        case .ended, .cancelled:
            if covered.contains(true) { finishReveal() }
            lastPoint = nil
        default: break
        }
    }

    private var brush: CGFloat { max(20, overlayView.bounds.width * 0.42) }

    private func paint(from a: CGPoint, to b: CGPoint) {
        guard !finishing else { return }
        if grid.isEmpty { makeGrid() }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        strokes.lineWidth = brush
        strokes.shadowRadius = brush * 0.18
        strokes.path = path.cgPath
        CATransaction.commit()
        let r = brush * 0.5
        for (i, g) in grid.enumerated() where !covered[i] {
            if Self.distance(g, a, b) < r { covered[i] = true }
        }
        let share = Double(covered.filter { $0 }.count) / Double(max(1, covered.count))
        if share > 0.55 { finishReveal() }
    }

    private func makeGrid() {
        let s = overlayView.bounds.size
        grid = []
        for j in 0..<12 { for i in 0..<9 {
            grid.append(CGPoint(x: s.width * (0.1 + 0.8 * CGFloat(i) / 8), y: s.height * (0.1 + 0.8 * CGFloat(j) / 11)))
        } }
        covered = [Bool](repeating: false, count: grid.count)
    }

    /// Resten toner frem
    private func finishReveal() {
        guard masked, !finishing else { return }
        finishing = true
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, self.finishing else { return }
            self.onRevealed()
        }
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = fill.opacity
        a.toValue = 1
        a.duration = 0.32
        a.timingFunction = CAMediaTimingFunction(name: .easeOut)
        fill.opacity = 1
        fill.add(a, forKey: "fade")
        CATransaction.commit()
    }

    private func resetReveal() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fill.removeAllAnimations()
        fill.opacity = 0
        strokes.path = nil
        CATransaction.commit()
        path = UIBezierPath()
        lastPoint = nil
        grid = []
        covered = []
        finishing = false
    }

    private static func distance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let l2 = dx * dx + dy * dy
        var t: CGFloat = 0
        if l2 > 0 { t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2)) }
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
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

/// Én finger på kortet, der bevæger sig. `holding` er sand, fra fingeren rører kortet, til den slipper.
final class RubRecognizer: UIGestureRecognizer {
    var canStart: (CGPoint) -> Bool = { _ in false }
    private(set) var holding = false
    private var start: CGPoint?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let v = view else { state = .failed; return }
        if (event.allTouches?.count ?? 1) > 1 {
            holding = false
            state = (state == .possible) ? .failed : .ended
            return
        }
        guard state == .possible, let t = touches.first else { return }
        let p = t.location(in: v)
        guard canStart(p) else { state = .failed; return }
        start = p
        holding = true
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let v = view, let t = touches.first else { return }
        let p = t.location(in: v)
        if state == .possible {
            if let s = start, hypot(p.x - s.x, p.y - s.y) > 4 { state = .began }
        } else if state == .began || state == .changed {
            state = .changed
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        state = (state == .began || state == .changed) ? .ended : .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        state = (state == .began || state == .changed) ? .cancelled : .failed
    }

    override func reset() {
        super.reset()
        start = nil
        holding = false
    }
}
