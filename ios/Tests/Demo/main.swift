// Prøv kortskiftet på et rigtigt foto (Linux/macOS): se scripts/cardswap-demo.py
// demo foto.rgba W H "x,y x,y x,y x,y" kort.rgba W H ud.rgba [maske.rgba]
import Foundation

let a = CommandLine.arguments
func load(_ p: String, _ w: Int, _ h: Int) -> RGBA8 {
    RGBA8(w: w, h: h, px: [UInt8](FileManager.default.contents(atPath: p)!))
}
let photo = load(a[1], Int(a[2])!, Int(a[3])!)
var t = Date()
var q: [P2]
var oldName: String? = nil, oldRot = false, oldArt: RGBA8? = nil
CardSwap.debug = ProcessInfo.processInfo.environment["CSDEBUG"] != nil
CardFinder.debug = ProcessInfo.processInfo.environment["CFDEBUG"] != nil
if a[4] == "match" {
    // ny metode (beta): kanter + genkendelse blandt de 52 kort (mappe med NAVN_B_H.rgba)
    CardMatch.debug = true
    let dir = ProcessInfo.processInfo.environment["MATCHDIR"]!
    var arts: [(name: String, art: RGBA8)] = []
    for f in try! FileManager.default.contentsOfDirectory(atPath: dir).sorted() {
        let p = f.replacingOccurrences(of: ".rgba", with: "").split(separator: "_")
        arts.append((String(p[0]), load(dir + "/" + f, Int(p[1])!, Int(p[2])!)))
    }
    let lib = CardMatch.Library(arts: arts)
    guard let r = CardMatch.locate(photo, library: lib) else { print("intet kort fundet (match)"); exit(1) }
    print(String(format: "match %.3f %@%@ %.0f ms", r.score, r.name, r.rot ? " vendt" : "", Date().timeIntervalSince(t) * 1000),
          r.quad.map { String(format: "%.1f,%.1f", $0.x, $0.y) }.joined(separator: " "))
    q = r.quad; oldName = r.name; oldRot = r.rot; oldArt = lib.arts[r.index].art
} else if a[4] == "auto" {
    // find kortet selv (som appen gør uden Vision)
    let found = CardFinder.find(photo)
    print(String(format: "find %.0f ms", Date().timeIntervalSince(t) * 1000))
    for c in found.prefix(5) {
        print(String(format: "  %.3f", c.score), c.quad.map { String(format: "%.0f,%.0f", $0.x, $0.y) }.joined(separator: " "))
    }
    guard let best = found.first else { print("intet kort fundet"); exit(1) }
    q = best.quad
} else {
    q = a[4].split(separator: " ").map { s -> P2 in let v = s.split(separator: ",").map { Double($0)! }; return P2(v[0], v[1]) }
    print(String(format: "kort-point %.3f", CardFinder.score(photo, quad: q)))
}
let art = load(a[5], Int(a[6])!, Int(a[7])!)
t = Date()
guard let sw = CardSwap(image: photo, quad: q, refine: oldName == nil, oldArt: ProcessInfo.processInfo.environment["NOKNOWN"] == nil ? oldArt : nil, oldRot: oldRot) else { print("ingen"); exit(1) }
print(String(format: "analyse %.0f ms", Date().timeIntervalSince(t) * 1000))
print("quad", sw.quad.map { String(format: "%.1f,%.1f", $0.x, $0.y) }.joined(separator: " "), "refined", sw.refined)
print("rect", sw.cw, sw.ch, "hvid%", sw.whiteFraction, "rød", sw.redInk as Any, "sort", sw.blackLevel, "støj", sw.noiseSigma, "blur", sw.blurSigma, "hvid", sw.whiteLevel, "finger", sw.fingerPixels)
t = Date()
let o = sw.render(art: art)
print(String(format: "tegn %.0f ms", Date().timeIntervalSince(t) * 1000))
// læg overlayet på fotoet
var res = photo
for y in 0..<o.h { for x in 0..<o.w {
    let s = (y * o.w + x) * 4, d = ((sw.box.y + y) * photo.w + sw.box.x + x) * 4
    let al = Float(o.px[s + 3]) / 255
    for c in 0..<3 { res.px[d + c] = UInt8(min(255, Float(o.px[s + c]) + Float(photo.px[d + c]) * (1 - al) + 0.5)) }
}}
_ = FileManager.default.createFile(atPath: a[8], contents: Data(res.px))
print("box", sw.box.x, sw.box.y, sw.box.w, sw.box.h)
if a.count > 9 { let m = sw.debugMask(); _ = FileManager.default.createFile(atPath: a[9], contents: Data(m.px)); print("mask", m.w, m.h) }
