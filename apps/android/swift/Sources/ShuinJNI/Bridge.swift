import CJNI
import Foundation
import ShuinCore
import ShuinStore

// The hand-written JNI facade for app.shuin.core.ShuinCore (ADR-004). Strings cross as UTF-16: JNI's
// "modified UTF-8" functions encode emoji as surrogate pairs, which Swift would reject.

public typealias Env = UnsafeMutablePointer<JNIEnv?>

func swiftString(_ env: Env, _ s: jstring?) -> String {
    guard let s, let jni = env.pointee?.pointee else { return "" }
    let length = Int(jni.GetStringLength(env, s))
    guard let chars = jni.GetStringChars(env, s, nil) else { return "" }
    defer { jni.ReleaseStringChars(env, s, chars) }
    return String(decoding: UnsafeBufferPointer(start: chars, count: length), as: UTF16.self)
}

func javaString(_ env: Env, _ s: String) -> jstring? {
    let units = Array(s.utf16)
    return units.withUnsafeBufferPointer { env.pointee?.pointee.NewString(env, $0.baseAddress, jsize($0.count)) }
}

private func javaInts(_ env: Env, _ values: [Int32]) -> jintArray? {
    guard let jni = env.pointee?.pointee, let array = jni.NewIntArray(env, jsize(values.count)) else { return nil }
    values.withUnsafeBufferPointer { jni.SetIntArrayRegion(env, array, 0, jsize($0.count), $0.baseAddress) }
    return array
}

@_cdecl("Java_app_shuin_core_ShuinCore_title")
public func title(_ env: Env, _ this: jobject?, _ body: jstring?) -> jstring? {
    javaString(env, TextRules.title(of: swiftString(env, body)))
}

@_cdecl("Java_app_shuin_core_ShuinCore_preview")
public func preview(_ env: Env, _ this: jobject?, _ body: jstring?) -> jstring? {
    javaString(env, TextRules.preview(of: swiftString(env, body)))
}

/// Newline-separated, in order of first appearance.
@_cdecl("Java_app_shuin_core_ShuinCore_tags")
public func tags(_ env: Env, _ this: jobject?, _ body: jstring?) -> jstring? {
    javaString(env, TextRules.tags(in: swiftString(env, body)).joined(separator: "\n"))
}

/// One `FenceLine` raw value per line of `text`.
@_cdecl("Java_app_shuin_core_ShuinCore_fenceRoles")
public func fenceRoles(_ env: Env, _ this: jobject?, _ text: jstring?) -> jintArray? {
    javaInts(env, Fence.lineRoles(in: swiftString(env, text)).map { Int32($0.rawValue) })
}

/// `revealStart` < 0 means no reveal. Encoded as described in LineSyntaxCode.
@_cdecl("Java_app_shuin_core_ShuinCore_lineSyntax")
public func lineSyntax(
    _ env: Env, _ this: jobject?, _ line: jstring?, _ fence: jint, _ isTitle: jboolean, _ revealStart: jint,
    _ revealEnd: jint
) -> jintArray? {
    let reveal = revealStart < 0 ? nil : Int(revealStart)..<Int(max(revealStart, revealEnd))
    let syntax = MarkdownSyntax.parse(
        swiftString(env, line), fence: FenceLine(rawValue: Int(fence)) ?? .none, isTitle: isTitle != 0,
        reveal: reveal)
    return javaInts(env, LineSyntaxCode.encode(syntax))
}

/// Opens (or creates) a store at `path`, adds notes, searches; returns a one-line report.
@_cdecl("Java_app_shuin_core_ShuinCore_storeCheck")
public func storeCheck(_ env: Env, _ this: jobject?, _ path: jstring?) -> jstring? {
    let report: String
    do {
        let store = try NoteStore.open(at: swiftString(env, path))
        let t0 = Date()
        try store.insert((0..<1000).map { Note(body: "# Spike note \($0) 🦭\n#spike/android merge cursor body \($0)") })
        let insertMs = Date().timeIntervalSince(t0) * 1000
        let t1 = Date()
        let hits = try store.notes(search: "merge cursor").count
        let searchMs = Date().timeIntervalSince(t1) * 1000
        let total = try store.counts().all
        let emoji = try store.notes(search: "Spike").first?.title.hasSuffix("🦭") == true
        report = String(
            format: "store ok: %d notes, +1000 in %.0f ms, search %d hits in %.1f ms, emoji title %@",
            total, insertMs, hits, searchMs, emoji ? "intact" : "BROKEN")
    } catch {
        report = "store error: \(error)"
    }
    return javaString(env, report)
}

// MARK: Exceptions

/// ThrowNew wants "modified UTF-8": supplementary scalars as CESU-8 surrogate pairs and NUL as
/// C0 80. Passing Swift's native UTF-8 makes CheckJNI abort on emoji in an error message.
private func modifiedUTF8(_ message: String) -> [CChar] {
    var out: [UInt8] = []
    func append(_ unit: UInt32) {
        if unit < 0x80 {
            out.append(UInt8(unit))
        } else if unit < 0x800 {
            out.append(UInt8(0xC0 | (unit >> 6)))
            out.append(UInt8(0x80 | (unit & 0x3F)))
        } else {
            out.append(UInt8(0xE0 | (unit >> 12)))
            out.append(UInt8(0x80 | ((unit >> 6) & 0x3F)))
            out.append(UInt8(0x80 | (unit & 0x3F)))
        }
    }
    for scalar in message.unicodeScalars {
        let value = scalar.value
        if value == 0 {
            out += [0xC0, 0x80]
        } else if value < 0x10000 {
            append(value)
        } else {
            let pair = value - 0x10000
            append(0xD800 + (pair >> 10))
            append(0xDC00 + (pair & 0x3FF))
        }
    }
    return out.map { CChar(bitPattern: $0) } + [0]
}

/// Throws a Java exception carrying `message` without stepping outside modified UTF-8.
func throwJava(_ env: Env, _ className: String, _ message: String) {
    guard let jni = env.pointee?.pointee, let cls = jni.FindClass(env, className) else { return }
    let bytes = modifiedUTF8(message)
    bytes.withUnsafeBufferPointer { buffer in
        if let base = buffer.baseAddress { _ = jni.ThrowNew(env, cls, base) }
    }
}
