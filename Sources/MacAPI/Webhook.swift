import Foundation
import Hummingbird

struct Configuration: Decodable, Sendable {
    var audioOutputs: [OutputOverride]?
    var hiddenAudioOutputs: Set<String>?
    var host: String?
    var port: Int?
    var webhook: Webhook?
    struct Webhook: Decodable, Sendable {
        var enabled: Bool
        var prefix: String?
        var directory: String?
    }

    func mount(relativeTo base: URL) throws -> ScriptMount? {
        guard let webhook, webhook.enabled else { return nil }
        let prefix = webhook.prefix ?? "/c"
        let root = URL(fileURLWithPath: webhook.directory ?? "scripts", isDirectory: true, relativeTo: base)
        return try ScriptMount(directory: root.standardizedFileURL, prefix: prefix)
    }
}

func query(_ raw: String?) throws -> [String: String] {
    func decode(_ text: Substring) throws -> String {
        guard let result = text.replacingOccurrences(of: "+", with: " ").removingPercentEncoding,
            !result.utf8.contains(0)
        else { throw HTTPError(.badRequest) }
        return result
    }
    var values = [String: String]()
    for pair in (raw ?? "").split(separator: "&") {
        let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        let name = try decode(parts[0])
        guard !name.isEmpty, values[name] == nil else { throw HTTPError(.badRequest) }
        values[name] = try decode(parts.count > 1 ? parts[1] : "")
    }
    return values
}

struct ScriptForm: Codable, Sendable {
    struct Field: Codable, Sendable {
        let label: String
        let required: Bool?
    }

    struct Button: Codable, Sendable {
        let label: String
        let query: [String: String]
    }

    let title: String?
    let body: Field?
    let query: [String: Field]?
    let buttons: [Button]?

    func validate(parameters: [String]) throws {
        let allowed = Set(parameters)
        let inputs = Set((query ?? [:]).keys)
        guard inputs.isSubset(of: allowed) else {
            throw HTTPError(.internalServerError, message: "Unsupported form parameter")
        }
        guard let buttons else { return }
        let fixed = allowed.subtracting(inputs)
        guard !buttons.isEmpty, buttons.allSatisfy({ button in
            !button.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !button.query.isEmpty && Set(button.query.keys).isSubset(of: fixed)
                && button.query.values.allSatisfy { !$0.isEmpty && !$0.utf8.contains(0) }
        }) else { throw HTTPError(.internalServerError, message: "Invalid form buttons") }
    }
}

struct ScriptOptions: Decodable, Sendable {
    var enabled: Bool?
    var timeout: Int?
    var concurrency: Int?
    var parameters: [String]?
    var form: ScriptForm?

    var allowedParameters: [String] {
        var seen = Set<String>()
        return (parameters ?? ["msg"]).filter {
            $0.wholeMatch(of: /[a-z][a-z0-9_]{0,63}/) != nil &&
                !$0.hasPrefix("hook_") && !$0.hasSuffix("_proxy") && seen.insert($0).inserted
        }
    }
}

struct ScriptCatalog: Encodable, Sendable {
    struct Entry: Encodable, Sendable {
        let path: String
        let directory: String
        let parameters: [String]
        let timeout: Int
        let form: ScriptForm?
    }

    let enabled: Bool
    let scripts: [Entry]
}

struct Script: Sendable {
    let file: URL
    let options: ScriptOptions
    let path: String

    func environment(_ raw: String?) throws -> [String: String] {
        let values = try query(raw)
        let allowed = Set(options.allowedParameters)
        var env = [
            "PATH": ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin",
            "LANG": "en_US.UTF-8", "HOME": NSHomeDirectory(),
            "hook_method": "POST", "hook_path": path,
        ]
        for (key, value) in values {
            guard allowed.contains(key) else {
                throw HTTPError(.badRequest, message: "Unsupported query parameter")
            }
            env[key] = value
        }
        return env
    }
}

struct ScriptMount: Sendable {
    let directory: URL
    let prefix: String
    static let extensions = ["sh", "bash", "zsh", "py", "rb", "js", "pl"]
    private static let reserved: Set<Substring> = ["api", "assets", "events", "health"]

    private static func isReserved(_ path: String) -> Bool {
        reserved.contains(path.dropFirst().prefix { $0 != "/" })
    }

    init(directory: URL, prefix: String) throws {
        guard prefix == "/" || prefix.wholeMatch(of: /(\/[a-zA-Z0-9][a-zA-Z0-9_-]*)+/) != nil,
            !Self.isReserved(prefix),
            (try? directory.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        else { throw HTTPError(.badRequest, message: "Invalid webhook prefix or directory") }
        self.prefix = prefix == "/" ? "" : prefix
        self.directory = directory.resolvingSymlinksInPath()
    }

    func matches(_ path: String) -> Bool {
        path.hasPrefix(prefix + "/") && path != "/" && !Self.isReserved(path)
    }

    private static let maxDepth = 12

    private static func validSegment(_ name: String) -> Bool {
        name.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9_-]{0,100}/) != nil
    }

    // Only the catalog request walks the tree. POST still resolves a single route afresh.
    func list() throws -> [ScriptCatalog.Entry] {
        var candidates = Set<String>()
        func scan(_ folder: URL, _ path: String, depth: Int) throws {
            let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey]
            let files = try FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
            for file in files {
                guard let flags = try? file.resourceValues(forKeys: keys), flags.isSymbolicLink == false
                else { continue }
                if flags.isDirectory == true {
                    let name = file.lastPathComponent
                    if path.isEmpty && Self.reserved.contains(name[...]) { continue }
                    if depth < Self.maxDepth && Self.validSegment(name) {
                        try? scan(file, path + "/" + name, depth: depth + 1)
                    }
                } else if flags.isRegularFile == true, Self.extensions.contains(file.pathExtension) {
                    let name = file.deletingPathExtension().lastPathComponent
                    if Self.validSegment(name) { candidates.insert(path + "/" + name) }
                }
            }
        }
        try scan(directory, prefix, depth: 1)
        return candidates.sorted().compactMap { path in
            guard let script = try? lookup(path) else { return nil }
            let options = script.options
            let folder = path.dropFirst(prefix.count + 1).split(separator: "/").dropLast().joined(separator: "/")
            return ScriptCatalog.Entry(
                path: path, directory: folder, parameters: options.allowedParameters, timeout: options.timeout ?? 30, form: options.form)
        }
    }

    func lookup(_ path: String) throws -> Script {
        guard matches(path) else { throw HTTPError(.notFound) }
        let parts = path.dropFirst(prefix.count + 1).split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count <= Self.maxDepth, parts.allSatisfy({ Self.validSegment(String($0)) })
        else { throw HTTPError(.notFound) }
        let fm = FileManager.default
        var base = directory
        for part in parts.dropLast() {
            base.appendPathComponent(String(part), isDirectory: true)
            guard let flags = try? base.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey]),
                flags.isSymbolicLink == false, flags.isDirectory == true
            else { throw HTTPError(.notFound) }
        }
        base.appendPathComponent(String(parts.last!))
        let files = Self.extensions.map { base.appendingPathExtension($0) }.filter { url in
            guard let flags = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey]) else {
                return false
            }
            return flags.isSymbolicLink == false && flags.isRegularFile == true
                && fm.isExecutableFile(atPath: url.path)
        }
        guard let file = files.first else { throw HTTPError(.notFound) }
        guard files.count == 1 else { throw HTTPError(.conflict, message: "Ambiguous script name") }
        let sidecar = base.appendingPathExtension("json")
        var options = ScriptOptions()
        var info = stat()
        if lstat(sidecar.path, &info) == 0 {
            guard info.st_mode & S_IFMT == S_IFREG, info.st_size <= 65536,
                let data = try? Data(contentsOf: sidecar),
                let config = try? JSONDecoder().decode(ScriptOptions.self, from: data),
                (1...600).contains(config.timeout ?? 30), (1...16).contains(config.concurrency ?? 2)
            else { throw HTTPError(.internalServerError, message: "Invalid script configuration") }
            try config.form?.validate(parameters: config.allowedParameters)
            options = config
        } else if errno != ENOENT {
            throw HTTPError(.internalServerError)
        }
        guard options.enabled != false else { throw HTTPError(.notFound) }
        return Script(file: file, options: options, path: path)
    }
}

actor ScriptRunner {
    private var running = [String: Int]()

    func run(_ script: Script, input: Data, query: String?) async throws -> Response {
        // Use the canonical file identity for the concurrency limit, including on case-insensitive APFS.
        let key = script.file.path.lowercased()
        guard running.values.reduce(0, +) < 16, running[key, default: 0] < (script.options.concurrency ?? 2)
        else { throw HTTPError(.tooManyRequests) }
        guard let text = String(data: input, encoding: .utf8), !input.contains(0) else {
            throw HTTPError(.badRequest)
        }
        let environment = try script.environment(query)
        running[key, default: 0] += 1
        defer {
            running[key]! -= 1
            if running[key] == 0 { running[key] = nil }
        }
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(with: Result { try Self.execute(script, text, environment) })
            }
        }
    }

    private static func execute(_ script: Script, _ input: String, _ env: [String: String]) throws -> Response
    {
        let child = Process()
        child.executableURL = script.file
        child.arguments = [input]
        child.environment = env
        child.currentDirectoryURL = script.file.deletingLastPathComponent()
        child.standardInput = FileHandle.nullDevice
        let output = Pipe()
        child.standardOutput = output
        let reader = output.fileHandleForReading
        defer { try? reader.close() }
        let fd = reader.fileDescriptor
        guard fcntl(fd, F_SETFL, O_NONBLOCK) != -1 else { throw HTTPError(.internalServerError) }
        try child.run()
        let pid = child.processIdentifier
        let ownGroup = getpgid(pid) == pid
        let deadline = ContinuousClock.now + .seconds(script.options.timeout ?? 30)
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        var eof = false
        while !eof || child.isRunning {
            if ContinuousClock.now >= deadline || data.count > 1_048_576 {
                if ownGroup { kill(-pid, SIGKILL) } else if child.isRunning { kill(pid, SIGKILL) }
                throw HTTPError(data.count > 1_048_576 ? .badGateway : .gatewayTimeout)
            }
            if eof {
                usleep(10_000)
                continue
            }
            var event = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            if poll(&event, 1, 100) <= 0 { continue }
            let count = read(fd, &buffer, buffer.count)
            if count > 0 {
                data.append(contentsOf: buffer.prefix(count))
            } else if count == 0 {
                eof = true
            } else if errno != EAGAIN && errno != EINTR {
                throw HTTPError(.badGateway)
            }
        }
        return result(stdout: data, exitCode: child.terminationStatus)
    }

    static func result(stdout data: Data, exitCode: Int32) -> Response {
        let status: HTTPResponse.Status =
            switch exitCode {
            case 0: .ok
            case 100: .badRequest
            case 105: .methodNotAllowed
            default: .internalServerError
            }
        return Response(
            status: status, headers: [.contentType: "text/plain; charset=utf-8"],
            body: .init(byteBuffer: ByteBuffer(bytes: data)))
    }
}
