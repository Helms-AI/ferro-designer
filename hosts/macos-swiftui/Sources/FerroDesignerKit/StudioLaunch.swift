import Foundation

/// How the app opens.
public enum StudioLaunch {
    public static let backgroundKey = "FERRO_DESIGNER_BACKGROUND"

    /// A copy that only tools use can open behind the windows a person is working in.
    public static func comesToFront(environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        environment[backgroundKey] != "1"
    }
}
