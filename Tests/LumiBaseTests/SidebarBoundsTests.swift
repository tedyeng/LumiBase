import XCTest
import SwiftUI
import AppKit
@testable import LumiBase

private final class BoundsStore { var rects: [String: CGRect] = [:] }
private struct BoundsProbe: NSViewRepresentable {
    let name: String
    let store: BoundsStore
    final class Marker: NSView {
        var report: (() -> Void)?
        override func layout() { super.layout(); report?() }
    }
    func makeNSView(context: Context) -> Marker { Marker() }
    func updateNSView(_ view: Marker, context: Context) {
        view.report = { [weak view] in
            guard let view, let root = view.window?.contentView else { return }
            store.rects[name] = view.convert(view.bounds, to: root)
        }
    }
}
final class SidebarBoundsTests: XCTestCase {
    @MainActor func testColumnsStayWithinVisibleWindow() async throws {
        let state = AppState(preloader: PreviewPreloader(observeMemoryPressure: false))
        for width in [900.0, 1100, 1600] {
            for mode in WorkspaceMode.allCases {
              for viewMode in [ViewMode.grid, .loupe] {
               for panels in [(true, true), (true, false), (false, true), (false, false)] {
                state.viewMode = viewMode
                state.workspaceMode = mode
                let store = BoundsStore()
                let root = ZStack {
                    HStack(spacing: 0) {
                        if panels.0 {
                            LeftSidebarView(appState: state).background(BoundsProbe(name: "left", store: store))
                            Divider()
                        }
                        WorkspaceView(appState: state).frame(maxWidth: .infinity, maxHeight: .infinity).background(BoundsProbe(name: "workspace", store: store))
                        if panels.1 {
                            Divider()
                            RightInspectorView(appState: state).background(BoundsProbe(name: "right", store: store))
                        }
                    }
                }
                let host = NSHostingView(rootView: root)
                let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: width, height: 700), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
                host.sizingOptions = []
                window.contentView = host; window.orderFront(nil)
                window.setContentSize(CGSize(width: width, height: 700))
                host.setFrameSize(CGSize(width: width, height: 700))
                for _ in 0..<10 { host.layoutSubtreeIfNeeded(); try await Task.sleep(nanoseconds: 10_000_000) }
                for (name, rect) in store.rects {
                    print("COLUMN \(width) \(mode) \(name) \(rect)")
                    XCTAssertGreaterThanOrEqual(rect.minX, -1, "\(width) \(mode) \(name) clipped left")
                    XCTAssertLessThanOrEqual(rect.maxX, width + 1, "\(width) \(mode) \(name) clipped right")
                }
                XCTAssertEqual(store.rects.count, 1 + (panels.0 ? 1 : 0) + (panels.1 ? 1 : 0))
                XCTAssertGreaterThanOrEqual(try XCTUnwrap(store.rects["workspace"]).width, 280)
                func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
                let search = try XCTUnwrap(descendants(host).compactMap { $0 as? NSTextField }.first)
                let searchRect = search.convert(search.bounds, to: host)
                let workspace = try XCTUnwrap(store.rects["workspace"])
                XCTAssertGreaterThanOrEqual(searchRect.minX, workspace.minX)
                XCTAssertLessThanOrEqual(searchRect.maxX, workspace.maxX)
                if mode == .library && viewMode == .grid && panels.0 && panels.1 {
                    let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                    host.cacheDisplay(in: host.bounds, to: bitmap)
                    let destination = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".hermes/cache/scratch/sidebar-host-\(Int(width)).png")
                    try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: destination)
                    print("BACKING_SCALE \(window.backingScaleFactor) bitmap \(bitmap.pixelsWide)x\(bitmap.pixelsHigh)")
                }
                window.orderOut(nil); window.contentView = nil
               }
              }
            }
        }
    }
}
