/// Data of apps that are no longer installed.
///
/// Only folders named with an app identifier are considered: "Google" or "Code" cannot be
/// matched to an app reliably. Anything that may still be in use is left out
/// (see `InstalledApps.mayUse`), and matches are only suggestions to review.
public enum AppLeftovers {
    /// Where apps keep one folder each, relative to the home folder. `~/Library/Caches` is
    /// missing because Smart Clean lists all of it already.
    public static let locations = [
        "Library/Application Support",
        "Library/Containers",
        "Library/HTTPStorages",
        "Library/Saved Application State",
        "Library/WebKit",
    ]

    /// Smaller folders are not worth a row.
    public static let minimumSize: UInt64 = 1_000_000

    public static func isLeftover(folder: String, apps: InstalledApps) -> Bool {
        guard !apps.isEmpty, let id = BundleID.parse(folder) else { return false }
        // Command line tools have no app that could be found.
        if id.lowercased().hasSuffix(".cli") { return false }
        return !apps.mayUse(id)
    }
}
