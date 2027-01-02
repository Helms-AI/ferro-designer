import Foundation

public enum SiteStarterKind: String, CaseIterable, Sendable {
    /// Scroll-driven motion in HTML and CSS.
    case story
    /// The same, with a WebGPU scene behind the page.
    case scene
    /// One screen of an app: a window with a list, a detail panel and a status line.
    case app
}

/// The files of a new website: working parts and the brand's values, with no finished look.
public struct SiteStarter: Sendable {
    public let title: String
    public let slug: String
    public let kind: SiteStarterKind
    public let designSystem: DesignSystemModel
    public let sources: [String]
    public let brand: BrandKit?

    public init(title: String, slug: String, kind: SiteStarterKind, designSystem: DesignSystemModel, sources: [String], brand: BrandKit? = nil) {
        self.title = title
        self.slug = slug
        self.kind = kind
        self.designSystem = designSystem
        self.sources = sources
        self.brand = brand
    }

    public static func slug(_ title: String) -> String {
        let plain = title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        let words = plain.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        return String(words.joined(separator: "-").prefix(60))
    }

    public var files: [String: String] {
        var files = shared
        files.merge(kind == .app ? appFiles : siteFiles) { _, own in own }
        for ground in [BrandGround.light, .dark] { files["public/brand/symbol-\(ground.rawValue).svg"] = markFile(.symbol, on: ground) }
        return files
    }

    private var shared: [String: String] {
        [
            "package.json": manifest, "src/tokens.css": tokens, "src/base.css": Self.base,
            "src/fonts.ts": fonts.map { "import '\($0.file)';\n" }.joined(), "public/favicon.svg": favicon
        ]
    }

    private var appFiles: [String: String] {
        [
            "index.html": appPage, "SITE.md": appNotes, "src/main.ts": Self.appMain, "src/app.css": Self.appStyle, "vite.config.ts": Self.appBundler,
            "tsconfig.json": Self.compiler.replacingOccurrences(of: "\"docs-pages.ts\", ", with: ""), ".gitignore": "node_modules\ndist\n.DS_Store\n"
        ]
    }

    private var siteFiles: [String: String] {
        var files = [
            "tsconfig.json": Self.compiler, ".gitignore": "node_modules\ndist\n.DS_Store\n# Written from content/docs\n/docs\n/public/docs\n",
            "index.html": page, "SITE.md": notes, "src/main.ts": main,
            "src/motion.ts": Self.motion,
            "content/docs/nav.json": "[\n  { \"title\": \"Start\", \"pages\": [\"install\"] }\n]\n",
            "content/docs/install.md": "# Install\n\nHow to get \(title) and check that it works.\n\n## Before you start\n\nSay what the reader needs. Give each system its own one-line command, and run every command before you publish it.\n"
        ]
        files.merge(Self.docsFiles) { own, _ in own }
        if kind == .scene { files["src/stage.ts"] = Self.stage }
        return files
    }

    private var manifest: String {
        let scene = kind == .scene ? ",\n  \"dependencies\": { \"three\": \"^0.188.0\" }" : ""
        let packages = fonts.map { "\"\($0.package)\": \"^6.0.1\", " }.joined()
        let types = kind == .scene ? "\"@types/three\": \"^0.188.0\", " : ""
        return """
        {
          "name": "\(slug)",
          "private": true,
          "version": "0.1.0",
          "type": "module",
          "scripts": { "dev": "vite", "build": "tsc && vite build", "preview": "vite preview" },
          "devDependencies": { \(packages)\(types)"@types/node": "^26.6.12", \(kind == .app ? "" : "\"marked\": \"^18.4.5\", ")"typescript": "^7.1.0", "vite": "^8.4.0" }\(scene)
        }

        """
    }

    /// Fonts of the design system that have a package. Others need one added by hand.
    private var fonts: [(package: String, file: String)] {
        let known = ["Syne": ("@fontsource/syne", "700"), "IBM Plex Mono": ("@fontsource/ibm-plex-mono", "400")]
        return known.keys.sorted().compactMap { family in
            guard tokens.contains(family), let (package, weight) = known[family] else { return nil }
            return (package, "\(package)/\(weight).css")
        }
    }

    /// The brand's own chosen mark for this site, as an SVG file. A family's mark goes only on the family's own site.
    private func markFile(_ role: BrandMarkRole, on ground: BrandGround) -> String? {
        guard let brand else { return nil }
        let product = brand.products.first { Self.slug($0).replacingOccurrences(of: "-", with: "") == slug.replacingOccurrences(of: "-", with: "") }
        guard product != nil || Self.slug(brand.name) == slug else { return nil }
        return brand.mark(role, on: ground, product: product)?.svg.map { $0 + "\n" }
    }

    var logoNote: String {
        markFile(.appIcon, on: .any) == nil
            ? "`public/favicon.svg`: a plain stand-in, because the brand has no logo for \(title). Draw one with `brand_mark_save`, then replace this file."
            : "`public/favicon.svg` and `public/brand/`: the brand's own logo, for light and dark backgrounds."
    }

    /// The app icon. Without one, a plain stand-in that SITE.md points out.
    private var favicon: String {
        markFile(.appIcon, on: .any) ?? "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 64 64\"><rect width=\"64\" height=\"64\" rx=\"10\" fill=\"#0b0d12\"/><path d=\"M18 46V18h28v10H29v18z\" fill=\"#f1f5f9\"/></svg>\n"
    }

    private var page: String {
        let name = Self.escaped(title)
        let canvas = kind == .scene ? "\n    <canvas id=\"stage\" aria-hidden=\"true\"></canvas>" : ""
        return """
        <!doctype html>
        <html lang="en">
          <head>
            <meta charset="utf-8" />
            <meta name="viewport" content="width=device-width, initial-scale=1" />
            <meta name="application-name" content="\(name)" />
            <title>\(name)</title>
            <link rel="icon" href="/favicon.svg" type="image/svg+xml" />
            <script type="module" src="/src/main.ts"></script>
          </head>
          <body>\(canvas)
            <main>
              <section data-scene><h1>\(name)</h1><p><a href="docs/">Docs</a></p></section>
            </main>
          </body>
        </html>

        """
    }

    private var main: String {
        let scene = kind == .scene ? """
        import { startStage } from './stage';

        const canvas = document.querySelector<HTMLCanvasElement>('#stage');
        if (canvas) startStage(canvas).catch((error: unknown) => {
          canvas.hidden = true;
          console.error('The 3D scene did not start', error);
        });

        """ : ""
        return """
        import './fonts';
        import './tokens.css';
        import './base.css';
        import { startCopy } from './copy';
        import { startInstall } from './install';
        import { startMotion } from './motion';
        \(scene)
        startMotion();
        startCopy();
        startInstall();

        """
    }

    private var tokens: String {
        let isLight = designSystem.defaultTheme.lowercased().contains("light")
        return """
        /* From the design system "\(designSystem.name.replacingOccurrences(of: "*/", with: ""))" in Ferro Designer. Change values there, not here. */
        \(designSystem.cssBlock(selector: ":root, [data-theme=\"\(isLight ? "light" : "dark")\"]", lightMode: isLight))

        \(designSystem.cssBlock(selector: "[data-theme=\"\(isLight ? "dark" : "light")\"]", lightMode: !isLight))

        """
    }

    private var notes: String {
        """
        # \(title)

        ## Parts
        - `src/tokens.css`: the brand's values. Use these variables for colour, type, space, radius and motion. `data-theme="light"` or `"dark"` on a section gives that section the other colour mode.
        - `src/motion.ts`: every `[data-scene]` gets `--progress` from 0 to 1 as it crosses the screen, and `--pin` while a tall scene holds its `[data-pin]` child. `[data-reveal]` gets `data-seen` once it is visible. The page gets `--scroll`, `--pointer-x` and `--pointer-y`, each only if a style reads it when the page starts.
        \(kind == .scene ? "- `src/stage.ts`: a WebGPU scene that falls back to WebGL 2. Build the scene in `compose`.\n" : "")
        - `content/docs/*.md`: the documentation. Each file starts with `# Title`, an empty line and one summary line. `content/docs/nav.json` puts the files in groups. Link to another page by its name, such as `[Install](install#linux)`. The build fails on a link to a missing page.
        - `src/copy.ts`: a `[data-copy]` button copies the code beside it. `src/install.ts`: `[data-install]` shows the visitor's own system first.

        - \(logoNote)

        ## Before you start
        - Install a package for each font in `src/tokens.css`. The family name must match, or the page falls back without an error.
        - On phones, give the scene its own place above the words. A fixed scene covers them.

        ## Before it is done
        - Every claim comes from a source: \(sources.isEmpty ? "the client's brief" : sources.joined(separator: ", ")). `repo_brief` names the file and line.
        - The page reads well with reduced motion, and without the 3D scene.
        - Motion that starts by itself and lasts more than 5 seconds has a pause button.
        - It has an installation line for each system, run and working, real screenshots with no private data, and documentation for each thing the product does.
        - `app_accessibility` shows no AA or AAA issues at 1920, 1440, 1024 by 768, 820 and 390 pixels, on the front page and on a documentation page.
        - `app_diagnostics` shows no problems, no `cut_off_words` at 390 pixels wide, and close to 60 frames a second.
        - `app_capture` looks right at 1920, 1440, 1024 by 768, 820 and 390 pixels, from top to bottom, and with `motion` set to `reduced`.

        """
    }

    static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static let compiler = """
    {
      "compilerOptions": {
        "target": "ES2022", "module": "ESNext", "moduleResolution": "bundler", "lib": ["ES2022", "DOM", "DOM.Iterable"],
        "types": ["vite/client", "node"], "strict": true, "noUncheckedIndexedAccess": true, "noImplicitOverride": true, "noEmit": true, "skipLibCheck": true
      },
      "include": ["src", "docs-pages.ts", "vite.config.ts"]
    }

    """

    private static let base = """
    *, *::before, *::after { box-sizing: border-box; }
    * { margin: 0; }
    html { -webkit-text-size-adjust: 100%; }
    body { background: var(--color-canvas); color: var(--color-text-primary, var(--color-ink, CanvasText)); font-family: var(--font-sans); line-height: 1.5; -webkit-font-smoothing: antialiased; }
    img, svg, video, canvas { display: block; max-width: 100%; }
    h1, h2, h3 { text-wrap: balance; }
    p { text-wrap: pretty; }
    :focus-visible { outline: 2px solid currentColor; outline-offset: 3px; }
    #stage { position: fixed; inset: 0; width: 100%; height: 100%; z-index: -1; }
    [data-pin] { position: sticky; top: 0; height: 100vh; height: 100svh; }
    @media (prefers-reduced-motion: reduce) {
      *, *::before, *::after { animation-duration: 0.01ms !important; animation-iteration-count: 1 !important; transition: none !important; }
    }

    """

    static let motion = """
    const clamp = (value: number): number => Math.min(1, Math.max(0, value));

    export const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)');

    export interface MotionState {
      /** Position on the page, from 0 to 1. */
      scroll: number;
      /** Pointer position, from -1 to 1. Zero with reduced motion. */
      pointerX: number;
      pointerY: number;
    }

    export const motion: MotionState = { scroll: 0, pointerX: 0, pointerY: 0 };

    /** Gives CSS the scroll and pointer position. Call it once. */
    export function startMotion(): void {
      const root = document.documentElement;
      const scenes = [...document.querySelectorAll<HTMLElement>('[data-scene]')];
      let queued = false;
      const last = new Map<string, string>();
      /** A value on the root restyles the whole page, so it is written only if a style reads it, and only when it changes. */
      const isRead = (name: string): boolean => [...document.styleSheets].some(sheet => {
        try { return [...sheet.cssRules].some(rule => rule.cssText.includes(`var(${name}`)); } catch { return false; }
      }) || document.querySelector(`[style*="var(${name}"]`) !== null;
      const read = new Map(['--scroll', '--pointer-x', '--pointer-y'].map(name => [name, isRead(name)]));
      const tell = (name: string, value: string): void => {
        if (!read.get(name) || last.get(name) === value) return;
        last.set(name, value);
        root.style.setProperty(name, value);
      };

      const update = (): void => {
        queued = false;
        motion.scroll = clamp(scrollY / Math.max(1, root.scrollHeight - innerHeight));
        const boxes = scenes.map(scene => scene.getBoundingClientRect());
        tell('--scroll', motion.scroll.toFixed(4));
        tell('--pointer-x', motion.pointerX.toFixed(3));
        tell('--pointer-y', motion.pointerY.toFixed(3));
        scenes.forEach((scene, index) => {
          const box = boxes[index];
          if (!box) return;
          scene.style.setProperty('--progress', clamp((innerHeight - box.top) / (innerHeight + box.height)).toFixed(4));
          scene.style.setProperty('--pin', clamp(-box.top / Math.max(1, box.height - innerHeight)).toFixed(4));
        });
      };
      const queue = (): void => {
        if (!queued) { queued = true; requestAnimationFrame(update); }
      };

      addEventListener('scroll', queue, { passive: true });
      addEventListener('resize', queue);
      addEventListener('pointermove', event => {
        if (reducedMotion.matches) return;
        motion.pointerX = (event.clientX / innerWidth) * 2 - 1;
        motion.pointerY = (event.clientY / innerHeight) * 2 - 1;
        queue();
      }, { passive: true });
      new ResizeObserver(queue).observe(document.body);

      const seen = new IntersectionObserver(entries => {
        for (const entry of entries) if (entry.isIntersecting) {
          entry.target.setAttribute('data-seen', '');
          seen.unobserve(entry.target);
        }
      }, { threshold: 0.2 });
      document.querySelectorAll('[data-reveal]').forEach(element => seen.observe(element));
      update();
    }

    """

    private static let stage = """
    import * as THREE from 'three/webgpu';
    import { motion, reducedMotion } from './motion';

    /** Draws one moment. `time` is in seconds. */
    type Draw = (time: number) => void;

    /** Build the scene here: meshes, materials, lights and how they answer to `motion`. */
    function compose(scene: THREE.Scene, camera: THREE.PerspectiveCamera): Draw {
      camera.position.set(0, 0, 6);
      scene.add(new THREE.HemisphereLight(0xffffff, 0x202020, 2));
      return () => { camera.position.y = -motion.scroll * 2; };
    }

    /** Runs the scene on WebGPU, or on WebGL 2 where WebGPU is missing. */
    export async function startStage(canvas: HTMLCanvasElement): Promise<void> {
      const renderer = new THREE.WebGPURenderer({ canvas, antialias: true, alpha: true });
      await renderer.init();
      const scene = new THREE.Scene();
      const camera = new THREE.PerspectiveCamera(40, 1, 0.1, 100);
      const draw = compose(scene, camera);

      const resize = (): void => {
        renderer.setPixelRatio(Math.min(devicePixelRatio, 2));
        renderer.setSize(innerWidth, innerHeight, false);
        camera.aspect = innerWidth / innerHeight;
        camera.updateProjectionMatrix();
      };
      const render = (time: number): void => { draw(time / 1000); renderer.render(scene, camera); };
      // Frames still to draw with reduced motion. The scene then moves only when the reader scrolls.
      let due = 3;
      const wake = (): void => { due = 3; };
      // The renderer updates its camera only inside its own loop, so the loop also runs with reduced motion.
      const run = (): void => {
        wake();
        void renderer.setAnimationLoop(document.hidden ? null : (time: number) => {
          if (!reducedMotion.matches) render(time);
          else if (due > 0) { due--; render(0); }
        });
      };

      resize();
      addEventListener('resize', () => { resize(); wake(); });
      addEventListener('scroll', wake, { passive: true });
      document.addEventListener('visibilitychange', run);
      reducedMotion.addEventListener('change', run);
      run();
    }

    """
}
