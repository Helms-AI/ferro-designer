# Releases

Give a design system a version, so that people know what they have.

```sh
fd release preview
```

It shows the next version and its checksum, and changes nothing.

```sh
fd release cut --bump minor --confirm true
```

This raises `1.0.0` to `1.1.0`, writes the files for agents, and saves a copy in your vault. `--bump` is `patch`, `minor` or `major`.

## Also update the repositories

Add `--sync-repos true` to open a pull request in each repository of the project. That needs what [every sync needs](projects#open-the-pull-requests).

## Compare pictures

`ds_visual_regression` draws every component and compares it with a saved picture. Save the first ones with `action=save_baseline`. Then run it again after a change.

## See the past

`fd release history` lists each version, its checksum and where it was saved.
