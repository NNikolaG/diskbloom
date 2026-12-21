/// The folder that "What is this?" was chosen for.
struct ExplainedItem: Identifiable, Equatable {
    let id: UInt32
    let name: String
    let path: String
    let size: UInt64
}
