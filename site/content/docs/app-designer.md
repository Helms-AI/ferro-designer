# App Designer

Your own running app, checked against the system.

<img src="../../shots/app.avif" width="2720" height="1720" alt="App Designer with 15 findings on a booking page. Each has a number on the page and a card in the list." loading="lazy">

## Start it

Choose a linked repository and press Run. App Designer finds the command, such as `npm run dev`, or shows a plain `index.html`. Look at 1440, 820 and 390 pixels wide.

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

The app must be open. `app_preview_start`, `app_critique_run`, `app_inspect_element` and `app_snapshot` are the ones to start with.
