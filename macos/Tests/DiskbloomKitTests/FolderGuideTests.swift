@testable import DiskbloomKit
import Foundation
import Testing

struct FolderGuideTests {
    let apps = InstalledApps(apps: [(id: "com.vendor.App", name: "Vendor App"), (id: "com.tinyspeck.slackmacgap", name: "Slack")])

    func explain(_ path: String, category: FolderGuide.Category? = nil) -> FolderExplanation {
        FolderGuide.explain(path: path, home: "/Users/me", category: category, apps: apps)
    }

    @Test func knownFolderAndWhatIsInside() {
        #expect(explain("/Users/me/Library/Mail").title == "Mail")
        #expect(explain("/Users/me/Library/Mail").partOf == nil)
        let inside = explain("/Users/me/Library/Mail/V10/Data")
        #expect(inside.title == "Mail" && inside.partOf == "~/Library/Mail" && inside.verdict == .keep)
        // The nearest one wins.
        #expect(explain("/usr/local/bin").title == "Command line tools")
        #expect(explain("/usr/lib").title == "macOS")
        #expect(explain("/").title == "The whole disk")
    }

    @Test func generalFoldersSayNothingAboutTheirContents() {
        #expect(explain("/Users/me/Documents").verdict == .keep)
        for path in ["/Users/me/Documents/x", "/Users/me/Stuff", "/Users/me/Library/Whatever", "/Users/other", "/data"] {
            #expect(explain(path).verdict == .unknown, "\(path)")
        }
        // Another user's Mail is not at a known place for this user.
        #expect(explain("/Users/me2/Library/Mail").verdict == .unknown)
    }

    @Test func categoryDecidesTheVerdict() {
        let target = FolderGuide.Category(id: "rust-build", safe: true, path: "/Users/me/p/target")
        #expect(explain("/Users/me/p/target", category: target).verdict == .safe)
        #expect(explain("/Users/me/p/target", category: target).partOf == nil)
        #expect(explain("/Users/me/p/target/debug", category: target).partOf == "~/p/target")
        let models = FolderGuide.Category(id: "ai-models", safe: false, path: "/Users/me/.cache/whisper")
        #expect(explain("/Users/me/.cache/whisper", category: models).verdict == .review)
    }

    @Test func appDataNamesItsApp() {
        let support = "/Users/me/Library/Application Support"
        #expect(explain("\(support)/com.vendor.App").owner == .installed(name: "Vendor App"))
        #expect(explain("\(support)/Slack/Cache").owner == .installed(name: "Slack"))
        #expect(explain("\(support)/Slack/Cache").partOf == "~/Library/Application Support/Slack")
        #expect(explain("/Users/me/Library/Containers/com.gone.App").owner == .notInstalled(id: "com.gone.App"))
        // A plain name is never called a leftover.
        #expect(explain("\(support)/Google").owner == nil)
        let cache = FolderGuide.Category(id: "app-cache", safe: true, path: "/Users/me/Library/Caches/com.vendor.App")
        #expect(explain("/Users/me/Library/Caches/com.vendor.App", category: cache).owner == .installed(name: "Vendor App"))
        for path in ["\(support)/Slack", "/Users/me/Library/Containers/com.gone.App"] {
            #expect(explain(path).verdict == .review)
        }
    }

    @Test func namesAreFoundAnywhere() {
        #expect(explain("/Users/me/p/.git/objects").partOf == "~/p/.git")
        #expect(explain("/Users/me/p/.git").verdict == .keep)
        #expect(explain("/Applications/One.app/Contents/Frameworks/Two.app").partOf == "/Applications/One.app")
        #expect(explain("/Users/me/Pictures/Photos Library.photoslibrary").title == "Photos library")
    }

    private static let repository = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    @Test func everyTextIsTranslated() throws {
        let url = Self.repository.appendingPathComponent("macos/Resources/sr.lproj/Localizable.strings")
        let translations = try #require(NSDictionary(contentsOf: url) as? [String: String])
        let missing = Set(FolderGuide.allTexts).filter { translations[$0] == nil }
        #expect(missing.isEmpty, "\(missing.sorted().joined(separator: "\n"))")
    }

    @Test func everyRustCategoryIsExplained() throws {
        let url = Self.repository.appendingPathComponent("crates/core/src/clean/category.rs")
        let ids = try String(contentsOf: url, encoding: .utf8).matches(of: /=> "([a-z-]+)"/).map { String($0.1) }
        #expect(Set(ids) == Set(FolderGuide.categories.keys))
    }

    @Test func huggingFaceFoldersReadAsModelNames() {
        func label(_ path: String) -> String { CandidateLabel.make(category: "ai-models", path: path, home: "/Users/me") }
        #expect(label("/Users/me/.cache/huggingface/hub/models--org--big") == "org/big")
        #expect(label("/Users/me/.cache/whisper") == "~/.cache/whisper")
    }
}
