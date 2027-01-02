# QuickRoll settings panel redesign — design

## Intent

Replace QuickRoll's settings panel — currently built entirely from raw
Blizzard widget templates (`UIPanelButtonTemplate` red pill buttons,
`UICheckButtonTemplate` checkboxes, manual pixel-offset anchoring) — with a
flat, modern-looking panel in the style of EllesmereUI/Wuber, and fix a
concrete layout bug along the way: the "Paste an item link..." label
overlaps the "Specific items" header above it because the gap between them
(10px) is smaller than the label's own rendered height.

This is the pilot for a two-addon effort (QuickRoll, then AH QuickPost).
Only QuickRoll is in scope here.

## Goals

- Flat rectangular panels/rows (solid color fills + thin 1px accent
  borders), no parchment/tooltip-border textures.
- Toggle-switch control replacing the three top checkboxes.
- A 4-segment control (Off / Need / Greed / Pass) per rarity row, replacing
  today's single cycling button — all four choices visible and one click
  away, with the item-rarity's own color (green/blue/purple) as a swatch.
- A 3-segment control (Need / Greed / Pass) per item-override row,
  replacing that row's own cycling button.
- Warm gold (`#c9a227`-range) as the single accent color.
- A fixed-height, scrollable item-override list that cannot overflow the
  panel regardless of how many items are in it — this also fixes the
  reported bug, by replacing ad hoc pixel offsets with a consistent
  vertical-spacing system.
- Preserve every existing behavior and setting exactly as-is: `Enable
  QuickRoll`, `Pop up "Always..."`, `Auto-confirm "will bind"` (including
  its v1.22 success/fail print), profile management (New/Delete/Make
  Default), rarity rules, item overrides, and the add-item box.

## Non-goals

- AH QuickPost's four panels — later phase, once this pilot is approved
  in-game.
- Rounded corners / custom texture art matching Wuber's exact "phone card"
  look — no tool in this session can produce clean, pixel-precise game
  texture assets; flat sharp-cornered shapes only.
- Any new settings, rules, or behavior beyond what exists today — this is
  a visual/layout change only.

## Anti-goals

- No new embedded library dependency (no AceGUI, no LibSharedMedia) — the
  whole point is removing default-Blizzard-chrome, not adding another
  dependency surface.
- No behavior that depends on another addon being present (e.g.
  conditionally reskinning via ElvUI) — QuickRoll's own 2026-12-23 history
  already shows what this kind of coupling costs; see its CLAUDE.md.
- No more manual magic-number pixel offsets for vertical layout — that
  pattern is what caused the overlap bug in the first place.

## Constraints

- Pure `CreateFrame`/Lua, built from solid-color textures
  (`SetColorTexture`/vertex-color tinting) only — no external image files,
  so the addon stays a single portable, CurseForge-safe package.
- Must not touch the AceDB-backed data model (`db`, `profile`,
  `raritySettings`, `itemOverrides`) — this is a UI-layer rewrite of
  `BuildOptionsPanel()` only.
- Interface: 16001 API surface (same client already targeted).

## Approaches considered

1. **Flat solid-color widget kit (chosen).** Everything built from plain
   solid-color textures and a small set of reusable constructors (panel,
   toggle, segmented control, list row). Zero external assets, fully
   portable.
2. **Custom rounded-art kit matching Wuber's exact look.** Rejected — needs
   real PNG texture assets nobody in this session can produce.
3. **Lean on an existing library (AceGUI, or conditional ElvUI skinning).**
   Rejected — adds a dependency, and addon-behavior-depends-on-another-addon
   is exactly the coupling that caused a real multi-day incident in this
   project before (see CLAUDE.md, 2026-12-23 through 2026-12-25).

Approved via an interactive mockup (gold accent, full-scale layout,
corrected 4-segment/3-segment controls) — see conversation; no separate
written approval needed beyond that.

## Decided specifics (from the approved mockup)

- Background: near-black flat fill (`~0.07, 0.07, 0.08`).
- Accent (gold): `~0.79, 0.64, 0.15`.
- Divider: thin 1px line (`~0.16, 0.16, 0.18`) between each section instead
  of boxed/backdrop sub-panels.
- Rarity swatches: actual WoW item-quality colors (`ITEM_QUALITY_COLORS`),
  not custom ones.
- Item list: fixed-height scroll frame, thin accent scrollbar thumb, rows
  with icon + name + 3-segment control + remove (×) — same as today's
  `CreateItemRow`, restyled.

## What's left to the builder

- New file `UIKit.lua` in QuickRoll's own folder (added to `.toc`, loaded
  before `QuickRoll.lua`) holding the reusable constructors (`UIKit.Panel`,
  `UIKit.Toggle`, `UIKit.Segmented`, `UIKit.Divider`, `UIKit.ItemRow`) —
  kept as its own file, not inlined into `QuickRoll.lua`, specifically so
  it can be lifted into AH QuickPost's folder largely as-is in the next
  phase, without yet creating a premature shared-library repo/dependency
  for just one consumer.
- Exact padding/spacing constants (not pinned by the mockup at the pixel
  level) — pick a small consistent set (e.g. 8/12/16px rhythm) and use it
  throughout rather than per-element magic numbers.
- `RefreshOptionsUI()` must keep working (called after profile switch,
  `/qr` commands, etc.) — rewire it to the new widgets' update methods.
