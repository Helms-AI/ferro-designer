import SwiftUI
import FerroDesignerKit

/// Lets the person change how App Designer runs one repository: the folder, the install,
/// build and start commands, and the page to open.
struct RunSettingSheet: View {
    @Bindable var store: StudioStore
    let repo: LinkedRepo
    @Environment(\.dismiss) private var dismiss
    @State private var draft = RepoRunSetting(kind: .webDevServer)
    @State private var candidates: [RepoRunPlan] = []
    @State private var problem: String? = nil

    /// What the app shows. The three native kinds run the same way, so they share one choice.
    private enum Shows: String, CaseIterable, Identifiable {
        case webPage
        case pageFile
        case window

        var id: String { rawValue }

        var label: String {
            switch self {
            case .webPage: return "A web page"
            case .pageFile: return "A page file"
            case .window: return "Its own window"
            }
        }
    }

    private static let ownCommands = "own-commands"

    private var shows: Shows {
        switch draft.kind {
        case .webDevServer, .sourceOnly: return .webPage
        case .localHTML: return .pageFile
        case .swiftExecutable, .ferroExecutable, .nativeApp: return .window
        }
    }

    private var matchingCandidate: RepoRunPlan? {
        candidates.first { $0.setting == draft }
    }

    var body: some View {
        let p = store.activePalette
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Run Setting")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                Text(repo.fullName)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            // One detected way that already fills the fields leaves nothing to choose.
            if candidates.count > 1 || (!candidates.isEmpty && matchingCandidate == nil) {
                field("Detected", help: "Choose what detection found, or change the fields below.", palette: p) {
                    StudioMenuPicker(
                        selection: Binding(
                            get: { matchingCandidate?.id ?? Self.ownCommands },
                            set: { id in
                                if let chosen = candidates.first(where: { $0.id == id }) { draft = chosen.setting }
                            }
                        ),
                        options: candidates.map(\.id) + (matchingCandidate == nil ? [Self.ownCommands] : []),
                        label: { id in candidates.first { $0.id == id }?.title ?? "Your own commands" },
                        palette: p
                    )
                }
            }

            field("The App Shows", help: nil, palette: p) {
                Picker("The app shows", selection: Binding(get: { shows }, set: { setShows($0) })) {
                    ForEach(Shows.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 330)
            }

            field("Folder", help: "Inside the repository. The commands run here.", palette: p) {
                TextField("Repository root", text: $draft.folder)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
            }

            if shows != .pageFile {
                HStack(alignment: .top, spacing: 12) {
                    field("Install", help: installHelp, palette: p) {
                        TextField("None", text: $draft.install)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                    }
                    field("Build", help: "Runs before every start.", palette: p) {
                        TextField("None", text: $draft.build)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                    }
                }
                field("Start", help: "The command that starts the app. It keeps running until you stop it.", palette: p) {
                    TextField("npm run dev", text: $draft.start)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                }
            }

            switch shows {
            case .webPage:
                field("Page", help: "A local address, such as http://localhost:3000. Leave it empty when the app prints its address.", palette: p) {
                    TextField("Read from the app's output", text: $draft.page)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                }
            case .pageFile:
                field("Page File", help: "A file in the folder. No command runs.", palette: p) {
                    TextField("index.html", text: $draft.page)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                }
            case .window:
                EmptyView()
            }

            // The reason a save was refused shows here, next to the button that was pressed.
            Text(problem ?? (store.isAppPreviewActive ? "Saving stops the running preview." : " "))
                .font(.system(size: 11.5))
                .foregroundStyle(Color(rgb: problem == nil ? p.textMuted : p.danger))
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                if repo.runSetting != nil {
                    FerroSecondaryButton(title: "Use Detected", palette: p) {
                        do {
                            try store.resetRunSetting(for: repo.fullName)
                            dismiss()
                        } catch {
                            problem = error.localizedDescription
                        }
                    }
                    .help("Drop this saved setting and follow detection again")
                }
                Spacer()
                FerroSecondaryButton(title: "Cancel", palette: p) { dismiss() }
                FerroPrimaryButton(title: "Save", palette: p) { save() }
            }
        }
        .padding(20)
        .frame(width: 560)
        .background(Color(rgb: p.bgSurface))
        .onAppear {
            candidates = store.runCandidates(for: repo)
            if let current = store.runPlan(for: repo)?.setting, current.kind != .sourceOnly {
                draft = current
            }
        }
        .onChange(of: draft) { problem = nil }
    }

    private var installHelp: String {
        let plan = RepoRunPlan(setting: draft, checkoutURL: URL(fileURLWithPath: repo.localPath ?? "/", isDirectory: true), isSaved: true)
        if draft.install.trimmingCharacters(in: .whitespaces).isEmpty { return "Nothing is installed." }
        return plan.installMarker.map { "Runs when \($0) is missing." } ?? "Runs before every start."
    }

    private func setShows(_ next: Shows) {
        guard next != shows else { return }
        switch next {
        case .webPage:
            draft.kind = .webDevServer
            draft.page = ""
        case .pageFile:
            draft.kind = .localHTML
            draft.page = "index.html"
        case .window:
            draft.kind = .nativeApp
            draft.page = ""
        }
    }

    private func save() {
        do {
            try store.saveRunSetting(draft, for: repo.fullName)
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }

    private func field<Content: View>(
        _ label: String, help: String?, palette p: ThemePalette, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color(rgb: p.textSecondary))
            content()
            if let help {
                Text(help)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
