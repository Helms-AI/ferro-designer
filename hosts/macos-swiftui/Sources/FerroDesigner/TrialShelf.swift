import SwiftUI
import FerroDesignerKit

/// Combinations that were tried, next to how each choice has done.
struct TrialShelf: View {
    @Bindable var store: StudioStore

    var body: some View {
        let p = store.activePalette
        let open = store.designTrials.first { $0.id == store.knowledgeFocus } ?? store.designTrials.first
        HStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(store.designTrials) { trial in
                        Button { store.knowledgeFocus = trial.id } label: {
                            HStack(alignment: .firstTextBaseline) {
                                Text(trial.subject)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                Spacer(minLength: 8)
                                Text(trial.verdict.title)
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color(rgb: p.textSecondary))
                            }
                            .padding(8)
                            .background(trial.id == open?.id ? Color(rgb: p.bgElevated) : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if store.designTrials.isEmpty {
                        Text("No trials yet.")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                            .padding(8)
                    }
                }
                .padding(12)
            }
            .frame(width: 312)
            .background(Color(rgb: p.bgSurface))
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if let open { detail(open, palette: p) }
                    results(palette: p)
                }
                .foregroundStyle(Color(rgb: p.textPrimary))
                .textSelection(.enabled)
                .frame(maxWidth: 640, alignment: .leading)
                .padding(32)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Color(rgb: p.bgCanvas))
    }

    private func detail(_ trial: DesignTrial, palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(trial.subject).font(.system(size: 26, weight: .bold))
                Text(trial.verdict.title).font(.system(size: 16)).foregroundStyle(Color(rgb: p.textSecondary))
            }
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                ForEach(DesignAxis.allCases, id: \.self) { axis in
                    if let option = trial.choice(axis) {
                        GridRow {
                            Text(Self.words(axis.rawValue)).foregroundStyle(Color(rgb: p.textSecondary))
                            Text(Self.words(option))
                        }
                    }
                }
            }
            ForEach(trial.notes, id: \.self) { Text($0) }
            ForEach(trial.sources, id: \.self) { source in
                if let url = URL(string: source), url.scheme == "https" {
                    Link(source, destination: url).lineLimit(1).truncationMode(.middle)
                } else { Text(source) }
            }
        }
        .font(.system(size: 14))
    }

    private func results(palette p: ThemePalette) -> some View {
        let used = store.trialTallies.filter { $0.total > $0.planned }
        return Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
            if !used.isEmpty {
                GridRow {
                    Text("Choice"); Text("Good").gridColumnAlignment(.trailing)
                    Text("Neutral").gridColumnAlignment(.trailing); Text("Bad").gridColumnAlignment(.trailing)
                }
                .foregroundStyle(Color(rgb: p.textSecondary))
                ForEach(used, id: \.self) { tally in
                    GridRow { Text(Self.words(tally.option)); Text("\(tally.good)"); Text("\(tally.neutral)"); Text("\(tally.bad)") }
                }
            }
        }
        .font(.system(size: 13))
        .monospacedDigit()
    }

    private static func words(_ slug: String) -> String {
        let text = slug.replacingOccurrences(of: "-", with: " ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
