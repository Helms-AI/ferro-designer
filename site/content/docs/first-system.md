# Your first design system

Make one, change a color, and take it to your code.

These steps use the command. The app and your agent do the same things, and share the same files.

```sh
alias fd="$PWD/ferro-designer/plugin/runtime/ferro-designer"
```

## 1. Make a system

```sh
fd ds create --name Harbor --template ferro-core --select true
```

It starts with 39 tokens and five components: Button, Input, Badge, MetricCard and NavBar. Use `--template blank` to start with less.

## 2. Change the accent

```sh
fd ds set-token --system harbor --name color.accent --dark-value "#0ea5e9" --type color
```

If the app is open, it changes at once.

## 3. Check the contrast

```sh
fd ds contrast
```

The answer lists each pair of text and background with its ratio, and `failing` counts the ones below your limit. `fd ds fix-contrast` moves those colors until they pass.

## 4. Take it to your code

```sh
fd ds-export --target web-css --system harbor
```

You get JSON, with the CSS in `content`. See [the other formats](export).

## Where it is

Everything is in one folder, `harbor.ferro-ds`. You can read it, and put it in Git. See [where things are kept](storage).
