// Kameraet (UI taget fra KameraPlus / digital-change, målt på iPhones Kamera). Søgeren er også et usynligt tegnepad:
// swipe mod kuløren (op ♥, venstre ♣, højre ♠, ned ♦) og tegn værdien. Miniaturen nederst til venstre åbner Fotos.
import AVFoundation
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Mål fra KameraPlus (393 × 852 pt). Alt skaleres efter skærmen.
enum CamL {
    static let width: CGFloat = 393
    static let height: CGFloat = 852
    static let vfTop: CGFloat = 118
    static let vfHeight: CGFloat = 524
    static let pillCenter = CGPoint(x: 306.5, y: 89.5)
    static let pillSize = CGSize(width: 141, height: 35)
    static let pillIconsX: [CGFloat] = [254, 289, 324, 359]
    static let topGlyph: CGFloat = 27.3
    static let shutter = CGPoint(x: 196.5, y: 697.3)
    static let shutterOuter: CGFloat = 79.2
    static let shutterInner: CGFloat = 67.4
    static let rowY: CGFloat = 793.3
    static let thumbX: CGFloat = 57.95
    static let roundD: CGFloat = 47.7
    static let flipX: CGFloat = 334.65
    static let flipGlyph: CGFloat = 33.2
    static let modeCenter = CGPoint(x: 196.5, y: 793.5)
    static let modeSize = CGSize(width: 164, height: 42)
    static let videoX: CGFloat = 159.6
    static let photoX: CGFloat = 233.6
    static let capsuleSize = CGSize(width: 83, height: 41)
    static let capsulePhotoX: CGFloat = 233.1
    static let capsuleVideoX: CGFloat = 159.9
    static let focusSize: CGFloat = 80

    static let yellow = Color(red: 254 / 255, green: 246 / 255, blue: 87 / 255)
    static let pillBG = Color(white: 30 / 255)
    static let modeBG = Color(white: 20 / 255)
    static let capsuleBG = Color(white: 31 / 255)
    static let ring = Color(white: 50 / 255)
    static let ringEdge = Color(white: 99 / 255)
    static let recordRed = Color(red: 1, green: 59 / 255, blue: 48 / 255)
}

/// Kameraets tekster følger iPhonens sprog
enum CamText {
    static var lang: String { String((Locale.preferredLanguages.first ?? "en").prefix(2)) }
    private static let modes: [String: (String, String)] = [
        "da": ("FOTO", "VIDEO"), "en": ("PHOTO", "VIDEO"), "de": ("FOTO", "VIDEO"), "sv": ("FOTO", "VIDEO"),
        "nb": ("FOTO", "VIDEO"), "no": ("FOTO", "VIDEO"), "nl": ("FOTO", "VIDEO"), "it": ("FOTO", "VIDEO"),
        "fr": ("PHOTO", "VIDÉO"), "es": ("FOTO", "VÍDEO"), "pt": ("FOTO", "VÍDEO"), "fi": ("KUVA", "VIDEO"),
    ]
    static var photo: String { modes[lang]?.0 ?? "PHOTO" }
    static var video: String { modes[lang]?.1 ?? "VIDEO" }
    static var denied: String { lang == "da" ? "Giv adgang til kameraet i Indstillinger." : "Allow camera access in Settings." }
}

struct CameraView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width / CamL.width, geo.size.height / CamL.height)
            ZStack {
                Color.black
                CameraScreen(s: s)
                    .frame(width: CamL.width * s, height: CamL.height * s)
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
                // hemmelig: hold 0,5 sek. øverst til venstre = kortlisten
                Color.clear.contentShape(Rectangle())
                    .frame(width: 90, height: 90)
                    .position(x: 45, y: 45)
                    .onLongPressGesture(minimumDuration: 0.5) { app.cameraSecret() }
            }
        }
        .ignoresSafeArea()
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
    }
}

private struct CameraScreen: View {
    @Environment(AppState.self) private var app
    let s: CGFloat

    var body: some View {
        let cam = app.camera
        ZStack(alignment: .topLeading) {
            Color.black
            Viewfinder(s: s)
                .frame(width: CamL.width * s, height: CamL.vfHeight * s)
                .position(x: CamL.width / 2 * s, y: (CamL.vfTop + CamL.vfHeight / 2) * s)
            TopPill(s: s).position(x: CamL.pillCenter.x * s, y: CamL.pillCenter.y * s)
            if cam.video {
                RecordTimer(s: s).position(x: 120 * s, y: CamL.pillCenter.y * s)
            }
            ShutterButton(s: s).position(x: CamL.shutter.x * s, y: CamL.shutter.y * s)
            ThumbnailButton(s: s).position(x: CamL.thumbX * s, y: CamL.rowY * s)
            ModePill(s: s).position(x: CamL.modeCenter.x * s, y: CamL.modeCenter.y * s)
            FlipButton(s: s).position(x: CamL.flipX * s, y: CamL.rowY * s)
        }
        .frame(width: CamL.width * s, height: CamL.height * s)
    }
}

// MARK: Søgeren + tegnepad

private struct Viewfinder: View {
    @Environment(AppState.self) private var app
    let s: CGFloat

    var body: some View {
        let cam = app.camera
        let w = CamL.width * s, h = CamL.vfHeight * s
        ZStack {
            PreviewLayerView(session: cam.session.session) { cam.previewLayer = $0 }
            if cam.denied {
                Text(CamText.denied).font(.system(size: 15)).foregroundStyle(.white.opacity(0.8))
                    .multilineTextAlignment(.center).padding(30)
            }
            // usynligt tegnepad (tryk = gul firkant, strøg = kulør og værdi)
            SketchCanvas(trace: app.s.drawTrace,
                         onTap: { p in cam.tap(p, size: CGSize(width: w, height: h)) },
                         onStroke: { app.sketchStroke($0) })
            if let f = cam.focus {
                FocusSquare(point: f.point, s: s).id(f.id)
            }
            Color.black.opacity(cam.blink).allowsHitTesting(false)
        }
        .frame(width: w, height: h)
        .clipped()
        .blur(radius: cam.flipping ? 18 : 0)
        .rotation3DEffect(.degrees(cam.flipAngle), axis: (x: 0, y: 1, z: 0), perspective: 0.35)
        .overlay(alignment: .top) {
            if cam.moreOpen { MoreRow(s: s).padding(.top, 10 * s) }
        }
    }
}

/// AVCaptureVideoPreviewLayer (4:3 i portræt, fylder søgeren)
private struct PreviewLayerView: UIViewRepresentable {
    let session: AVCaptureSession
    let onLayer: (AVCaptureVideoPreviewLayer) -> Void

    final class V: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> V {
        let v = V()
        v.backgroundColor = .black
        v.preview.session = session
        v.preview.videoGravity = .resizeAspectFill
        if let c = v.preview.connection, c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
        onLayer(v.preview)
        return v
    }

    func updateUIView(_ v: V, context: Context) {
        if let c = v.preview.connection, c.isVideoRotationAngleSupported(90), c.videoRotationAngle != 90 { c.videoRotationAngle = 90 }
    }
}

/// Fanger strøg med én finger. Et kort tryk (under 12 pt, under 0,35 sek.) er et tryk; resten er strøg.
/// `trace`: none (usynligt) | faint | clear. Strøgene fanges af en egen gestus, der vinder over alt andet
/// (et ark, der trækkes ned, tilbage-swipe, rulning), så et strøg aldrig afbrydes.
struct SketchCanvas: UIViewRepresentable {
    var trace: String
    var onTap: (CGPoint) -> Void
    var onStroke: ([P2]) -> Void

    /// Starter straks ved berøring; andre gestusser må vente, til den er færdig
    final class DrawRecognizer: UIGestureRecognizer {
        private(set) var points: [CGPoint] = []
        private(set) var began = Date()
        private(set) var moved = false

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            guard points.isEmpty, let t = touches.first else {
                for t in touches { ignore(t, for: event) }
                return
            }
            points = [t.location(in: view)]
            began = Date()
            moved = false
            state = .began
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let t = touches.first else { return }
            for c in event.coalescedTouches(for: t) ?? [t] { points.append(c.location(in: view)) }
            if let f = points.first, let l = points.last, hypot(l.x - f.x, l.y - f.y) > 12 { moved = true }
            state = .changed
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            if let t = touches.first { points.append(t.location(in: view)) }
            state = .ended
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
            state = .cancelled
        }

        override func reset() {
            super.reset()
            points = []
            moved = false
        }

        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
        override func canPrevent(_ other: UIGestureRecognizer) -> Bool { true }
        override func shouldBeRequiredToFail(by other: UIGestureRecognizer) -> Bool { true }
    }

    final class V: UIView {
        var trace = "none"
        var onTap: (CGPoint) -> Void = { _ in }
        var onStroke: ([P2]) -> Void = { _ in }
        private let line = CAShapeLayer()
        private let draw = DrawRecognizer()

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            isMultipleTouchEnabled = false
            line.fillColor = nil
            line.strokeColor = UIColor.white.cgColor
            line.lineWidth = 5
            line.lineCap = .round
            line.lineJoin = .round
            layer.addSublayer(line)
            draw.addTarget(self, action: #selector(handle(_:)))
            draw.cancelsTouchesInView = true
            draw.delaysTouchesBegan = false
            addGestureRecognizer(draw)
        }

        required init?(coder: NSCoder) { fatalError() }

        private var alpha0: Float { trace == "clear" ? 0.85 : trace == "faint" ? 0.22 : 0 }

        @objc private func handle(_ g: DrawRecognizer) {
            switch g.state {
            case .began:
                line.removeAllAnimations()
                line.opacity = alpha0
                line.path = nil
            case .changed:
                guard alpha0 > 0, let first = g.points.first else { return }
                let p = UIBezierPath()
                p.move(to: first)
                for q in g.points.dropFirst() { p.addLine(to: q) }
                line.path = p.cgPath
            case .ended:
                let pts = g.points
                if !g.moved && Date().timeIntervalSince(g.began) < 0.35, let p = pts.first {
                    onTap(p)
                } else if pts.count > 1 {
                    onStroke(pts.map { P2(Double($0.x), Double($0.y)) })
                }
                fade()
            case .cancelled, .failed:
                fade()
            default:
                break
            }
        }

        private func fade() {
            guard line.path != nil else { return }
            let a = CABasicAnimation(keyPath: "opacity")
            a.fromValue = line.opacity
            a.toValue = 0
            a.duration = 0.6
            line.opacity = 0
            line.add(a, forKey: "fade")
        }
    }

    func makeUIView(context: Context) -> V {
        let v = V()
        update(v)
        return v
    }

    func updateUIView(_ v: V, context: Context) { update(v) }

    private func update(_ v: V) {
        v.trace = trace
        v.onTap = onTap
        v.onStroke = onStroke
    }
}

/// Apples gule fokusfirkant: 80 pt, 1,25 → 1, tones ud efter ca. 1 sek.
private struct FocusSquare: View {
    let point: CGPoint
    let s: CGFloat
    @State private var scale: CGFloat = 1.25
    @State private var opacity = 1.0

    var body: some View {
        FocusShape()
            .stroke(CamL.yellow, lineWidth: 1)
            .frame(width: CamL.focusSize * s, height: CamL.focusSize * s)
            .scaleEffect(scale)
            .opacity(opacity)
            .position(point)
            .allowsHitTesting(false)
            .onAppear {
                withAnimation(.easeOut(duration: 0.25)) { scale = 1 }
                withAnimation(.easeIn(duration: 0.4).delay(1.0)) { opacity = 0 }
            }
    }
}

private struct FocusShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(r)
        let t = r.width * 0.07
        p.move(to: CGPoint(x: r.midX, y: r.minY)); p.addLine(to: CGPoint(x: r.midX, y: r.minY + t))
        p.move(to: CGPoint(x: r.midX, y: r.maxY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY - t))
        p.move(to: CGPoint(x: r.minX, y: r.midY)); p.addLine(to: CGPoint(x: r.minX + t, y: r.midY))
        p.move(to: CGPoint(x: r.maxX, y: r.midY)); p.addLine(to: CGPoint(x: r.maxX - t, y: r.midY))
        return p
    }
}

private struct CamGlyph: View {
    let name: String
    let size: CGFloat
    var color: Color = .white

    var body: some View {
        Image(name)
            .renderingMode(.template)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .foregroundStyle(color)
    }
}

// MARK: Top

private struct TopPill: View {
    @Environment(AppState.self) private var app
    let s: CGFloat

    var body: some View {
        let cam = app.camera
        ZStack {
            Capsule().fill(CamL.pillBG).frame(width: CamL.pillSize.width * s, height: CamL.pillSize.height * s)
            icon(0) { cam.nightOn.toggle() } content: {
                CamGlyph(name: "glyph-moon", size: CamL.topGlyph * s, color: cam.nightOn ? CamL.yellow : .white)
            }
            icon(1) { cam.flashOn.toggle() } content: {
                if cam.flashOn {
                    Image(systemName: "bolt.fill").font(.system(size: 15 * s, weight: .semibold)).foregroundStyle(CamL.yellow)
                        .frame(width: CamL.topGlyph * s, height: CamL.topGlyph * s)
                } else {
                    CamGlyph(name: "glyph-flash-off", size: CamL.topGlyph * s)
                }
            }
            icon(2) { cam.liveOn.toggle() } content: {
                CamGlyph(name: "glyph-live-auto", size: CamL.topGlyph * s, color: cam.liveOn ? CamL.yellow : .white)
            }
            icon(3) { withAnimation(.easeInOut(duration: 0.2)) { cam.moreOpen.toggle() } } content: {
                CamGlyph(name: "glyph-more", size: CamL.topGlyph * s, color: cam.moreOpen ? CamL.yellow : .white)
            }
        }
    }

    private func icon<C: View>(_ i: Int, action: @escaping () -> Void, @ViewBuilder content: () -> C) -> some View {
        Button(action: action) {
            content()
                .frame(width: 34 * s, height: 34 * s)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .offset(x: (CamL.pillIconsX[i] - CamL.pillCenter.x) * s)
    }
}

private struct MoreRow: View {
    static let symbols = ["timer", "plusminus.circle", "camera.filters", "aspectratio"]
    let s: CGFloat
    @State private var selected: Int?

    var body: some View {
        HStack(spacing: 22 * s) {
            ForEach(0..<MoreRow.symbols.count, id: \.self) { i in
                Button { selected = selected == i ? nil : i } label: {
                    Image(systemName: MoreRow.symbols[i])
                        .font(.system(size: 17 * s))
                        .foregroundStyle(selected == i ? CamL.yellow : .white)
                        .frame(width: 30 * s, height: 30 * s)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16 * s)
        .padding(.vertical, 6 * s)
        .background(Capsule().fill(Color.black.opacity(0.55)))
    }
}

private struct RecordTimer: View {
    @Environment(AppState.self) private var app
    let s: CGFloat

    var body: some View {
        let cam = app.camera
        let t = cam.recordingSeconds
        Text(String(format: "%02d:%02d:%02d", t / 3600, (t / 60) % 60, t % 60))
            .font(.system(size: 17 * s, weight: .regular).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 6 * s)
            .padding(.vertical, 2 * s)
            .background(RoundedRectangle(cornerRadius: 5 * s).fill(cam.recording ? CamL.recordRed : .clear))
    }
}

// MARK: Bund

private struct ShutterButton: View {
    @Environment(AppState.self) private var app
    let s: CGFloat

    var body: some View {
        let cam = app.camera
        Button { cam.shutter() } label: { Color.clear }
            .buttonStyle(ShutterStyle(s: s, video: cam.video, recording: cam.recording))
    }
}

private struct ShutterStyle: ButtonStyle {
    let s: CGFloat
    let video: Bool
    let recording: Bool

    func makeBody(configuration: Configuration) -> some View {
        ZStack {
            Circle().fill(CamL.ring)
            Circle().stroke(CamL.ringEdge, lineWidth: 0.6)
            Group {
                if video && recording {
                    RoundedRectangle(cornerRadius: 7 * s).fill(CamL.recordRed).frame(width: 30 * s, height: 30 * s)
                } else {
                    Circle().fill(video ? CamL.recordRed : .white).frame(width: CamL.shutterInner * s, height: CamL.shutterInner * s)
                }
            }
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
            .animation(.easeInOut(duration: 0.2), value: recording)
        }
        .frame(width: CamL.shutterOuter * s, height: CamL.shutterOuter * s)
        .contentShape(Circle())
    }
}

private struct ThumbnailButton: View {
    @Environment(AppState.self) private var app
    let s: CGFloat

    var body: some View {
        let cam = app.camera
        ZStack {
            // kortet er tegnet på det sidste foto: miniaturen viser det skiftede kort
            if let t = app.trick.thumb, t.id == cam.lastID {
                Image(uiImage: UIImage(cgImage: t.image)).resizable().scaledToFill()
            } else if let t = cam.thumbnail {
                Image(uiImage: t).resizable().scaledToFill()
            } else {
                CamL.pillBG
            }
        }
        .frame(width: CamL.roundD * s, height: CamL.roundD * s)
        .clipShape(Circle())
        .contentShape(Circle())
        .onTapGesture { app.cameraToPhotos() }
    }
}

private struct ModePill: View {
    @Environment(AppState.self) private var app
    let s: CGFloat

    var body: some View {
        let cam = app.camera
        ZStack {
            Capsule().fill(CamL.modeBG).frame(width: CamL.modeSize.width * s, height: CamL.modeSize.height * s)
            Capsule()
                .fill(CamL.capsuleBG)
                .overlay(Capsule().stroke(LinearGradient(colors: [Color(white: 0.36), Color(white: 0.2), Color(white: 0.3)],
                                                         startPoint: .top, endPoint: .bottom), lineWidth: 1))
                .frame(width: CamL.capsuleSize.width * s, height: (CamL.capsuleSize.height - 1) * s)
                .offset(x: ((cam.video ? CamL.capsuleVideoX : CamL.capsulePhotoX) - CamL.modeCenter.x) * s)
            label(CamText.video, selected: cam.video, x: CamL.videoX) { cam.setVideo(true) }
            label(CamText.photo, selected: !cam.video, x: CamL.photoX) { cam.setVideo(false) }
        }
    }

    private func label(_ text: String, selected: Bool, x: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 14 * s, weight: .regular))
                .tracking(0.6 * s)
                .foregroundStyle(selected ? CamL.yellow : .white)
                .frame(width: 80 * s, height: 40 * s)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .offset(x: (x - CamL.modeCenter.x) * s)
    }
}

private struct FlipButton: View {
    @Environment(AppState.self) private var app
    let s: CGFloat

    var body: some View {
        Button { app.camera.flip() } label: {
            ZStack {
                Circle().fill(CamL.pillBG)
                CamGlyph(name: "glyph-flip", size: CamL.flipGlyph * s)
            }
            .frame(width: CamL.roundD * s, height: CamL.roundD * s)
        }
        .buttonStyle(.plain)
    }
}
