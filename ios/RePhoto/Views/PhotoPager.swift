// Siderne i fremviseren (UIKit, som Fotos selv): bladr vandret, zoom på hver side, træk ned for at lukke.
// En zoomet side ruller selv, til kanten er nået, og så bladres der videre (indlejrede UIScrollViews).
// Billedet med kortet: fotoet + kortet som lag ovenpå (Trick.view). Med swipe-afsløring ligger kortet skjult, og
// sætter man fingeren på kortet, står billedet stille (ingen bladring eller træk-ned), mens man swiper.
import SwiftUI
import UIKit

struct PhotoPager: UIViewRepresentable {
    let app: AppState
    @Binding var index: Int?
    var onTap: () -> Void
    /// Træk ned: hvor langt (pt), og når fingeren slippes: hvor langt + hvor det ville ende
    var onDrag: (CGSize) -> Void
    var onDragEnd: (CGSize, CGSize) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> PagerView {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        let cv = PagerView(frame: .zero, collectionViewLayout: layout)
        cv.isPagingEnabled = true
        cv.showsHorizontalScrollIndicator = false
        cv.showsVerticalScrollIndicator = false
        cv.alwaysBounceVertical = false
        cv.backgroundColor = .clear
        cv.contentInsetAdjustmentBehavior = .never
        cv.register(PhotoCell.self, forCellWithReuseIdentifier: "p")
        cv.dataSource = context.coordinator
        cv.delegate = context.coordinator
        cv.page = index ?? 0
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.dismissPan(_:)))
        pan.delegate = context.coordinator
        cv.addGestureRecognizer(pan)
        cv.panGestureRecognizer.require(toFail: pan)
        context.coordinator.cv = cv
        context.coordinator.count = app.tiles.count
        return cv
    }

    func updateUIView(_ cv: PagerView, context: Context) {
        let c = context.coordinator
        c.parent = self
        // læses her, så SwiftUI opdaterer siderne, når billedet med kortet ændrer sig
        let t = app.trick
        _ = (t.view, app.rev)
        if c.count != app.tiles.count {
            c.count = app.tiles.count
            cv.reloadData()
        }
        if let i = index, i != cv.page, !cv.isDragging, !cv.isDecelerating {
            cv.show(i)
        }
        c.refreshVisible()
    }

    @MainActor final class Coordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegate, UIGestureRecognizerDelegate {
        var parent: PhotoPager
        weak var cv: PagerView?
        var count = 0

        init(_ p: PhotoPager) { parent = p }

        func collectionView(_ cv: UICollectionView, numberOfItemsInSection section: Int) -> Int { count }

        func collectionView(_ cv: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
            let cell = cv.dequeueReusableCell(withReuseIdentifier: "p", for: ip) as! PhotoCell
            configure(cell, ip.item)
            return cell
        }

        func collectionView(_ cv: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt ip: IndexPath) {
            (cell as? PhotoCell)?.zoom.resetZoom()
        }

        func refreshVisible() {
            guard let cv else { return }
            for case let cell as PhotoCell in cv.visibleCells {
                if let ip = cv.indexPath(for: cell) { configure(cell, ip.item) }
            }
        }

        private func configure(_ cell: PhotoCell, _ i: Int) {
            let app = parent.app
            guard app.tiles.indices.contains(i) else { return }
            let src = app.tiles[i].src
            let z = cell.zoom
            z.onTap = { [weak self] in self?.parent.onTap() }
            z.onZoom = { v in app.viewerZoomed = v }
            z.onRevealed = { app.trick.revealDone() }
            if let v = app.trick.view, v.src == src {
                cell.show(src: src, trick: true)
                z.set(base: v.base, aspect: v.aspect, overlay: v.overlay, masked: v.masked)
            } else {
                cell.show(src: src, trick: false)
            }
        }

        // MARK: Bladring

        func scrollViewDidScroll(_ sv: UIScrollView) {
            guard let cv, cv.bounds.width > 0 else { return }
            let p = max(0, min(count - 1, Int((sv.contentOffset.x / cv.bounds.width).rounded())))
            if p != cv.page {
                cv.page = p
                if parent.index != p { parent.index = p }
            }
        }

        // MARK: Træk ned for at lukke

        @objc func dismissPan(_ g: UIPanGestureRecognizer) {
            let t = g.translation(in: nil)
            switch g.state {
            case .began, .changed:
                parent.onDrag(CGSize(width: t.x, height: t.y))
            case .ended, .cancelled, .failed:
                let v = g.velocity(in: nil)
                parent.onDragEnd(CGSize(width: t.x, height: t.y), CGSize(width: t.x + v.x * 0.25, height: t.y + v.y * 0.25))
            default: break
            }
        }

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let pan = g as? UIPanGestureRecognizer, let cv, pan.view === cv else { return true }
            let v = pan.velocity(in: cv)
            guard v.y > 0, abs(v.y) > abs(v.x) * 1.2 else { return false }
            let ip = IndexPath(item: cv.page, section: 0)
            if let cell = cv.cellForItem(at: ip) as? PhotoCell, cell.zoom.isZoomed || cell.zoom.holdingCard { return false }
            return !cv.holdingCard
        }
    }
}

/// Selve den vandrette side-rulle. Husker siden, så den bliver stående, når størrelsen ændrer sig.
final class PagerView: UICollectionView {
    var page = 0
    private var lastSize: CGSize = .zero

    override func layoutSubviews() {
        if bounds.size != lastSize, bounds.width > 0 {
            lastSize = bounds.size
            (collectionViewLayout as? UICollectionViewFlowLayout)?.itemSize = bounds.size
            collectionViewLayout.invalidateLayout()
            super.layoutSubviews()
            contentOffset = CGPoint(x: CGFloat(page) * bounds.width, y: 0)
        } else {
            super.layoutSubviews()
        }
    }

    /// En finger er på det skjulte kort på en af siderne
    var holdingCard: Bool {
        visibleCells.contains { ($0 as? PhotoCell)?.zoom.holdingCard == true }
    }

    /// Bladring venter, mens en finger er på det skjulte kort
    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        if g === panGestureRecognizer && holdingCard { return false }
        return super.gestureRecognizerShouldBegin(g)
    }

    func show(_ i: Int) {
        page = i
        guard bounds.width > 0 else { return }
        setContentOffset(CGPoint(x: CGFloat(i) * bounds.width, y: 0), animated: false)
    }
}

/// Én side: et zoombart billede. Almindelige billeder hentes i skærmstørrelse, når siden vises.
final class PhotoCell: UICollectionViewCell {
    let zoom = ZoomPhotoUIView(frame: .zero)
    private var src: Int32?
    private var full: CGImage?
    private var task: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        zoom.frame = contentView.bounds
        zoom.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(zoom)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func prepareForReuse() {
        super.prepareForReuse()
        zoom.resetZoom()
    }

    func show(src s: Int32, trick: Bool) {
        if s != src {
            src = s
            full = nil
            task?.cancel()
            task = nil
            zoom.resetZoom()
        }
        guard !trick else { task?.cancel(); task = nil; return }
        let store = ImageStore.shared
        zoom.set(base: full ?? store.big(s) ?? store.small(s), aspect: store.aspect(s), overlay: nil)
        if full == nil && task == nil {
            let px = UIScreen.main.bounds.height * UIScreen.main.scale
            task = Task { [weak self] in
                let img = await store.full(s, screenPx: px)
                guard let self, !Task.isCancelled, self.src == s, let img else { return }
                self.full = img
                self.zoom.set(base: img, aspect: store.aspect(s), overlay: nil)
            }
        }
    }
}
