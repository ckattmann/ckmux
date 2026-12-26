import CmuxCore
import CmuxFoundation
import AppKit
import Combine
import Foundation
import QuartzCore
import SwiftUI

// MARK: - Explorer Visual Style

enum FileExplorerStyle: Int, CaseIterable {
    case liquidGlass = 0
    case highDensity = 1
    case terminalStealth = 2
    case proStudio = 3
    case finder = 4

    var label: String {
        switch self {
        case .liquidGlass: return "Liquid Glass"
        case .highDensity: return "High-Density IDE"
        case .terminalStealth: return "Terminal Stealth"
        case .proStudio: return "Pro Studio"
        case .finder: return "Finder"
        }
    }

    var rowHeight: CGFloat {
        let baseHeight: CGFloat
        switch self {
        case .liquidGlass: baseHeight = 28
        case .highDensity: baseHeight = 20
        case .terminalStealth: baseHeight = 24
        case .proStudio: baseHeight = 32
        case .finder: baseHeight = 26
        }
        return GlobalFontMagnification.scaledSize(baseHeight)
    }

    var indentation: CGFloat {
        switch self {
        case .liquidGlass: return 16
        case .highDensity: return 12
        case .terminalStealth: return 14
        case .proStudio: return 20
        case .finder: return 18
        }
    }

    var iconSize: CGFloat {
        switch self {
        case .liquidGlass: return 16
        case .highDensity: return 14
        case .terminalStealth: return 12
        case .proStudio: return 18
        case .finder: return 18
        }
    }

    var selectionInset: CGFloat {
        switch self {
        case .liquidGlass: return 8
        case .highDensity: return 0
        case .terminalStealth: return 0
        case .proStudio: return 4
        case .finder: return 4
        }
    }

    var selectionRadius: CGFloat {
        switch self {
        case .liquidGlass: return 6
        case .highDensity: return 0
        case .terminalStealth: return 0
        case .proStudio: return 8
        case .finder: return 5
        }
    }

    static var current: FileExplorerStyle {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "fileExplorer.style") == nil {
            return .highDensity
        }
        return FileExplorerStyle(rawValue: defaults.integer(forKey: "fileExplorer.style")) ?? .highDensity
    }
}

// MARK: - Models

struct FileExplorerEntry: Sendable {
    let name: String
    let path: String
    let isDirectory: Bool
}

final class FileExplorerNode: Identifiable {
    let id: String
    let name: String
    let path: String
    let isDirectory: Bool
    var children: [FileExplorerNode]?
    var isLoading: Bool = false
    var error: String?
    var resourceContextID: UUID?

    init(name: String, path: String, isDirectory: Bool) {
        self.id = path
        self.name = name
        self.path = path
        self.isDirectory = isDirectory
    }

    var isExpandable: Bool { isDirectory }

    var sortedChildren: [FileExplorerNode]? {
        children?.sorted { a, b in
            if a.isDirectory != b.isDirectory { return a.isDirectory }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }
}

// MARK: - Root Resolver

enum FileExplorerRootResolver {
    static func displayPath(for fullPath: String, homePath: String?) -> String {
        guard let home = homePath, !home.isEmpty else { return fullPath }
        let normalizedHome = home.hasSuffix("/") ? String(home.dropLast()) : home
        let normalizedPath = fullPath.hasSuffix("/") ? String(fullPath.dropLast()) : fullPath
        if normalizedPath == normalizedHome {
            return "~"
        }
        let homePrefix = normalizedHome + "/"
        if normalizedPath.hasPrefix(homePrefix) {
            return "~/" + normalizedPath.dropFirst(homePrefix.count)
        }
        return fullPath
    }
}

// MARK: - Provider Protocol

protocol FileExplorerProvider: AnyObject {
    func listDirectory(path: String, showHidden: Bool) async throws -> [FileExplorerEntry]
    func createFile(path: String) async throws
    func createDirectory(path: String) async throws
    func rename(path: String, to destinationPath: String) async throws
    func delete(path: String) async throws
    func copy(path: String, to destinationPath: String) async throws
    func moveToTrash(path: String) async throws
    var homePath: String { get }
    var isAvailable: Bool { get }
    /// Whether removal can go to a recoverable Trash instead of deleting permanently.
    var supportsTrash: Bool { get }
}

extension FileExplorerProvider {
    #if compiler(>=6.2)
    @concurrent
    #else
    @Sendable
    #endif
    func createFile(path: String) async throws {
        throw FileExplorerError.mutationFailed
    }

    #if compiler(>=6.2)
    @concurrent
    #else
    @Sendable
    #endif
    func createDirectory(path: String) async throws {
        throw FileExplorerError.mutationFailed
    }

    #if compiler(>=6.2)
    @concurrent
    #else
    @Sendable
    #endif
    func rename(path: String, to destinationPath: String) async throws {
        throw FileExplorerError.mutationFailed
    }

    #if compiler(>=6.2)
    @concurrent
    #else
    @Sendable
    #endif
    func delete(path: String) async throws {
        throw FileExplorerError.mutationFailed
    }

    #if compiler(>=6.2)
    @concurrent
    #else
    @Sendable
    #endif
    func copy(path: String, to destinationPath: String) async throws {
        throw FileExplorerError.mutationFailed
    }

    #if compiler(>=6.2)
    @concurrent
    #else
    @Sendable
    #endif
    func moveToTrash(path: String) async throws {
        throw FileExplorerError.mutationFailed
    }

    var supportsTrash: Bool { false }
}

struct SSHFileExplorerConnection: Equatable, Sendable {
    let destination: String
    let port: Int?
    let identityFile: String?
    let sshOptions: [String]
}

protocol SSHFileExplorerTransport: AnyObject {
}

enum FileExplorerWorkspaceRoot: Equatable {
    case none
    case local(workspaceId: UUID, path: String)
    case remoteSSH(
        workspaceId: UUID,
        connection: SSHFileExplorerConnection,
        displayTarget: String,
        rootPath: String?,
        isAvailable: Bool,
        unavailableDetail: String?
    )
}

// MARK: - Local Provider

final class LocalFileExplorerProvider: FileExplorerProvider {
    var homePath: String { NSHomeDirectory() }
    var isAvailable: Bool { true }
    var supportsTrash: Bool { true }

    private let trashItem: @Sendable (URL) throws -> Void

    /// - Parameter trashItem: Moves one item to the Trash. Tests inject a
    ///   recorder so they never touch the user's real Trash.
    init(
        trashItem: @escaping @Sendable (URL) throws -> Void = { url in
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        }
    ) {
        self.trashItem = trashItem
    }

    func listDirectory(path: String, showHidden: Bool) async throws -> [FileExplorerEntry] {
        let fm = FileManager.default
        let contents = try fm.contentsOfDirectory(atPath: path)
        return contents.compactMap { name in
            guard showHidden || !name.hasPrefix(".") else { return nil }
            let fullPath = (path as NSString).appendingPathComponent(name)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: fullPath, isDirectory: &isDir) else { return nil }
            return FileExplorerEntry(name: name, path: fullPath, isDirectory: isDir.boolValue)
        }
    }

    #if compiler(>=6.2)
    @concurrent
    #else
    @Sendable
    #endif
    func createFile(path: String) async throws {
        // O_EXCL fails on an existing name instead of truncating that file,
        // which FileManager.createFile would do.
        let descriptor = open(path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o644)
        guard descriptor >= 0 else {
            throw FileExplorerError.mutationError(posixCode: errno)
        }
        close(descriptor)
    }

    #if compiler(>=6.2)
    @concurrent
    #else
    @Sendable
    #endif
    func createDirectory(path: String) async throws {
        do {
            try FileManager.default.createDirectory(
                atPath: path,
                withIntermediateDirectories: false,
                attributes: nil
            )
        } catch {
            throw FileExplorerError.mutationError(from: error)
        }
    }

    #if compiler(>=6.2)
    @concurrent
    #else
    @Sendable
    #endif
    func rename(path: String, to destinationPath: String) async throws {
        do {
            if path != destinationPath,
               path.caseInsensitiveCompare(destinationPath) == .orderedSame {
                let parentPath = (path as NSString).deletingLastPathComponent
                let temporaryPath = (parentPath as NSString)
                    .appendingPathComponent(".cmux-rename-\(UUID().uuidString)")
                try FileManager.default.moveItem(atPath: path, toPath: temporaryPath)
                do {
                    try FileManager.default.moveItem(atPath: temporaryPath, toPath: destinationPath)
                } catch {
                    try? FileManager.default.moveItem(atPath: temporaryPath, toPath: path)
                    throw error
                }
                return
            }
            try FileManager.default.moveItem(atPath: path, toPath: destinationPath)
        } catch {
            throw FileExplorerError.mutationError(from: error)
        }
    }

    #if compiler(>=6.2)
    @concurrent
    #else
    @Sendable
    #endif
    func delete(path: String) async throws {
        do {
            try FileManager.default.removeItem(atPath: path)
        } catch {
            throw FileExplorerError.mutationError(from: error)
        }
    }

    #if compiler(>=6.2)
    @concurrent
    #else
    @Sendable
    #endif
    func copy(path: String, to destinationPath: String) async throws {
        do {
            // copyItem fails when the destination exists, so a duplicate never
            // replaces another entry.
            try FileManager.default.copyItem(atPath: path, toPath: destinationPath)
        } catch {
            throw FileExplorerError.mutationError(from: error)
        }
    }

    #if compiler(>=6.2)
    @concurrent
    #else
    @Sendable
    #endif
    func moveToTrash(path: String) async throws {
        do {
            try trashItem(URL(fileURLWithPath: path))
        } catch {
            throw FileExplorerError.mutationError(from: error)
        }
    }
}

final class ProcessSSHFileExplorerTransport: SSHFileExplorerTransport {
    static let shared = ProcessSSHFileExplorerTransport()

    // Keeps the child process reachable from the cancellation handler while
    // the blocking wait runs off Swift's cooperative executor.

    // Probes reuse the workspace's master through its ControlPath and must
    // never become one, like cmux's other background ssh runs.
}

enum FileExplorerError: LocalizedError, Equatable {
    case providerUnavailable
    case sshCommandFailed(String)
    case remoteCommandFailed(String)
    case mutationFailed
    case invalidMutationName
    /// A create, rename or duplicate target name is already taken.
    case mutationTargetExists
    /// The containing folder is not writable.
    case mutationPermissionDenied
    case previewCapacity
    case remoteFileTooLarge

    var errorDescription: String? {
        switch self {
        case .providerUnavailable:
            return String(localized: "fileExplorer.error.unavailable", defaultValue: "File explorer is not available")
        case .sshCommandFailed:
            return String(localized: "fileExplorer.error.sshFailed", defaultValue: "SSH command failed")
        case .previewCapacity:
            return String(localized: "fileExplorer.preview.capacity", defaultValue: "Close a Cloud file preview and try again.")
        case .remoteFileTooLarge:
            return String(localized: "fileExplorer.error.cloudPreviewTooLarge", defaultValue: "Cloud file previews are limited to 1 MB.")
        case .remoteCommandFailed:
            return String(localized: "fileExplorer.error.remoteFailed", defaultValue: "Remote command failed")
        case .mutationFailed:
            return String(localized: "fileExplorer.error.mutationFailed", defaultValue: "Unable to update this file or folder.")
        case .invalidMutationName:
            return String(localized: "fileExplorer.error.invalidName", defaultValue: "Enter a single file or folder name.")
        case .mutationTargetExists:
            return String(localized: "fileExplorer.error.alreadyExists", defaultValue: "An item with that name already exists.")
        case .mutationPermissionDenied:
            return String(localized: "fileExplorer.error.permissionDenied", defaultValue: "You don't have permission to change this folder.")
        }
    }
}

enum FileExplorerEntryKind: Equatable, Sendable {
    case file
    case directory
}

// MARK: - Selection Restoration

enum FileExplorerSelectionRestoration {
    static func scrollRow(anchorRow: Int?, exactRows: IndexSet) -> Int? {
        if let anchorRow, exactRows.contains(anchorRow) {
            return anchorRow
        }
        return exactRows.first
    }
}

// MARK: - Store

/// Main-actor store for file-explorer presentation and loading state.
@MainActor
final class FileExplorerStore: ObservableObject {
    @Published var rootPath: String = ""
    @Published var rootNodes: [FileExplorerNode] = []
    @Published private(set) var isRootLoading: Bool = false
    @Published private(set) var contentRevision = 0
    @Published private(set) var rootStatusMessage: String?
    private(set) var workspaceRootIdentity: UUID?

    var provider: FileExplorerProvider?

    /// Whether hidden files are shown. Set from FileExplorerState externally.
    var showHiddenFiles: Bool = false

    /// Watches the root directory for filesystem changes (local only).
    private var directoryWatcher: FileWatcher?
    private var directoryWatchTask: Task<Void, Never>?
    private var directoryWatchPath: String?

    /// Paths that are logically expanded (persisted across provider changes)
    private(set) var expandedPaths: Set<String> = []

    /// Stable navigation selection. The outline view mirrors this path after reloads.
    private(set) var selectedPath: String?

    /// Stable multi-selection. `selectedPath` remains the keyboard/navigation anchor.
    private(set) var selectedPaths: Set<String> = []

    /// Folder path whose first child should be selected once its async load completes.
    private var pendingDescendIntoFirstChildPath: String?

    /// Paths currently being loaded
    private(set) var loadingPaths: Set<String> = []

    /// In-flight load tasks keyed by path
    private var loadTasks: [String: Task<Void, Never>] = [:]

    /// Cache of path -> node for quick lookup
    private var nodesByPath: [String: FileExplorerNode] = [:]

    /// Prefetch debounce schedulers keyed by path.
    private var prefetchSchedulers: [String: MainActorDeferredActionScheduler] = [:]

    var workspaceRootObservation: FileExplorerWorkspaceObservation?
    var remoteHomeResolutionTask: Task<Void, Never>?
    private(set) var resourceContextID = UUID()

    private var gitStatusGeneration: UInt64 = 0

    init() {
    }

    var displayRootPath: String {
        return FileExplorerRootResolver.displayPath(for: rootPath, homePath: provider?.homePath)
    }

    // MARK: - Public API

    func applyWorkspaceRoot(
        _ request: FileExplorerWorkspaceRoot,
        sshTransport: SSHFileExplorerTransport = ProcessSSHFileExplorerTransport.shared
    ) {
        switch request {
        case .none:
            workspaceRootObservation?.stop(); workspaceRootObservation = nil
            if provider != nil { setProvider(nil, reloadIfAvailable: false) }
            setRootPath("")
        case .local(let workspaceId, let path):
            setWorkspaceRootIdentity(workspaceId)
            if !(provider is LocalFileExplorerProvider) {
                setRootPath("")
                setProvider(LocalFileExplorerProvider(), reloadIfAvailable: false)
            }
            setRootPath(path)
        case .remoteSSH:
            workspaceRootObservation?.stop(); workspaceRootObservation = nil
            if provider != nil { setProvider(nil, reloadIfAvailable: false) }
            setRootPath("")
        }
    }
    func setWorkspaceRootIdentity(_ identity: UUID?) {
        guard workspaceRootIdentity != identity else { return }
        workspaceRootIdentity = identity
        resetResourceContext()
        rootPath = ""
        updateDirectoryWatcher()
    }

    func setRootStatusMessage(_ message: String?) {
        guard rootStatusMessage != message else { return }
        rootStatusMessage = message
    }

    private func resetResourceContext(preservingNavigation: Bool = false) {
        resourceContextID = UUID()
        cancelAllLoads()
        if !preservingNavigation {
            selectedPath = nil; selectedPaths = []; expandedPaths = []
        }
        contentRevision &+= 1
    }

    func setRootPath(_ path: String) {
        guard path != rootPath else {
            #if DEBUG
            NSLog("[FileExplorer] setRootPath skipped (same path): \(path)")
            #endif
            return
        }
        #if DEBUG
        NSLog("[FileExplorer] setRootPath: \(rootPath) -> \(path)")
        #endif
        resourceContextID = UUID()
        rootPath = path
        reload()
        refreshGitStatus()
        updateDirectoryWatcher()
    }

    func refreshGitStatus() {
        gitStatusGeneration &+= 1
        let generation = gitStatusGeneration, path = rootPath
        guard !path.isEmpty, provider?.isAvailable == true,
              provider is LocalFileExplorerProvider else {
            return
        }
    }

    func createEntry(
        kind: FileExplorerEntryKind,
        in directoryPath: String,
        named name: String
    ) async throws -> String {
        let path = try Self.childPath(directoryPath: directoryPath, name: name)
        guard let provider, provider.isAvailable else {
            throw FileExplorerError.providerUnavailable
        }
        let context = resourceContextID
        switch kind {
        case .file:
            try await provider.createFile(path: path)
        case .directory:
            try await provider.createDirectory(path: path)
        }
        guard self.provider === provider, resourceContextID == context else {
            throw FileExplorerError.providerUnavailable
        }
        selectedPath = path
        selectedPaths = [path]
        reload()
        refreshGitStatus()
        return path
    }

    func renameEntry(path: String, toName name: String) async throws -> String {
        let parentPath = (path as NSString).deletingLastPathComponent
        let destinationPath = try Self.childPath(directoryPath: parentPath, name: name)
        guard let provider, provider.isAvailable else {
            throw FileExplorerError.providerUnavailable
        }
        if path == destinationPath {
            return path
        }
        let context = resourceContextID
        try await provider.rename(path: path, to: destinationPath)
        guard self.provider === provider, resourceContextID == context else {
            throw FileExplorerError.providerUnavailable
        }
        if selectedPaths.contains(path) {
            selectedPaths.remove(path)
            selectedPaths.insert(destinationPath)
        }
        if selectedPath == path {
            selectedPath = destinationPath
        }
        expandedPaths = Set(expandedPaths.map { Self.replacingPathPrefix($0, old: path, new: destinationPath) })
        selectedPaths = Set(selectedPaths.map { Self.replacingPathPrefix($0, old: path, new: destinationPath) })
        reload()
        refreshGitStatus()
        return destinationPath
    }

    /// Whether ``removeEntries(paths:)`` moves items to the Trash (recoverable)
    /// instead of deleting them permanently.
    var removesToTrash: Bool { provider?.supportsTrash == true }

    /// Copies an entry next to itself as "name copy", "name copy 2", … and
    /// selects the copy.
    func duplicateEntry(path: String) async throws -> String {
        guard let provider, provider.isAvailable else {
            throw FileExplorerError.providerUnavailable
        }
        let parentPath = (path as NSString).deletingLastPathComponent
        let context = resourceContextID
        let siblings = try await provider.listDirectory(path: parentPath, showHidden: true)
        guard self.provider === provider, resourceContextID == context else {
            throw FileExplorerError.providerUnavailable
        }
        let name = (path as NSString).lastPathComponent
        let isDirectory = siblings.first { $0.name == name }?.isDirectory ?? false
        let copyName = Self.duplicateName(
            for: name,
            isDirectory: isDirectory,
            existingNames: Set(siblings.map(\.name))
        )
        let destinationPath = (parentPath as NSString).appendingPathComponent(copyName)
        try await provider.copy(path: path, to: destinationPath)
        guard self.provider === provider, resourceContextID == context else {
            throw FileExplorerError.providerUnavailable
        }
        selectedPath = destinationPath
        selectedPaths = [destinationPath]
        reload()
        refreshGitStatus()
        return destinationPath
    }

    /// Removes entries, moving them to the Trash when the provider supports it
    /// (local roots) and deleting them permanently otherwise (SSH and Cloud).
    func removeEntries(paths: [String]) async throws {
        guard !paths.isEmpty else {
            throw FileExplorerError.mutationFailed
        }
        guard let provider, provider.isAvailable else {
            throw FileExplorerError.providerUnavailable
        }
        let uniquePaths = Set(paths)
        // Removing an ancestor already removes its descendants.
        let topLevelPaths = uniquePaths.filter { path in
            !Self.pathHasAncestor(path, in: uniquePaths)
        }
        let useTrash = provider.supportsTrash
        let context = resourceContextID
        var removedPaths: Set<String> = []
        do {
            for path in topLevelPaths.sorted() {
                if useTrash {
                    try await provider.moveToTrash(path: path)
                } else {
                    try await provider.delete(path: path)
                }
                removedPaths.insert(path)
            }
        } catch {
            // Earlier items may already be gone; drop their state before
            // surfacing the failure.
            if self.provider === provider, resourceContextID == context {
                clearState(forRemovedPaths: removedPaths)
            } else {
                reload()
            }
            throw error
        }
        guard self.provider === provider, resourceContextID == context else {
            throw FileExplorerError.providerUnavailable
        }
        clearState(forRemovedPaths: removedPaths)
        refreshGitStatus()
    }

    /// Drops selection and expansion state under removed paths, then reloads.
    private func clearState(forRemovedPaths removedPaths: Set<String>) {
        selectedPaths = selectedPaths.filter { selected in
            !Self.pathIsContained(selected, inAnyOf: removedPaths)
        }
        if let selectedPath,
           Self.pathIsContained(selectedPath, inAnyOf: removedPaths) {
            self.selectedPath = nil
        }
        expandedPaths = expandedPaths.filter { expanded in
            !Self.pathIsContained(expanded, inAnyOf: removedPaths)
        }
        reload()
    }

    /// Finder-style duplicate name: "notes copy.txt", then "notes copy 2.txt".
    /// Directories and dotfiles keep their whole name as the stem.
    static func duplicateName(for name: String, isDirectory: Bool, existingNames: Set<String>) -> String {
        let pathExtension = isDirectory ? "" : (name as NSString).pathExtension
        let stem = pathExtension.isEmpty ? name : (name as NSString).deletingPathExtension
        let copyFormat = String(localized: "fileExplorer.duplicate.copyName", defaultValue: "%@ copy")
        let copyStem = String.localizedStringWithFormat(copyFormat, stem)
        var index = 1
        while true {
            let candidateStem = index == 1 ? copyStem : "\(copyStem) \(index)"
            let candidate = pathExtension.isEmpty ? candidateStem : "\(candidateStem).\(pathExtension)"
            if !existingNames.contains(candidate) {
                return candidate
            }
            index += 1
        }
    }

    private func updateDirectoryWatcher() {
        if provider is LocalFileExplorerProvider, !rootPath.isEmpty {
            guard directoryWatchPath != rootPath || directoryWatcher == nil else { return }
            stopDirectoryWatcher()
            // Preserve the previous 0.3s coalescing as a leading-edge throttle.
            let watcher = FileWatcher(path: rootPath, throttle: .milliseconds(300))
            directoryWatcher = watcher
            directoryWatchPath = rootPath
            let events = watcher.events
            directoryWatchTask = Task { @MainActor [weak self] in
                for await _ in events {
                    guard let self else { break }
                    self.reload()
                    self.refreshGitStatus()
                }
            }
        } else {
            stopDirectoryWatcher()
        }
    }

    private static func childPath(directoryPath: String, name rawName: String) throws -> String {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty,
              name != ".",
              name != "..",
              !name.contains("/"),
              !name.contains("\0"),
              !name.contains("\n"),
              !name.contains("\r") else {
            throw FileExplorerError.invalidMutationName
        }
        return (directoryPath as NSString).appendingPathComponent(name)
    }

    private static func replacingPathPrefix(_ candidate: String, old: String, new: String) -> String {
        let suffix = String(candidate.dropFirst(old.count))
        return new + suffix
    }

    private static func pathHasAncestor(_ candidate: String, in paths: Set<String>) -> Bool {
        var ancestor = (candidate as NSString).deletingLastPathComponent
        while !ancestor.isEmpty {
            if paths.contains(ancestor) { return true }
            let nextAncestor = (ancestor as NSString).deletingLastPathComponent
            guard nextAncestor != ancestor else { return false }
            ancestor = nextAncestor
        }
        return false
    }

    private static func pathIsContained(_ candidate: String, inAnyOf roots: Set<String>) -> Bool {
        var current = candidate
        while true {
            if roots.contains(current) { return true }
            let parent = (current as NSString).deletingLastPathComponent
            guard parent != current else { return false }
            current = parent
        }
    }

    /// Cancels the directory-watch consumer and drops the watcher; the watcher's
    /// deinit cancels its `DispatchSource`s synchronously.
    private func stopDirectoryWatcher() {
        directoryWatchTask?.cancel()
        directoryWatchTask = nil
        directoryWatcher = nil
        directoryWatchPath = nil
    }

    func setProvider(_ newProvider: FileExplorerProvider?, reloadIfAvailable: Bool = true) {
        #if DEBUG
        NSLog("[FileExplorer] setProvider: \(type(of: newProvider).self) available=\(newProvider?.isAvailable ?? false)")
        #endif
        let providerChanged: Bool
        switch (provider, newProvider) {
        case let (current?, next?): providerChanged = current !== next
        case (nil, nil): providerChanged = false
        default: providerChanged = true
        }
        if providerChanged { resetResourceContext(preservingNavigation: true) }
        provider = newProvider
        // Re-expand previously expanded nodes if provider becomes available
        if reloadIfAvailable, newProvider?.isAvailable == true {
            reload()
        }
    }

    func reload() {
        #if DEBUG
        NSLog("[FileExplorer] reload() path=\(rootPath) provider=\(type(of: provider).self)")
        #endif
        contentRevision &+= 1
        cancelAllLoads()
        rootNodes = []
        nodesByPath = [:]
        guard !rootPath.isEmpty, provider != nil else { return }
        isRootLoading = true
        let path = rootPath
        let task = Task { [weak self] in
            guard let self else { return }
            await self.loadChildren(for: nil, at: path)
        }
        loadTasks[rootPath] = task
    }

    func expand(node: FileExplorerNode) {
        guard node.resourceContextID == nil || node.resourceContextID == resourceContextID, node.isDirectory else { return }
        expandedPaths.insert(node.path)
        if node.children == nil, loadTasks[node.path] == nil, !loadingPaths.contains(node.path) {
            node.isLoading = true
            node.error = nil
            objectWillChange.send()
            let nodePath = node.path
            let task = Task { [weak self] in
                guard let self else { return }
                await self.loadChildren(for: node, at: nodePath)
            }
            loadTasks[node.path] = task
        }
    }

    func collapse(node: FileExplorerNode) {
        expandedPaths.remove(node.path)
        if pendingDescendIntoFirstChildPath == node.path {
            pendingDescendIntoFirstChildPath = nil
        }
        objectWillChange.send()
    }

    func isExpanded(_ node: FileExplorerNode) -> Bool {
        expandedPaths.contains(node.path)
    }

    func select(node: FileExplorerNode?) {
        let path = node?.path
        let paths = path.map { Set([$0]) } ?? []
        guard selectedPath != path || selectedPaths != paths else { return }
        selectedPath = path
        selectedPaths = paths
        if path != pendingDescendIntoFirstChildPath {
            pendingDescendIntoFirstChildPath = nil
        }
    }

    func select(nodes: [FileExplorerNode], anchor: FileExplorerNode?) {
        let paths = Set(nodes.map(\.path))
        let path = anchor?.path ?? nodes.first?.path
        guard selectedPath != path || selectedPaths != paths else { return }
        selectedPath = path
        selectedPaths = paths
        if path != pendingDescendIntoFirstChildPath {
            pendingDescendIntoFirstChildPath = nil
        }
    }

    func requestDescendIntoFirstChild(of node: FileExplorerNode) {
        guard node.resourceContextID == nil || node.resourceContextID == resourceContextID, node.isDirectory else { return }
        selectedPath = node.path
        selectedPaths = [node.path]
        pendingDescendIntoFirstChildPath = node.path
        expand(node: node)
    }

    func prefetchChildren(for node: FileExplorerNode) {
        guard node.resourceContextID == nil || node.resourceContextID == resourceContextID, node.isDirectory, node.children == nil, !loadingPaths.contains(node.path) else { return }
        // Debounce: only prefetch if hover persists for 200ms
        let path = node.path
        let scheduler = prefetchSchedulers[path] ?? MainActorDeferredActionScheduler()
        prefetchSchedulers[path] = scheduler
        scheduler.schedule(after: .milliseconds(200)) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, node.children == nil, !self.loadingPaths.contains(path) else { return }
                // Silent prefetch: don't show loading indicator
                await self.loadChildren(for: node, at: path, silent: true)
            }
        }
    }

    func cancelPrefetch(for node: FileExplorerNode) {
        prefetchSchedulers[node.path]?.cancel()
        prefetchSchedulers.removeValue(forKey: node.path)
    }

    // MARK: - Private

    @MainActor
    private func loadChildren(for parentNode: FileExplorerNode?, at path: String, silent: Bool = false) async {
        guard parentNode?.resourceContextID == nil || parentNode?.resourceContextID == resourceContextID else { return }
        // A load cancelled by cancelAllLoads (e.g. a root reload during an SSH provider swap) must not
        // reach provider.listDirectory: the provider may have been replaced, so a stale in-flight load
        // would list the old path through the new transport. Bail before any listing.
        guard !Task.isCancelled else { return }
        guard let provider else { return }

        if !silent {
            loadingPaths.insert(path)
            parentNode?.error = nil
            objectWillChange.send()
        }

        do {
            let entries = try await provider.listDirectory(path: path, showHidden: showHiddenFiles)
            try Task.checkCancellation()
            let children = entries.map { entry in
                let node = FileExplorerNode(name: entry.name, path: entry.path, isDirectory: entry.isDirectory)
                node.resourceContextID = resourceContextID
                nodesByPath[entry.path] = node
                return node
            }.sorted { a, b in
                if a.isDirectory != b.isDirectory { return a.isDirectory }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }

            if let parentNode {
                parentNode.children = children
                parentNode.isLoading = false
                parentNode.error = nil
                if pendingDescendIntoFirstChildPath == parentNode.path {
                    let path = children.first?.path ?? parentNode.path
                    selectedPath = path
                    selectedPaths = [path]
                    pendingDescendIntoFirstChildPath = nil
                }
            } else {
                rootNodes = children
                isRootLoading = false
                setRootStatusMessage(nil)
                if selectedPath == nil {
                    selectedPath = children.first?.path
                    selectedPaths = selectedPath.map { Set([$0]) } ?? []
                }
            }
            loadingPaths.remove(path)
            loadTasks.removeValue(forKey: path)
            objectWillChange.send()

            // Auto-expand children that were previously expanded
            for child in children where child.isDirectory && expandedPaths.contains(child.path) {
                child.isLoading = true
                objectWillChange.send()
                let childPath = child.path
                let childTask = Task { [weak self] in
                    guard let self else { return }
                    await self.loadChildren(for: child, at: childPath)
                }
                loadTasks[child.path] = childTask
            }
        } catch {
            if !Task.isCancelled {
                if let parentNode {
                    parentNode.isLoading = false
                    parentNode.error = error.localizedDescription
                } else {
                    isRootLoading = false
                    setRootStatusMessage(error.localizedDescription)
                }
                loadingPaths.remove(path)
                loadTasks.removeValue(forKey: path)
                objectWillChange.send()
            }
        }
    }

    private func cancelAllLoads() {
        for (_, task) in loadTasks {
            task.cancel()
        }
        loadTasks.removeAll()
        loadingPaths.removeAll()
        pendingDescendIntoFirstChildPath = nil
        for scheduler in prefetchSchedulers.values {
            scheduler.cancel()
        }
        prefetchSchedulers.removeAll()
        isRootLoading = false
    }

    deinit {
        remoteHomeResolutionTask?.cancel()
        directoryWatchTask?.cancel()
    }
}
