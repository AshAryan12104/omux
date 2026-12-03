import AppKit
import SwiftUI

enum PaneResize {
    struct Anchor {
        weak var view: NSView?
    }

    static func resize(pane: UUID, toward direction: SplitDirection, anchors: [UUID: Anchor]) {
        let horizontal = direction.isHorizontal
        var child = anchors[pane]?.view
        while let current = child, let parent = current.superview {
            child = parent
            guard let split = parent as? NSSplitView, split.isVertical == horizontal,
                  let index = split.arrangedSubviews.firstIndex(where: { $0 === current }) else { continue }
            let step: CGFloat = 20
            let previous = direction.insertsBefore
            let neighborIndex = index + (previous ? -1 : 1)
            let neighbors = split.arrangedSubviews
            guard neighbors.indices.contains(neighborIndex) else { continue }
            let neighbor = neighbors[neighborIndex]
            guard anchors.contains(where: { id, anchor in
                id != pane && anchor.view?.isDescendant(of: neighbor) == true
            }) else { continue }
            let divider = previous ? index - 1 : index
            let before = neighbors[divider].frame
            let position = horizontal ? before.maxX : before.maxY
            let proposed = position + (previous ? -step : step)
            let constrained = min(max(proposed, split.minPossiblePositionOfDivider(at: divider)),
                                  split.maxPossiblePositionOfDivider(at: divider))
            split.setPosition(constrained, ofDividerAt: divider)
            return
        }
    }

    struct AnchorView: NSViewRepresentable {
        let workspace: Workspace
        let pane: UUID

        func makeNSView(context: Context) -> NSView {
            let view = NSView(frame: .zero)
            workspace.paneAnchors[pane] = Anchor(view: view)
            return view
        }

        func updateNSView(_ view: NSView, context: Context) {
            workspace.paneAnchors[pane] = Anchor(view: view)
        }
    }
}
