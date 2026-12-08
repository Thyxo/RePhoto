// Øve-tilstand: viser de usynlige zoner til den hemmelige indtastning (1. tryk værdi, 2. tryk kulør).
import SwiftUI

struct ZoneOverlay: View {
    let band: Zones.Band
    let suitStep: Bool

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let top = geo.size.height * band.top
            let h = geo.size.height * (band.bottom - band.top)
            ZStack(alignment: .topLeading) {
                if suitStep {
                    ForEach(0..<2, id: \.self) { r in
                        ForEach(0..<2, id: \.self) { c in
                            cell(Zones.suitGrid[r][c].symbol, color: Zones.suitGrid[r][c].isRed ? .red : .white)
                                .frame(width: w / 2, height: h / 2)
                                .offset(x: CGFloat(c) * w / 2, y: top + CGFloat(r) * h / 2)
                        }
                    }
                } else {
                    ForEach(0..<3, id: \.self) { r in
                        ForEach(0..<4, id: \.self) { c in
                            cell(Card(Zones.rankGrid[r][c], .spades).rankText, color: .white)
                                .frame(width: w / 4, height: h / 4)
                                .offset(x: CGFloat(c) * w / 4, y: top + CGFloat(r) * h / 4)
                        }
                    }
                    cell("K", color: .white)
                        .frame(width: w, height: h / 4)
                        .offset(x: 0, y: top + 3 * h / 4)
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func cell(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 30, weight: .bold, design: .rounded))
            .foregroundStyle(color.opacity(0.85))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.yellow.opacity(0.08))
            .border(Color.yellow.opacity(0.55), width: 1)
    }
}
