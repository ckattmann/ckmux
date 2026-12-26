import Foundation

/// `cmux vpn` on builds whose app manages the tunnel itself (a signed
/// NetworkExtension system extension). No sudo, no wg-quick, no Homebrew: the
/// verbs become thin shims over the app's `vm.tunnel_*` socket verbs. The
/// tunnel is a system-wide route for *other* apps on this Mac; cmux's own
/// terminals, Ports, and Desktop use the user-space hub and never need it, so
/// `cmux vpn up` is the only thing that ever asks macOS to load the extension.
///
/// The socket response's `backend` field decides which path `cmux vpn` takes,
/// so one CLI build serves entitled and unentitled apps alike.
extension CMUXCLI {
}
