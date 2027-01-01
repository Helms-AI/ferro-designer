# Tokens

Name a value once, and use the name everywhere.

## Three tiers

| Tier | What it is | Example |
|---|---|---|
| Primitive | A raw value | `palette.steel.950` is `#0b0d12` |
| Semantic | What the value is for | `color.canvas` |
| Component | Where it is used | `button.primary.bg` |

Change a semantic token, and every component that uses it follows.

## Change one

```sh
fd ds set-token --system harbor --name color.accent --dark-value "#0ea5e9" --type color
```

A name that doesn’t exist yet is added.

## Make a ramp from one color

```sh
fd ds tonal-ramp --seed "#0ea5e9" --prefix tide
```

This adds eleven tokens, from `palette.tide.50` to `palette.tide.950`, with even steps in lightness.

<img src="../../shots/colors.avif" width="2720" height="1720" alt="The Colors section. An eleven-step blue ramp, and below it seven pairs of text and background that all pass." loading="lazy">

## More than color

Type styles, spacing, corner radius, shadows, density, layout grids, motion, icon rules, chart colors and microcopy rules are part of the system too. Each has a section in the app and its own [tools](tools).

## Start from something you have

- `ds import` reads a file or pasted text.
- `project adopt-system` reads the values of a linked repository.
- `ds explore-directions` asks a model for three art directions, and changes nothing until you choose one.

`ds import` doesn’t read web addresses.
