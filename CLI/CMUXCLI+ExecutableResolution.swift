import CMUXAgentLaunch
import Darwin
import Foundation

extension CMUXCLI {
    func missingProviderExecutableMessage(displayName: String, executableName: String) -> String {
        let format = String(
            localized: "agentSession.error.missingProviderExecutable",
            defaultValue: "%@ was not found. Install it and make sure \"%@\" can be run from your terminal."
        )
        return String(format: format, displayName, executableName)
    }

    func isBundledProviderExecutable(at path: String) -> Bool {
        let candidate = URL(fileURLWithPath: path, isDirectory: false)
            .standardizedFileURL
            .path
        if isCmuxAppBundleResourceBinChild(candidate) {
            return true
        }
        guard let bundledBinDirectory = bundledProviderBinDirectory() else { return false }
        return candidate.hasPrefix(bundledBinDirectory + "/")
    }

    func isCmuxClaudeWrapper(at path: String) -> Bool {
        guard let data = FileManager.default.contents(atPath: path) else { return false }
        let prefixData = data.prefix(512)
        guard let prefix = String(data: prefixData, encoding: .utf8) else { return false }
        return prefix.contains("cmux claude wrapper - injects hooks and session tracking")
    }

    func isCmuxAgentCommandShim(at path: String) -> Bool {
        let candidate = URL(fileURLWithPath: path, isDirectory: false)
            .standardizedFileURL
            .path
        let environment = ProcessInfo.processInfo.environment
        for (key, rawPath) in environment where key.hasSuffix("_WRAPPER_SHIM") {
            let shimPath = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !shimPath.isEmpty else { continue }
            let standardizedShim = URL(fileURLWithPath: shimPath, isDirectory: false)
                .standardizedFileURL
                .path
            if candidate == standardizedShim {
                return true
            }
        }

        var shimRoots = environment.compactMap { key, rawPath -> String? in
            guard key == "CMUX_AGENT_COMMAND_SHIM_ROOT" || key.hasSuffix("_WRAPPER_SHIM_ROOT") else {
                return nil
            }
            return rawPath
        }
        if let home = environment["HOME"], home.hasPrefix("/") {
            shimRoots.append(
                URL(fileURLWithPath: home, isDirectory: true)
                    .appendingPathComponent(".cmuxterm/cmux-cli-shims", isDirectory: true)
                    .standardizedFileURL.path
            )
        }
        shimRoots.append(contentsOf: [
            URL(fileURLWithPath: environment["TMPDIR"] ?? NSTemporaryDirectory(), isDirectory: true)
                .appendingPathComponent("cmux-cli-shims", isDirectory: true)
                .standardizedFileURL
                .path,
            "/tmp/cmux-cli-shims",
        ])
        for shimRoot in shimRoots {
            let shimRoot = shimRoot.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !shimRoot.isEmpty else { continue }
            let standardizedRoot = URL(fileURLWithPath: shimRoot, isDirectory: true)
                .standardizedFileURL
                .path
            if candidate.hasPrefix(standardizedRoot + "/") {
                return true
            }
        }
        return false
    }

    func resolveExecutableInSearchPath(
        _ name: String,
        searchPath: String?,
        skip: ((String) -> Bool)? = nil
    ) -> String? {
        let entries = providerExecutableSearchDirectories(searchPath: searchPath)
        for entry in entries where !entry.isEmpty {
            let candidate = URL(fileURLWithPath: entry, isDirectory: true)
                .appendingPathComponent(name, isDirectory: false)
                .path
            // `isExecutableFile(atPath:)` is true for directories, so a directory named
            // like the provider binary would otherwise shadow the real executable and
            // fail at execv (#8743). Reject directories the way the configured-candidate
            // path in `resolveClaudeExecutable` already does.
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: candidate, isDirectory: &isDirectory),
                  !isDirectory.boolValue,
                  FileManager.default.isExecutableFile(atPath: candidate) else { continue }
            guard !isBundledProviderExecutable(at: candidate) else { continue }
            guard !isCmuxAgentCommandShim(at: candidate) else { continue }
            if let skip, skip(candidate) { continue }
            return candidate
        }
        return nil
    }

    func resolveClaudeExecutable(configuredCandidates: [String?], searchPath: String?) -> String? {
        configuredClaudeExecutable(configuredCandidates) ?? resolveClaudeExecutable(searchPath: searchPath)
    }

    /// The first configured custom Claude path that is a real executable and
    /// not one of cmux's own wrappers, shims or bundled binaries.
    func configuredClaudeExecutable(_ configuredCandidates: [String?]) -> String? {
        for raw in configuredCandidates {
            guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !trimmed.isEmpty else { continue }
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: trimmed, isDirectory: &isDirectory),
                  !isDirectory.boolValue,
                  FileManager.default.isExecutableFile(atPath: trimmed),
                  !isBundledProviderExecutable(at: trimmed),
                  !isCmuxAgentCommandShim(at: trimmed),
                  !isCmuxClaudeWrapper(at: trimmed) else { continue }
            return URL(fileURLWithPath: trimmed, isDirectory: false).standardizedFileURL.path
        }
        return nil
    }

    func resolveClaudeExecutable(searchPath: String?) -> String? {
        resolveExecutableInSearchPath(
            "claude",
            searchPath: searchPath,
            skip: { self.isCmuxClaudeWrapper(at: $0) }
        )
    }

    func resolveCodexExecutable(searchPath: String?) -> String? {
        resolveExecutableInSearchPath("codex", searchPath: searchPath)
    }

    func providerExecutableSearchPath(searchPath: String?, includingExecutableAt executablePath: String? = nil) -> String {
        var directories = providerExecutableSearchDirectories(searchPath: searchPath)
        if let executablePath {
            let executableDirectory = URL(fileURLWithPath: executablePath, isDirectory: false)
                .standardizedFileURL
                .deletingLastPathComponent()
                .path
            directories.removeAll { $0 == executableDirectory }
            directories.insert(executableDirectory, at: 0)
        }
        return directories.joined(separator: ":")
    }

    private func providerExecutableSearchDirectories(searchPath: String?) -> [String] {
        var directories = searchPath?.split(separator: ":").map(String.init) ?? []
        let environment = ProcessInfo.processInfo.environment
        if let home = environment["HOME"], !home.isEmpty {
            directories.append(contentsOf: [
                "\(home)/.local/bin",
                "\(home)/.bun/bin",
                "\(home)/.nvm/current/bin",
                "\(home)/.volta/bin",
                "\(home)/.fnm/current/bin",
                "\(home)/.local/share/mise/shims",
                "\(home)/.asdf/shims",
                "\(home)/bin"
            ])
            directories.append(contentsOf: providerNodeVersionBinDirectories(root: "\(home)/.nvm/versions/node", suffix: "bin"))
            directories.append(contentsOf: providerNodeVersionBinDirectories(root: "\(home)/Library/Application Support/fnm/node-versions", suffix: "installation/bin"))
            directories.append(contentsOf: providerNodeVersionBinDirectories(root: "\(home)/.local/share/fnm/node-versions", suffix: "installation/bin"))
        }
        directories.append(contentsOf: [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin"
        ])

        return AgentExecutableSearchPathResolver()
            .normalizedDirectories(from: directories)
            .filter { !isCmuxAppBundleResourceBinDirectory($0) }
    }

    private func providerNodeVersionBinDirectories(root: String, suffix: String) -> [String] {
        let rootURL = URL(fileURLWithPath: root, isDirectory: true)
        guard let versionURLs = try? FileManager.default.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return versionURLs
            .filter { url in
                (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            }
            .sorted(by: providerNodeVersionURLSortPrecedes)
            .map { versionURL in
                suffix.split(separator: "/").reduce(versionURL) { partial, component in
                    partial.appendingPathComponent(String(component), isDirectory: true)
                }.path
            }
    }

    private func providerNodeVersionURLSortPrecedes(_ lhs: URL, _ rhs: URL) -> Bool {
        let comparison = lhs.lastPathComponent.compare(
            rhs.lastPathComponent,
            options: [.caseInsensitive, .numeric]
        )
        if comparison != .orderedSame {
            return comparison == .orderedDescending
        }
        return lhs.path > rhs.path
    }

    private func bundledProviderBinDirectory() -> String? {
        guard let executableURL = resolvedExecutableURL()?.standardizedFileURL else {
            return nil
        }
        let directory = executableURL.deletingLastPathComponent().standardizedFileURL.path
        guard directory.hasSuffix("/Contents/Resources/bin") || directory.hasSuffix("/Resources/bin") else {
            return nil
        }
        return directory
    }

    private func isCmuxAppBundleResourceBinDirectory(_ path: String) -> Bool {
        cmuxAppBundleResourceBinComponentIndex(path).map { index in
            URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL.pathComponents.count == index + 4
        } ?? false
    }

    private func isCmuxAppBundleResourceBinChild(_ path: String) -> Bool {
        cmuxAppBundleResourceBinComponentIndex(path).map { index in
            URL(fileURLWithPath: path, isDirectory: false).standardizedFileURL.pathComponents.count > index + 4
        } ?? false
    }

    private func cmuxAppBundleResourceBinComponentIndex(_ path: String) -> Int? {
        let components = URL(fileURLWithPath: path).standardizedFileURL.pathComponents
        guard components.count >= 4 else { return nil }
        for index in components.indices {
            guard components[index].hasSuffix(".app"),
                  components[index].lowercased().contains("cmux"),
                  components.indices.contains(index + 3),
                  components[index + 1] == "Contents",
                  components[index + 2] == "Resources",
                  components[index + 3] == "bin" else {
                continue
            }
            return index
        }
        return nil
    }
}
