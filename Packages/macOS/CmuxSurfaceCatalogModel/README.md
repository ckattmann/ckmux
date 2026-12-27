# CmuxSurfaceCatalogModel

The surface catalog's value types: the vocabulary shared by `SurfaceCatalog`, the socket commands and the CLI. Pure `Hashable`/`Codable`/`Sendable` values. No app imports; depends on `CmuxCore`, `CMUXDebugLog` and `CMUXMobileCore` (for device-ID canonicalization).

```swift
import CmuxSurfaceCatalogModel

let id = SurfaceResourceID(machine: .local, kind: .terminal, key: "t1")
assert(SurfaceResourceID(rawValue: id.rawValue) == id)
```

`SurfaceCatalog` itself (the owner, `@MainActor`, app-coupled) stays in the app target.

Run the production value tests without launching the app:

```sh
swift test --package-path Packages/macOS/CmuxSurfaceCatalogModel
```
