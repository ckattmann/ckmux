import Foundation

struct CmuxNavigationURLRequest: Equatable {
    enum Target: Equatable {
        case workspace(UUID)
        case pane(workspaceId: UUID, paneId: UUID)
        case surface(workspaceId: UUID, surfaceId: UUID)
    }

    let originalURL: URL
    let target: Target
    let stableFallbackWorkspaceId: UUID?
    let stableFallbackSurfaceId: UUID?

    static func workspaceLink(workspaceId: UUID, scheme: String = AuthEnvironment.callbackScheme) -> String {
        "\(scheme)://workspace/\(workspaceId.uuidString)"
    }

    static func paneLink(
        workspaceId: UUID,
        paneId: UUID,
        scheme: String = AuthEnvironment.callbackScheme
    ) -> String {
        "\(scheme)://workspace/\(workspaceId.uuidString)/pane/\(paneId.uuidString)"
    }

    static func surfaceLink(
        workspaceId: UUID,
        surfaceId: UUID,
        stableWorkspaceId: UUID? = nil,
        stableSurfaceId: UUID? = nil,
        scheme: String = AuthEnvironment.callbackScheme
    ) -> String {
        var link = "\(scheme)://workspace/\(workspaceId.uuidString)/surface/\(surfaceId.uuidString)"
        var queryItems: [String] = []
        if let stableWorkspaceId {
            queryItems.append("stable_workspace_id=\(stableWorkspaceId.uuidString)")
        }
        if let stableSurfaceId {
            queryItems.append("stable_surface_id=\(stableSurfaceId.uuidString)")
        }
        if !queryItems.isEmpty {
            link += "?\(queryItems.joined(separator: "&"))"
        }
        return link
    }
}

enum AuthEnvironment {
    static var callbackScheme: String {
        let identifier = Bundle.main.bundleIdentifier ?? "com.cmuxterm.app"
        if identifier.hasSuffix(".dev") { return "cmux-dev" }
        if identifier.hasSuffix(".nightly") { return "cmux-nightly" }
        if identifier.hasSuffix(".rc") { return "cmux-rc" }
        return "cmux"
    }
}
