import AppKit
import SceneKit
import SwiftUI

/// SCNView subclass that reports which card is under the mouse.
final class CardTableView: SCNView {
    var onClick: ((Int?) -> Void)?
    var onHover: ((Int?) -> Void)?
    var isClickable: ((Int?) -> Bool)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    private func cardID(at event: NSEvent) -> Int? {
        let point = convert(event.locationInWindow, from: nil)
        let hits = hitTest(point, options: [.searchMode: SCNHitTestSearchMode.all.rawValue, .ignoreHiddenNodes: true])
        // The front-most card under the cursor (hits are sorted near to far).
        for hit in hits {
            if let id = TableScene.cardID(from: hit.node) { return id }
        }
        return nil
    }

    var onResize: ((CGFloat) -> Void)?

    override func layout() {
        super.layout()
        if bounds.height > 0 { onResize?(bounds.width / bounds.height) }
    }

    override func mouseDown(with event: NSEvent) {
        onClick?(cardID(at: event))
    }

    override func mouseMoved(with event: NSEvent) {
        let id = cardID(at: event)
        onHover?(id)
        (isClickable?(id) == true ? NSCursor.pointingHand : NSCursor.arrow).set()
    }

    override func mouseExited(with event: NSEvent) {
        onHover?(nil)
        NSCursor.arrow.set()
    }
}

struct TableView: NSViewRepresentable {
    let controller: GameController

    func makeNSView(context: Context) -> CardTableView {
        let view = CardTableView(frame: .zero, options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])
        view.scene = controller.table.scene
        view.pointOfView = controller.table.cameraNode
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 120
        view.backgroundColor = .black
        view.allowsCameraControl = false
        view.onClick = { [controller] id in controller.cardClicked(id) }
        view.onHover = { [controller] id in controller.hover(id) }
        view.isClickable = { [controller] id in controller.isClickable(id) }
        view.onResize = { [controller] aspect in controller.table.fitCamera(aspect: aspect) }
        return view
    }

    func updateNSView(_ nsView: CardTableView, context: Context) {}
}
