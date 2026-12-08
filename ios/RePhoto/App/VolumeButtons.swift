// Lydstyrkeknapperne som hemmelig udløser: et tryk (op eller ned) skifter kortet. Systemets lydstyrke-boks skjules
// med en næsten usynlig MPVolumeView, og lydstyrken sættes tilbage til midten, så begge knapper altid virker.
import AVFoundation
import MediaPlayer
import UIKit

@MainActor
final class VolumeButtons {
    static let shared = VolumeButtons()

    private var observation: NSKeyValueObservation?
    private var volumeView: MPVolumeView?
    private var ignoreUntil = Date.distantPast
    private var onPress: () -> Void = {}

    var running: Bool { observation != nil }

    func start(_ onPress: @escaping () -> Void) {
        self.onPress = onPress
        guard observation == nil else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, options: [.mixWithOthers])
        try? session.setActive(true)
        if let win = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first {
            let v = MPVolumeView(frame: CGRect(x: -100, y: -100, width: 40, height: 40))
            v.alpha = 0.0001
            v.isUserInteractionEnabled = false
            win.addSubview(v)
            volumeView = v
        }
        observation = session.observe(\.outputVolume, options: [.new]) { [weak self] _, change in
            let v = change.newValue ?? 0.5
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.changed(v) } }
        }
        // start midt på, så både op og ned giver en ændring
        let v = session.outputVolume
        if v > 0.9 || v < 0.1 { setVolume(0.5) }
    }

    func stop() {
        observation?.invalidate()
        observation = nil
        volumeView?.removeFromSuperview()
        volumeView = nil
        onPress = {}
    }

    private func changed(_ v: Float) {
        if Date() < ignoreUntil { return }
        onPress()
        if v > 0.9 || v < 0.1 { setVolume(0.5) }
    }

    private func setVolume(_ v: Float) {
        guard let slider = volumeView?.subviews.compactMap({ $0 as? UISlider }).first else { return }
        ignoreUntil = Date().addingTimeInterval(0.4)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { slider.value = v }
    }
}
