import Foundation
import MorphCursorCore
import Testing
@testable import MorphCursorMac

@Test func sharedCursorTracksFallbackAndWithdrawal() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("shared-cursor.bin")
    let provider = SharedCursorSnapshotProvider(outputURL: file)
    let settings = CursorSettings()
    for fallback in [false, true, false] {
        provider.update(settings: settings, state: .move, captureDuringNativeFallback: fallback)
        var observed: SharedCursorSnapshot?
        let deadline = Date().addingTimeInterval(3)
        repeat {
            if let data = try? Data(contentsOf: file),
               let decoded = SharedCursorSnapshot.decode(data),
               decoded.captureDuringNativeFallback == fallback {
                observed = decoded
                break
            }
            Thread.sleep(forTimeInterval: 0.01)
        } while Date() < deadline
        let snapshot = try #require(observed)
        #expect(snapshot.processIdentifier == getpid())
        #expect(snapshot.active)
        #expect(snapshot.premultipliedRGBA.contains { $0 != 0 })
    }
    provider.update(settings: settings, state: .text)
    provider.deactivate()
    #expect(!FileManager.default.fileExists(atPath: file.path))
    Thread.sleep(forTimeInterval: 0.05)
    #expect(!FileManager.default.fileExists(atPath: file.path))
}
