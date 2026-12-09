// Den falske hjemmeskærm (UIKit, som fakehome.js): siderne glider som på iPhone (fjeder uden bounce, gummibånd
// ved kanterne, grib en side midt i en animation), ikonet bliver mørkt når det trykkes, prikkerne følger med.
// Kort-input: feltet hvor et swipe STARTER tæller, når swipet ender på næste side (side 1 → 2 = værdi, 2 → 3 = kulør).
// Tryk på Fotos-ikonet (side 3) = åbn. 3 tryk på et tomt sted inden for 4 sek. = hemmelig (kortlisten).
import SwiftUI
import UIKit

struct FakeHomeScreen: UIViewRepresentable {
    let geo: HomeGeo
    let pages: [UIImage]
    let bottoms: [UIImage]
    var onLaunch: (CGRect, Int?, String?) -> Void
    var onSecret: () -> Void

    func makeUIView(context: Context) -> FakeHomeUIView {
        let v = FakeHomeUIView(geo: geo, pages: pages, bottoms: bottoms)
        v.onLaunch = onLaunch
        v.onSecret = onSecret
        return v
    }

    func updateUIView(_ v: FakeHomeUIView, context: Context) {
        v.onLaunch = onLaunch
        v.onSecret = onSecret
    }
}

final class FakeHomeUIView: UIView {
    let geo: HomeGeo
    var onLaunch: ((CGRect, Int?, String?) -> Void)?
    var onSecret: (() -> Void)?

    private let track = UIView()
    private var pageViews: [UIImageView] = []
    private var bottomViews: [UIImageView] = []
    private let press = UIView()
    private var page = 0
    private var offset: CGFloat = 0
    private var value: Int?
    private var suit: String?
    private var animator: UIViewPropertyAnimator?
    private var taps: [Date] = []
    private var laidOut: CGRect = .null

    private struct Drag {
        var start: CGPoint
        var startOffset: CGFloat
        var startPage: Int
        var samples: [(x: CGFloat, t: TimeInterval)]
        var lock: Character?
        var cell: HomeGeo.Cell?
    }
    private var drag: Drag?

    init(geo: HomeGeo, pages: [UIImage], bottoms: [UIImage]) {
        self.geo = geo
        super.init(frame: .zero)
        let (r, g, b) = geo.bgRGB
        backgroundColor = UIColor(red: r, green: g, blue: b, alpha: 1)
        isMultipleTouchEnabled = false
        addSubview(track)
        for img in pages {
            let v = UIImageView(image: img)
            v.contentMode = .scaleToFill
            track.addSubview(v)
            pageViews.append(v)
        }
        press.backgroundColor = UIColor.black.withAlphaComponent(0.42)
        press.alpha = 0
        press.isUserInteractionEnabled = false
        track.addSubview(press)
        for (i, img) in bottoms.enumerated() {
            let v = UIImageView(image: img)
            v.contentMode = .scaleToFill
            v.alpha = i == 0 ? 1 : 0
            addSubview(v)
            bottomViews.append(v)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: Mål

    private var k: CGFloat { bounds.width / CGFloat(geo.W) }
    /// Skærmbilledet står nederst (som i webappen); over det er baggrundsfarven
    private var stageTop: CGFloat { bounds.height - CGFloat(geo.H) * k }
    private var width: CGFloat { max(1, bounds.width) }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds != laidOut else { return }
        laidOut = bounds
        stopAnim()
        let k = self.k
        let ph = CGFloat(geo.pagesH) * k
        track.transform = .identity
        track.frame = CGRect(x: 0, y: stageTop + CGFloat(geo.pagesTop) * k, width: width * 3, height: ph)
        for (i, v) in pageViews.enumerated() { v.frame = CGRect(x: CGFloat(i) * width, y: 0, width: width, height: ph) }
        for v in bottomViews { v.frame = CGRect(x: 0, y: stageTop + CGFloat(geo.dotsTop) * k, width: width, height: CGFloat(geo.dotsH) * k) }
        if animator == nil && drag == nil { offset = -CGFloat(page) * width }
        track.transform = CGAffineTransform(translationX: offset, y: 0)
    }

    /// Punkt i visningen → screenshot-pixels
    private func shot(_ p: CGPoint) -> (Double, Double) {
        (Double(p.x / k), Double((p.y - stageTop) / k))
    }

    private func setOffset(_ x: CGFloat) {
        offset = x
        track.transform = CGAffineTransform(translationX: x, y: 0)
    }

    private func currentOffset() -> CGFloat {
        if animator != nil, let t = track.layer.presentation()?.affineTransform() { return t.tx }
        return offset
    }

    private func stopAnim() {
        guard let a = animator else { return }
        let now = currentOffset()
        a.stopAnimation(true)
        animator = nil
        setOffset(now)
    }

    private func setDot(_ i: Int) {
        for (j, v) in bottomViews.enumerated() { v.alpha = j == i ? 1 : 0 }
    }

    private func rubber(_ x: CGFloat) -> CGFloat {
        let minX = -2 * width
        func band(_ over: CGFloat) -> CGFloat { (1 - 1 / ((over * 0.55) / width + 1)) * width }
        if x > 0 { return band(x) }
        if x < minX { return minX - band(minX - x) }
        return x
    }

    /// Fjeder uden bounce (som UIKit), med fingerens fart (pt/s)
    private func animate(to target: CGFloat, velocity: CGFloat) {
        stopAnim()
        let from = offset
        guard abs(target - from) > 0.5 else { setOffset(target); return }
        let rel = velocity / (target - from)
        let spring = UISpringTimingParameters(duration: 0.28, bounce: 0, initialVelocity: CGVector(dx: rel, dy: 0))
        let a = UIViewPropertyAnimator(duration: 0.28, timingParameters: spring)
        offset = target
        a.addAnimations { self.track.transform = CGAffineTransform(translationX: target, y: 0) }
        a.addCompletion { [weak self] _ in
            guard let self, self.animator === a else { return }
            self.animator = nil
        }
        animator = a
        a.startAnimation()
    }

    private func showPress(_ c: HomeGeo.Cell?) {
        guard let c, geo.hasIcon(page: page, c) else { return }
        let k = self.k, size = CGFloat(geo.icon) * k
        press.frame = CGRect(x: CGFloat(page) * width + CGFloat(geo.cols[c.col]) * k,
                             y: CGFloat(geo.rows[c.row] - geo.pagesTop) * k, width: size, height: size)
        press.layer.cornerRadius = size * 0.23
        press.layer.cornerCurve = .continuous
        press.layer.removeAllAnimations()
        press.alpha = 1
    }

    private func hidePress() {
        UIView.animate(withDuration: 0.22) { self.press.alpha = 0 }
    }

    // MARK: Fingeren

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard drag == nil, let t = touches.first else { return }
        let p = t.location(in: self)
        let grabbed = currentOffset()
        stopAnim()
        setOffset(grabbed)
        let startPage = max(0, min(2, Int((-grabbed / width).rounded())))
        page = startPage
        let (x, y) = shot(p)
        drag = Drag(start: p, startOffset: grabbed, startPage: startPage, samples: [(p.x, t.timestamp)], lock: nil,
                    cell: geo.cellAt(x, y))
        showPress(geo.iconCellAt(x, y))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard var d = drag, let t = touches.first else { return }
        let p = t.location(in: self)
        let dx = p.x - d.start.x, dy = p.y - d.start.y
        if d.lock == nil && hypot(dx, dy) > 8 {
            d.lock = abs(dx) > abs(dy) ? "x" : "y"
            hidePress()
        }
        if d.lock == "x" {
            d.samples.append((p.x, t.timestamp))
            if d.samples.count > 12 { d.samples.removeFirst() }
            let pos = rubber(d.startOffset + dx)
            setOffset(pos)
            setDot(max(0, min(2, Int((-pos / width).rounded()))))
        }
        drag = d
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard var d = drag, let t = touches.first else { return }
        drag = nil
        hidePress()
        let p = t.location(in: self)
        if d.lock == "x" {
            if p.x != d.samples.last?.x { d.samples.append((p.x, t.timestamp)) }
            let v = velocity(d.samples, release: t.timestamp)   // pt/s
            var target = Int((-offset / width).rounded())
            if v < -300 { target = Int((-offset / width).rounded(.down)) + 1 }
            else if v > 300 { target = Int((-offset / width).rounded(.up)) - 1 }
            target = max(0, min(2, max(d.startPage - 1, min(d.startPage + 1, target))))
            // swipe fremad fra side 1 eller 2: feltet hvor swipet startede (det sidste swipe tæller)
            if target == d.startPage + 1 && d.startPage < 2 {
                if d.startPage == 0 { value = geo.valueAt(d.cell) } else { suit = geo.suitAt(d.cell) }
            }
            page = target
            setDot(page)
            animate(to: -CGFloat(page) * width, velocity: v)
            return
        }
        // grebet midt i en animation og sluppet uden swipe: land på nærmeste side
        if abs(offset + CGFloat(d.startPage) * width) > 0.5 {
            page = d.startPage
            setDot(page)
            animate(to: -CGFloat(page) * width, velocity: 0)
            return
        }
        guard d.lock == nil else { return }
        let (x, y) = shot(p)
        let cell = geo.iconCellAt(x, y)
        if cell == nil && p.y < stageTop + CGFloat(geo.dockTop ?? geo.dotsTop) * k { secretTap() }
        if let c = cell, let n = geo.notes, page == n.page, c.row == n.row, c.col == n.col {
            let size = CGFloat(geo.icon) * k
            let r = CGRect(x: CGFloat(geo.cols[n.col]) * k, y: stageTop + CGFloat(geo.rows[n.row]) * k, width: size, height: size)
            onLaunch?(convert(r, to: nil), value, suit)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard drag != nil else { return }
        drag = nil
        hidePress()
        setDot(page)
        animate(to: -CGFloat(page) * width, velocity: 0)
    }

    private func velocity(_ s: [(x: CGFloat, t: TimeInterval)], release: TimeInterval) -> CGFloat {
        guard let last = s.last else { return 0 }
        // holdt stille før den slap: ingen fart (som iOS)
        if release - last.t > 0.15 { return 0 }
        let first = s.first { last.t - $0.t <= 0.1 } ?? s[0]
        let dt = last.t - first.t
        return dt > 0 ? (last.x - first.x) / CGFloat(dt) : 0
    }

    private func secretTap() {
        let now = Date()
        taps = taps.filter { now.timeIntervalSince($0) < 4 } + [now]
        if taps.count >= 3 {
            taps = []
            onSecret?()
        }
    }
}
