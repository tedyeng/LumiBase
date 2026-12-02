import SwiftUI

/// Center workspace hosting either the GridView or LoupeView
public struct WorkspaceView: View {
    @ObservedObject var appState: AppState
    
    public var body: some View {
        VStack(spacing: 0) {
            // Top Filter Bar
            TopFilterBarView(appState: appState)
            
            Divider().background(LightroomTheme.dividerColor)
            
            // Center View (Grid or Loupe)
            Group {
                switch appState.viewMode {
                case .grid:
                    GridView(appState: appState)
                case .loupe:
                    LoupeView(appState: appState)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(PhotoKeyboardFocusSurface(appState: appState))
            
            Divider().background(LightroomTheme.dividerColor)
            
            // Bottom Controls Bar
            BottomControlsBarView(appState: appState)
        }
        .background(LightroomTheme.workspaceBackground)
    }
}

/// Keeps complete control groups on screen instead of exporting their combined
/// minimum width into the centered three-column layout. Narrow windows gain rows;
/// wide windows retain a single row. Nothing is removed or horizontally clipped.
struct WrappingToolbarLayout: Layout {
    var spacing: CGFloat

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        var result: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let ideal = subview.sizeThatFits(.unspecified)
            let size = subview.sizeThatFits(ProposedViewSize(width: min(width, ideal.width), height: nil))
            if x > 0 && x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            result.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return result
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = max(0, proposal.width ?? subviews.reduce(0) { $0 + $1.sizeThatFits(.unspecified).width + spacing })
        let rects = frames(width: width, subviews: subviews)
        return CGSize(width: width, height: rects.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, rect) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            subview.place(at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY), anchor: .topLeading,
                          proposal: ProposedViewSize(rect.size))
        }
    }
}

/// Non-hit-testing native bounds marker; never steals image gestures or text focus.
struct PhotoKeyboardFocusSurface: NSViewRepresentable {
    let appState: AppState
    final class Surface: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Surface {
        let view = Surface()
        appState.photoKeyboardSurfaces.add(view)
        return view
    }
    func updateNSView(_ view: Surface, context: Context) {}
}
