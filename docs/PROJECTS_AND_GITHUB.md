# Projects and GitHub Repositories

A **project** binds one design system to many GitHub repositories. Each repository has a stack the app detected, a token file the design system syncs to, and a local checkout when it is cloned.

## 1. GitHub Sign-In and Repositories

- **Sign-in goes through `gh`.** Ferro Designer reaches GitHub only through the GitHub command line tool. You sign in with `gh auth login` in Terminal. The app has no GitHub sign-in of its own and stores no GitHub token (see GitHub follows the `gh` tool in `CONNECTORS.md`).
- **Accounts.** `github_auth_status` names the account `gh` is signed in to and the other accounts it holds. `github_account_switch` changes the active one and asks first.
- **Linking a repository.** **Link GitHub Repository** has two tabs:
  - **Link Existing** lists the repositories the account can use. A repository that is already on this Mac shows its local checkout. For one that is not, you choose the folder to clone into. `repo_clone` never overwrites a folder.
  - **Create New Repo** takes an owner, a name, a description and the visibility. It needs the Storage Sync setting, and the tool `github_repo_create` asks first.
- **The stack is detected.** A linked repository is marked as one of `ferro-ui`, `macos-swiftui`, `windows-winui3`, `linux-gtk4`, `web-react`, `tailwind-v4` or `ios-android`, with the path of its token file. `repo_redetect_stack` detects it again.
- **Not built:** a sign-in to GitHub in the browser, and a list of your organizations with what you may do in each.

## 2. How a Project Is Saved (`projects.json`)

The app keeps all projects in `projects.json` in its data folder. One project:

```json
{
  "id": "acme-suite",
  "name": "Acme Suite",
  "designSystemId": "acme-product",
  "previewSource": "acme/website",
  "repos": [
    {
      "fullName": "acme/website",
      "platformTarget": "web-react",
      "syncPath": "src/styles/tokens.css",
      "localPath": "/Users/you/GitHub/acme/website",
      "syncStatus": "In Sync",
      "syncMode": "pr"
    }
  ]
}
```

- `designSystemId` names the design system by its ID. A project does not pin a version of it.
- `previewSource` is the repository App Designer shows. Without it, the first cloned repository shows.
- A repository entry also keeps its default branch, its open sync pull request, a changed run setting and the components placed on its pages.

## 3. Multi-Repo Design System Synchronization

- **One source, many targets:** Each linked repository is compared with the project's design system by token name. The status counts the lines a sync would change (`In Sync`, `2 diffs`, `PR #7`). The same values in another layout, order or letter case are not a difference.
- **The repository's file keeps its layout:** In a CSS or SCSS token file, a sync replaces the values that differ where they stand and adds missing tokens to each theme block. Comments, order, selectors and the repository's own declarations stay. A stylesheet with no token block gets the system's tokens added at its end. A repository with no token file gets the export for its target (`ferro-ui`, `macos-swiftui`, `windows-winui3`, `linux-gtk4`, `web-react`, `ios-android`). Other formats are replaced by that export.
- **Review before every sync:** **`Sync Design to Repos…`** and a row's **`Review Sync…`** open a review first. It lists what changes, and names the branch (`design-sync/<system>-v<version>`) and the two files written beside the token file (`DESIGN_AGENT.md`, `llms.txt`). Pull requests open only for the repositories left checked, after **`Open Sync PR`**. Nothing is force-pushed, and required CI checks are not bypassed. The local checkout stays on the sync branch.
- **A failed sync leaves the checkout as it was:** If the commit or the push fails, the written files, the new branch and the branch switch are undone. A sync does not start when the working tree has uncommitted changes, or when the base branch holds another version of the token file.
- **Deleting a project asks first.** The question says what is kept: the repositories, their local checkouts and the design system.

### Components as code

A component of the design system is HTML, CSS and properties (see Component Definitions in `DESIGN_SYSTEM_SPEC.md`). **`Write to Repo…`** in App Designer's `Components` tab writes every component that has markup into the repository, in the repository's own stack:

| The repository | What is written |
| :--- | :--- |
| Has `react` in its `package.json`, and TypeScript | `Name.tsx` for each component, with its properties as typed props and each example as the default; `index.ts`; `components.css` |
| Has `react`, without TypeScript | `Name.jsx`, `index.js`, `components.css` |
| Anything else | `name.html` with the markup and its `{{name}}` properties; `components.css` |

- **Where the files go:** `design-system` inside the first of `src/components`, `components` and `src` that the app has, or at the root. The app's folder is the one its run setting names.
- **A site that uses atomic design gets each component in the folder of its tier.** The app looks for folders named `atoms`, `molecules`, `organisms`, `templates` and `pages` in `src/components`, `src`, `app`, `components` and similar places. A site with two of `atoms`, `molecules` and `organisms` uses atomic design; a `pages` folder alone does not count. Then:
  - An atom goes in the site's `atoms` folder, a molecule in `molecules`, and so on. A tier the site has no folder for yet gets one next to the others.
  - `components.css` and `index.ts` go in `design-system` next to the tier folders. Each component file loads the styles from there, and `index.ts` exports every component.
  - **A file the site wrote itself is never replaced.** When the site has its own `SiteHeader` among its organisms, the design system's `SiteHeader` goes in `design-system`, and the review says so. The same holds for a component whose tier is not one of the five.
  - `project_site_components` lists the components the site already has, by tier, and says which of them the app wrote.
- **The markup keeps its meaning.** Attributes get the names React uses (`className`, `htmlFor`, `strokeWidth`), a space between two parts of a line of text is kept, and an example that is a link which runs code becomes `#`. A component file loads `components.css` itself. The styles use the design system's custom properties, so sync the tokens too.
- **`DESIGN_PLACEMENTS.md`** is written at the repository's root when components are placed on the site's pages. It lists each placement by page: the component, the element's CSS selector, the position and the code that uses the component. It is for the person or the coding agent who puts the components into the site's own code. The pull request itself changes no page.
- **`storybook.html`** is written next to `components.css`, in every stack. It is one page that shows each written component by tier of atomic design (see The storybook in section 4). The page holds its own styles and runs no script, so it opens in any browser.
- **Review first.** The sheet lists every file as `New file`, `Changes` or `No change` and shows its content or its diff. **`Open PR`** writes the files that change on a new branch, `design-components/<system>-<digest>`, and opens the pull request. The same files give the same branch. The rules of a sync apply: the working tree must be clean, the base branch must hold the same copy of each file, a failed attempt is undone, and the checkout stays on the new branch.
- **The files are written, never read back.** A change made by hand in one of them shows as `Changes` in the next review and is replaced by the next pull request. Change the component in the design system. A component removed from the design system leaves its file in the repository.
- **Tools:** `project_component_source` lists the files and what changes, and gives one file's content with `file`. `project_sync_components` opens the pull request and needs a confirmation.

## 4. App Designer Runs a Linked Repository

App Designer opens on the project's first cloned repository and remembers the source you choose. Select **Play** in the center of the top toolbar to start the app. The same button becomes **Stop** while the app starts and runs. On the right, hover over the three icons to identify **Rescan**, **Visual Critique** and **Inspect**.

- **What runs is detected:** the repository root and two folder levels below it are searched for a web app (`package.json` scripts `dev`, `start`, `serve`, `preview`, run with npm, pnpm, yarn or bun by lockfile), a page file (`index.html`), a Swift package executable, an Xcode app or a Ferro workspace. The best match for the repository's platform target is used. Templates, examples, tests and build output are skipped.
- **`Run Setting…` changes it:** the folder, the install, build and start commands and the page to open. A saved setting is kept with the linked repository; **`Use Detected`** drops it. The folder must be inside the repository, and a page must be on this Mac (`localhost` or `127.0.0.1`).
- **The run shows each step:** `Installing`, `Building`, `Starting`, then `Running`. Install is skipped while `node_modules` is present. A step that fails stops the run, names the command and its exit status, and keeps the log. **`Show Log`** opens the log under the page.
- **Commands run in a login shell** in the chosen folder, so they find the same tools as in Terminal. A dev server is told not to open a browser.
- **Browse the preview.** Follow a local link, then use Back and Forward to revisit pages. Reload refreshes the current page. The read-only address follows the page and omits sign-in details and query parameters. Stopping the preview clears its history.
- **Change the page width.** On the right of the browser toolbar, choose Desktop (1440 px), Tablet (820 px) or Phone (390 px). In the status bar, **Fit** scales the page down to the pane when needed. Choose **100%** to see the actual size and scroll horizontally. Both modes keep the current page and browser history.
- **Check the run output.** Choose **Show Log** at the bottom left for the launch details and recent output. The address in the browser toolbar follows the page as you navigate.
- **Stop asks the app to quit first.** A dev server gets the quit signal and can shut down in its own way. An app that still runs after 0.4 seconds is ended by force, together with every process it started. When a named page never answers, the app is stopped before the failure shows.
- **The inspector shares the Assistant's dock.** While the Assistant is open at the left or right, `Drift`, `Critique`, `Inspect` and `Components` are the `Inspector` tab of that dock. It uses the dock's pin, side and width, and collapsing the dock hides both. `Rescan`, `Visual Critique` and `Inspect` bring the `Inspector` tab forward; a prompt you send or an approval that waits brings `Assistant` forward. With the Assistant closed or docked at the bottom, the inspector has its own pane and the toolbar button `Inspector` shows or hides it.
- **Before and After.** A page from a repository has a `Before | After` switch in the browser toolbar. `Before` is the site as it runs. `After` is the same page with the project's design system applied: the app adds one stylesheet with the system's custom properties to the running page and changes no file. `After` follows the design system, so a token you or the Assistant change shows on the page at once. The note below the page says how many properties the system changes, for example `Ferro Web v1.1.0 changes 4 properties`, or that the system matches the site. A site that defines none of the system's properties looks the same on both sides, and the note says so. The Assistant, CLI and MCP use `app_design_preview_set`, and `app_preview_status` lists each changed property with its value before and after.
- **The assistant changes the design system, not the repository.** While App Designer shows a repository, the assistant's design tools act on the project's design system, also when another system is open in the title bar, so each change shows on the After side. The assistant is told not to edit the repository, the `claude` harness cannot use its file-editing tools inside it, and `codex` runs read-only. If files in the repository changed during a turn anyway, the conversation lists them.
- **Components on the page.** `app_component_place` puts a component of the project's design system next to an element of the running page: `before`, `after`, as its `first` or `last` child, or in its place (`replace`). The component must have markup (see Component Definitions in `DESIGN_SYSTEM_SPEC.md`). `After` shows it; `Before` and the repository stay as they are. A placement is stored with the repository in the project, so it is there again when the page reloads, and it is refused when its anchor finds nothing on the page. If the site draws its page again and drops a placed component, the app puts it back. `app_component_placements` lists what is placed and what can be placed. `app_component_remove` takes a placement off. The note below the page counts what After adds, such as "changes 26 properties and adds 1 component".
- **Design this page.** With the app running, type `/design-page` in the Assistant, or choose the starter prompt `Design this page with its components`. The assistant looks at the page on show, says what it lacks, builds or reuses components of the project's design system, places them and checks the result. The order of work is in `AI_AND_MCP.md` under Designing a page. The repository does not change.
- **Placing a component by hand.** The inspector's `Components` tab lists the components that can be placed and the ones that are placed. To place one:
  1. Turn on `Inspect` and click an element of the page. The tab stays in front and shows the element and its path.
  2. Choose a `Position`: before it, after it, inside at the start, inside at the end, or in its place.
  3. Choose where it shows: `This page` or `Every page`.
  4. Press `Place` on a component.

  `Remove` takes one placement off. `Remove All…` asks first, and says how many of the components are on other pages. `Write to Repo…` opens the review of the components as code (see Components as code). A path counts only the site's own elements, so a placed component does not shift the path of an element beside it, and a placed component is not a place for another one. `app_inspector_set` with `tab=components` opens the tab, and `app_preview_status` gives the picked element's path as `inspector.picked`.
- **Making a component from an element.** A part of the site can become a component of the project's design system. In the `Components` tab:
  1. Turn on `Inspect` and click the element. The tab shows it under `Picked element`.
  2. Under `Make a component`, check the `Name` and the `Tier`. The app proposes both from what the site calls the element.
  3. Choose what happens to the element: `Replace it` shows the new component in its place on the After side. `Keep it` only saves the component.
  4. Press `Make Component`.

  The component keeps the element's own HTML and the site's CSS rules that apply to it, with the site's own values, so a width in percent stays a percentage and a rule inside `@media` stays there. Classes become the component's own (`fd-hero-copy`, `fd-hero-copy__lead`). A part takes the name the site's styles give it, without the words it shares with the whole: `hero-lead` inside `hero-copy` is `lead`. A part the site does not name is called after its kind of element. A rule the site has for every element, such as a reset, is written once for the whole component. Up to 12 short texts become properties with the site's text as their example. Every colour is taken from a token: the token with the same value, or else the nearest one. The tab then says what the component leaves out or approximates, and names the site of a stylesheet it could not read. The repository does not change; `Write to Repo…` puts the component into it like any other.

  What a component made this way does not have: ids, event handlers and scripts; background images and other files (rule 4 of Component Definitions in `DESIGN_SYSTEM_SPEC.md`); rules of a stylesheet from another site, which a page may not read; rules that depend on the state of an element around it, such as `.card:hover .title`; rules the site has for another appearance, such as a light theme, when the page was shown in the dark one; and animations the site defines with `@keyframes`. An element with more than 150 elements inside it is refused: pick a smaller part. `app_component_from_element` does the same for the assistant, with `name`, and `anchor` unless an element is picked.
- **The site's own components.** For a site that uses atomic design, the `Components` tab lists the site's components that the page on show has, under `Atoms`, `Molecules`, `Organisms`, `Templates` and `Pages`. The app reads the tier folders of the repository, then asks the running page where it shows each component.
  - **How the page knows.** A development build of React or Vue says which component drew each element, so run the site with its dev command. Without that, an element counts when its id, a class or `data-component` has the component's name, such as `site-header` for `SiteHeader`.
  - **`Make`** saves one as a component of the design system, under the site's name and in the tier of its folder. After then shows the component in the element's place. A component the page shows several times, such as a tag, is saved and the page stays as it is: place it where you want it.
  - **What cannot be made this way.** A component that draws several elements side by side, as most pages do, has no one element that is all of it; the row says so. Pick a part of it with `Inspect`. A component the design system already has shows `In the design system`.
  - **A pick knows the site's name too.** When the element you pick is all of one of the site's components, `Make a component` proposes that component's name and tier.
  - The list follows the page: on another page of the site it is read again. A line below it counts the site's components this page does not show.
  - `app_site_components` gives the assistant the same list, with each component's `anchor`, how often the page shows it (`on_page`) and how many elements it draws (`elements`).
- **The storybook.** `Storybook` in the `Components` tab opens one page with every component of the project's design system that has markup. The Design System screen shows the same page in its Components section: choose `Storybook` next to `Specimens` and `State Matrix`.
  - **What it shows.** One chapter for each tier, from `Atoms` to `Pages`, then `Other` for a component without one of the five tiers. Each component has its summary, the component itself with the example of each property, a table of its properties, its states and its markup.
  - **It writes itself.** The page is made from the components each time it opens, so it is never behind them. Nothing is stored, and a component without markup has no story.
  - **Both appearances.** `Dark` and `Light` at the top left switch the design system's values in the page. A component made from an element keeps the look of the appearance the site had when it was made (see Making a component from an element), and the other appearance shows that.
  - **Large components keep a desktop width.** An organism, a template and a page are shown 1024 px wide or wider. In a narrower window their frame scrolls sideways, and a line below it says so.
  - **Pictures.** A component can name a picture by its path in the site, such as `/media/logo.png`. The app shows it while the project's site runs in App Designer. The file in the repository shows it when the site serves the page, and not when you open the file from the disk.
  - `ds_storybook` gives the assistant and the CLI the chapters and the page: `ferro-designer ds storybook --system <id>`. With `html=false` it gives the chapters only.
- **A placed component belongs to a page.** A component shows on the page it was placed on, and not on other pages of the site where its anchor also finds an element. The page has the site's own name: its path, such as `/pricing`, and the route after `#` when the site keeps its pages there, such as `/#/pricing`. When the site shows another page, with or without a load, the app shows that page's components, and a picked element is dropped, because its path could find a different element there. The `Components` tab lists the components of other pages apart, each with its page, so you can remove them from any page. `Every page`, or `every_page=true` on `app_component_place`, shows a component on each page where its anchor finds an element; on a page where it finds none, the tab says so. A placement stored before pages existed counts as every page. `app_component_placements` gives the page on show and each placement's `page` and `on_this_page`.
- **Inspect an element.** A dashed outline follows the pointer. Click to select an element with a solid outline. Its colors stay visible, and the inspector pairs each computed value with its matching token. Press Escape to leave Inspect.
- **Review a live override.** Picking an element fills the editor. Editing **Proposed** updates the page while **Original** shows the value from the project's design system. The Commit button names that system, which can differ from the one open in the title bar. It becomes available when the token has a new or changed value.
- **Apps with their own window** (Swift, Xcode, Ferro) start and stop from the tab. Showing their window inside the tab is not built yet.

## 5. The Project and GitHub Tools

| Tool | Asks first | Description |
| :--- | :--- | :--- |
| `github_auth_status` | No | The signed-in GitHub account and the other available accounts. Never returns a token |
| `github_repos_list` | No | List the repositories the signed-in account can use. `owner` keeps one user or organization |
| `github_repo_create` | Yes | Create a repository, link it to a project and optionally clone it |
| `repo_clone` | No | Clone a repository into a new folder and link it, or link a folder that is already cloned. Never overwrites a folder |
| `project_list` | No | List the projects and their design systems |
| `project_create` | No | Create a project bound to a design system |
| `project_link_repos` | No | Link one or more repositories to a project |
| `project_sync_design` | Yes | Open design-sync pull requests in the linked repositories |
| `project_component_source` | No | List the files the components become in a repository, and what changes |
| `project_sync_components` | Yes | Open a pull request with the components as code in the repository's stack |
| `project_site_components` | No | List the components a repository already has, by tier of atomic design |

No tool lists the organizations of an account. `AI_AND_MCP.md` lists every tool and says which steps ask first.
