import UIKit

/// Виртуальный джойстик (движение).
final class JoystickView: UIView {
    private(set) var vector = CGVector.zero
    private let knob = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(white: 1, alpha: 0.08)
        layer.cornerRadius = frame.width / 2
        layer.borderWidth = 2
        layer.borderColor = UIColor(white: 1, alpha: 0.3).cgColor
        let k = frame.width * 0.4
        knob.frame = CGRect(x: 0, y: 0, width: k, height: k)
        knob.layer.cornerRadius = k / 2
        knob.backgroundColor = UIColor(white: 1, alpha: 0.35)
        knob.isUserInteractionEnabled = false
        addSubview(knob)
        knob.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.width / 2
        if vector == .zero { knob.center = CGPoint(x: bounds.midX, y: bounds.midY) }
    }

    private func track(_ touches: Set<UITouch>) {
        guard let t = touches.first else { return }
        let p = t.location(in: self)
        let maxR = bounds.width / 2
        var dx = p.x - bounds.midX
        var dy = p.y - bounds.midY
        let len = (dx * dx + dy * dy).squareRoot()
        if len > maxR {
            dx = dx / len * maxR
            dy = dy / len * maxR
        }
        knob.center = CGPoint(x: bounds.midX + dx, y: bounds.midY + dy)
        vector = CGVector(dx: dx / maxR, dy: dy / maxR)
    }

    private func reset() {
        vector = .zero
        knob.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { track(touches) }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { track(touches) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { reset() }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { reset() }
}

/// Правая половина экрана: свайп поворачивает камеру.
final class LookPadView: UIView {
    var onLook: ((CGFloat, CGFloat) -> Void)?
    private var tracked: UITouch?
    private var last = CGPoint.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isMultipleTouchEnabled = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if tracked == nil, let t = touches.first {
            tracked = t
            last = t.location(in: self)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = tracked, touches.contains(t) else { return }
        let p = t.location(in: self)
        onLook?(p.x - last.x, p.y - last.y)
        last = p
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let t = tracked, touches.contains(t) { tracked = nil }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let t = tracked, touches.contains(t) { tracked = nil }
    }
}

/// Круглая полупрозрачная кнопка.
final class GameButton: UIButton {
    var onPress: (() -> Void)?
    private let tint: UIColor

    init(title: String, color: UIColor) {
        tint = color
        super.init(frame: .zero)
        setTitle(title, for: .normal)
        setTitleColor(.white, for: .normal)
        titleLabel?.font = UIFont.boldSystemFont(ofSize: 13)
        titleLabel?.numberOfLines = 2
        titleLabel?.textAlignment = .center
        backgroundColor = color.withAlphaComponent(0.28)
        layer.borderWidth = 2
        layer.borderColor = color.withAlphaComponent(0.75).cgColor
        addTarget(self, action: #selector(pressed), for: .touchDown)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func pressed() { onPress?() }

    func setTint(_ color: UIColor) {
        backgroundColor = color.withAlphaComponent(0.28)
        layer.borderColor = color.withAlphaComponent(0.75).cgColor
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = min(bounds.width, bounds.height) / 2
    }
}

/// Надпись с отступами для субтитров и подсказок.
final class PaddedLabel: UILabel {
    var insets = UIEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: insets))
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let inner = CGSize(width: size.width - insets.left - insets.right,
                           height: size.height - insets.top - insets.bottom)
        let s = super.sizeThatFits(inner)
        return CGSize(width: s.width + insets.left + insets.right,
                      height: s.height + insets.top + insets.bottom)
    }
}
