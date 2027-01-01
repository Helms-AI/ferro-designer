import AppKit

/// A separate, nonpersistent WebKit view keeps review interactions off the person's open page.
@MainActor
struct DesignerReviewPage {
    let plan: ReviewPlan
    let page: URL
    let folder: ReviewFolder
    let threshold: Double
    let providers: ReviewProviders

    private struct Layout: Decodable {
        let route: String
        let keyboardOrder: [String]
        let overlaps: [ReviewFinding]
        let unavailableImages: [ReviewFinding]
        let scale: Double
        let reduced: Bool
        let width: Int
        let height: Int
    }

    private struct AccessibilityIssue: Decodable {
        let rule: String
        let found: String
        let needed: String
        let location: String
        enum CodingKeys: String, CodingKey { case rule, found, needed, location = "where" }
    }

    func run(stage: WebPageStage, width: Int, theme: ReviewTheme?, index: Int) async throws -> ReviewCase {
        let size = CGSize(width: width, height: plan.height)
        stage.setReviewMotion(reduced: plan.motion == "reduced")
        func load() async throws {
            try await stage.show(page, size: size, reload: true)
            _ = try await stage.evaluate(PageStageScripts.sized(to: size))
            _ = try await stage.evaluate(PageStageScripts.settle)
        }
        try await load()
        var findings: [ReviewFinding] = []
        var steps: [ReviewObservation] = []
        var persisted: Bool?
        if let theme {
            let choose = ReviewStep(action: .click, selector: theme.selector, key: nil, expected: theme.expected, expectFocus: nil)
            let change = try await perform(choose, stage: stage)
            steps.append(change)
            try await load()
            let reloaded = try await outcome(theme.expected, focus: false, stage: stage)
            persisted = change.passed && reloaded.passed
            if persisted == false {
                findings.append(ReviewFinding(
                    rule: "theme", target: theme.selector, expected: theme.expected,
                    actual: change.passed ? reloaded.actual : change.actual,
                    retest: "Select this theme, reload and check that the same theme is active."
                ))
            }
        }
        for step in plan.steps {
            try Task.checkCancellation()
            let observation = try await perform(step, stage: stage)
            steps.append(observation)
            if !observation.passed {
                findings.append(ReviewFinding(
                    rule: step.expectFocus != nil ? "focus" : "outcome", target: step.selector,
                    expected: observation.expected, actual: observation.actual,
                    retest: "Repeat \(observation.action) on \(step.selector) and verify \(observation.expected).",
                    bounds: observation.target.bounds
                ))
            }
        }
        let diagnostic = ToolValue(json: try await stage.evaluate(PageStageScripts.diagnostics))
        guard let diagnostic, diagnostic["problems"]?.arrayValue != nil else {
            throw StudioToolError.failed("The page did not return diagnostics.")
        }
        if diagnostic["overflows_sideways"] == true {
            findings.append(ReviewFinding(rule: "overflow", target: "page", expected: "Fit the viewport",
                                          actual: "Horizontal overflow", retest: "Check page width at \(width) px."))
        }
        for item in diagnostic["problems"]?.arrayValue?.prefix(10) ?? [] {
            let kind = item["kind"]?.textValue ?? "page"
            findings.append(ReviewFinding(rule: "diagnostics", target: "page", expected: "No runtime errors",
                                          actual: "\(kind) error", retest: "Repeat the action and run app_diagnostics."))
        }
        let layout = try await read(Layout.self, script: Self.layout(waitForImages: true), stage: stage)
        guard layout.width == width, layout.height == plan.height else {
            throw StudioToolError.failed("Expected a \(width) × \(plan.height) viewport. The page reported \(layout.width) × \(layout.height).")
        }
        guard layout.reduced == stage.reducesMotion else {
            let observed = layout.reduced ? "reduced" : "full"
            throw StudioToolError.failed("Expected \(plan.motion) motion. The page reported \(observed) motion.")
        }
        findings.append(contentsOf: layout.overlaps)
        findings.append(contentsOf: layout.unavailableImages)
        let image = try await stage.capture(width: width)
        let fresh = try await read(Layout.self, script: Self.layout(waitForImages: false), stage: stage)
        guard fresh.route == layout.route, fresh.width == width, fresh.height == plan.height else {
            throw StudioToolError.failed("The page moved during capture. Review a stable state.")
        }
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw StudioToolError.failed("The page image could not be saved.")
        }
        let file = folder.url.appendingPathComponent("view-\(index).png")
        try png.write(to: file, options: .atomic)
        // Photo contrast sampling scrolls the page and hides text. Leave those checks for app_accessibility.
        guard case .object(let audit)? = ToolValue(json: try await stage.evaluate(PageStageScripts.accessibility)) else {
            throw StudioToolError.failed("The page did not return accessibility measurements.")
        }
        for issue in try audit["aa_issues"]?.decode([AccessibilityIssue].self) ?? [] {
            findings.append(ReviewFinding(
                rule: issue.rule, target: issue.location, expected: issue.needed,
                actual: issue.found, retest: "Run app_accessibility at \(width) px after correcting \(issue.rule)."
            ))
        }

        var comparison: ReviewComparison?
        if let baseline = folder.baseline {
            let original = try PathValidator.ensureContained(child: baseline.appendingPathComponent(file.lastPathComponent), within: baseline)
            comparison = try await providers.compare(original: original, candidate: file, threshold: threshold)
        }
        return ReviewCase(
            width: width, height: plan.height, theme: theme?.name ?? "current", themePersisted: persisted,
            motion: plan.motion, input: plan.input, route: SecretRedactor.redact(layout.route),
            displayScale: layout.scale, imagePath: file.path, findings: findings, steps: steps,
            comparison: comparison, keyboardOrder: layout.keyboardOrder, manualChecks: audit["check_by_eye"]?.arrayValue?.count ?? 0
        )
    }

    private func read<T: Decodable>(_ type: T.Type, script: String, stage: WebPageStage) async throws -> T {
        let json = try await stage.evaluate(script)
        return try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    private func perform(_ step: ReviewStep, stage: WebPageStage) async throws -> ReviewObservation {
        let selector = PageStageScripts.quoted(step.selector)
        let target = try await read(ReviewTarget.self, script: """
        const selector = \(selector), matches = document.querySelectorAll(selector);
        if (matches.length !== 1) throw new Error('Expected one target, found ' + matches.length + '. Refresh the observation.');
        const e = matches[0];
        e.scrollIntoView({block:'nearest',behavior:'instant'});
        if (!e.checkVisibility({visibilityProperty:true,opacityProperty:true}) || e.disabled)
          throw new Error('The target is hidden or disabled.');
        if (\(step.action == .press)) {
           e.focus({preventScroll:true});
           if (document.activeElement !== e) throw new Error('The target cannot take keyboard focus.');
        }
        const r = e.getBoundingClientRect(), x = r.left+r.width/2, y = r.top+r.height/2;
        if (!r.width || !r.height || !e.contains(document.elementFromPoint(x,y)))
          throw new Error('The target is covered or outside the viewport. Refresh the observation.');
        return JSON.stringify({selector, label:(e.getAttribute('aria-label') || e.innerText || '').trim().slice(0,80),
          role:e.getAttribute('role') || e.localName, bounds:{x:r.x,y:r.y,width:r.width,height:r.height},focused:document.activeElement===e});
        """, stage: stage)
        switch step.action {
        case .click:
            let box = target.bounds
            try await stage.point(.click, at: CGPoint(x: box.x + box.width / 2, y: box.y + box.height / 2))
        case .press:
            guard let key = step.key else { throw StudioToolError.missingArgument("key") }
            if plan.input == .keyboard {
                try stage.sendReviewKey(key)
            } else {
                _ = try await stage.evaluate(PageStageScripts.press(key, on: nil))
            }
        case .inspect: break
        }
        let expected = step.expectFocus ?? step.expected ?? step.selector
        let result = try await outcome(expected, focus: step.expectFocus != nil, stage: stage)
        return ReviewObservation(
            target: target, action: step.key ?? step.action.rawValue, expected: result.expected,
            actual: result.actual, passed: result.passed
        )
    }

    private struct Outcome: Decodable {
        let expected: String
        let actual: String
        let passed: Bool
    }

    /// A delivered click or key does not establish that focus moved or the requested view appeared.
    private func outcome(_ expected: String, focus: Bool, stage: WebPageStage) async throws -> Outcome {
        try await read(Outcome.self, script: """
        const selector = \(PageStageScripts.quoted(expected)), focus = \(focus);
        const expected = (focus ? 'Focus on ' : 'Visible ') + selector;
        // A page can move focus before the destination scrolls into place. Wait for
        // the destination without replaying the input or moving the page ourselves.
        const start = performance.now(), until = start + (focus ? 5000 : 800);
        let previous, stationarySince, settled = false;
        do {
          await new Promise(done => setTimeout(done, 35));
          const matches = document.querySelectorAll(selector);
          if (matches.length > 1) throw new Error('Expected one result, found ' + matches.length + '. Refresh the observation.');
          const e = matches[0], r = e?.getBoundingClientRect();
          const visible = r?.width && r.height && r.left < innerWidth && r.right > 0 && r.top < innerHeight && r.bottom > 0 &&
              e.checkVisibility({visibilityProperty:true, opacityProperty:true});
          const now = performance.now();
          if (!visible || !previous || ['x','y','width','height'].some(k=>Math.abs(previous[k]-r[k])>0.25)) {
            previous = visible ? r : undefined;
            stationarySince = now;
          }
          settled = visible && now - stationarySince >= 100;
          if ((visible && !focus) || (settled && document.activeElement === e))
            return JSON.stringify({expected,actual:expected,passed:true});
          if (settled && now - start >= 800) break;
        } while (performance.now() < until);
        const a = document.activeElement;
        const current = 'Focus on ' + (a?.id ? '#' + a.id : a?.localName || 'nothing');
        const actual = !focus ? 'Expected state absent' : settled ? current : 'Destination did not settle in view. ' + current;
        return JSON.stringify({expected,actual,passed:false});
        """, stage: stage)
    }

    private static func layout(waitForImages: Bool) -> String {
    """
    const visible = e => e.getClientRects().length && e.checkVisibility({opacityProperty:true,visibilityProperty:true});
    const inFrame = img => {
      const r = img.getBoundingClientRect();
      return visible(img) && r.width > 0 && r.height > 0 && r.right > 0 && r.bottom > 0 && r.left < innerWidth && r.top < innerHeight;
    };
    const images = [...document.images].filter(inFrame);
    if (\(waitForImages) && images.length) {
      await Promise.race([
        Promise.allSettled(images.map(img => img.decode())),
        new Promise(done => setTimeout(done, 2000))
      ]);
    }
    const identify = e => {
      const path = [];
      for (let node = e; node; node = node.parentElement) {
        const id = node.id && '#' + CSS.escape(node.id);
        if (id && document.querySelectorAll(id).length === 1) {
          path.unshift(id);
          break;
        }
        const siblings = [...node.parentNode.children].filter(c => c.localName === node.localName);
        path.unshift(node.localName + ':nth-of-type(' + (siblings.indexOf(node)+1) + ')');
      }
      return path.join(' > ');
    };
    const unavailableImages = images.filter(img => inFrame(img) && (!img.complete || !img.naturalWidth)).slice(0,20).map(img => ({
      rule:'image_unavailable', target:identify(img), expected:'Visible image ready before capture',
      actual:img.complete ? 'The image could not be displayed.' : 'The image was still loading at capture time.',
      retest:'Check the image source and repeat this capture at ' + innerWidth + ' px.'
    }));
    const keyboardOrder = [...document.querySelectorAll('a[href],button,input,select,textarea,[tabindex]')]
        .filter(e => e.tabIndex >= 0 && !e.disabled && !e.closest('[inert]') && visible(e))
        .sort((a,b) => (a.tabIndex || 32768) - (b.tabIndex || 32768)).slice(0,80).map(identify);
    const overlaps = [];
    const candidates = [...document.querySelectorAll('h1,h2,h3,h4,h5,h6,[role=heading],p,button,a[href]')]
        .filter(e=>visible(e) && e.textContent.trim()).slice(0,250);
    const headings = candidates.filter(e=>e.matches('h1,h2,h3,h4,h5,h6,[role=heading]'));
    const bars = [...document.querySelectorAll('header,nav,[role=banner]')]
        .filter(e=>visible(e) && ['fixed','sticky'].includes(getComputedStyle(e).position));
    for (const h of headings) for (const bar of bars) {
      if (bar.contains(h)) continue;
      const a = h.getBoundingClientRect(), b = bar.getBoundingClientRect();
      const x = Math.max(0,a.left,b.left), y = Math.max(0,a.top,b.top);
      const width = Math.min(innerWidth,a.right,b.right)-x, height = Math.min(innerHeight,a.bottom,b.bottom)-y;
      if (width < 1 || height < 1 || !bar.contains(document.elementFromPoint(x+width/2,y+height/2))) continue;
      overlaps.push({rule:'sticky_overlap', target:identify(h), expected:'Heading clear of the navigation bar',
        actual:identify(bar) + ' covers ' + height.toFixed(1) + ' px of the heading box', overlapPx:height,
        bounds:{x,y,width,height}, retest:'Allow scroll margin for the sticky bar, then follow the link at ' + innerWidth + ' px.'});
    }
    for (const h of headings) for (const e of candidates) {
      if (overlaps.length >= 24 || h.contains(e) || e.contains(h) || (headings.includes(e) && headings.indexOf(e)<headings.indexOf(h))) continue;
      const a = h.getBoundingClientRect(), b = e.getBoundingClientRect();
      const x = Math.max(a.left,b.left), y = Math.max(a.top,b.top);
      const width = Math.min(a.right,b.right)-x, height = Math.min(a.bottom,b.bottom)-y;
      if (width < 2 || height < 2 || x+width <= 0 || x >= innerWidth || y+height <= 0 || y >= innerHeight) continue;
      overlaps.push({rule:'overlap', target:identify(h) + ' and ' + identify(e), expected:'Separate heading and content boxes',
        actual:height.toFixed(1) + ' px vertical intersection', overlapPx:height, bounds:{x,y,width,height},
        retest:'Check both boxes at ' + innerWidth + ' px and inspect the screenshot.'});
    }
    return JSON.stringify({route:location.pathname, width:innerWidth,height:innerHeight, scale:devicePixelRatio,
       reduced:matchMedia('(prefers-reduced-motion: reduce)').matches, keyboardOrder, overlaps, unavailableImages});
    """
    }
}
