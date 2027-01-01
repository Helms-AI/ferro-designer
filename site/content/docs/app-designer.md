# App Designer

Your own running app, checked against the system.

<img src="../../shots/app.avif" width="2720" height="1720" alt="App Designer with 15 findings on a booking page. Each has a number on the page and a card in the list." loading="lazy">

## Start it

Choose a linked repository and press **Play** in the center. App Designer finds the command, such as `npm run dev`, or shows a plain `index.html`. The same button stops the preview.

Follow a link, then use **Back**, **Forward** or **Reload**. The toolbar shows the current address. The icons on the right switch between 1440, 820 and 390 pixels. With a design system linked, compare **Before** with **After** to see its effect on the page.

## Inspect a value

**Rescan** checks the repository against the system. To check a running page, choose **Inspect** and click an element. Each computed value appears beside its matching token, if there is one. Press Escape to leave Inspect.

Try a CSS variable override and compare the original and proposed values. Check the system named on the commit button. Committing changes that token wherever the system uses it.

## Start a new site

Ask your agent to run `repo_brief` on the project’s local repositories. Check the files and lines behind the proposed copy. Then ask for `site_create` with a name and the `story` or `scene` starter. Both use your design system. The scene starter adds a WebGPU stage.

The new site appears as a local repository. Read its `SITE.md`, edit the pages and run it in App Designer. Use `app_capture` to compare several viewport sizes and `app_accessibility` to check contrast and motion.

## Critique

**Visual Critique** reads the page and puts a number on each finding:

- colors, sizes and corners that aren’t in the system
- text with too little contrast
- targets that are too small
- text that is cut off

These checks run on your Mac without a model. If an agent or Ollama is there, it adds a few remarks on layout and rhythm.

In the sample above, it found 15. One was the button’s orange, and one was a navigation link only 18 pixels high.

## Fix

**Auto-Fix** makes a patch and keeps it in Staged Patches. Read it, then apply it to your copy or open a pull request.

## For your agent

Keep the app open for `app_preview_start`, `app_critique_run`, `app_inspect_element` and `app_snapshot`.

For a review you can reopen, ask for `designer_review` with the project, build revision, thread and artifact IDs. Use the same thread and artifact for the next build. In the assistant, open **Brief → Review evidence** and choose **Compare captures** on the newer review.
