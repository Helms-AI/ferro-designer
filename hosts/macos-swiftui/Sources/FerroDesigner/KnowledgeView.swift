import SwiftUI
import FerroDesignerKit

/// What building has taught: a searchable list of lessons, and the one that is open.
struct KnowledgeView: View {
    @Bindable var store: StudioStore
    @State private var query = ""
    @State private var kind: DesignLessonKind? = nil
    @State private var shelf = Shelf.lessons

    private enum Shelf: String, CaseIterable { case lessons = "Lessons", trials = "Trials" }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Show", selection: $shelf) { ForEach(Shelf.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 200)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(rgb: store.activePalette.bgSurface))
            Divider()
            switch shelf {
            case .lessons: lessonShelf
            case .trials: TrialShelf(store: store)
            }
        }
        .onChange(of: store.knowledgeFocus, initial: true) { _, item in
            if store.designTrials.contains(where: { $0.id == item }) { shelf = .trials } else if item != nil { shelf = .lessons }
        }
    }

    @ViewBuilder private var lessonShelf: some View {
        let p = store.activePalette
        let lessons = store.findLessons(query: query, kind: kind)
        let open = store.designLessons.first { $0.id == store.knowledgeFocus } ?? lessons.first
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                TextField("Search lessons", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Search lessons")
                Picker("Kind", selection: $kind) {
                    Text("All").tag(DesignLessonKind?.none)
                    ForEach(DesignLessonKind.allCases, id: \.self) { Text($0.title).tag(DesignLessonKind?.some($0)) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(lessons) { lesson in
                            Button { store.knowledgeFocus = lesson.id } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(lesson.title)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(Color(rgb: p.textPrimary))
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text("\(lesson.kind.title): \(lesson.surfaces.map(\.rawValue).joined(separator: ", "))")
                                        .font(.system(size: 11))
                                        .foregroundStyle(Color(rgb: p.textSecondary))
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                                .background(lesson.id == open?.id ? Color(rgb: p.bgElevated) : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        if lessons.isEmpty {
                            Text("No lesson matches.")
                                .font(.system(size: 12))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                                .padding(8)
                        }
                    }
                }
            }
            .padding(12)
            .frame(width: 312)
            .background(Color(rgb: p.bgSurface))
            Divider()
            if let open { detail(open, palette: p) } else { Spacer() }
        }
        .background(Color(rgb: p.bgCanvas))
    }

    private func detail(_ lesson: DesignLesson, palette p: ThemePalette) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(lesson.title)
                    .font(.system(size: 26, weight: .bold))
                Text(lesson.lesson)
                    .font(.system(size: 16))
                part("Why", palette: p) { Text(lesson.why) }
                if !lesson.how.isEmpty {
                    part("How", palette: p) {
                        Text(lesson.how)
                            .font(.system(size: 12.5, design: .monospaced))
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(rgb: p.bgSurface))
                            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                    }
                }
                if !lesson.evidence.isEmpty {
                    part("Seen in", palette: p) {
                        VStack(alignment: .leading, spacing: 4) { ForEach(lesson.evidence, id: \.self) { Text($0) } }
                    }
                }
            }
            .foregroundStyle(Color(rgb: p.textPrimary))
            .textSelection(.enabled)
            .frame(maxWidth: 640, alignment: .leading)
            .padding(32)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func part(_ title: String, palette p: ThemePalette, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(rgb: p.textSecondary))
            content()
                .font(.system(size: 14))
        }
    }
}
