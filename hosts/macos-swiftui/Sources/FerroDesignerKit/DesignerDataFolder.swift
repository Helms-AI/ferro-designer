import Foundation

/// Where this build keeps its data. A preview has its own folder, so it cannot open the normal app's data.
public enum DesignerDataFolder {
    public static func url(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if let chosen = environment["FERRO_DESIGNER_DATA_DIR"], !chosen.isEmpty {
            return URL(fileURLWithPath: chosen, isDirectory: true)
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return support.appendingPathComponent(BuildIdentity.dataFolder, isDirectory: true)
    }
}
