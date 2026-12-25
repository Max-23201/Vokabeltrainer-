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

    init(device: MTLDevice) {
        CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
        player.isMuted = true
        // Stumme Videos sollen laufende Musik nicht anhalten.
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        player.preventsDisplaySleepDuringVideoPlayback = false
    }

    var isMuted: Bool {
        get { player.isMuted }
        set {
            player.isMuted = newValue
            // Mit Ton auch dann abspielen, wenn das iPhone stumm geschaltet ist. Andere Musik läuft leiser weiter.
            let session = AVAudioSession.sharedInstance()
            if newValue {
                try? session.setActive(false, options: .notifyOthersOnDeactivation)
                try? session.setCategory(.ambient)
            } else {
                try? session.setCategory(.playback, options: .duckOthers)
                try? session.setActive(true)
            }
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
                self?.player.play()
            }
        }
        player.replaceCurrentItem(with: playerItem)
        player.play()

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
        if !isMuted { isMuted = true }
    }

    func setPaused(_ paused: Bool) {
        guard itemID != nil else { return }
        if paused { player.pause() } else { player.play() }
    }
}
