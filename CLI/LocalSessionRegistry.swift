import Darwin
import Foundation

/// Durable identity and workspace hints for one local persistent session.
struct LocalSessionRecord: Codable, Equatable, Sendable {
    var id: UUID
    var name: String
    var socketPath: String
    var cwd: String
    var workspaceID: String?
    var workspaceTitle: String?
    var surfaceID: String?
    var createdAt: TimeInterval
    var updatedAt: TimeInterval

    init(
        id: UUID = UUID(),
        name: String,
        socketPath: String,
        cwd: String,
        workspaceID: String? = nil,
        workspaceTitle: String? = nil,
        surfaceID: String? = nil,
        createdAt: TimeInterval = Date.now.timeIntervalSince1970,
        updatedAt: TimeInterval = Date.now.timeIntervalSince1970
    ) {
        self.id = id
        self.name = name
        self.socketPath = socketPath
        self.cwd = cwd
        self.workspaceID = workspaceID
        self.workspaceTitle = workspaceTitle
        self.surfaceID = surfaceID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

private struct LocalSessionRegistryFile: Codable {
    var version: Int = 1
    var sessions: [LocalSessionRecord] = []
}

enum LocalSessionRegistryError: Error, CustomStringConvertible {
    case insecurePath(String)
    case cannotLock(String)
    case invalidState(String)
    case fileSystem(String)

    var description: String {
        switch self {
        case .insecurePath, .cannotLock, .invalidState, .fileSystem:
            return String(localized: "cli.localSession.error.stateOperationFailed", defaultValue: "local session state could not be accessed safely")
        }
    }
}

/// File-backed source of truth for opt-in local persistent sessions.
///
/// The registry is deliberately separate from cmux's layout snapshot. Its
/// UUID remains stable when runtime workspace/surface IDs are regenerated, and
/// its 0700/0600 boundary is the authentication boundary for headless clients.
struct LocalSessionRegistry {
    let rootURL: URL
    let fileManager: FileManager

    init(rootURL: URL, fileManager: FileManager = .default) {
        self.rootURL = rootURL.standardizedFileURL
        self.fileManager = fileManager
    }

    /// The registry at `~/.cmux/<directoryName>`, or at the path in
    /// `overrideVariable` when set.
    static func live(
        directoryName: String,
        overrideVariable: String,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) -> LocalSessionRegistry {
        let root: URL
        if let override = environment[overrideVariable],
           !override.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            root = URL(
                fileURLWithPath: NSString(string: override).expandingTildeInPath,
                isDirectory: true
            )
        } else {
            root = fileManager.homeDirectoryForCurrentUser
                .appendingPathComponent(".cmux", isDirectory: true)
                .appendingPathComponent(directoryName, isDirectory: true)
        }
        return LocalSessionRegistry(rootURL: root, fileManager: fileManager)
    }

    var sessionsURL: URL {
        rootURL.appendingPathComponent("sessions.json", isDirectory: false)
    }

    var lockURL: URL {
        rootURL.appendingPathComponent("sessions.lock", isDirectory: false)
    }

    func load() throws -> [LocalSessionRecord] {
        try ensureSecureStorage()
        return try withLockedState(write: false) { state in state.sessions }
    }

    func upsert(_ record: LocalSessionRecord) throws {
        try ensureSecureStorage()
        try withLockedState { state in
            guard !state.sessions.contains(where: {
                $0.id != record.id && $0.name == record.name
            }) else {
                throw LocalSessionRegistryError.invalidState(sessionsURL.path)
            }
            state.sessions.removeAll { $0.id == record.id }
            state.sessions.append(record)
            state.sessions.sort { $0.createdAt < $1.createdAt }
        }
    }

    /// Records where a session was last attached, on the record as it is
    /// now. Only attachment fields change, so a delayed attach cannot restore
    /// a name or binding the record has since moved away from. Returns
    /// `false` without writing when the record was removed meanwhile, for
    /// example by a close that ran while the attach waited on the app.
    @discardableResult
    func recordAttachment(
        id: UUID,
        workspaceID: String?,
        workspaceTitle: String?,
        surfaceID: String?
    ) throws -> Bool {
        try ensureSecureStorage()
        return try withLockedState { state in
            guard let index = state.sessions.firstIndex(where: { $0.id == id }) else {
                return false
            }
            state.sessions[index].workspaceID = workspaceID
            state.sessions[index].workspaceTitle = workspaceTitle
            state.sessions[index].surfaceID = surfaceID
            state.sessions[index].updatedAt = Date.now.timeIntervalSince1970
            return true
        }
    }

    @discardableResult
    func remove(id: UUID? = nil, name: String? = nil) throws -> [LocalSessionRecord] {
        try ensureSecureStorage()
        return try withLockedState { state in
            let removed = state.sessions.filter { record in
                (id != nil && record.id == id) || (name != nil && record.name == name)
            }
            state.sessions.removeAll { record in
                (id != nil && record.id == id) || (name != nil && record.name == name)
            }
            return removed
        }
    }

    func ensureSecureStorage() throws {
        do {
            try fileManager.createDirectory(
                at: rootURL,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: NSNumber(value: Int16(0o700))]
            )
            try fileManager.setAttributes(
                [.posixPermissions: NSNumber(value: Int16(0o700))],
                ofItemAtPath: rootURL.path
            )
        } catch {
            let message = String(localized: "cli.localSession.error.createDirectory", defaultValue: "could not create local session state directory")
            throw LocalSessionRegistryError.fileSystem("\(message): \(error)")
        }
        try validateSecurePath(rootURL.path, expectedDirectory: true)
        if fileManager.fileExists(atPath: sessionsURL.path) {
            try validateSecurePath(sessionsURL.path, expectedDirectory: false)
        }
        if fileManager.fileExists(atPath: lockURL.path) {
            try validateSecurePath(lockURL.path, expectedDirectory: false)
        }
    }

    private func validateSecurePath(_ path: String, expectedDirectory: Bool) throws {
        var info = stat()
        guard lstat(path, &info) == 0 else {
            throw LocalSessionRegistryError.insecurePath(path)
        }
        let mode = info.st_mode & 0o777
        let isDirectory = (info.st_mode & S_IFMT) == S_IFDIR
        guard info.st_uid == getuid(), mode & 0o077 == 0, isDirectory == expectedDirectory else {
            throw LocalSessionRegistryError.insecurePath(path)
        }
    }

    private func withLockedState<T>(
        write: Bool = true,
        _ body: (inout LocalSessionRegistryFile) throws -> T
    ) throws -> T {
        let descriptor: Int32
        if write {
            descriptor = open(lockURL.path, O_CREAT | O_RDWR, mode_t(0o600))
        } else {
            descriptor = open(lockURL.path, O_RDONLY)
            if descriptor < 0, errno == ENOENT {
                var state = try readUnlocked()
                return try body(&state)
            }
        }
        guard descriptor >= 0 else {
            throw LocalSessionRegistryError.cannotLock(lockURL.path)
        }
        defer { close(descriptor) }
        guard flock(descriptor, write ? LOCK_EX : LOCK_SH) == 0 else {
            throw LocalSessionRegistryError.cannotLock(lockURL.path)
        }
        defer { _ = flock(descriptor, LOCK_UN) }

        var state = try readUnlocked()
        let result = try body(&state)
        if write { try writeUnlocked(state) }
        return result
    }

    private func readUnlocked() throws -> LocalSessionRegistryFile {
        guard fileManager.fileExists(atPath: sessionsURL.path) else {
            return LocalSessionRegistryFile()
        }
        do {
            let data = try Data(contentsOf: sessionsURL)
            let state = try JSONDecoder().decode(LocalSessionRegistryFile.self, from: data)
            let uniqueIDs = Set(state.sessions.map(\.id))
            let uniqueNames = Set(state.sessions.map(\.name))
            guard state.version == 1,
                  uniqueIDs.count == state.sessions.count,
                  uniqueNames.count == state.sessions.count else {
                throw LocalSessionRegistryError.invalidState(sessionsURL.path)
            }
            return state
        } catch let error as LocalSessionRegistryError {
            throw error
        } catch {
            throw LocalSessionRegistryError.invalidState(sessionsURL.path)
        }
    }

    private func writeUnlocked(_ state: LocalSessionRegistryFile) throws {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(state)
            let temporary = rootURL.appendingPathComponent(
                ".sessions.\(UUID().uuidString).tmp",
                isDirectory: false
            )
            defer { try? fileManager.removeItem(at: temporary) }
            guard fileManager.createFile(
                atPath: temporary.path,
                contents: data,
                attributes: [.posixPermissions: NSNumber(value: Int16(0o600))]
            ) else {
                let message = String.localizedStringWithFormat(
                    String(localized: "cli.localSession.error.writeState", defaultValue: "could not write %@"),
                    sessionsURL.path
                )
                throw LocalSessionRegistryError.fileSystem(message)
            }
            if fileManager.fileExists(atPath: sessionsURL.path) {
                _ = try fileManager.replaceItemAt(sessionsURL, withItemAt: temporary)
            } else {
                try fileManager.moveItem(at: temporary, to: sessionsURL)
            }
            try? fileManager.setAttributes(
                [.posixPermissions: NSNumber(value: Int16(0o600))],
                ofItemAtPath: sessionsURL.path
            )
        } catch let error as LocalSessionRegistryError {
            throw error
        } catch {
            let message = String.localizedStringWithFormat(
                String(localized: "cli.localSession.error.persistState", defaultValue: "could not persist %@"),
                sessionsURL.path
            )
            throw LocalSessionRegistryError.fileSystem("\(message): \(error)")
        }
    }
}
