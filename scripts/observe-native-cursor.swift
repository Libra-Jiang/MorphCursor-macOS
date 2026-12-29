import AppKit
import CoreGraphics
import CryptoKit
import Darwin
import Foundation

func signature(_ cursor: NSCursor) -> String? {
    guard let bitmap = cursor.image.representations.compactMap({ $0 as? NSBitmapImageRep })
        .min(by: { $0.pixelsWide * $0.pixelsHigh < $1.pixelsWide * $1.pixelsHigh }),
          let image = bitmap.cgImage, image.width <= 512, image.height <= 512,
          let context = CGContext(
              data: nil, width: image.width, height: image.height,
              bitsPerComponent: 8, bytesPerRow: image.width * 4,
              space: CGColorSpaceCreateDeviceRGB(),
              bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
          ), let buffer = context.data else { return nil }
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let bytes = Data(bytes: buffer, count: image.width * image.height * 4)
    guard stride(from: 3, to: bytes.count, by: 4).contains(where: { bytes[$0] >= 16 }) else { return nil }
    let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    return "\(image.width)x\(image.height):\(digest)"
}

_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)
guard let probe = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGCursorIsVisible") else { exit(2) }
let cursorVisible = unsafeBitCast(probe, to: (@convention(c) () -> boolean_t).self)
let stop = ProcessInfo.processInfo.systemUptime + 1.2
var observed = [String: Int]()
while ProcessInfo.processInfo.systemUptime < stop {
    autoreleasepool {
        if cursorVisible() != 0, let cursor = NSCursor.currentSystem,
           let fingerprint = signature(cursor) {
            observed[fingerprint, default: 0] += 1
        }
    }
    RunLoop.main.run(until: Date().addingTimeInterval(0.01))
}
for (fingerprint, count) in observed.sorted(by: { $0.key < $1.key }) {
    print("Consumer pid=\(getpid()) visible=\(count) \(fingerprint)")
}
