// Lyd ned-knappen som hemmelig udløser: kortet skifter (som et færdigt swipe), mens billedet vises.
// Lydstyrken overvåges (AVAudioSession.outputVolume); en skjult MPVolumeView skjuler iOS' lydstyrke-boble og
// sætter lydstyrken tilbage, så den ikke ændrer sig og knappen virker igen og igen (også ved 0).
import AVFoundation
import MediaPlayer
import UIKit

@MainActor
final class VolumeButton: NSObject {
    static let down = Notification.Name("rephoto.volumeDown")
    static let shared = VolumeButton()

    private var observation: NSKeyValueObservation?
    private let volumeView = MPVolumeView(frame: CGRect(x: -2000, y: -2000, width: 10, height: 10))
    private var resetting = false
    private var level: Float = 0.5
    private(set) var running = false

    func start() {
        guard !running else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, options: [.mixWithOthers])
        try? session.setActive(true)
        level = session.outputVolume
        if level < 0.1 { setVolume(0.5); level = 0.5 }
        attachView()
        observation = session.observe(\.outputVolume, options: [.new]) { [weak self] _, change in
            guard let v = change.newValue else { return }
            Task { @MainActor in self?.changed(v) }
        }
        running = true
    }

    func stop() {
        observation = nil
        volumeView.removeFromSuperview()
        running = false
    }

    /// Kaldes når appen kommer frem igen (sessionen kan være slået fra i baggrunden)
    func resume() {
        guard running else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        level = AVAudioSession.sharedInstance().outputVolume
        attachView()
    }

    private func attachView() {
        guard volumeView.superview == nil,
              let w = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        volumeView.alpha = 0.01
        w.addSubview(volumeView)
    }

    private func changed(_ v: Float) {
        if resetting { resetting = false; level = v; return }
        let old = level
        level = v
        if v < old || (v == 0 && old == 0) {
            NotificationCenter.default.post(name: Self.down, object: nil)
            // tilbage til lydstyrken før (så ingen kan se, at den ændrede sig, og knappen virker igen ved 0)
            setVolume(old > 0.05 ? old : 0.5)
        }
    }

    private func setVolume(_ v: Float) {
        guard let slider = volumeView.subviews.compactMap({ $0 as? UISlider }).first else { return }
        resetting = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { slider.value = v }
    }
}
