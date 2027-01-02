import Foundation
import JavaScriptCore
import os

/// ferro-theme v0.7.0 supplies package validation, the resolved appearance and the optional style.
struct ThemeSnapshot: Decodable, Sendable {
    let schema_version: Int
    let contract_id: String
    let id: String
    let name: String
    let mode: ThemeVariant
    let density: SharedAppearance.Density
    let reduced_motion: Bool
    let revision: Int
    let content_revision: UInt64
    let tokens: [String: ThemeScalar]
}

enum ThemeEngine {
    // Serialize access to the compiled JS function. No instance, memory or input survives a call.
    private static let runtime = OSAllocatedUnfairLock<JSValue?>(uncheckedState: nil)
    private static let bridge = """
    bytes => {
        const module = new WebAssembly.Module(new Uint8Array(bytes));
        if (WebAssembly.Module.imports(module).length) throw Error();
        return (prefs, source, dark, contrast, reduced, revision) => {
            const api = new WebAssembly.Instance(module).exports;
            const memory = api.memory;
            const out = memory.grow(Math.ceil((24 + prefs.length + source.length) / 65536)) * 65536;
            const p = out + 24, q = p + prefs.length;
            const a = BigInt(prefs.length), b = BigInt(source.length);
            new Uint8Array(memory.buffer, p, prefs.length).set(prefs);
            new Uint8Array(memory.buffer, q, source.length).set(source);
            if (prefs.length) {
                api.resolve_theme_snapshot_json(out, p, a, a, q, b, b, +dark, +contrast, +reduced, BigInt(revision));
            } else {
                api.validated_theme_preview_json(out, q, b, b);
            }
            if (api.ferro_wasm_is_trapped() !== 0) throw Error();
            const view = new DataView(memory.buffer, out, 24);
            const start = view.getUint32(0, true), count = view.getBigUint64(8, true);
            if (count >= 16384n) throw Error();
            return Array.from(new Uint8Array(memory.buffer, start, Number(count)));
        };
    }
    """

    private static func invoke(_ source: Data, preferences: Data = Data(), dark: Bool = false,
                               contrast: Bool = false, reduced: Bool = false, revision: UInt64 = 0) throws -> Data {
        guard source.count <= PortableTheme.byteLimit, preferences.count <= PortableTheme.byteLimit else {
            throw ThemeIssue("The theme exceeds 256 KB.")
        }
        return try runtime.withLock { function in
            if function == nil, let context = JSContext() {
                function = context.evaluateScript(bridge)?.call(withArguments: [PackageResources.theme_wasm])
            }
            guard let function, function.isObject,
                  let result = function.call(withArguments: [Array(preferences), Array(source), dark, contrast, reduced, String(revision)]),
                  result.isArray, let bytes = result.toArray() as? [UInt8] else {
                throw ThemeIssue("The shared theme engine could not run.")
            }
            guard !bytes.isEmpty else {
                throw ThemeIssue("The engine rejected this theme. Check aliases and contrast in every variant.")
            }
            return Data(bytes)
        }
    }

    static func validate(_ source: Data) throws {
        _ = try invoke(source)
    }

    static func snapshot(_ preferences: SharedAppearance, source: Data, systemDark: Bool, highContrast: Bool = false,
                         reducedMotion: Bool = false, contentRevision: UInt64 = 0) throws -> ThemeSnapshot {
        let data = try invoke(source, preferences: PortableTheme.encode(preferences), dark: systemDark,
                              contrast: highContrast, reduced: reducedMotion, revision: contentRevision)
        let result = try JSONDecoder().decode(ThemeSnapshot.self, from: data)
        guard result.schema_version == 1, result.contract_id == "@ferro/theme@2",
              Set(result.tokens.keys) == Set(PortableTheme.editableKeys) else {
            throw ThemeIssue("Unsupported theme snapshot.")
        }
        return result
    }
}
