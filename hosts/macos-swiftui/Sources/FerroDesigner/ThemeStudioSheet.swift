import AppKit
import SwiftUI
import FerroDesignerKit

/// Edits are local to this sheet. Review freezes the exact bytes and destination.
struct ThemeStudioSheet: View {
    private struct Snapshot {
        let package: PortableTheme
        let review: ThemeReview?
        let license: ThemeLicense?
        let title: String
        let omissions: [ThemeOmission]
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
        .frame(width: 630, height: 620)
        .foregroundStyle(Color(rgb: palette.textPrimary))
        .background(Color(rgb: palette.bgCanvas))
        .tint(Color(rgb: palette.accent))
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
        return Snapshot(package: package, review: review, license: license, title: "\(draft.name) \(draft.version)",
                        omissions: export.omissions)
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
                             : "From \(system.name). Draft edits stay here. Only selected theme values leave this system.")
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
                    if !draft.bases.isEmpty { editValue }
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
                    Text("Review the exact JSON before continuing.").font(.callout)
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
                }.frame(width: 230)
            }
        }
    }

    private var editValue: some View {
        let binding = Binding<String>(
            get: { draft.edits[editMode]?[field] ?? "" },
            set: { draft.edits[editMode, default: [:]][field] = $0.isEmpty ? nil : $0 }
        )
        return VStack(alignment: .leading, spacing: 8) {
            Text("Override a value").font(.headline)
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Variant").font(.callout)
                    Picker("Variant", selection: $editMode) {
                        ForEach(draft.availableModes(for: system).filter { draft.bases[$0] != nil }) { mode in Text(mode.label).tag(mode) }
                    }.labelsHidden()
                }.frame(width: 138)
                VStack(alignment: .leading, spacing: 5) {
                    Text("Token").font(.callout)
                    Picker("Token", selection: $field) {
                        ForEach(PortableTheme.editableKeys, id: \.self) { key in Text(key).tag(key) }
                    }.labelsHidden()
                }.frame(width: 198)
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
            } else {
                Text(frozen.package.filename).font(.body.monospaced()).textSelection(.enabled)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(frozen.package.palettes) { preview in
                        ThemeSpecimen(palette: preview)
                    }
                    if !frozen.omissions.isEmpty { leftOut(frozen.omissions) }
                    Text(verbatim: frozen.review?.json ?? frozen.package.json)
                        .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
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
                    FerroPrimaryButton(title: "Save file…", palette: palette) { save(frozen.package) }
                }
            }
        }
    }

    private func leftOut(_ omissions: [ThemeOmission]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Not in this theme").font(.headline)
            ForEach(omissions, id: \.text) { item in
                Text(verbatim: item.text).font(.callout).foregroundStyle(Color(rgb: palette.textSecondary))
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func openTheme() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Open a .ferro-theme.json file to replace this draft."
        guard panel.runModal() == .OK, let file = panel.url else { return }
        do {
            let next = ThemeDraft(importing: try PortableTheme(file: file))
            guard let first = ThemeVariant.allCases.first(where: { next.bases[$0] != nil }) else { return }
            draft = next
            editMode = first
            field = "accent"
            submitting = false
            summary = ""
            license = nil
            consent = nil
            notice = ""
        } catch {
            notice = (error as? ThemeIssue)?.localizedDescription ?? "Could not read a portable theme from this file."
        }
    }

    private func save(_ package: PortableTheme) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = package.filename
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try package.write(to: url)
            notice = "Saved \(url.lastPathComponent) locally."
        } catch { notice = error.localizedDescription }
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
