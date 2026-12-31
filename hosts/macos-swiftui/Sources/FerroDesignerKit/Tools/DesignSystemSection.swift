import Foundation

/// Sections of the Design System studio. Raw values are the persisted navigation IDs.
public enum DesignSystemSection: Int, CaseIterable, Codable, Sendable {
    case overview = 0, colors, typography, spacing, radius, surfaces, motion
    case components = 8, assets, files, layout, interactionStates, guardrails
    case iconography, dataViz, microcopy, patterns

    /// Motion once had two IDs; 7 still resolves to it.
    public init(navigationID: Int) {
        self = navigationID == 7 ? .motion : (DesignSystemSection(rawValue: navigationID) ?? .overview)
    }

    public var slug: String {
        switch self {
        case .interactionStates: return "interaction_states"
        case .dataViz: return "dataviz"
        default: return String(describing: self)
        }
    }

    public var title: String {
        switch self {
        case .overview: return "Overview"
        case .colors: return "Colors & Tokens"
        case .typography: return "Typography"
        case .spacing: return "Spacing"
        case .radius: return "Corner Radius"
        case .surfaces: return "Surfaces & Elevation"
        case .motion: return "Motion"
        case .components: return "Components"
        case .assets: return "Assets"
        case .files: return "Files"
        case .layout: return "Layout & Density"
        case .interactionStates: return "Interaction States"
        case .guardrails: return "Guardrails & A11y"
        case .iconography: return "Iconography"
        case .dataViz: return "DataViz & Colorblind"
        case .microcopy: return "Microcopy & Voice"
        case .patterns: return "Page Patterns"
        }
    }
}
