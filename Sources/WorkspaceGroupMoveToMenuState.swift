import Foundation

struct WorkspaceGroupMoveToMenuState: Equatable {
    let groups: [WorkspaceGroupMenuSnapshot.Item]

    var rendersSubmenu: Bool {
        !groups.isEmpty
    }
}
