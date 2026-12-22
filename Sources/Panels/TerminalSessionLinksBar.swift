import AppKit
import CmuxTerminal
import SwiftUI

enum TerminalSessionLinkExtractor {
    private static let pattern = try! NSRegularExpression(
        pattern: #"https?://[A-Za-z0-9\-._~:/?#\[\]@!$&'()*+,;=%]+"#
    )
    private static let trailingPunctuation = CharacterSet(charactersIn: ".,;:!?'\"")

    static func links(in text: String) -> [URL] {
        let range = NSRange(text.startIndex..., in: text)
        return pattern.matches(in: text, range: range).compactMap { match in
            guard let matchRange = Range(match.range, in: text) else { return nil }
            return URL(string: trimmed(String(text[matchRange])))
        }.filter { $0.host?.contains(where: { $0.isLetter || $0.isNumber }) == true && !isGeneric($0) }
    }

    private static let blockedHosts: Set<String> = [
        "example.com", "example.org", "w3.org", "schemas.xmlsoap.org", "schemas.microsoft.com",
        "json-schema.org", "purl.org", "xmlns.com", "apache.org",
    ]
    private static let blockedBareHosts: Set<String> = [
        "github.com", "gitlab.com", "bitbucket.org", "google.com", "youtube.com", "x.com", "twitter.com",
        "anthropic.com", "claude.ai", "claude.com", "openai.com", "npmjs.com", "pypi.org",
        "stackoverflow.com", "developer.apple.com", "apple.com", "brew.sh",
    ]
    private static let minPathComponentsByHost: [String: Int] = [
        "github.com": 2, "gitlab.com": 2, "bitbucket.org": 2,
    ]

    static func normalizedHost(_ url: URL) -> String {
        let host = (url.host ?? "").lowercased()
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    static func isGeneric(_ url: URL) -> Bool {
        let host = normalizedHost(url)
        if blockedHosts.contains(host) || blockedHosts.contains(where: { host.hasSuffix(".\($0)") }) {
            return true
        }
        let components = url.path.split(separator: "/")
        if components.isEmpty, url.query == nil, blockedBareHosts.contains(host) { return true }
        if let minimum = minPathComponentsByHost[host], components.count < minimum { return true }
        return false
    }

    static func githubReference(_ url: URL) -> String? {
        guard normalizedHost(url) == "github.com" else { return nil }
        let components = url.path.split(separator: "/")
        guard components.count >= 4, ["pull", "issues"].contains(components[2]), Int(components[3]) != nil else {
            return nil
        }
        return "\(components[1])#\(components[3])"
    }

    static func isGitHub(_ url: URL) -> Bool {
        let host = normalizedHost(url)
        return host == "github.com" || host.hasSuffix(".github.com")
    }

    static func isJira(_ url: URL) -> Bool {
        let host = normalizedHost(url)
        if host.contains("jira") { return true }
        return host.hasSuffix(".atlassian.net") && !url.path.hasPrefix("/wiki")
    }

    private static let jiraKeyPattern = try! NSRegularExpression(pattern: #"^[A-Z][A-Z0-9_]+-[0-9]+$"#)

    static func jiraKey(_ url: URL) -> String? {
        guard isJira(url) else { return nil }
        let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let candidates = queryItems.filter { $0.name == "selectedIssue" }.compactMap(\.value)
            + url.path.split(separator: "/").reversed().map(String.init)
        return candidates.first { candidate in
            jiraKeyPattern.firstMatch(in: candidate, range: NSRange(candidate.startIndex..., in: candidate)) != nil
        }
    }

    static func dedupeKey(_ url: URL) -> String {
        if let reference = githubReference(url) {
            return "github.com/" + url.path.split(separator: "/")[0] + "/" + reference
        }
        if let key = jiraKey(url) {
            return normalizedHost(url) + "/browse/" + key
        }
        let port = url.port.map { ":\($0)" } ?? ""
        var path = url.path
        while path.hasSuffix("/") { path.removeLast() }
        return normalizedHost(url) + port + path
    }

    private static func trimmed(_ candidate: String) -> String {
        var value = candidate
        while let last = value.unicodeScalars.last {
            if trailingPunctuation.contains(last) {
                value.removeLast()
            } else if last == ")", value.filter({ $0 == "(" }).count < value.filter({ $0 == ")" }).count {
                value.removeLast()
            } else if last == "]", value.filter({ $0 == "[" }).count < value.filter({ $0 == "]" }).count {
                value.removeLast()
            } else {
                break
            }
        }
        return value
    }
}

@MainActor
final class TerminalSessionLinkStore: ObservableObject {
    static let shared = TerminalSessionLinkStore()
    static let storedLinkLimit = 40

    @Published private(set) var linksByPanelId: [UUID: [URL]] = [:]

    func links(for panelId: UUID) -> [URL] {
        linksByPanelId[panelId] ?? []
    }

    func ingest(_ text: String, panelId: UUID) {
        var seen = Set<String>()
        let found = TerminalSessionLinkExtractor.links(in: text).reversed()
            .filter { seen.insert(TerminalSessionLinkExtractor.dedupeKey($0)).inserted }
            .reversed()
        guard !found.isEmpty else { return }
        var links = linksByPanelId[panelId] ?? []
        for url in found {
            let key = TerminalSessionLinkExtractor.dedupeKey(url)
            links.removeAll { TerminalSessionLinkExtractor.dedupeKey($0) == key }
            links.insert(url, at: 0)
        }
        links = Array(links.prefix(Self.storedLinkLimit))
        if linksByPanelId[panelId] != links { linksByPanelId[panelId] = links }
    }

    func remove(_ url: URL, panelId: UUID) {
        linksByPanelId[panelId]?.removeAll { $0 == url }
    }
}

struct TerminalSessionLinksBar: View {
    let surface: TerminalSurface
    let panelId: UUID
    let isVisibleInUI: Bool
    let appearance: PanelAppearance
    @ObservedObject private var store = TerminalSessionLinkStore.shared

    private static let pollIntervalSeconds = 1.5

    var body: some View {
        let links = store.links(for: panelId)
        VStack(spacing: 0) {
            if !links.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(links, id: \.self) { url in
                            chip(url)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                }
                .frame(height: 24)
                .background(Color(nsColor: appearance.backgroundColor))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(appearance.dividerColor).frame(height: 1)
                }
            }
        }
        .task(id: isVisibleInUI) {
            guard isVisibleInUI else { return }
            if let history = surface.readText(region: .history) {
                store.ingest(history, panelId: panelId)
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.pollIntervalSeconds))
                guard !Task.isCancelled else { return }
                if let viewport = surface.visibleText() {
                    store.ingest(viewport, panelId: panelId)
                }
            }
        }
    }

    private func chip(_ url: URL) -> some View {
        Button {
            NSWorkspace.shared.open(url)
        } label: {
            HStack(spacing: 4) {
                Self.icon(for: url)
                Text(Self.label(for: url))
                    .cmuxFont(size: 11)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .foregroundStyle(Color(nsColor: appearance.foregroundColor).opacity(0.85))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .frame(maxWidth: 260)
            .background(Capsule().fill(Color(nsColor: appearance.foregroundColor).opacity(0.08)))
        }
        .buttonStyle(.plain)
        .help(url.absoluteString)
        .contextMenu {
            Button(String(localized: "terminalLinks.open", defaultValue: "Open Link")) {
                NSWorkspace.shared.open(url)
            }
            Button(String(localized: "terminalLinks.copy", defaultValue: "Copy Link")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(url.absoluteString, forType: .string)
            }
            Divider()
            Button(String(localized: "terminalLinks.remove", defaultValue: "Remove")) {
                store.remove(url, panelId: panelId)
            }
        }
    }

    @ViewBuilder
    private static func icon(for url: URL) -> some View {
        if let assetName = brandAssetName(for: url) {
            Image(assetName)
                .renderingMode(.template)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 10, height: 10)
        } else {
            Image(systemName: "link")
                .font(.system(size: 9, weight: .semibold))
        }
    }

    private static func brandAssetName(for url: URL) -> String? {
        if TerminalSessionLinkExtractor.isGitHub(url) { return "LinkIcons/GitHub" }
        if TerminalSessionLinkExtractor.isJira(url) { return "LinkIcons/Jira" }
        return nil
    }

    private static func label(for url: URL) -> String {
        if let reference = TerminalSessionLinkExtractor.githubReference(url) { return reference }
        if let key = TerminalSessionLinkExtractor.jiraKey(url) { return key }
        let host = TerminalSessionLinkExtractor.normalizedHost(url)
        let path = url.path == "/" ? "" : url.path
        if host == "github.com", !path.isEmpty { return String(path.dropFirst()) }
        let port = url.port.map { ":\($0)" } ?? ""
        return host + port + path
    }
}
