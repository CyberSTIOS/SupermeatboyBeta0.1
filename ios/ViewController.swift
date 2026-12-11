import UIKit
import MetalKit

class ViewController: UIViewController {
    private var mtkView: MTKView!
    private var renderer: MetalRenderer!

    override func viewDidLoad() {
        super.viewDidLoad()

        guard let device = MTLCreateSystemDefaultDevice() else {
            fatalError("Metal is not supported on this device")
        }

        mtkView = MTKView(frame: view.bounds, device: device)
        mtkView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        mtkView.preferredFramesPerSecond = 60
        view.addSubview(mtkView)

        guard let newRenderer = MetalRenderer(metalKitView: mtkView) else {
            fatalError("Renderer failed to initialize")
        }

        renderer = newRenderer
        mtkView.delegate = renderer
    }

    override var prefersStatusBarHidden: Bool {
        return true
    }
}
