import UIKit

final class GameViewController: UIViewController {

    // MARK: - Game State & Types
    private enum ScreenMode {
        case mainMenu
        case worldSelect
        case levelSelect
        case playing
    }

    private enum WorldTheme: String {
        case light = "LIGHT WORLD"
        case dark = "DARK WORLD"
    }

    private struct Platform {
        let rect: CGRect
        let isSticky: Bool
        let isOneWay: Bool
    }

    private struct Hazard {
        let baseCenter: CGPoint
        let radius: CGFloat
        let isSaw: Bool
        let swingAmplitudeX: CGFloat
        let swingAmplitudeY: CGFloat
        let swingSpeed: CGFloat
        let phase: CGFloat
    }

    private struct LevelDefinition {
        let number: Int
        let title: String
        let worldSize: CGSize
        let spawnPoint: CGPoint
        let goalRect: CGRect
        let platforms: [Platform]
        let hazards: [Hazard]
        let isBossLevel: Bool
    }

    private struct BloodSplatter {
        let pos: CGPoint
        let radius: CGFloat
        let alpha: CGFloat
    }

    // MARK: - Display & Loop
    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0
    private var screenMode: ScreenMode = .mainMenu
    private var worldTheme: WorldTheme = .light
    private var showHitboxes: Bool = false

    // MARK: - Player & Level State
    private var currentLevelIndex: Int = 0
    private var levels: [LevelDefinition] = []
    private var playerPos = CGPoint(x: 120, y: 400)
    private var playerVel = CGPoint.zero
    private let playerSize = CGSize(width: 28, height: 28)
    private var isGrounded: Bool = false
    private var wallSlideDir: Int = 0 // -1 left wall, +1 right wall, 0 none
    private var coyoteTimer: CGFloat = 0
    private var jumpBufferTimer: CGFloat = 0
    private var dashCooldown: CGFloat = 0
    private var dashActiveTimer: CGFloat = 0
    private var facingDir: CGFloat = 1
    private var levelElapsedTime: CGFloat = 0
    private var deathCount: Int = 0
    private var animTime: CGFloat = 0
    private var deathFlashTimer: CGFloat = 0
    private var levelClearTimer: CGFloat = 0

    // Boss state (Level 21)
    private var bossCenter = CGPoint(x: 1450, y: 360)
    private var bossAngle: CGFloat = 0
    private var bossHp: Int = 3

    // Blood & Visual FX
    private var bloodSplatters: [BloodSplatter] = []

    // Progress storage
    private var bestTimes: [Int: CGFloat] = [:]
    private var completedLevels: Set<Int> = []

    // Input state (iPhone 7 Plus touch)
    private var moveLeftHeld: Bool = false
    private var moveRightHeld: Bool = false
    private var jumpHeld: Bool = false
    private var stickTouchId: ObjectIdentifier?
    private var stickOrigin: CGPoint = .zero
    private var stickOffset: CGPoint = .zero

    // MARK: - UI Views
    private var canvasView: SMBGameCanvasView!
    private var menuContainer: UIView!
    private var hudContainer: UIView!
    private var timerLabel: UILabel!
    private var levelTitleLabel: UILabel!
    private var leftBtn: UIButton!
    private var rightBtn: UIButton!
    private var jumpBtn: UIButton!
    private var dashBtn: UIButton!
    private var menuBtn: UIButton!
    private var restartBtn: UIButton!

    // MARK: - Lifecycle
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        view.isMultipleTouchEnabled = true

        buildAllForestLevels()
        setupCanvas()
        setupHUD()
        showMainMenu()

        lastTimestamp = CACurrentMediaTime()
        displayLink = CADisplayLink(target: self, selector: #selector(tick(_:)))
        displayLink?.add(to: .main, forMode: .common)
    }

    deinit {
        displayLink?.invalidate()
    }

    override var prefersStatusBarHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation { .landscapeRight }

    // MARK: - Canvas & HUD Setup
    private func setupCanvas() {
        canvasView = SMBGameCanvasView(frame: view.bounds)
        canvasView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        canvasView.isUserInteractionEnabled = false
        canvasView.provider = self
        view.addSubview(canvasView)

        menuContainer = UIView(frame: view.bounds)
        menuContainer.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(menuContainer)
    }

    private func setupHUD() {
        hudContainer = UIView(frame: view.bounds)
        hudContainer.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        hudContainer.isHidden = true
        view.addSubview(hudContainer)

        let topBanner = UIView(frame: CGRect(x: 24, y: 12, width: 340, height: 42))
        topBanner.backgroundColor = UIColor.white.withAlphaComponent(0.92)
        topBanner.layer.borderColor = UIColor.black.cgColor
        topBanner.layer.borderWidth = 3
        hudContainer.addSubview(topBanner)

        levelTitleLabel = UILabel(frame: CGRect(x: 10, y: 2, width: 225, height: 18))
        levelTitleLabel.font = UIFont.boldSystemFont(ofSize: 12)
        levelTitleLabel.textColor = .black
        topBanner.addSubview(levelTitleLabel)

        timerLabel = UILabel(frame: CGRect(x: 10, y: 18, width: 160, height: 22))
        timerLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 18, weight: .black)
        timerLabel.textColor = UIColor(red: 0.72, green: 0.08, blue: 0.08, alpha: 1.0)
        timerLabel.text = "0.00"
        topBanner.addSubview(timerLabel)

        restartBtn = makeHudActionButton(title: "RST", frame: CGRect(x: view.bounds.width - 134, y: 14, width: 52, height: 42), tint: UIColor.systemOrange)
        restartBtn.autoresizingMask = [.flexibleLeftMargin]
        restartBtn.addTarget(self, action: #selector(restartCurrentLevel), for: .touchUpInside)
        hudContainer.addSubview(restartBtn)

        menuBtn = makeHudActionButton(title: "MAP", frame: CGRect(x: view.bounds.width - 74, y: 14, width: 54, height: 42), tint: UIColor.darkGray)
        menuBtn.autoresizingMask = [.flexibleLeftMargin]
        menuBtn.addTarget(self, action: #selector(openLevelSelectFromGame), for: .touchUpInside)
        hudContainer.addSubview(menuBtn)

        let h = view.bounds.height
        let w = view.bounds.width

        leftBtn = makeTouchPadButton(title: "◀", frame: CGRect(x: 22, y: h - 84, width: 68, height: 64))
        leftBtn.autoresizingMask = [.flexibleTopMargin, .flexibleRightMargin]
        leftBtn.addTarget(self, action: #selector(pressLeftDown), for: .touchDown)
        leftBtn.addTarget(self, action: #selector(pressLeftUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        hudContainer.addSubview(leftBtn)

        rightBtn = makeTouchPadButton(title: "▶", frame: CGRect(x: 100, y: h - 84, width: 68, height: 64))
        rightBtn.autoresizingMask = [.flexibleTopMargin, .flexibleRightMargin]
        rightBtn.addTarget(self, action: #selector(pressRightDown), for: .touchDown)
        rightBtn.addTarget(self, action: #selector(pressRightUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        hudContainer.addSubview(rightBtn)

        dashBtn = makeTouchPadButton(title: "DASH", frame: CGRect(x: w - 178, y: h - 80, width: 70, height: 60))
        dashBtn.autoresizingMask = [.flexibleTopMargin, .flexibleLeftMargin]
        dashBtn.backgroundColor = UIColor(red: 0.78, green: 0.14, blue: 0.14, alpha: 0.85)
        dashBtn.addTarget(self, action: #selector(triggerDashAction), for: .touchDown)
        hudContainer.addSubview(dashBtn)

        jumpBtn = makeTouchPadButton(title: "JUMP", frame: CGRect(x: w - 98, y: h - 88, width: 78, height: 68))
        jumpBtn.autoresizingMask = [.flexibleTopMargin, .flexibleLeftMargin]
        jumpBtn.backgroundColor = UIColor(red: 0.14, green: 0.56, blue: 0.18, alpha: 0.88)
        jumpBtn.addTarget(self, action: #selector(pressJumpDown), for: .touchDown)
        jumpBtn.addTarget(self, action: #selector(pressJumpUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        hudContainer.addSubview(jumpBtn)
    }

    private func makeHudActionButton(title: String, frame: CGRect, tint: UIColor) -> UIButton {
        let btn = UIButton(type: .system)
        btn.frame = frame
        btn.setTitle(title, for: .normal)
        btn.setTitleColor(.white, for: .normal)
        btn.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .black)
        btn.backgroundColor = tint.withAlphaComponent(0.9)
        btn.layer.borderColor = UIColor.black.cgColor
        btn.layer.borderWidth = 2.5
        btn.layer.cornerRadius = 8
        return btn
    }

    private func makeTouchPadButton(title: String, frame: CGRect) -> UIButton {
        let btn = UIButton(type: .system)
        btn.frame = frame
        btn.setTitle(title, for: .normal)
        btn.setTitleColor(.white, for: .normal)
        btn.titleLabel?.font = UIFont.systemFont(ofSize: 18, weight: .black)
        btn.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        btn.layer.borderColor = UIColor.white.withAlphaComponent(0.8).cgColor
        btn.layer.borderWidth = 2.5
        btn.layer.cornerRadius = 14
        return btn
    }

    // MARK: - Screens: Main Menu, World Select, Level Select
    private func clearMenuContainer() {
        menuContainer.subviews.forEach { $0.removeFromSuperview() }
    }

    private func showMainMenu() {
        screenMode = .mainMenu
        hudContainer.isHidden = true
        menuContainer.isHidden = false
        clearMenuContainer()

        let w = menuContainer.bounds.width
        let h = menuContainer.bounds.height

        let bgRed = UIView(frame: menuContainer.bounds)
        bgRed.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        bgRed.backgroundColor = UIColor(red: 0.56, green: 0.04, blue: 0.05, alpha: 1.0)
        menuContainer.addSubview(bgRed)

        let portrait = MeatBoyPortraitView(frame: CGRect(x: 24, y: h * 0.16, width: w * 0.42, height: h * 0.72))
        portrait.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        menuContainer.addSubview(portrait)

        let logoBanner = UILabel(frame: CGRect(x: w * 0.36, y: 18, width: w * 0.58, height: 86))
        logoBanner.autoresizingMask = [.flexibleLeftMargin, .flexibleWidth]
        logoBanner.text = "SUPER MEAT BOY"
        logoBanner.textAlignment = .center
        logoBanner.font = UIFont.systemFont(ofSize: 34, weight: .black)
        logoBanner.textColor = UIColor(red: 1.0, green: 0.84, blue: 0.15, alpha: 1.0)
        logoBanner.layer.shadowColor = UIColor.black.cgColor
        logoBanner.layer.shadowOpacity = 1.0
        logoBanner.layer.shadowOffset = CGSize(width: 4, height: 4)
        logoBanner.layer.shadowRadius = 0
        menuContainer.addSubview(logoBanner)

        let menuBox = UIView(frame: CGRect(x: w * 0.46, y: 118, width: w * 0.46, height: h - 148))
        menuBox.autoresizingMask = [.flexibleLeftMargin, .flexibleWidth, .flexibleHeight]
        menuBox.backgroundColor = UIColor.black.withAlphaComponent(0.92)
        menuBox.layer.borderColor = UIColor.white.cgColor
        menuBox.layer.borderWidth = 3
        menuContainer.addSubview(menuBox)

        let stack = UIStackView(frame: menuBox.bounds.insetBy(dx: 18, dy: 14))
        stack.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        stack.axis = .vertical
        stack.spacing = 10
        stack.distribution = .fillEqually
        menuBox.addSubview(stack)

        let startBtn = makeMenuOptionButton(title: "▶ НАЧАТЬ ИГРУ")
        startBtn.addTarget(self, action: #selector(showWorldSelect), for: .touchUpInside)
        stack.addArrangedSubview(startBtn)

        let statsBtn = makeMenuOptionButton(title: "СТАТИСТИКА")
        statsBtn.addTarget(self, action: #selector(showStatsAlert), for: .touchUpInside)
        stack.addArrangedSubview(statsBtn)

        let themeBtn = makeMenuOptionButton(title: "МИР: \(worldTheme.rawValue)")
        themeBtn.addTarget(self, action: #selector(toggleWorldThemeButton(_:)), for: .touchUpInside)
        stack.addArrangedSubview(themeBtn)

        let hitBtn = makeMenuOptionButton(title: "ХИТБОКСЫ: \(showHitboxes ? "ВКЛ" : "ВЫКЛ")")
        hitBtn.addTarget(self, action: #selector(toggleHitboxesButton(_:)), for: .touchUpInside)
        stack.addArrangedSubview(hitBtn)
    }

    private func makeMenuOptionButton(title: String) -> UIButton {
        let btn = UIButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.setTitleColor(.white, for: .normal)
        btn.titleLabel?.font = UIFont.systemFont(ofSize: 18, weight: .black)
        btn.contentHorizontalAlignment = .left
        return btn
    }

    @objc private func toggleWorldThemeButton(_ sender: UIButton) {
        worldTheme = (worldTheme == .light) ? .dark : .light
        sender.setTitle("МИР: \(worldTheme.rawValue)", for: .normal)
        canvasView.setNeedsDisplay()
    }

    @objc private func toggleHitboxesButton(_ sender: UIButton) {
        showHitboxes.toggle()
        sender.setTitle("ХИТБОКСЫ: \(showHitboxes ? "ВКЛ" : "ВЫКЛ")", for: .normal)
        canvasView.setNeedsDisplay()
    }

    @objc private func showStatsAlert() {
        let total = levels.count
        let done = completedLevels.count
        let msg = "Пройдено уровней: \(done) / \(total)\nВсего смертей: \(deathCount)"
        let alert = UIAlertController(title: "СТАТИСТИКА", message: msg, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "ОК", style: .default))
        present(alert, animated: true)
    }

    @objc private func showWorldSelect() {
        screenMode = .worldSelect
        hudContainer.isHidden = true
        menuContainer.isHidden = false
        clearMenuContainer()

        let w = menuContainer.bounds.width
        let h = menuContainer.bounds.height

        let bg = UIView(frame: menuContainer.bounds)
        bg.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        bg.backgroundColor = (worldTheme == .light)
            ? UIColor(red: 0.68, green: 0.86, blue: 0.64, alpha: 1.0)
            : UIColor(red: 0.14, green: 0.11, blue: 0.16, alpha: 1.0)
        menuContainer.addSubview(bg)

        let header = UILabel(frame: CGRect(x: w * 0.2, y: 18, width: w * 0.6, height: 48))
        header.autoresizingMask = [.flexibleWidth]
        header.text = "CHAPTER I: THE FOREST"
        header.textAlignment = .center
        header.font = UIFont.systemFont(ofSize: 26, weight: .black)
        header.textColor = .black
        header.backgroundColor = UIColor(red: 0.66, green: 0.85, blue: 0.44, alpha: 1.0)
        header.layer.borderColor = UIColor.black.cgColor
        header.layer.borderWidth = 3
        menuContainer.addSubview(header)

        let forestHill = ForestWorldHillView(frame: CGRect(x: w * 0.22, y: h * 0.24, width: w * 0.56, height: h * 0.52))
        forestHill.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        menuContainer.addSubview(forestHill)

        let enterBtn = UIButton(type: .system)
        enterBtn.frame = CGRect(x: w * 0.5 - 140, y: h - 76, width: 280, height: 50)
        enterBtn.autoresizingMask = [.flexibleTopMargin]
        enterBtn.setTitle("ВЫБРАТЬ УРОВЕНЬ (1–20 + BOSS)", for: .normal)
        enterBtn.setTitleColor(.white, for: .normal)
        enterBtn.titleLabel?.font = UIFont.systemFont(ofSize: 15, weight: .black)
        enterBtn.backgroundColor = UIColor(red: 0.18, green: 0.58, blue: 0.20, alpha: 1.0)
        enterBtn.layer.borderColor = UIColor.black.cgColor
        enterBtn.layer.borderWidth = 3
        enterBtn.layer.cornerRadius = 8
        enterBtn.addTarget(self, action: #selector(showLevelSelect), for: .touchUpInside)
        menuContainer.addSubview(enterBtn)

        let backBtn = UIButton(type: .system)
        backBtn.frame = CGRect(x: 20, y: 20, width: 90, height: 38)
        backBtn.setTitle("◀ МЕНЮ", for: .normal)
        backBtn.setTitleColor(.white, for: .normal)
        backBtn.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .bold)
        backBtn.backgroundColor = UIColor.black.withAlphaComponent(0.8)
        backBtn.layer.cornerRadius = 6
        backBtn.addTarget(self, action: #selector(showMainMenu), for: .touchUpInside)
        menuContainer.addSubview(backBtn)
    }

    @objc private func showLevelSelect() {
        screenMode = .levelSelect
        hudContainer.isHidden = true
        menuContainer.isHidden = false
        clearMenuContainer()

        let w = menuContainer.bounds.width
        let h = menuContainer.bounds.height

        let bg = UIView(frame: menuContainer.bounds)
        bg.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        bg.backgroundColor = UIColor(red: 0.56, green: 0.78, blue: 0.48, alpha: 1.0)
        menuContainer.addSubview(bg)

        let titleLbl = UILabel(frame: CGRect(x: w * 0.22, y: 12, width: w * 0.56, height: 40))
        titleLbl.autoresizingMask = [.flexibleWidth]
        titleLbl.text = "THE FOREST — LEVELS 1..20 & BOSS"
        titleLbl.textAlignment = .center
        titleLbl.font = UIFont.systemFont(ofSize: 18, weight: .black)
        titleLbl.textColor = .black
        titleLbl.backgroundColor = UIColor(red: 0.68, green: 0.86, blue: 0.46, alpha: 1.0)
        titleLbl.layer.borderColor = UIColor.black.cgColor
        titleLbl.layer.borderWidth = 3
        menuContainer.addSubview(titleLbl)

        let backBtn = UIButton(type: .system)
        backBtn.frame = CGRect(x: 18, y: 14, width: 84, height: 36)
        backBtn.setTitle("◀ НАЗАД", for: .normal)
        backBtn.setTitleColor(.white, for: .normal)
        backBtn.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: .bold)
        backBtn.backgroundColor = UIColor.black.withAlphaComponent(0.85)
        backBtn.layer.cornerRadius = 6
        backBtn.addTarget(self, action: #selector(showWorldSelect), for: .touchUpInside)
        menuContainer.addSubview(backBtn)

        let scroll = UIScrollView(frame: CGRect(x: 20, y: 62, width: w - 40, height: h - 76))
        scroll.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        menuContainer.addSubview(scroll)

        let cols = 7
        let spacing: CGFloat = 10
        let cellW: CGFloat = max(76, (scroll.bounds.width - CGFloat(cols - 1) * spacing) / CGFloat(cols))
        let cellH: CGFloat = 62

        for idx in 0..<levels.count {
            let def = levels[idx]
            let row = idx / cols
            let col = idx % cols
            let x = CGFloat(col) * (cellW + spacing)
            let y = CGFloat(row) * (cellH + spacing)

            let btn = UIButton(type: .system)
            btn.frame = CGRect(x: x, y: y, width: cellW, height: cellH)
            btn.tag = idx

            let labelText = def.isBossLevel ? "BOSS\n\(def.title)" : "\(def.number)\n\(def.title)"
            btn.setTitle(labelText, for: .normal)
            btn.titleLabel?.numberOfLines = 2
            btn.titleLabel?.textAlignment = .center
            btn.titleLabel?.font = UIFont.systemFont(ofSize: 11, weight: .black)
            btn.setTitleColor(.white, for: .normal)

            let isDone = completedLevels.contains(def.number)
            if def.isBossLevel {
                btn.backgroundColor = UIColor(red: 0.72, green: 0.12, blue: 0.14, alpha: 1.0)
            } else if isDone {
                btn.backgroundColor = UIColor(red: 0.18, green: 0.56, blue: 0.22, alpha: 1.0)
            } else {
                btn.backgroundColor = UIColor(red: 0.78, green: 0.22, blue: 0.20, alpha: 1.0)
            }

            btn.layer.borderColor = UIColor.black.cgColor
            btn.layer.borderWidth = 2.5
            btn.layer.cornerRadius = 6
            btn.addTarget(self, action: #selector(handleLevelSelectTap(_:)), for: .touchUpInside)
            scroll.addSubview(btn)
        }

        let totalRows = Int(ceil(Double(levels.count) / Double(cols)))
        scroll.contentSize = CGSize(width: scroll.bounds.width, height: CGFloat(totalRows) * (cellH + spacing) + 12)
    }

    @objc private func handleLevelSelectTap(_ sender: UIButton) {
        startLevel(index: sender.tag)
    }

    @objc private func openLevelSelectFromGame() {
        showLevelSelect()
    }

    @objc private func restartCurrentLevel() {
        startLevel(index: currentLevelIndex)
    }

    // MARK: - Start & Reset Level
    private func startLevel(index: Int) {
        currentLevelIndex = max(0, min(levels.count - 1, index))
        let def = levels[currentLevelIndex]

        screenMode = .playing
        menuContainer.isHidden = true
        hudContainer.isHidden = false

        playerPos = def.spawnPoint
        playerVel = .zero
        isGrounded = false
        wallSlideDir = 0
        coyoteTimer = 0
        jumpBufferTimer = 0
        dashCooldown = 0
        dashActiveTimer = 0
        facingDir = 1
        levelElapsedTime = 0
        deathFlashTimer = 0
        levelClearTimer = 0

        bossCenter = CGPoint(x: def.worldSize.width - 360, y: 310)
        bossAngle = 0
        bossHp = 3

        levelTitleLabel.text = def.isBossLevel
            ? "THE FOREST — BOSS: \(def.title)"
            : "THE FOREST \(def.number)/20: \(def.title)"
        timerLabel.text = "0.00"
        canvasView.setNeedsDisplay()
    }

    private func killPlayer(at point: CGPoint) {
        deathCount += 1
        deathFlashTimer = 0.22

        for i in 0..<18 {
            let angle = CGFloat(i) * (CGFloat.pi * 2 / 18) + CGFloat.random(in: -0.2...0.2)
            let dist = CGFloat.random(in: 6...36)
            let spPos = CGPoint(x: point.x + cos(angle) * dist, y: point.y + sin(angle) * dist)
            bloodSplatters.append(BloodSplatter(
                pos: spPos,
                radius: CGFloat.random(in: 3.5...9.5),
                alpha: CGFloat.random(in: 0.65...0.95)
            ))
        }
        if bloodSplatters.count > 260 {
            bloodSplatters.removeFirst(bloodSplatters.count - 260)
        }

        let def = levels[currentLevelIndex]
        playerPos = def.spawnPoint
        playerVel = .zero
        dashActiveTimer = 0
        coyoteTimer = 0
        jumpBufferTimer = 0
    }

    // MARK: - Controls Handlers
    @objc private func pressLeftDown() { moveLeftHeld = true }
    @objc private func pressLeftUp() { moveLeftHeld = false }
    @objc private func pressRightDown() { moveRightHeld = true }
    @objc private func pressRightUp() { moveRightHeld = false }

    @objc private func pressJumpDown() {
        jumpHeld = true
        jumpBufferTimer = 0.14
    }

    @objc private func pressJumpUp() {
        jumpHeld = false
        if playerVel.y < -180 {
            playerVel.y *= 0.55
        }
    }

    @objc private func triggerDashAction() {
        guard screenMode == .playing, dashCooldown <= 0 else { return }
        dashActiveTimer = 0.16
        dashCooldown = 0.45
        let dirX: CGFloat
        if moveLeftHeld && !moveRightHeld {
            dirX = -1
        } else if moveRightHeld && !moveLeftHeld {
            dirX = 1
        } else {
            dirX = facingDir
        }
        facingDir = dirX
        playerVel = CGPoint(x: dirX * 720, y: -40)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        guard screenMode == .playing, levelClearTimer <= 0 else { return }

        for t in touches {
            let pt = t.location(in: hudContainer)
            if stickTouchId == nil && pt.x < hudContainer.bounds.width * 0.45 && pt.y < hudContainer.bounds.height - 96 {
                stickTouchId = ObjectIdentifier(t)
                stickOrigin = pt
                stickOffset = .zero
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesMoved(touches, with: event)
        guard screenMode == .playing else { return }

        for t in touches where ObjectIdentifier(t) == stickTouchId {
            let pt = t.location(in: hudContainer)
            let dx = pt.x - stickOrigin.x
            let dy = pt.y - stickOrigin.y
            let maxR: CGFloat = 38
            let dist = hypot(dx, dy)
            let cx = dist > maxR ? dx / dist * maxR : dx
            let cy = dist > maxR ? dy / dist * maxR : dy
            stickOffset = CGPoint(x: cx, y: cy)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        for t in touches where ObjectIdentifier(t) == stickTouchId {
            stickTouchId = nil
            stickOffset = .zero
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        for t in touches where ObjectIdentifier(t) == stickTouchId {
            stickTouchId = nil
            stickOffset = .zero
        }
    }

    // MARK: - Simulation Loop
    @objc private func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        let rawDt = now - lastTimestamp
        lastTimestamp = now
        let dt = CGFloat(min(max(rawDt, 1.0 / 120.0), 0.033))

        animTime += dt
        if deathFlashTimer > 0 {
            deathFlashTimer = max(0, deathFlashTimer - dt)
        }

        if screenMode != .playing {
            canvasView.setNeedsDisplay()
            return
        }

        if levelClearTimer > 0 {
            levelClearTimer -= dt
            if levelClearTimer <= 0 {
                let nextIdx = currentLevelIndex + 1
                if nextIdx < levels.count {
                    startLevel(index: nextIdx)
                } else {
                    showLevelSelect()
                }
            }
            canvasView.setNeedsDisplay()
            return
        }

        levelElapsedTime += dt
        timerLabel.text = String(format: "%.2f", levelElapsedTime)

        stepPlayerPhysics(dt: dt)
        stepBossIfNeeded(dt: dt)
        checkHazardsAndGoal()

        canvasView.setNeedsDisplay()
    }

    private func stepPlayerPhysics(dt: CGFloat) {
        let def = levels[currentLevelIndex]

        var inputX: CGFloat = 0
        if moveLeftHeld { inputX -= 1 }
        if moveRightHeld { inputX += 1 }
        if abs(stickOffset.x) > 8 {
            inputX = max(-1, min(1, stickOffset.x / 32.0))
        }

        if abs(inputX) > 0.1 {
            facingDir = inputX > 0 ? 1 : -1
        }

        coyoteTimer = isGrounded ? 0.10 : max(0, coyoteTimer - dt)
        jumpBufferTimer = max(0, jumpBufferTimer - dt)
        dashCooldown = max(0, dashCooldown - dt)

        let runSpeed: CGFloat = 330
        if dashActiveTimer > 0 {
            dashActiveTimer = max(0, dashActiveTimer - dt)
        } else {
            let accel: CGFloat = isGrounded ? 2600 : 1750
            let targetVx = inputX * runSpeed
            if playerVel.x < targetVx {
                playerVel.x = min(targetVx, playerVel.x + accel * dt)
            } else if playerVel.x > targetVx {
                playerVel.x = max(targetVx, playerVel.x - accel * dt)
            }

            let gravity: CGFloat = 1480
            playerVel.y = min(740, playerVel.y + gravity * dt)

            if wallSlideDir != 0 && playerVel.y > 130 {
                playerVel.y = 130
            }
        }

        if jumpBufferTimer > 0 {
            if coyoteTimer > 0 {
                playerVel.y = -565
                isGrounded = false
                coyoteTimer = 0
                jumpBufferTimer = 0
            } else if wallSlideDir != 0 {
                let jumpAwayDir = CGFloat(-wallSlideDir)
                playerVel.x = jumpAwayDir * 390
                playerVel.y = -545
                facingDir = jumpAwayDir
                wallSlideDir = 0
                jumpBufferTimer = 0
            }
        }

        // Move X and resolve walls
        playerPos.x += playerVel.x * dt
        playerPos.x = max(12, min(def.worldSize.width - playerSize.width - 12, playerPos.x))
        wallSlideDir = 0

        let pRectX = CGRect(origin: playerPos, size: playerSize)
        for plat in def.platforms where !plat.isOneWay {
            if pRectX.intersects(plat.rect) {
                if playerVel.x > 0 {
                    playerPos.x = plat.rect.minX - playerSize.width
                    playerVel.x = 0
                    if plat.isSticky && !isGrounded { wallSlideDir = 1 }
                } else if playerVel.x < 0 {
                    playerPos.x = plat.rect.maxX
                    playerVel.x = 0
                    if plat.isSticky && !isGrounded { wallSlideDir = -1 }
                }
            }
        }

        // Move Y and resolve floor/ceiling
        let prevBottom = playerPos.y + playerSize.height
        playerPos.y += playerVel.y * dt
        isGrounded = false

        let pRectY = CGRect(origin: playerPos, size: playerSize)
        for plat in def.platforms {
            if plat.isOneWay {
                let curBottom = playerPos.y + playerSize.height
                let horizOverlap = (playerPos.x + playerSize.width > plat.rect.minX + 4) && (playerPos.x < plat.rect.maxX - 4)
                if playerVel.y >= 0 && horizOverlap && prevBottom <= plat.rect.minY + 12 && curBottom >= plat.rect.minY {
                    playerPos.y = plat.rect.minY - playerSize.height
                    playerVel.y = 0
                    isGrounded = true
                }
            } else if pRectY.intersects(plat.rect) {
                if playerVel.y > 0 {
                    playerPos.y = plat.rect.minY - playerSize.height
                    playerVel.y = 0
                    isGrounded = true
                } else if playerVel.y < 0 {
                    playerPos.y = plat.rect.maxY
                    playerVel.y = 0
                }
            }
        }
    }

    private func stepBossIfNeeded(dt: CGFloat) {
        let def = levels[currentLevelIndex]
        guard def.isBossLevel else { return }

        bossAngle += dt * 2.2
        bossCenter.x = def.worldSize.width * 0.62 + cos(bossAngle * 0.55) * 210
        bossCenter.y = 310 + sin(bossAngle * 1.1) * 95
    }

    private func currentHazardCenter(_ h: Hazard) -> CGPoint {
        let ox = cos(animTime * h.swingSpeed + h.phase) * h.swingAmplitudeX
        let oy = sin(animTime * h.swingSpeed + h.phase) * h.swingAmplitudeY
        return CGPoint(x: h.baseCenter.x + ox, y: h.baseCenter.y + oy)
    }

    private func checkHazardsAndGoal() {
        let def = levels[currentLevelIndex]
        let pCenter = CGPoint(x: playerPos.x + playerSize.width * 0.5, y: playerPos.y + playerSize.height * 0.5)
        let pRadius = playerSize.width * 0.42

        if playerPos.y > def.worldSize.height + 40 {
            killPlayer(at: CGPoint(x: pCenter.x, y: def.worldSize.height - 20))
            return
        }

        for h in def.hazards {
            let hc = currentHazardCenter(h)
            let dist = hypot(pCenter.x - hc.x, pCenter.y - hc.y)
            if dist < (h.radius * 0.84 + pRadius) {
                killPlayer(at: pCenter)
                return
            }
        }

        if def.isBossLevel {
            let distBoss = hypot(pCenter.x - bossCenter.x, pCenter.y - bossCenter.y)
            if distBoss < (54 + pRadius) {
                killPlayer(at: pCenter)
                return
            }
            for s in 0..<4 {
                let sa = bossAngle + CGFloat(s) * (CGFloat.pi * 0.5)
                let sx = bossCenter.x + cos(sa) * 92
                let sy = bossCenter.y + sin(sa) * 92
                if hypot(pCenter.x - sx, pCenter.y - sy) < (24 + pRadius) {
                    killPlayer(at: pCenter)
                    return
                }
            }
        }

        let pRect = CGRect(origin: playerPos, size: playerSize)
        if pRect.intersects(def.goalRect) {
            completedLevels.insert(def.number)
            if let prevBest = bestTimes[def.number] {
                bestTimes[def.number] = min(prevBest, levelElapsedTime)
            } else {
                bestTimes[def.number] = levelElapsedTime
            }
            levelClearTimer = 0.75
        }
    }

    // MARK: - All 20 Forest Levels + Final Boss Level
    private func buildAllForestLevels() {
        levels.removeAll()

        let levelSpecs: [(String, CGSize, CGPoint, CGRect, [Platform], [Hazard], Bool)] = [
            // 1: First Steps
            ("FIRST STEPS", CGSize(width: 1400, height: 640), CGPoint(x: 90, y: 420),
             CGRect(x: 1250, y: 390, width: 42, height: 50),
             [
                Platform(rect: CGRect(x: 30, y: 470, width: 460, height: 170), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 560, y: 450, width: 320, height: 190), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 960, y: 440, width: 400, height: 200), isSticky: true, isOneWay: false)
             ],
             [
                Hazard(baseCenter: CGPoint(x: 720, y: 438), radius: 22, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 2, phase: 0)
             ], false),

            // 2: Wall Jump Intro
            ("WALL CLIMB", CGSize(width: 1400, height: 640), CGPoint(x: 90, y: 440),
             CGRect(x: 1250, y: 170, width: 42, height: 50),
             [
                Platform(rect: CGRect(x: 30, y: 490, width: 380, height: 150), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 410, y: 220, width: 52, height: 420), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 570, y: 220, width: 52, height: 420), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 740, y: 220, width: 620, height: 420), isSticky: true, isOneWay: false)
             ],
             [
                Hazard(baseCenter: CGPoint(x: 980, y: 208), radius: 22, isSaw: true, swingAmplitudeX: 90, swingAmplitudeY: 0, swingSpeed: 2.5, phase: 0)
             ], false),

            // 3: Saw Alley
            ("SAW ALLEY", CGSize(width: 1500, height: 640), CGPoint(x: 80, y: 420),
             CGRect(x: 1360, y: 340, width: 42, height: 50),
             [
                Platform(rect: CGRect(x: 20, y: 470, width: 1440, height: 170), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 1180, y: 390, width: 250, height: 28), isSticky: false, isOneWay: true)
             ],
             [
                Hazard(baseCenter: CGPoint(x: 420, y: 452), radius: 24, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 3, phase: 0),
                Hazard(baseCenter: CGPoint(x: 680, y: 452), radius: 24, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 3, phase: 1.5),
                Hazard(baseCenter: CGPoint(x: 940, y: 452), radius: 24, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 3, phase: 3.0)
             ], false),

            // 4: Pendulum Grove
            ("PENDULUM GROVE", CGSize(width: 1550, height: 640), CGPoint(x: 80, y: 420),
             CGRect(x: 1410, y: 360, width: 42, height: 50),
             [
                Platform(rect: CGRect(x: 20, y: 470, width: 320, height: 170), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 520, y: 440, width: 220, height: 200), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 920, y: 420, width: 220, height: 220), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 1280, y: 410, width: 230, height: 230), isSticky: true, isOneWay: false)
             ],
             [
                Hazard(baseCenter: CGPoint(x: 430, y: 330), radius: 26, isSaw: true, swingAmplitudeX: 55, swingAmplitudeY: 75, swingSpeed: 2.8, phase: 0),
                Hazard(baseCenter: CGPoint(x: 830, y: 310), radius: 26, isSaw: true, swingAmplitudeX: 55, swingAmplitudeY: 75, swingSpeed: 2.8, phase: 2.0)
             ], false),

            // 5: Timber Chimney
            ("TIMBER CHIMNEY", CGSize(width: 1400, height: 640), CGPoint(x: 90, y: 480),
             CGRect(x: 1220, y: 120, width: 42, height: 50),
             [
                Platform(rect: CGRect(x: 20, y: 530, width: 420, height: 110), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 440, y: 170, width: 48, height: 360), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 610, y: 170, width: 48, height: 360), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 780, y: 170, width: 48, height: 360), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 940, y: 170, width: 420, height: 470), isSticky: true, isOneWay: false)
             ],
             [
                Hazard(baseCenter: CGPoint(x: 530, y: 340), radius: 20, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 110, swingSpeed: 3.1, phase: 0),
                Hazard(baseCenter: CGPoint(x: 700, y: 340), radius: 20, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 110, swingSpeed: 3.1, phase: 2.2)
             ], false),

            // 6: Dash Gap
            ("DASH GAP", CGSize(width: 1650, height: 640), CGPoint(x: 80, y: 400),
             CGRect(x: 1500, y: 350, width: 42, height: 50),
             [
                Platform(rect: CGRect(x: 20, y: 450, width: 290, height: 190), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 520, y: 450, width: 240, height: 190), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 970, y: 430, width: 240, height: 210), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 1360, y: 400, width: 250, height: 240), isSticky: true, isOneWay: false)
             ],
             [
                Hazard(baseCenter: CGPoint(x: 640, y: 432), radius: 22, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 2, phase: 0),
                Hazard(baseCenter: CGPoint(x: 1090, y: 412), radius: 22, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 2, phase: 1)
             ], false),

            // 7: Canopy Steps
            ("CANOPY STEPS", CGSize(width: 1600, height: 640), CGPoint(x: 80, y: 460),
             CGRect(x: 1450, y: 160, width: 42, height: 50),
             [
                Platform(rect: CGRect(x: 20, y: 510, width: 260, height: 130), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 340, y: 430, width: 190, height: 24), isSticky: false, isOneWay: true),
                Platform(rect: CGRect(x: 590, y: 350, width: 190, height: 24), isSticky: false, isOneWay: true),
                Platform(rect: CGRect(x: 840, y: 270, width: 190, height: 24), isSticky: false, isOneWay: true),
                Platform(rect: CGRect(x: 1120, y: 210, width: 440, height: 430), isSticky: true, isOneWay: false)
             ],
             [
                Hazard(baseCenter: CGPoint(x: 435, y: 370), radius: 22, isSaw: true, swingAmplitudeX: 60, swingAmplitudeY: 0, swingSpeed: 2.7, phase: 0),
                Hazard(baseCenter: CGPoint(x: 685, y: 290), radius: 22, isSaw: true, swingAmplitudeX: 60, swingAmplitudeY: 0, swingSpeed: 2.7, phase: 1.5),
                Hazard(baseCenter: CGPoint(x: 935, y: 210), radius: 22, isSaw: true, swingAmplitudeX: 60, swingAmplitudeY: 0, swingSpeed: 2.7, phase: 3.0)
             ], false),

            // 8: Mossy Gauntlet
            ("MOSSY GAUNTLET", CGSize(width: 1650, height: 640), CGPoint(x: 80, y: 420),
             CGRect(x: 1510, y: 350, width: 42, height: 50),
             [
                Platform(rect: CGRect(x: 20, y: 470, width: 1590, height: 170), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 480, y: 360, width: 140, height: 22), isSticky: false, isOneWay: true),
                Platform(rect: CGRect(x: 840, y: 350, width: 140, height: 22), isSticky: false, isOneWay: true)
             ],
             [
                Hazard(baseCenter: CGPoint(x: 360, y: 454), radius: 22, isSaw: false, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 0, phase: 0),
                Hazard(baseCenter: CGPoint(x: 550, y: 338), radius: 24, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 3, phase: 0),
                Hazard(baseCenter: CGPoint(x: 720, y: 454), radius: 22, isSaw: false, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 0, phase: 0),
                Hazard(baseCenter: CGPoint(x: 910, y: 328), radius: 24, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 3, phase: 1.5),
                Hazard(baseCenter: CGPoint(x: 1180, y: 448), radius: 26, isSaw: true, swingAmplitudeX: 95, swingAmplitudeY: 0, swingSpeed: 3.5, phase: 0)
             ], false),

            // 9: Safety Third
            ("SAFETY THIRD", CGSize(width: 1600, height: 640), CGPoint(x: 80, y: 420),
             CGRect(x: 1460, y: 220, width: 42, height: 50),
             [
                Platform(rect: CGRect(x: 20, y: 470, width: 320, height: 170), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 450, y: 390, width: 180, height: 250), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 740, y: 320, width: 180, height: 320), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 1030, y: 270, width: 530, height: 370), isSticky: true, isOneWay: false)
             ],
             [
                Hazard(baseCenter: CGPoint(x: 540, y: 374), radius: 20, isSaw: false, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 0, phase: 0),
                Hazard(baseCenter: CGPoint(x: 830, y: 304), radius: 20, isSaw: false, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 0, phase: 0),
                Hazard(baseCenter: CGPoint(x: 1220, y: 245), radius: 26, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 85, swingSpeed: 3.2, phase: 0.7)
             ], false),

            // 10: Twin Pillars
            ("TWIN PILLARS", CGSize(width: 1550, height: 640), CGPoint(x: 80, y: 440),
             CGRect(x: 1410, y: 150, width: 42, height: 50),
             [
                Platform(rect: CGRect(x: 20, y: 490, width: 320, height: 150), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 470, y: 180, width: 46, height: 460), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 670, y: 180, width: 46, height: 460), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 870, y: 180, width: 46, height: 460), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 1060, y: 200, width: 450, height: 440), isSticky: true, isOneWay: false)
             ],
             [
                Hazard(baseCenter: CGPoint(x: 570, y: 320), radius: 24, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 120, swingSpeed: 3.4, phase: 0),
                Hazard(baseCenter: CGPoint(x: 770, y: 320), radius: 24, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 120, swingSpeed: 3.4, phase: 2.0)
             ], false),

            // 11: Briar Bounce
            ("BRIAR BOUNCE", CGSize(width: 1700, height: 640), CGPoint(x: 80, y: 420),
             CGRect(x: 1560, y: 330, width: 42, height: 50),
             [
                Platform(rect: CGRect(x: 20, y: 470, width: 260, height: 170), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 370, y: 430, width: 170, height: 24), isSticky: false, isOneWay: true),
                Platform(rect: CGRect(x: 630, y: 370, width: 170, height: 24), isSticky: false, isOneWay: true),
                Platform(rect: CGRect(x: 890, y: 430, width: 170, height: 24), isSticky: false, isOneWay: true),
                Platform(rect: CGRect(x: 1150, y: 380, width: 510, height: 260), isSticky: true, isOneWay: false)
             ],
             [
                Hazard(baseCenter: CGPoint(x: 455, y: 405), radius: 22, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 3, phase: 0),
                Hazard(baseCenter: CGPoint(x: 715, y: 345), radius: 22, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 3, phase: 1.5),
                Hazard(baseCenter: CGPoint(x: 975, y: 405), radius: 22, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 3, phase: 3.0),
                Hazard(baseCenter: CGPoint(x: 1340, y: 362), radius: 22, isSaw: false, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 0, phase: 0)
             ], false),

            // 12: Razor Ridge
            ("RAZOR RIDGE", CGSize(width: 1700, height: 640), CGPoint(x: 80, y: 380),
             CGRect(x: 1560, y: 310, width: 42, height: 50),
             [
                Platform(rect: CGRect(x: 20, y: 430, width: 1640, height: 210), isSticky: true, isOneWay: false)
             ],
             [
                Hazard(baseCenter: CGPoint(x: 340, y: 405), radius: 28, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 3.5, phase: 0),
                Hazard(baseCenter: CGPoint(x: 570, y: 405), radius: 28, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 3.5, phase: 1),
                Hazard(baseCenter: CGPoint(x: 800, y: 405), radius: 28, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 3.5, phase: 2),
                Hazard(baseCenter: CGPoint(x: 1030, y: 405), radius: 28, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 3.5, phase: 3),
                Hazard(baseCenter: CGPoint(x: 1260, y: 405), radius: 28, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 3.5, phase: 4)
             ], false),

            // 13: Thorn Drop
            ("THORN DROP", CGSize(width: 1600, height: 640), CGPoint(x: 80, y: 180),
             CGRect(x: 1450, y: 410, width: 42, height: 50),
             [
                Platform(rect: CGRect(x: 20, y: 230, width: 260, height: 410), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 410, y: 360, width: 220, height: 24), isSticky: false, isOneWay: true),
                Platform(rect: CGRect(x: 760, y: 480, width: 220, height: 24), isSticky: false, isOneWay: true),
                Platform(rect: CGRect(x: 1120, y: 460, width: 440, height: 180), isSticky: true, isOneWay: false)
             ],
             [
                Hazard(baseCenter: CGPoint(x: 520, y: 335), radius: 24, isSaw: true, swingAmplitudeX: 70, swingAmplitudeY: 0, swingSpeed: 3.2, phase: 0),
                Hazard(baseCenter: CGPoint(x: 870, y: 455), radius: 24, isSaw: true, swingAmplitudeX: 70, swingAmplitudeY: 0, swingSpeed: 3.2, phase: 2.0),
                Hazard(baseCenter: CGPoint(x: 1270, y: 444), radius: 20, isSaw: false, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 0, phase: 0)
             ], false),

            // 14: Lumber Vault
            ("LUMBER VAULT", CGSize(width: 1650, height: 640), CGPoint(x: 80, y: 440),
             CGRect(x: 1510, y: 140, width: 42, height: 50),
             [
                Platform(rect: CGRect(x: 20, y: 490, width: 320, height: 150), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 450, y: 220, width: 44, height: 320), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 680, y: 150, width: 44, height: 320), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 910, y: 220, width: 44, height: 320), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 1130, y: 190, width: 480, height: 450), isSticky: true, isOneWay: false)
             ],
             [
                Hazard(baseCenter: CGPoint(x: 565, y: 320), radius: 24, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 110, swingSpeed: 3.6, phase: 0),
                Hazard(baseCenter: CGPoint(x: 795, y: 300), radius: 24, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 110, swingSpeed: 3.6, phase: 1.6),
                Hazard(baseCenter: CGPoint(x: 1020, y: 320), radius: 24, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 110, swingSpeed: 3.6, phase: 3.2)
             ], false),

            // 15: Whirling Hollow
            ("WHIRLING HOLLOW", CGSize(width: 1750, height: 640), CGPoint(x: 80, y: 420),
             CGRect(x: 1610, y: 340, width: 42, height: 50),
             [
                Platform(rect: CGRect(x: 20, y: 470, width: 300, height: 170), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 460, y: 430, width: 260, height: 210), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 860, y: 410, width: 260, height: 230), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 1260, y: 390, width: 450, height: 250), isSticky: true, isOneWay: false)
             ],
             [
                Hazard(baseCenter: CGPoint(x: 590, y: 340), radius: 28, isSaw: true, swingAmplitudeX: 80, swingAmplitudeY: 60, swingSpeed: 3.5, phase: 0),
                Hazard(baseCenter: CGPoint(x: 990, y: 320), radius: 28, isSaw: true, swingAmplitudeX: 80, swingAmplitudeY: 60, swingSpeed: 3.5, phase: 2.1),
                Hazard(baseCenter: CGPoint(x: 1410, y: 374), radius: 22, isSaw: false, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 0, phase: 0)
             ], false),

            // 16: Crimson Sap
            ("CRIMSON SAP", CGSize(width: 1750, height: 640), CGPoint(x: 80, y: 420),
             CGRect(x: 1610, y: 240, width: 42, height: 50),
             [
                Platform(rect: CGRect(x: 20, y: 470, width: 280, height: 170), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 430, y: 390, width: 180, height: 24), isSticky: false, isOneWay: true),
                Platform(rect: CGRect(x: 740, y: 320, width: 180, height: 24), isSticky: false, isOneWay: true),
                Platform(rect: CGRect(x: 1050, y: 390, width: 180, height: 24), isSticky: false, isOneWay: true),
                Platform(rect: CGRect(x: 1350, y: 290, width: 360, height: 350), isSticky: true, isOneWay: false)
             ],
             [
                Hazard(baseCenter: CGPoint(x: 520, y: 365), radius: 22, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 3.8, phase: 0),
                Hazard(baseCenter: CGPoint(x: 830, y: 295), radius: 22, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 3.8, phase: 1.5),
                Hazard(baseCenter: CGPoint(x: 1140, y: 365), radius: 22, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 3.8, phase: 3.0)
             ], false),

            // 17: Sawtooth Canopy
            ("SAWTOOTH CANOPY", CGSize(width: 1800, height: 640), CGPoint(x: 80, y: 420),
             CGRect(x: 1660, y: 310, width: 42, height: 50),
             [
                Platform(rect: CGRect(x: 20, y: 470, width: 1740, height: 170), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 420, y: 350, width: 150, height: 22), isSticky: false, isOneWay: true),
                Platform(rect: CGRect(x: 780, y: 330, width: 150, height: 22), isSticky: false, isOneWay: true),
                Platform(rect: CGRect(x: 1140, y: 350, width: 150, height: 22), isSticky: false, isOneWay: true)
             ],
             [
                Hazard(baseCenter: CGPoint(x: 320, y: 454), radius: 20, isSaw: false, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 0, phase: 0),
                Hazard(baseCenter: CGPoint(x: 610, y: 444), radius: 28, isSaw: true, swingAmplitudeX: 70, swingAmplitudeY: 0, swingSpeed: 3.8, phase: 0),
                Hazard(baseCenter: CGPoint(x: 970, y: 444), radius: 28, isSaw: true, swingAmplitudeX: 70, swingAmplitudeY: 0, swingSpeed: 3.8, phase: 2.0),
                Hazard(baseCenter: CGPoint(x: 1360, y: 454), radius: 20, isSaw: false, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 0, phase: 0)
             ], false),

            // 18: Deepwood Dash
            ("DEEPWOOD DASH", CGSize(width: 1850, height: 640), CGPoint(x: 80, y: 400),
             CGRect(x: 1710, y: 290, width: 42, height: 50),
             [
                Platform(rect: CGRect(x: 20, y: 450, width: 250, height: 190), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 480, y: 430, width: 210, height: 210), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 900, y: 390, width: 210, height: 250), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 1320, y: 350, width: 490, height: 290), isSticky: true, isOneWay: false)
             ],
             [
                Hazard(baseCenter: CGPoint(x: 585, y: 402), radius: 26, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 4, phase: 0),
                Hazard(baseCenter: CGPoint(x: 1005, y: 362), radius: 26, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 4, phase: 1.5),
                Hazard(baseCenter: CGPoint(x: 1480, y: 334), radius: 22, isSaw: false, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 0, phase: 0)
             ], false),

            // 19: Fang & Blade
            ("FANG & BLADE", CGSize(width: 1850, height: 640), CGPoint(x: 80, y: 440),
             CGRect(x: 1710, y: 150, width: 42, height: 50),
             [
                Platform(rect: CGRect(x: 20, y: 490, width: 290, height: 150), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 440, y: 200, width: 44, height: 340), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 680, y: 160, width: 44, height: 340), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 920, y: 200, width: 44, height: 340), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 1160, y: 160, width: 44, height: 340), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 1360, y: 200, width: 450, height: 440), isSticky: true, isOneWay: false)
             ],
             [
                Hazard(baseCenter: CGPoint(x: 560, y: 300), radius: 25, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 115, swingSpeed: 4.0, phase: 0),
                Hazard(baseCenter: CGPoint(x: 800, y: 300), radius: 25, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 115, swingSpeed: 4.0, phase: 1.2),
                Hazard(baseCenter: CGPoint(x: 1040, y: 300), radius: 25, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 115, swingSpeed: 4.0, phase: 2.4),
                Hazard(baseCenter: CGPoint(x: 1260, y: 300), radius: 25, isSaw: true, swingAmplitudeX: 0, swingAmplitudeY: 115, swingSpeed: 4.0, phase: 3.6)
             ], false),

            // 20: Forest Edge
            ("FOREST EDGE", CGSize(width: 1950, height: 640), CGPoint(x: 80, y: 420),
             CGRect(x: 1810, y: 250, width: 42, height: 50),
             [
                Platform(rect: CGRect(x: 20, y: 470, width: 280, height: 170), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 420, y: 410, width: 180, height: 24), isSticky: false, isOneWay: true),
                Platform(rect: CGRect(x: 720, y: 340, width: 180, height: 24), isSticky: false, isOneWay: true),
                Platform(rect: CGRect(x: 1020, y: 410, width: 180, height: 24), isSticky: false, isOneWay: true),
                Platform(rect: CGRect(x: 1320, y: 330, width: 180, height: 24), isSticky: false, isOneWay: true),
                Platform(rect: CGRect(x: 1610, y: 300, width: 300, height: 340), isSticky: true, isOneWay: false)
             ],
             [
                Hazard(baseCenter: CGPoint(x: 510, y: 382), radius: 25, isSaw: true, swingAmplitudeX: 55, swingAmplitudeY: 0, swingSpeed: 4.2, phase: 0),
                Hazard(baseCenter: CGPoint(x: 810, y: 312), radius: 25, isSaw: true, swingAmplitudeX: 55, swingAmplitudeY: 0, swingSpeed: 4.2, phase: 1.5),
                Hazard(baseCenter: CGPoint(x: 1110, y: 382), radius: 25, isSaw: true, swingAmplitudeX: 55, swingAmplitudeY: 0, swingSpeed: 4.2, phase: 3.0),
                Hazard(baseCenter: CGPoint(x: 1410, y: 302), radius: 25, isSaw: true, swingAmplitudeX: 55, swingAmplitudeY: 0, swingSpeed: 4.2, phase: 4.5)
             ], false),

            // 21: Final Forest Boss - Lil' Slugger / Saw Fortress
            ("SAW FORTRESS", CGSize(width: 1950, height: 640), CGPoint(x: 90, y: 420),
             CGRect(x: 1810, y: 340, width: 42, height: 50),
             [
                Platform(rect: CGRect(x: 20, y: 470, width: 1910, height: 170), isSticky: true, isOneWay: false),
                Platform(rect: CGRect(x: 420, y: 350, width: 170, height: 24), isSticky: false, isOneWay: true),
                Platform(rect: CGRect(x: 860, y: 290, width: 190, height: 24), isSticky: false, isOneWay: true),
                Platform(rect: CGRect(x: 1320, y: 350, width: 170, height: 24), isSticky: false, isOneWay: true)
             ],
             [
                Hazard(baseCenter: CGPoint(x: 340, y: 454), radius: 22, isSaw: false, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 0, phase: 0),
                Hazard(baseCenter: CGPoint(x: 700, y: 444), radius: 26, isSaw: true, swingAmplitudeX: 60, swingAmplitudeY: 0, swingSpeed: 3.5, phase: 0),
                Hazard(baseCenter: CGPoint(x: 1580, y: 454), radius: 22, isSaw: false, swingAmplitudeX: 0, swingAmplitudeY: 0, swingSpeed: 0, phase: 0)
             ], true)
        ]

        for (idx, spec) in levelSpecs.enumerated() {
            levels.append(LevelDefinition(
                number: idx + 1,
                title: spec.0,
                worldSize: spec.1,
                spawnPoint: spec.2,
                goalRect: spec.3,
                platforms: spec.4,
                hazards: spec.5,
                isBossLevel: spec.6
            ))
        }
    }
}

// MARK: - Custom Drawing Canvas (SMB Forest + Boss + Bandage Girl)
private final class SMBGameCanvasView: UIView {
    weak var provider: GameViewController?

    override func draw(_ rect: CGRect) {
        guard let vc = provider, let ctx = UIGraphicsGetCurrentContext() else { return }
        if vc.currentLevelIndex >= vc.levels.count { return }

        let def = vc.levels[vc.currentLevelIndex]
        let isDark = (vc.worldTheme == .dark)

        // Sky / forest backdrop
        let skyTop = isDark
            ? UIColor(red: 0.14, green: 0.08, blue: 0.12, alpha: 1.0)
            : UIColor(red: 0.56, green: 0.78, blue: 0.52, alpha: 1.0)
        let skyBottom = isDark
            ? UIColor(red: 0.28, green: 0.12, blue: 0.14, alpha: 1.0)
            : UIColor(red: 0.80, green: 0.90, blue: 0.70, alpha: 1.0)

        let colors = [skyTop.cgColor, skyBottom.cgColor] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: rect.height), options: [])
        }

        // Camera scroll following player
        let camX = max(0, min(def.worldSize.width - rect.width, vc.playerPos.x + vc.playerSize.width * 0.5 - rect.width * 0.36))
        let camY = max(0, min(def.worldSize.height - rect.height, vc.playerPos.y + vc.playerSize.height * 0.5 - rect.height * 0.55))

        ctx.saveGState()
        ctx.translateBy(x: -camX, y: -camY)

        // Parallax forest trees
        let treeColor = isDark
            ? UIColor(red: 0.19, green: 0.09, blue: 0.11, alpha: 0.75)
            : UIColor(red: 0.36, green: 0.62, blue: 0.30, alpha: 0.55)
        ctx.setFillColor(treeColor.cgColor)
        for i in 0..<18 {
            let tx = CGFloat(i) * 140 + camX * 0.35
            let baseY = def.worldSize.height - 90
            ctx.fill(CGRect(x: tx + 18, y: baseY - 120, width: 14, height: 120))
            ctx.beginPath()
            ctx.move(to: CGPoint(x: tx - 24, y: baseY - 90))
            ctx.lineTo(x: tx + 25, y: baseY - 210)
            ctx.lineTo(x: tx + 74, y: baseY - 90)
            ctx.closePath()
            ctx.fillPath()
        }

        // Platforms with grass/moss top & dark outline
        for plat in def.platforms {
            let bodyColor = isDark
                ? UIColor(red: 0.25, green: 0.14, blue: 0.16, alpha: 1.0)
                : UIColor(red: 0.45, green: 0.26, blue: 0.12, alpha: 1.0)
            let topColor = isDark
                ? UIColor(red: 0.62, green: 0.16, blue: 0.16, alpha: 1.0)
                : UIColor(red: 0.26, green: 0.64, blue: 0.18, alpha: 1.0)

            ctx.setFillColor(bodyColor.cgColor)
            ctx.fill(plat.rect)

            let capRect = CGRect(x: plat.rect.minX, y: plat.rect.minY, width: plat.rect.width, height: min(14, plat.rect.height))
            ctx.setFillColor(topColor.cgColor)
            ctx.fill(capRect)

            ctx.setStrokeColor(UIColor.black.cgColor)
            ctx.setLineWidth(3)
            ctx.stroke(plat.rect)
        }

        // Blood splatters on world
        for sp in vc.bloodSplatters {
            ctx.setFillColor(UIColor(red: 0.72, green: 0.04, blue: 0.06, alpha: sp.alpha).cgColor)
            let r = CGRect(x: sp.pos.x - sp.radius, y: sp.pos.y - sp.radius, width: sp.radius * 2, height: sp.radius * 2)
            ctx.fillEllipse(in: r)
        }

        // Goal: Bandage Girl
        let gRect = def.goalRect
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fill(gRect)
        ctx.setStrokeColor(UIColor.black.cgColor)
        ctx.setLineWidth(2.5)
        ctx.stroke(gRect)
        // Pink bow
        ctx.setFillColor(UIColor.systemPink.cgColor)
        ctx.fillEllipse(in: CGRect(x: gRect.minX + 4, y: gRect.minY - 8, width: 14, height: 12))
        ctx.fillEllipse(in: CGRect(x: gRect.maxX - 18, y: gRect.minY - 8, width: 14, height: 12))
        // Cute eyes
        ctx.setFillColor(UIColor.black.cgColor)
        ctx.fill(CGRect(x: gRect.minX + 9, y: gRect.minY + 16, width: 5, height: 7))
        ctx.fill(CGRect(x: gRect.maxX - 14, y: gRect.minY + 16, width: 5, height: 7))

        // Hazards (Saws & Spikes)
        for h in def.hazards {
            let center = vc.currentHazardCenter(h)
            if h.isSaw {
                drawSawBlade(ctx: ctx, center: center, radius: h.radius, angle: vc.animTime * 9.0)
            } else {
                drawSpikeCluster(ctx: ctx, center: center, width: h.radius * 2, height: h.radius)
            }
        }

        // Final Boss (Level 21)
        if def.isBossLevel {
            for s in 0..<4 {
                let sa = vc.bossAngle + CGFloat(s) * (CGFloat.pi * 0.5)
                let sx = vc.bossCenter.x + cos(sa) * 92
                let sy = vc.bossCenter.y + sin(sa) * 92
                drawSawBlade(ctx: ctx, center: CGPoint(x: sx, y: sy), radius: 24, angle: -vc.animTime * 12)
            }
            drawSawBlade(ctx: ctx, center: vc.bossCenter, radius: 54, angle: vc.animTime * 6)
            ctx.setFillColor(UIColor(red: 0.78, green: 0.10, blue: 0.12, alpha: 1.0).cgColor)
            ctx.fillEllipse(in: CGRect(x: vc.bossCenter.x - 24, y: vc.bossCenter.y - 24, width: 48, height: 48))
            ctx.setStrokeColor(UIColor.black.cgColor)
            ctx.setLineWidth(3)
            ctx.strokeEllipse(in: CGRect(x: vc.bossCenter.x - 24, y: vc.bossCenter.y - 24, width: 48, height: 48))
        }

        // Player: Super Meat Boy
        let pRect = CGRect(origin: vc.playerPos, size: vc.playerSize)
        ctx.setFillColor(UIColor(red: 0.86, green: 0.12, blue: 0.14, alpha: 1.0).cgColor)
        ctx.fill(pRect)
        ctx.setStrokeColor(UIColor.black.cgColor)
        ctx.setLineWidth(2.5)
        ctx.stroke(pRect)

        // Eyes & smile
        let eyeOffsetX: CGFloat = (vc.facingDir > 0) ? 4 : -4
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fillEllipse(in: CGRect(x: pRect.midX - 7 + eyeOffsetX, y: pRect.minY + 6, width: 6, height: 7))
        ctx.fillEllipse(in: CGRect(x: pRect.midX + 1 + eyeOffsetX, y: pRect.minY + 6, width: 6, height: 7))

        ctx.setFillColor(UIColor.black.cgColor)
        ctx.fill(CGRect(x: pRect.midX - 5 + eyeOffsetX, y: pRect.minY + 8, width: 3, height: 4))
        ctx.fill(CGRect(x: pRect.midX + 3 + eyeOffsetX, y: pRect.minY + 8, width: 3, height: 4))
        ctx.fill(CGRect(x: pRect.midX - 6 + eyeOffsetX, y: pRect.minY + 17, width: 12, height: 3))

        if vc.showHitboxes {
            ctx.setStrokeColor(UIColor.cyan.cgColor)
            ctx.setLineWidth(1.5)
            ctx.stroke(pRect)
            for h in def.hazards {
                let c = vc.currentHazardCenter(h)
                let hr = h.radius * 0.84
                ctx.strokeEllipse(in: CGRect(x: c.x - hr, y: c.y - hr, width: hr * 2, height: hr * 2))
            }
        }

        ctx.restoreGState()

        // Death red flash overlay
        if vc.deathFlashTimer > 0 {
            ctx.setFillColor(UIColor(red: 0.85, green: 0.05, blue: 0.08, alpha: vc.deathFlashTimer * 2.2).cgColor)
            ctx.fill(rect)
        }
    }

    private func drawSawBlade(ctx: CGContext, center: CGPoint, radius: CGFloat, angle: CGFloat) {
        let teeth = 12
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: angle)

        ctx.beginPath()
        for i in 0..<(teeth * 2) {
            let a = CGFloat(i) * (CGFloat.pi / CGFloat(teeth))
            let r = (i % 2 == 0) ? radius : radius * 0.72
            let pt = CGPoint(x: cos(a) * r, y: sin(a) * r)
            if i == 0 { ctx.move(to: pt) } else { ctx.addLine(to: pt) }
        }
        ctx.closePath()
        ctx.setFillColor(UIColor(white: 0.78, alpha: 1.0).cgColor)
        ctx.fillPath()

        ctx.beginPath()
        for i in 0..<(teeth * 2) {
            let a = CGFloat(i) * (CGFloat.pi / CGFloat(teeth))
            let r = (i % 2 == 0) ? radius : radius * 0.72
            let pt = CGPoint(x: cos(a) * r, y: sin(a) * r)
            if i == 0 { ctx.move(to: pt) } else { ctx.addLine(to: pt) }
        }
        ctx.closePath()
        ctx.setStrokeColor(UIColor.black.cgColor)
        ctx.setLineWidth(2.2)
        ctx.strokePath()

        ctx.setFillColor(UIColor(red: 0.65, green: 0.12, blue: 0.12, alpha: 1.0).cgColor)
        ctx.fillEllipse(in: CGRect(x: -radius * 0.3, y: -radius * 0.3, width: radius * 0.6, height: radius * 0.6))
        ctx.restoreGState()
    }

    private func drawSpikeCluster(ctx: CGContext, center: CGPoint, width: CGFloat, height: CGFloat) {
        let count = 3
        let stepW = width / CGFloat(count)
        let startX = center.x - width * 0.5
        let baseY = center.y + height * 0.5

        for i in 0..<count {
            let x0 = startX + CGFloat(i) * stepW
            ctx.beginPath()
            ctx.move(to: CGPoint(x: x0, y: baseY))
            ctx.lineTo(x: x0 + stepW * 0.5, y: baseY - height)
            ctx.lineTo(x: x0 + stepW, y: baseY)
            ctx.closePath()
            ctx.setFillColor(UIColor(white: 0.85, alpha: 1.0).cgColor)
            ctx.fillPath()
            ctx.setStrokeColor(UIColor.black.cgColor)
            ctx.setLineWidth(2)
            ctx.strokePath()
        }
    }
}

// MARK: - Menu Art Views
private final class MeatBoyPortraitView: UIView {
    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let box = rect.insetBy(dx: 16, dy: 16)
        ctx.setFillColor(UIColor(red: 0.85, green: 0.10, blue: 0.12, alpha: 1.0).cgColor)
        ctx.fill(box)
        ctx.setStrokeColor(UIColor.black.cgColor)
        ctx.setLineWidth(4)
        ctx.stroke(box)

        // Eyes
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fillEllipse(in: CGRect(x: box.minX + box.width * 0.22, y: box.minY + box.height * 0.25, width: box.width * 0.22, height: box.height * 0.24))
        ctx.fillEllipse(in: CGRect(x: box.minX + box.width * 0.58, y: box.minY + box.height * 0.22, width: box.width * 0.22, height: box.height * 0.24))

        ctx.setFillColor(UIColor.black.cgColor)
        ctx.fillEllipse(in: CGRect(x: box.minX + box.width * 0.28, y: box.minY + box.height * 0.31, width: box.width * 0.10, height: box.height * 0.12))
        ctx.fillEllipse(in: CGRect(x: box.minX + box.width * 0.64, y: box.minY + box.height * 0.28, width: box.width * 0.10, height: box.height * 0.12))

        // Grin
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fill(CGRect(x: box.minX + box.width * 0.22, y: box.minY + box.height * 0.58, width: box.width * 0.56, height: box.height * 0.18))
        ctx.setStrokeColor(UIColor.black.cgColor)
        ctx.setLineWidth(3)
        ctx.stroke(CGRect(x: box.minX + box.width * 0.22, y: box.minY + box.height * 0.58, width: box.width * 0.56, height: box.height * 0.18))
    }
}

private final class ForestWorldHillView: UIView {
    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.setFillColor(UIColor(red: 0.32, green: 0.64, blue: 0.22, alpha: 1.0).cgColor)
        ctx.fillEllipse(in: CGRect(x: 12, y: rect.height * 0.28, width: rect.width - 24, height: rect.height * 1.1))
        ctx.setStrokeColor(UIColor.black.cgColor)
        ctx.setLineWidth(3.5)
        ctx.strokeEllipse(in: CGRect(x: 12, y: rect.height * 0.28, width: rect.width - 24, height: rect.height * 1.1))

        // Meat Boy on the hill
        let mb = CGRect(x: rect.midX - 18, y: rect.height * 0.22, width: 36, height: 36)
        ctx.setFillColor(UIColor(red: 0.85, green: 0.12, blue: 0.14, alpha: 1.0).cgColor)
        ctx.fill(mb)
        ctx.stroke(mb)
    }
}
