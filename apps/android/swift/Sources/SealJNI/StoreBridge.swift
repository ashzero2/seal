import CJNI
import Foundation
import SealStore

// The store half of the facade for app.seal.core.SealStore. A store crosses to Kotlin as an opaque
// handle (a retained box); records cross as JSON. Every decision stays in NoteStore.

final class StoreHandle {
    let store: NoteStore
    init(_ store: NoteStore) { self.store = store }
}

func store(_ handle: jlong) -> NoteStore {
    Unmanaged<StoreHandle>.fromOpaque(UnsafeRawPointer(bitPattern: Int(handle))!).takeUnretainedValue().store
}

/// Raises a Java IllegalStateException; the JNI return value is then ignored by the VM.
private func raise(_ env: Env, _ error: Error) {
    guard let jni = env.pointee?.pointee, let cls = jni.FindClass(env, "java/lang/IllegalStateException") else {
        return
    }
    _ = jni.ThrowNew(env, cls, "\(error)")
}

private func run<T>(_ env: Env, _ fallback: T, _ body: () throws -> T) -> T {
    do { return try body() } catch {
        raise(env, error)
        return fallback
    }
}

private func json<T: Encodable>(_ env: Env, _ value: T) throws -> jstring? {
    javaString(env, String(decoding: try JSONEncoder().encode(value), as: UTF8.self))
}

private struct NoteRecord: Encodable {
    let id: String
    let title: String
    let preview: String
    let body: String?
    let pinned: Bool
    let archived: Bool
    let trashed: Bool
    let hasOpenTodo: Bool
    let createdAt: Int64
    let updatedAt: Int64

    init(_ n: Note, withBody: Bool) {
        id = n.id; title = n.title; preview = n.preview; body = withBody ? n.body : nil
        pinned = n.pinned; archived = n.archived; trashed = n.trashed; hasOpenTodo = n.hasOpenTodo
        createdAt = Int64(n.createdAt.timeIntervalSince1970 * 1000)
        updatedAt = Int64(n.updatedAt.timeIntervalSince1970 * 1000)
    }
}

private struct TagRecord: Encodable {
    let name: String
    let path: String
    let count: Int
    let children: [TagRecord]
    init(_ t: TagNode) { name = t.name; path = t.path; count = t.count; children = t.children.map(TagRecord.init) }
}

private struct CountsRecord: Encodable {
    let all, untagged, todo, today, pinned, trash: Int
    init(_ c: SidebarCounts) {
        all = c.all; untagged = c.untagged; todo = c.todo; today = c.today; pinned = c.pinned; trash = c.trash
    }
}

private struct EditRecord: Encodable {
    let outcome: String
    let body: String?
    let copyId: String?
}

/// 0 all, 1 untagged, 2 todo, 3 today, 4 pinned, 5 archive, 6 trash, 7 tag (with `tag`).
private func filter(_ kind: jint, _ tag: String) -> NoteFilter {
    switch kind {
    case 1: .untagged
    case 2: .todo
    case 3: .today
    case 4: .pinned
    case 5: .archive
    case 6: .trash
    case 7: .tag(tag)
    default: .all
    }
}

@_cdecl("Java_app_seal_core_SealCore_storeOpen")
public func storeOpen(_ env: Env, _ this: jobject?, _ path: jstring?) -> jlong {
    run(env, 0) {
        let store = try NoteStore.open(at: swiftString(env, path))
        return jlong(Int(bitPattern: Unmanaged.passRetained(StoreHandle(store)).toOpaque()))
    }
}

@_cdecl("Java_app_seal_core_SealCore_storeClose")
public func storeClose(_ env: Env, _ this: jobject?, _ handle: jlong) {
    guard handle != 0, let p = UnsafeRawPointer(bitPattern: Int(handle)) else { return }
    Unmanaged<StoreHandle>.fromOpaque(p).release()
}

/// `sort`: 0 updated, 1 created, 2 title. `limit` <= 0 means no limit. Rows carry no body.
@_cdecl("Java_app_seal_core_SealCore_storeNotes")
public func storeNotes(
    _ env: Env, _ this: jobject?, _ handle: jlong, _ filterKind: jint, _ tag: jstring?, _ search: jstring?,
    _ sort: jint, _ limit: jint
) -> jstring? {
    run(env, nil) {
        let query = swiftString(env, search)
        let order: NoteSort = sort == 1 ? .createdDescending : (sort == 2 ? .titleAscending : .updatedDescending)
        let notes = try store(handle).notes(
            in: filter(filterKind, swiftString(env, tag)), search: query.isEmpty ? nil : query, sort: order,
            limit: limit > 0 ? Int(limit) : nil)
        return try json(env, notes.map { NoteRecord($0, withBody: false) })
    }
}

/// The note with its body, or JSON `null` when there is none (or it is a pending deletion).
@_cdecl("Java_app_seal_core_SealCore_storeNote")
public func storeNote(_ env: Env, _ this: jobject?, _ handle: jlong, _ id: jstring?) -> jstring? {
    run(env, nil) {
        let note = try store(handle).note(id: swiftString(env, id)).flatMap { $0.deleted ? nil : $0 }
        return try json(env, note.map { NoteRecord($0, withBody: true) })
    }
}

@_cdecl("Java_app_seal_core_SealCore_storeCreate")
public func storeCreate(_ env: Env, _ this: jobject?, _ handle: jlong, _ body: jstring?) -> jstring? {
    run(env, nil) {
        try json(env, NoteRecord(try store(handle).createNote(body: swiftString(env, body)), withBody: true))
    }
}

/// Saves typed text that was based on `base`, merging with any change that landed meanwhile.
@_cdecl("Java_app_seal_core_SealCore_storeCommitEdit")
public func storeCommitEdit(
    _ env: Env, _ this: jobject?, _ handle: jlong, _ id: jstring?, _ base: jstring?, _ text: jstring?
) -> jstring? {
    run(env, nil) {
        let outcome = try store(handle).commitEdit(
            id: swiftString(env, id), base: swiftString(env, base), text: swiftString(env, text))
        let record: EditRecord
        switch outcome {
        case .saved: record = EditRecord(outcome: "saved", body: nil, copyId: nil)
        case .merged(let body): record = EditRecord(outcome: "merged", body: body, copyId: nil)
        case .conflicted(let body, let copyID): record = EditRecord(outcome: "conflicted", body: body, copyId: copyID)
        case .missing: record = EditRecord(outcome: "missing", body: nil, copyId: nil)
        }
        return try json(env, record)
    }
}

/// `change`: 0 pin, 1 unpin, 2 archive, 3 unarchive, 4 trash, 5 restore, 6 delete forever.
@_cdecl("Java_app_seal_core_SealCore_storeChange")
public func storeChange(_ env: Env, _ this: jobject?, _ handle: jlong, _ id: jstring?, _ change: jint) {
    run(env, ()) {
        let store = store(handle)
        let id = swiftString(env, id)
        switch change {
        case 0, 1: try store.setPinned(id: id, change == 0)
        case 2, 3: try store.setArchived(id: id, change == 2)
        case 4: try store.trash(id: id)
        case 5: try store.restore(id: id)
        case 6: try store.deleteForever(id: id)
        default: break
        }
    }
}

@_cdecl("Java_app_seal_core_SealCore_storeEmptyTrash")
public func storeEmptyTrash(_ env: Env, _ this: jobject?, _ handle: jlong) {
    run(env, ()) { try store(handle).emptyTrash() }
}

@_cdecl("Java_app_seal_core_SealCore_storeTagTree")
public func storeTagTree(_ env: Env, _ this: jobject?, _ handle: jlong) -> jstring? {
    run(env, nil) { try json(env, try store(handle).tagTree().map(TagRecord.init)) }
}

/// Notes with changes the server hasn't received yet, deletions included.
@_cdecl("Java_app_seal_core_SealCore_storePurgeTrash")
public func storePurgeTrash(_ env: Env, _ this: jobject?, _ handle: jlong, _ beforeMillis: jlong) -> jint {
    run(env, 0) {
        jint(try store(handle).purgeTrash(trashedBefore: Date(timeIntervalSince1970: Double(beforeMillis) / 1000)))
    }
}

private struct ExportRecord: Encodable {
    let fileName: String
    let body: String
}

@_cdecl("Java_app_seal_core_SealCore_storeExport")
public func storeExport(_ env: Env, _ this: jobject?, _ handle: jlong) -> jstring? {
    run(env, nil) {
        try json(env, try store(handle).exportNotes().map { ExportRecord(fileName: $0.fileName, body: $0.body) })
    }
}

@_cdecl("Java_app_seal_core_SealCore_storePendingCount")
public func storePendingCount(_ env: Env, _ this: jobject?, _ handle: jlong) -> jint {
    run(env, 0) { jint(try store(handle).pendingPushes().count) }
}

@_cdecl("Java_app_seal_core_SealCore_storeCounts")
public func storeCounts(_ env: Env, _ this: jobject?, _ handle: jlong) -> jstring? {
    run(env, nil) { try json(env, CountsRecord(try store(handle).counts())) }
}
