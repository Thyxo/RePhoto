// Ét billede i fremviseren, som i Fotos: knib for at zoome ind og ud, dobbelttryk, tryk for knapperne.
// Billedet med kortet har kortet som et lag ovenpå (`overlayView`); zoomes der ind, følger kortet med.
import UIKit

final class ZoomPhotoUIView: UIScrollView, UIScrollViewDelegate {
    let content = UIView()
    let baseView = UIImageView()
    let overlayView = UIImageView()

    var onTap: () -> Void = {}
    var onZoom: (Bool) -> Void = { _ in }

    var isZoomed: Bool { zoomScale > 1.01 }

    private var aspect: CGFloat = 1
    private var overlayRect: CGRect = .zero
    private var laidOut: (CGSize, CGFloat) = (.zero, 0)
    private var zoomed = false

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
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Indhold

    func set(base: CGImage?, aspect a: CGFloat, overlay: Overlay?) {
        if baseView.image?.cgImage !== base { baseView.image = base.map { UIImage(cgImage: $0) } }
        if a != aspect { aspect = a; setNeedsLayout() }
        if overlayView.image?.cgImage !== overlay?.image { overlayView.image = overlay.map { UIImage(cgImage: $0.image) } }
        let r = overlay?.rect ?? .zero
        if r != overlayRect { overlayRect = r; layoutOverlay() }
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
