# Contrast

Every pair of text and background is checked two ways.

```sh
fd ds contrast --mode both
```

## Two measures

- **WCAG 2.1** is the ratio that laws and standards use. The limit is 4.5 to 1 for AA.
- **APCA** follows how people see light text on dark. The limit is Lc 60.

A pair passes when it meets both.

## Fix the ones that fail

```sh
fd ds fix-contrast
```

It moves the text color, not the background, and keeps the hue. In our test it changed the accent `#0ea5e9` to `#45bdff`, so that it also works as small text.

**A new system doesn’t pass as it comes.** With the `ferro-core` template, four of seven dark pairs are below the APCA limit. Run the fix once.

## Be stricter

Set the limits to AAA with `fd ds set-guardrails`. The badge at the top of the app then says whether you meet them.
