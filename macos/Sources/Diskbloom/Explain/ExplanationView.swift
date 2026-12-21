import DiskbloomKit
import SwiftUI

/// "What is this?": what a folder is for, whose it is and what happens without it.
struct ExplanationView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: ExplainedItem
    @State private var explanation: FolderExplanation?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(20)
            Divider()
            Group {
                if let explanation {
                    details(explanation)
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .padding(20)
            Divider()
            footer.padding(16)
        }
        .frame(width: 460)
        .task(id: item) { explanation = await model.explanation(of: item) }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(.title3.bold())
                    .lineLimit(2)
                Text(CandidateLabel.abbreviatingHome(item.path, home: NSHomeDirectory()))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .help(item.path)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(Format.bytes(item.size))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    private func details(_ explanation: FolderExplanation) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VerdictLabel(verdict: explanation.verdict)
            VStack(alignment: .leading, spacing: 4) {
                if let title = title(of: explanation) { Text(title).font(.headline) }
                Text(LocalizedStringKey(explanation.what))
                if let partOf = explanation.partOf {
                    Text("Part of \(partOf)").font(.caption).foregroundStyle(.secondary)
                }
            }
            switch explanation.owner {
            case .installed(let name): Label("Belongs to \(name)", systemImage: "app")
            case .notInstalled(let id): Label("Its app doesn't seem to be installed: \(id)", systemImage: "app.dashed")
            case nil: EmptyView()
            }
            if let ifDeleted = explanation.ifDeleted {
                VStack(alignment: .leading, spacing: 4) {
                    Text("If you delete it").font(.headline)
                    Text(LocalizedStringKey(ifDeleted))
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func title(of explanation: FolderExplanation) -> LocalizedStringKey? {
        explanation.category.map { CategoryInfo.meta($0).title } ?? explanation.title.map { LocalizedStringKey($0) }
    }

    private var footer: some View {
        HStack {
            Button("Show in Finder") { model.revealInFinder(item.id) }
            Spacer()
            if let explanation, explanation.verdict != .keep {
                Button(model.isCollected(item.id) ? LocalizedStringKey("Remove from Trash list") : "Add to Trash list") {
                    model.toggleCollect(item.id)
                }
            }
            Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
        }
    }
}
