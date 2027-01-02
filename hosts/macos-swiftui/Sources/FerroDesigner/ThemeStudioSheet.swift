import AppKit
import SwiftUI
import FerroDesignerKit

/// Edits are local to this sheet. Review freezes the exact bytes and destination.
struct ThemeStudioSheet: View {
    private struct Snapshot {
        let export: ThemeExport
        let review: ThemeReview?
        let license: ThemeLicense?
        let title: String
    }

    private struct LastReview: Codable {
        let destination: URL
        let title: String
        let receipt: ReviewReceipt
    }

    let system: DesignSystemModel
    let palette: ThemePalette
    let registry: ThemeRegistry?
    private let history: URL
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ThemeDraft()
    @State private var editMode: ThemeVariant
    @State private var field = "accent"
    @State private var styleGroup = ThemeStyleGroup.corners
    @State private var submitting = false
    @State private var license: ThemeLicense?
    @State private var summary = ""
    @State private var snapshot: Snapshot?
    @State private var consent: ThemeReview?
    @State private var latest: LastReview?
    @State private var busy = false
    @State private var notice = ""

    init(system: DesignSystemModel, mode: ThemeVariant, palette: ThemePalette, directory: URL,
         registry: ThemeRegistry? = .configured) {
        self.system = system
        self.palette = palette
        self.registry = registry
        history = directory.appending(component: "last-theme-review.json")
        var draft = ThemeDraft()
        draft.bases[mode] = mode.defaultBase(for: system)
        _draft = State(initialValue: draft)
        _editMode = State(initialValue: mode)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(snapshot == nil ? "Create theme" : "Review contents").font(.title2.bold())
                Spacer()
                FerroSecondaryButton(title: "Close", palette: palette, isDisabled: busy) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            if let snapshot {
                review(snapshot)
            } else {
                editor
            }
            if !notice.isEmpty {
                Text(notice).font(.callout).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(22)
        .frame(minWidth: 600, idealWidth: 720, maxWidth: .infinity, minHeight: 560, idealHeight: 720, maxHeight: .infinity)
        .foregroundStyle(Color(rgb: palette.textPrimary))
        .background(Color(rgb: palette.bgCanvas))
        .tint(Color(rgb: palette.accent))
        // Fields and menus follow the palette, not the appearance of the Mac.
        .environment(\.colorScheme, palette.isDark ? .dark : .light)
        .interactiveDismissDisabled(busy)
        .onAppear {
            if let registry, let data = try? Data(contentsOf: history),
               let saved = try? JSONDecoder().decode(LastReview.self, from: data), saved.destination == registry.endpoint {
                latest = saved
            }
        }
    }

    private func prepare() throws -> Snapshot {
        let export = try draft.export(from: system)
        let package = export.package
        var review: ThemeReview?
        if submitting {
            guard let registry, let license else { throw ThemeFormError.license }
            review = try registry.review(package, description: summary, license: license)
        }
        return Snapshot(export: export, review: review, license: license, title: "\(draft.name) \(draft.version)")
    }

    private enum ThemeFormError: LocalizedError {
        case license
        var errorDescription: String? { "Choose a license for the submission." }
    }

    private var editor: some View {
        let result = Result { try prepare() }
        return VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text(draft.isImported ? "Editing a local theme. Empty fields inherit the selected base."
                             : "From \(system.name). Draft edits stay here. Only the values of the theme and its style leave this system.")
                            .font(.callout).foregroundStyle(Color(rgb: palette.textSecondary))
                        Spacer()
                        FerroSecondaryButton(title: "Open theme…", palette: palette) { openTheme() }
                    }
                    HStack(spacing: 14) {
                        entry("Theme name", "Midnight", $draft.name)
                        entry("Theme ID", "midnight", $draft.id)
                        entry("Version", "1.0.0", $draft.version).frame(width: 94)
                    }
                    Divider()
                    Text("Variants and base themes").font(.headline)
                    ForEach(draft.availableModes(for: system)) { mode in
                        variantRow(mode)
                    }
                    if !draft.bases.isEmpty {
                        editValue
                        Divider()
                        ThemeStyleEditor(review: draft.styleReview(for: editMode, from: system),
                                         otherRefusal: (try? result.get())?.export.styleRefusal,
                                         mode: editMode, palette: palette, group: $styleGroup) { key, text in
                            draft.edits[editMode, default: [:]][key] = text
                        }
                    }
                    Divider()
                    destination
                    if let latest, let registry {
                        status(latest, registry: registry)
                    }
                }
                .padding(.trailing, 8)
                .padding(.vertical, 4)
                .disabled(busy)
            }
            HStack {
                if case .failure(let error) = result {
                    Text(error.localizedDescription).font(.callout)
                } else {
                    Text("Review the exact contents before continuing.").font(.callout)
                }
                Spacer()
                FerroPrimaryButton(title: submitting ? "Review submission" : "Review file", palette: palette,
                                   isDisabled: (try? result.get()) == nil || busy) {
                    consent = nil
                    notice = ""
                    snapshot = try? result.get()
                }
            }
        }
    }

    private func entry(_ title: String, _ hint: String, _ value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.callout.weight(.medium))
            TextField(title, text: value, prompt: Text(hint))
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(title)
        }
    }

    private func variantRow(_ mode: ThemeVariant) -> some View {
        HStack {
            Toggle(mode.label, isOn: Binding(get: { draft.bases[mode] != nil }, set: { selected in
                draft.bases[mode] = selected ? mode.defaultBase(for: system) : nil
                if selected { editMode = mode }
                else if editMode == mode, let next = draft.availableModes(for: system).first(where: { draft.bases[$0] != nil }) {
                    editMode = next
                }
            })).toggleStyle(.checkbox)
            Spacer()
            if let base = draft.bases[mode] {
                Picker("Base", selection: Binding(get: { base }, set: { draft.bases[mode] = $0 })) {
                    ForEach(mode.themeBases) { id in Text(ThemePalette.resolve(id).name).tag(id) }
                }.frame(width: 230, alignment: .trailing)
            }
        }
    }

    private var editValue: some View {
        let binding = Binding<String>(
            get: { draft.edits[editMode]?[field] ?? "" },
            set: { draft.edits[editMode, default: [:]][field] = $0.isEmpty ? nil : $0 }
        )
        return VStack(alignment: .leading, spacing: 8) {
            Text("Override a theme value").font(.headline)
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Variant").font(.callout)
                    Picker("Variant", selection: $editMode) {
                        ForEach(draft.availableModes(for: system).filter { draft.bases[$0] != nil }) { mode in Text(mode.label).tag(mode) }
                    }.labelsHidden()
                }.frame(width: 138, alignment: .leading)
                VStack(alignment: .leading, spacing: 5) {
                    Text("Token").font(.callout)
                    Picker("Token", selection: $field) {
                        ForEach(PortableTheme.editableKeys, id: \.self) { key in Text(key).tag(key) }
                    }.labelsHidden()
                }.frame(width: 198, alignment: .leading)
                entry("Value", "Inherit", binding)
            }
            Text("\(PortableTheme.hint(for: field)) Use {token} for an alias. Clear to inherit.")
                .font(.caption).foregroundStyle(Color(rgb: palette.textSecondary))
        }
    }

    @ViewBuilder private var destination: some View {
        if let registry {
            Picker("Destination", selection: $submitting) {
                Text("Local file").tag(false)
                Text("Submit for review").tag(true)
            }.pickerStyle(.segmented)
            if submitting {
                Text(registry.endpoint.absoluteString).font(.callout).textSelection(.enabled)
                entry("Public description", "Night palette", $summary)
                Picker("License", selection: $license) {
                    Text("Choose a license").tag(ThemeLicense?.none)
                    ForEach(ThemeLicense.allCases, id: \.self) { option in
                        Text(option.rawValue).tag(Optional(option))
                    }
                }
            }
        } else {
            Text("Local file only. No registry is configured.").font(.callout)
        }
    }

    private func review(_ frozen: Snapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let review = frozen.review {
                Text("Submit to \(review.destination.absoluteString)").font(.callout).textSelection(.enabled)
                if frozen.export.style != nil {
                    Text("Only the theme is submitted. The registry does not take style files yet. To keep the style, save both files as a local copy.")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text(frozen.export.style == nil ? "One file" : "Two files, saved side by side").font(.callout)
                    .foregroundStyle(Color(rgb: palette.textSecondary))
            }
            if let refusal = frozen.export.styleRefusal { StyleRefusalNote(reason: refusal, palette: palette) }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(frozen.export.package.palettes) { preview in
                        ThemeSpecimen(palette: preview)
                    }
                    if !frozen.export.omissions.isEmpty { leftOut(frozen.export.omissions) }
                    if let review = frozen.review {
                        contents("Request", review.json)
                    } else {
                        contents(frozen.export.package.filename, frozen.export.package.json)
                        if let style = frozen.export.style { contents(style.filename, style.json) }
                    }
                }.padding(12)
            }
            .background(Color(rgb: palette.bgSurface), in: RoundedRectangle(cornerRadius: palette.radiusSm))
            if let review = frozen.review, let license = frozen.license {
                Toggle("I approve these exact contents for publication under \(license.rawValue).", isOn: Binding(
                    get: { consent == review }, set: { consent = $0 ? review : nil }
                )).toggleStyle(.checkbox).disabled(busy)
            }
            HStack {
                FerroSecondaryButton(title: "Edit draft", palette: palette, isDisabled: busy) {
                    consent = nil
                    snapshot = nil
                    notice = ""
                }
                Spacer()
                if let review = frozen.review, let registry {
                    FerroPrimaryButton(title: "Submit for review", palette: palette,
                                       isDisabled: consent != review, isLoading: busy) {
                        send(review, title: frozen.title, registry: registry)
                    }
                } else {
                    FerroPrimaryButton(title: frozen.export.style == nil ? "Save file…" : "Save both files…", palette: palette) {
                        save(frozen.export)
                    }
                }
            }
        }
    }

    private func contents(_ title: String, _ json: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: title).font(.headline).textSelection(.enabled)
            Text(verbatim: json).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func leftOut(_ omissions: [ThemeOmission]) -> some View {
        // Nobody chose the starting values, so they come last.
        let chosen = omissions.filter { $0.reason != .startingValue } + omissions.filter { $0.reason == .startingValue }
        return VStack(alignment: .leading, spacing: 10) {
            Text("Not in this theme").font(.headline)
            ForEach(chosen, id: \.text) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: item.names.joined(separator: ", ")).font(.callout)
                    Text(verbatim: "\(item.variants.map(\.label).joined(separator: ", ")): \(item.reason.text)")
                        .font(.caption).foregroundStyle(Color(rgb: palette.textSecondary))
                }
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func openTheme() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Open a .ferro-theme.json file to replace this draft. Its style file opens too when it is in the same folder."
        guard panel.runModal() == .OK, let file = panel.url else { return }
        do {
            let package = try PortableTheme(file: file)
            let neighbour = PortableStyle.location(beside: file)
            var style: PortableStyle?
            var problem = ""
            if FileManager.default.fileExists(atPath: neighbour.path) {
                do { style = try PortableStyle(file: neighbour, for: package) } catch {
                    problem = "\(neighbour.lastPathComponent) was not opened. \((error as? ThemeIssue)?.localizedDescription ?? "It is not a style file.")"
                }
            }
            let next = ThemeDraft(importing: package, style: style)
            guard let first = ThemeVariant.allCases.first(where: { next.bases[$0] != nil }) else { return }
            draft = next
            editMode = first
            field = "accent"
            submitting = false
            summary = ""
            license = nil
            consent = nil
            notice = problem
        } catch {
            notice = (error as? ThemeIssue)?.localizedDescription ?? "Could not read a portable theme from this file."
        }
    }

    private func save(_ export: ThemeExport) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = export.package.filename
        if export.style != nil { panel.message = "The style file is saved beside the theme." }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let neighbour = PortableStyle.location(beside: url)
        let isTaken = FileManager.default.fileExists(atPath: neighbour.path)
        // The save panel only asks about the theme file.
        if isTaken, export.style != nil, !confirmReplacing(neighbour) { return }
        do {
            try export.write(to: url)
            if export.style != nil {
                notice = "Saved \(url.lastPathComponent) and \(neighbour.lastPathComponent)."
            } else {
                notice = "Saved \(url.lastPathComponent)."
                    + (isTaken ? " This theme has no style, but an older \(neighbour.lastPathComponent) is still beside it." : "")
            }
        } catch { notice = error.localizedDescription }
    }

    private func confirmReplacing(_ file: URL) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Replace “\(file.lastPathComponent)”?"
        alert.informativeText = "A style file with this name is already in the folder."
        alert.addButton(withTitle: "Replace")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func send(_ review: ThemeReview, title: String, registry: ThemeRegistry) {
        guard consent == review, !busy else { return }
        busy = true
        let approved = consent
        consent = nil
        Task {
            defer { busy = false }
            do {
                let receipt = try await registry.submit(review, confirmed: approved)
                snapshot = nil
                submitting = false
                license = nil
                remember(LastReview(destination: review.destination, title: title, receipt: receipt))
            } catch { notice = error.localizedDescription }
        }
    }

    private func status(_ record: LastReview, registry: ThemeRegistry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Last submission").font(.headline)
                Spacer()
                FerroSecondaryButton(title: "Check status", palette: palette, isDisabled: busy) {
                    busy = true
                    Task {
                        defer { busy = false }
                        do {
                            let receipt = try await registry.status(id: record.receipt.id)
                            remember(LastReview(destination: record.destination, title: record.title, receipt: receipt))
                        } catch { notice = error.localizedDescription }
                    }
                }
            }
            Text("\(record.title) · \(record.receipt.status.label)")
            if let feedback = record.receipt.feedback {
                Text(verbatim: feedback).font(.callout).textSelection(.enabled)
            }
        }
    }

    private func remember(_ record: LastReview) {
        latest = record
        notice = ""
        do {
            try JSONEncoder().encode(record).write(to: history, options: .atomic)
        } catch { notice = "Could not save the receipt locally." }
    }
}
