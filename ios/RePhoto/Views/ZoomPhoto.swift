// Et billede i fremviseren, som i Fotos: knib for at zoome, dobbelttryk for at zoome ind/ud, tryk for knapperne.
// Billedet med kortet har kortet som et lag ovenpå (`overlay`), så det kan skiftes på et øjeblik, og zoomes der ind,
// følger kortet med. Gnider man på kortet, kaldes `onRub` (næste kort kommer, mens fingeren dækker det).
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Lader gnid-genkenderen køre samtidig med rulning, zoom og tryk
final class SimultaneousDelegate: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

final class ZoomPhotoUIView: UIScrollView, UIScrollViewDelegate {
    let content = UIView()
    let baseView = UIImageView()
    let overlayView = UIImageView()

    var aspect: CGFloat = 1 { didSet { if aspect != oldValue { setNeedsLayout() } } }
    /// normaliseret (0…1, origo øverst til venstre)
    var overlayRect: CGRect = .zero { didSet { if overlayRect != oldValue { layoutOverlay() } } }
    /// kortets hjørner (normaliseret) til at mærke gnid
    var quad: Quad?
    var onTap: (CGPoint) -> Void = { _ in }
    var onRub: () -> Void = {}
    var onZoom: (Bool) -> Void = { _ in }

    private var laidOut: (CGSize, CGFloat) = (.zero, 0)
    private let rubDelegate = SimultaneousDelegate()
    private var zoomed = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        minimumZoomScale = 1
        maximumZoomScale = 6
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
        let rub = RubRecognizer(target: nil, action: nil)
        rub.delegate = rubDelegate
        rub.hit = { [weak self] p in self?.onCard(p) ?? false }
        rub.fire = { [weak self] in self?.onRub() }
        addGestureRecognizer(rub)
    }
    required init?(coder: NSCoder) { fatalError() }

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
        overlayView.frame = CGRect(x: overlayRect.minX * b.width, y: overlayRect.minY * b.height,
                                   width: overlayRect.width * b.width, height: overlayRect.height * b.height)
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

    @objc private func singleTap(_ g: UITapGestureRecognizer) {
        guard let w = window, w.bounds.width > 0 else { return }
        let l = g.location(in: w)
        onTap(CGPoint(x: l.x / w.bounds.width, y: l.y / w.bounds.height))
    }

    /// Ligger punktet (i scrollviewets koordinater) på kortet?
    private func onCard(_ p: CGPoint) -> Bool {
        guard let quad else { return false }
        let c = convert(p, to: content)
        let b = content.bounds
        guard b.width > 0, b.height > 0 else { return false }
        return quad.expanded(0.15, w: Double(b.width), h: Double(b.height))
            .contains(P2(Double(c.x / b.width), Double(c.y / b.height)))
    }
}

/// Mærker en finger, der gnider (eller holder) på kortet. Genkender aldrig selv noget, så rulning og zoom virker som før.
final class RubRecognizer: UIGestureRecognizer {
    var hit: (CGPoint) -> Bool = { _ in false }
    var fire: () -> Void = {}
    private var travel: CGFloat = 0
    private var last: CGPoint?
    private var tracking = false
    private var fired = false
    private var timer: Timer?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let v = view else { return }
        // kun én finger (to fingre = knib)
        if (event.allTouches?.count ?? 1) > 1 { stopTracking(); return }
        guard !tracking, let t = touches.first else { return }
        let p = t.location(in: v)
        guard hit(p) else { return }
        tracking = true
        fired = false
        travel = 0
        last = p
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.trigger() }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard tracking, let v = view, let t = touches.first else { return }
        if (event.allTouches?.count ?? 1) > 1 { stopTracking(); return }
        let p = t.location(in: v)
        if let l = last { travel += hypot(p.x - l.x, p.y - l.y) }
        last = p
        if travel > 36 && hit(p) { trigger() }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { finish(event) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { finish(event) }

    private func finish(_ event: UIEvent) {
        let active = event.allTouches?.filter { $0.phase != .ended && $0.phase != .cancelled }.count ?? 0
        if active == 0 {
            stopTracking()
            state = .failed
        }
    }

    private func trigger() {
        guard tracking, !fired else { return }
        fired = true
        fire()
    }

    private func stopTracking() {
        timer?.invalidate()
        timer = nil
        tracking = false
        last = nil
    }

    override func reset() {
        super.reset()
        stopTracking()
        fired = false
        travel = 0
    }
}

/// SwiftUI-indpakning
struct ZoomPhoto: UIViewRepresentable {
    var image: CGImage?
    var aspect: CGFloat
    var overlay: Overlay? = nil
    var quad: Quad? = nil
    var onTap: (CGPoint) -> Void = { _ in }
    var onRub: () -> Void = {}
    var onZoom: (Bool) -> Void = { _ in }

    func makeUIView(context: Context) -> ZoomPhotoUIView {
        let v = ZoomPhotoUIView(frame: .zero)
        update(v)
        return v
    }

    func updateUIView(_ v: ZoomPhotoUIView, context: Context) { update(v) }

    private func update(_ v: ZoomPhotoUIView) {
        v.aspect = aspect
        if v.baseView.image?.cgImage !== image {
            v.baseView.image = image.map { UIImage(cgImage: $0) }
        }
        if v.overlayView.image?.cgImage !== overlay?.image {
            v.overlayView.image = overlay.map { UIImage(cgImage: $0.image) }
        }
        v.overlayRect = overlay?.rect ?? .zero
        v.quad = quad
        v.onTap = onTap
        v.onRub = onRub
        v.onZoom = onZoom
    }
}
