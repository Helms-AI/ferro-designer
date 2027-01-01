# Projects and pull requests

One system, many repositories, and a pull request for each.

## Link a repository

```sh
fd project create --name Harbor --system harbor
fd project link-repos --project harbor --repos your-name/harbor-web --local-path ~/code/harbor-web
```

The path is a copy that you already have. The app can also clone it for you.

## Find what has drifted

```sh
fd audit --repo ~/code/harbor-web
```

Each finding has a file, a line and the nearest token:

```text
src/app.css:1:75  Hardcoded color #0b1220 not in active design system; nearest token is palette.steel.900 (#131720).
```

## Look before you change

`repo_diff_preview` shows what a sync would write. `repo_heal_drift` makes a patch and keeps it in a list. Nothing in your copy changes until you apply it.

## Open the pull requests

**Sync Design to Repos** makes a branch, a commit and a pull request in each repository. It never pushes to your main branch.

It needs three things:

1. `gh`, signed in.
2. Storage Sync, turned on in Settings.
3. Your yes. See [what needs approval](approvals).

It stops if your copy has changes that aren’t committed.

## What each kind of repository gets

The type is found by itself. A web project gets `tokens.css`, a SwiftUI project a Swift file, and a WinUI project a resource dictionary.
