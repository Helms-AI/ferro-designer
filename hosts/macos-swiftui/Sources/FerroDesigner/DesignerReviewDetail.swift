import SwiftUI
import FerroDesignerKit

extension DesignerEvidenceReview {
    var title: String { "\(artifact ?? "Review") · \(revision)" }
    var summary: String {
        switch status {
        case "completed": return passed == true ? "Checks passed" : "Needs attention"
        case "observed": return "Window observed"
        case "incomplete": return "Partial observation"
        default: return "Unavailable"
        }
    }
}

private extension DesignerCapture {
    var label: String {
        let mode = theme.map { $0 == "current" ? "Default theme" : $0 } ?? "Window"
        return "\(width) × \(height) · \(mode)"
    }
}

struct DesignerReviewDetail: View {
    let review: DesignerEvidenceReview
    let reviews: [DesignerEvidenceReview]
    let palette: ThemePalette
    @State private var index = 0

    private var secondary: Color { Color(rgb: palette.textSecondary) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(review.title).font(.title2.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                    Text("\(review.summary) · \(review.saved.formatted(date: .abbreviated, time: .shortened))")
                        .foregroundStyle(secondary)
                }
                Spacer()
                if review.captures.count > 1 {
                    Picker("View", selection: $index) {
                        ForEach(review.captures) { item in Text(item.label).tag(item.id) }
                    }.fixedSize()
                } else if let item = review.captures.first {
                    Text(item.label).foregroundStyle(secondary)
                }
            }
            Divider()
            if review.captures.indices.contains(index) {
                let capture = review.captures[index]
                CaptureComparison(
                    review: review, capture: capture, palette: palette,
                    matches: reviews.filter { $0.captures.contains(where: capture.matches) }
                ).id(index)
            } else {
                ContentUnavailableView("Capture unavailable", systemImage: "photo",
                    description: Text(review.reason ?? "There is no saved picture for this review."))
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct CaptureComparison: View {
    let review: DesignerEvidenceReview
    let capture: DesignerCapture
    let palette: ThemePalette
    let matches: [DesignerEvidenceReview]
    @State private var comparing = false
    @State private var baselineID: String?
    @State private var pictures: DesignerPictures?
    @State private var failure: String?

    private var secondary: Color { Color(rgb: palette.textSecondary) }
    private var baseline: DesignerEvidenceReview? {
        matches.first { $0.id == (baselineID ?? review.baselineID) } ?? matches.first
    }
    private var selected: DesignerEvidenceReview? { comparing ? baseline : nil }
    private var savedDifference: Double? {
        if pictures?.difference != nil, let selected, selected.id == review.baselineID { return nil }
        return capture.savedDifference
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let baseline {
                HStack(spacing: 12) {
                    if matches.count > 1 {
                        Picker("Compare with", selection: Binding(get: { baseline.id }, set: { baselineID = $0 })) {
                            ForEach(matches) { item in
                                Text("\(item.title) · \(item.saved.formatted(date: .abbreviated, time: .standard))").tag(item.id)
                            }
                        }.frame(maxWidth: 355)
                    } else {
                        Text("Compare with \(baseline.title)").foregroundStyle(secondary).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    FerroSecondaryButton(title: comparing ? "Show one" : "Compare captures", palette: palette) {
                        comparing.toggle()
                    }.fixedSize()
                }
            } else {
                Text("No matching capture in this thread.").font(.callout).foregroundStyle(secondary)
            }
            if let pictures {
                HStack(spacing: 14) {
                    if let earlier = pictures.baseline, let selected { picture(earlier, title: selected.title) }
                    picture(pictures.current, title: review.title)
                }
                if let difference = pictures.difference {
                    let percent = difference.diffPercent.formatted(.number.precision(.fractionLength(0...2)))
                    Text(difference.changedPixels == 0 ? "No pixels changed" :
                        "\(difference.changedPixels.formatted()) pixels changed · \(percent)%")
                        .font(.headline)
                }
            } else if let failure {
                ContentUnavailableView("Capture unavailable", systemImage: "photo",
                    description: Text(failure == "Capture unavailable" ? "The saved image is missing or unreadable." : failure))
            } else {
                ProgressView("Reading capture…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if !capture.findings.isEmpty || capture.manualChecks > 0 || savedDifference != nil {
                Divider()
                ScrollView {
                    findings.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: 130)
            }
        }
        .task(id: selected?.id) {
            pictures = nil
            failure = nil
            do {
                let result = try await capture.pictures(comparing: selected?.captures.first(where: capture.matches))
                if !Task.isCancelled { pictures = result }
            } catch {
                if !Task.isCancelled { failure = error.localizedDescription }
            }
        }
    }

    private func picture(_ data: Data, title: String) -> some View {
        VStack(spacing: 8) {
            if comparing { Text(title).font(.headline).lineLimit(1).truncationMode(.middle) }
            if let image = NSImage(data: data) {
                Image(nsImage: image).resizable().scaledToFit().accessibilityLabel(title)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(rgb: palette.bgSurface), in: RoundedRectangle(cornerRadius: palette.radiusSm))
            } else {
                ContentUnavailableView("Capture unavailable", systemImage: "photo")
            }
        }.frame(maxWidth: .infinity)
    }

    private var findings: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let change = savedDifference {
                let percent = change.formatted(.number.precision(.fractionLength(0...2)))
                Text("Change from the original baseline · \(percent)%").foregroundStyle(secondary)
            }
            ForEach(Array(capture.findings.enumerated()), id: \.offset) { _, finding in
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(finding.rule) · \(finding.target)").font(.headline)
                    Text("\(finding.actual) · Expected \(finding.expected)").textSelection(.enabled)
                    Text(finding.retest).foregroundStyle(secondary)
                }
            }
            if capture.manualChecks > 0 {
                Text("Checks requiring visual review · \(capture.manualChecks)").foregroundStyle(secondary)
            }
        }
    }
}
