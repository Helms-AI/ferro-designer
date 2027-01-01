import Foundation

public enum SiteStarterKind: String, CaseIterable, Sendable {
    /// Scroll-driven motion in HTML and CSS.
    case story
    /// The same, with a WebGPU scene behind the page.
    case scene
}

/// The files of a new website: working parts and the brand's values, with no finished look.
public struct SiteStarter: Sendable {
    public let title: String
    public let slug: String
    public let kind: SiteStarterKind
    public let designSystem: DesignSystemModel
    public let sources: [String]

    public init(title: String, slug: String, kind: SiteStarterKind, designSystem: DesignSystemModel, sources: [String]) {
        self.title = title
        self.slug = slug
        self.kind = kind
        self.designSystem = designSystem
        self.sources = sources
    }

    public static func slug(_ title: String) -> String {
        let plain = title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        let words = plain.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        return String(words.joined(separator: "-").prefix(60))
    }

    public var files: [String: String] {
        var files = [
            "package.json": manifest, "tsconfig.json": Self.compiler, ".gitignore": "node_modules\ndist\n.DS_Store\n",
            "index.html": page, "SITE.md": notes, "src/main.ts": main,
            "src/tokens.css": tokens, "src/base.css": Self.base, "src/motion.ts": Self.motion
        ]
        if kind == .scene { files["src/stage.ts"] = Self.stage }
        return files
    }

    private var manifest: String {
        let scene = kind == .scene ? ",\n  \"dependencies\": { \"three\": \"^0.188.0\" }" : ""
        let types = kind == .scene ? "\"@types/three\": \"^0.188.0\", " : ""
        return """
        {
          "name": "\(slug)",
          "private": true,
          "version": "0.1.0",
          "type": "module",
          "scripts": { "dev": "vite", "build": "tsc && vite build", "preview": "vite preview" },
          "devDependencies": { \(types)"typescript": "^7.1.0", "vite": "^8.4.0" }\(scene)
        }

        """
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
            <title>\(name)</title>
            <script type="module" src="/src/main.ts"></script>
          </head>
          <body>\(canvas)
            <main>
              <section data-scene><h1>\(name)</h1></section>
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
        import './tokens.css';
        import './base.css';
        import { startMotion } from './motion';
        \(scene)
        startMotion();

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
        - `src/motion.ts`: every `[data-scene]` gets `--progress` from 0 to 1 as it crosses the screen, and `--pin` while a tall scene holds its `[data-pin]` child. `[data-reveal]` gets `data-seen` once it is visible. The page gets `--scroll`, `--pointer-x` and `--pointer-y`.
        \(kind == .scene ? "- `src/stage.ts`: a WebGPU scene that falls back to WebGL 2. Build the scene in `compose`.\n" : "")
        ## Before you start
        - Install a package for each font in `src/tokens.css`. The family name must match, or the page falls back without an error.
        - On phones, give the scene its own place above the words. A fixed scene covers them.

        ## Before it is done
        - Every claim comes from a source: \(sources.isEmpty ? "the client's brief" : sources.joined(separator: ", ")). `repo_brief` names the file and line.
        - The page reads well with reduced motion, and without the 3D scene.
        - `app_diagnostics` shows no problems and close to 60 frames a second.
        - `app_capture` looks right at 1440, 820 and 390 pixels, from top to bottom.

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
        "types": ["vite/client"], "strict": true, "noUncheckedIndexedAccess": true, "noImplicitOverride": true, "noEmit": true, "skipLibCheck": true
      },
      "include": ["src"]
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
      *, *::before, *::after { animation-duration: 0.01ms !important; animation-iteration-count: 1 !important; transition-duration: 0.01ms !important; }
    }

    """

    private static let motion = """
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

      const update = (): void => {
        queued = false;
        motion.scroll = clamp(scrollY / Math.max(1, root.scrollHeight - innerHeight));
        const boxes = scenes.map(scene => scene.getBoundingClientRect());
        root.style.setProperty('--scroll', motion.scroll.toFixed(4));
        root.style.setProperty('--pointer-x', motion.pointerX.toFixed(3));
        root.style.setProperty('--pointer-y', motion.pointerY.toFixed(3));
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
      const frame = (time: number): void => { draw(time / 1000); renderer.render(scene, camera); };
      // With reduced motion the scene stands still and is drawn again only after a change of size.
      const run = (): void => {
        void renderer.setAnimationLoop(reducedMotion.matches || document.hidden ? null : frame);
        if (reducedMotion.matches) frame(0);
      };

      resize();
      addEventListener('resize', () => { resize(); if (reducedMotion.matches) frame(0); });
      document.addEventListener('visibilitychange', run);
      reducedMotion.addEventListener('change', run);
      run();
    }

    """
}
