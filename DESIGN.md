---
version: 1.0
name: SimLab-Instrument-Dark
description: "An anodized-graphite precision electronics workbench for STM32F103 3D simulation. Depth comes from a quiet four-step neutral surface ladder and hairline rules rather than heavy outlines or glowing accents. High-contrast titanium-white primary buttons replace neon fills; a single restrained oscilloscope-teal signal color is reserved strictly for live state, waveforms, active indicators, and focus."

colors:
  stage: "#0c0d0f"
  shell: "#111316"
  panel: "#16181c"
  surface: "#1c1f24"
  hover: "#24282e"
  active: "#2c3138"
  hairline: "#23272e"
  hairline-strong: "#323740"
  bevel-top: "rgba(255,255,255,0.07)"
  ink: "#eceef1"
  dim: "#9aa0a8"
  mute: "#737b85"
  cta: "#e8eaee"
  cta-hover: "#f4f5f7"
  cta-pressed: "#cfd4da"
  on-cta: "#0f1114"
  signal: "#5cb5a5"
  signal-deep: "#2d6d63"
  signal-soft: "rgba(92,181,165,0.10)"
  amber: "#d49f54"
  crimson: "#cf6969"
  sage: "#6eb08c"
  syntax-keyword: "#8ab4d8"
  syntax-number: "#d6a76c"
  syntax-function: "#7dc2b3"
  syntax-string: "#9ab892"
  syntax-comment: "#666d76"

typography:
  ui-sans: "Microsoft YaHei UI, Segoe UI Variable Text, Segoe UI, Noto Sans CJK SC"
  mono: "Cascadia Mono, Consolas, DejaVu Sans Mono"
  title: { size: 18px, weight: 600 }
  heading: { size: 13px, weight: 600 }
  body: { size: 13px, weight: 400 }
  compact: { size: 12px, weight: 400 }
  meta: { size: 11px, weight: 400 }
  micro: { size: 10px, weight: 400 }

rounded:
  chip: 3px
  control: 4px
  card: 5px
  popup: 7px

spacing:
  base: 4px
  tight: 6px
  gap: 8px
  panel-x: 16px
  panel-y: 12px
  popup-x: 20px
  popup-y: 18px
---

## 1. Visual Theme & Atmosphere

SimLab is an embedded hardware engineering instrument, not a SaaS marketing card grid. The aesthetic draws from precision test equipment (Saleae Logic, modern oscilloscopes) and restrained dark developer workspaces (`Linear`, `Raycast`, `Warp`):

- **Quiet anodized shell**: neutral obsidian-graphite surfaces with zero blue-cast murkiness, keeping the deepest tone (`stage`) strictly behind the 3D PCB bench, code editor, and oscilloscope traces.
- **No plastic glow or mint-candy flood**: chromatic teal is rationed to live signals, active tab indicators, focus rings, and hardware states. Primary actions use crisp titanium-white (`cta`) with obsidian ink (`on-cta`).
- **Tactile physical contrast in 3D**: distinguish matte epoxy packages and warm-grey ABS breadboard plastic from satin clearcoated PCB solder mask and crisp metallic pads/headers.

## 2. Color Palette & Roles

| Token | Hex | Role |
|---|---|---|
| `stage` | `#0c0d0f` | 3D viewport background, waveform plots, code editor, recessed readouts |
| `shell` | `#111316` | Top title bar, left activity rail, bottom status bar |
| `panel` | `#16181c` | Command bar, explorer sidebar, monitor sidebar, popup shells |
| `surface` | `#1c1f24` | Secondary buttons, experiment cards, subtle inset containers |
| `hover` / `active` | `#24282e` / `#2c3138` | Interactive elevation states |
| `hairline` | `#23272e` | Structural dividers and quiet control borders |
| `hairline-strong` | `#323740` | Popup edges, active outlines, bevel accents |
| `ink` / `dim` / `mute` | `#eceef1` / `#9aa0a8` / `#737b85` | Primary text, secondary copy, metadata and shortcuts |
| `cta` / `on-cta` | `#e8eaee` / `#0f1114` | Primary action buttons (`运行`, `首次闪灯引导`, `重启并断在此处`, dialog confirm) |
| `signal` | `#5cb5a5` | Live running state, waveform traces, focus rings, active tab underlines |
| `amber` / `crimson` / `sage` | `#d49f54` / `#cf6969` / `#6eb08c` | Warnings/unmatched breakpoints, errors/conflicts, ready/pass feedback |

## 3. Typography Rules

- UI text uses the native Chinese-friendly sans stack (`Microsoft YaHei UI` → `Segoe UI Variable Text`).
- Monospace (`Cascadia Mono` → `Consolas`) is reserved strictly for C code, memory addresses, register hex values, pin names, timestamps, and byte counts.
- Hierarchy relies on value contrast (`ink` vs `dim` vs `mute`) and modest weight (`600` for section headers), never shouting with neon color across entire headings.

## 4. Component Stylings

- **Primary Button (`cta`)**: titanium-white `#e8eaee` fill, `#0f1114` text and SVG icon fill, `4px` radius, zero border.
- **Secondary Button**: `#1c1f24` fill, `1px #262a31` hairline, `#eceef1` text, lifts to `#24282e` on hover.
- **Flat / Ghost Tool Button**: transparent default, quiet `#24282e` fill on hover, zero border.
- **Cards (Experiments / Parts)**: `#1a1d21` lift over `#16181c` shell, subtle `#252930` border, generous padding, muted monospace pin labels on the right rather than glowing badges.
- **Callout / Guidance Panels**: neutral elevated surface (`#1a1d21`) with a `2px` left semantic indicator bar (`signal`, `amber`, or `crimson`) instead of full green-tinted bordered boxes.
- **Popups & Dialogs**: `#16181c` panel, `7px` radius, `1px #323740` edge, subtle top highlight, restrained drop shadow (`shadow_size = 18`, offset `(0, 6)`).

## 5. Layout Principles

- Base grid `4px`. Consistent panel gutters (`16px` horizontal, `12px` vertical).
- Outer chrome (`shell` `#111316`) frames working rails (`panel` `#16181c`), funneling attention inward to the darkest stage (`#0c0d0f`).
- Every popup must remain usable and unclipped at `1000x640`.

## 6. Depth & Elevation

1. **Level 0 (`stage` `#0c0d0f`)**: recessed canvases (3D floor, scope, code buffer).
2. **Level 1 (`shell` `#111316`)**: perimeter bars.
3. **Level 2 (`panel` `#16181c`)**: sidebars, command strip, modal ground.
4. **Level 3 (`surface` `#1c1f24`)**: controls and cards, separated by tonal lift + hairline.
5. **Level 4 (Floating overlays)**: tightened shadow + crisp `1px` bezel edge.

## 7. Do's and Don'ts

- **Do** keep `play` / `stop` SVG icons tinted dynamically so outlines and fills stay legible on both dark and titanium-white buttons.
- **Do** reserve `signal` teal for genuine state, data traces, and active navigation marks.
- **Do** separate 3D materials by roughness and metallic contrast (matte breadboard `0.78`, matte epoxy `0.66`, satin solder mask `0.40` + clearcoat `0.24`, metallic pads `0.24`).
- **Don't** wrap every nested group in bright rounded boxes ("box inside box").
- **Don't** use pastel pink/purple editor themes on a dark industrial workbench.
- **Don't** tint entire guidance cards solid dark green or outline them in bright cyan.
- **Don't** alter 3D coordinates, pad maps, hitboxes, or smoke-test assertions when polishing visuals.

## 8. Responsive Behavior

- Tested at both `1000x640` minimum desktop window and `1600x1000` wide desktop.
- Popup minimum sizes remain strictly below `1000x640` margins.
- Overflowing file names and status lines trim with ellipsis and expose full tooltips.

## 9. Agent Prompt Guide

When adding a new SimLab panel or dialog:
- Build against `UiTheme.gd` (`Design.STAGE`, `Design.BG`, `Design.PANEL`, `Design.CARD`, `Design.INK`, `Design.DIM`, `Design.MUTE`, `Design.CTA`, `Design.ACCENT`, `Design.callout()`).
- Use `Design.popup_box()` for `PopupPanel` and `primary` button kind only once per view/bar for the primary action.
