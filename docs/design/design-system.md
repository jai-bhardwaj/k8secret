# K8Secret design system

Status: **proposal for review**. Nothing here is in the app yet. The mockups in [`mockups/`](mockups/index.html) show every screen; the plan to build it is in [`implementation-plan.md`](implementation-plan.md).

This replaces the 0.7.x look: the luminous radial canvas, frosted glass panels, the dimensional sidebar icons, the per-module colour washes and the white pill buttons. Behaviour stays. Every rule in [`docs/interaction-audit.md`](../interaction-audit.md) still holds, and the sections below say where each one lives in the new components.

Reference points: Linear (density, neutral surfaces, one accent, quiet motion) and Raycast (the palette, key caps everywhere, footers that say what Return does). It should look like a tool that people with no patience for decoration keep open all day.

---

## 1. Principles

Each principle comes with the rule that enforces it. If a design choice can't point to one of these rules, it doesn't go in.

| Principle | The rule |
|---|---|
| **Dense** | Body text is 13 pt. A list row is 48 pt for two lines. List and detail sit side by side down to a 780 pt window (as today). Padding comes from the 4 pt scale and never goes over 24 pt inside a pane. |
| **Fast** | Nothing animates for more than 200 ms, except the progress bars and the log stream. A poll redraws only what changed and shows no spinner. Switching screens (⌘1–9) has no transition. |
| **Keyboard-first** | Every action has a key or sits in ⌘K. Each shortcut appears on screen as a key cap: in the tooltip, in the sidebar on hover, in the footer of every menu and on the default button. Focus is always visible (§9). |
| **Calm** | Surfaces are neutral grey. Colour means one of three things: **state** (ok, warn, bad, info), **the accent** (focus, selection, the default button) or **the cluster** (its identity colour). Nothing else gets a colour. Healthy numbers stay in the text colour. |
| **Honest** | A write always says where it lands: object, namespace, cluster. A destructive confirm puts Cancel on Return. Production gets marked everywhere, not just in a colour. |

---

## 2. Colour

### 2.1 Surfaces and text

Surfaces are opaque. Glass, gradients and blur are gone from the main window. Depth comes from stepping between surfaces (chrome → base → raised → overlay), plus a hairline and, for overlays only, a shadow.

| Token | Dark | Light | Used for |
|---|---|---|---|
| `bg.chrome` | `#0F1012` | `#F6F6F7` | Titlebar, sidebar, status bar, settings nav |
| `bg.base` | `#141518` | `#FFFFFF` | The content panel (list and detail) |
| `bg.raised` | `#1A1B1F` | `#FAFAFB` | Cards, panels, stat cards |
| `bg.overlay` | `#1F2025` | `#FFFFFF` | Menus, palette, dialogs, sheets, toasts |
| `bg.inset` | `#0C0D0F` | `#F3F4F6` | Inputs, code and log wells |
| `fill.hover` | white 4.5 % | black 4 % | Row and button hover |
| `fill.selected` | white 7.5 % | black 6 % | Selected item without keyboard focus; highlighted menu item |
| `fill.pressed` | white 10 % | black 9 % | Pressed |
| `line.subtle` | white 6 % | black 6 % | Dividers inside a surface |
| `line` | white 9 % | black 9 % | Control borders |
| `line.strong` | white 14 % | black 15 % | Hovered control borders |

Text has four levels. Contrast ratios below are WCAG 2.x, measured against each surface (computed, not estimated).

| Token | Dark | on base / raised / overlay | Light | on base / raised / chrome |
|---|---|---|---|---|
| `text.1` primary | `#EDEEF0` | 15.7 / 14.8 / 14.0 | `#17181B` | 17.8 / 17.0 / 16.4 |
| `text.2` secondary | `#A3A6AE` | 7.5 / 7.1 / 6.7 | `#55585F` | 7.1 / 6.8 / 6.6 |
| `text.3` tertiary | `#878A94` | 5.3 / 5.0 / 4.7 | `#6E717A` | 4.9 / 4.7 / 4.5 |
| `text.4` disabled, glyphs only | `#55585F` | 2.6 | `#A9ACB3` | 2.3 |

Rule: `text.1`–`text.3` all clear **4.5:1** on every surface they appear on, so even metadata passes AA. `text.4` is never used for words you need to read: only separators, disabled labels and placeholder glyphs (exempt under WCAG 1.4.3).

### 2.2 Accent

One accent, an indigo. It no longer follows the cluster colour. That way "focused" and "selected" look the same on every cluster, and the cluster colour keeps a single meaning.

| Token | Dark | Light | Contrast |
|---|---|---|---|
| `accent` (text, rings, tab underline) | `#8B92FF` | `#4F55D9` | 6.7 on dark base; 5.8 on white |
| `accent.fill` (primary button) | `#565EE8` | `#4F55D9` | white label 5.1 / 5.8 |
| `accent.soft` (focused selection, Modified tag) | `#747CFF` at 16 % | `#4F55D9` at 10 % | — |
| `accent.ring` (focus ring) | `#8B92FF` at 60 % | `#4F55D9` at 55 % | ≥ 3:1 against neighbours |

### 2.3 State

| Token | Dark | Light | Contrast on base (dark / light) | Meaning |
|---|---|---|---|---|
| `ok` | `#4CC38A` | `#18794E` | 8.2 / 5.4 | Running, ready, succeeded |
| `warn` | `#E3A64B` | `#946200` | 8.5 / 5.2 | Rolling, pending, restarts, pressure > 60 % |
| `bad` | `#F27474` | `#C93035` | 6.5 / 5.3 | Failed, crash-looping, pressure > 85 %, destructive |
| `info` | `#6FA8F7` | `#2862C7` | 7.5 / 5.7 | Completed, neutral notices |
| `danger.fill` | `#C8383E` | `#C93035` | white label 5.1 / 5.3 | The rare filled destructive button |

Each state has a `-soft` partner (the hue at 13 % dark, 9–13 % light) as the background behind tags and tinted log lines. Text on a soft background uses the full-strength hue, which keeps the ratios above.

Metric hues are data kinds, not states: `cpu` uses the `info` blue and `memory` is violet (`#B38BFA` / `#7344D4`). A metric goes `warn`/`bad` only past the pressure thresholds. That keeps today's rule that "nothing is wrong" isn't news.

### 2.4 Cluster colour and production

Cluster colour is **identity**, not decoration. It appears in exactly four places:

1. A **2 pt strip** across the top edge of the window.
2. The **dot** in the cluster pill (with a 3 pt halo at 16 %).
3. The dot beside the cluster in the switcher, the Launcher, Settings and confirm dialogs.
4. The dot in the Live Tail window's titlebar.

It never tints surfaces, text, selection or buttons.

Palette (the same in both themes): Graphite `#878A94`, Blue `#4C8DF6` (default), Violet `#8E6CF0`, Teal `#2BB3A3`, Green `#4CC38A`, Amber `#E3A64B`, Orange `#F0784A`, Red `#E5484D`.

**Production** is a per-cluster switch in Settings → Clusters, not a colour choice:

- **Red is reserved for production.** Turning the switch on sets the colour to Red and locks the swatches. Turning it off brings back the colour chosen before.
- The top strip turns **diagonally striped** red. That reads as "production" even with colour blindness and in greyscale screenshots.
- A **`PROD` tag** follows the cluster name in the toolbar pill, the switcher, Settings, the Live Tail titlebar and every confirm dialog.
- Every confirm dialog on a production cluster adds a red line: "This is a production cluster."
- Suggested on first sight: a context whose name contains `prod` or `prd` gets a one-time prompt to mark it.

Migration from 0.7: `ocean → Blue`, `violet → Violet`, `mint → Teal`, `amber → Amber`, `rose → Red + Production on`. Rose was labelled "good for prod", so treating it as production keeps the user's intent.

### 2.5 Syntax (YAML, logs)

| Token | Dark | Light |
|---|---|---|
| key | `#A3A9FF` | `#4F55D9` |
| string | `#7DD3A8` | `#18794E` |
| number | `#E8B86B` | `#9A5B00` |
| bool / null | `#F09DC0` | `#B4307A` |
| comment | `#6E717A` italic | `#8A8D95` italic |
| punctuation | `#878A94` | `#6E717A` |

---

## 3. Type

System fonts only: SF Pro for UI and SF Mono for anything a machine wrote. Sizes are in points, with tracking from SF's own optical sizes unless noted.

| Token | Size / line | Weight | Use |
|---|---|---|---|
| `title` | 20 / 26 | Semibold, −0.012 em | Detail-pane name, Overview title |
| `heading` | 15–16 / 20 | Semibold | Health sentence, Settings pane title |
| `section` | 14 / 18 | Semibold | List title, modal title |
| `label` | 12.5 / 16 | Semibold | Section headers inside a pane |
| `body` | 13 / 18 | Regular; Medium for names | Rows, buttons, menu items |
| `small` | 12 / 16 | Regular | Row metadata, help text, crumbs |
| `caption` | 11.5 / 14 | Medium | Column headers, sidebar section labels, tags, status bar |
| `stat` | 22 / 26 | Semibold, −0.02 em, tabular | Stat card value |
| `mono` | 12 / 20 (code), 11.5 (inline) | Regular / Medium | Namespaces, images, ports, keys, values, YAML, logs |

Rules:
- **Sentence case everywhere.** No uppercase section labels (0.7 used tracked caps; they're gone).
- **Numbers are tabular** wherever they can change: counts, ages, ratios, CPU, timestamps.
- Resource **names** are SF Pro Medium; their **namespaces** are SF Mono in `text.3`. The two read as different kinds of thing at a glance.
- **Names wrap** at `-`, `.` and `/` (a zero-width break after each separator), up to two lines in rows, and middle-truncate past that. In the detail header they wrap without limit and are selectable. This is the audit's "Names" rule, unchanged.

---

## 4. Spacing, radius, elevation

**Spacing** on a 4 pt grid: `2, 4, 6, 8, 10, 12, 14, 16, 20, 24, 32`. Common values: row padding 7 × 10; pane padding 16–24; gap between cards 10–12; gap between sections 22.

**Radius** comes in five values:

| Token | Value | Used for |
|---|---|---|
| `r.xs` | 4 | Tags, key caps |
| `r.sm` | 6 | Buttons, inputs, rows, menu items (chips use 5) |
| `r.md` | 10 | Cards, panels, popovers, the content panel, toasts |
| `r.lg` | 14 | Modals: palette, dialogs, sheets, Settings |
| `r.full` | ∞ | Dots, switches |

**Elevation** has four levels. Overlays get a shadow; nothing else does.

| Level | Surface | Edge | Shadow (dark / light) |
|---|---|---|---|
| 0 | `bg.chrome` | — | — |
| 1 | `bg.base`, `bg.raised` | `line.subtle` hairline + 1 pt top highlight | 0 1 2 black 35 % / 6 % |
| 2 | Menus, tooltips, hover cards, the Live Tail pill | 1 pt ring white 7 % / black 8 % | 0 8 24 black 45 % / 12 % |
| 3 | Palette, dialogs, sheets, toasts | 1 pt ring white 9 % / black 9 % | 0 24 72 black 60 % / 18 % |

A level-3 overlay dims the window with a scrim (dark `#050608` at 52 %, light `#14161C` at 36 %). Clicking the scrim closes the overlay, as it does today.

---

## 5. Iconography

- **SF Symbols**, one weight (Regular), at 16 pt in rows and buttons, 14 pt in small buttons, 12 pt in chips. The mockups use stroked stand-ins for the same glyphs.
- **Monochrome.** Icons take the colour of their text: `text.3` at rest, `text.1` on hover and selection. The 0.7 "dimensional" multicolour cubes and module hues are retired.
- Sidebar glyphs: Overview `square.grid.2x2`, Deployments `square.3.layers.3d`, Pods `shippingbox`, CronJobs `clock`, Services `arrow.left.arrow.right`, Ingresses `globe`, Secrets `lock`, ConfigMaps `slider.horizontal.3`, Events `waveform.path.ecg`.
- Actions: Live Tail `text.alignleft` + dot (custom), Restart `arrow.counterclockwise`, Shell `terminal`, Delete `trash`, Edit `pencil`, Reveal `eye`/`eye.slash`, Copy `doc.on.doc`, YAML `doc.text`, Refresh `arrow.triangle.2.circlepath`, Settings `slider.horizontal.2.square` (or `gearshape`), Port forward `powerplug`, Production `exclamationmark.shield`.
- Every icon-only button has a VoiceOver label and a tooltip (§7.14).

---

## 6. Motion

The names and the Reduce Motion behaviour stay the same as `Motion.swift`. The timings get shorter and the curve changes.

| Token | Duration | Curve | Used for |
|---|---|---|---|
| `motion.state` | 0.12 s | expo-out `(0.22, 1, 0.36, 1)` | Hover, press, toggles, reveal, tag changes |
| `motion.list` | 0.18 s | expo-out | Rows entering or leaving |
| `motion.panel` | 0.20 s | expo-out in, 0.14 s ease-in out | Menus, palette, dialogs, sheets, toasts |
| `motion.progress` | 0.5 s | ease-in-out | Rollout bars, counts, meters |

Rules:
- **Only opacity and a short travel** (popovers 4 pt from their anchor; modals scale 0.98 → 1). No springs on colour or opacity. Springs only move things, and in this system nothing needs one.
- **Screens don't transition.** ⌘1–9 swaps content in one frame.
- **Pulsing** (a tag's dot) means "in progress" and nothing else.
- **Reduce Motion** turns everything off, including the pulse and the skeleton shimmer, through `respectsReduceMotion()` at each window root (unchanged).

---

## 7. Components

Each component lists its states. "Hover / focus / pressed / disabled" means the same treatment everywhere:

- **Hover:** `fill.hover`, with the border going to `line.strong` where there is one.
- **Focus:** a 2 pt `accent.ring` outside, offset 2 pt.
- **Pressed:** `fill.pressed`, or 6 % darker on filled buttons. No scaling.
- **Disabled:** 42 % opacity, no shadow, no hover.

All of these are in [`09-components.html`](mockups/09-components.html).

### 7.1 Buttons

All 28 pt tall (small: 24 pt), radius 6, 13 pt Medium, 11 pt horizontal padding, optional 14 pt leading icon and trailing key cap.

| Style | Look | When |
|---|---|---|
| **Primary** | `accent.fill`, white label, inner top highlight | The one action Return performs. At most one per surface. |
| **Secondary** | `btn` surface + `line` border | Everything else that is a real button: Live Tail, Restart…, Shell, Add Key. |
| **Danger** | `danger.fill`, white label | Only when the destructive action *is* the default. Today that never happens, so this style is reserved. |
| **Danger soft** | Red label, red 32 % border, no fill; hover `bad.soft` | Destructive actions: Delete…, the action button in destructive confirms. |
| **Ghost** | No fill or border, `text.2` | Low-weight actions in a header: Import, Export .env, Discard…, Edit YAML. |
| **Icon** | 28 × 28, `text.3`, no chrome until hover | Refresh, copy, wrap, more. Always with tooltip + VoiceOver label. Toggled: `accent` glyph on `accent.soft`. |
| **Chip** | 22 pt, radius 5, 11.5 pt, `line` border | Small actions inside rows: Live Tail, Restart…, `:8080`, Open, Retry. |

Rules carried over from the audit:
- **The filled button is the one Return presses.** In destructive dialogs that is Cancel (§7.12).
- Labels that open a confirmation end with `…` ("Restart…", "Apply…", "Delete…").
- The default button shows its key cap (`↵`, or `⌘↵` in multi-line editors). Cancel in a sheet shows `esc`.
- No grey system (`.bordered`) buttons anywhere.

### 7.2 Key caps

18 pt tall, radius 4, `kbd` fill (white 7 % / black 4.5 %), `line.subtle` border, 11 pt Medium `text.2`. One glyph per cap: `⌘` `K`, not `⌘K`. On filled buttons the cap turns white at 18 %.

### 7.3 Inputs, search and filter

28 pt, radius 6, `bg.inset`, `line` border, a leading 14 pt search glyph in `text.3`, placeholder `text.3`.

- **Focus:** the border turns `accent` and gains a 3 pt `accent.soft` halo.
- **Invalid:** a `bad` border and halo, plus a help line under the field in `bad` saying what to do ("This key exists. Edit it from its row.").
- **List filter:** shows `⌘` `F` at its trailing edge while empty. ⌘F focuses it. Esc clears it, then a second Esc leaves the field. ⌘F is turned off while an overlay is open (unchanged).
- Secret and code inputs use SF Mono 12.5.

**Segmented control:** 2 pt inset track (`fill.hover`). The selected segment is white (light) or white 12 % (dark), with no sliding animation over 0.12 s. **Switch:** 30 × 18, `accent.fill` when on. The production switch uses `danger.fill`.

### 7.4 List column

Width 380 pt (was 320), 320 pt below a 1,120 pt window (was 280), single pane below 780 pt (unchanged). The wider column fits two-line names without middle-truncating them. From top to bottom:

1. **Header**, 48 pt: title (`section`), then the scope as a button ("19 in payments ⌄") that opens the namespace menu, then optional trailing icon buttons (+ New).
2. **Filter bar**: the filter field, plus optional chips (the Pods "All / Unhealthy" filter).
3. **Column header** (optional), 26 pt, `caption` `text.3`, between `line.subtle` rules.
4. **Rows.**
5. **Footer**, 30 pt: count and status ("66 pods · 2 unhealthy"), and the `↑` `↓` hint.

### 7.5 List rows

Two lines, minimum 48 pt, radius 6, 7 × 10 padding, inset 6 pt from the column edge.

- **Line 1:** status dot (8 pt) · name (`body` Medium, wraps at separators, at most 2 lines) · trailing value or status tag.
- **Line 2:** namespace (mono) · data · age, in `small` `text.3`, joined by `·`.

| State | Look |
|---|---|
| Rest | Transparent |
| Hover | `fill.hover`; the favourite star appears bottom-right |
| Selected, list not focused | `fill.selected` |
| **Selected, list focused** | `accent.soft` + a 2 pt `accent` bar inset on the leading edge |
| Starred | Star stays visible in `warn` |
| Rolling | A 2 pt progress bar drawn *over* the bottom edge, so the row doesn't grow |

The difference between selected and focused matches Finder and Mail: you can always tell where the arrow keys will act. Hover never changes height, weight or position. Status dots: `ok`, `warn`, `bad`, `info`, or a hollow ring for kinds without state (Secrets, ConfigMaps).

### 7.6 Tags (status pills) and dots

20 pt, radius 4, 7 pt padding, 11.5 pt Medium, an optional 6 pt dot, colour on its `-soft` fill. Variants: ok, warn, bad, info, neutral (`fill.selected`/`text.2`), accent ("Modified"), outline (the secret type), mono (labels like `app=checkout-api`).

- State is form before number. "CrashLoopBackOff" is a tag, while "3/3" is plain tabular text. Healthy counts don't get a tag.
- The dot pulses only for in-progress states (Rolling, ContainerCreating).
- **`PROD` tag**: 18 pt, `bad.soft` fill, `bad` text, 10.5 pt Semibold, +0.04 em tracking, uppercase (the one exception to sentence case).

### 7.7 Stat cards

`bg.raised`, radius 10, `line.subtle` hairline, 76 pt minimum height, 11 × 14 padding. Label (`small` `text.3`), value (`stat`, with an optional `<small>` suffix in `text.3`: "3 / 3", "182 m"), sub-line (`caption` `text.3`). Optional pieces:

- A **sparkline** (72 × 22, top right), last 10 samples, coloured by metric hue.
- A **meter** (4 pt bar).
- **Link** cards (open a list) show `→` top right and get a `line.strong` border on hover.

Cards sit in a grid of 4 (Overview: 2 × 4). All cards in a row are the same height (unchanged rule).

### 7.8 Tabs

Text tabs on a `line.subtle` baseline, 34 pt tall, 18 pt apart, 13 pt Medium. Inactive tabs are `text.3`, hover `text.1`, active `text.1` with a 2 pt `accent` underline. An optional count goes in a small neutral badge ("Pods 3"). Proposed: ⌃Tab / ⌃⇧Tab cycles tabs (listed as "Later" in the audit), with the hint shown at the right end of the tab bar.

### 7.9 Sidebar

**Expanded (220 pt).** On `bg.chrome`. Sections are Workloads, Network, Config and Cluster, with `caption` labels in sentence case. Rows are 28 pt, radius 6: icon, label `text.2`, and a count in `text.3` at the trailing edge.

| State | Look |
|---|---|
| Hover | `fill.hover`, label `text.1`, **the count changes to its shortcut** (`⌘` `3`) |
| Selected | `fill.selected`, label `text.1` Medium, icon `text.1` |
| Warning count | Count in `bad` (Events with warnings) |

The footer holds port forwards: a green live dot, `:8080 → checkout-api` in mono, and ✕ (Stop) on hover with a tooltip.

**Collapsed (52 pt rail)** via ⌘\, and automatically below 980 pt. Icons only, 36 × 32 targets, section breaks drawn as 20 pt hairlines. A red 6 pt dot on the Events icon means warnings. **Hover card:** a level-2 surface beside the icon with the name, count and shortcut. It appears after the tooltip delay with no travel. As in the audit, the flyout opens only with ⌘\, never on hover.

### 7.10 Toolbar (titlebar) and status bar

44 pt unified titlebar on `bg.chrome`, from left to right:

1. Traffic lights.
2. Sidebar toggle (icon button, ⌘\).
3. **Cluster pill:** dot + name + `PROD` (if production) + `⌃⌄`. Opens the switcher (⌃⌘K).
4. A `/` separator in `text.4`.
5. **Namespace pill:** folder icon + name + `⌄`. Opens the namespace menu.
6. A flexible space.
7. **Search pill:** 280 pt, `fill.hover`, "Jump to…" and `⌘` `K`.
8. Refresh (⌘R) and Settings (⌘,) icon buttons.

Pills are 28 pt, radius 6, transparent until hover. Open: `fill.selected`. The `cluster / namespace` pair reads like a path, which is what it is.

**Status bar**, 26 pt, `caption` `text.3`, segments split by 12 pt hairlines: `● Connected · staging-eu-west` | Watching | Refreshed 2s ago | Kubernetes 1.31.4 … CPU 41% | Mem 58% | v0.8.0.

### 7.11 Command palette (⌘K)

A level-3 modal, 640 pt wide, 72 pt below the titlebar, radius 14, over the scrim.

- **Field:** 52 pt, 15 pt text, 20 pt search glyph, and a trailing scope tag ("All namespaces").
- **Groups:** Resources, Actions, Go to, each with a `caption` label. Items are 38 pt: icon, title (matched letters in `accent` Semibold), subtitle (namespace, `text.3`), and a trailing kind tag.
- The **highlighted item** gets `fill.selected`, its icon turns `text.1`, and it shows `↵`.
- **Footer** (36 pt, `fill.hover`): `↵ Open` on the left; `↑↓ Move` and `esc Close` on the right. The footer always says what Return will do.
- Empty: "No matches for "chekc"." with a suggestion line ("Try a namespace or a kind: pods, svc"). Ranking stays fuzzy and exact-match-first (unchanged). "Switch cluster →" keeps its own icon.

### 7.12 Cluster switcher (⌃⌘K) and namespace menu

Both are level-2 popovers hanging 4 pt under their toolbar pill, radius 10. They aren't modal: there is no scrim, and a click outside closes them.

- **Switcher** (400 pt): a search row with `⌃⌘K`, then the group "Clusters in ~/.kube/config". Rows are 44 pt: coloured dot, name, `PROD` tag, a mono sub-line (`eks · eu-west-1 · 1.31`), a ✓ on the current cluster, and `⌃⌘1…9` key caps. Footer: `↵ Switch`, `↑↓`, `esc`. The highlight is always visible, including with ≤ 4 clusters (audit fix kept).
- **Namespace menu** (300 pt): a search row, "All namespaces", a divider, then namespaces in mono with pod counts. ✓ on the current one. Typing filters, ↑/↓ move, Return chooses (unchanged).
- During the guided tour, Esc ends the tour rather than closing the switcher (unchanged).

### 7.13 Panels, sheets and dialogs

All are in-window level-3 modals (not NSSheets, for the same reason as today: the app draws its own surfaces). Radius 14, `bg.overlay`.

- **Header** (sheets): 14 pt Semibold title, context in `text.3` ("to checkout-api-env"), and a close icon button.
- **Footer**: `fill.hover` band, help text on the left, buttons on the right with the default button last.
- **Esc** closes or cancels. **Return** does the default action and never reaches a control outside the panel (unchanged).

**Confirm dialog** (460 pt, `role=alertdialog`):

1. A 32 pt tone tile (`bad.soft` + trash, `warn.soft` + alert, `info.soft` + restart).
2. The title as a question naming the object: "Delete pod checkout-api-7d9f8c6b5-x2kqp?"
3. One or two sentences on the effect.
4. A **target box**: Kind / Namespace / Cluster (with dot and `PROD`).
5. Optionally, a **change list** (+ added, ~ changed, − deleted).
6. On production, the red line "This is a production cluster."

Buttons:

| Dialog | Left | Right (filled, ↵) | Esc |
|---|---|---|---|
| Destructive | **Danger soft** action ("Delete Pod", "Apply 3 Changes") | **Cancel** | Cancel |
| Safe | **Cancel** (secondary, `esc`) | The action ("Restart") | Cancel |

Destructive dialogs take first responder away from any text view underneath, so Return answers the dialog (unchanged).

### 7.14 Tooltips

One tooltip for the whole app (unchanged mechanism: `Tooltip.swift`, drawn on the window's top layer). 26 pt tall, radius 6, 12 pt. In both themes it is a dark chip (`#2A2B31` dark, `#1F2025` light) with `#EDEEF0` text, so it always stands apart from what it covers. It can include key caps: "Refresh `⌘` `R`". It appears after 500 ms, at once within the 600 ms warm window, sits 6 pt under the control (above it near the bottom edge), stays inside the window, and hides on any click, key or scroll.

### 7.15 Toasts

A level-3 surface, bottom-right, 20 pt inset, 360 pt wide, radius 10: a state icon, a title (Semibold), a message (`text.2`), optional chips, and a dismiss ✕.

- **Success:** names where the write landed ("payments / checkout-config on staging-eu-west"). Disappears after 4 s; stays while hovered.
- **Error:** stays until closed, offers **Copy error**, and VoiceOver announces it (unchanged). Proposed: Esc dismisses the newest toast (audit "Later").
- **Undo toast** (proposed, audit "Later"): after Stop port forward, "Stopped :8080 → checkout-api · Undo".

### 7.16 Empty, loading and error states

All three are centred in the pane they replace: a 40 pt glyph tile (`fill.selected`, or `bad.soft` for errors), a title in 13.5 pt Semibold, one sentence in `text.3` (max 300 pt), and at most two buttons.

- **Empty:** says what would show up and how ("No secrets in payments. Secrets you create here, or with kubectl, show up at once." + [All namespaces]).
- **Loading:** skeleton rows in the real row shape (dot + bar), plus a "Reading pods…" line with a 14 pt spinner. Only shown for loads the user asked for. Polls never show it.
- **Error:** the cause in the server's own words, then a hint ("dial tcp …: i/o timeout. Your VPN may be off."), and **Retry** as the primary button (Return retries, unchanged).
- **Disconnected** window: the same layout, full pane.

### 7.17 Detail pane

- **Header:** crumbs (`cluster › namespace › Kind`, `small` `text.3`, each one a link), the name (`title`, wraps, selectable), and actions right-aligned. A meta line follows: state tag, then facts joined by `·`, with owner links in `accent`.
- **Tabs** (§7.8).
- **Body:** 18 × 24 padding with sections spaced 22 pt apart. A section header is `label` + count + right-aligned ghost actions. Content sits in panels: tables (38 pt rows, actions appear on hover) and key/value grids (160 pt key column).
- **Deployments:** a replicas stepper (− n +) with **Apply** disabled until the value changes, then Live Tail, Restart…, and ⋯ (Edit YAML, Copy name, Stop… = scale to 0). Apply never holds Return for the window (unchanged fix).

### 7.18 Secrets

- Values are masked as 16 `•` in mono `text.3`, so a masked value never gives away its length.
- **Row actions on hover:** Reveal, Copy, Edit, Delete (red glyph). Each has a tooltip; Copy's says "hidden from clipboard history, cleared after 45 s".
- **Revealed:** the value in `text.1` mono, selectable, and a countdown tag ("Hides in 24s", with a ring). The eye toggles to `eye.slash` on `accent.soft`. One value at a time; it hides after 30 s (unchanged).
- **Staged edits:** a Modified key (key in `accent`, `Modified` tag, Undo chip), a New key (`ok`, `New`, Undo) and a deleted key (struck through, `Will be deleted` in `bad`, Undo).
- **Staged bar:** a level-2 bar floating at the pane's foot: "3 changes staged — not on the cluster until you apply", with **Discard…** (ghost, confirms with Cancel as default) and **Apply…** (primary, confirms). It's destructive only when keys are deleted (unchanged).
- A line under the table restates the safety rules ("Values stay masked…").
- Header actions: Import (paste only), Export .env, **Add Key `⌥⌘N`**.

### 7.19 YAML viewer and editor

- **Viewer** (YAML tab): a code well (`bg.inset`, radius 8), a gutter with line numbers in `text.4`, syntax colours (§2.5), and Copy and Edit at the tab bar's trailing end. Short manifests start top left (unchanged).
- **Editor** (a modal 86 % wide, 64 pt from the top and bottom):
  - Header: "Edit YAML", a mono path (`secret / payments / checkout-api-env`), "Applied as one write, on the version you opened", and a `Modified · n lines` tag.
  - Gutter: changed lines carry a 2 pt `accent` marker, and the current line gets `fill.hover`.
  - Footer: validity and cursor position on the left; **Close `esc`**, then **Apply… `⌘↵`** (primary).
  - Colours as you type, no smart quotes. A failed Apply keeps the text. Closing with edits asks first (all unchanged).
  - Proposed: `⌘↵` for Apply (today it has no shortcut); a diff before Apply (audit "Later").

### 7.20 Live Tail

Its own window (unchanged), with the same chrome rules.

- **Titlebar:** "Live Tail", then a mono `payments / checkout-api`, a `4 pods` tag, and the cluster pill (dot, name, `PROD`) at the trailing end.
- **Toolbar** (44 pt):
  - Search field (⌘F, Esc clears) showing "3 matches".
  - Level chips (Error, Warn, Info, Debug) with live counts. An on chip takes its level's soft fill.
  - Wrap (toggled icon), Copy visible, Clear.
  - Pause / **Resume** (secondary).
- **Stream** (SF Mono 12 / 20):
  - Each line: timestamp `text.3` · pod suffix in that pod's hue · level (10.5 pt Semibold; `bad` / `warn` / `text.3`) · message.
  - Error lines get a `bad.soft` row tint; warn lines a half-strength `warn.soft` tint.
  - Search hits are marked with `warn.soft` and a 1 pt ring.
  - Pod hues come from a fixed 6-colour list (blue, violet, green, amber, teal, orange), assigned in pod-name order so they don't change between sessions.
- **Following / paused:** scrolling up pauses. A level-2 pill shows "Paused · 38 new lines" with **Jump to bottom** (primary), and Jump to bottom follows again (unchanged fix).
- **Status bar:** state, pod count, line count, "12 earlier lines dropped ⓘ", and the active filter.

The pod Logs tab uses the same line format inside the detail pane, plus a container picker, a range picker, a filter, a **Follow** switch, Copy, and **Open in Live Tail**.

### 7.21 Settings (⌘,)

A level-3 sheet (760 × 560) with its own sidebar: General, Clusters, Keyboard, About. Esc closes it (unchanged).

- **General:** Appearance (System / Light / Dark), Take the tour, Send feedback. Proposed (tagged in the mockup): reveal duration, clipboard clear time, automatic update checks.
- **Clusters:** a collapsible card per kubeconfig context with a colour swatch row, the **Production** switch, and the proposed **Read-only** switch.
- **Keyboard:** a read-only reference of every shortcut, grouped Go / Cluster / Lists and panels.
- **About:** version, update check, licence.

Each row is a title, a one-line description (`text.3`) and a control on the right.

### 7.22 Launcher and Welcome

The Launcher (⌘N) reuses the switcher's row anatomy at modal size, with the title "Open a cluster". Welcome, Tour and Boot use the base surfaces with no canvas. Boot keeps its timing but draws the mark on `bg.chrome`, not a hero gradient.

---

## 8. Wording

Kept from the audit, plus a few new rules:

- **Cluster**, not context. **Live Tail**, never "Logs" as an action (the tab stays "Logs"). **Apply…** for any write that confirms.
- **Sentence case** for everything: buttons, titles, menu items, labels. Kind names keep Kubernetes casing (ConfigMap, CronJob).
- **Titles are questions** in confirms ("Delete pod x?"). Buttons are verbs naming the thing ("Delete Pod", "Apply 3 Changes"), never "OK" or "Yes".
- **`…`** after any label that opens another step.
- **Say where.** Writes name the object, namespace and cluster: in confirms, in toasts and in errors.
- **Numbers with units, not prose:** "3 / 3 ready", "9 restarts in the last hour", "182 m", "412 Mi". Ages are short (`2d`, `14m`).
- **Errors** give the server's message first, then one human hint. Never "Something went wrong".
- **No exclamation marks, no emoji, no "please".** Empty states say what would appear and how it gets there.

---

## 9. Accessibility

- **Contrast:** all text tokens are ≥ 4.5:1 on their surfaces (§2.1, §2.3), and white on accent and danger fills is ≥ 5:1. Focus rings and the selection bar are ≥ 3:1 against their neighbours.
- **Never colour alone:** state has a word or tag as well as a dot. Production has the `PROD` tag and the striped strip as well as red. Diff lines have `+ ~ −`. Log levels are written out.
- **Focus** is always visible: the 2 pt ring on controls, the accent bar on focused list selection, and the highlighted row in menus. Keyboard focus starts in the list when a screen opens.
- **VoiceOver:** every icon button has a label. Rows read as "checkout-api, Running, 3 of 3 ready, payments". Tags are part of the row's label. Toasts are announced. Dialogs use `alertdialog` semantics with the title as their label.
- **Reduce Motion** removes all animation (§6). **Increase Contrast** raises `line` to 20 % and `text.3` to the `text.2` value, and gives controls a 1 pt border.
- **Hit targets** are ≥ 24 × 24 pt, and 28 pt for primary controls. Rows are clickable across their full width.
- **Dynamic sizes:** layouts hold up to a 14 pt base (the "Larger" text size). Rows grow and don't clip.
- **Secrets:** masked by default, revealed one at a time, kept out of clipboard history and cleared after 45 s (unchanged). Revealed values are never announced by VoiceOver unless focused.

---

## 10. What changes and what stays

| Area | 0.7.1 | New |
|---|---|---|
| Window | Radial tinted canvas, glass everywhere | Opaque neutral surfaces, an inset content panel |
| Cluster colour | Paints the whole canvas; the accent follows it | 2 pt strip + dots; red and stripes reserved for production |
| Accent | Per-cluster | One indigo |
| Sidebar | Multicolour 3-D icons, large rows | Monochrome symbols, 28 pt rows, shortcuts on hover |
| Buttons | White pill, soft pill, capsules | 6 pt-radius primary / secondary / ghost / danger soft / icon / chip |
| Type | Tracked caps labels, 26 pt pane titles | Sentence case, 14 pt list titles, 20 pt detail titles |
| Motion | 0.15–0.25 s easeOut + springs | 0.12–0.20 s expo-out, no springs |
| **Behaviour** | — | **Unchanged.** Every audit rule holds. New behaviour (⌘↵ Apply, ⌃Tab, Read-only, the extra settings, Esc on toasts, the undo toast) is marked *proposed* and needs a separate yes. |
