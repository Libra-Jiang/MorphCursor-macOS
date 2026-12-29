import Foundation
import MorphCursorCore
import MorphCursorRendering

final class SharedCursorSnapshotProvider {
    private struct DesiredSnapshot: Equatable {
        let settings: CursorSettings
        let state: CursorState
        let captureDuringNativeFallback: Bool
    }

    private let lock = NSLock()
    private let queue = DispatchQueue(
        label: "com.librajiang.MorphCursor.shared-cursor",
        qos: .utility
    )
    private let outputURL: URL
    private var generation: UInt64 = 0
    private var desired: DesiredSnapshot?
    private var fileMayExist = true

    init(outputURL: URL? = nil) {
        let defaultDirectory = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!.appendingPathComponent("MorphCursor", isDirectory: true)
        self.outputURL = outputURL
            ?? ProcessInfo.processInfo.environment["MORPHCURSOR_SHARED_CURSOR_PATH"]
                .map { URL(fileURLWithPath: $0) }
            ?? defaultDirectory.appendingPathComponent("shared-cursor.bin")
    }

    deinit {
        deactivate()
    }

    func update(settings: CursorSettings, state: CursorState, captureDuringNativeFallback: Bool = false) {
        let next = DesiredSnapshot(
            settings: settings, state: state, captureDuringNativeFallback: captureDuringNativeFallback
        )

        lock.lock()
        guard desired != next else {
            lock.unlock()
            return
        }
        desired = next
        fileMayExist = true
        generation &+= 1
        let requestedGeneration = generation
        lock.unlock()

        queue.async { [weak self] in
            guard let self else {
                return
            }
            var normalized = settings.normalize()
            normalized.showDiagnostics = false
            let data: Data?
            if let bitmap = SharedCursorBitmapRenderer.render(
                settings: normalized,
                state: state
            ) {
                let now = UInt64(Date().timeIntervalSince1970 * 1_000)
                data = SharedCursorSnapshot(
                    captureDuringNativeFallback: captureDuringNativeFallback,
                    processIdentifier: getpid(),
                    generatedAtMilliseconds: now,
                    pixelWidth: bitmap.pixelWidth,
                    pixelHeight: bitmap.pixelHeight,
                    pointWidth: bitmap.pointWidth,
                    pointHeight: bitmap.pointHeight,
                    hotspotX: bitmap.hotspotX,
                    hotspotY: bitmap.hotspotY,
                    rgba: bitmap.premultipliedRGBA
                )?.encoded()
            } else {
                data = nil
            }

            lock.lock()
            defer { lock.unlock() }
            guard generation == requestedGeneration, desired == next else {
                return
            }
            guard let data else {
                removeSnapshot()
                return
            }
            write(data)
        }
    }

    func deactivate() {
        lock.lock()
        defer { lock.unlock() }
        guard desired != nil || fileMayExist else {
            return
        }
        desired = nil
        generation &+= 1
        removeSnapshot()
    }

    private func removeSnapshot() {
        do {
            try FileManager.default.removeItem(at: outputURL)
            fileMayExist = false
        } catch CocoaError.fileNoSuchFile {
            fileMayExist = false
        } catch {
            fileMayExist = true
        }
    }

    private func write(_ data: Data) {
        let fileManager = FileManager.default
        let directory = outputURL.deletingLastPathComponent()
        do {
            try fileManager.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            try data.write(to: outputURL, options: .atomic)
            try? fileManager.setAttributes(
                [.posixPermissions: 0o600],
                ofItemAtPath: outputURL.path
            )
        } catch {
            removeSnapshot()
            Diagnostics.log("Unable to update shared cursor snapshot: \(error)")
        }
    }
}
