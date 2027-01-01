import AppKit
import WebKit

public enum PagePointerAction: String, CaseIterable, Sendable {
    case click
    case hover
}

/// The page opened again, for example because a development server saw a changed file, so the answer was lost.
public struct PageReloadedError: Error, LocalizedError, Equatable, Sendable {
    public var errorDescription: String? { "the page reloaded while it was being read; call again" }
}

/// A page that runs at any size without being on screen, so a tool can look at it and use it.
@MainActor
public protocol PageStaging: AnyObject {
    /// Shows the page as a visitor sees it who asked for reduced motion. A change loads the page again.
    var reducesMotion: Bool { get set }
    var url: URL? { get }
    /// The size of the open page, or nil when no page is open.
    var size: CGSize? { get }
    /// Opens the page, or only resizes it when it is already open and `reload` is false.
    func show(_ url: URL, size: CGSize, reload: Bool) async throws
    /// Runs the body of an async function that returns a string.
    func evaluate(_ body: String) async throws -> String
    /// What the page shows now, `width` pixels wide.
    func capture(width: Int) async throws -> CGImage
    /// `point` is in page pixels from the top left of the visible area.
    func point(_ action: PagePointerAction, at point: CGPoint) async throws
    /// Presses at `start`, moves in small steps and lets go at `end`.
    func drag(from start: CGPoint, to end: CGPoint) async throws
    func close()
}

/// Says that it is active, without taking the keyboard from the person's own window.
/// WebKit doesn't tell a page that the pointer moved when its window isn't active.
private final class StageWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}

private extension WKWebView {
    /// Keeps the page running when macOS reports its window as covered. WebKit would hide the page, slow it down and
    /// hold back pointer moves. WebKit has no public switch for this, so an older or newer one without it changes nothing.
    func ignoreCoveredWindow() {
        guard responds(to: NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")) else { return }
        setValue(false, forKey: "windowOcclusionDetectionEnabled")
    }

    /// WebKit listens for moves through the owner of its tracking area, and ignores `mouseMoved` on the view itself.
    func pointerMoved(with event: NSEvent) {
        let move = #selector(NSResponder.mouseMoved(with:))
        let owner = trackingAreas.lazy.compactMap { $0.owner as? NSObject }.first { $0 !== self && $0.responds(to: move) }
        guard let owner else { return mouseMoved(with: event) }
        owner.perform(move, with: event)
    }
}

/// Keeps a web view in a fully transparent window. A hidden window would pause animation frames.
@MainActor
public final class WebPageStage: NSObject, PageStaging {
    private var window: NSWindow?
    private var web: WKWebView?
    private var loading: CheckedContinuation<Void, any Error>?
    private var loadTimeout: Task<Void, Never>?
    private var running: [Int: CheckedContinuation<String, any Error>] = [:]
    private var lastScript = 0
    public private(set) var url: URL?
    // A normal preview follows the Mac unless reduced motion is requested.
    public var reducesMotion: Bool {
        get { motionOverride == true }
        set { motionOverride = newValue ? true : nil }
    }

    // Two reviews of the same plan must use the same media queries on different Macs.
    func setReviewMotion(reduced: Bool) {
        motionOverride = reduced
    }

    private var motionOverride: Bool? {
        didSet {
            guard motionOverride != oldValue else { return }
            if let web { install(in: web.configuration.userContentController) }
            url = nil
        }
    }
    var timeout: TimeInterval = 20

    public override init() { super.init() }

    public var size: CGSize? { web?.frame.size }

    public func show(_ url: URL, size: CGSize, reload: Bool) async throws {
        guard LocalPreviewURLPolicy.allows(url) else {
            throw StudioToolError.failed("only local pages can be opened, not \(url.absoluteString)")
        }
        guard loading == nil else { throw StudioToolError.failed("the page is still loading for another call") }
        let web = self.web ?? open(size: size)
        if web.frame.size != size {
            window?.setContentSize(size)
            web.setFrameSize(size)
        }
        guard reload || self.url != url else { return }
        self.url = nil
        // The request's cache policy covers the page only, so its pictures and scripts would come from the cache.
        await web.configuration.websiteDataStore.removeData(
            ofTypes: [WKWebsiteDataTypeMemoryCache, WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeFetchCache], modifiedSince: .distantPast)
        guard loading == nil else { throw StudioToolError.failed("the page is still loading for another call") }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            loading = continuation
            loadTimeout = Task { [weak self, timeout] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.finishLoading(.failure(StudioToolError.failed("the page at \(url.absoluteString) did not load in \(Int(timeout)) seconds")))
            }
            if url.isFileURL {
                web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
            } else {
                web.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
            }
        }
        self.url = url
    }

    public func evaluate(_ body: String) async throws -> String {
        let web = try openWeb()
        lastScript += 1
        let script = lastScript
        // WebKit can take many seconds to report a script that a reload stopped, so the reload itself ends the wait.
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, any Error>) in
            running[script] = continuation
            Task { [weak self] in
                do {
                    let value = try await web.callAsyncJavaScript(body, arguments: [:], in: nil, contentWorld: .page) as? String ?? ""
                    self?.finish(script, .success(value))
                } catch {
                    let detail = (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String
                    self?.finish(script, .failure(StudioToolError.failed("page script failed: \(detail ?? error.localizedDescription)")))
                }
            }
        }
    }

    private func finish(_ script: Int, _ result: Result<String, any Error>) {
        running.removeValue(forKey: script)?.resume(with: result)
    }

    private func stopScripts(_ error: any Error) {
        for script in running.keys { finish(script, .failure(error)) }
    }

    public func capture(width: Int) async throws -> CGImage {
        guard let web else { throw StudioToolError.failed("no page is open") }
        let configuration = WKSnapshotConfiguration()
        // The snapshot is in points, so a 2x display doubles it.
        configuration.snapshotWidth = NSNumber(value: Double(width) / Double(window?.backingScaleFactor ?? 1))
        let image = try await web.takeSnapshot(configuration: configuration)
        guard let bitmap = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw StudioToolError.failed("the page could not be captured")
        }
        return bitmap
    }

    public func point(_ action: PagePointerAction, at point: CGPoint) async throws {
        let web = try openWeb()
        try await move(to: point, in: web)
        guard action == .click else { return }
        let before = try await evaluate(PageStageScripts.releases)
        try send(.leftMouseDown, at: point, web.mouseDown)
        try send(.leftMouseUp, at: point, web.mouseUp)
        _ = try? await evaluate(PageStageScripts.noticesRelease(after: before))
    }

    /// Moves the pointer and waits until the page noticed, because a busy Mac can deliver a move late.
    /// A page that can't tell, such as one with a frame under the pointer, costs about half a second.
    private func move(to point: CGPoint, in web: WKWebView) async throws {
        for _ in 1...15 {
            try send(.mouseMoved, at: point, web.pointerMoved)
            if try await evaluate(PageStageScripts.noticesPointer(at: point)) == "yes" { return }
        }
    }

    public func drag(from start: CGPoint, to end: CGPoint) async throws {
        let web = try openWeb()
        try await move(to: start, in: web)
        let before = try await evaluate(PageStageScripts.releases)
        try send(.leftMouseDown, at: start, web.mouseDown)
        let steps = 12
        for step in 1...steps {
            // One step for each frame. WebKit joins moves that arrive faster.
            try await Task.sleep(nanoseconds: 16_000_000)
            let part = CGFloat(step) / CGFloat(steps)
            let between = CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part)
            try send(.leftMouseDragged, at: between, web.mouseDragged)
        }
        try await Task.sleep(nanoseconds: 16_000_000)
        try send(.leftMouseUp, at: end, web.mouseUp)
        _ = try? await evaluate(PageStageScripts.noticesRelease(after: before))
    }

    /// Send AppKit key events only to this offscreen WebKit window. No system-wide key injection.
    func sendReviewKey(_ key: String) throws {
        let web = try openWeb()
        guard let window, window.makeFirstResponder(web) else {
            throw StudioToolError.failed("The review window could not accept keyboard input.")
        }
        let input: (code: UInt16, characters: String)
        switch key {
        case "Tab": input = (48, "\t")
        case "Enter": input = (36, "\r")
        case "Space": input = (49, " ")
        case "Escape": input = (53, "\u{1b}")
        default: throw StudioToolError.invalidArgument(name: "key", reason: "use Tab, Enter, Space or Escape")
        }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: input.characters,
                charactersIgnoringModifiers: input.characters, isARepeat: false, keyCode: input.code
            ) else { throw StudioToolError.failed("Could not create a WebKit keyboard event.") }
            window.sendEvent(event)
        }
    }

    private func openWeb() throws -> WKWebView {
        guard let web else { throw StudioToolError.failed("no page is open") }
        return web
    }

    private func send(_ type: NSEvent.EventType, at point: CGPoint, _ deliver: (NSEvent) -> Void) throws {
        guard let web, let window, let event = NSEvent.mouseEvent(
            with: type, location: NSPoint(x: point.x, y: web.frame.height - point.y), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
            clickCount: type == .mouseMoved ? 0 : 1, pressure: type == .leftMouseDown || type == .leftMouseDragged ? 1 : 0
        ) else { throw StudioToolError.failed("the page closed while the pointer was in use") }
        deliver(event)
    }

    public func close() {
        finishLoading(.failure(StudioToolError.failed("the page was closed")))
        stopScripts(StudioToolError.failed("the page was closed"))
        web?.stopLoading()
        web?.navigationDelegate = nil
        window?.orderOut(nil)
        window?.contentView = nil
        window = nil
        web = nil
        url = nil
    }

    private func install(in content: WKUserContentController) {
        content.removeAllUserScripts()
        var scripts = [PageStageScripts.recorder]
        if let motionOverride { scripts.append(PageStageScripts.motion(reduced: motionOverride)) }
        for source in scripts {
            content.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
        }
    }

    private func open(size: CGSize) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        install(in: configuration.userContentController)
        let frame = NSRect(origin: .zero, size: size)
        let web = WKWebView(frame: frame, configuration: configuration)
        web.navigationDelegate = self
        web.ignoreCoveredWindow()
        let window = StageWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = web
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.acceptsMouseMovedEvents = true
        window.isExcludedFromWindowsMenu = true
        window.setAccessibilityElement(false)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        // In front, so that no other window covers it. WebKit slows a covered page down.
        window.level = .floating
        window.orderFrontRegardless()
        self.window = window
        self.web = web
        return web
    }

    private func finishLoading(_ result: Result<Void, any Error>) {
        loadTimeout?.cancel()
        loadTimeout = nil
        loading?.resume(with: result)
        loading = nil
    }
}

extension WebPageStage: WKNavigationDelegate {
    public func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { stopScripts(PageReloadedError()) }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finishLoading(.success(())) }

    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        finishLoading(.failure(StudioToolError.failed("the page did not load: \(error.localizedDescription)")))
    }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        finishLoading(.failure(StudioToolError.failed("the page did not load: \(error.localizedDescription)")))
    }

    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        close()
    }

    public func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let target = navigationAction.request.url else { return .cancel }
        return target.scheme == "about" || LocalPreviewURLPolicy.allows(target) ? .allow : .cancel
    }
}

public enum PageStageScripts {
    /// Apply the requested preference to both scripts and styles before rendering.
    static func motion(reduced: Bool) -> String {
        let always = "(min-width: 0px)"
        let never = "(max-width: 0px)"
        return """
        (() => {
          const resolveMotion = text => text.replace(/\\(\\s*prefers-reduced-motion\\s*(:\\s*reduce\\s*)?\\)/g, '\(reduced ? always : never)').replace(/\\(\\s*prefers-reduced-motion\\s*:\\s*no-preference\\s*\\)/g, '\(reduced ? never : always)');
          const ask = window.matchMedia.bind(window);
          window.matchMedia = query => ask(resolveMotion(String(query)));
          const visit = rules => {
            for (const rule of rules) {
              if (rule.media && rule.media.mediaText.includes('prefers-reduced-motion')) rule.media.mediaText = resolveMotion(rule.media.mediaText);
              if (rule.styleSheet) { try { visit(rule.styleSheet.cssRules); } catch {} }
              if (rule.cssRules) visit(rule.cssRules);
            }
          };
          const all = () => { for (const sheet of document.styleSheets) { try { visit(sheet.cssRules); } catch {} } };
          new MutationObserver(all).observe(document, { childList: true, subtree: true, characterData: true });
          addEventListener('load', all, true);
          addEventListener('DOMContentLoaded', all);
        })();
        """
    }

    /// Runs before the page's own scripts and keeps what went wrong.
    /// Says "yes" as soon as the page has seen the pointer at `point`, or "no" after 32 milliseconds.
    static func noticesPointer(at point: CGPoint) -> String {
        """
        const there = () => { const at = window.__ferroStage?.pointer; return at && Math.abs(at[0] - \(Double(point.x))) <= 1 && Math.abs(at[1] - \(Double(point.y))) <= 1; };
        for (let turn = 0; turn < 8 && !there(); turn++) await new Promise(done => setTimeout(done, 4));
        return there() ? 'yes' : 'no';
        """
    }

    /// How often the page has seen the button go up.
    static let releases = "return String(window.__ferroStage?.releases ?? 0)"

    /// Waits until the page has seen another release, for half a second at most. A click can also open another page,
    /// which ends this script early.
    static func noticesRelease(after before: String) -> String {
        """
        const end = performance.now() + 500;
        while ((window.__ferroStage?.releases ?? 0) <= \(Int(before) ?? 0) && performance.now() < end) await new Promise(done => setTimeout(done, 4));
        return 'ok';
        """
    }

    static let recorder = """
    (() => {
      if (window.__ferroStage) return;
      const stage = window.__ferroStage = { problems: [], gpuDevices: 0, pointer: null, releases: 0 };
      addEventListener('pointermove', e => { stage.pointer = [e.clientX, e.clientY]; }, { capture: true, passive: true });
      for (const end of ['pointerup', 'pointercancel']) addEventListener(end, () => { stage.releases++; }, { capture: true, passive: true });
      const add = (kind, text) => {
        text = String(text).slice(0, 600);
        const last = stage.problems.find(p => p.kind === kind && p.text === text);
        if (last) { last.count++; return; }
        if (stage.problems.length < 100) stage.problems.push({ kind, text, count: 1 });
      };
      const show = v => v instanceof Error ? (v.stack ? v.message + ' ' + v.stack.split('\\n')[0] : v.message)
        : typeof v === 'object' && v ? (() => { try { return JSON.stringify(v); } catch { return String(v); } })() : String(v);
      for (const level of ['error', 'warn']) {
        const original = console[level];
        console[level] = (...args) => { add(level === 'warn' ? 'warning' : 'error', args.map(show).join(' ')); original.apply(console, args); };
      }
      addEventListener('error', e => {
        if (e.target && e.target !== window) add('request', 'could not load ' + (e.target.src || e.target.href || e.target.tagName));
        else add('error', e.message + (e.filename ? ' (' + e.filename + ':' + e.lineno + ')' : ''));
      }, true);
      addEventListener('unhandledrejection', e => add('error', 'unhandled rejection: ' + show(e.reason)));
      const load = window.fetch;
      window.fetch = async (...args) => {
        const name = args[0] && args[0].url || args[0];
        try {
          const reply = await load(...args);
          if (!reply.ok) add('request', reply.status + ' ' + name);
          return reply;
        } catch (e) { add('request', 'could not load ' + name + ': ' + show(e)); throw e; }
      };
      if (window.GPUAdapter) {
        const request = GPUAdapter.prototype.requestDevice;
        GPUAdapter.prototype.requestDevice = async function (...args) {
          const device = await request.apply(this, args);
          stage.gpuDevices++;
          device.addEventListener('uncapturederror', e => add('gpu', e.error.message));
          device.lost.then(i => { if (i.reason !== 'destroyed') add('gpu', 'device lost: ' + i.message); });
          return device;
        };
      }
    })();
    """

    /// Waits until the page has the size of its window and has drawn it, for 2 seconds at most.
    /// The window changes at once, but WebKit lays the page out a moment later, in another process.
    static func sized(to size: CGSize) -> String {
        """
        const frame = () => new Promise(done => { const late = setTimeout(done, 100); requestAnimationFrame(() => { clearTimeout(late); done(); }); });
        const end = performance.now() + 2000;
        while ((innerWidth !== \(Int(size.width)) || innerHeight !== \(Int(size.height))) && performance.now() < end) await frame();
        await frame(); await frame();
        return 'ok';
        """
    }

    static let settle = """
    await Promise.race([document.fonts.ready, new Promise(r => setTimeout(r, 3000))]);
    return 'ok';
    """

    /// Returns {"y", "height", "visible"} after the move.
    /// Frames a page must draw in `seconds` for its animation to have caught up. Two thirds of a 60 Hz screen.
    static func neededFrames(_ seconds: TimeInterval) -> Int { Int((seconds * 40).rounded(.up)) }

    /// Waits for `seconds` and for enough drawn frames, for 5 seconds longer at most. Returns the number of frames.
    static func draw(for seconds: TimeInterval) -> String {
        """
        const needed = \(neededFrames(seconds)), least = \(seconds * 1000), start = performance.now();
        let drawn = 0;
        await new Promise((done) => {
          const limit = setTimeout(done, least + 5000);
          const step = () => {
            drawn += 1;
            if (drawn >= needed && performance.now() - start >= least) { clearTimeout(limit); done(); } else requestAnimationFrame(step);
          };
          requestAnimationFrame(step);
        });
        return String(drawn);
        """
    }

    static func scroll(to position: PageScrollPosition) -> String {
        let top: String
        switch position {
        case .pixels(let value): top = "\(value)"
        case .fraction(let value): top = "max * \(value)"
        case .selector(let selector):
            top = "(() => { const e = document.querySelector(\(quoted(selector))); if (!e) throw new Error('no element matches the selector'); const r = e.getBoundingClientRect(); return r.top + scrollY - Math.max(0, (innerHeight - r.height) / 2); })()"
        }
        return """
        const root = document.scrollingElement || document.documentElement;
        const max = Math.max(0, root.scrollHeight - innerHeight);
        window.scrollTo({ top: Math.min(max, Math.max(0, \(top))), behavior: 'instant' });
        return JSON.stringify({ y: Math.round(scrollY), height: root.scrollHeight, visible: innerHeight });
        """
    }

    /// Returns {"x", "y"}: the middle of the element, scrolled into view.
    static func center(of selector: String) -> String {
        """
        const e = document.querySelector(\(quoted(selector)));
        if (!e) throw new Error('no element matches the selector');
        const seen = r => r.top >= 0 && r.bottom <= innerHeight;
        if (!seen(e.getBoundingClientRect())) e.scrollIntoView({ block: 'center', behavior: 'instant' });
        const r = e.getBoundingClientRect();
        if (!r.width || !r.height) throw new Error('the element has no size');
        return JSON.stringify({ x: r.left + r.width / 2, y: r.top + r.height / 2 });
        """
    }

    /// The names of the elements that match, and which of them is chosen now.
    static func choices(_ selector: String) -> String {
        """
        const all = [...document.querySelectorAll(\(quoted(selector)))];
        const name = e => (e.getAttribute('aria-label') || (e.labels && e.labels[0] && e.labels[0].textContent) || e.textContent || e.value || '').trim().replace(/\\s+/g, ' ').slice(0, 60);
        const chosen = all.findIndex(e => e.checked || ['aria-checked', 'aria-pressed', 'aria-selected'].some(a => e.getAttribute(a) === 'true'));
        return JSON.stringify({ names: all.map((e, i) => name(e) || 'choice ' + (i + 1)), chosen });
        """
    }

    static func choose(_ index: Int, of selector: String) -> String {
        """
        const e = document.querySelectorAll(\(quoted(selector)))[\(index)];
        if (!e) throw new Error('the choices changed during the audit');
        e.click();
        return 'ok';
        """
    }

    static func type(_ text: String, into selector: String) -> String {
        """
        const e = document.querySelector(\(quoted(selector)));
        if (!e) throw new Error('no element matches the selector');
        e.focus();
        if (e.isContentEditable) e.textContent = \(quoted(text));
        else {
          const kind = e instanceof HTMLTextAreaElement ? HTMLTextAreaElement : e instanceof HTMLSelectElement ? HTMLSelectElement : e instanceof HTMLInputElement ? HTMLInputElement : null;
          if (!kind) throw new Error('the element does not take text');
          Object.getOwnPropertyDescriptor(kind.prototype, 'value').set.call(e, \(quoted(text)));
        }
        e.dispatchEvent(new Event('input', { bubbles: true }));
        e.dispatchEvent(new Event('change', { bubbles: true }));
        return 'ok';
        """
    }

    /// Presses a key on the element, or on the one that has focus. A browser ignores the default action
    /// of a key that a script sends, so this does it for sliders, choices, buttons and links.
    static func press(_ key: String, on selector: String?) -> String {
        """
        const selector = \(selector.map(quoted) ?? "null"), name = \(quoted(key));
        if (selector) {
          const e = document.querySelector(selector);
          if (!e) throw new Error('no element matches the selector');
          e.focus();
          if (document.activeElement !== e) throw new Error('the element cannot take focus, so it gets no keys');
        }
        const target = document.activeElement || document.body, key = name === 'Space' ? ' ' : name;
        const send = type => target.dispatchEvent(new KeyboardEvent(type, { key, bubbles: true, cancelable: true }));
        const tell = e => { for (const type of ['input', 'change']) e.dispatchEvent(new Event(type, { bubbles: true })); };
        const act = () => {
          const kind = target instanceof HTMLInputElement ? target.type : '';
          const step = { ArrowRight: 1, ArrowUp: 1, ArrowLeft: -1, ArrowDown: -1 }[key];
          if (kind === 'range') {
            const before = target.value, tenth = (Number(target.max || 100) - Number(target.min || 0)) / 10;
            if (step > 0) target.stepUp(); else if (step < 0) target.stepDown();
            else if (key === 'Home') target.value = target.min || 0;
            else if (key === 'End') target.value = target.max || 100;
            else if (key === 'PageUp') target.value = Number(before) + tenth;
            else if (key === 'PageDown') target.value = Number(before) - tenth;
            if (target.value !== before) tell(target);
          } else if (kind === 'radio' && step) {
            const all = [...document.querySelectorAll('input[type=radio]')].filter(e => e.name === target.name && e.form === target.form && !e.disabled);
            const forward = key === 'ArrowRight' || key === 'ArrowDown' ? 1 : -1;
            const next = all[(all.indexOf(target) + forward + all.length) % all.length];
            if (next && next !== target) { next.focus(); next.click(); }
          } else if (target.matches('button, summary, input[type=button], input[type=submit], input[type=reset]')) {
            if (key === 'Enter' || key === ' ') target.click();
          } else if (key === 'Enter' && target.matches('a[href]')) target.click();
          else if (key === ' ' && (kind === 'checkbox' || kind === 'radio')) target.click();
        };
        if (send('keydown')) act();
        send('keyup');
        return 'ok';
        """
    }

    static let diagnostics = """
    const stage = window.__ferroStage || { problems: [], gpuDevices: 0 };
    const gaps = await new Promise(done => {
      const gaps = []; let last = performance.now(); const end = last + 1000;
      const tick = now => { gaps.push(now - last); last = now; now < end ? requestAnimationFrame(tick) : done(gaps.slice(1)); };
      requestAnimationFrame(tick);
      setTimeout(() => done(gaps.slice(1)), 2500);
    });
    const sorted = [...gaps].sort((a, b) => a - b), total = gaps.reduce((a, b) => a + b, 0);
    const files = performance.getEntriesByType('resource').map(r => ({ url: r.name, bytes: r.transferSize || r.encodedBodySize || 0 }));
    const nav = performance.getEntriesByType('navigation')[0];
    const root = document.scrollingElement || document.documentElement;
    const size = (w, h) => `${Math.round(w)} x ${Math.round(h)}`;
    const nameOf = e => e.localName + (e.id ? '#' + e.id : e.classList.length ? '.' + e.classList[0] : '');
    // Words that show in part and run under an edge that nobody can scroll. Words that are wholly outside wait there on purpose.
    const cutOff = [];
    for (const e of document.body ? document.body.querySelectorAll('*') : []) {
      if (cutOff.length === 20) break;
      const own = [...e.childNodes].filter(n => n.nodeType === 3 && n.data.trim());
      if (!own.length || /^(script|style|noscript|option|title|desc)$/.test(e.localName) || e.closest('[aria-hidden="true"]') || !e.checkVisibility({ opacityProperty: true, visibilityProperty: true })) continue;
      let left = 0, right = innerWidth, free = false;
      for (let at = e; at && at !== document.body && at !== root; at = at.parentElement) {
        const s = getComputedStyle(at);
        if (s.overflowX === 'visible') continue;
        if (/auto|scroll/.test(s.overflowX) || s.textOverflow !== 'clip') { free = true; break; }
        const box = at.getBoundingClientRect(); left = Math.max(left, box.left); right = Math.min(right, box.right);
      }
      if (free || right - left < 8) continue;
      const lines = own.flatMap(n => { const r = document.createRange(); r.selectNodeContents(n); return [...r.getClientRects()]; });
      const cut = lines.find(r => r.right > left + 2 && r.left < right - 2 && (r.right > right + 2 || r.left < left - 2));
      if (cut) cutOff.push({ where: nameOf(e), text: own.map(n => n.data).join(' ').trim().replace(/\\s+/g, ' ').slice(0, 61), hidden_pixels: Math.round(Math.max(cut.right - right, left - cut.left)) });
    }
    // Controls and headings that the bottom of the first screen cuts in two, wherever the page is scrolled to now.
    const split = [...document.querySelectorAll('h1, button, input:not([type="hidden"]), select, textarea, [role="button"]')].filter(e => e.checkVisibility({ opacityProperty: true, visibilityProperty: true })).map(e => {
      for (let at = e; at; at = at.parentElement) if (getComputedStyle(at).position === 'fixed') return null;
      const r = e.getBoundingClientRect(), top = r.top + root.scrollTop, hidden = Math.round(r.bottom + root.scrollTop - innerHeight);
      return r.width > 1 && top < innerHeight - 2 && hidden > 2 ? { where: nameOf(e), text: (e.getAttribute('aria-label') || e.textContent || '').trim().replace(/\\s+/g, ' ').slice(0, 61), hidden_pixels: hidden } : null;
    }).filter(Boolean).slice(0, 20);
    const stretched = [...document.images].filter(img => {
      if (!img.naturalWidth || !img.naturalHeight || img.clientWidth < 8 || img.clientHeight < 8) return false;
      if (getComputedStyle(img).objectFit !== 'fill') return false;
      const change = (img.clientWidth / img.clientHeight) / (img.naturalWidth / img.naturalHeight);
      return change > 1.03 || change < 1 / 1.03;
    }).slice(0, 20).map(img => ({
      where: nameOf(img),
      picture: img.currentSrc.startsWith('data:') ? 'inline' : img.currentSrc,
      drawn: size(img.clientWidth, img.clientHeight),
      own_size: size(img.naturalWidth, img.naturalHeight)
    }));
    return JSON.stringify({
      problems: stage.problems,
      fps: total ? Math.round(1000 * gaps.length / total) : 0,
      slowest_frame_ms: Math.round(sorted[sorted.length - 1] || 0),
      load_ms: nav ? Math.round(nav.loadEventEnd) : 0,
      requests: files.length,
      transferred_bytes: files.reduce((a, f) => a + f.bytes, nav ? nav.transferSize || nav.encodedBodySize || 0 : 0),
      largest_files: files.sort((a, b) => b.bytes - a.bytes).slice(0, 5),
      page_height: root.scrollHeight,
      overflows_sideways: root.scrollWidth > innerWidth + 1,
      elements: document.querySelectorAll('*').length,
      canvases: document.querySelectorAll('canvas').length,
      webgpu_available: !!navigator.gpu,
      webgpu_devices: stage.gpuDevices,
      running_animations: document.getAnimations().filter(a => a.playState === 'running').length,
      images_without_alt: document.querySelectorAll('img:not([alt])').length,
      stretched_images: stretched,
      cut_off_words: cutOff,
      cut_by_first_screen: split,
      h1_count: document.querySelectorAll('h1').length,
      title: document.title
    });
    """

    /// A JavaScript string literal.
    static func quoted(_ text: String) -> String {
        let data = (try? JSONEncoder().encode(text)) ?? Data("\"\"".utf8)
        return String(decoding: data, as: UTF8.self)
    }
}

public enum PageScrollPosition: Equatable, Sendable {
    case pixels(Double)
    /// 0 is the top of the page and 1 is the end.
    case fraction(Double)
    case selector(String)

    /// Reads "top", "bottom", "50%" or a number of pixels.
    public init?(_ text: String) {
        let value = text.trimmingCharacters(in: .whitespaces).lowercased()
        switch value {
        case "top": self = .fraction(0)
        case "bottom": self = .fraction(1)
        default:
            if value.hasSuffix("%"), let percent = Double(value.dropLast()), (0...100).contains(percent) {
                self = .fraction(percent / 100)
            } else if let pixels = Double(value), pixels.isFinite, pixels >= 0 {
                self = .pixels(pixels)
            } else { return nil }
        }
    }
}
