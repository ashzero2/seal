import Foundation
import ShuinStore

// Outside Apple platforms (Android) URLSession lives in its own module.
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

public enum SyncError: Error, Equatable, LocalizedError {
    case unauthorized
    case network(String)
    case server(status: Int, code: String, message: String)
    case invalidResponse(String)
    /// The library is bound to another server or account; syncing would mix two libraries.
    case accountChanged

    public var errorDescription: String? {
        switch self {
        case .unauthorized: "Signed out. Please sign in again."
        case .accountChanged: "These notes belong to a different account. Sign in again to choose what to do."
        case .network(let m): "Can't reach the server: \(m)"
        case .server(_, _, let m): m
        case .invalidResponse(let m): "Unexpected response from the server: \(m)"
        }
    }

    public var isTransient: Bool {
        switch self {
        case .network: true
        case .server(let status, _, _): status >= 500 || status == 429
        default: false
        }
    }
}

public struct Session: Equatable, Sendable {
    public let token: String
    public let deviceID: String
    public let userID: String
}

public struct ChangesPage: Equatable, Sendable {
    public let notes: [RemoteNote]
    public let cursor: String
    public let hasMore: Bool
}

public enum PutResult: Equatable, Sendable {
    case accepted(RemoteNote)
    case conflict(RemoteNote)
    case unknownNote
}

/// Typed client for the protocol in `spec/openapi.yaml`. Stateless: the token is passed per call.
public struct ShuinAPI: Sendable {
    public let baseURL: URL
    private let session: URLSession

    public init(baseURL: URL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    // MARK: Auth

    public func register(username: String, password: String, deviceName: String) async throws -> Session {
        try await credentials("v1/auth/register", username, password, deviceName)
    }

    public func login(username: String, password: String, deviceName: String) async throws -> Session {
        try await credentials("v1/auth/login", username, password, deviceName)
    }

    public func logout(token: String) async throws {
        _ = try await send("POST", "v1/auth/logout", token: token, body: nil as Never?, expect: [204])
    }

    private func credentials(_ path: String, _ username: String, _ password: String, _ deviceName: String) async throws
        -> Session
    {
        struct Body: Encodable { let username, password, device_name: String }
        struct Reply: Decodable { let token, device_id, user_id: String }
        let (_, data) = try await send(
            "POST", path, token: nil, body: Body(username: username, password: password, device_name: deviceName),
            expect: [200, 201])
        let r = try decode(Reply.self, data)
        return Session(token: r.token, deviceID: r.device_id, userID: r.user_id)
    }

    // MARK: Sync

    public func changes(token: String, since: String?, limit: Int = 200) async throws -> ChangesPage {
        struct Reply: Decodable { let notes: [NoteDTO]; let cursor: String; let has_more: Bool }
        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if let since { query.append(URLQueryItem(name: "since", value: since)) }
        let (_, data) = try await send(
            "GET", "v1/changes", query: query, token: token, body: nil as Never?, expect: [200])
        let r = try decode(Reply.self, data)
        return ChangesPage(notes: r.notes.map(\.remote), cursor: r.cursor, hasMore: r.has_more)
    }

    public func put(token: String, note: Note, baseRev: Int) async throws -> PutResult {
        struct Reply409: Decodable { let server_note: NoteDTO }
        let body = NoteWriteDTO(
            base_rev: baseRev, body: note.body, body_format: "markdown",
            pinned: note.pinned, archived: note.archived, trashed: note.trashed, deleted: note.deleted,
            created_at: note.createdAt, updated_at: note.updatedAt, trashed_at: note.trashedAt)
        let (status, data) = try await send(
            "PUT", "v1/notes/\(note.id)", token: token, body: body, expect: [200, 404, 409])
        switch status {
        case 200: return .accepted(try decode(NoteDTO.self, data).remote)
        case 409: return .conflict(try decode(Reply409.self, data).server_note.remote)
        case 404: return .unknownNote
        default: throw SyncError.invalidResponse("unexpected status \(status)")
        }
    }

    // MARK: Transport

    /// Returns statuses listed in `expect`; 401 maps to `.unauthorized`, other failures to `.server`.
    @discardableResult
    private func send<B: Encodable>(
        _ method: String, _ path: String, query: [URLQueryItem] = [], token: String?, body: B?, expect: Set<Int>
    ) async throws -> (status: Int, data: Data) {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        guard components != nil else { throw SyncError.invalidResponse("invalid server address") }
        if !query.isEmpty { components?.queryItems = query }
        guard let url = components?.url else { throw SyncError.invalidResponse("invalid server address") }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 30
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try Self.encoder.encode(body)
        }

        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw SyncError.network((error as? URLError)?.localizedDescription ?? error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { throw SyncError.invalidResponse("not an HTTP response") }
        if expect.contains(http.statusCode) { return (http.statusCode, data) }
        if http.statusCode == 401 { throw SyncError.unauthorized }

        let e = try? Self.decoder.decode(ErrorReply.self, from: data)
        throw SyncError.server(
            status: http.statusCode, code: e?.error.code ?? "unknown",
            message: e?.error.message ?? "HTTP \(http.statusCode)")
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do { return try Self.decoder.decode(type, from: data) } catch {
            throw SyncError.invalidResponse(String(describing: error))
        }
    }

    // MARK: JSON

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let s = try decoder.singleValueContainer().decode(String.self)
            guard let date = parseDate(s) else {
                throw DecodingError.dataCorrupted(
                    .init(codingPath: decoder.codingPath, debugDescription: "bad date \(s)"))
            }
            return date
        }
        return d
    }()

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true, timeZone: .gmt)))
        }
        return e
    }()

    /// Go emits fractional seconds of any length; Foundation handles only milliseconds, so the rest is cut.
    static func parseDate(_ raw: String) -> Date? {
        var s = raw
        if let dot = s.firstIndex(of: "."), let end = s[dot...].firstIndex(where: { !$0.isNumber && $0 != "." }) {
            let digits = s[s.index(after: dot)..<end]
            s = String(s[..<dot]) + "." + digits.prefix(3).padding(toLength: 3, withPad: "0", startingAt: 0) + s[end...]
        }
        if let d = try? Date(s, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) { return d }
        return try? Date(s, strategy: Date.ISO8601FormatStyle())
    }
}

// MARK: Wire types

private struct ErrorReply: Decodable {
    struct Body: Decodable { let code, message: String }
    let error: Body
}

private struct NoteDTO: Codable {
    let id: String
    let body: String
    let body_format: String
    let pinned: Bool
    let archived: Bool
    let trashed: Bool
    let deleted: Bool
    let created_at: Date
    let updated_at: Date
    let trashed_at: Date?
    let rev: Int

    var remote: RemoteNote {
        RemoteNote(
            id: id, body: body, bodyFormat: body_format,
            pinned: pinned, archived: archived, trashed: trashed, deleted: deleted,
            createdAt: created_at, updatedAt: updated_at, trashedAt: trashed_at, rev: rev)
    }
}

private struct NoteWriteDTO: Encodable {
    let base_rev: Int
    let body: String
    let body_format: String
    let pinned: Bool
    let archived: Bool
    let trashed: Bool
    let deleted: Bool
    let created_at: Date
    let updated_at: Date
    let trashed_at: Date?
}
