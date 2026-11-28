import AppKit

public enum Profile {
    nonisolated(unsafe) public static var styleNs: UInt64 = 0
    nonisolated(unsafe) public static var styleCalls = 0
    nonisolated(unsafe) public static var fenceNs: UInt64 = 0
    nonisolated(unsafe) public static var fenceCalls = 0
    nonisolated(unsafe) public static var pillNs: UInt64 = 0
    nonisolated(unsafe) public static var pillCalls = 0

    nonisolated(unsafe) public static var logging = false
    nonisolated(unsafe) public static var requested: [NSRange] = []

    @inline(__always) public static func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
    public static func reset() { styleNs = 0; styleCalls = 0; fenceNs = 0; fenceCalls = 0; pillNs = 0; pillCalls = 0 }
}

public enum Snapshot {
    @MainActor
    public static func write(window: NSWindow, to path: String) {
        guard let view = window.contentView else { return }
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)

        // cacheDisplay skips the window background; composite onto it or those areas come out transparent.
        let size = view.bounds.size
        let composed = NSImage(size: size)
        window.effectiveAppearance.performAsCurrentDrawingAppearance {
            composed.lockFocus()
            window.backgroundColor.setFill()
            NSRect(origin: .zero, size: size).fill()
            composed.unlockFocus()
        }
        composed.lockFocus()
        rep.draw(in: NSRect(origin: .zero, size: size))
        composed.unlockFocus()
        guard let tiff = composed.tiffRepresentation, let out = NSBitmapImageRep(data: tiff),
            let png = out.representation(using: .png, properties: [:])
        else { return }
        do { try png.write(to: URL(fileURLWithPath: path)); print("wrote \(path)") } catch {
            print("snapshot failed: \(error)")
        }
    }
}
