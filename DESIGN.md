# NiscalaSCP Design Direction (`DESIGN.md`)

NiscalaSCP pairs **Material Design 3** tonal surfaces and elevation discipline with **anti-slop** restraint for a focused, native macOS utility.

## Color & Surface Tokens

Source of truth: `Sources/MacSCPApp/Theme/MaterialTheme.swift`.

| Token | Light | Dark | Purpose |
| :--- | :--- | :--- | :--- |
| `primary` | `#1A73E8` | `#8AB4F8` | Single deliberate accent (active controls, focus ring, primary CTA) |
| `primaryContainer` | `#D4E3FC` | `#243D6B` | Tonal highlight for selected pills, active icon containers |
| `onPrimaryContainer` | `#0A387A` | `#D4E3FC` | High-contrast foreground on `primaryContainer` |
| `surfaceBackground` | `#F2F4F8` | `#17191E` | Window ground plane |
| `surfaceCard` | `#FFFFFF` | `#21242B` | Content panes, host cards, inspector cards |
| `surfaceContainerHigh` | `#E8EDF5` | `#2B2E38` | Segmented controls, chip backgrounds, quiet headers |
| `outlineVariant` | `black 9%` | `white 10%` | Hairline 1pt structural borders |
| `terminalBackground` | `#13151A` | `#13151A` | Always-dark PTY terminal (purpose: high ANSI/TrueColor legibility) |

## Anti-Slop + Material Design 3 Rules

1. **No default gradients or glow effects** (R-01, R-13): Keep surfaces solid tonal layers; reserve `primary` for active states and primary actions.
2. **Elevation has meaning** (R-12): Resting outlined cards sit flat (M3 Elevation Level 0, no resting drop shadow). Only active tabs or hovered cards lift subtly.
3. **Disciplined radius scale** (R-11): `12pt` for primary panes/cards, `10pt` for tab chips and icon badges, `6–8pt` for compact inputs and controls, `Capsule` only for status/protocol badges.
4. **No decorative emoji or generic AI icons** (R-04): Use domain-relevant SF Symbols (`dot.scope` instead of `sparkles`) and native `checkmark` indicators in menus instead of Unicode text prefixes.
5. **Status dots mark real state only** (R-19, R-31): Connection dots indicate live session states (connected, connecting, unsaved) with zero endless pulse animations.
6. **Honest states & real controls** (R-26, R-27): Every button performs a real action; empty, loading, and error states state the cause and the next action.
7. **Code comment hygiene**: Keep comments concise (one line explaining *why*, never *what*), no decorative banners or changelog narration.
