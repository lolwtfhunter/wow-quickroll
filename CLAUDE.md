# QuickRoll - project notes

Lightweight WoW addon: auto Need/Greed/Pass on loot rolls by rarity or
specific item, plus an optional bind-on-pickup auto-confirm. This file is
operational notes for working on the repo itself, not user-facing
documentation (see README.md for that).

## Local dev/test setup (per machine - worked on from multiple machines,
kept in sync via the `master` branch on GitHub, same convention as the
sibling AH QuickPost project)

- Dev repo and installed-addon path are machine-specific. This machine:
  dev repo at `C:\Users\hunte\Claude\wow-quickroll`, installed copy at
  `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\QuickRoll\`,
  deployed via `.\deploy.ps1`.
- Installed copy is **not symlinked** - `deploy.ps1` copies the `.toc`/
  `.lua`/`.xml` files into the installed AddOns folder. After editing, run
  it, test in-game, then commit and push to `master` as normal.
- `git pull` at the start of a session, `git push` at the end - no other
  sync mechanism between machines.
- Client flavor: "Forever" (private/custom server), interface 16001 - see
  AH QuickPost's own CLAUDE.md for this client's other documented
  nonstandard API behavior (`GetRealmName()` returning `""` instead of
  `nil`, etc.) - `CharKey()` here already guards against that specific one.

## IMPORTANT: WTF/SavedVariables is synced via Google Drive - this causes
## real data-loss symptoms, confirmed, not hypothetical

**This is very likely the actual cause of "I lose my settings when I
relaunch WoW" reports for this addon (and potentially any other addon on
this account) - not a QuickRoll code bug.**

- `C:\Program Files (x86)\World of Warcraft\_forever_\WTF\Account\LOLWTFHUNTER\SavedVariables\QuickRoll.lua`
  (and its `.bak`) are symlinks into
  `C:\Users\hunte\My Drive\WowSync\_forever_\Account\LOLWTFHUNTER\SavedVariables\`
  - a Google Drive-synced folder, apparently set up to share account-wide
  saved data (profiles, settings) across this user's two machines. Two
  `.local.bak`/`.bak.local.bak` files from 2026-12-20 next to the symlinks
  look like leftovers from whatever process created the symlinks
  (replacing what was there locally before).
- **Confirmed evidence this causes real data loss**: on 2026-12-22, with
  the installed addon code (confirmed NOT synced - a real local file,
  recently modified, containing the full profile/migration system) clearly
  able to write `profiles`/`charProfile`/`defaultProfile`/
  `promptOnUnhandledRoll`/`autoConfirmBind` fields, the actual on-disk
  `QuickRollDB` (read at 20:43, file modified that same day at 14:04) still
  showed only the OLD pre-profile flat shape (`raritySettings`,
  `itemOverrides`, `enabled` - nothing else). The addon's own `EnsureDB()`
  unconditionally sets `promptOnUnhandledRoll`/`autoConfirmBind` the first
  time it's ever nil, every single login - their total absence here, with a
  same-day modify time, means a write that definitely should have happened
  either never reached disk or was reverted after the fact. This matches
  the well-documented class of bug from syncing a *live* game saves folder
  via Dropbox/OneDrive/Google Drive: the sync client's own file-locking or
  upload/download timing can race against the game's own save-then-rename
  write pattern, silently dropping or reverting a write.
- **This also plausibly explains the still-unresolved "bind-on-pickup
  auto-confirm doesn't fire even though the setting is on" reports** (see
  the "Bind-on-pickup auto-confirm" section below) - if the setting was
  toggled on, then WoW was relaunched to test it, and Drive's sync reverted
  the saved file to an older copy (without `autoConfirmBind = true`) in the
  gap between those two things, the NEXT login would silently load back to
  `autoConfirmBind = false` with no visible warning - looking identical to
  "the setting didn't take effect" from the player's side, even though they
  genuinely turned it on each time.
- **User's chosen approach (2026-12-22): keep the Drive sync, but be
  careful about exit timing** - use a real "Exit Game" (not alt-F4/task-
  killing the client) before relaunching or switching machines, and avoid
  having the game open on both machines at the same time, so Drive has a
  real, uninterrupted window to sync before the next session reads the
  file. If settings losses keep recurring even with careful exits, the
  Drive sync itself (not the addon) should be the next thing questioned -
  don't re-litigate the addon's own save-handling code again without first
  re-checking whether the on-disk file actually reflects the last session's
  real changes (same evidence-gathering approach as above: read the live
  SavedVariables file directly and compare against what the addon's own
  `EnsureDB()`/`EnsureProfile()` should have produced).
- **For testing any setting's effect going forward, prefer testing within
  the SAME login session (toggle it, test it immediately, no relaunch)
  before concluding a fix doesn't work** - this sidesteps the disk/sync
  round-trip entirely, since a checkbox's `OnClick` writes straight to the
  in-memory `db`/`profile` table that the rest of the addon already reads
  from, independent of whatever's on disk.

## Bind-on-pickup auto-confirm: known-unreliable popup detection on this
## client - still under investigation

The "Looting X will bind it to you" confirmation Blizzard normally shows
via `StaticPopupDialogs["LOOT_BIND"]` does not reliably match that expected
key/wording on this "Forever" client - this has already gone through three
rounds of fixes, each closing one gap but not the whole problem:

- **v1.1**: added a fallback matching `StaticPopupDialogs[which].text`
  against "bind it to you" case-insensitively, for when the key itself
  isn't `"LOOT_BIND"`.
- **v1.2**: a real reported item (Frayed Abomination Stitching) showed
  standard "will bind it to you" wording but matched NEITHER the key nor
  the v1.1 text fallback (confirmed: no diagnostic print appeared at all,
  meaning the whole function returned false silently) - likely because this
  server's version of the dialog sets `.text` to a function rather than a
  plain string. Added a `LOOT_BIND_CONFIRM` event watcher recording the
  exact slot Blizzard's own client flags as needing confirmation, with the
  fallback requiring `data` to match that exact slot within 2 seconds - an
  earlier draft of this used a looser "any numeric `data` within
  `1..GetNumLootItems()`" check, caught by `regression-guardian` as a false-
  positive risk (an unrelated popup with a coincidentally small numeric
  `data` during an open loot window could get silently eaten and the wrong
  slot auto-confirmed) before it ever shipped.
- **Still reported failing after v1.2**, with the Google Drive sync issue
  above now a live suspect for WHY (see above) rather than the detection
  logic itself. A temporary, not-yet-committed diagnostic build
  (unconditional prints: every `LOOT_BIND_CONFIRM` event, and every
  `StaticPopup_Show` call while the loot window is open, including
  `db.autoConfirmBind`'s live value at that moment) is deployed as of
  2026-12-22 to gather hard evidence on the NEXT attempt, specifically
  testing within one continuous session first per the guidance above. Once
  real evidence comes back, remove the diagnostic prints before shipping
  whatever the actual fix turns out to be - don't leave debug-only prints
  in a tagged release.
