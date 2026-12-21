import Foundation

/// Explains folders from a built-in list (`FolderGuide+Entries.swift`), the Smart Clean
/// category and the installed apps. Works offline and says so when it does not know.
public enum FolderGuide {
    /// The Smart Clean category that the folder belongs to.
    public struct Category: Sendable {
        let id: String
        let safe: Bool
        /// The candidate: the folder itself or one it is inside of.
        let path: String

        public init(id: String, safe: Bool, path: String) {
            self.id = id
            self.safe = safe
            self.path = path
        }
    }

    struct Entry: Sendable {
        /// `~/…`, an absolute path, or for `names` a folder name or `*.extension`.
        let place: String
        let title: String
        let verdict: FolderExplanation.Verdict
        let what: String
        let ifDeleted: String
        /// Whether the text also fits everything inside.
        var coversContents = true
    }

    /// From the most to the least certain: the folder itself, its Smart Clean category,
    /// the nearest known folder above it, app data, then well-known names.
    public static func explain(path: String, home: String, category: Category?,
                               apps: InstalledApps) -> FolderExplanation {
        let short = CandidateLabel.abbreviatingHome(path, home: home)
        let app = appData(short, apps: apps)
        if let entry = places[short] {
            return explanation(entry, partOf: nil, owner: app?.owner)
        }
        if let category, let text = categories[category.id] {
            return FolderExplanation(category: category.id, what: text.what, ifDeleted: text.ifDeleted,
                                     verdict: category.safe ? .safe : .review, owner: app?.owner,
                                     partOf: category.path == path
                                         ? nil : CandidateLabel.abbreviatingHome(category.path, home: home))
        }
        if let (entry, place) = nearestPlace(above: short) {
            return explanation(entry, partOf: place, owner: app?.owner)
        }
        if let app { return app }
        if let (entry, place) = named(in: short) {
            return explanation(entry, partOf: place == short ? nil : place, owner: nil)
        }
        return FolderExplanation(what: unknown, verdict: .unknown)
    }

    private static func explanation(_ entry: Entry, partOf: String?,
                                    owner: FolderExplanation.Owner?) -> FolderExplanation {
        FolderExplanation(title: entry.title, what: entry.what, ifDeleted: entry.ifDeleted,
                          verdict: entry.verdict, owner: owner, partOf: partOf)
    }

    private static func nearestPlace(above path: String) -> (Entry, String)? {
        var parent = (path as NSString).deletingLastPathComponent
        while !parent.isEmpty {
            if let entry = places[parent], entry.coversContents { return (entry, parent) }
            if parent == "/" { break }
            parent = (parent as NSString).deletingLastPathComponent
        }
        return nil
    }

    /// The outermost folder with a well-known name or extension.
    private static func named(in path: String) -> (Entry, String)? {
        var prefix = ""
        for part in path.split(separator: "/", omittingEmptySubsequences: false).map(String.init) {
            prefix += prefix.isEmpty && !path.hasPrefix("/") ? part : part.isEmpty ? "" : "/" + part
            let suffix = "." + (part as NSString).pathExtension.lowercased()
            if let entry = names[part] ?? (suffix == "." ? nil : names["*" + suffix]) { return (entry, prefix) }
        }
        return nil
    }

    /// Folders that apps own in `~/Library`, one per app.
    private static func appData(_ path: String, apps: InstalledApps) -> FolderExplanation? {
        let locations = AppLeftovers.locations + ["Library/Caches", "Library/Logs", "Library/Application Scripts"]
        guard let location = locations.first(where: { path.hasPrefix("~/\($0)/") }) else { return nil }
        let root = "~/\(location)/"
        let folder = String(path.dropFirst(root.count).prefix { $0 != "/" })
        let id = BundleID.parse(folder)
        let owner: FolderExplanation.Owner? =
            if let name = id.flatMap(apps.owner(ofID:)) ?? apps.owner(named: folder) {
                .installed(name: name)
            } else if let id, AppLeftovers.isLeftover(folder: folder, apps: apps) {
                .notInstalled(id: id)
            } else {
                nil
            }
        let text: (what: String, ifDeleted: String) =
            if case .notInstalled = owner { leftoverText } else { appDataText }
        return FolderExplanation(title: "App data", what: text.what, ifDeleted: text.ifDeleted, verdict: .review,
                                 owner: owner, partOf: path == root + folder ? nil : root + folder)
    }
}
