import UIKit

final class GameViewController: UIViewController {
    private var levelIndex = 0
    private var pos = CGPoint(x: 80, y: 220)
    private var vel = CGPoint.zero
    private var grounded = false
    private var wallDir = 0
    private var moveDir: CGFloat = 0
    private var sawAngle: CGFloat = 0
    private var link: CADisplayLink?

    private let worldW: CGFloat = 1200
    private let pSize: CGFloat = 26
    private let platforms: [CGRect] = [
        CGRect(x: 20, y: 260, width: 340, height: 140),
        CGRect(x: 420, y: 120, width: 42, height: 280),
        CGRect(x: 560, y: 240, width: 280, height: 160),
        CGRect(x: 900, y: 210, width: 270, height: 190)
    ]
    private let saws: [CGPoint] = [
        CGPoint(x: 680, y: 222),
        CGPoint(x: 980, y: 192)
    ]
    private let goal = CGRect(x: 1110, y: 166, width: 34, height: 44)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        setupControls()
        resetLevel()
        link = CADisplayLink(target: self, selector: #selector(step))
        link?.add(to: .main, forMode: .common)
    }

    override var prefersStatusBarHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }

    private func resetLevel() {
        pos = CGPoint(x: 80, y: 220)
        vel = .zero
        grounded = false
        wallDir = 0
    }

    private func setupControls() {
        let h = view.bounds.height
        let w = view.bounds.width
        let makeBtn: (String, CGRect, Selector, Selector?) -> UIButton = { title, frame, down, up in
            let b = UIButton(type: .system)
            b.frame = frame
            b.setTitle(title, for: .normal)
            b.setTitleColor(.white, for: .normal)
            b.titleLabel?.font = .boldSystemFont(ofSize: 16)
            b.backgroundColor = UIColor.black.withAlphaComponent(0.6)
            b.layer.borderColor = UIColor.white.cgColor
            b.layer.borderWidth = 2
            b.layer.cornerRadius = 10
            b.addTarget(self, action: down, for: .touchDown)
            if let up = up { b.addTarget(self, action: up, for: [.touchUpInside, .touchUpOutside, .touchCancel]) }
            self.view.addSubview(b)
            return b
        }
        _ = makeBtn("◀", CGRect(x: 20, y: h - 72, width: 64, height: 54), #selector(goLeft), #selector(stopMove))
        _ = makeBtn("▶", CGRect(x: 94, y: h - 72, width: 64, height: 54), #selector(goRight), #selector(stopMove))
        _ = makeBtn("JUMP", CGRect(x: w - 104, y: h - 76, width: 82, height: 58), #selector(jump), nil)
        _ = makeBtn("LVL", CGRect(x: w - 76, y: 16, width: 56, height: 34), #selector(pickLevel), nil)
    }

    @objc private func goLeft() { moveDir = -1 }
    @objc private func goRight() { moveDir = 1 }
    @objc private func stopMove() { moveDir = 0 }

    @objc private func jump() {
        if grounded {
            vel.y = -520
            grounded = false
        } else if wallDir != 0 {
            vel.x = CGFloat(-wallDir) * 360
            vel.y = -500
            wallDir = 0
        }
    }

    @objc private func pickLevel() {
        let alert = UIAlertController(title: "THE FOREST", message: "Текущий уровень: \(levelIndex + 1)", preferredStyle: .actionSheet)
        for i in 1...5 {
            alert.addAction(UIAlertAction(title: "Уровень \(i)", style: .default) { _ in
                self.levelIndex = i - 1
                self.resetLevel()
            })
        }
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        present(alert, animated: true)
    }

    @objc private func step() {
        let dt: CGFloat = 1.0 / 60.0
        sawAngle += dt * 8
        vel.x = moveDir * 300
        vel.y = min(680, vel.y + 1400 * dt)
        if wallDir != 0 && vel.y > 120 { vel.y = 120 }

        pos.x = max(10, min(worldW - pSize - 10, pos.x + vel.x * dt))
        wallDir = 0
        let rx = CGRect(x: pos.x, y: pos.y, width: pSize, height: pSize)
        for p in platforms where rx.intersects(p) {
            if vel.x > 0 { pos.x = p.minX - pSize; wallDir = 1 }
            else if vel.x < 0 { pos.x = p.maxX; wallDir = -1 }
            vel.x = 0
        }

        pos.y += vel.y * dt
        grounded = false
        let ry = CGRect(x: pos.x, y: pos.y, width: pSize, height: pSize)
        for p in platforms where ry.intersects(p) {
            if vel.y > 0 { pos.y = p.minY - pSize; vel.y = 0; grounded = true }
            else if vel.y < 0 { pos.y = p.maxY; vel.y = 0 }
        }

        let center = CGPoint(x: pos.x + pSize * 0.5, y: pos.y + pSize * 0.5)
        if pos.y > 460 || saws.contains(where: { hypot(center.x - $0.x, center.y - $0.y) < 28 }) {
            resetLevel()
        } else if ry.intersects(goal) {
            levelIndex = (levelIndex + 1) % 5
            resetLevel()
        }
        view.setNeedsDisplay()
    }
}
