// Appens eget kamera (UI fra KameraPlus / digital-change): et tryk på kortet sætter den gule firkant (fokus og lys)
// og husker punktet, så kortet findes dér. Fotoet gemmes i den rigtige kamerarulle. Søgeren er også et tegnepad:
// swipe mod kuløren, tegn værdien (se Sketch.swift).
import AVFoundation
import Photos
import SwiftUI
import UIKit

struct FocusMark: Equatable {
    let id: Int
    let point: CGPoint
}

/// AVCaptureSession med foto-output (4:3, portræt). Kører på sin egen kø.
final class CameraSession: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "rephoto.camera")
    private var input: AVCaptureDeviceInput?
    private var device: AVCaptureDevice?
    private var configured = false
    private(set) var isFront = false
    private var pending: [Int64: (Data?) -> Void] = [:]

    static func requestAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }

    func start(front: Bool) {
        queue.async { [self] in
            if !configured || front != isFront { configure(front: front) }
            if !session.isRunning { session.startRunning() }
        }
    }

    func stop() {
        queue.async { [self] in if session.isRunning { session.stopRunning() } }
    }

    func setFront(_ front: Bool, done: @escaping @Sendable () -> Void) {
        queue.async { [self] in
            configure(front: front)
            if !session.isRunning { session.startRunning() }
            DispatchQueue.main.async(execute: done)
        }
    }

    private func configure(front: Bool) {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        if let input { session.removeInput(input); self.input = nil }
        guard let dev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: front ? .front : .back),
              let inp = try? AVCaptureDeviceInput(device: dev), session.canAddInput(inp) else { return }
        session.addInput(inp)
        input = inp
        device = dev
        isFront = front
        if !configured {
            if session.canAddOutput(output) { session.addOutput(output) }
            output.maxPhotoQualityPrioritization = .quality
            configured = true
        }
        if (try? dev.lockForConfiguration()) != nil {
            if dev.isFocusModeSupported(.continuousAutoFocus) { dev.focusMode = .continuousAutoFocus }
            if dev.isExposureModeSupported(.continuousAutoExposure) { dev.exposureMode = .continuousAutoExposure }
            dev.unlockForConfiguration()
        }
    }

    /// Fokus og lys på et punkt (kameraets egne koordinater, fra preview-laget)
    func focus(device p: CGPoint) {
        queue.async { [self] in
            guard let dev = device, (try? dev.lockForConfiguration()) != nil else { return }
            if dev.isFocusPointOfInterestSupported {
                dev.focusPointOfInterest = p
                if dev.isFocusModeSupported(.autoFocus) { dev.focusMode = .autoFocus }
            }
            if dev.isExposurePointOfInterestSupported {
                dev.exposurePointOfInterest = p
                if dev.isExposureModeSupported(.autoExpose) { dev.exposureMode = .autoExpose }
            }
            dev.isSubjectAreaChangeMonitoringEnabled = true
            dev.unlockForConfiguration()
        }
    }

    /// Tag et foto (portræt; frontkameraet spejlet som i Kamera)
    func capture(flash: Bool, done: @escaping @Sendable (Data?) -> Void) {
        queue.async { [self] in
            guard session.isRunning else { DispatchQueue.main.async { done(nil) }; return }
            if let c = output.connection(with: .video) {
                if c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
                if c.isVideoMirroringSupported {
                    c.automaticallyAdjustsVideoMirroring = false
                    c.isVideoMirrored = isFront
                }
            }
            let settings: AVCapturePhotoSettings
            if output.availablePhotoCodecTypes.contains(.hevc) {
                settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
            } else {
                settings = AVCapturePhotoSettings()
            }
            if flash, output.supportedFlashModes.contains(.on) { settings.flashMode = .on }
            settings.photoQualityPrioritization = .balanced
            pending[settings.uniqueID] = done
            output.capturePhoto(with: settings, delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let data = error == nil ? photo.fileDataRepresentation() : nil
        queue.async { [self] in
            let done = pending.removeValue(forKey: photo.resolvedSettings.uniqueID)
            DispatchQueue.main.async { done?(data) }
        }
    }
}

@MainActor @Observable
final class CameraModel {
    var open = false
    var denied = false
    var isFront = false
    var flashOn = false
    var nightOn = false
    var liveOn = true
    var moreOpen = false
    var video = false
    var recording = false
    var recordingSeconds = 0
    var focus: FocusMark?
    var blink = 0.0
    var flipping = false
    var flipAngle = 0.0
    var thumbnail: UIImage?
    /// Id på det sidst gemte foto (miniaturen viser kortet, når det er skiftet på netop det)
    var lastID: String?
    /// Det sidst trykkede punkt (normaliseret i det opretstående foto)
    var hint: P2?
    /// Gemmer lige nu (miniaturen åbner først Fotos, når fotoet ligger i biblioteket)
    var saving = false

    @ObservationIgnored let session = CameraSession()
    @ObservationIgnored weak var previewLayer: AVCaptureVideoPreviewLayer?
    /// Et nyt foto er gemt i kamerarullen (id)
    @ObservationIgnored var onSaved: ((String) -> Void)?
    @ObservationIgnored private var focusCounter = 0
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var volumeObserver: NSObjectProtocol?

    func show(front: Bool) async {
        open = true
        isFront = front
        moreOpen = false
        guard await CameraSession.requestAccess() else { denied = true; return }
        denied = false
        session.start(front: front)
        if thumbnail == nil {
            lastID = RealPhotos.shared.newestID()
            thumbnail = await Self.newestThumbnail()
        }
        if volumeObserver == nil {
            volumeObserver = NotificationCenter.default.addObserver(forName: VolumeButton.down, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if self?.open == true { self?.shutter() } }
            }
        }
    }

    func hide() {
        open = false
        stopRecording()
        session.stop()
    }

    /// Tryk i søgeren: gul firkant, fokus og lys, og punktet huskes (kortet ligger dér)
    func tap(_ p: CGPoint, size: CGSize) {
        if moreOpen { moreOpen = false }
        guard size.width > 0, size.height > 0 else { return }
        focusCounter += 1
        focus = FocusMark(id: focusCounter, point: p)
        hint = P2(Double(p.x / size.width), Double(p.y / size.height))
        if let layer = previewLayer {
            session.focus(device: layer.captureDevicePointConverted(fromLayerPoint: p))
        }
    }

    func shutter() {
        if video { recording ? stopRecording() : startRecording(); return }
        guard !denied else { return }
        blink = 1
        withAnimation(.easeOut(duration: 0.18)) { blink = 0 }
        let hint = self.hint
        saving = true
        session.capture(flash: flashOn && !isFront) { [weak self] data in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard let data else { self.saving = false; return }
                if let img = UIImage(data: data) {
                    self.thumbnail = img.preparingThumbnail(of: CGSize(width: 160, height: 160 * img.size.height / max(1, img.size.width)))
                }
                Task { @MainActor in
                    let id = await Self.save(data)
                    if let id {
                        self.lastID = id
                        if let hint { Trick.saveHint(hint, for: id) }
                        self.onSaved?(id)
                    }
                    self.saving = false
                }
            }
        }
    }

    func flip() {
        guard !flipping, !recording else { return }
        flipping = true
        withAnimation(.easeInOut(duration: 0.4)) { flipAngle = 180 }
        let front = !isFront
        session.setFront(front) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { self.flipAngle = 0 }
                self.isFront = front
                self.hint = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    MainActor.assumeIsolated { self.flipping = false }
                }
            }
        }
    }

    func setVideo(_ v: Bool) {
        guard v != video, !recording else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { video = v }
    }

    /// Video optages ikke (kun udseendet: rød knap og tid)
    private func startRecording() {
        recording = true
        recordingSeconds = 0
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.recordingSeconds += 1 }
        }
    }

    private func stopRecording() {
        timer?.invalidate()
        timer = nil
        recording = false
    }

    /// Gem i den rigtige kamerarulle; giver fotoets id
    static func save(_ data: Data) async -> String? {
        final class Box: @unchecked Sendable { var id: String? }
        let box = Box()
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let r = PHAssetCreationRequest.forAsset()
                r.addResource(with: .photo, data: data, options: nil)
                box.id = r.placeholderForCreatedAsset?.localIdentifier
            }
            return box.id
        } catch {
            return nil
        }
    }

    static func newestThumbnail() async -> UIImage? {
        guard let id = RealPhotos.shared.newestID(),
              let a = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject,
              let cg = await RealPhotos.shared.image(a, px: 160, quality: false) else { return nil }
        return UIImage(cgImage: cg)
    }
}
