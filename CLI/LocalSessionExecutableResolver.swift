import Foundation

/// Resolves a multiplexer executable without trusting a
/// GUI-launched process's reduced PATH.
struct LocalSessionExecutableResolver {
    let executableName: String

    func resolve(
        environmentPath: String?,
        commonPaths: [String]? = nil,
        isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) },
        isDirectory: (String) -> Bool = { path in
            var directory = ObjCBool(false)
            return FileManager.default.fileExists(atPath: path, isDirectory: &directory)
                && directory.boolValue
        }
    ) -> String? {
        var candidates: [String] = []
        if let environmentPath {
            for rawDirectory in environmentPath.split(separator: ":", omittingEmptySubsequences: false) {
                let directory = String(rawDirectory)
                guard directory.hasPrefix("/"), !directory.contains("\0") else { continue }
                candidates.append((directory as NSString).appendingPathComponent(executableName))
            }
        }
        candidates.append(contentsOf: commonPaths ?? [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/opt/local/bin",
            "/usr/bin",
            "/bin",
        ].map { ($0 as NSString).appendingPathComponent(executableName) })
        var seen = Set<String>()
        return candidates.first { candidate in
            seen.insert(candidate).inserted
                && !isDirectory(candidate)
                && isExecutable(candidate)
        }
    }
}
