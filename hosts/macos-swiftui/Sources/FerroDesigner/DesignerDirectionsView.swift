import SwiftUI
import FerroDesignerKit

/// A comparison always belongs to the brief that opened this sheet.
struct DesignerDirectionsView: View {
    @Bindable var store: StudioStore
    let brief: DesignerBrief
    let back: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var board: DesignerDirectionBoard?
    @State private var selectedID: String?
    @State private var region = DesignerDirectionRegion.hero
    @State private var headline = ""
    @State private var description = ""
    @State private var action = ""
    @State private var reason = ""
    @State private var message: String?
    @State private var failure: String?
    @State private var working = false
    @State private var preview = ""
    @State private var width = 820
    @State private var confirmForget = false
    @State private var savingMemory = false

    private var palette: ThemePalette { store.activePalette }
    private var secondary: Color { Color(rgb: palette.textSecondary) }
    private var options: [DesignerDirectionBoard] {
        store.directionBoards.filter {
            $0.projectID == brief.projectID && $0.threadID == brief.threadID && $0.sourceBrief == brief &&
                $0.systemID == store.projects.first(where: { $0.id == brief.projectID })?.designSystemId
        }
    }
    private var incomplete: Bool {
        [headline, description, action].contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
    private var noReason: Bool { reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var size: CGSize {
        let frame = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1360, height: 830)
        return CGSize(width: min(1050, frame.width - 72), height: min(690, frame.height - 108))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if let board {
                comparison(board)
            } else {
                compose
            }
            if let failure {
                Text(failure).font(.callout).foregroundStyle(Color(rgb: palette.danger))
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }
        }
        .frame(width: board == nil ? min(610, size.width) : size.width, height: board == nil ? min(544, size.height) : size.height)
        .background(Color(rgb: palette.bgCanvas))
        .foregroundStyle(Color(rgb: palette.textPrimary))
        .onAppear { if let latest = options.first { open(latest) } }
        .onChange(of: store.activeDesignerBrief) { _, fresh in if fresh != brief { dismiss() } }
        .confirmationDialog("Forget every choice for \(region.label.lowercased())?", isPresented: $confirmForget) {
            Button("Forget choices", role: .destructive) { forget() }
        } message: { Text("The original directions will stay on this board.") }
    }

    private var header: some View {
        HStack(spacing: 12) {
            BezierBrandMark(palette: palette).frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text("Creative directions").font(.title3.weight(.semibold))
                Text("\(store.activeProject?.name ?? "Project") · Brief \(brief.revision)")
                    .font(.callout).foregroundStyle(secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if !options.isEmpty {
                Menu {
                    if board != nil {
                        Button("New comparison") {
                            board = nil
                            resetEdit()
                        }
                        Divider()
                    }
                    ForEach(options) { item in
                        Button(item.headline) { open(item) }
                    }
                } label: { Label("Boards", systemImage: "rectangle.on.rectangle") }
                .fixedSize()
            }
            FerroSecondaryButton(title: "Back to brief", palette: palette, action: back)
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 15)
    }

    private var compose: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Use the same copy in all three layouts").font(.headline)
                        Text(brief.outcomes.joined(separator: " ")).foregroundStyle(secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    field("Headline", "Page title", text: $headline)
                    field("Description", "What should readers know?", text: $description, lines: 3)
                    field("Action label", "Button text", text: $action).frame(maxWidth: 265)
                }
                .padding(22)
            }
            Divider()
            HStack {
                Text(incomplete ? "Enter a headline, description and action." : "Creates local previews without using a model.")
                    .foregroundStyle(secondary).font(.callout)
                Spacer()
                FerroPrimaryButton(
                    title: "Compare directions", palette: palette, isDisabled: incomplete, isLoading: working
                ) { compare() }.fixedSize()
            }
            .padding(18)
            .background(Color(rgb: palette.bgSurface))
        }
    }

    private func field(_ name: String, _ example: String, text: Binding<String>, lines: Int = 1) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.callout.weight(.medium))
            TextField(example, text: text, axis: .vertical)
                .lineLimit(lines...max(lines, 4)).accessibilityLabel(name)
                .textFieldStyle(.plain).padding(9)
                .background(Color(rgb: palette.bgElevated), in: RoundedRectangle(cornerRadius: palette.radiusSm))
                .overlay(RoundedRectangle(cornerRadius: palette.radiusSm).stroke(Color(rgb: palette.borderStrong)))
        }
    }

    private func comparison(_ board: DesignerDirectionBoard) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach(board.directions) { direction in
                    FerroSecondaryButton(title: direction.title, palette: palette, isActive: selectedID == direction.id) {
                        show(board, id: direction.id)
                    }
                }
                Divider().frame(height: 17)
                FerroSecondaryButton(title: "My mix", palette: palette, isActive: selectedID == nil) {
                    show(board, id: nil)
                }
                Spacer()
                Text("Width").font(.callout).foregroundStyle(secondary)
                StudioMenuPicker(selection: $width, options: board.widths, label: { "\($0) px" }, palette: palette)
                    .frame(width: 102)
            }
            .padding(.horizontal, 18).padding(.vertical, 10)
            Divider()
            HStack(spacing: 0) {
                previewPane(board)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                inspector(board)
                    .frame(width: 310)
                    .background(Color(rgb: palette.bgSurface))
            }
        }
    }

    private func previewPane(_ board: DesignerDirectionBoard) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if preview.isEmpty {
                ContentUnavailableView("Preview unavailable", systemImage: "rectangle.slash")
            } else {
                GeometryReader { geometry in
                    let scale = min(1, geometry.size.width / CGFloat(width))
                    LivePreviewWebView(html: preview)
                        .frame(width: CGFloat(width), height: geometry.size.height / scale)
                        .scaleEffect(scale, anchor: .topLeading)
                        .frame(width: CGFloat(width) * scale, height: geometry.size.height, alignment: .topLeading)
                        .clipShape(RoundedRectangle(cornerRadius: palette.radiusSm))
                        .overlay(RoundedRectangle(cornerRadius: palette.radiusSm).stroke(Color(rgb: palette.borderSubtle)))
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            if !board.warnings.isEmpty {
                DisclosureGroup("Source review") {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(Array(board.warnings.enumerated()), id: \.offset) { Text($0.element) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 78)
                }
                .font(.callout).foregroundStyle(secondary)
            }
        }
        .padding(18)
    }

    private func inspector(_ board: DesignerDirectionBoard) -> some View {
        let current = board.directions.first { $0.id == selectedID }
        return VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(current?.title ?? "Kept choices").font(.headline)
                    Text(current?.rationale ?? "Choose a region to review why it was kept. Unpinned regions use the first available option.")
                        .font(.callout).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 4) {
                        ForEach(DesignerDirectionRegion.allCases, id: \.self) { item in
                            regionRow(item, board: board, current: current)
                        }
                    }
                }
                .padding(16)
            }
            Divider()
            if let current {
                decisionControls(board, current: current)
            } else {
                history(board)
            }
        }
    }

    private func regionRow(_ item: DesignerDirectionRegion, board: DesignerDirectionBoard, current: DesignerDirection?) -> some View {
        let choice = board.selection(for: item)
        let pinned = board.directions.first { $0.id == choice }
        let active = item == region
        return Button {
            region = item
            resetEdit()
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.label).font(.callout.weight(.semibold))
                    Text(current.map { detail($0, item) } ?? pinned?.title ?? "Unpinned")
                        .font(.callout).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if choice != nil && (current == nil || choice == current?.id) {
                    Image(systemName: "pin.fill").font(.callout).foregroundStyle(Color(rgb: palette.accent))
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(active ? Color(rgb: palette.bgElevated) : .clear, in: RoundedRectangle(cornerRadius: palette.radiusSm))
            .overlay(RoundedRectangle(cornerRadius: palette.radiusSm).stroke(active ? Color(rgb: palette.borderStrong) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(item.label)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func detail(_ direction: DesignerDirection, _ item: DesignerDirectionRegion) -> String {
        switch item {
        case .hero: direction.composition
        case .navigation: direction.navigation
        case .typography: direction.typography
        case .imagery: direction.imagery
        case .motion: direction.motion
        case .interaction: direction.interaction
        }
    }

    private func decisionControls(_ board: DesignerDirectionBoard, current: DesignerDirection) -> some View {
        let kept = board.selection(for: region) == current.id
        return VStack(alignment: .leading, spacing: 10) {
            field("Reason", "What works or needs to change?", text: $reason)
                .onChange(of: reason) { _, value in if !value.isEmpty { message = nil } }
            Text(message ?? (noReason ? "Add a reason to save a decision." : "Saved with this board only."))
                .foregroundStyle(secondary).font(.callout)
            HStack {
                FerroSecondaryButton(title: "Reject", palette: palette, isDisabled: noReason) {
                    choose(board, current: current, reject: true)
                }
                Spacer()
                let verb = kept ? "Update" : "Keep"
                FerroPrimaryButton(title: "\(verb) \(region.rawValue)", palette: palette, isDisabled: noReason) {
                    choose(board, current: current, reject: false)
                }
            }
        }
        .padding(16)
    }

    private func history(_ board: DesignerDirectionBoard) -> some View {
        let notes = board.decisions.filter { $0.region == region }.reversed()
        return VStack(alignment: .leading, spacing: 10) {
            Text("\(region.label) decisions").font(.headline)
            if notes.isEmpty {
                Text("Open an original direction and keep or reject its \(region.rawValue).")
                    .font(.callout).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(notes) { note in
                            let name = board.directions.first(where: { $0.id == note.directionID })?.title ?? region.label
                            Text("\(name) · \(note.rejected ? "Rejected" : "Kept")").font(.callout.weight(.medium))
                            Text(note.reason).font(.callout).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: 86)
                memoryControls(board)
            }
        }
        .padding(16)
    }

    private func compare() {
        working = true
        failure = nil
        Task { @MainActor in
            defer { working = false }
            do {
                let saved = try await store.exploreDirections(
                    projectID: brief.projectID, threadID: brief.threadID, briefRevision: brief.revision,
                    brief: brief.summary, headline: headline, body: description, action: action)
                open(saved)
            } catch { failure = error.localizedDescription }
        }
    }

    @ViewBuilder private func memoryControls(_ board: DesignerDirectionBoard) -> some View {
        let name = region.rawValue
        let saved = board.hasDirectionMemory(region)
        if store.directionMemoryAvailable {
            if !board.remembers(region) && board.selection(for: region) != nil {
                Text("Remember for this project and brand on this Mac.").font(.callout).foregroundStyle(secondary)
                FerroSecondaryButton(title: saved ? "Replace saved \(name)" : "Remember \(name)", palette: palette) {
                    saveMemory(board, region, remember: true)
                }
                .disabled(savingMemory)
            }
            if saved {
                FerroSecondaryButton(title: "Remove \(name) from Memories", palette: palette) {
                    saveMemory(board, region, remember: false)
                }
                .disabled(savingMemory)
            }
        } else if saved {
            Text("Reconnect Ferro Memories to remove this choice.").font(.callout).foregroundStyle(secondary)
        }
        if !saved {
            FerroSecondaryButton(title: "Forget \(name) decisions", palette: palette) { confirmForget = true }
                .disabled(savingMemory)
        }
        if savingMemory { Text("Updating Memories…").font(.callout) }
    }

    private func saveMemory(_ item: DesignerDirectionBoard, _ key: DesignerDirectionRegion, remember: Bool) {
        guard !savingMemory else { return }
        savingMemory = true
        Task { @MainActor in
            defer { savingMemory = false }
            do {
                let updated = try await store.setDirectionMemory(boardID: item.id, region: key, remember: remember)
                if board?.id == item.id { board = updated }
            } catch { failure = error.localizedDescription }
        }
    }

    private func open(_ saved: DesignerDirectionBoard) {
        do {
            let current = try store.directionBoard(id: saved.id, projectID: brief.projectID)
            width = current.widths.contains(820) ? 820 : current.widths.first ?? 390
            headline = current.headline
            description = current.body
            action = current.action
            region = .hero
            show(current, id: current.decisions.isEmpty ? current.directions.first?.id : nil)
        } catch { failure = error.localizedDescription }
    }

    private func show(_ current: DesignerDirectionBoard, id: String?) {
        resetEdit()
        board = current
        selectedID = id
        do { preview = try store.directionHTML(boardID: current.id, directionID: id) }
        catch {
            preview = ""
            failure = error.localizedDescription
        }
    }

    private func resetEdit() {
        reason = ""
        failure = nil
        message = nil
    }

    private func choose(_ board: DesignerDirectionBoard, current: DesignerDirection, reject: Bool) {
        do {
            let saved = try store.chooseDirection(
                boardID: board.id, directionID: current.id, region: region, reason: reason, reject: reject)
            show(saved, id: current.id)
            message = "\(region.label) \(reject ? "rejected" : "kept") from \(current.title)."
        } catch { failure = error.localizedDescription }
    }

    private func forget() {
        guard let board else { return }
        do { show(try store.forgetDirection(boardID: board.id, region: region), id: nil) }
        catch { failure = error.localizedDescription }
    }
}
