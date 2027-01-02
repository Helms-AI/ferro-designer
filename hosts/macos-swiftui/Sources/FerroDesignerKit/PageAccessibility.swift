extension PageStageScripts {
    /// Checks the running page against WCAG 2.2 and returns issues for AA, and the further ones for AAA.
    static let accessibility = #"""
    // A color on its way to another one is not what people read.
    for (const a of document.getAnimations()) if (a instanceof CSSTransition) a.finish();
    const issues = { aa: new Map(), aaa: new Map() }, eye = new Map(), marked = window.__ferroWords = [], groups = new Map();
    const place = e => {
      const parts = [];
      for (let at = e; at && at !== document.documentElement && parts.length < 3; at = at.parentElement) {
        if (at.id) { parts.unshift('#' + at.id); break; }
        const name = [...at.classList].filter(c => /^[a-z][\w-]*$/i.test(c))[0];
        parts.unshift(at.localName + (name ? '.' + name : ''));
      }
      return parts.join(' > ');
    };
    const add = (list, rule, e, found, needed, text) => {
      const key = [rule, found, needed, e ? e.localName + e.className : ''].join('|');
      const old = list.get(key);
      if (old) { old.count++; return; }
      list.set(key, { rule, where: e ? place(e) : 'page', found: String(found), needed: String(needed), count: 1, ...(text ? { text: text.trim().replace(/\s+/g, ' ').slice(0, 60) } : {}) });
    };
    const pen = Object.assign(document.createElement('canvas'), { width: 1, height: 1 }).getContext('2d', { willReadFrequently: true });
    const known = new Map();
    // The canvas turns every CSS color notation into numbers.
    const color = css => {
      if (!known.has(css)) {
        pen.clearRect(0, 0, 1, 1); pen.fillStyle = '#000'; pen.fillStyle = css; pen.fillRect(0, 0, 1, 1);
        const [r, g, b, a] = pen.getImageData(0, 0, 1, 1).data;
        known.set(css, [r, g, b, a / 255]);
      }
      return known.get(css);
    };
    const over = (top, under) => [0, 1, 2].map(i => top[i] * top[3] + under[i] * (1 - top[3])).concat(1);
    const light = c => { const [r, g, b] = c.map(v => (v /= 255) <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4); return 0.2126 * r + 0.7152 * g + 0.0722 * b; };
    const contrast = (a, b) => { const x = light(a), y = light(b); return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05); };
    // An open modal dialog makes the rest of the page inert.
    const modal = [...document.querySelectorAll('dialog:modal')].pop();
    const shown = e => (!modal || modal.contains(e)) && present(e);
    const present = e => {
      if (e.closest('[aria-hidden="true"], [inert]') || !e.checkVisibility({ opacityProperty: true, visibilityProperty: true })) return false;
      const r = e.getBoundingClientRect(), s = getComputedStyle(e);
      return r.width > 1 && r.height > 1 && r.right + scrollX > 0 && r.bottom + scrollY > 0 && s.clipPath !== 'inset(50%)';
    };
    // The styles of the ::before and ::after layers that cover an element from edge to edge.
    const layersOf = at => ['::before', '::after'].map(part => getComputedStyle(at, part)).filter(s => s.content !== 'none' && /absolute|fixed/.test(s.position) && s.display !== 'none'
      && parseFloat(s.width) >= at.clientWidth - 1 && parseFloat(s.height) >= at.clientHeight - 1);
    // The solid color behind an element, the ancestor that paints it, and the part of the page whose pictures can come between. A picture on the way means nobody can compute it.
    const behind = e => {
      const layers = []; let picture = false;
      const solid = (by, within) => ({ color: layers.reverse().reduce((under, c) => over(c, under)), by, within, picture });
      for (let at = e; at; at = at.parentElement) {
        for (const s of layersOf(at)) {
          if (at === e && !(Number(s.zIndex) < 0)) continue;
          const c = color(s.backgroundColor), alpha = c[3] * Number(s.opacity);
          if (s.backgroundImage !== 'none') picture = true;
          if (alpha > 0) layers.push([c[0], c[1], c[2], alpha]);
          if (alpha === 1) return solid(at, at.parentElement || at);
        }
        const s = getComputedStyle(at), c = color(s.backgroundColor);
        if (s.backgroundImage !== 'none') picture = true;
        if (c[3] > 0) layers.push(c);
        if (c[3] === 1) return solid(at, at);
      }
      return { color: layers.reverse().reduce((under, c) => over(c, under), [255, 255, 255, 1]), by: document.documentElement, within: document.documentElement, picture };
    };
    const pictures = [...document.querySelectorAll('img, video, canvas, picture')].filter(e => e.checkVisibility({ opacityProperty: true, visibilityProperty: true }))
      .map(e => ({ e, r: e.getBoundingClientRect() })).filter(p => p.r.width > 40 && p.r.height > 40);
    const fixedOver = (e, r, by) => pictures.some(p => by.contains(p.e) && !e.contains(p.e) && r.left < p.r.right - 1 && r.right > p.r.left + 1 && r.top < p.r.bottom - 1 && r.bottom > p.r.top + 1);

    const wordsOf = e => /^(script|style|noscript|option|title|desc)$/.test(e.localName) || e.closest(':disabled, [aria-disabled="true"]') || !shown(e) ? '' : [...e.childNodes].filter(n => n.nodeType === 3).map(n => n.data).join(' ').trim();
    // The contrast of an element's own words, or `picture` when only a capture can tell.
    const measure = e => {
      const s = getComputedStyle(e), ground = behind(e), range = document.createRange(); range.selectNodeContents(e);
      if (ground.picture || fixedOver(e, range.getBoundingClientRect(), ground.within)) return { picture: true };
      let ink = color(s.color), alpha = ink[3];
      if (alpha === 0) return null;
      for (let at = e; at && at !== ground.by; at = at.parentElement) alpha *= Number(getComputedStyle(at).opacity);
      ink = over([ink[0], ink[1], ink[2], alpha], ground.color);
      const size = parseFloat(s.fontSize), large = size >= 24 || (size >= 18.66 && Number(s.fontWeight) >= 700);
      const ratio = contrast(ink, ground.color), aa = large ? 3 : 4.5, aaa = large ? 4.5 : 7;
      return { found: (Math.floor(ratio * 100) / 100) + ':1', needed: (ratio < aa ? aa : aaa) + ':1', level: ratio < aa ? 0 : ratio < aaa ? 1 : 2 };
    };
    for (const e of document.body.querySelectorAll('*')) {
      const words = wordsOf(e), seen = words && measure(e);
      if (!seen) continue;
      if (seen.picture) {
        // Alike words share a line in the report. Each has its own background, and each color is measured by itself.
        const alike = [e.localName, e.className, getComputedStyle(e).color].join('|');
        add(eye, 'text over a picture', e, 'not measured', 'AA 4.5, AAA 7', words);
        const line = eye.get(['text over a picture', 'not measured', 'AA 4.5, AAA 7', e.localName + e.className].join('|'));
        if (groups.has(alike)) groups.get(alike).push(e);
        else { groups.set(alike, [e]); (line.marks ||= []).push(marked.push(groups.get(alike)) - 1); }
      }
      else if (seen.level < 2) add(seen.level ? issues.aaa : issues.aa, 'text contrast', e, seen.found, seen.needed, words);
    }

    // Each :hover rule gets a copy for an attribute, so every element can be tried without a pointer.
    const copies = [], hovered = new Map(), mark = 'data-ferro-hover';
    const copyRules = group => {
      let rules; try { rules = [...group.cssRules]; } catch { return; }
      for (const rule of rules) {
        if (rule.selectorText && rule.selectorText.includes(':hover') && /(^|[\s;])(color|background|background-color|opacity)\s*:/.test(rule.style.cssText)) {
          for (const part of rule.selectorText.split(/,(?![^(]*\))/)) {
            const at = part.indexOf(':hover');
            if (at < 0) continue;
            const end = at + 6 + part.slice(at + 6).match(/^[^\s>+~]*/)[0].length, beside = /[+~]/.test(part.slice(end));
            try { for (const e of document.querySelectorAll(part.slice(0, end).replaceAll(':hover', '') || '*')) hovered.set(e, hovered.get(e) || beside); } catch {}
          }
          try {
            const text = rule.cssText.replace(rule.selectorText, rule.selectorText.replaceAll(':hover', `[${mark}]`));
            const index = [...group.cssRules].indexOf(rule) + 1;
            group.insertRule(text, index); copies.push([group, group.cssRules[index]]);
          } catch {}
        }
        if (rule.cssRules) copyRules(rule);
      }
    };
    const still = document.createElement('style'); still.textContent = '* { transition: none !important }';
    document.head.append(still);
    for (const sheet of [...document.styleSheets, ...document.adoptedStyleSheets]) copyRules(sheet);
    for (const [e, beside] of [...hovered].slice(0, 200)) {
      if (!e.checkVisibility({ visibilityProperty: true })) continue;
      const near = beside && e.parentElement ? e.parentElement : e;
      const texts = [near, ...near.querySelectorAll('*')].slice(0, 40).map(t => ({ t, words: wordsOf(t) })).filter(x => x.words).map(x => ({ ...x, rest: measure(x.t) }));
      const line = []; for (let at = e; at && at !== document.documentElement; at = at.parentElement) { at.setAttribute(mark, ''); line.push(at); }
      for (const { t, words, rest } of texts) {
        const now = measure(t);
        if (rest && now && !rest.picture && !now.picture && now.level < rest.level) add(now.level ? issues.aaa : issues.aa, 'text contrast under the pointer', t, now.found, now.needed, words);
      }
      for (const at of line) at.removeAttribute(mark);
    }
    for (const [group, rule] of copies.reverse()) group.deleteRule([...group.cssRules].indexOf(rule));
    still.remove();

    const nameOf = e => {
      const by = (e.getAttribute('aria-labelledby') || '').split(/\s+/).map(id => id && document.getElementById(id)?.textContent || '').join(' ');
      const inside = [...e.querySelectorAll('img[alt], [aria-label], svg title')].map(i => i.getAttribute('alt') || i.getAttribute('aria-label') || i.textContent).join(' ');
      const visible = /^(input|select|textarea)$/.test(e.localName) ? (/^(submit|button|reset)$/.test(e.type) ? e.value : '') : e.textContent;
      return [by, e.getAttribute('aria-label'), [...(e.labels || [])].map(l => l.textContent).join(' '), visible, inside, e.getAttribute('title'), e.getAttribute('alt')].find(t => t && t.trim()) || '';
    };
    for (const e of document.querySelectorAll('a[href], button, input:not([type="hidden"]), select, textarea, summary, [role="button"], [role="link"], [role="tab"], [role="application"], [tabindex="0"]')) {
      const label = e.labels && e.labels[0];
      if (!shown(e) && !(label && shown(label) && e.checkVisibility({ visibilityProperty: true }))) continue;
      const scrollable = e.hasAttribute('tabindex') && !e.hasAttribute('role') && !/^(a|button|input|select|textarea|summary)$/.test(e.localName);
      if (scrollable) continue;
      if (!nameOf(e)) add(issues.aa, 'control without a name', e, 'none', 'a label');
      const s = getComputedStyle(e);
      if (/^(input|select|textarea)$/.test(e.localName) && !/^(range|radio|checkbox|submit|button|color|image)$/.test(e.type) && !e.disabled) {
        const outer = behind(e.parentElement);
        if (!outer.picture) {
          const fill = over(color(s.backgroundColor), outer.color), edge = parseFloat(s.borderTopWidth) > 0 ? contrast(over(color(s.borderTopColor), outer.color), outer.color) : 1;
          const best = Math.max(edge, contrast(fill, outer.color));
          if (best < 3) add(issues.aa, 'field edge contrast', e, (Math.floor(best * 100) / 100) + ':1', '3:1');
        }
      }
      const own = e.getBoundingClientRect(), box = label && /^(radio|checkbox)$/.test(e.type) ? label.getBoundingClientRect() : own;
      const inSentence = s.display === 'inline' && e.parentElement && e.parentElement.textContent.trim().length > e.textContent.trim().length && /^(p|li|dd|td|figcaption|blockquote|span|em|strong)$/.test(e.parentElement.localName);
      if (inSentence || (e.parentElement && /^h[1-6]$/.test(e.parentElement.localName))) continue;
      const least = Math.round(Math.min(box.width, box.height));
      if (least < 24) add(issues.aa, 'small target', e, least + ' px', '24 px', nameOf(e));
      else if (least < 44) add(issues.aaa, 'small target', e, least + ' px', '44 px', nameOf(e));
    }

    const root = document.documentElement;
    if (!root.lang) add(issues.aa, 'page language', null, 'none', 'lang on <html>');
    if (!document.title.trim()) add(issues.aa, 'page title', null, 'none', 'a title');
    if (!document.querySelector('main, [role="main"]')) add(issues.aa, 'main area', null, 'none', 'a <main> element');
    if (/user-scalable\s*=\s*(no|0)|maximum-scale\s*=\s*1(\.0*)?\s*(,|$)/.test(document.querySelector('meta[name="viewport"]')?.content || '')) add(issues.aa, 'zoom', null, 'blocked', 'allowed');
    if (root.scrollWidth > innerWidth + 1) add(issues.aa, 'sideways scrolling', null, root.scrollWidth + ' px', innerWidth + ' px');
    for (const e of document.querySelectorAll('img:not([alt])')) add(issues.aa, 'picture without alt', e, 'none', 'alt text, or alt="" for decoration');
    for (const e of document.querySelectorAll('canvas, svg[role="img"]')) if (!e.closest('[aria-hidden="true"]') && !nameOf(e)) add(issues.aa, 'graphic without a name', e, 'none', 'aria-label, or aria-hidden="true"');
    // WCAG 2.2.2: motion that starts by itself and lasts over five seconds needs a way to stop it.
    if (![...document.querySelectorAll('button, [role="button"], [role="switch"], input[type="checkbox"]')].some(e => present(e) && /\b(pause|stop|freeze)\b/i.test(nameOf(e)))) {
      for (const e of document.querySelectorAll('video[autoplay]:not([controls])')) add(issues.aa, 'motion without a pause', e, 'plays by itself', 'a pause button');
      for (const a of document.getAnimations()) {
        const e = a.effect && a.effect.target, time = a.effect && a.effect.getComputedTiming();
        // A scroll or view timeline moves only when the visitor does.
        if (!e || a.timeline !== document.timeline || a.playState !== 'running' || a instanceof CSSTransition || !e.checkVisibility({ opacityProperty: true, visibilityProperty: true })) continue;
        if (time.endTime - time.delay > 5000) add(issues.aa, 'motion without a pause', e, time.iterations === Infinity ? 'never ends' : Math.round((time.endTime - time.delay) / 1000) + ' seconds', 'a pause button, or 5 seconds at most');
      }
      const tiny = Object.assign(document.createElement('canvas'), { width: 24, height: 24 }).getContext('2d', { willReadFrequently: true });
      const read = e => { try { tiny.clearRect(0, 0, 24, 24); tiny.drawImage(e, 0, 0, 24, 24); return tiny.getImageData(0, 0, 24, 24).data.join(); } catch { return ''; } };
      // A 3D canvas is readable only in the frame that drew it. A page that is not being drawn gets no frames, so do not wait for one.
      const look = e => new Promise(done => { requestAnimationFrame(() => done(read(e))); setTimeout(() => done(read(e)), 120); });
      for (const e of document.querySelectorAll('canvas')) {
        if (!e.width || !e.height || !e.checkVisibility({ opacityProperty: true, visibilityProperty: true })) continue;
        // Sample an existing 2D context in the timer callback. Waiting another frame
        // on a throttled page can skip every second update of an alternating image.
        const start = performance.now(), wait = ms => new Promise(done => setTimeout(done, ms));
        const first = await look(e), flat = !!e.getContext('2d');
        let last = first, pictures = new Set([last]), moved = start, same = 0;
        for (let turn = 0; (same < (flat ? 12 : 6) || performance.now() - moved < 600) && moved - start < 5000 && performance.now() - start < 10000; turn++) {
          // Reading a flat canvas is cheap, so look often: slow samples can miss a flash, or meet a blinking picture in the same state each time.
          await wait((flat ? [23, 31, 19, 27] : [73, 139, 101, 181])[turn % 4]);
          const now = flat ? read(e) : await look(e);
          // A 3D canvas at rest can read back an earlier frame, or an empty one, so there only a new picture is movement.
          // It has drawn by then, so asking for a 2D context makes none.
          if (now === last || (pictures.has(now) && !flat)) same++; else { pictures.add(last = now); moved = performance.now(); same = 0; }
        }
        if (moved - start >= 5000) add(eye, 'moving picture', e, 'still moves by itself after 5 seconds', 'a pause button');
      }
    }
    const heads = [...document.querySelectorAll('h1, h2, h3, h4, h5, h6')].filter(e => e.checkVisibility());
    const firsts = heads.filter(e => e.localName === 'h1').length;
    if (firsts !== 1) add(issues.aa, 'main heading', null, firsts + ' h1', '1 h1');
    heads.forEach((e, i) => { const now = +e.localName[1], last = i ? +heads[i - 1].localName[1] : 0; if (i && now > last + 1) add(issues.aa, 'skipped heading level', e, 'h' + last + ' then h' + now, 'one step down', e.textContent); });
    const ids = new Map();
    for (const e of document.querySelectorAll('[id]')) ids.set(e.id, (ids.get(e.id) || 0) + 1);
    for (const [id, count] of ids) if (count > 1) add(issues.aa, 'id used twice', document.getElementById(id), id, 'unique ids');
    const list = (map, most = 40) => [...map.values()].slice(0, most);
    return JSON.stringify({ aa: issues.aa.size === 0, aaa: issues.aa.size + issues.aaa.size === 0, aa_issues: list(issues.aa), aaa_issues: list(issues.aaa), check_by_eye: list(eye, Infinity) });
    """#

    /// Stops drawing the words of the page, and returns the color and the lines of the marked ones that are in view.
    /// The first mark is always among them: it is brought into view if it has to be. Words in view stay where they are,
    /// because scrolling can fade or move them. Words that are not drawn have no lines.
    static func showGround(of marks: [Int]) -> String {
        #"""
        const marks = \#(marks), marked = window.__ferroWords;
        // The others count where they are now: in view, and shown.
        const inView = at => { const r = at.getBoundingClientRect(); return r.top >= 0 && r.bottom <= innerHeight && at.checkVisibility({ opacityProperty: true, visibilityProperty: true }); };
        // A fixed bar over the words is not their background. Bring them out from under it.
        const pinned = (e, top) => { for (let at = top; at && !at.contains(e); at = at.parentElement) if (/fixed|sticky/.test(getComputedStyle(at).position)) return true; return false; };
        const covered = e => { const box = e.getBoundingClientRect(); return [box.top + 1, box.bottom - 1].some(y => { const top = document.elementFromPoint(box.left + box.width / 2, y); return top && !e.contains(top) && pinned(e, top); }); };
        const first = marked[marks[0]][0], box = first.getBoundingClientRect();
        if (box.top < 0 || box.bottom > innerHeight || covered(first)) {
          window.__ferroReturn = scrollY;
          scrollTo({ top: box.top + scrollY - (innerHeight - box.height) / 2, behavior: 'instant' });
          await new Promise(done => setTimeout(done, 900));
        }
        const pen = Object.assign(document.createElement('canvas'), { width: 1, height: 1 }).getContext('2d', { willReadFrequently: true });
        const range = document.createRange();
        const read = mark => {
          const alike = marked[mark], e = alike[0], style = getComputedStyle(e);
          pen.clearRect(0, 0, 1, 1); pen.fillStyle = style.color; pen.fillRect(0, 0, 1, 1);
          const [r, g, b, a] = pen.getImageData(0, 0, 1, 1).data;
          let seen = a / 255;
          for (let at = e; at; at = at.parentElement) seen *= Number(getComputedStyle(at).opacity);
          const boxes = [], texts = [];
          if (seen > 0.05) for (const one of alike) if (one === e || inView(one)) for (const node of one.childNodes) if (node.nodeType === 3 && node.data.trim()) { range.selectNodeContents(node); for (const l of range.getClientRects()) { boxes.push({ x: l.x, y: l.y, width: l.width, height: l.height }); texts.push(node.data.trim().replace(/\s+/g, ' ').slice(0, 60)); } }
          const size = parseFloat(style.fontSize);
          return { mark, ink: [r / 255, g / 255, b / 255, seen], large: size >= 24 || (size >= 18.66 && Number(style.fontWeight) >= 700), boxes, texts };
        };
        const words = marks.filter((mark, i) => i === 0 || (inView(marked[mark][0]) && !covered(marked[mark][0]))).map(read);
        const hide = document.createElement('style'); hide.id = 'ferro-hide-words';
        hide.textContent = '* { color: transparent !important; -webkit-text-fill-color: transparent !important; text-shadow: none !important; text-decoration-color: transparent !important; transition: none !important; caret-color: transparent !important }';
        document.head.append(hide);
        await new Promise(done => setTimeout(done, 120));
        return JSON.stringify(words);
        """#
    }

    /// Draws the words again, and goes back to where the page was.
    static let showWords = """
    const hide = document.getElementById('ferro-hide-words');
    if (hide) {
      // The colors come back at once. A page's own color transition would leave the next words see-through for a while.
      hide.textContent = '* { transition: none !important }';
      for (const e of document.querySelectorAll('*')) void getComputedStyle(e).color;
      hide.remove();
    }
    if (window.__ferroReturn !== undefined) {
      scrollTo({ top: window.__ferroReturn, behavior: 'instant' });
      delete window.__ferroReturn;
      await new Promise(done => setTimeout(done, 300));
    }
    return 'ok';
    """
}
