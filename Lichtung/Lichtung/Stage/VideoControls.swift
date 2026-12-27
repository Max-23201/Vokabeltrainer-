import UIKit

/// Bedienung für das Video auf der Bühne: Ton in der Ecke, Zeichen für den Stand in der Mitte.
/// Liegt über dem Staub und lässt alle Berührungen durch, die nicht dem Tonknopf gelten.
final class VideoControls: UIView {
    enum Mark { case none, loading, paused, unavailable }

    let sound = UIButton(type: .custom)
    private let disc = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterialDark))
    private let symbol = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .large)
    private static let discSize: CGFloat = 84

    private(set) var mark = Mark.none
    private var isMuted = true

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        disc.bounds.size = CGSize(width: Self.discSize, height: Self.discSize)
        disc.layer.cornerRadius = Self.discSize / 2
        disc.clipsToBounds = true
        disc.alpha = 0
        disc.isUserInteractionEnabled = false
        symbol.tintColor = .white
        symbol.contentMode = .center
        symbol.frame = disc.bounds
        spinner.color = .white
        spinner.center = CGPoint(x: disc.bounds.midX, y: disc.bounds.midY)
        disc.contentView.addSubview(symbol)
        disc.contentView.addSubview(spinner)
        addSubview(disc)

        sound.bounds.size = CGSize(width: 48, height: 48)
        sound.accessibilityIdentifier = "ton"
        sound.isHidden = true
        sound.isSymbolAnimationEnabled = true
        addSubview(sound)
        styleSound()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }

    /// Hält die Bedienung auf dem Video fest, auch während es bewegt wird.
    func follow(_ frame: CGRect, offset: CGPoint, alpha: Double, isReady: Bool) {
        isHidden = alpha <= 0
        guard !isHidden else { return }
        self.alpha = alpha
        disc.center = CGPoint(x: frame.midX + offset.x, y: frame.midY + offset.y)
        sound.center = CGPoint(x: frame.maxX - 36 + offset.x, y: frame.minY + 36 + offset.y)
        if sound.isHidden == isReady {
            sound.isHidden = !isReady
            if isReady {
                sound.alpha = 0
                UIView.animate(withDuration: 0.25, delay: 0, options: .allowUserInteraction) { self.sound.alpha = 1 }
            }
        }
        // Während das Video weggezogen wird, soll niemand aus Versehen den Ton einschalten.
        sound.isUserInteractionEnabled = alpha > 0.5
    }

    func set(isMuted: Bool) {
        guard isMuted != self.isMuted else { return }
        self.isMuted = isMuted
        styleSound()
    }

    /// Stumm ist der Knopf dunkel, mit Ton leuchtet er.
    private func styleSound() {
        var style = UIButton.Configuration.filled()
        style.image = UIImage(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
        style.baseBackgroundColor = isMuted ? Theme.ink.withAlphaComponent(0.62) : Theme.light
        style.baseForegroundColor = isMuted ? .white : Theme.ink
        style.cornerStyle = .capsule
        style.contentInsets = .zero
        sound.configuration = style
        sound.accessibilityLabel = "Ton"
        sound.accessibilityValue = isMuted ? "aus" : "an"
        sound.accessibilityHint = isMuted ? "Schaltet den Ton ein." : "Schaltet den Ton aus."
    }

    func set(mark: Mark, animated: Bool = true) {
        guard mark != self.mark else { return }
        let old = self.mark
        self.mark = mark
        if mark == .loading { spinner.startAnimating() } else { spinner.stopAnimating() }
        switch mark {
        case .paused: show("play.fill")
        case .unavailable: show("icloud.slash.fill")
        case .loading: symbol.image = nil
        case .none: break
        }
        guard animated, !Motion.isReduced else {
            disc.transform = .identity
            disc.alpha = mark == .none ? 0 : 1
            return
        }
        if mark == .none {
            // Beim Weiterlaufen springt das Zeichen dem Betrachter entgegen und verschwindet.
            UIView.animate(withDuration: 0.28, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
                self.disc.alpha = 0
                self.disc.transform = old == .paused ? CGAffineTransform(scaleX: 1.45, y: 1.45) : .identity
            }
        } else {
            if old == .none { disc.transform = CGAffineTransform(scaleX: 0.6, y: 0.6) }
            UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.62, initialSpringVelocity: 0, options: .beginFromCurrentState) {
                self.disc.alpha = 1
                self.disc.transform = .identity
            }
        }
    }

    private func show(_ name: String) {
        symbol.image = UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 34, weight: .bold))
        // Das Dreieck wirkt erst mittig, wenn es etwas nach rechts rückt.
        symbol.frame = disc.bounds.offsetBy(dx: name == "play.fill" ? 3 : 0, dy: 0)
    }
}
