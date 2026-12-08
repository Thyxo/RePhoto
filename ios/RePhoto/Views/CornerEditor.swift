// Justér kortets fire hjørner i hånden (hvis Vision ikke fandt kortet, eller fandt det skævt).
// Træk i de runde håndtag; en lup viser hjørnet forstørret, mens man trækker.
import SwiftUI

struct CornerEditor: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var pts: [P2] = []
    @State private var active: Int?

    var body: some View {
        let t = app.trick
        NavigationStack {
            GeometryReader { geo in
                let a = max(0.1, t.aspect)
                let w = min(geo.size.width, geo.size.height * a), h = w / a
                let ox = (geo.size.width - w) / 2, oy = (geo.size.height - h) / 2
                ZStack(alignment: .topLeading) {
                    Color.black
                    if let base = t.base {
                        Image(decorative: base, scale: 1).resizable()
                            .frame(width: w, height: h)
                            .offset(x: ox, y: oy)
                        if pts.count == 4 {
                            Path { p in
                                p.move(to: CGPoint(x: ox + pts[0].x * w, y: oy + pts[0].y * h))
                                for i in 1..<4 { p.addLine(to: CGPoint(x: ox + pts[i].x * w, y: oy + pts[i].y * h)) }
                                p.closeSubpath()
                            }
                            .stroke(Color.green, lineWidth: 1.5)
                            ForEach(0..<4, id: \.self) { i in
                                Circle()
                                    .fill(Color.green.opacity(active == i ? 0.25 : 0.12))
                                    .overlay(Circle().stroke(Color.green, lineWidth: 2))
                                    .frame(width: 40, height: 40)
                                    .position(x: ox + pts[i].x * w, y: oy + pts[i].y * h)
                                    .gesture(DragGesture(minimumDistance: 0)
                                        .onChanged { v in
                                            active = i
                                            pts[i] = P2(min(1, max(0, Double((v.location.x - ox) / w))),
                                                        min(1, max(0, Double((v.location.y - oy) / h))))
                                        }
                                        .onEnded { _ in active = nil })
                            }
                            if let i = active {
                                loupe(base, p: pts[i], w: w, h: h)
                                    .position(x: ox + pts[i].x * w, y: max(70, oy + pts[i].y * h - 90))
                            }
                        }
                    }
                }
            }
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle("Kortets hjørner")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuller") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Gem") {
                        if pts.count == 4, let q = Quad.sorted(pts) {
                            t.setQuad(q.portrait(w: Double(t.base?.width ?? 1), h: Double(t.base?.height ?? 1)), s: app.s)
                        }
                        dismiss()
                    }
                }
            }
        }
        .onAppear {
            if let q = t.quad { pts = q.points }
            else if let b = t.base { pts = Quad.centered(imageW: Double(b.width), imageH: Double(b.height)).points }
        }
    }

    /// Forstørret udsnit omkring punktet
    private func loupe(_ img: CGImage, p: P2, w: CGFloat, h: CGFloat) -> some View {
        let z: CGFloat = 4, d: CGFloat = 110
        return Image(decorative: img, scale: 1).resizable()
            .frame(width: w * z, height: h * z)
            .offset(x: d / 2 - CGFloat(p.x) * w * z, y: d / 2 - CGFloat(p.y) * h * z)
            .frame(width: d, height: d, alignment: .topLeading)
            .clipShape(Circle())
            .overlay(Circle().stroke(Color.white, lineWidth: 2))
            .overlay(Image(systemName: "plus").foregroundStyle(.green))
    }
}
