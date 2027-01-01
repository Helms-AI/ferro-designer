/// The documentation part of a new website: Markdown pages, search, copy buttons and a choice of system for installing.
extension SiteStarter {
    static let docsFiles: [String: String] = [
        "docs-pages.ts": docsBuilder,
        "vite.config.ts": bundler,
        "src/docs.ts": docsPage,
        "src/docs.css": docsStyle,
        "src/copy.ts": copyButtons,
        "src/install.ts": installChoice
    ]

    private static let docsBuilder = #"""
    import { existsSync, mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
    import { join } from 'node:path';
    import { Marked, type Tokens } from 'marked';

    /** A group in content/docs/nav.json. Each page is the name of a Markdown file without `.md`. */
    interface NavGroup { readonly title: string; readonly pages: readonly string[] }
    interface Heading { readonly id: string; readonly text: string; readonly depth: number }
    interface DocPage { readonly slug: string; readonly title: string; readonly summary: string; readonly html: string; readonly headings: readonly Heading[]; readonly words: string }
    export interface SearchEntry { readonly page: string; readonly title: string; readonly heading: string; readonly id: string; readonly text: string }

    const escaped = (text: string): string => text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
    const plain = (html: string): string => html.replace(/<[^>]+>/g, ' ').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&amp;/g, '&').replace(/\s+/g, ' ').trim();
    /** Ids that the page itself uses, so no heading may take one. */
    const PAGE_PARTS: ReadonlySet<string> = new Set(['search', 'results', 'content']);
    const slugged = (text: string): string => text.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '');

    /** Reads one page. What is wrong with it goes into `problems`, so that one start names every fault. */
    function readPage(folder: string, slug: string, slugs: ReadonlySet<string>, problems: string[]): DocPage {
      const empty: DocPage = { slug, title: slug, summary: '', html: '', headings: [], words: '' };
      const file = join(folder, `${slug}.md`);
      if (!existsSync(file)) { problems.push(`nav.json lists "${slug}", and there is no content/docs/${slug}.md`); return empty; }
      const source = readFileSync(file, 'utf8');
      const head = /^# (.+)\n+([^\n#][^\n]*)\n/.exec(source);
      if (!head?.[1] || !head[2]) { problems.push(`content/docs/${slug}.md must start with "# Title", an empty line and one summary line`); return empty; }
      const headings: Heading[] = [];
      const marked = new Marked({
        renderer: {
          heading({ tokens, depth }) {
            const html = this.parser.parseInline(tokens);
            const text = plain(html);
            let id = slugged(text);
            while (PAGE_PARTS.has(id) || headings.some(heading => heading.id === id)) id += '-2';
            headings.push({ id, text, depth });
            return `<h${depth} id="${id}"><a href="#${id}">${html}</a></h${depth}>\n`;
          },
          link({ href, tokens }) {
            const text = this.parser.parseInline(tokens);
            if (/^(https?:|mailto:|#)/.test(href)) return `<a href="${escaped(href)}">${text}</a>`;
            const [page = '', anchor] = href.split('#');
            // A path from the root is a file in public/.
            if (page.startsWith('/') && existsSync(join(folder, '../../public', page))) return `<a href="../..${escaped(href)}">${text}</a>`;
            if (!slugs.has(page)) { problems.push(`content/docs/${slug}.md links to "${href}", and no page has that name`); return text; }
            return `<a href="../${page}/${anchor ? `#${anchor}` : ''}">${text}</a>`;
          },
          code({ text, lang }) {
            return `<div class="code"><pre tabindex="0"${lang ? ` data-language="${escaped(lang)}"` : ''}><code>${escaped(text)}</code></pre><button type="button" data-copy>Copy</button></div>\n`;
          },
          table(token) {
            const row = (cells: readonly Tokens.TableCell[], tag: 'th' | 'td'): string =>
              `<tr>${cells.map(cell => `<${tag}>${this.parser.parseInline(cell.tokens)}</${tag}>`).join('')}</tr>`;
            return `<div class="table" tabindex="0"><table><thead>${row(token.header, 'th')}</thead><tbody>${token.rows.map(cells => row(cells, 'td')).join('')}</tbody></table></div>\n`;
          }
        }
      });
      const html = marked.parse(source.slice(head[0].length), { async: false });
      return { slug, title: head[1].trim(), summary: head[2].trim(), html, headings, words: plain(html) };
    }

    /** Writes one web page for each Markdown file, and the search list. Returns the pages to build. */
    export function writeDocs(root: string, site: string): Record<string, string> {
      const folder = join(root, 'content/docs');
      const nav = JSON.parse(readFileSync(join(folder, 'nav.json'), 'utf8')) as readonly NavGroup[];
      const order = nav.flatMap(group => group.pages);
      const slugs = new Set(order);
      const lost = readdirSync(folder).filter(name => name.endsWith('.md') && !slugs.has(name.slice(0, -3)));
      const problems = lost.length > 0 ? [`Add to content/docs/nav.json: ${lost.join(', ')}`] : [];
      const pages = new Map(order.map(slug => [slug, readPage(folder, slug, slugs, problems)]));
      if (problems.length > 0) throw new Error(problems.join('\n'));
      const inputs: Record<string, string> = { main: join(root, 'index.html') };

      const shell = (title: string, summary: string, up: string, current: string, body: string, aside: string): string => `<!doctype html>
    <html lang="en" data-theme="light">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <title>${escaped(title)} | ${escaped(site)}</title>
        <meta name="description" content="${escaped(summary)}" />
        <link rel="icon" href="${up}favicon.svg" type="image/svg+xml" />
        <script type="module" src="/src/docs.ts"></script>
      </head>
      <body class="docs" data-up="${up}">
        <a class="skip" href="#content">Skip to the page</a>
        <header class="docs-bar">
          <a class="docs-home" href="${up}"><img src="${up}favicon.svg" alt="" width="24" height="24" />${escaped(site)}</a>
          <div class="docs-search"><label for="search">Search the docs</label><input id="search" type="search" autocomplete="off" role="combobox" aria-expanded="false" aria-controls="results" /><div id="results" role="listbox" hidden></div></div>
        </header>
        <div class="docs-body">
          <details class="docs-nav" open><summary>All pages</summary><nav aria-label="Documentation">${nav.map(group =>
            `<h2>${escaped(group.title)}</h2><ul>${group.pages.map(slug => `<li><a href="${up}docs/${slug}/"${slug === current ? ' aria-current="page"' : ''}>${escaped(pages.get(slug)?.title ?? slug)}</a></li>`).join('')}</ul>`).join('')}</nav></details>
          <main id="content"><h1>${escaped(title)}</h1><p class="summary">${escaped(summary)}</p>${body}</main>
          ${aside}
        </div>
      </body>
    </html>
    `;

      const save = (slug: string, html: string): void => {
        const target = join(root, 'docs', slug);
        mkdirSync(target, { recursive: true });
        writeFileSync(join(target, 'index.html'), html);
        inputs[slug ? `docs-${slug}` : 'docs'] = join(target, 'index.html');
      };
      rmSync(join(root, 'docs'), { recursive: true, force: true });
      order.forEach((slug, index) => {
        const page = pages.get(slug);
        if (!page) return;
        const step = (to: DocPage | undefined, label: string): string => to ? `<a href="../${to.slug}/"><span>${label}</span>${escaped(to.title)}</a>` : '<span></span>';
        const sections = page.headings.filter(heading => heading.depth === 2);
        const aside = sections.length > 1 ? `<aside><h2>On this page</h2><ul>${sections.map(heading => `<li><a href="#${heading.id}">${escaped(heading.text)}</a></li>`).join('')}</ul></aside>` : '';
        save(slug, shell(page.title, page.summary, '../../', slug,
          `${page.html}<nav class="docs-step" aria-label="Next and previous">${step(pages.get(order[index - 1] ?? ''), 'Previous')}${step(pages.get(order[index + 1] ?? ''), 'Next')}</nav>`, aside));
      });
      save('', shell('Documentation', `How to install, use and automate ${site}.`, '../', '', nav.map(group =>
        `<h2>${escaped(group.title)}</h2><dl class="docs-list">${group.pages.map(slug => {
          const page = pages.get(slug);
          return page ? `<div><dt><a href="${slug}/">${escaped(page.title)}</a></dt><dd>${escaped(page.summary)}</dd></div>` : '';
        }).join('')}</dl>`).join(''), ''));

      const entries: SearchEntry[] = [...pages.values()].flatMap(page => {
        const parts = page.html.split(/(?=<h[2-4] id=)/);
        return parts.map((part): SearchEntry => {
          const heading = page.headings.find(item => part.startsWith(`<h${item.depth} id="${item.id}"`));
          return { page: page.slug, title: page.title, heading: heading?.text ?? '', id: heading?.id ?? '', text: plain(part).slice(0, 2000) };
        });
      });
      mkdirSync(join(root, 'public/docs'), { recursive: true });
      writeFileSync(join(root, 'public/docs/search.json'), JSON.stringify(entries));
      return inputs;
    }

    """#

    private static let bundler = #"""
    import { readFileSync } from 'node:fs';
    import { defineConfig } from 'vite';
    import { writeDocs } from './docs-pages';

    const root = import.meta.dirname;
    const site = /<meta name="application-name" content="([^"]+)"/.exec(readFileSync(`${root}/index.html`, 'utf8'))?.[1] ?? 'Documentation';

    export default defineConfig(() => ({
      base: './',
      build: { rollupOptions: { input: writeDocs(root, site) } },
      plugins: [{
        name: 'docs-pages',
        configureServer(server) {
          server.watcher.add(`${root}/content/docs`);
          server.watcher.on('all', (_event, file) => {
            if (!file.startsWith(`${root}/content/docs/`)) return;
            try { writeDocs(root, site); server.ws.send({ type: 'full-reload' }); } catch (error) { server.config.logger.error(String(error)); }
          });
        }
      }]
    }));

    """#

    private static let docsPage = #"""
    import './fonts';
    import './tokens.css';
    import './base.css';
    import './docs.css';
    import type { SearchEntry } from '../docs-pages';
    import { startCopy } from './copy';

    startCopy();
    const nav = document.querySelector<HTMLDetailsElement>('.docs-nav');
    const narrow = matchMedia('(max-width: 900px)');
    const fold = (): void => { if (nav) nav.open = !narrow.matches; };
    narrow.addEventListener('change', fold);
    fold();
    nav?.querySelector('[aria-current]')?.scrollIntoView({ block: 'nearest' });

    const links = new Map([...document.querySelectorAll<HTMLAnchorElement>('aside a')].map(link => [link.hash.slice(1), link]));
    if (links.size > 0) {
      const mark = (): void => {
        const heads = [...document.querySelectorAll<HTMLElement>('main h2[id]')];
        const atEnd = scrollY + innerHeight >= document.documentElement.scrollHeight - 4;
        const current = atEnd ? heads.at(-1) : heads.filter(head => head.getBoundingClientRect().top < 140).at(-1);
        for (const [id, link] of links) link.toggleAttribute('data-current', id === current?.id);
      };
      addEventListener('scroll', mark, { passive: true });
      mark();
    }

    const input = document.querySelector<HTMLInputElement>('#search');
    const results = document.querySelector<HTMLElement>('#results');
    if (input && results) {
      const up = document.body.dataset['up'] ?? '../';
      let entries: Promise<SearchEntry[]> | undefined;
      const load = (): Promise<SearchEntry[]> => entries ??= fetch(`${up}docs/search.json`).then(reply => {
        if (!reply.ok) throw new Error(`search list: ${reply.status}`);
        return reply.json() as Promise<SearchEntry[]>;
      });
      let chosen = 0;
      const options = (): HTMLAnchorElement[] => [...results.querySelectorAll('a')];
      const choose = (index: number): void => {
        const all = options();
        chosen = (index + all.length) % Math.max(1, all.length);
        all.forEach((option, at) => option.setAttribute('aria-selected', String(at === chosen)));
        all[chosen]?.scrollIntoView({ block: 'nearest' });
      };
      const close = (): void => { results.hidden = true; input.setAttribute('aria-expanded', 'false'); };
      const search = async (): Promise<void> => {
        const words = input.value.toLowerCase().split(/\s+/).filter(Boolean);
        if (words.length === 0) { close(); return; }
        const scored = (await load()).map(entry => {
          const head = `${entry.title} ${entry.heading}`.toLowerCase();
          const text = entry.text.toLowerCase();
          const score = words.reduce((sum, word) => sum < 0 || !(head.includes(word) || text.includes(word)) ? -1 : sum + (head.includes(word) ? 5 : 1), 0);
          return { entry, score };
        }).filter(item => item.score > 0).sort((a, b) => b.score - a.score).slice(0, 8);
        results.replaceChildren(...scored.map(({ entry }) => {
          const link = document.createElement('a');
          link.href = `${up}docs/${entry.page}/${entry.id ? `#${entry.id}` : ''}`;
          link.setAttribute('role', 'option');
          const title = document.createElement('strong');
          title.textContent = entry.heading || entry.title;
          const at = Math.max(0, entry.text.toLowerCase().indexOf(words[0] ?? '') - 30);
          const line = document.createElement('span');
          line.textContent = `${entry.title}: ${entry.text.slice(at, at + 110)}`;
          link.append(title, line);
          return link;
        }));
        if (scored.length === 0) results.textContent = `Nothing found for “${input.value}”.`;
        results.hidden = false;
        input.setAttribute('aria-expanded', 'true');
        choose(0);
      };
      input.addEventListener('input', () => { search().catch(() => { results.hidden = false; results.textContent = 'Search could not load.'; }); });
      input.addEventListener('keydown', event => {
        if (event.key === 'Escape') { input.value = ''; close(); return; }
        if (results.hidden) return;
        if (event.key === 'ArrowDown' || event.key === 'ArrowUp') { event.preventDefault(); choose(chosen + (event.key === 'ArrowDown' ? 1 : -1)); }
        if (event.key === 'Enter') options()[chosen]?.click();
      });
      addEventListener('keydown', event => {
        if (event.key === '/' && !(event.target instanceof HTMLInputElement || event.target instanceof HTMLTextAreaElement)) { event.preventDefault(); input.focus(); }
      });
      document.addEventListener('pointerdown', event => { if (event.target instanceof Node && !results.parentElement?.contains(event.target)) close(); });
    }

    """#

    private static let docsStyle = #"""
    html { scroll-padding-top: 96px; }
    .docs { color: var(--color-ink, var(--color-text-primary, CanvasText)); background: var(--color-canvas); font-size: 1.0625rem; line-height: 1.65; }
    .docs [hidden] { display: none; }
    .docs a { color: inherit; text-underline-offset: 4px; }
    .skip { position: fixed; left: 16px; top: -80px; z-index: 9; padding: 12px 16px; background: var(--color-surface); }
    .skip:focus { top: 16px; }
    .docs-bar { position: sticky; top: 0; z-index: 4; display: flex; align-items: center; justify-content: space-between; gap: 24px; padding: 12px max(24px, calc((100% - 1440px) / 2)); background: var(--color-canvas); border-bottom: 1px solid color-mix(in oklab, var(--color-border), transparent 65%); }
    .docs-home { display: inline-flex; align-items: center; gap: 10px; min-height: 44px; font-family: var(--font-display, var(--font-sans)); font-weight: 700; font-size: 1.2rem; text-decoration: none; }
    .docs-search { position: relative; display: flex; align-items: center; gap: 12px; flex: 0 1 30rem; }
    .docs-search label { flex: none; color: var(--color-ink-muted, var(--color-text-secondary, currentColor)); font-size: 1rem; }
    .docs-search input { width: 100%; min-width: 0; height: 44px; padding: 0 12px; border: 1px solid var(--color-border); border-radius: var(--radius-sm, 4px); background: var(--color-surface); color: inherit; font: inherit; }
    #results { position: absolute; top: calc(100% + 6px); right: 0; width: min(36rem, calc(100vw - 32px)); max-height: 70vh; overflow: auto; padding: 8px; background: var(--color-surface); border: 1px solid var(--color-border); border-radius: var(--radius-sm, 4px); }
    #results a { display: grid; padding: 10px 12px; border-radius: var(--radius-sm, 4px); text-decoration: none; }
    #results a[aria-selected="true"], #results a:hover { background: var(--color-elevated, var(--color-surface)); }
    #results span { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; color: var(--color-ink-muted, var(--color-text-secondary, currentColor)); font-size: 0.95rem; }
    .docs-body { display: grid; grid-template-columns: 15rem minmax(0, 46rem) 13rem; justify-content: space-between; gap: 56px; max-width: 1440px; margin-inline: auto; padding: 0 24px 96px; }
    .docs-nav, .docs aside { position: sticky; top: 69px; align-self: start; max-height: calc(100vh - 69px); overflow: auto; padding-block: 36px; font-size: 1rem; }
    .docs-nav > summary { display: none; }
    .docs-nav h2, .docs aside h2 { font: 600 1rem/1.4 var(--font-sans); margin: 24px 0 6px; }
    .docs-nav h2:first-child, .docs aside h2 { margin-top: 0; }
    .docs-nav ul, .docs aside ul { list-style: none; padding: 0; }
    .docs-nav a, .docs aside a { display: flex; align-items: center; min-height: 44px; padding: 4px 12px 4px 0; line-height: 1.35; color: var(--color-ink-muted, var(--color-text-secondary, currentColor)); text-decoration: none; }
    .docs-nav a:hover, .docs aside a:hover { color: var(--color-ink, var(--color-text-primary, CanvasText)); }
    .docs-nav [aria-current], .docs aside [data-current] { color: var(--color-ink, var(--color-text-primary, CanvasText)); font-weight: 600; box-shadow: inset 3px 0 0 var(--color-accent); padding-left: 14px; }
    .docs main { padding-block: 36px 0; min-width: 0; }
    .docs main h1 { font-family: var(--font-display, var(--font-sans)); font-weight: 700; font-size: clamp(2.2rem, 4vw, 3.2rem); line-height: 1.05; letter-spacing: -0.035em; overflow-wrap: break-word; }
    .docs main .summary { margin-top: 16px; font-size: 1.25rem; line-height: 1.45; color: var(--color-ink-muted, var(--color-text-secondary, currentColor)); }
    .docs main :is(h2, h3, h4) { line-height: 1.25; letter-spacing: -0.015em; }
    .docs main h2 { margin: 56px 0 14px; font-size: 1.65rem; }
    .docs main h3 { margin: 36px 0 10px; font-size: 1.25rem; }
    .docs main :is(h2, h3, h4) > a { text-decoration: none; }
    .docs main :is(h2, h3, h4) > a:hover { text-decoration: underline; }
    .docs main :is(p, ul, ol, .code, .table, figure, blockquote) { margin-top: 16px; }
    .docs main :is(ul, ol) { padding-left: 1.4em; }
    .docs main li + li { margin-top: 6px; }
    .docs code { font-family: var(--font-mono); font-size: 0.92em; overflow-wrap: anywhere; }
    .docs main :is(p, li, td, dd) code { padding: 0.12em 0.35em; border-radius: var(--radius-sm, 4px); background: color-mix(in oklab, var(--color-border), transparent 72%); }
    .code { position: relative; padding-right: 96px; background: var(--color-surface); border-radius: var(--radius-sm, 4px); }
    .code pre { padding: 20px 0 20px 20px; overflow-x: auto; background: var(--color-surface); border-radius: var(--radius-sm, 4px); line-height: 1.65; }
    .code pre code { overflow-wrap: normal; }
    .code button { position: absolute; top: 9px; right: 9px; min-height: 44px; padding: 0 14px; border: 1px solid var(--color-border); border-radius: var(--radius-sm, 4px); background: var(--color-surface); color: var(--color-ink, var(--color-text-primary, CanvasText)); font: 600 0.95rem var(--font-sans); cursor: pointer; }
    .code button:hover { background: var(--color-elevated, var(--color-surface)); }
    .table { overflow-x: auto; }
    table { width: 100%; border-collapse: collapse; font-size: 1rem; line-height: 1.5; }
    th, td { padding: 10px 20px 10px 0; text-align: left; vertical-align: top; border-bottom: 1px solid color-mix(in oklab, var(--color-border), transparent 65%); }
    td code { overflow-wrap: normal; white-space: nowrap; }
    main :is(td, li) > a:only-child { display: inline-flex; align-items: center; min-height: 44px; min-width: 44px; }
    blockquote { padding: 14px 18px; background: var(--color-elevated, var(--color-surface)); border-radius: var(--radius-sm, 4px); }
    blockquote p:first-child { margin-top: 0 !important; }
    .docs main img { max-width: 100%; height: auto; }
    figure img { width: 100%; height: auto; border-radius: var(--radius-sm, 4px); }
    figcaption { margin-top: 8px; color: var(--color-ink-muted, var(--color-text-secondary, currentColor)); font-size: 1rem; }
    .docs-list { display: grid; gap: 10px; }
    .docs-list dt { font-weight: 600; }
    .docs-list dt a { display: inline-flex; align-items: center; min-height: 44px; min-width: 44px; }
    .docs-list dd { color: var(--color-ink-muted, var(--color-text-secondary, currentColor)); }
    .docs-step { display: flex; justify-content: space-between; gap: 24px; margin-top: 72px; padding-top: 24px; border-top: 1px solid color-mix(in oklab, var(--color-border), transparent 65%); }
    .docs-step a { display: grid; min-width: 44px; font-weight: 600; text-decoration: none; }
    .docs-step a:hover { text-decoration: underline; }
    .docs-step a span { font-weight: 400; color: var(--color-ink-muted, var(--color-text-secondary, currentColor)); }
    .docs-step a:last-child { text-align: right; }
    @media (max-width: 1180px) { .docs-body { grid-template-columns: 14rem minmax(0, 1fr); } .docs aside { display: none; } }
    @media (max-width: 900px) {
      .docs-body { grid-template-columns: minmax(0, 1fr); gap: 0; }
      .docs-nav { position: static; max-height: none; padding-block: 16px 0; }
      .docs-nav > summary { display: list-item; padding-block: 10px; font-weight: 600; cursor: pointer; }
      .docs-nav nav { padding-bottom: 16px; }
      .docs main { padding-top: 16px; }
      .docs-bar { gap: 20px; padding-inline: 24px; }
    }
    @media (max-width: 600px) {
      .docs-bar { flex-wrap: wrap; position: static; }
      .docs-search { flex: 1 0 100%; flex-wrap: wrap; gap: 6px; }
      .docs-search label { flex: 1 0 100%; }
      html { scroll-padding-top: 16px; }
      .code { padding-right: 0; }
      .code pre { padding: 18px 18px 72px; white-space: pre-wrap; overflow-wrap: anywhere; }
      .code pre code { overflow-wrap: anywhere; }
      .code button { top: auto; bottom: 14px; right: 14px; }
    }

    """#

    private static let copyButtons = #"""
    /** Makes each `[data-copy]` button copy the code beside it. */
    export function startCopy(): void {
      document.addEventListener('click', event => {
        const button = event.target instanceof Element ? event.target.closest<HTMLButtonElement>('[data-copy]') : null;
        const code = button?.parentElement?.querySelector('code');
        if (!button || !code) return;
        const say = (text: string): void => { button.textContent = text; setTimeout(() => { button.textContent = 'Copy'; }, 1800); };
        navigator.clipboard.writeText(code.textContent.trim()).then(() => say('Copied'), () => {
          getSelection()?.selectAllChildren(code);
          say('Selected');
        });
      });
    }

    """#

    private static let installChoice = #"""
    type System = 'macos' | 'linux' | 'windows';

    function visitorSystem(): System {
      const agent = navigator.userAgent;
      return /Windows/.test(agent) ? 'windows' : /Linux|X11|Android/.test(agent) ? 'linux' : 'macos';
    }

    /** In each `[data-install]`, opens the visitor's own system first. Radios named for the systems switch the `[data-system]` blocks. */
    export function startInstall(): void {
      for (const box of document.querySelectorAll<HTMLElement>('[data-install]')) {
        const choices = [...box.querySelectorAll<HTMLInputElement>('input[type="radio"]')];
        const show = (system: string): void => {
          for (const block of box.querySelectorAll<HTMLElement>('[data-system]')) block.hidden = block.dataset['system'] !== system;
        };
        for (const choice of choices) choice.addEventListener('change', () => show(choice.value));
        const first = choices.find(choice => choice.value === visitorSystem()) ?? choices[0];
        if (!first) continue;
        first.checked = true;
        show(first.value);
      }
    }

    """#
}
