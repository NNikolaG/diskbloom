/// What a folder is for and what happens without it. Texts are English and also the
/// keys of their translations.
public struct FolderExplanation: Equatable, Sendable {
    public enum Verdict: Sendable {
        /// Comes back on its own.
        case safe
        /// May hold something that exists only here.
        case review
        /// Needed by macOS, or holds your own files.
        case keep
        case unknown
    }

    public enum Owner: Equatable, Sendable {
        case installed(name: String)
        case notInstalled(id: String)
    }

    /// The Smart Clean category, which has a title of its own.
    public var category: String?
    public var title: String?
    public var what: String
    public var ifDeleted: String?
    public var verdict: Verdict
    /// The app whose data it is, when known.
    public var owner: Owner?
    /// Set when the text describes a folder further up that this one is part of.
    public var partOf: String?
}
