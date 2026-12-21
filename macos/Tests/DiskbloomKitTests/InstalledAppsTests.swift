@testable import DiskbloomKit
import Foundation
import Testing

struct InstalledAppsTests {
    let apps = InstalledApps(apps: [(id: "com.vendor.App", name: "Vendor App"),
                                    (id: "io.github.someone.Tool", name: "Tool")],
                             backgroundIDs: ["org.daemon.helper"],
                             lookup: { $0 == "net.elsewhere.Game" ? "Game" : nil })

    @Test func onlyIdentifiersAreParsed() {
        #expect(BundleID.parse("com.vendor.App") == "com.vendor.App")
        #expect(BundleID.parse("com.vendor.App.savedState") == "com.vendor.App")
        for name in ["Google", "Code", "Path of Exile 2", "md.obsidian", "v1.2.3", "20.11.0", "default.store-shm",
                     "com..App", "com.vendor.My App", "53EBF18B-B250-4195-A9D5-5322B907F699", ""] {
            #expect(BundleID.parse(name) == nil, "\(name)")
        }
    }

    @Test func extensionsBelongToTheirApp() {
        #expect(apps.owner(ofID: "com.vendor.App.ShareExtension") == "Vendor App")
        #expect(apps.owner(ofID: "COM.vendor.app") == "Vendor App")
        #expect(apps.owner(ofID: "net.elsewhere.Game.helper") == "Game")
        #expect(apps.owner(ofID: "com.other.App") == nil)
        #expect(apps.owner(named: "tool") == "Tool")
    }

    @Test func leftoversAreOnlyDataNothingInstalledCanOwn() {
        for folder in ["com.gone.App", "io.github.other.Tool", "com.gone.App.savedState"] {
            #expect(AppLeftovers.isLeftover(folder: folder, apps: apps), "\(folder)")
        }
        for folder in ["com.vendor.App", "com.vendor.App.Widget", "com.vendor.Updater", // same maker
                       "org.daemon.other", // software without an app
                       "net.elsewhere.Game", // installed outside /Applications
                       "com.apple.Notes", "com.vercel.cli", "Google", "Slack", "my documents"] {
            #expect(!AppLeftovers.isLeftover(folder: folder, apps: apps), "\(folder)")
        }
    }

    /// If the app folders can't be read, everything would look like a leftover.
    @Test func nothingIsLeftoverWithoutAnyApps() {
        #expect(!AppLeftovers.isLeftover(folder: "com.gone.App", apps: InstalledApps(apps: [])))
    }

    @Test func appsAndLaunchJobsAreReadFromDisk() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("apps-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        func write(_ path: String, id: String) throws {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": id], format: .binary, options: 0)
                .write(to: url)
        }
        try write("sys/Applications/One.app/Contents/Info.plist", id: "com.one.App")
        try write("sys/Applications/Suite/Two.app/Contents/Info.plist", id: "com.two.App")
        try write("sys/Applications/Phone.app/WrappedBundle/Info.plist", id: "com.phone.App")
        try write("home/Applications/Mine.app/Contents/Info.plist", id: "com.mine.App")
        try write("sys/Library/LaunchDaemons/com.daemon.helper.plist", id: "x")
        let found = InstalledApps.load(home: root.path + "/home", system: root.path + "/sys")
        #expect(found.owner(ofID: "com.one.App") == "One")
        #expect(found.owner(ofID: "com.two.App") == "Two")
        #expect(found.owner(ofID: "com.phone.App") == "Phone")
        #expect(found.owner(ofID: "com.mine.App") == "Mine")
        #expect(found.mayUse("com.daemon.other"))
        #expect(!found.mayUse("com.gone.App"))
    }
}
