/// Reverse-DNS app identifiers such as `com.vendor.App`, as used for folder names in `~/Library`.
public enum BundleID {
    /// Hosts where the third part, not the second, says who made the app.
    private static let sharedVendors: Set<String> = [
        "com.github", "io.github", "com.gitlab", "io.gitlab", "com.googlecode", "com.google.code",
        "com.electron", "com.example", "com.yourcompany", "net.sourceforge", "org.sourceforge",
    ]

    /// The identifier in a folder name, without what macOS appends (`.savedState`).
    /// `nil` for anything that is not clearly an identifier: at least three parts, the
    /// first one a lowercase word like a top-level domain.
    public static func parse(_ folder: String) -> String? {
        var name = folder
        for suffix in [".savedState", ".binarycookies"] where name.hasSuffix(suffix) {
            name.removeLast(suffix.count)
        }
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 3, let first = parts.first,
              (2...12).contains(first.count), first.allSatisfy({ $0.isASCII && $0.isLowercase }),
              parts.allSatisfy({ part in
                  !part.isEmpty && part.allSatisfy { ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "-" || $0 == "_" }
              })
        else { return nil }
        return name
    }

    /// The part that all apps of one maker share: `com.vendor`, or three parts for
    /// hosts with many makers (`io.github.someone`). Lowercase.
    static func vendor(_ id: String) -> String {
        let parts = id.lowercased().split(separator: ".")
        let two = parts.prefix(2).joined(separator: ".")
        return sharedVendors.contains(two) ? parts.prefix(3).joined(separator: ".") : two
    }
}
