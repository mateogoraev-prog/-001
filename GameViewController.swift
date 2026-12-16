import UIKit
import SceneKit

final class GameViewController: UIViewController {

    // MARK: - Вью
    private let sceneView = SCNView()
    private let hud = UIView()
    private let joystick = JoystickView(frame: CGRect(x: 0, y: 0, width: 150, height: 150))
    private let lookPad = LookPadView()
    private let crosshair = UIView()
    private let subtitleLabel = PaddedLabel()
    private let hintLabel = PaddedLabel()
    private let plateLabel = PaddedLabel()
    private let toastLabel = PaddedLabel()

    private let jumpBtn = GameButton(title: "ПРЫЖОК", color: .white)
    private let fireBtn = GameButton(title: "ЛУЧ", color: UIColor(red: 0.2, green: 0.9, blue: 0.5, alpha: 1))
    private let grabBtn = GameButton(title: "ВЗЯТЬ", color: .cyan)
    private let modeBtn = GameButton(title: "РЕЖИМ:\nБОЛЬШЕ", color: UIColor(red: 0.3, green: 1, blue: 0.3, alpha: 1))
    private let selfBtn = GameButton(title: "СЕБЯ", color: .orange)
    private let pauseBtn = GameButton(title: "II", color: .white)

    private var world: GameWorld?
    private var overlay: UIView?

    // Пролог
    private let prologueCards: [String] = [
        "2315 год.",
        "Триста лет назад мир сгорел.\nТе, кто выжил, ушли под землю.",
        "Чем глубже ярус, тем меньше воздуха.\nИ тем дороже он стоит.",
        "Нижний Ярус. Мама кашляет.\nДашка рисует солнце, которого никогда не видела.",
        "Отец ушёл на Вылазку год назад.\nОн не вернулся.",
        "Долг за воздух растёт.\nНа поверхность берут только лёгких и маленьких.",
        "Лёве пятнадцать.\nОн записался сам.",
        "Поверхность. Серое небо. Тишина.",
        "Среди руин он находит вход в лабораторию «Эйдос».\nТихий женский голос: «Проходи. Здесь тепло».",
        "Двери закрылись за ним."
    ]
    private var cardToken = 0
    private let cardLabel = UILabel()

    override var prefersStatusBarHidden: Bool { return true }
    override var prefersHomeIndicatorAutoHidden: Bool { return true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { return .landscape }

    // MARK: - Жизненный цикл
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        sceneView.frame = view.bounds
        sceneView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        sceneView.backgroundColor = .black
        sceneView.antialiasingMode = .multisampling2X
        sceneView.preferredFramesPerSecond = 60
        view.addSubview(sceneView)

        buildHUD()
        hud.isHidden = true

        Dialogue.shared.onSubtitle = { [weak self] text in
            guard let self = self else { return }
            self.subtitleLabel.attributedText = text
            self.subtitleLabel.isHidden = (text == nil)
            self.layoutLabels()
        }

        showTitle()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutHUD()
    }

    // MARK: - HUD
    private func buildHUD() {
        hud.frame = view.bounds
        hud.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        hud.backgroundColor = .clear
        view.addSubview(hud)

        lookPad.onLook = { [weak self] dx, dy in self?.world?.addLook(dx, dy) }
        hud.addSubview(lookPad)

        crosshair.backgroundColor = UIColor(white: 1, alpha: 0.7)
        crosshair.bounds = CGRect(x: 0, y: 0, width: 8, height: 8)
        crosshair.layer.cornerRadius = 4
        crosshair.isUserInteractionEnabled = false
        hud.addSubview(crosshair)

        hud.addSubview(joystick)

        for b in [jumpBtn, fireBtn, grabBtn, modeBtn, selfBtn, pauseBtn] { hud.addSubview(b) }

        jumpBtn.onPress = { [weak self] in self?.world?.requestJump() }
        fireBtn.onPress = { [weak self] in self?.world?.requestFire() }
        grabBtn.onPress = { [weak self] in self?.world?.requestGrab() }
        selfBtn.onPress = { [weak self] in self?.world?.requestSelf() }
        modeBtn.onPress = { [weak self] in self?.toggleMode() }
        pauseBtn.onPress = { [weak self] in self?.pauseGame() }

        for b in [fireBtn, grabBtn, modeBtn, selfBtn] { b.isHidden = true }

        for l in [subtitleLabel, hintLabel, plateLabel, toastLabel] {
            l.numberOfLines = 0
            l.textAlignment = .center
            l.textColor = .white
            l.backgroundColor = UIColor(white: 0, alpha: 0.55)
            l.layer.cornerRadius = 10
            l.clipsToBounds = true
            l.isUserInteractionEnabled = false
            l.isHidden = true
            hud.addSubview(l)
        }
        hintLabel.font = UIFont.boldSystemFont(ofSize: 15)
        plateLabel.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        plateLabel.textColor = UIColor(red: 1, green: 0.9, blue: 0.4, alpha: 1)
        toastLabel.font = UIFont.boldSystemFont(ofSize: 16)
        toastLabel.textColor = UIColor(red: 1, green: 0.6, blue: 0.4, alpha: 1)
    }

    private func layoutHUD() {
        let w = view.bounds.width
        let h = view.bounds.height
        let ins = view.safeAreaInsets

        lookPad.frame = CGRect(x: w / 2, y: 0, width: w / 2, height: h)
        crosshair.center = CGPoint(x: w / 2, y: h / 2)

        joystick.frame = CGRect(x: ins.left + 36, y: h - ins.bottom - 170, width: 150, height: 150)

        let r = w - ins.right - 24
        let b = h - ins.bottom
        fireBtn.frame = CGRect(x: r - 96, y: b - 130, width: 96, height: 96)
        modeBtn.frame = CGRect(x: r - 96, y: b - 130 - 8 - 62, width: 96, height: 62)
        grabBtn.frame = CGRect(x: r - 96 - 8 - 80, y: b - 100, width: 80, height: 80)
        jumpBtn.frame = CGRect(x: r - 96 - 8 - 80, y: b - 100 - 8 - 80, width: 80, height: 80)
        selfBtn.frame = CGRect(x: r - 96 - 8 - 80, y: b - 100 - 2 * (8 + 80), width: 80, height: 80)
        pauseBtn.frame = CGRect(x: ins.left + 16, y: max(ins.top, 8) + 6, width: 40, height: 40)

        layoutLabels()
    }

    private func place(_ label: PaddedLabel, y: CGFloat, maxWidth: CGFloat, centerX: CGFloat? = nil) {
        if label.isHidden { return }
        let size = label.sizeThatFits(CGSize(width: maxWidth, height: 200))
        let cx = centerX ?? view.bounds.width / 2
        label.frame = CGRect(x: cx - size.width / 2, y: y, width: min(size.width, maxWidth), height: size.height)
    }

    private func layoutLabels() {
        let w = view.bounds.width
        let top = max(view.safeAreaInsets.top, 8)
        place(hintLabel, y: top + 6, maxWidth: w * 0.5)
        place(subtitleLabel, y: top + 6 + (hintLabel.isHidden ? 0 : hintLabel.frame.height + 8), maxWidth: w * 0.62)
        place(plateLabel, y: top + 6, maxWidth: w * 0.3, centerX: w - view.safeAreaInsets.right - w * 0.17)
        place(toastLabel, y: view.bounds.height * 0.62, maxWidth: w * 0.5)
    }

    private func setHint(_ text: String) {
        hintLabel.text = text
        hintLabel.isHidden = text.isEmpty
        layoutLabels()
    }

    private func setPlateInfo(_ text: String?) {
        plateLabel.text = text
        plateLabel.isHidden = (text == nil)
        layoutLabels()
    }

    private var toastToken = 0
    private func showToast(_ text: String) {
        toastToken += 1
        let t = toastToken
        toastLabel.text = text
        toastLabel.isHidden = false
        layoutLabels()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if self.toastToken == t { self.toastLabel.isHidden = true }
        }
    }

    private func flashCrosshair(_ ok: Bool) {
        crosshair.backgroundColor = ok ? UIColor.green : UIColor.red
        UIView.animate(withDuration: 0.35) {
            self.crosshair.backgroundColor = UIColor(white: 1, alpha: 0.7)
        }
    }

    private func toggleMode() {
        guard let w = world else { return }
        w.scaleDirection = -w.scaleDirection
        if w.scaleDirection > 0 {
            modeBtn.setTitle("РЕЖИМ:\nБОЛЬШЕ", for: .normal)
            modeBtn.setTint(UIColor(red: 0.3, green: 1, blue: 0.3, alpha: 1))
        } else {
            modeBtn.setTitle("РЕЖИМ:\nМЕНЬШЕ", for: .normal)
            modeBtn.setTint(UIColor(red: 1, green: 0.5, blue: 0.2, alpha: 1))
        }
    }

    // MARK: - Меню
    private func makeMenu(title: String, text: String?, buttons: [(String, () -> Void)]) -> UIView {
        let v = UIView(frame: view.bounds)
        v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        v.backgroundColor = UIColor.black.withAlphaComponent(0.92)

        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false

        let t = UILabel()
        t.text = title
        t.font = UIFont.systemFont(ofSize: 42, weight: .heavy)
        t.textColor = .white
        t.textAlignment = .center
        t.numberOfLines = 0
        stack.addArrangedSubview(t)

        if let text = text {
            let l = UILabel()
            l.text = text
            l.font = UIFont.systemFont(ofSize: 17)
            l.textColor = UIColor(white: 0.85, alpha: 1)
            l.textAlignment = .center
            l.numberOfLines = 0
            stack.addArrangedSubview(l)
        }

        for (name, action) in buttons {
            let b = UIButton(type: .system, primaryAction: UIAction(title: name) { _ in action() })
            b.titleLabel?.font = UIFont.boldSystemFont(ofSize: 22)
            b.setTitleColor(.white, for: .normal)
            b.backgroundColor = UIColor(white: 1, alpha: 0.16)
            b.layer.cornerRadius = 12
            b.contentEdgeInsets = UIEdgeInsets(top: 10, left: 34, bottom: 10, right: 34)
            stack.addArrangedSubview(b)
        }

        v.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: v.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: v.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo: v.widthAnchor, multiplier: 0.8)
        ])
        return v
    }

    private func show(_ v: UIView) {
        overlay?.removeFromSuperview()
        overlay = v
        v.alpha = 0
        view.addSubview(v)
        UIView.animate(withDuration: 0.4) { v.alpha = 1 }
    }

    private func hideOverlay() {
        guard let v = overlay else { return }
        overlay = nil
        UIView.animate(withDuration: 0.3, animations: { v.alpha = 0 }, completion: { _ in v.removeFromSuperview() })
    }

    private func showTitle() {
        let menu = makeMenu(title: "МАСШТАБ",
                            text: "Прототип. Нужны наушники и тишина.",
                            buttons: [("ИГРАТЬ", { [weak self] in
                                Sound.shared.start()
                                self?.startPrologue()
                            })])
        show(menu)
    }

    private func pauseGame() {
        guard world != nil, overlay == nil else { return }
        world?.scene.isPaused = true
        let menu = makeMenu(title: "ПАУЗА", text: nil, buttons: [
            ("ПРОДОЛЖИТЬ", { [weak self] in
                self?.world?.scene.isPaused = false
                self?.hideOverlay()
            }),
            ("С НАЧАЛА", { [weak self] in self?.restart() })
        ])
        show(menu)
    }

    private func showEnd() {
        let menu = makeMenu(title: "КОНЕЦ ДЕМО",
                            text: "Мира уже знает, что ты здесь.\nПродолжение следует...",
                            buttons: [("ЗАНОВО", { [weak self] in self?.restart() })])
        show(menu)
    }

    // MARK: - Пролог
    private func startPrologue() {
        let v = UIView(frame: view.bounds)
        v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        v.backgroundColor = .black

        cardLabel.font = UIFont.systemFont(ofSize: 24, weight: .medium)
        cardLabel.textColor = .white
        cardLabel.textAlignment = .center
        cardLabel.numberOfLines = 0
        cardLabel.alpha = 0
        cardLabel.translatesAutoresizingMaskIntoConstraints = false
        v.addSubview(cardLabel)
        NSLayoutConstraint.activate([
            cardLabel.centerXAnchor.constraint(equalTo: v.centerXAnchor),
            cardLabel.centerYAnchor.constraint(equalTo: v.centerYAnchor),
            cardLabel.widthAnchor.constraint(lessThanOrEqualTo: v.widthAnchor, multiplier: 0.8)
        ])

        let skip = UIButton(type: .system, primaryAction: UIAction(title: "Пропустить") { [weak self] _ in
            self?.endPrologue()
        })
        skip.setTitleColor(UIColor(white: 1, alpha: 0.6), for: .normal)
        skip.translatesAutoresizingMaskIntoConstraints = false
        v.addSubview(skip)
        NSLayoutConstraint.activate([
            skip.trailingAnchor.constraint(equalTo: v.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            skip.topAnchor.constraint(equalTo: v.safeAreaLayoutGuide.topAnchor, constant: 12)
        ])

        let tap = UITapGestureRecognizer(target: self, action: #selector(prologueTapped))
        v.addGestureRecognizer(tap)

        overlay?.removeFromSuperview()
        overlay = v
        view.addSubview(v)

        cardToken += 1
        showCard(0, token: cardToken)
    }

    @objc private func prologueTapped() {
        // следующая карточка по касанию
        let next = currentCard + 1
        cardToken += 1
        cardLabel.layer.removeAllAnimations()
        showCard(next, token: cardToken)
    }

    private var currentCard = 0

    private func showCard(_ i: Int, token: Int) {
        guard token == cardToken else { return }
        if i >= prologueCards.count {
            endPrologue()
            return
        }
        currentCard = i
        cardLabel.text = prologueCards[i]
        cardLabel.alpha = 0
        UIView.animate(withDuration: 0.8, animations: { self.cardLabel.alpha = 1 }, completion: { _ in
            guard token == self.cardToken else { return }
            let hold = max(2.4, Double(self.prologueCards[i].count) * 0.06)
            DispatchQueue.main.asyncAfter(deadline: .now() + hold) {
                guard token == self.cardToken else { return }
                UIView.animate(withDuration: 0.6, animations: { self.cardLabel.alpha = 0 }, completion: { _ in
                    self.showCard(i + 1, token: token)
                })
            }
        })
    }

    private func endPrologue() {
        cardToken += 1
        startGame()
    }

    // MARK: - Игра
    private func startGame() {
        Dialogue.shared.stop()
        Dialogue.shared.glitch = 0

        let w = GameWorld()
        world = w
        w.moveProvider = { [weak self] in self?.joystick.vector ?? .zero }
        w.onHint = { [weak self] text in self?.setHint(text) }
        w.onPlateInfo = { [weak self] text in self?.setPlateInfo(text) }
        w.onToast = { [weak self] text in self?.showToast(text) }
        w.onFlash = { [weak self] ok in self?.flashCrosshair(ok) }
        w.onToolsUnlocked = { [weak self] in
            guard let self = self else { return }
            for b in [self.fireBtn, self.grabBtn, self.modeBtn, self.selfBtn] { b.isHidden = false }
        }
        w.onDemoEnd = { [weak self] in self?.showEnd() }

        for b in [fireBtn, grabBtn, modeBtn, selfBtn] { b.isHidden = true }
        modeBtn.setTitle("РЕЖИМ:\nБОЛЬШЕ", for: .normal)
        modeBtn.setTint(UIColor(red: 0.3, green: 1, blue: 0.3, alpha: 1))
        setHint("")
        setPlateInfo(nil)

        sceneView.scene = w.scene
        sceneView.pointOfView = w.cameraNode
        sceneView.delegate = w
        sceneView.isPlaying = true
        hud.isHidden = false
        layoutHUD()

        // оверлей сверху гасим не сразу, а плавно — игрок «приходит в себя»
        let prev = overlay
        overlay = nil
        if let prev = prev {
            view.bringSubviewToFront(prev)
            UIView.animate(withDuration: 2.5, delay: 0.3, options: [], animations: { prev.alpha = 0 },
                           completion: { _ in prev.removeFromSuperview() })
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak w] in w?.begin() }
    }

    private func restart() {
        hideOverlay()
        Dialogue.shared.stop()
        world?.scene.isPaused = true
        sceneView.delegate = nil
        sceneView.scene = nil
        world = nil
        hud.isHidden = true

        let black = UIView(frame: view.bounds)
        black.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        black.backgroundColor = .black
        view.addSubview(black)
        overlay = black
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.startGame() }
    }
}
