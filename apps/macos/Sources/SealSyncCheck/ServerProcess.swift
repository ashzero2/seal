import Foundation

/// Builds and runs the real Go server for the integration check.
final class ServerProcess {
    let port: Int
    let dbPath: String
    let url: URL
    private let binary: String
    private let extraEnv: [String: String]
    private var process: Process?

    init(binary: String, dbPath: String, port: Int = Int.random(in: 30_000..<39_000), env: [String: String] = [:]) {
        self.binary = binary
        self.dbPath = dbPath
        self.port = port
        self.extraEnv = env
        self.url = URL(string: "http://127.0.0.1:\(port)")!
    }

    /// Compiles `server/cmd/seald` into `output` (needs Go on PATH).
    static func build(repoRoot: URL, output: String) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.arguments = ["go", "build", "-o", output, "./cmd/seald"]
        p.currentDirectoryURL = repoRoot.appendingPathComponent("server")
        let pipe = Pipe()
        p.standardError = pipe
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else {
            let msg = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw NSError(
                domain: "ServerProcess", code: 1, userInfo: [NSLocalizedDescriptionKey: "go build failed: \(msg)"])
        }
    }

    func start() async throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: binary)
        var env = ProcessInfo.processInfo.environment
        env["SEAL_ADDR"] = "127.0.0.1:\(port)"
        env["SEAL_DB"] = dbPath
        env["SEAL_REGISTRATION"] = "first"
        for (k, v) in extraEnv { env[k] = v }
        p.environment = env
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        process = p

        // Wait for /healthz.
        for _ in 0..<100 {
            if let (_, resp) = try? await URLSession.shared.data(from: url.appendingPathComponent("healthz")),
                (resp as? HTTPURLResponse)?.statusCode == 200
            {
                return
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        stop()
        throw NSError(
            domain: "ServerProcess", code: 2,
            userInfo: [NSLocalizedDescriptionKey: "server did not become healthy on port \(port)"])
    }

    /// Graceful stop (SIGTERM), waiting for exit.
    func stop() {
        guard let p = process, p.isRunning else { return }
        p.terminate()
        p.waitUntilExit()
        process = nil
    }

    deinit { stop() }
}
