import Foundation

/// The apps on this Mac, for telling whose data a folder in `~/Library` holds.
public struct InstalledApps: Sendable {
    /// Looks up an app anywhere on the Mac by its exact identifier; returns its name.
    public typealias Lookup = @Sendable (String) -> String?

    /// Lowercase identifier → name.
    private let names: [String: String]
    /// Lowercase app name → name, for folders called "Slack" instead of `com.slack…`.
    private let byName: [String: String]
    private let vendors: Set<String>
    private let lookup: Lookup

    /// `backgroundIDs`: identifiers of installed software without an app of its own.
    public init(apps: [(id: String, name: String)], backgroundIDs: [String] = [],
                lookup: @escaping Lookup = { _ in nil }) {
        names = Dictionary(apps.map { ($0.id.lowercased(), $0.name) }, uniquingKeysWith: { first, _ in first })
        byName = Dictionary(apps.map { ($0.name.lowercased(), $0.name) }, uniquingKeysWith: { first, _ in first })
        vendors = Set((apps.map(\.id) + backgroundIDs).map(BundleID.vendor))
        self.lookup = lookup
    }

    /// Whether no app was found at all. Then nothing can be said about leftovers.
    public var isEmpty: Bool { names.isEmpty }

    /// The app with this identifier, or the app it is a part of
    /// (`com.vendor.App.ShareExtension` belongs to `com.vendor.App`).
    public func owner(ofID id: String) -> String? {
        var parts = id.split(separator: ".")
        while parts.count >= 2 {
            let candidate = parts.joined(separator: ".")
            if let name = names[candidate.lowercased()] ?? lookup(candidate) { return name }
            parts.removeLast()
        }
        return nil
    }

    /// The app with exactly this name.
    public func owner(named name: String) -> String? { byName[name.lowercased()] }

    /// Whether the data may still be in use: by its app, or by anything else from the same
    /// maker (updaters and helpers have identifiers of their own). Apple's always is.
    public func mayUse(_ id: String) -> Bool {
        let vendor = BundleID.vendor(id)
        return vendor == "com.apple" || vendors.contains(vendor) || owner(ofID: id) != nil
    }

    // MARK: Reading the disk

    /// Reads the app folders and launchd jobs. Takes a moment; call off the main thread.
    public static func load(home: String = NSHomeDirectory(), system: String = "",
                            lookup: @escaping Lookup = { _ in nil }) -> InstalledApps {
        let appFolders = ["\(system)/Applications", "\(system)/System/Applications", "\(home)/Applications"]
        let jobFolders = ["\(system)/Library/LaunchAgents", "\(system)/Library/LaunchDaemons", "\(home)/Library/LaunchAgents"]
        let jobs = jobFolders.flatMap(contents).filter { $0.hasSuffix(".plist") }.map { String($0.dropLast(6)) }
        return InstalledApps(apps: appFolders.flatMap { apps(in: $0, depth: 3) }, backgroundIDs: jobs, lookup: lookup)
    }

    private static func contents(_ folder: String) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
    }

    /// Apps in a folder and its subfolders (`/Applications/Utilities`, suites).
    private static func apps(in folder: String, depth: Int) -> [(id: String, name: String)] {
        contents(folder).flatMap { item -> [(id: String, name: String)] in
            let path = "\(folder)/\(item)"
            if item.hasSuffix(".app") {
                return bundleID(ofApp: path).map { [(id: $0, name: String(item.dropLast(4)))] } ?? []
            }
            return depth > 1 && !item.hasPrefix(".") ? apps(in: path, depth: depth - 1) : []
        }
    }

    private static func bundleID(ofApp path: String) -> String? {
        // iPhone and iPad apps keep the real bundle behind a link.
        for plist in ["Contents/Info.plist", "WrappedBundle/Info.plist"] {
            if let data = FileManager.default.contents(atPath: "\(path)/\(plist)"),
               let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
               let id = info["CFBundleIdentifier"] as? String {
                return id
            }
        }
        return nil
    }
}
