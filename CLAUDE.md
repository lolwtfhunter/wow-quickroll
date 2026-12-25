# QuickRoll - project notes

Lightweight WoW addon: auto Need/Greed/Pass on loot rolls by rarity or
specific item, plus an optional bind-on-pickup auto-confirm. This file is
operational notes for working on the repo itself, not user-facing
documentation (see README.md for that).

## Profile edits are live, not a save/cancel flow - a deliberate rejection

The user asked (2026-12-23, prompted by confusion while debugging the
persistence issue below) whether changing a setting away from what the
active profile currently holds should auto-create a new profile with a
name/save/cancel prompt, instead of writing straight into the active
profile. Evaluated via `ux-gamer-advisor` and rejected:

- There's no "canonical" profile value distinct from "whatever's currently
  written" in this architecture - a control's live state IS the profile's
  value, always. Building "diverged from X" would need an entirely new
  snapshot/dirty-tracking layer across every settings widget, just to
  support one dialog.
- Profiles exist specifically so one change updates every character sharing
  them - a prompt firing on every edit fights that exact use case.
- No comparable addon (Blizzard's own Edit Mode, TSM, Auctionator, DBM)
  does this for a shared-profile system; all apply live and leave profile
  management (new/rename/switch) as an explicit, separate action.

Smaller fix shipped instead: a one-time help line next to the Profile
dropdown in both this addon and AH QuickPost's shared `BuildProfileSection`,
explicitly reminding the player that edits apply to every character
currently assigned to that profile - addresses the real underlying worry
("am I about to change this for my other characters too?") without
restructuring how settings get written.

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

## RESOLVED (2026-12-23): SavedVariables never restored on cold login - a
## confirmed WoW Forever client bug, not a QuickRoll bug, not Google Drive

**Root cause, finally confirmed**: this is a documented bug in the "WoW
Forever" client itself - `SavedVariables` are written to disk correctly,
but the client's native post-load "restore" step (which normally injects
the saved table back into the corresponding global right after an addon's
files finish executing) silently does nothing on a cold client start. Not
addon-specific, not QuickRoll-specific - confirmed by multiple independent
sources hitting the identical symptom on this exact client (Interface
16001): [ForeverSVFix](https://github.com/nobewayo/ForeverSVFix) ("addon
SavedVariables are written correctly but are not restored by the client's
normal SavedVariables loader"), and Blizzard/Forever forum threads
reporting "SavedVariables appear to be written correctly to disk, but are
not loaded when WoW Forever Beta is started from a closed state,"
reproduced with a minimal test addon (not addon-specific) and confirmed via
our own even-more-minimal canary addon (`ZTestSave`, three lines of Lua,
built specifically to rule out anything QuickRoll-shaped - it failed to
persist too, identically).

**This also fully explains the "bind-on-pickup auto-confirm doesn't fire
even though the setting is on" reports from the same investigation** -
`autoConfirmBind` was being correctly toggled and correctly written to
disk every time, just never actually loaded back in on the next cold
login, so every retest started from a silently-reset `false` with no
visible warning. Same bug, same fix, no separate investigation needed.

**Red herrings chased before finding this, for anyone revisiting this
file**: Google Drive sync (a real, separately-existing, heavily-engineered
cross-machine sync system lives at `C:\Users\hunte\My Drive\WowSync\`, with
its own extensive `CLAUDE.md` - genuinely worth knowing about for other
reasons, see its own 620-unresolved-conflicts health-check finding below,
but it turned out `QuickRoll.lua` wasn't even symlinked into it at the
time this bug was being chased); a malformed `## Version: 1.2.1-debug`
string; per-character addon-enablement gaps (real, and worth having fixed,
but not the cause here); a hypothesized server-side addon whitelist (no
evidence for this ever existed - correctly pushed back on by the user).
The thing that actually cracked it: asking to "explore online as well as
other installed addons for the solution" - a web search for the exact
symptom turned up the Blizzard/Forever forum threads and the
`ForeverSVFix` project within a couple of searches, after extensive local
file-system investigation had already ruled out everything on this end.

**The fix, implemented in both `QuickRoll.toc` and `deploy.ps1` (v1.4)**:
since the SavedVariables file's own content is just plain, directly-
executable Lua (`QuickRollDB = { ... }`), and the client's NORMAL per-file
addon-loading (execute every file listed in the `.toc`, top to bottom) does
work correctly on this client - only the special post-load "restore"
step is broken - the fix bypasses that broken step entirely:

1. `deploy.ps1` creates a symlink,
   `Interface\AddOns\QuickRoll\QuickRollDB_Restore.lua`, pointing at the
   account's real live save file (auto-detected via
   `WTF\Account\*\SavedVariables\QuickRoll.lua` - not hardcoded to one
   account, so this works on any machine/account without editing).
   Idempotent - only (re)creates the link if it's missing or points
   somewhere else; safe to re-run every deploy.
2. `QuickRoll.toc` lists `QuickRollDB_Restore.lua` as a normal file,
   **before** `QuickRoll.lua` - so the client executes it as ordinary Lua
   code (setting `QuickRollDB` from the real prior session's data) before
   `QuickRoll.lua`'s own `EnsureDB()` ever runs, making its `x = x or
   default` pattern correctly see and preserve the restored values instead
   of starting fresh.
3. `## SavedVariables: QuickRollDB` is kept in the `.toc` too - the WRITE
   side of the native mechanism was never actually broken (confirmed
   throughout this whole investigation: the file always had fresh,
   correct content on disk after every session), only the restore/load
   side was.

**On the exact mechanism, be precise about what's actually confirmed vs.
quoted from elsewhere**: the common, well-documented WoW addon convention
("SavedVariables are ready by the time your own file executes, that's why
`MyAddonDB = MyAddonDB or {}` works everywhere") is real and normally
true - a `regression-guardian` review of this exact fix pushed back
reasonably hard on the premise for exactly this reason. What's actually
confirmed here isn't a theoretical claim about Blizzard's general loading
order, it's a direct empirical result from *this specific client*: a
`PLAYER_LOGOUT`-time snapshot (temporary diagnostic, since removed) showed
`EnsureDB()`'s own unconditional field-sets (`profiles`, `charProfile`,
`defaultProfile`, `promptOnUnhandledRoll`, `autoConfirmBind` - all set via
`x = x or default`, guaranteed non-nil after `EnsureDB()` runs on *any*
client) were STILL nil at that exact moment, in the same session they'd
have had to be set in for the addon to function at all that session. That
only happens if `QuickRollDB` was empty (or missing the right shape) at
the moment `EnsureDB()` ran - i.e., not yet restored - regardless of
whatever the general rule is supposed to be elsewhere. The `ForeverSVFix`
README and the Blizzard/Forever forum threads describe the same symptom on
the same client and interface version, and give the same reasoning for why
treating SavedVariables as a plain loaded file works around it - that's
corroborating evidence this client specifically has this bug, not the
primary evidence that it does.

**Known residual risk, accepted deliberately**: this fix trades a
resilient-but-broken native loader (which just silently leaves the global
empty rather than erroring, which is itself the whole problem) for a hard
dependency on reading the *live, actively-overwritten* save file as a
normal addon file. If that file is ever read while WoW itself is mid-write
to it (a real possibility given the same save-then-rename pattern this
project's own Google Drive investigation already documented elsewhere),
the resulting Lua syntax/load error would abort `QuickRollDB_Restore.lua`'s
own chunk - WoW's addon loader moves on to the next `.toc` file regardless
(confirmed general client behavior: one file erroring doesn't block
sibling files in the same addon from still loading), so `QuickRoll.lua`
itself would still load and function, just with the type-guarded fresh-
table fallback added to its own top line for exactly this case - a visible
Lua error that session, not silent data loss, and nowhere near as bad as
the guaranteed-every-login total reset this fix replaces. Revisit if Lua
errors from this specific file are ever actually reported.

**This fix is specific to this one machine's account name at symlink-
creation time** (resolved dynamically by `deploy.ps1`, not baked into the
committed files) - if this repo is ever cloned onto a machine with a
different WoW account name, `deploy.ps1` will auto-detect and link the
right path on its own next run; no manual step needed as long as the
addon has saved at least once already (a brand-new install with no prior
save file yet will warn and skip creating the link until after the first
save - re-run `deploy.ps1` once after that first logout).

**If this regresses or a similar report comes back for a different field/
setting**: don't re-litigate from scratch - re-verify `QuickRollSettingsDB_Restore.lua`
still exists as a real symlink in the installed `AddOns\QuickRoll\` folder,
still points at the correct account's live save file, and is still listed
*before* `QuickRoll.lua` in the `.toc`. If `ForeverSVFix`'s own README ever
confirms Blizzard fixed this client-side (it hints this was fixed upstream
on some clients already), this whole workaround could eventually be
removed - but as of 2026-12-23, confirmed still present on this client,
so don't remove it preemptively without re-testing.

## UPDATE 2026-12-23 (later same day): the restore fix above only solved
## HALF the problem - new session changes still didn't survive a relaunch

After the restore fix shipped (v1.4), existing/already-migrated data (the
`raritySettings` the player had set before) correctly carried across a
relaunch - but two NEW changes made in-session did not: a freshly-created
profile ("60", created on Gibraltar-Tanks) vanished entirely on next login
(only "Default" remained, on both Gibraltar-Tanks and Talon-Stormshot), and
toggling "Auto-confirm will bind loot prompts" on kept coming back
unchecked. A readable in-game diagnostic (`PLAYER_ENTERING_WORLD` print,
not written to SavedVariables - temporary, same spirit as the removed
`PLAYER_LOGOUT` one) showed something stranger than "restore doesn't run":
the actual file on disk kept being rewritten with a byte-identical, frozen
snapshot of `QuickRollDB` - including a stale `debugLogoutSnapshot` string
field from code that no longer exists anywhere in the current file - no
matter how many times the live file was manually reset to clean content
first. Established via direct evidence, not guesswork: the WTF-path file's
own mtime was confirmed to update on every real exit (so *something* was
genuinely writing), yet the content written was always this exact frozen
table, never reflecting whatever was actually different that session (a
new profile, a toggled checkbox) - and Drive sync was independently ruled
out again for this specific round (confirmed `QuickRoll.lua` was still a
plain, non-symlinked local file throughout, and the Drive-side copy and
`AutoHeal-*.log` both showed no relevant activity).

**v1.5: renamed the SavedVariables global itself, `QuickRollDB` ->
`QuickRollSettingsDB`, as a diagnostic experiment (user-approved) to test
whether whatever's "stuck" is keyed to the old variable name specifically.**
Important caveat going in, not fully resolved by this alone: the
**SavedVariables FILE on disk is named after the addon/folder
("QuickRoll.lua"), not the Lua global it declares** - so if the client's
actual bug is keyed to addon/file identity rather than variable name, this
rename may not be sufficient by itself, and the next escalation would be
renaming the whole addon (folder + `.toc` name), not just the variable
inside it. Treat this rename as one data point in an ongoing experiment,
not a confirmed fix, until a real post-rename relaunch test comes back
clean for something NEW changed that same session (not just data that was
already correct before the rename).
- `QuickRollDB_Restore.lua` renamed to `QuickRollSettingsDB_Restore.lua`
  throughout (`.toc`, `deploy.ps1`) for clarity - purely cosmetic, doesn't
  affect the mechanism itself.
- `deploy.ps1` now removes the old-named symlink if still present from a
  prior deploy, before creating the new one - avoids a dangling file in
  the addon folder that nothing in the current `.toc` references.
- **Added an explicit one-time migration** (`regression-guardian` caught
  this as a real gap before it shipped - the rename alone would have
  silently discarded any real data still living under the old `QuickRollDB`
  name, with no trace, violating this project's own "never discard user
  data" rule): if `QuickRollSettingsDB` is empty but `QuickRollDB` (loaded
  under the restore mechanism's own key, since the live file may still use
  the old name) has real content, copy it over wholesale once, with a
  one-time chat print confirming it happened.
- This machine's own live save file was manually re-seeded under the new
  name directly (carrying forward the known-good `raritySettings`, plus
  `autoConfirmBind = true` and both characters' profile assignment) rather
  than relying on the automatic migration path, since the exact account/
  realm state was already known - the migration code above is for anyone
  else's data (or a future fresh case), not required for this specific
  carry-forward.

## UPDATE 2026-12-24: the rename (v1.5) proved the save mechanism freezes a
## snapshot by TABLE IDENTITY, not just "restore never runs" - v1.6 fixes it

**The rename test gave a clean, decisive result**: after it, `autoConfirmBind`
and the full profile structure correctly loaded on login (confirmed via
both the in-game checkbox state and the `PLAYER_ENTERING_WORLD` diagnostic
print) - the restore mechanism genuinely works. But a full session's worth
of NEW changes (a newly-created profile, further settings changes) came
back, after a genuine full Exit Game + relaunch, **byte-for-byte identical**
to the pre-session seed - as if nothing done that session was ever looked
at again at save time. This ruled out "restore specifically is broken" as
the complete picture and pointed at something more specific: this client's
SAVE mechanism appears to stay bound to whatever TABLE OBJECT it originally
created for this addon's SavedVariables global before any file ran -
reassigning the global (`QuickRollSettingsDB = {...}`, what the v1.4/v1.5
restore symlink does) creates a brand-new table our own code sees and uses
correctly all session, but orphans the ORIGINAL object the client is
actually bound to save - so nothing written to the new table, ever, makes
it to disk, no matter how long the session or how many changes.

**v1.6 fix: capture the original table, then merge into it instead of
replacing it.** Two new tiny files bracket the existing restore symlink in
the `.toc`'s load order:
1. `QuickRollCapture.lua` (new, first in the `.toc`) - stashes whatever
   `QuickRollSettingsDB` already is (the client's own pre-created table)
   into `_QuickRollOriginalTable`, before anything reassigns it.
2. `QuickRollSettingsDB_Restore.lua` (unchanged, the existing symlink to
   the live save file) - still reassigns the global to a new table holding
   the real saved data, exactly as before.
3. `QuickRollMerge.lua` (new, runs right after the symlink, before
   `QuickRoll.lua`) - copies every key from that new table into
   `_QuickRollOriginalTable` (an in-place mutation, not a reassignment),
   then points `QuickRollSettingsDB` back at that same original object.
   From this point on, the global IS the client's own original table,
   now correctly populated - so whichever object the client's save
   mechanism is bound to and whatever `QuickRoll.lua`'s own code reads/
   writes for the rest of the session are the same object, closing the
   gap the rename test exposed.

**Not yet confirmed working** - ship this, deploy, and get a real post-fix
test (make a change, full Exit Game, relaunch, verify the change survived)
before considering this resolved. If `_QuickRollOriginalTable` turns out to
be nil/not-a-table at merge time (e.g. if this client doesn't actually
pre-create an empty table for a declared SavedVariables global the way
assumed here), `QuickRollMerge.lua`'s own `type(...) == "table"` guard
makes it a safe no-op rather than an error - worth checking for that
specific case if this still doesn't resolve it, since it would mean the
whole "original table identity" theory needs rethinking, not just more
tuning of this same approach.

## UPDATE 2026-12-24: a settings reset recurred after v1.6 shipped - a
## SECOND, previously-unaccounted-for confound discovered (Google Drive
## sync sitting directly on the SavedVariables file), not yet proven as
## the cause, root cause still genuinely open

User reported settings had changed again on a fresh login, after v1.6
(the capture+merge fix above) was already deployed. Investigated by
reading the live file directly off disk rather than guessing, per this
project's own established diagnostic convention - **the file's actual
on-disk content at the moment of this check matched what the user's own
screenshot showed** (no entry for Blue/Rare in `raritySettings`, i.e.
"Off" by default - not obviously corrupted or reverted to factory
defaults), so this was NOT caught actively happening; whatever state
produced the user's report had already resolved itself by inspection
time.

**New finding, independent of the v1.6 table-identity bug**: both
`WTF\Account\...\SavedVariables\QuickRoll.lua` AND its `.bak` are
themselves symlinks into a Google Drive-synced folder (`My Drive\
WowSync\...`) - **this directly contradicts this file's own earlier entry
("When debugging this, first rule out your own cross-machine sync setup
... confirmed the affected file wasn't even symlinked into it")**. That
symlink exists now, on this machine, today - either introduced after that
earlier conclusion, or missed during that original check. Confirmed via
the user directly: this sync is intentional (not an accident), and as of
this check only this one machine had used WoW that session - so the
classic multi-machine race (a stale cloud copy from a second device
clobbering a fresh local write) is NOT the live mechanism here, at least
not today.

**What's still a real, unruled-out risk even on a single machine**:
Google Drive Desktop's sync engine is not designed around a file that
gets fully rewritten on every logout, and has documented rough edges with
exactly that pattern - it can observe an in-progress/partial write as a
"version" worth syncing, or lag flushing its own locally-cached copy back
to disk before something else reads it again, producing a transient
window where the file visible to WoW's next read doesn't yet reflect the
latest real write, even with no second writer anywhere. This has NOT been
directly observed in this investigation (the file read clean when
checked) - it's a plausible mechanism consistent with "resets, but not
every time, and self-resolves," not a confirmed root cause.

**Next diagnostic step, not yet done**: isolate Google Drive from the
equation entirely for one clean test cycle - temporarily point the
addon's restore symlink at a genuinely local (non-Drive-synced) copy of
the save file instead of the `My Drive\WowSync\...` path, then run the
same "make a change, full Exit Game, relaunch, verify" cycle v1.6 itself
still hasn't had a clean confirmed pass on. If it holds reliably with
Drive out of the loop, that's strong evidence Drive sync (not the table-
identity fix) is the remaining variable; if it STILL resets, the v1.6 fix
itself needs to be revisited, not the sync setup. Don't reintroduce the
Drive symlink until this isolated test has actually run - testing with
both variables present at once (as happened this time) makes a reset
impossible to attribute to one cause over the other.

## Bind-on-pickup auto-confirm detection logic - still worth revisiting
## once persistence is no longer a confounding variable

The underlying popup-matching logic (separate from the persistence bug
above) went through three rounds before the persistence bug was found and
may be WORTH RE-SIMPLIFYING now that `autoConfirmBind` can be trusted to
actually reflect what the user set:

- **v1.1**: added a fallback matching `StaticPopupDialogs[which].text`
  against "bind it to you" case-insensitively, for when the key itself
  isn't `"LOOT_BIND"`.
- **v1.2**: a real reported item (Frayed Abomination Stitching) showed
  standard "will bind it to you" wording but matched NEITHER the key nor
  the v1.1 text fallback - likely because this server's version of the
  dialog sets `.text` to a function rather than a plain string. Added a
  `LOOT_BIND_CONFIRM` event watcher recording the exact slot Blizzard's
  own client flags as needing confirmation, with the fallback requiring
  `data` to match that exact slot within 2 seconds - an earlier draft used
  a looser "any numeric `data` within `1..GetNumLootItems()`" check, caught
  by `regression-guardian` as a false-positive risk before it ever shipped.
- **Reported still failing after v1.2** - at the time, this was blamed on
  the persistence bug above (plausible: if `autoConfirmBind` kept silently
  resetting to `false` between test sessions, every retest would look like
  the detection logic itself failed, even if it was actually fine). Now
  that persistence is fixed, this should be re-tested cleanly before
  assuming the detection logic itself still has a gap - don't assume v1.2's
  logic is still broken without a fresh test against the fixed save
  behavior first.
