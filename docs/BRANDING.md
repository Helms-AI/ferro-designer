# Ferro Designer — Logo, Branding & Theme Guide

## 1. Visual Family Cohesion (Ferro Ecosystem)

**Ferro Designer** belongs directly to the **FerroDisk** and **FerroCapture** visual family:
- **Container:** Dark brushed gunmetal forged-steel rounded macOS squircle with a machined cool-silver beveled rim catching crisp studio top-left lighting.
- **Centerpiece:** Heavy, sculptural, faceted beveled brushed-steel uppercase **`F`** monogram.
- **Signature Signal:** Precision recessed **`#dc2626`** crimson optical glow—tying Ferro Designer seamlessly to FerroDisk's diamond core and FerroCapture's shutter tally.
- **Differentiation:** Communicates **precision vector design, modular design systems, and live 3D forging** so all three icons harmonize naturally in the Dock, Finder, and menu bar.

## 2. Locked App Icon Selection & Concepts

> **Approved Decision (Phase 2 Locked):**
> - **Primary App Icon:** **Concept A — Bezier** -> promoted to `branding/ferro-designer-icon-1024.png`, `branding/ferro-designer-icon-512.png`, and `branding/AppIcon.icns`.
> - **Tray Icons:** `branding/tray-idle.svg` (monochrome template) and `branding/tray-active.svg` (with live `#dc2626` Bézier curve & anchor node).
>
> **What the app uses:** `scripts/bundle-macos.sh` puts `branding/AppIcon.icns` into the app. The tray icons and the wordmarks are drawn, and the app does not use them: it has no menu bar icon.

| Concept | File | Motif | Best Strength |
| :--- | :--- | :--- | :--- |
| **A — Bezier (Selected)** | `branding/concepts/icon-concept-a-bezier.png` | Faceted brushed-steel `F` with a machined pen-nib split and glowing `#dc2626` crimson Bézier curve passing through two silver square anchor nodes | Classic graphic/vector design identity immediately readable at `32px–64px` |
| **B — 3D Prism** | `branding/concepts/icon-concept-b-prism.png` | Isometric interlocking architectural `F` housing an inset glowing `#dc2626` wireframe prism/cube core | Best signals both modular design systems and live 3D Asset Forge |
| **C — Precision Caliper** | `branding/concepts/icon-concept-c-caliper.png` | Drafting divider/caliper bevels along the `F` stem with recessed crimson alignment laser axis and golden-ratio drafting arc | Sharpest architectural precision and quiet engineering restraint |
| **D — Vector Frame** | `branding/concepts/icon-concept-d-vector-frame.png` | Symmetrical faceted `F` framed by four machined corner vector-selection anchor squares + crimson diagonal spline & control-point jewel | Tightest Dock sibling harmony with FerroCapture's four corner viewfinder brackets |

## 3. Menu-Bar / System-Tray Glyph States

**Not built.** The app has no menu bar icon. The two glyphs are drawn for one:

| State | Asset | Visual Treatment |
| :--- | :--- | :--- |
| **Idle** | [`branding/tray-idle.svg`](../branding/tray-idle.svg) | Monochrome `currentColor` template (`1.75px` stroke): minimalist `F` framed by four corner vector anchor squares |
| **Active (AI / Audit)** | [`branding/tray-active.svg`](../branding/tray-active.svg) | Upper-right anchor square yields to a solid `#dc2626` active control-point jewel while generation or audit runs |

## 4. Wordmark Lockups

- Dark surfaces: [`branding/wordmark-dark.svg`](../branding/wordmark-dark.svg) (`#f1f5f9` `FERRO` + `#dc2626` `DESIGNER`, `#7c879b` subtitle)
- Light surfaces: [`branding/wordmark-light.svg`](../branding/wordmark-light.svg) (`#0f172a` `FERRO` + `#b91c1c` `DESIGNER`, `#64748b` subtitle)

## 5. Typography

The brand's fonts. A new design system names `Syne` and `IBM Plex Mono` in its type styles. The app ships `Syne` Bold (SIL Open Font License) for the wordmark in its top bar. It ships no other font, so `IBM Plex Mono` shows only where it is installed:

| Role | Font Family | Usage |
| :--- | :--- | :--- |
| **Display / Brand** | `Syne` Bold (OFL) | Wordmark, studio hero titles, empty states |
| **UI Sans** | Native OS (`SF Pro` / `Segoe UI Variable` / system sans) | Navigation, menus, buttons, inspectors, forms |
| **Technical Mono** | `IBM Plex Mono` Regular (OFL) | Token values (`OKLCH` / `HEX`), contract IDs, pixel dimensions, polycounts, file paths, CLI flags |

## 6. The Seven Built-In Palettes

The app has seven palettes. The studio's own window wears one of them, and `studio_set_palette` changes which. `gate_audit_wcag` checks all seven against WCAG 2.1.

| Theme ID | Mode | `radius_sm` | Canvas | Surface | Elevated | Border Subtle | Border Strong | Text Primary | Text Secondary | Text Muted | Accent | Accent FG | Success | Warning | Danger |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `ferro` | Dark | `4` | `#0b0d12` | `#131720` | `#1c212e` | `#272e3f` | `#3e4860` | `#f1f5f9` | `#a1adbf` | `#7c879b` | `#dc2626` | `#ffffff` | `#34d399` | `#fbbf24` | `#f87171` |
| `ferro-light` | Light | `4` | `#f8fafc` | `#ffffff` | `#f1f5f9` | `#e2e8f0` | `#94a3b8` | `#0f172a` | `#475569` | `#64748b` | `#b91c1c` | `#ffffff` | `#15803d` | `#b45309` | `#b91c1c` |
| `obsidian` | Dark | `4` | `#0b0f17` | `#121826` | `#1b2436` | `#243047` | `#3b4c6e` | `#e6edf3` | `#9fb0c8` | `#7c8ea8` | `#38bdf8` | `#08121f` | `#34d399` | `#fbbf24` | `#f87171` |
| `paper` | Light | `4` | `#f8fafc` | `#ffffff` | `#f1f5f9` | `#e2e8f0` | `#94a3b8` | `#0f172a` | `#475569` | `#64748b` | `#1d4ed8` | `#ffffff` | `#15803d` | `#b45309` | `#b91c1c` |
| `cobalt` | Dark | `4` | `#090d16` | `#111827` | `#1c2538` | `#263248` | `#3f5273` | `#f1f5f9` | `#a5b4cf` | `#7b8ba6` | `#60a5fa` | `#07101f` | `#22c55e` | `#f59e0b` | `#ef4444` |
| `cobalt-light` | Light | `4` | `#f3f8ff` | `#ffffff` | `#e6effc` | `#c9d8ef` | `#6e80a3` | `#080f20` | `#33435f` | `#4f6185` | `#1647ac` | `#ffffff` | `#006e5e` | `#7f5e00` | `#b4234a` |
| `high-contrast` | Dark | `2` | `#000000` | `#0a0a0a` | `#161616` | `#767676` | `#ffffff` | `#ffffff` | `#e5e5e5` | `#cccccc` | `#ffd400` | `#000000` | `#4ade80` | `#fde047` | `#ff6b6b` |

## 7. Which Files Exist

| File | State |
| :--- | :--- |
| `branding/ferro-designer-icon-1024.png`, `branding/ferro-designer-icon-512.png` | Made |
| `branding/AppIcon.icns` | Made, and used by the macOS app |
| `branding/tray-idle.svg`, `branding/tray-active.svg` | Made, not used |
| `branding/wordmark-dark.svg`, `branding/wordmark-light.svg` | Made, for documents |
| A Windows `.ico` file and Windows tray icons | Not made |
| A Linux `hicolor` icon set | Not made |
