import XCTest
import AppKit
@testable import LumiBase

final class CR3ForegroundAdmissionTests: XCTestCase {
    /// Suspend admission, not decode: all queued jobs are real production Filmstrip
    /// requests. A foreground request must make progress independently of their lane.
    func testSelectedProxyDoesNotWaitForQueuedFilmstripAdmission() async throws {
        guard let directory = ProcessInfo.processInfo.environment["LUMIBASE_CR3_DIRECTORY"] else {
            throw XCTSkip("Requires real read-only CR3 fixtures")
        }
        let files = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: directory), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension.lowercased() == "cr3" }.sorted { $0.path < $1.path }
        XCTAssertGreaterThan(files.count, 20)
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TMPDIR"] ?? "/Users/kitleong/.hermes/cache/scratch").appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let assets = try files.prefix(21).map { source -> PhotoAsset in
            let copy = root.appendingPathComponent(source.lastPathComponent)
            try FileManager.default.copyItem(at: source, to: copy)
            return PhotoAsset(fileURL: copy, xmp: XMPParser.loadXMP(for: copy))
        }
        let queue = ThumbnailLoader.decodeOperationQueue
        queue.isSuspended = true
        defer { queue.isSuspended = false }
        let loader = ThumbnailLoader()
        let filmstrip = assets.prefix(20).map { asset in
            Task { await loader.loadCameraPreview(for: asset, maxPixelSize: 180) }
        }
        defer { filmstrip.forEach { $0.cancel() } }
        let deadline = ProcessInfo.processInfo.systemUptime + 5
        while queue.operationCount < 20 && ProcessInfo.processInfo.systemUptime < deadline {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertEqual(queue.operationCount, 20, "Actual 180px Filmstrip requests must be queued before selection")
        let selected = assets[20]
        let complete = expectation(description: "Selected 1600px proxy bypasses queued Filmstrip admission")
        let start = ProcessInfo.processInfo.systemUptime
        let foreground = Task {
            let image = await loader.loadCameraPreview(for: selected, maxPixelSize: 1600)
            print("CR3_SELECTED_READY|request=\(selected.id)|ms=\((ProcessInfo.processInfo.systemUptime - start) * 1000)")
            XCTAssertNotNil(image)
            XCTAssertNotNil(ThumbnailLoader.readyCameraPreview(for: selected))
            complete.fulfill()
        }
        await fulfillment(of: [complete], timeout: 3)
        let pending = queue.operationCount
        print("CR3_ADMISSION|selected=\(selected.id)|filmstripPending=\(pending)|bound=\(queue.maxConcurrentOperationCount)")
        XCTAssertEqual(pending, 20, "Foreground must not enter or drain the Filmstrip queue")
        queue.isSuspended = false
        _ = await foreground.value
        for job in filmstrip { _ = await job.value }
    }
}
