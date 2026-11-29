import CJNI
import Dispatch
import Foundation
import SealStore
import SealSync

// The sync half of the facade for app.seal.core.SealSync. Calls block the calling (background) thread
// while Swift's async work runs; Kotlin must never call them on the main thread.
// Failures throw app.seal.core.SyncException with a message "code: detail", where code is one of
// unauthorized, network, server:<code>, invalid, account_changed, other.

private final class Outcome<T>: @unchecked Sendable {
    var result: Result<T, Error>?
}

private func blocking<T>(_ work: @escaping @Sendable () async throws -> T) throws -> T {
    let outcome = Outcome<T>()
    let done = DispatchSemaphore(value: 0)
    Task {
        do { outcome.result = .success(try await work()) } catch { outcome.result = .failure(error) }
        done.signal()
    }
    done.wait()
    return try outcome.result!.get()
}

private func raiseSync(_ env: Env, _ error: Error) {
    guard let jni = env.pointee?.pointee, let cls = jni.FindClass(env, "app/seal/core/SyncException") else { return }
    let message: String
    switch error as? SyncError {
    case .unauthorized?: message = "unauthorized: \(error.localizedDescription)"
    case .network(let m)?: message = "network: \(m)"
    case .server(_, let code, let m)?: message = "server:\(code): \(m)"
    case .invalidResponse(let m)?: message = "invalid: \(m)"
    case .accountChanged?: message = "account_changed: \(error.localizedDescription)"
    case nil: message = "other: \(error)"
    }
    _ = jni.ThrowNew(env, cls, message)
}

private func runSync<T>(_ env: Env, _ fallback: T, _ body: () throws -> T) -> T {
    do { return try body() } catch {
        raiseSync(env, error)
        return fallback
    }
}

private func encoded<T: Encodable>(_ env: Env, _ value: T) throws -> jstring? {
    javaString(env, String(decoding: try JSONEncoder().encode(value), as: UTF8.self))
}

private func api(_ env: Env, _ server: jstring?) throws -> SealAPI {
    guard let url = URL(string: swiftString(env, server)) else { throw SyncError.invalidResponse("bad server URL") }
    return SealAPI(baseURL: url)
}

private struct SessionRecord: Encodable {
    let token: String
    let userId: String
    let deviceId: String
}

private struct SummaryRecord: Encodable {
    struct Rejection: Encodable {
        let noteId: String
        let code: String
        let message: String
    }
    let pushed, inserted, replaced, merged, removed, conflictsResolved: Int
    let conflictedCopies: [String]
    let conflictedNotes: [String]
    let rejected: [Rejection]

    init(_ s: SyncSummary) {
        pushed = s.pushed; inserted = s.pull.inserted; replaced = s.pull.replaced; merged = s.pull.merged
        removed = s.pull.removed; conflictsResolved = s.conflictsResolved
        conflictedCopies = s.pull.conflictedCopies
        conflictedNotes = s.pull.conflictedNotes
        rejected = s.rejected.map { Rejection(noteId: $0.noteID, code: $0.code, message: $0.message) }
    }
}

private struct IdentityRecord: Encodable {
    let server: String?
    let account: String?
    let accountName: String?
}

/// `register`: create the account instead of signing in to it.
@_cdecl("Java_app_seal_core_SealCore_syncSignIn")
public func syncSignIn(
    _ env: Env, _ this: jobject?, _ server: jstring?, _ username: jstring?, _ password: jstring?,
    _ device: jstring?, _ register: jboolean
) -> jstring? {
    runSync(env, nil) {
        let api = try api(env, server)
        let (user, pass, name) = (swiftString(env, username), swiftString(env, password), swiftString(env, device))
        let session = try blocking {
            register != 0
                ? try await api.register(username: user, password: pass, deviceName: name)
                : try await api.login(username: user, password: pass, deviceName: name)
        }
        return try encoded(env, SessionRecord(token: session.token, userId: session.userID, deviceId: session.deviceID))
    }
}

@_cdecl("Java_app_seal_core_SealCore_syncSignOut")
public func syncSignOut(_ env: Env, _ this: jobject?, _ server: jstring?, _ token: jstring?) {
    runSync(env, ()) {
        let api = try api(env, server)
        let token = swiftString(env, token)
        try blocking { try await api.logout(token: token) }
    }
}

/// One pull-then-push cycle. Throws account_changed when the library is bound to another account.
@_cdecl("Java_app_seal_core_SealCore_syncRun")
public func syncRun(
    _ env: Env, _ this: jobject?, _ handle: jlong, _ server: jstring?, _ token: jstring?, _ account: jstring?
) -> jstring? {
    runSync(env, nil) {
        let engine = SyncEngine(
            store: store(handle), api: try api(env, server), token: swiftString(env, token),
            account: swiftString(env, account))
        return try encoded(env, SummaryRecord(try blocking { try await engine.sync() }))
    }
}

@_cdecl("Java_app_seal_core_SealCore_storeIdentity")
public func storeIdentity(_ env: Env, _ this: jobject?, _ handle: jlong) -> jstring? {
    runSync(env, nil) {
        let id = try store(handle).syncIdentity()
        return try encoded(env, IdentityRecord(server: id.server, account: id.account, accountName: id.accountName))
    }
}

@_cdecl("Java_app_seal_core_SealCore_storeNeedsAccountChoice")
public func storeNeedsAccountChoice(
    _ env: Env, _ this: jobject?, _ handle: jlong, _ server: jstring?, _ account: jstring?
) -> jboolean {
    runSync(env, 0) {
        try store(handle).needsAccountChoice(server: swiftString(env, server), account: swiftString(env, account))
            ? 1 : 0
    }
}

@_cdecl("Java_app_seal_core_SealCore_storeBind")
public func storeBind(
    _ env: Env, _ this: jobject?, _ handle: jlong, _ server: jstring?, _ account: jstring?, _ name: jstring?
) {
    runSync(env, ()) {
        try store(handle).bind(
            server: swiftString(env, server), account: swiftString(env, account), accountName: swiftString(env, name))
    }
}

/// `keepNotes`: upload this library to the new account; otherwise replace it with that account's notes.
@_cdecl("Java_app_seal_core_SealCore_storeSwitchAccount")
public func storeSwitchAccount(
    _ env: Env, _ this: jobject?, _ handle: jlong, _ server: jstring?, _ account: jstring?, _ name: jstring?,
    _ keepNotes: jboolean
) {
    runSync(env, ()) {
        try store(handle).switchAccount(
            server: swiftString(env, server), account: swiftString(env, account), accountName: swiftString(env, name),
            keepNotes: keepNotes != 0)
    }
}
