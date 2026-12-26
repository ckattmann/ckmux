import Foundation
internal import CmuxFoundation

// Batch (non-interactive) SSH argument composition for daemon transports and
// reverse-relay ControlMaster operations, formerly the app target's
// `WorkspaceRemoteSSHBatchCommandBuilder` namespace enum. These are pure
// transforms of the configuration; the argument text is wire/process
// behavior, do not alter it.

extension String {
    // POSIX single-quoting for embedding a value in an `sh -c` script
    // (`'` becomes `'"'"'`). File-private on the natural receiver; quoting
    // output is wire/process behavior, do not alter.
}
