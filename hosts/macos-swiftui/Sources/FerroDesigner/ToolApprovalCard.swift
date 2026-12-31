import SwiftUI
import FerroDesignerKit

/// Lists the changes the assistant wants to make and lets the person approve or decline them.
struct ToolApprovalCard: View {
    let store: StudioStore
    let approval: PendingToolApproval
    let palette: ThemePalette

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Approve \(approval.calls.count) change\(approval.calls.count == 1 ? "" : "s")?")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color(rgb: palette.textPrimary))
            if estimatedLines > 14 {
                ScrollView { changeList }.frame(height: 220)
            } else {
                changeList
            }
            HStack(spacing: 8) {
                FerroPrimaryButton(title: "Approve", palette: palette) { store.resolveToolApproval(approved: true) }
                FerroSecondaryButton(title: "Decline", palette: palette) { store.resolveToolApproval(approved: false) }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(rgb: palette.bgCanvas))
        .overlay(RoundedRectangle(cornerRadius: palette.radiusSm + 2).stroke(Color(rgb: palette.borderStrong), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: palette.radiusSm + 2))
    }

    /// Rough height of the list, so a short one takes only the room it needs.
    private var estimatedLines: Int {
        approval.calls.reduce(0) { total, call in
            total + 2 + call.arguments.values.values.reduce(0) { $0 + min(6, 1 + ($1.textValue?.count ?? 0) / 40) }
        }
    }

    private var changeList: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(approval.calls.enumerated()), id: \.offset) { _, call in
                VStack(alignment: .leading, spacing: 2) {
                    Text(StudioCapabilityCatalog.descriptor(mcpToolName: call.name)?.summary ?? call.name)
                        .font(.system(size: 12))
                        .foregroundStyle(Color(rgb: palette.textPrimary))
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(call.arguments.values.keys.sorted(), id: \.self) { key in
                        Text("\(key): \(call.arguments.values[key]?.textValue ?? "")")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Color(rgb: palette.textSecondary))
                            .lineLimit(6)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
