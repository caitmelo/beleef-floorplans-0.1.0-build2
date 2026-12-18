import SwiftUI
import UIKit
import SceneKit

/// Zoom lives in UIKit so the containing SwiftUI screen can scroll vertically at fit scale.
struct PlanViewport: UIViewRepresentable {
    let scan: FieldScan
    let rooms: [SurveyRoom]
    let selected: UUID?
    let reset: Int
    let onTap: (UUID?, PlanPoint?) -> Void

    func makeUIView(context: Context) -> PlanScroll {
        let scroll = PlanScroll(frame: .zero)
        scroll.update(self)
        return scroll
    }

    func updateUIView(_ view: PlanScroll, context: Context) {
        view.update(self)
    }
}

@MainActor
final class PlanScroll: UIScrollView, UIScrollViewDelegate {
    private final class Drawing: UIView {
        var model: PlanViewport?
        override func draw(_ rect: CGRect) {
            guard let model, let c = UIGraphicsGetCurrentContext() else { return }
            PlanPainter.draw(scan: model.scan, rooms: model.rooms, in: bounds, context: c, selected: model.selected)
        }
    }

    private let drawing = Drawing()
    private var lastSize = CGSize.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .white
        maximumZoomScale = 6
        minimumZoomScale = 1
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        delegate = self
        drawing.backgroundColor = .white
        drawing.contentMode = .redraw
        addSubview(drawing)
        drawing.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap(_:))))
        drawing.isAccessibilityElement = true
        drawing.accessibilityLabel = "Floor plan. Open Segments below to review individual measurements."
        drawing.accessibilityTraits = .image
    }

    required init?(coder: NSCoder) { return nil }

    func update(_ next: PlanViewport) {
        let old = drawing.model
        drawing.model = next
        if old?.scan.id != next.scan.id || old?.reset != next.reset {
            setZoomScale(1, animated: false)
            setContentOffset(.zero, animated: false)
        }
        if old?.scan != next.scan || old?.selected != next.selected || old?.rooms != next.rooms {
            drawing.setNeedsDisplay()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0, lastSize != bounds.size else { return }
        lastSize = bounds.size
        setZoomScale(1, animated: false)
        drawing.frame = CGRect(origin: .zero, size: lastSize)
        contentSize = lastSize
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { drawing }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        // Repaint text at higher resolution after pinching. Bound the backing bitmap on large devices.
        let native = window?.screen.scale ?? 2
        let limit = 3000 / max(1, max(drawing.bounds.width, drawing.bounds.height))
        drawing.contentScaleFactor = min(native * max(1, scale), limit)
        drawing.setNeedsDisplay()
    }

    @objc private func tap(_ sender: UITapGestureRecognizer) {
        guard let model = drawing.model else { return }
        let point = sender.location(in: drawing)
        let hit = PlanPainter.hit(point, scan: model.scan, rect: drawing.bounds,
                                  selected: model.selected, radius: 17 / max(1, zoomScale))
        let position = PlanPainter.location(point, scan: model.scan, rect: drawing.bounds)
        model.onTap(hit, position)
    }
}

/// A surface model rather than an inferred building shell. No fictitious floor slab,
/// roof, glass, wall thickness or stair connection is inserted to make a scan look complete.
struct PlanOrbit: UIViewRepresentable {
    let scan: FieldScan
    let reset: Int

    final class Memory {
        var scan: FieldScan?
        var reset = -1
    }

    func makeCoordinator() -> Memory { Memory() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero, options: nil)
        view.backgroundColor = UIColor(red: 0.964, green: 0.979, blue: 0.974, alpha: 1)
        view.antialiasingMode = .multisampling4X
        view.autoenablesDefaultLighting = true
        view.isAccessibilityElement = true
        view.accessibilityLabel = "3D surface model. Drag to rotate. Pinch to zoom."
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        guard context.coordinator.scan != scan || context.coordinator.reset != reset else { return }
        context.coordinator.scan = scan
        context.coordinator.reset = reset

        let scene = SCNScene()
        let shown = scan.segments.filter(\.appearsOnDrawing)
        guard let first = shown.first else {
            view.scene = scene
            return
        }
        var minX = first.start.x, maxX = minX
        var minZ = first.start.y, maxZ = minZ
        var bottom = first.base, top = first.base + first.height
        for segment in shown {
            minX = min(minX, min(segment.start.x, segment.end.x))
            maxX = max(maxX, max(segment.start.x, segment.end.x))
            minZ = min(minZ, min(segment.start.y, segment.end.y))
            maxZ = max(maxZ, max(segment.start.y, segment.end.y))
            bottom = min(bottom, segment.base)
            top = max(top, segment.base + segment.height)
        }
        let centreX = (maxX + minX) / 2, centreZ = (maxZ + minZ) / 2
        let centreY = (top + bottom) / 2
        let radius = max(0.5, hypot(hypot(maxX - minX, maxZ - minZ), top - bottom) / 2)

        for s in shown {
            // An orthographic plan's y-axis maps to the camera's world z-axis.
            // SCNPlane is centred on its local x/y plane so y-rotation has negative yaw.
            let yaw = -atan2(s.end.y - s.start.y, s.end.x - s.start.x)
            let node = SCNNode()
            node.position = SCNVector3(Float((s.start.x + s.end.x) / 2 - centreX),
                                       Float(s.base + s.height / 2 - centreY),
                                       Float((s.start.y + s.end.y) / 2 - centreZ))
            node.eulerAngles.y = Float(yaw)
            let surface = SCNPlane(width: CGFloat(s.length), height: CGFloat(s.height))
            let material = SCNMaterial()
            material.isDoubleSided = true
            if s.kind == .wall {
                material.diffuse.contents = s.hasWeakReading
                    ? UIColor(red: 0.93, green: 0.62, blue: 0.30, alpha: 1)
                    : UIColor(red: 0.60, green: 0.74, blue: 0.72, alpha: 1)
                material.lightingModel = .lambert
                material.transparency = 0.82
            } else {
                // A measured feature is drawn over its supporting wall rather than
                // cutting away guessed material. Offset the symbol (not the measured data)
                // by 5 mm on either side to avoid coplanar flicker when rotating.
                material.diffuse.contents = PlanInk.detail
                material.lightingModel = .constant
                let face = SCNNode(geometry: surface)
                face.position.z = 0.005
                node.addChildNode(face)
                let back = SCNNode(geometry: surface)
                back.position.z = -0.005
                node.addChildNode(back)
            }
            surface.materials = [material]
            if s.kind == .wall { node.geometry = surface }
            scene.rootNode.addChildNode(node)
        }

        let camera = SCNCamera()
        camera.fieldOfView = 52
        camera.zNear = 0.01
        camera.zFar = max(100, radius * 20)
        let eye = SCNNode()
        eye.camera = camera
        eye.position = SCNVector3(Float(1.45 * radius), Float(2.45 * radius), Float(1.9 * radius))
        eye.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(eye)
        view.allowsCameraControl = false
        view.scene = scene
        view.pointOfView = eye
        view.allowsCameraControl = true
        view.defaultCameraController.target = SCNVector3Zero
    }
}
