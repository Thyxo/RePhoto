// "Lær min håndskrift": tegn hver værdi (A, 2-10, J, Q, K) et par gange, så genkendes netop din håndskrift
// sikkert. "Øv": swipe kulør + tegn værdi som i kameraet og se, hvad der blev læst.
import SwiftUI

struct HandwritingView: View {
    @Environment(AppState.self) private var app
    @State private var step = 0                 // næste eksempel i rækken (13 værdier × 3)
    @State private var strokes: [[P2]] = []
    @State private var task: Task<Void, Never>?
    @State private var practice = SketchInput()
    @State private var practiceResult = ""
    @State private var mode = 0                 // 0 = lær, 1 = øv
    static let rounds = 3

    var body: some View {
        VStack(spacing: 12) {
            Picker("", selection: $mode) {
                Text("Lær").tag(0)
                Text("Øv").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            if mode == 0 { learn } else { practicePad }
        }
        .interactiveDismissDisabled()       // arket må ikke trækkes ned, mens der tegnes
        .navigationTitle("Håndskrift")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { task?.cancel() }
    }

    // MARK: Lær

    private var target: Int { step % 13 + 1 }
    private var done: Bool { step >= 13 * Self.rounds }

    private var learn: some View {
        VStack(spacing: 10) {
            if done {
                Text("Færdig – \(app.glyphSamples.count) eksempler gemt").font(.headline)
            } else {
                Text("Tegn: \(Glyphs.name(target))").font(.system(size: 34, weight: .bold))
                Text("Runde \(step / 13 + 1) af \(Self.rounds) · \(step % 13 + 1)/13").font(.footnote).foregroundStyle(.secondary)
            }
            pad { st in
                guard !done else { return }
                task?.cancel()
                strokes.append(st)
                let pause = max(0.4, app.s.drawPause)
                task = Task {
                    try? await Task.sleep(for: .seconds(pause))
                    guard !Task.isCancelled else { return }
                    app.glyphSamples.append(Glyphs.Sample(v: target, s: strokes))
                    strokes = []
                    step += 1
                }
            }
            HStack {
                Button("Fortryd sidste") {
                    task?.cancel()
                    strokes = []
                    if step > 0, !app.glyphSamples.isEmpty { app.glyphSamples.removeLast(); step -= 1 }
                }
                Spacer()
                Button(done ? "Igen" : "Spring over") { step = done ? 0 : step + 1; strokes = [] }
                Spacer()
                Button("Slet alle", role: .destructive) { app.glyphSamples = []; step = 0; strokes = [] }
            }
            .padding(.horizontal)
            Text("Tegn som du vil tegne i kameraet (samme størrelse). 10 må tegnes som \"10\" eller \"X\". Indbyggede former bruges altid også.")
                .font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
        }
    }

    // MARK: Øv

    private var practicePad: some View {
        VStack(spacing: 10) {
            Text(practiceResult.isEmpty ? "Swipe kuløren, tegn værdien" : practiceResult)
                .font(.system(size: 30, weight: .bold))
            Text(practice.waitingForValue ? "Kulør valgt – tegn værdien" : "↑ ♥   ← ♣   → ♠   ↓ ♦")
                .font(.footnote).foregroundStyle(.secondary)
            pad { st in
                task?.cancel()
                let now = Date().timeIntervalSince1970
                if let s = practice.add(st, at: now) {
                    practiceResult = ["H": "♥", "C": "♣", "S": "♠", "D": "♦"][s] ?? s
                    return
                }
                guard practice.waitingForValue else { return }
                let pause = max(0.4, app.s.drawPause)
                let templates = Glyphs.templates(user: app.glyphSamples)
                task = Task {
                    try? await Task.sleep(for: .seconds(pause))
                    guard !Task.isCancelled else { return }
                    practiceResult = practice.finish(templates: templates).flatMap { Card.parse($0)?.label } ?? "?"
                }
            }
        }
    }

    private func pad(_ onStroke: @escaping ([P2]) -> Void) -> some View {
        SketchCanvas(trace: "clear", onTap: { _ in }, onStroke: onStroke)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
            .frame(maxWidth: .infinity)
            .frame(height: 420)
            .padding(.horizontal)
    }
}
