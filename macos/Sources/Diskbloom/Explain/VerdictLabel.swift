import DiskbloomKit
import SwiftUI

/// Whether a folder can be deleted, as a colored label.
struct VerdictLabel: View {
    let verdict: FolderExplanation.Verdict

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.callout.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(color.opacity(0.12), in: Capsule())
    }

    private var text: LocalizedStringKey {
        switch verdict {
        case .safe: "Safe to delete"
        case .review: "Check before deleting"
        case .keep: "Don't delete"
        case .unknown: "Unknown folder"
        }
    }

    private var symbol: String {
        switch verdict {
        case .safe: "checkmark.circle"
        case .review: "exclamationmark.triangle"
        case .keep: "hand.raised"
        case .unknown: "questionmark.circle"
        }
    }

    private var color: Color {
        switch verdict {
        case .safe: .green
        case .review: .orange
        case .keep: .red
        case .unknown: .secondary
        }
    }
}
