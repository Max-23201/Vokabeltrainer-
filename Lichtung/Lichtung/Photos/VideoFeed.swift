import AVFoundation
import CoreVideo
import Metal
import QuartzCore

/// Spielt ein Video und reicht jedes Bild als Textur weiter. So zerfällt auch ein laufendes Video zu Staub.
@MainActor
final class VideoFeed {
    private(set) var itemID: String?
    private(set) var texture: MTLTexture?
    /// Aufnahmen im Hochformat liegen gedreht im Speicher. Anzahl der Vierteldrehungen im Uhrzeigersinn.
    private(set) var quarterTurns = 0

    private let player = AVPlayer()
    private var output: AVPlayerItemVideoOutput?
    private var cache: CVMetalTextureCache?
    private var held: CVMetalTexture?
    private var loopObserver: NSObjectProtocol?

    /// Ob das Video laufen soll. Solange die App im Hintergrund ist, hält es trotzdem an.
    private(set) var isPlaying = true
    private var isSuspended = false

    private enum Tone { case silent, ready, audible }
    private var tone = Tone.silent
    /// Das Umschalten kann kurz dauern und soll keine Bewegung stocken lassen.
    private static let audio = DispatchQueue(label: "ton", qos: .userInitiated)

    init(device: MTLDevice) {
        CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
        player.isMuted = true
        // Stumme Videos sollen laufende Musik nicht anhalten.
        Self.audio.async { try? AVAudioSession.sharedInstance().setCategory(.ambient) }
        player.preventsDisplaySleepDuringVideoPlayback = false

        let center = NotificationCenter.default
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let hasBegun = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue
            MainActor.assumeIsolated { self?.interrupted(hasBegun: hasBegun) }
        }
        center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            guard note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
            // Kopfhörer weg: Der Ton soll nicht plötzlich aus dem Lautsprecher kommen.
            MainActor.assumeIsolated { self?.interrupted(hasBegun: true) }
        }
    }

    var isMuted: Bool {
        get { player.isMuted }
        set {
            player.isMuted = newValue
            update()
        }
    }

    func setPlaying(_ playing: Bool) {
        isPlaying = playing
        update()
    }

    private func interrupted(hasBegun: Bool) {
        if hasBegun, !isMuted { isPlaying = false }
        update()
    }

    /// Bringt Bild und Ton auf den gewünschten Stand.
    private func update() {
        let runs = itemID != nil && isPlaying && !isSuspended
        if runs { player.play() } else { player.pause() }

        let next: Tone = itemID == nil || player.isMuted ? .silent : runs ? .audible : .ready
        guard next != tone else { return }
        tone = next
        Self.audio.async { [weak self] in
            let session = AVAudioSession.sharedInstance()
            switch next {
            case .audible:
                // Mit Ton auch dann abspielen, wenn das iPhone stumm geschaltet ist. Andere Musik läuft leiser weiter.
                try? session.setCategory(.playback, options: .duckOthers)
                try? session.setActive(true)
            case .ready:
                try? session.setActive(false, options: .notifyOthersOnDeactivation)
            case .silent:
                try? session.setActive(false, options: .notifyOthersOnDeactivation)
                try? session.setCategory(.ambient)
            }
            // Das Abmelden kann ein stummes Video mit anhalten. Dann läuft es hier weiter.
            Task { @MainActor in self?.update() }
        }
    }

    func play(_ playerItem: AVPlayerItem, for item: PhotoItem) {
        stop()
        itemID = item.id
        let output = AVPlayerItemVideoOutput(outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_P3_D65,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ])
        playerItem.add(output)
        self.output = output
        loopObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: playerItem, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.player.seek(to: .zero)
                self?.update()
            }
        }
        player.replaceCurrentItem(with: playerItem)
        update()

        let asset = playerItem.asset
        Task { [weak self] in
            guard let track = try? await asset.loadTracks(withMediaType: .video).first,
                  let transform = try? await track.load(.preferredTransform) else { return }
            guard let self, self.itemID == item.id else { return }
            self.quarterTurns = Self.quarterTurns(of: transform)
        }
    }

    nonisolated static func quarterTurns(of transform: CGAffineTransform) -> Int {
        let angle = atan2(transform.b, transform.a)
        return ((Int((angle / (.pi / 2)).rounded()) % 4) + 4) % 4
    }

    /// Holt das Bild, das gerade zu sehen sein soll. Einmal je Bildschirmbild aufrufen.
    func refresh() {
        guard let output, let cache else { return }
        let time = output.itemTime(forHostTime: CACurrentMediaTime())
        guard output.hasNewPixelBuffer(forItemTime: time), let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) else { return }
        var result: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, buffer, nil, .bgra8Unorm, CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer), 0, &result)
        guard let result else { return }
        held = result
        texture = CVMetalTextureGetTexture(result)
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        if let loopObserver { NotificationCenter.default.removeObserver(loopObserver) }
        loopObserver = nil
        output = nil
        held = nil
        texture = nil
        itemID = nil
        quarterTurns = 0
        // Jedes Video beginnt von selbst und stumm.
        isPlaying = true
        isMuted = true
    }

    func setPaused(_ paused: Bool) {
        isSuspended = paused
        update()
    }
}
