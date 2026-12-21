import AppKit
import DiskbloomFFI
import DiskbloomKit

/// "What is this?" and data left behind by removed apps.
extension AppModel {
    func explain(_ id: UInt32) {
        guard let tree, let info = tree.info(id: id) else { return }
        explained = ExplainedItem(id: id, name: title(info), path: tree.path(id: id), size: info.size)
    }

    func explanation(of item: ExplainedItem) async -> FolderExplanation? {
        guard let tree else { return nil }
        return await Task.detached(priority: .userInitiated) {
            let category = tree.category(id: item.id).map {
                FolderGuide.Category(id: $0.category, safe: $0.safe, path: tree.path(id: $0.id))
            }
            return FolderGuide.explain(path: item.path, home: NSHomeDirectory(), category: category,
                                       apps: .load(lookup: Self.appName))
        }.value
    }

    /// Finds an app outside the usual folders, for example on another disk.
    nonisolated static func appName(ofID id: String) -> String? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
              !url.path.contains("/.Trash")
        else { return nil }
        return url.deletingPathExtension().lastPathComponent
    }

    /// Folders of apps that are no longer installed, as candidates to review. Leaves out
    /// folders that contain one of `others`, so nothing is listed or counted twice.
    nonisolated static func leftovers(in tree: DiskTree, besides others: [CleanCandidate]) -> [CleanCandidate] {
        let apps = InstalledApps.load(lookup: appName)
        return AppLeftovers.locations.flatMap { location -> [CleanCandidate] in
            guard let folder = tree.find(path: "\(NSHomeDirectory())/\(location)") else { return [] }
            return tree.children(id: folder)
                .filter { $0.isDir && $0.size >= AppLeftovers.minimumSize && AppLeftovers.isLeftover(folder: $0.name, apps: apps) }
                .map { CleanCandidate(id: $0.id, path: tree.path(id: $0.id), size: $0.size, category: "app-leftovers",
                                      safe: false, isDir: true, lastActivity: 0) }
                .filter { leftover in !others.contains { $0.path.hasPrefix(leftover.path + "/") } }
        }
    }
}
