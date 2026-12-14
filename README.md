# QuickRoll

A lightweight World of Warcraft addon that automatically rolls Need, Greed,
or Pass on loot, so you don't have to click through the same decision every
time.

## Features

- **Master on/off toggle** - `/qr on` / `/qr off`, or the checkbox in Options.
- **Rules by item rarity** - set a default action (Need / Greed / Pass) for
  Green (Uncommon), Blue (Rare), and Purple (Epic) items independently.
- **Per-item overrides** - always Need, Greed, or Pass on a specific item
  (e.g. always Greed on Scourgestones), regardless of its rarity rule. Add an
  item by pasting a shift-clicked item link or typing its item ID.
- If your configured choice isn't actually legal for a given roll (e.g. set
  to Need but you can't Need it), it falls back to Greed, then Pass -
  never errors, never leaves the roll stuck.
- Anything without a matching rule (including items left "Off") falls
  through to the normal manual Need/Greed/Pass popup - QuickRoll only acts
  where you've told it to.

Only automates your own roll decisions on your own loot prompts - it has no
effect on anyone else's rolls.

## Usage

Type `/qr` (or `/quickroll`) to open the settings panel.

## Installation

Copy the `QuickRoll` folder into your WoW `Interface/AddOns/` directory.
