# Motion and curves

Durations, curves and springs are tokens, like colors.

<img src="../../shots/motion.avif" width="2720" height="1720" alt="The Motion section. Five durations from 90 to 600 milliseconds, and below them curves with two handles each." loading="lazy">

## Save a curve

```sh
fd ds set-token --system harbor --name ease.settle --dark-value "cubic-bezier(0.2, 0.9, 0.3, 1)" --type cubicBezier
```

The home page of this site lets you bend one and copy this line.

## Read a curve

The line goes from the start at the bottom left to the end at the top right. Steep means fast.

| The curve | Good for |
|---|---|
| Steep first, then flat | Things that arrive |
| Flat first, then steep | Things that leave |
| Flat at both ends | Things that move from one place to another |
| Goes above the top | A small overshoot. Use it rarely. |

## Save a whole entrance

```sh
fd ds set-motion --choreographies '[{"id":"card-settle","name":"Card settle","enter_ms":220,"exit_ms":160,"easing":"cubic-bezier(0.2, 0.9, 0.3, 1)"}]'
```

Your agent reads these, and uses them when it builds a screen.

## For people who want less motion

A new system fades instead of moving, for 120 milliseconds at most, with no scaling and no parallax. Change it with `--reduced-motion` and `--reduced-motion-max-ms`.
