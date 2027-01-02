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

## Cross-machine SETTINGS sync (2027-01-01) - separate from, and outside
## of, this repo entirely

The "Local dev/test setup" section above is about the *dev code* staying
in sync across machines (plain git). The player's actual in-game
settings (profiles, rarity rules, item overrides) are a different thing
and were NOT synced across machines at all until now - each machine had
its own independent `WTF\...\SavedVariables\QuickRoll.lua`.

**This is now handled by a pre-existing, separately-maintained system
the user already runs for other addons: `WowSync`, at `G:\My Drive\
WowSync` (Google Drive Desktop, own `CLAUDE.md` there with the full
design/runbook/incident history - read that file, don't duplicate it
here).** It auto-discovers every file under every installed addon's
`SavedVariables` folder (account-wide and per-character, across every
installed WoW variant) and replaces the live file with a symlink into a
Drive-synced copy - no per-addon configuration needed on its end, and
nothing QuickRoll-specific had to be added to it for this to start
covering `QuickRollSettingsDB`'s file.

**Deliberate, load-bearing rule: NONE of this lives in, or is referenced
by, QuickRoll's own code, `.toc`, or `deploy.ps1` - and it never should.**
Two independent reasons, both hard requirements, not just tidiness:
1. **This addon must stay CurseForge-publishable.** A CurseForge install
   on literally anyone else's machine has no `G:\My Drive\WowSync` and no
   reason to - baking a Drive-specific path, a symlink-creation step, or
   any detection logic for it into this addon would either silently
   no-op for every other user or, worse, error/misbehave on a machine
   that happens to have an unrelated `G:\` drive or Drive install of its
   own. The addon must only ever do the one plain, universal thing every
   normal addon does: `## SavedVariables: QuickRollSettingsDB` in the
   `.toc`, nothing else - nothing in this file should ever assume
   anything about where the live SavedVariables file "really" lives.
2. **This exact category of fix was already tried, from the inside, and
   made things WORSE** - see the 2026-12-23 through 2026-12-25 entries
   right below this one: `QuickRollCapture.lua`/`QuickRollSettingsDB_Restore.lua`/
   `QuickRollMerge.lua` were an addon-internal symlink-adjacent workaround
   for a believed client restore bug, shipped as real `.toc`-listed files,
   and they were the actual cause of a real multi-day data-loss
   investigation - not a fix for one. The correct layering, confirmed the
   hard way: this addon only ever touches `QuickRollSettingsDB` as an
   ordinary Lua global: whatever sits at the OS/filesystem level underneath
   that - a plain local file, or (transparently, invisibly) a symlink into
   a Drive-synced folder - is entirely WowSync's concern, in its own
   separate folder, never this repo's.

**Status as of 2027-01-02**: confirmed linked and working on `HUNTER-ROG-PC`.
Ran `Setup-WowSync.ps1` after closing WoW; `QuickRollSettingsDB`'s live file
(`WTF\Account\LOLWTFHUNTER\SavedVariables\QuickRoll.lua`) is now a real
`SymbolicLink` targeting `G:\My Drive\WowSync\_forever_\Account\
LOLWTFHUNTER\SavedVariables\QuickRoll.lua`, and the content read back
correctly afterward (both profiles, rarity settings, item override all
intact - see verification in the 2027-01-01 entry above).

Correction to the note above: `Conflicts-HUNTER-ROG-PC.log` shows this file
had actually been tracked by WowSync since 2026-12-12, not "never linked
until now" - every entry for it says "local wins, newer," i.e. each time
the game saved it, WoW's save behavior replaced the symlink with a plain
file (expected - see WowSync's own `CLAUDE.md`), and the next auto-heal
cycle correctly detected the newer local content and re-pushed it to
Drive, preserving the superseded Drive copy under `_Conflicts\` as a
safety net. The "not yet linked" framing earlier was just what the live
file looked like in the gap between a save and the next auto-heal cycle,
not a sign it had never synced before. No content was ever lost across
any of these cycles - this is the system working as designed.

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

**Isolation test result: Drive sync was ruled out too.** The restore
symlink was repointed at a genuinely local (non-Drive) copy of the save
file, and the full "make a change (Green rarity: Greed -> Off), full Exit
Game, relaunch, verify" cycle was run cleanly, confirmed via a screen
recording. **The change still did not survive** - the file written at
exit held the OLD pre-change value, identical to the pre-session seed,
exactly as before. This ruled out Google Drive sync as a contributing
cause (on top of ruling it out as the SOLE cause earlier) and confirmed
the persistence failure is real and reproducible with every external
sync variable removed from the equation.

The recording also revealed something new: on exit, the client doesn't
write THROUGH the addon-folder restore symlink at all - it deletes
whatever sits at the WTF-level SavedVariables path (symlink or not) and
writes a brand-new plain file there. The local copy the symlink had
pointed at was never touched; the new file written at the WTF path held
the stale, pre-change content. This is consistent with (but doesn't by
itself prove) the file being rewritten from some snapshot other than the
live in-session table.

## UPDATE 2026-12-25: course correction - the whole symlink/capture/merge
## workaround was itself the cause, not a fix. Removed entirely.

**The decisive piece of evidence**: the sibling project, AH QuickPost,
uses ZERO workarounds of any kind for its own SavedVariables - just plain
`## SavedVariables: <Name>` declarations in its `.toc`, native Blizzard
restore/save, nothing symlinked inside its own AddOns folder. Its save
file sits at the exact same `WTF\Account\...\SavedVariables\` path,
**itself ALSO symlinked into the identical Google Drive `WowSync` folder**
QuickRoll's was investigated against above - so this isn't even an
apples-to-oranges comparison. AH QuickPost's settings (profiles, flagged
items, duration/undercut values, everything) have persisted correctly
across dozens of real relogs throughout this entire multi-day project,
under IDENTICAL sync conditions to QuickRoll's. That is direct, strong,
reproduced-many-times-over evidence that **this client's native
SavedVariables restore/save mechanism works fine**, for a normal addon,
Google Drive sync and all.

This directly contradicts the premise the whole `QuickRollCapture.lua` /
`QuickRollSettingsDB_Restore.lua` symlink / `QuickRollMerge.lua` trio (the
entire v1.3-v1.6 saga above) was built on. Re-reading `ForeverSVFix`'s own
documentation (the community project this theory originally cited)
confirms its actual fix is ONLY the plain restore-symlink step - nothing
about table identity, capture, or merge; that additional layer was
QuickRoll's own later addition, invented mid-investigation when the first
(symlink-only) attempt "didn't fully work," and never independently
verified against a true no-workaround baseline before now.

**The real likely mechanism, in hindsight**: introducing an addon-folder
symlink (`QuickRollSettingsDB_Restore.lua`, listed as a normal `.toc` file)
that points at the SAME physical file the native engine itself reads/
writes for this addon's SavedVariables almost certainly interacted badly
with - raced against, or got overwritten by - whatever the native engine
does with that same file on its own schedule (which plain evidence now
shows works correctly when left alone). The exact failure mode was never
nailed down to the byte, and isn't worth chasing further now that the
real fix (stop doing the thing that was never needed) is in hand.

**Fix applied**: removed `QuickRollCapture.lua`, `QuickRollSettingsDB_Restore.lua`
(and its generation logic in `deploy.ps1`), and `QuickRollMerge.lua`
entirely. `QuickRoll.toc` now lists just `QuickRoll.lua` and `Bindings.xml`
alongside a plain `## SavedVariables: QuickRollSettingsDB` - byte-for-byte
the same pattern AH QuickPost already uses successfully. `QuickRoll.lua`'s
own top-of-file guard is now just the ordinary `if type(QuickRollSettingsDB)
~= "table" then QuickRollSettingsDB = {} end` defensive check every normal
addon has, no identity-preservation dance.

**Not yet confirmed working** - this is a strong, evidence-backed fix, not
a guess, but it still needs the same real test the removed workaround
never passed: make a change, full Exit Game, relaunch, verify it held.
If THIS still fails even with zero addon-side workarounds and an identical
setup to AH QuickPost's proven-working one, that would be a genuinely
new, much stranger finding (something QuickRoll-specific beyond
SavedVariables mechanics - worth checking its SavedVariables name/
declaration for any typo or collision next, not another persistence
workaround).

**Lesson for next time, recorded in the shared plugin knowledge too**:
when an addon-specific "client never restores SavedVariables" theory is
suspected, check a DIFFERENT addon on the SAME account/client that uses
ZERO workarounds first, before building one - if that other addon's
settings already demonstrably persist fine, the client isn't broken, and
the investigation should look at what's different about the addon
reporting the problem, not add machinery to work around a client bug that
may not exist.

## UPDATE 2026-12-30: v1.7 still wasn't confirmed working - switched the
## whole profile/SavedVariables system to AceDB-3.0 instead of a v1.8
## hand-rolled attempt

The user reported settings were still resetting to defaults on relaunch
after v1.7 (the "stop doing the symlink workaround" fix) - that fix was
never actually confirmed clean before this report came in, so it's not
proven v1.7 itself regressed; either way, seven versions (v1.1-v1.7) of
hand-rolled profile/SavedVariables logic without a confirmed-clean
persistence test is itself a signal worth acting on, separate from
whatever the specific v1.7 bug turns out to be.

Asked to investigate how other CurseForge addons solve this properly
rather than attempt an eighth from-scratch fix. Several addons already
installed on this exact account/client embed and rely on **AceDB-3.0**
(minor version 40) for exactly this problem - profile-based settings,
shared/swappable per character, account-wide SavedVariables storage:
`BigWigs`, `GatherMate2`, `Questie`, `DeleteCheapestItem`, and
`AtlasLootContinued` all ship their own copy of it in a `Libs/` folder.
`DeleteCheapestItem` (via its `Profiles.lua`) is the closest real-world
template in scope to QuickRoll - confirmed working, demonstrated via its
own `LibStub("AceDB-3.0"):New(...)` / `:SetProfile` / `:GetProfiles` /
`:DeleteProfile` / `:CopyProfile` / `:ResetProfile` / `RegisterCallback`
usage, read directly from its installed copy rather than guessed from
memory. A web search corroborated the basic API shape but turned up
nothing AceDB-3.0-specific beyond what the embedded library's own
source and real callers already showed firsthand - the installed,
already-working copies were the stronger evidence here.

**What changed**:
- Vendored `Libs/LibStub/LibStub.lua`, `Libs/CallbackHandler-1.0/
  CallbackHandler-1.0.lua`, and `Libs/AceDB-3.0/AceDB-3.0.lua` (copied
  from `DeleteCheapestItem`'s own installed, working copies - standard
  practice, every addon embeds its own copy of these, LibStub itself
  exists specifically so multiple embedded copies coexist peacefully).
  Listed in `QuickRoll.toc` before `QuickRoll.lua`. `deploy.ps1` now
  copies the whole `Libs/` tree alongside the existing files.
- `QuickRoll.lua`'s entire hand-rolled `EnsureDB`/`EnsureProfile`/
  `GetActiveProfileName`/`CharKey` system (the thing that went through
  v1.1-v1.7) is gone, replaced by `LibStub("AceDB-3.0"):New(
  "QuickRollSettingsDB", defaults, true)`. `db` (now `aceDB.global`,
  for the handful of account-wide, non-profile-specific flags:
  `enabled`, `promptOnUnhandledRoll`, `autoConfirmBind`,
  `defaultBindSet`) and `profile` (now `aceDB.profile`, the live active
  profile's `raritySettings`/`itemOverrides` table) are kept as the same
  upvalue names the rest of the file already reads/writes through, so
  everything past the profile-management section itself
  (`DecideRollChoice`, the bind-confirm bypass, the options panel's
  rarity/item controls, the retroactive add-item hotkey) needed no
  changes at all.
- `activeProfileName` is now kept in sync via `aceDB:RegisterCallback`
  on `OnProfileChanged`/`OnProfileCopied`/`OnProfileReset`, reassigning
  both `profile` and `activeProfileName` and calling the existing
  `RefreshOptionsUI()` - the same reassign-the-upvalue pattern the old
  hand-rolled `SwitchProfile` used, just driven by AceDB's own callback
  instead of a function this addon called directly.
- `SwitchProfile(name)` is now a thin wrapper around `aceDB:SetProfile
  (name)` (which auto-creates a profile on first use of a new name - no
  separate "create" step needed) with the same name-length validation
  AceDB itself would otherwise raise as a hard Lua error for.
- `GetProfileNames()` wraps `aceDB:GetProfiles()` (sorted, to match the
  old function's contract).
- **Delete** had to be re-sequenced: AceDB's `:DeleteProfile` refuses to
  delete the *active* profile (errors instead), but this UI always
  deletes whichever profile is currently active (there's no separate
  "pick a profile to delete" control) - so the delete handler now
  switches to some other existing profile first, then deletes the old
  one, rather than deleting first and switching after like the old
  hand-rolled version did.
- **Make Default** doesn't have a literal AceDB equivalent (new
  characters always start on AceDB's own shared profile named
  "Default" - that's what passing `true` as `:New()`'s 3rd argument
  means) - kept the original feature by storing the player's choice in
  `db.preferredDefaultProfile` (an ordinary account-wide `global` field,
  nothing AceDB-specific) and checking it once, right after `:New()`
  runs, specifically on a character's first-ever login (detected by
  checking whether `QuickRollSettingsDB.profileKeys` already had an
  entry for this character's AceDB-formatted key *before* `:New()` was
  called) - redirecting that one character to the preferred profile
  instead of leaving it on "Default".
- **Migration**: a one-time block runs before `:New()`, triggered by
  the old flat `enabled` field still being present (something AceDB
  itself never writes there) - moves the old flat `enabled`/
  `promptOnUnhandledRoll`/`autoConfirmBind`/`defaultBindSet` fields into
  a `global` subtable (what AceDB expects), leaves the old `profiles`
  table as-is (already the right per-profile shape AceDB wants), and
  carries over *this specific character's* current profile assignment
  by recomputing both the old key format (`"Name-Realm"`, via the same
  `NonEmpty(GetRealmName())` guard this project's `CharKey()` always
  used) and AceDB's own key format (`"Name - Realm"`, via
  `UnitNameUnmodified`) and writing the old assignment under the new
  key. Other characters not logged in during this migration fall back
  to AceDB's own default ("Default") on their next login instead of
  carrying their old assignment forward - an acceptable, one-time,
  re-settable gap (just re-pick their profile once) rather than actual
  data loss, since the profiles' own contents (every rarity rule and
  item override) carry over in full regardless of this gap.
- The temporary `[debug] after EnsureDB():` chat print from the v1.7
  investigation is removed - it was reading fields (`debugLogoutSnapshot`
  in particular) that don't exist in this system at all.
- `.toc` bumped to v1.8.

**Not yet confirmed working** - same caveat as every version before
it: this needs a real "make a change, full Exit Game, relaunch, verify
it held" test before calling it resolved. If it's *still* broken after
switching to the same library several other already-working addons on
this exact account rely on, that would be a significant new finding
(something about this specific client genuinely breaking AceDB-3.0
itself, not just QuickRoll's own code) worth raising on its own, since
it would mean the client-side explanation ruled out in the 2026-12-25
entry above needs to be revisited after all - don't assume that
without a fresh failed test using this exact system, though.

## UPDATE 2026-12-30 (later same day): v1.8 reproduced as broken - real test
## on Talon Stormshot (new profile "Hunter", auto-confirm on, green->greed)
## came back fully reset; v1.9 adds a forensic trace instead of guessing again

Real test performed: on Talon Stormshot, clicked New, typed "Hunter",
Create; checked "Auto-confirm will bind loot prompts"; cycled Green to
Greed. Full Exit Game, relaunch. Result: completely reset - no "Hunter"
profile exists, `autoConfirmBind` is gone, Green has no rule. Confirmed by
reading the live SavedVariables file directly (not just trusting the UI):

```
QuickRollSettingsDB = {
  global = { defaultBindSet = true },
  profileKeys = { ["Talon Stormshot"] = "Default" },
  profiles = { Default = {} },
}
```

**Investigation findings, all confirmed by reading the actual installed
AceDB-3.0 source directly rather than assuming the library's stock
behavior, since the installed copy turned out to be a Forever-specific
fork (it has a `RegionalUniqueNamesEnabled` branch that doesn't exist in
upstream Ace3)**:

- `.lua.bak` (the previous session's save, before this test) was already
  byte-for-byte this same empty shape - this specific empty state predates
  this test session, so this test's own changes are what's missing, not a
  pre-existing corruption being newly observed.
- The file's mtime DID change across the test window (confirmed via
  `stat`), and only `Talon-Stormshot`'s own per-character SavedVariables
  folder had any activity in that window (confirmed via `find -newermt`
  across every character on the account) - so this wasn't a different
  character's stale account-wide write clobbering Talon's session either.
  The save mechanism genuinely ran, reading genuinely fresh in-memory
  state, at the end of a single clean, uninterrupted session.
- No Lua error anywhere in Swatter's log for this session (confirmed by
  reading `!Swatter.lua` directly - most recent QuickRoll-related entries
  are from the OLD v1.0 equip-bind bug, already fixed, dated well before
  this test).
- Traced every relevant write path against the actual installed
  `AceDB-3.0.lua` source line by line: `db = aceDB.global` and
  `profile = aceDB.profile` are real references to the exact tables that
  get serialized (confirmed via `dbmt.__index`, `initSection`, and
  `copyDefaults` - nested defaults like `raritySettings = {}` get
  `rawset` directly onto the real per-profile table, not left as a
  metatable-only fallback, so `profile.raritySettings[q] = x` necessarily
  mutates the real persisted table); `:SetProfile(name)` writes
  `sv.profileKeys[charKey] = name` immediately and the `OnProfileChanged`
  callback (which we do register, for `profile`/`activeProfileName`/
  `RefreshOptionsUI`) triggers the next read of `.profile` to actually
  create `sv.profiles[name]`. `:New()` only does `_G[name] = tbl` when the
  global doesn't exist yet - it reuses the existing restored table in
  place otherwise, so the previously-diagnosed-and-rejected "client binds
  to the original table identity, reassignment orphans it" theory (2026-
  12-24 entry above) does NOT apply to AceDB's own mechanism; confirmed
  directly from source, not reasoned from first principles.
- The New-Profile dialog's `GetPopupEditBox` (`self.EditBox or
  self.editBox`) is the exact same pattern AH QuickPost already uses
  successfully on this client (`AHQuickShared.lua`'s own
  `Shared.GetPopupEditBox`, with a code comment noting this exact casing
  issue was hit and fixed before) - ruled out as the cause.
- Net result: every write path reads as structurally correct against the
  real library source, yet NONE of the three changes (new profile,
  checkbox, rarity rule) survived, and the active profile assignment
  (`profileKeys["Talon Stormshot"]`) never moved off "Default" even
  in-session - meaning `SetProfile("Hunter")` most likely never actually
  ran at all, not just "ran but didn't save." Given source-reading alone
  couldn't find the break point, more theorizing isn't productive -
  needed real data from the actual failing session instead.

**v1.9: added a temporary forensic trace instead of another blind fix.**
A brand new, completely separate, plain account-wide SavedVariables table,
`QuickRollDebugLog` (own `.toc` declaration, zero AceDB involvement, so it
can't be affected by whatever's breaking the main one) - a flat list of
timestamped strings, capped at 200 entries, written via a simple
`DebugLog(msg)` helper. Logged at every point that matters for this
specific bug:
- File-load time: our own computed `aceCharKey`, `isFirstLoginForThisCharacter`,
  and - critically - immediately after `:New()` runs, what key AceDB
  *actually* wrote into `sv.profileKeys` (`next(QuickRollSettingsDB.profileKeys)`)
  - this directly answers whether our own `aceCharKey` formula
    (`UnitNameUnmodified("player") .. " - " .. GetRealmName()`) actually
    matches what this client's AceDB fork computes internally for `charKey`,
    which matters for the migration's one-time carry-over logic even
    though it's probably not this specific bug's cause.
- `SwitchProfile(name)`: logs the raw name it was called with and the
  resulting `GetCurrentProfile()` right after calling `:SetProfile`.
- The New Profile dialog's `OnAccept`: logs whether `GetPopupEditBox`
  found a real edit box at all and exactly what raw text it read - this
  is the single most important line, since it directly confirms or kills
  the "edit box reference is nil, OnAccept silently no-ops" theory.
- The auto-confirm checkbox and each rarity cycle button: logs the value
  right after writing it and (for rarity) an immediate read-back from the
  same table, plus the active profile name at that moment.
- `PLAYER_LOGOUT`: a final full snapshot - `GetCurrentProfile()`,
  `GetProfiles()`, `db.autoConfirmBind`, `profile.raritySettings` for
  every quality, `itemOverrides` count, and the raw
  `sv.profileKeys[aceCharKey]` value - taken at the last possible moment
  before the client saves, so a change that only fails to *save* (vs.
  never actually being made) would show up here as present in memory but
  still missing from the next login's `QuickRollSettingsDB`.

**Next step, not yet done**: repeat the exact same test (new profile,
auto-confirm, a rarity change, full Exit Game, relaunch), then read
`QuickRollDebugLog` from the live SavedVariables file - it'll show exactly
which of these logged events did or didn't fire, and with what values,
closing the gap source-reading alone couldn't. Remove this instrumentation
once the real root cause is confirmed and fixed - don't let it ship long
term.

## UPDATE 2026-12-31: v1.9's retest came back - the trace itself never
## wrote to disk. v1.10 moves it onto the one global proven to persist.

User repeated the test with v1.9 installed and reported it still didn't
work. Read the live SavedVariables file directly: `QuickRollSettingsDB`
was present and in the correct AceDB-3.0 shape (`profileKeys` /
`profiles` / `global`) - direct proof `QuickRoll.lua`'s code did execute
that session, since that shape only exists after `LibStub("AceDB-3.0"):New(...)`
runs - but **`QuickRollDebugLog` wasn't in the file at all, not even as
an empty table**. The line creating it (`QuickRollDebugLog = QuickRollDebugLog
or {}`, followed immediately by an unconditional `DebugLog("=== file load
start ===")`) has no guard that could skip it - if the file loads, that
global becomes a non-empty table. The only consistent explanation: this
client didn't register the second, brand-new `## SavedVariables:` entry
added in v1.9 as something to persist for this addon this session, even
though the pre-existing `QuickRollSettingsDB` entry (same line, just
first in the comma list) saved correctly. Checked Swatter again too - no
QuickRoll-related error anywhere near this session either (most recent
QuickRoll entry is still the old Dec 16 equip-bind one), so this wasn't a
crash aborting the file early.

This is a new, narrower data point, not a reopening of the 2026-12-25
"client SavedVariables mechanism is fine" conclusion - that conclusion
was about restore/save of an *existing, already-declared* global
(confirmed by `QuickRollSettingsDB` itself, and by AH QuickPost, both of
which keep persisting correctly). What's now also suspect, specifically,
is whether *adding a second, brand-new declared global* in the same
`.toc` edit that also bumped the version gets picked up as readily -
worth keeping in mind for any future addon on this client that adds a
new SavedVariables name, but not chased further here since there's a
simpler fix available.

**v1.10: moved the whole forensic trace onto `QuickRollSettingsDB` itself**
- `QuickRollSettingsDB.debugLog`, a plain array under a sibling top-level
key, instead of a second global. AceDB-3.0 only reads/writes the keys it
knows about (`profiles`, `profileKeys`, `global`, `char`, etc. - confirmed
from the same source reading as the entries above) and leaves unknown
sibling keys alone, so this doesn't interact with AceDB's own state at
all. `DebugLog()`'s call sites are unchanged; only its storage target
moved. `.toc`'s second `## SavedVariables:` entry removed, version bumped
to 1.10.

**Next step, not yet done**: same test again (new profile, auto-confirm,
a rarity change, full Exit Game - confirm it's a genuine full exit to
desktop and relaunch, not a character-select hop or `/reload`, since that
distinction hasn't been explicitly confirmed yet either), then read
`QuickRollSettingsDB.debugLog` from the live SavedVariables file. If the
trace itself is still entirely absent even living inside the
proven-persisting global, that would point at something even more basic
(e.g. the addon not actually being enabled for this character that
session) rather than anything AceDB- or SavedVariables-shape-related -
worth checking `AddOns.txt` for that character next in that case.

## UPDATE 2026-12-31 (later same day): v1.10's diagnostic trace was itself
## actively breaking preference changes - removed entirely, not patched again

User reported real, reproducible Lua errors and "unable to change
preferences successfully" under v1.10. Read `!Swatter.lua` directly rather
than guessing - it showed a long sequence of errors from a single
continuous client session (same `worldEnteredAt` clock, many character
relogs: Talon Stormshot, Federal Banker, Gibraltar Tanks), confirming this
was real and recurring, not a one-off:

- `QuickRoll.lua:62: bad argument #1 to 'insert' (table expected, got nil)`
  - inside `DebugLog`, meaning `QuickRollSettingsDB.debugLog` (set to `{}`
  unconditionally at file load, v1.10's fix) had gone nil again by the time
  something later in the same session called `DebugLog`. Recurred at the
  `PLAYER_LOGOUT` snapshot (most frequent - fires every relog) and at the
  "Auto-confirm will bind" checkbox handler. Root cause of WHY it goes nil
  was never pinned down (checked AceDB-3.0's own `:New()`/`:DeleteProfile`/
  metatable code directly - confirmed none of it touches unknown sibling
  keys like `debugLog`, so the mechanism remains unexplained) - stopped
  chasing it because the fix below makes the question moot.
- A second, independent crash: `QuickRoll.lua:712: bad argument #1 to
  'pairs' (table expected, got nil)` - `profile.itemOverrides` was nil at
  `PLAYER_LOGOUT` time in the same snapshot block.

**The critical consequence, explaining "unable to change preferences"
specifically**: `SwitchProfile(name)` called `DebugLog(...)` as its very
FIRST line, before ever calling `aceDB:SetProfile(name)`. Every time the
nil-debugLog bug was live, creating or switching to a profile threw an
uncaught Lua error before the real profile-switching code ever ran - the
diagnostic code wasn't just logging alongside a separate bug, it WAS the
thing silently blocking profile changes.

**Fix: removed the entire forensic trace (the whole v1.9/v1.10 experiment)
rather than patching it a third time.** It had crashed in two different
ways across two versions without ever producing a usable, readable trace,
and was now demonstrably causing real user-facing breakage on every
relog. Removed: the `DebugLog` function and `QuickRollSettingsDB.debugLog`
storage, every `DebugLog(...)` call site (file-load, `:New()`, profile
switch, New Profile dialog, auto-confirm checkbox, rarity cycle buttons),
and the entire temporary `logoutSnapshot` `PLAYER_LOGOUT` frame (which is
also where the separate `itemOverrides` crash lived, so removing it fixed
both crashes at once). `.toc` bumped to v1.11. `QuickRoll.lua` is now back
to plain AceDB-3.0 usage with zero custom instrumentation - the same shape
it was meant to have after v1.8.

**Where this leaves the original persistence question**: still not
confirmed fixed or broken - genuinely unknown again, since no test has
completed cleanly without the diagnostic code itself crashing first. Given
instrumentation has now made things worse twice in a row, the next step
if a persistence report recurs should NOT be another custom
SavedVariables-piggybacking trace. Prefer: (a) a normal `/dump
QuickRollSettingsDB` or a one-off slash command print, run manually by the
user at the moment of interest, with nothing added to the file permanently;
or (b) accept a real "make a change, full Exit Game, relaunch, check the
live file by hand" test with NO added instrumentation at all, exactly like
the one that already successfully proved AceDB-3.0 itself works
structurally back on 2026-12-30. Don't add another always-running
diagnostic layer to this file without a strong reason to believe THIS one
specifically won't also become a new source of bugs.

## UPDATE 2026-12-31 (deep research pass): full save/load pipeline traced
## end to end; one confirmed bug fixed (v1.12); the actual data-loss
## mechanism is still open, but now narrowed with hard evidence

User reported settings and item preferences being wiped even just from
switching characters (character select), not only from a full relaunch.
Investigated by reading the entire current file plus the installed
AceDB-3.0.lua source directly, rather than adding more instrumentation
(the lesson from the v1.9/v1.10/v1.11 saga just above this entry).

**How the pipeline actually works, confirmed line-by-line against the
real installed library (this client's AceDB-3.0 fork, not assumed from
generic Ace3 docs):**
1. `QuickRoll.lua` loads after `AceDB-3.0.lua` (`.toc` order). At this
   point `AceDB-3.0.lua`'s own top-level code has already computed its
   internal `charKey`/`realmKey` from `UnitClass`/`UnitRace`/
   `UnitNameUnmodified`/`GetRealmName`, branching on whether
   `RegionalUniqueNamesEnabled()` is true on this client.
2. `LibStub("AceDB-3.0"):New("QuickRollSettingsDB", defaults, true)`
   ensures `sv.profileKeys[charKey]` exists (defaulting new characters to
   "Default"), sets up a metatable (`dbmt`) on the returned `aceDB`
   object, and exposes `aceDB.global` / `aceDB.profile` as *rawset*
   references directly into `QuickRollSettingsDB.global` /
   `QuickRollSettingsDB.profiles[<active profile name>]` - not copies.
3. `local db = aceDB.global` and `local profile = aceDB.profile` (module-
   level upvalues) are therefore direct references into the exact tables
   that live inside the declared SavedVariables global. Every control in
   the options panel writes straight into these (`profile.raritySettings
   [quality] = nextChoice`, `db.enabled = ...`, etc.) - confirmed there is
   no copy/snapshot/cache layer anywhere between the UI and the real
   table.
4. `aceDB:RegisterCallback("OnProfileChanged", ...)` reassigns the
   `profile`/`activeProfileName` upvalues (and calls `RefreshOptionsUI()`)
   whenever `:SetProfile` fires - since Lua upvalues are shared cells, the
   options-panel closures (created once, at file load, via the
   unconditional `BuildOptionsPanel()` call) automatically see the new
   table after a profile switch without needing to be rebuilt.
5. Saving to disk at logout is handled entirely natively by the client -
   this addon does nothing special for it (by design, since every custom
   mechanism tried in v1.1-v1.7 and the v1.3-v1.6 symlink saga made things
   worse, see the 2026-12-25 entry above).

**Bug #1, confirmed and fixed (v1.12): `aceCharKey` used the wrong key
format on this client.** QuickRoll's own code (used only for
`isFirstLoginForThisCharacter`, which gates the "Make Default" redirect)
computed `UnitNameUnmodified("player") .. " - " .. GetRealmName()` - e.g.
"Talon - <realm>". But this client has `RegionalUniqueNamesEnabled()`
returning true (confirmed by reading `AceDB-3.0.lua`'s own branch for it,
lines ~263-282), under which AceDB's REAL internal `charKey` is
`name .. " " .. surname` - e.g. "Talon Stormshot", no realm at all. Directly
confirmed against the live SavedVariables file: `profileKeys` holds the
literal key `"Talon Stormshot"`, not any realm-based string. This means
`isFirstLoginForThisCharacter`'s own lookup (`QuickRollSettingsDB.
profileKeys[aceCharKey]`) was checking the WRONG key and therefore was
**always false->true (always "first login"), for every character, every
single login** - latent and harmless by itself, but if "Make Default" is
ever used, the very next line (`if isFirstLoginForThisCharacter and db.
preferredDefaultProfile ... then aceDB:SetProfile(db.preferredDefaultProfile)
end`) would fire on EVERY login for EVERY character, forcibly snapping
them back to the preferred profile and silently discarding whatever
profile was actually active that session - a strong, concrete candidate
for "feels like my stuff got wiped when I relog." Fixed by extracting a
`GetAceCharKey()` helper that mirrors AceDB's own branch exactly (checked
`db.preferredDefaultProfile` in the live file while investigating - it
was NOT currently set, so this bug was NOT actively firing for the most
recent report specifically, but it's real, confirmed, and will bite the
moment "Make Default" is used, which is the addon's own documented way to
share one profile across many characters without per-character setup -
very likely to get used on a 16-character account).

**Bug #2 (the bigger one) - NOT YET FOUND, but now has hard evidence
instead of just a report.** Read the live SavedVariables file
(`QuickRollSettingsDB.lua`) AND its `.bak` (the previous logout's save, ~2
hours earlier) side by side: **both are byte-identical**, and both show
`profiles.Default` as a completely empty table (`{}`) - no
`raritySettings`, no `itemOverrides`. Neither file is a symlink (checked
directly - confirmed the 2026-12-24 Google Drive symlink issue is NOT
present here; this rules that specific confound out again for this
round). Two consecutive real logout saves, roughly two hours apart,
produced the exact same empty content - meaning whatever was set during
that entire two-hour session never made it into even ONE of those saves.
Every write path traced above is structurally correct by direct source
reading, so either (a) the UI clicks themselves aren't actually writing
(something about the options panel, not about saving), or (b) something
not yet found replaces/empties `profiles.Default` wholesale before
logout.

**Next diagnostic - deliberately NOT another permanent instrumentation
layer, per the lesson two entries up.** Use WoW's own built-in `/dump`
command, which needs zero addon code changes:
1. Open QuickRoll's options (`/qr`), click a rarity button (e.g. cycle
   Green to Greed).
2. Immediately, same session, run: `/dump QuickRollSettingsDB.profiles.Default.raritySettings`
   (adjust the profile name if not "Default"). If this shows `{ [2] = "greed" }` (or similar), the click DID write into the real table in memory - the bug is somewhere between "in memory" and "on disk," i.e. the
   native save step or something clearing it before logout. If it shows
   `{}` or nil, the click itself isn't writing - a UI/closure bug, not a
   persistence bug, and a completely different (and probably much easier
   to find) fix.
3. Either way, report back the exact `/dump` output - that single data
   point splits this investigation in two very different directions, and
   neither requires guessing.

## UPDATE 2027-01-01: found it - `/qr` was crashing before the options panel
## could ever open. This almost certainly explains Bug #2 in full - nothing
## was ever being clicked, so nothing was ever being written.

User sent a screen recording of running `/qr` and hitting a Lua error
immediately. Extracted frames from the video directly (no ffmpeg installed
system-wide - pulled a portable binary via the `ffmpeg-static` npm package
into the scratchpad instead) to read the exact error text, since it wasn't
captured anywhere in `!Swatter.lua` (confirmed by grepping the live log -
no QuickRoll entry newer than the pre-v1.11 instrumentation crashes):

```
Message: ...AddOns/Blizz_Settings_Shared/Blizzard_Settings.lua line 145:
bad argument #1 to 'OpenSettingsPanel' (outside of expected range -
2147483648 to 2147483647 - Usage:
C_SettingsUtil.OpenSettingsPanel([openToCategoryID, scrollToElementName]))

Debug:
[C]: in function 'OpenSettingsPanel'
[Blizzard_Settings_Shared/Blizzard_Settings.lua]:145: in function 'OpenToCategory'
[QuickRoll/QuickRoll.lua]:498: in function '?'
```

**Root cause, immediately recognizable - this is the EXACT same bug
already diagnosed and fixed in the sibling AH QuickPost project (see its
own CLAUDE.md, v2.59 entry)**: `Settings.OpenToCategory` needs the real,
engine-assigned numeric category ID that `Settings.RegisterCanvasLayoutCategory`
returns (`category.ID`) - not a string. QuickRoll's slash command was
calling `Settings.OpenToCategory("QuickRoll")` with the literal panel-name
string, and `BuildOptionsPanel()` discarded the `category` object it got
back from registration instead of keeping it - so there was nothing
correct to pass even if the slash handler had wanted to. Every single
`/qr` (and `/quickroll`) call hit this and threw, on this client, with no
addon-code path that could have avoided it.

**Fix (v1.13)**: added two module-level locals, `optionsCategory` and
`optionsPanelFrame`, declared right before the slash command (so the
slash handler's closure and `BuildOptionsPanel()` share the same
upvalues). `BuildOptionsPanel()` now sets `optionsCategory = category`
(new Settings API path) or `optionsPanelFrame = panel` (legacy
`InterfaceOptions_AddCategory` fallback path) instead of discarding them.
The slash handler now calls `Settings.OpenToCategory(optionsCategory.ID)`
and, on the legacy path, `InterfaceOptionsFrame_OpenToCategory(optionsPanelFrame)`
- the actual panel frame, not a string - matching AHQuickPost's already-
proven fix exactly.

**Why this probably resolves Bug #2 without any further persistence
investigation being needed**: every past test of "change a rarity rule/
create a profile/toggle auto-confirm, then check if it survived" depended
on the options panel actually being open and clickable. If `/qr` has been
throwing this error every time since the panel was switched to the modern
Settings API (v1.8, 2026-12-30), then **no click ever reached the UI
controls at all** - the "empty `profiles.Default`" finding from the
2026-12-31 deep-research entry isn't evidence of a save-pipeline bug, it's
exactly what you'd expect if the user was never able to actually press a
button in the first place. This reframes the whole v1.9-v1.12 persistence
saga: AceDB-3.0 itself, the charKey fix, and the full save/load pipeline
may all have been correct the entire time - there was simply no way to
generate data to persist.

**Not yet confirmed working** - same rule as always: needs a real test
where `/qr` opens cleanly, a rarity rule is changed, and a relog/relaunch
confirms it survived, before calling this resolved. If the panel now opens
but changes STILL don't survive, that would reopen Bug #2 as a genuinely
separate, still-unexplained issue - don't assume this one fix closes both
without that follow-up test.

## UPDATE 2027-01-01 (later same day): v1.13 confirmed `/qr` opens cleanly,
## but the rarity-rule persistence loss is STILL real - and `/dump` turns
## out to be non-functional on this client, which had been silently
## invalidating the whole diagnostic direction

User retested after v1.13 (the `Settings.OpenToCategory` fix) with three
screen recordings, extracted frame-by-frame the same way as the first one
(no ffmpeg installed system-wide - pulled the `ffmpeg-static` npm package
into the scratchpad each time, ffprobe'd duration/resolution, extracted
frames at 3-5fps, read individual frames directly):

1. **`/qr` opens with no error now** (confirmed visually - the options
   panel displays correctly via Game Menu -> AddOns -> QuickRoll, which is
   where `Settings.OpenToCategory(optionsCategory.ID)` actually routes on
   this client). The v1.13 fix holds.
2. User clicked the rarity cycle button for Green (Uncommon) and ran
   `/dump QuickRollSettingsDB.profiles.Default.raritySettings`, twice
   (once pre-reload, once post-reload) - both times chat showed:
   ```
   Dump: value=QuickRollSettingsDB.profiles.Default.raritySettings
   empty result
   ```
   **This is not Blizzard's real `/dump` output** - it's echoing the
   literal typed text back, not evaluating it as an expression (real
   `/dump` would show `value=<actual table contents>`). Whatever has
   `/dump` on this client (confirmed NOT an override in any installed
   addon's `.lua` - grepped every addon folder for `SLASH_DUMP`/`"empty
   result"`, found nothing that defines this exact behavior, so this is
   either a client-side dump implementation quirk or something not found
   by a plain text grep) simply does not evaluate nested-table dot-path
   expressions. **Every `/dump`-based result from the 2026-12-31 deep-
   research entry and this entry's own earlier exchange was meaningless -
   it would have printed this same "echoed text + empty result" output
   regardless of what QuickRollSettingsDB actually contained.** Don't use
   `/dump` for anything on this client going forward without separately
   re-confirming it actually evaluates first (e.g. `/dump 1+1` and check
   for `value=2`, not `value=1+1`).
3. A follow-up, more careful test (screen-recorded, reviewed frame by
   frame): open `/qr`, click Green's cycle button, **directly read the
   button's own label** (confirmed via screenshot: it correctly changed
   from "Off" to "Greed" - the click handler DOES fire and DOES write
   `profile.raritySettings[2] = "greed"` into the real live table,
   settling the "is the UI click even registering" question for good -
   it is), then `/reload`. **After the reload, the live SavedVariables
   file still showed `profiles.Default = {}`, completely empty** -
   confirmed by reading the file directly (not `/dump`), both immediately
   before this message was sent and via the harness's own file-change
   notification after the user ran `/reload`.

**Net result: the UI-click theory is now fully ruled out (the click
demonstrably works), and the "it's just /dump lying to us" theory is also
ruled out (confirmed via direct file reads, independent of /dump
entirely) - this is a real, reproducible loss between "correctly set in
memory, confirmed on-screen" and "written to disk," with the cleanest
repro yet.**

**Working theory, traced against the actual installed AceDB-3.0.lua
source**: AceDB-3.0's own `logoutHandler` (registered on `PLAYER_LOGOUT`
at library-load time, for every database in `AceDB.db_registry`,
unconditionally, not something this addon's code controls) calls
`db:RegisterDefaults(nil)` on every logout/reload - which runs
`removeDefaults(self.profile, self.defaults.profile)` to strip any
profile value that merely equals its own default, keeping the saved file
lean (standard, intentional Ace3 behavior - this is also why `global`
only ever shows `defaultBindSet` and never `enabled`/
`promptOnUnhandledRoll`/`autoConfirmBind`, since those three always equal
their own defaults - NOT a bug, confirmed separately). Read
`removeDefaults`'s actual source closely: for a table-valued default
(`raritySettings = {}`), it recurses with the EMPTY default sub-table
(a no-op, nothing to strip inside), then deletes the whole sub-table only
`if next(db[k]) == nil` - i.e., only if it's ACTUALLY EMPTY. A real entry
like `raritySettings[2] = "greed"` means `next()` is non-nil, so by this
reading **it should NOT be deleted** - meaning this exact mechanism, read
in isolation, shouldn't explain the loss. This is flagged explicitly as
not yet reconciled with the observed empty result - either this reading
of `removeDefaults` is subtly wrong in a way not yet spotted, or
something else entirely (possibly specific to this client's AceDB fork,
like the `RegionalUniqueNamesEnabled` branch already found elsewhere in
this same file) intervenes between this cleanup and the native save.

**v1.14: added ONE temporary, single-purpose diagnostic** (explicitly NOT
a repeat of the v1.9/v1.10 permanent-instrumentation mistake - this is a
single `print()` at a single well-understood moment, already planned for
removal once it answers this one question) - a new frame registers its
own `PLAYER_LOGOUT` handler *after* `QuickRoll.lua` loads (i.e. after
AceDB-3.0.lua's own frame already registered its handler at library-load
time, so ours fires AFTER AceDB's own `RegisterDefaults(nil)` cleanup
runs), printing every `raritySettings` entry and a count, straight to
chat (not SavedVariables - avoids the v1.9/v1.10 "new global write itself
crashes" failure mode entirely). Chat history survives a `/reload`
(already confirmed true earlier in this investigation), so the printed
line(s) will still be readable right after reloading.

**v1.14's print-at-PLAYER_LOGOUT approach didn't work - not because the
theory was wrong, but because the message was never observable.** Tested
via screen recording (extracted at native 30fps around the exact
/reload moment): the UI tears down within a single frame of submitting
`/reload` - no intermediate frame ever showed updated chat text, and
critically, **the message wasn't in the chat scrollback after the reload
completed either** - directly confirmed by screenshot: the old session's
very last chat line is immediately followed by the new session's first
addon-load line, with no `diag:` line between them. Whatever makes chat
history generally survive a `/reload` on this client (confirmed true
multiple times earlier in this investigation) apparently doesn't apply to
a `print()` called from inside the `PLAYER_LOGOUT` handler itself - the
message is lost before it can be persisted/rendered, not proof that the
handler didn't run.

**v1.15: moved the diagnostic off chat entirely, onto the one thing we
know actually persists - `QuickRollSettingsDB` itself.** The
`PLAYER_LOGOUT` handler now writes the `raritySettings` entry count into
`QuickRollSettingsDB.diagRaritySettingsCountAtLogout` (a plain sibling
key, same global that's already proven reliable for `profileKeys`/
`defaultBindSet` - AceDB's own cleanup only touches its own registered
sections, never unknown sibling keys, confirmed by source reading
multiple times in this file already). At the START of the *next* load,
that stored value gets printed as an ordinary load-time chat message
(`QuickRoll: diag: raritySettings had N entries at last logout`) and
immediately cleared - turning an unobservable mid-teardown print into a
completely ordinary, already-proven-visible load message.

**Next step, not yet done**: repeat the exact same test (click Green to
Greed, confirm the button label changes, `/reload`), then read the NEW
session's early chat messages for this `diag:` line. Three possible
outcomes, each pointing somewhere different:
- **Shows "1 entries"**: the data was still correctly in memory right
  after AceDB's own `RegisterDefaults(nil)`/`removeDefaults` cleanup ran -
  the loss happens later, in the native save/serialize step itself.
  Something genuinely client-specific, not fixable from this addon's own
  code in the usual way - would need a different persistence strategy
  entirely (revisit the "AH QuickPost doesn't have this problem"
  comparison more carefully: check whether AH QuickPost's persisted data
  is ALL simple/flat values, or whether it also has array/table-shaped
  per-profile data surviving fine - that comparison would tell us whether
  this is specific to non-flat/numeric-keyed table values).
- **Shows "0 entries"**: `removeDefaults` (or something adjacent to it) IS
  wiping real, non-default data - contradicting this file's own earlier
  reading of the library's source, meaning that reading needs to be
  redone more carefully, since something in the reasoning above would
  then be confirmed wrong.
- **No `diag:` line appears at all** (the stored value itself didn't
  survive either): the loss isn't specific to AceDB/profile data at
  all - even a plain top-level sibling key written during
  `PLAYER_LOGOUT` doesn't make it to disk. That would point at something
  about *writing during logout specifically* being broken on this client,
  independent of AceDB entirely - a significant, different finding,
  worth testing in isolation next (e.g. a value set well before logout,
  not inside the `PLAYER_LOGOUT` handler itself).

Remove the v1.15 diagnostic block entirely once this is answered,
regardless of which way it points.

## UPDATE 2027-01-01 (later still): v1.15's retest came back too - the
## stored value didn't survive either. v1.16 isolates the real variable:
## is it specifically "written inside a PLAYER_LOGOUT handler", or is ANY
## mid-session write invisible to this client's save?

Repeated the click-Greed/`/reload` test with v1.15 installed. Checked the
chat carefully via frame-by-frame video review - confirmed the exact
boundary between the old and new session (`"Spare Parts waves at Cynister
Stonebreaker."` immediately followed by `"Informant v6.1.DEV loaded"`,
then several lines later `"QuickRoll: Loaded. Profile \"Default\": 0 item
override(s)."`), with **no `diag:` line anywhere in between**. Confirmed
via direct code reading that the diag-print block runs well before the
`"Loaded..."` print in file-execution order, so if it had fired, it would
have appeared before that line, not after - it simply didn't fire, or the
value it would have printed was nil.

This means `QuickRollSettingsDB.diagRaritySettingsCountAtLogout`, a write
made from inside a `PLAYER_LOGOUT`-triggered handler, did not survive to
the next session - same outcome as v1.14's chat print (also written
inside that same handler). Two different mechanisms (a `print()` and a
table field write), both triggered from code running inside an
addon-registered `PLAYER_LOGOUT` handler, have now both failed to take
effect or persist. That's suspicious in its own right - worth keeping in
mind - but it doesn't yet prove anything about the ORIGINAL bug, because
the real rarity-button click happens interactively, mid-session, NOT
inside a `PLAYER_LOGOUT` handler. What's still not isolated is whether
the real failure mode is "writes made specifically inside a
`PLAYER_LOGOUT` handler don't stick" (which wouldn't by itself explain
the rarity-click loss) or something broader: "this client's save
mechanism only ever reflects whatever the SavedVariables table already
looked like very early in the session (e.g. at/near file-load time), and
never picks up ANY later mutation, regardless of when or how it's made."
The second theory would also explain why `profileKeys`/
`global.defaultBindSet` always look correct: those are set by AceDB's own
`:New()` call very early in file load, so under this theory they'd just
be faithfully re-saving whatever was already true before the session even
started, not proof the save mechanism notices real changes - genuinely
unverified whether either of those two fields has ever been observed to
change value mid-investigation and then correctly persist the NEW value,
versus simply having been stuck at the same value since before this
investigation began.

**v1.16: added a plain `/qr test` slash command** - sets
`QuickRollSettingsDB.diagTestMarker = date("%H:%M:%S")`, nothing else, no
AceDB involved, no event handler involved, just an ordinary mid-session
table write triggered directly by typing a command. This isolates the
variable cleanly: run `/qr test` a minute or so into a normal play
session (NOT immediately after login, so it's unambiguously a
mid-session write, not something indistinguishable from file-load-time
state), then `/reload`, then read the live SavedVariables file directly
(no need to catch anything in chat this time - just check whether
`diagTestMarker` exists in the file afterward and holds the time it was
set).
- **If `diagTestMarker` shows up correctly**: an ordinary mid-session
  write works fine - the failure is specific to writes made inside a
  `PLAYER_LOGOUT` handler (both v1.14 and v1.15's mechanism), which still
  doesn't explain the rarity-click bug on its own, and `raritySettings`
  needs a fresh look at what's different about IT specifically (is it the
  only thing using a numeric/non-string table key anywhere in this
  addon's persisted data? Worth checking AH QuickPost's own persisted
  shapes again with this specific lens).
- **If `diagTestMarker` is missing/nil**: mid-session writes in general
  don't survive on this client, regardless of mechanism - a much bigger
  finding, meaning the "frozen at early-session snapshot" theory above is
  likely correct, and no addon-side code fix exists for this at all
  (would need to find some OTHER already-working addon on this account
  that demonstrably saves a value changed well into a session, not just
  at login, to either corroborate or rule out client-wide applicability
  before concluding that).

Remove the `/qr test` command (and the now-answered v1.15 diagnostic
block) once this is confirmed either way.

## UPDATE 2027-01-01 (later still): v1.16's result came back - and it's a
## genuinely new, narrow, very promising finding. v1.17 tests a specific
## nesting-depth theory directly.

Read the live SavedVariables file directly after the user's test:

```
QuickRollSettingsDB = {
  profileKeys = { ["Talon Stormshot"] = "Default" },
  diagRaritySettingsCountAtLogout = 1,
  diagTestMarker = "21:01:43",
  global = { defaultBindSet = true },
  profiles = { Default = {} },
}
```

Two big things in one read:

1. **`diagTestMarker` survived** - an ordinary mid-session slash-command
   write, no AceDB, no event handler, just a plain field set. This
   settles it: mid-session writes DO survive on this client in general.
   The "frozen at early-session snapshot" theory from the previous entry
   is wrong.
2. **`diagRaritySettingsCountAtLogout` also survived, and reads `1`** -
   this value was computed by counting `profile.raritySettings` entries
   from *inside* the `PLAYER_LOGOUT` handler, after AceDB's own cleanup
   had already run. A non-zero count proves AceDB's `removeDefaults`
   genuinely does NOT strip a real (non-default) rarity entry, exactly
   as this file's source-level reading always predicted, AND proves a
   write made inside the logout handler itself can survive too (so
   v1.14/v1.15 not showing up before wasn't "logout-handler writes never
   survive" as a general rule either - still unclear why those two
   specific earlier attempts didn't show, but not worth chasing further
   now that a cleaner signal exists).

And yet **`profiles.Default` is still a completely empty table** - the
actual `raritySettings[2] = "greed"` entry that produced that count of 1
never made it into the saved profile, even though a sibling top-level key
computed from the exact same in-memory table, at the exact same moment,
did survive.

**New theory, much narrower than anything tried before: a nesting-depth
problem in this client's native save/serialize step.** Every key that has
ever been confirmed to survive is at most 2 levels deep from
`QuickRollSettingsDB` (`global.defaultBindSet`, `profileKeys["Talon
Stormshot"]`, the new `diagTestMarker`/`diagRaritySettingsCountAtLogout`
at depth 1). `profiles.Default` itself (depth 2, an empty table) DOES get
created and saved correctly as `{}` - but nothing living INSIDE it
(`raritySettings`, depth 3, with quality->choice entries a 4th level
down) has ever once survived, across every test in this entire
investigation. That pattern - the container key appears, always empty -
is consistent with a depth cutoff in the native serializer, not with
AceDB, the UI, or the logout-timing theories tried so far.

**v1.17: added `/qr test2`**, a second, fully isolated, AceDB-independent
diagnostic - writes `QuickRollSettingsDB.diagNestTest = { level2 = {
level3 = "hello-<time>" } }` directly, a plain sibling key with the exact
same nesting depth as `profiles.Default.raritySettings` but with zero
AceDB/profile machinery involved at all. Run `/qr test2` mid-session (any
time), `/reload`, then check the live file for `diagNestTest`:
- **If `diagNestTest` is completely missing**: depth alone isn't the
  story either - something more specific to AceDB's own profile section
  is still in play, and this theory needs rethinking.
- **If `diagNestTest` shows up as `{}` (present but empty, `level2`
  stripped)**: strong confirmation of a real depth-limit bug in this
  client's native SavedVariables writer - a genuine, client-level
  limitation, not fixable by restructuring this addon's own code in the
  usual way. The real fix would be to flatten this addon's own persisted
  shape instead (e.g. store `raritySettings` as a single encoded string
  value directly on `profiles.Default` rather than a nested sub-table, or
  move it up to a flatter structure entirely) - avoiding depth-3+ nesting
  rather than trying to make the client save it correctly.
- **If `diagNestTest.level2.level3` survives intact**: the depth theory is
  wrong too, and whatever's special about `raritySettings` specifically
  needs a different angle (e.g. something about AceDB's own profile
  section handling, separate from plain nesting depth).

Remove `/qr test`/`/qr test2` and the v1.15/v1.16 diagnostic state once
this is resolved.

## UPDATE 2027-01-01 (later still): v1.17's result came back - the
## nesting-depth theory is dead. v1.18 tests a narrower, better-fitting
## theory instead: mutating a table that already existed vs. assigning a
## fresh one.

Read the live file directly after the user's test:

```
["diagNestTest"] = {
  ["level2"] = {
    ["level3"] = "hello-21:06:39",
  },
},
```

Fully intact, 3 levels deep, exactly the same shape/depth as
`profiles.Default.raritySettings`. This rules out a nesting-depth limit
outright - a freshly-assigned nested table saves correctly no matter how
deep.

**What's left, now that depth is ruled out**: every single value ever
confirmed to survive (`diagTestMarker`, `diagRaritySettingsCountAtLogout`,
`diagNestTest`, and originally `profileKeys`/`global.defaultBindSet` from
AceDB's own `:New()`) was created with a fresh `=` assignment during the
session it was saved. The one thing `raritySettings` has that none of
these diagnostics have reproduced yet: AceDB's `copyDefaults` creates it
as an EMPTY table at load time (`rawset(dest, "raritySettings", {})`),
and the rarity-button click only ever MUTATES that already-existing table
in place (`profile.raritySettings[quality] = nextChoice`) - it never
reassigns `raritySettings` itself, or `profiles.Default`, or anything
above it, during the session. **New, better-fitting theory: this
client's save mechanism may only pick up a key that was freshly assigned
at some level during the session, not a pre-existing table that's only
had its contents mutated in place without ever reassigning a reference to
it.**

**v1.18: added `/qr test3`**, designed to isolate exactly that, requiring
two separate runs across a reload to be a valid test:
1. First run (this session): `QuickRollSettingsDB.diagMutateTest` doesn't
   exist yet, so it gets created fresh (`= {}`) and `.foo` set in the same
   breath - this run alone doesn't distinguish anything new yet (it's
   still "a fresh assignment this session," same as `diagNestTest`).
   `/reload` after this first run.
2. Second run (the NEW session): `diagMutateTest` now already exists,
   restored from disk - the code takes the `else` branch this time, ONLY
   mutating `.foo` on the already-loaded table, never reassigning
   `diagMutateTest` (or anything above it) this session. This is the
   actual repro of `raritySettings`' exact situation. `/reload` again
   after this second run, then check the file for `diagMutateTest.foo`'s
   value:
   - **If it shows the SECOND run's timestamp**: mutating a pre-existing
     table in place survives fine too - this theory is also wrong, and
     whatever's actually different about `raritySettings` specifically
     still isn't found (would need to look at AceDB's own profile-section
     handling more specifically next, not generic table mechanics).
   - **If it shows the FIRST run's timestamp (i.e. the second run's
     change to `.foo` was silently lost, even though the table itself is
     still there)**: strong confirmation - this client's save mechanism
     doesn't pick up in-place mutations of a table that already existed
     before the session started, only fresh top-level assignments. The
     real fix would then be to make every write to `raritySettings` (and
     `itemOverrides`) go through a full top-level reassignment instead of
     a nested mutation - e.g. `profile.raritySettings = CopyWithChange
     (profile.raritySettings, quality, nextChoice)` instead of `profile.
     raritySettings[quality] = nextChoice`, or more simply,
     unconditionally reassigning `QuickRollSettingsDB.profiles` (or at
     least `QuickRollSettingsDB.profiles[activeProfileName]`) to itself
     right after every mutation, to force whatever change-detection this
     client uses to notice it.

Needs two test runs with a `/reload` between them (not just one) to be
meaningful - make sure that's done before reading the result.

## UPDATE 2027-01-01 (later still): v1.18's result came back - mutate-in-
## place ALSO survives fine. Every generic Lua-mechanics theory is now
## ruled out. v1.19 targets the one remaining, much narrower hypothesis:
## something specific to AceDB's own profile section, tested two ways at
## once.

Read the live file directly after both runs of the two-run `/qr test3`
protocol:

```
["diagMutateTest"] = {
  ["foo"] = "21:10:36",
},
```

`21:10:36` is clearly the SECOND run's timestamp (several minutes after
the `~21:07` batch that included the first run, `diagTestMarker`, and
`diagNestTest`). **The second run's change survived** - meaning mutating
a field on an already-existing, previously-loaded-from-disk table, with
no reassignment of the table itself or anything above it that session,
works completely fine on this client.

**This rules out every generic Lua-mechanics theory tried so far**:
nesting depth (v1.17), writes made inside `PLAYER_LOGOUT` (v1.15/v1.16),
and now mutating a pre-existing table in place (v1.18) all survive
correctly. Four different synthetic tests, four confirmed successes. Yet
`profile.raritySettings[quality] = nextChoice` - structurally the exact
same kind of operation - has never once survived, across every single
test in this entire investigation.

**What's actually different, now that every generic mechanic is
exhausted**: `profile.raritySettings` isn't created by this addon's own
code with a plain `=` like `diagMutateTest` was - its container is
created by AceDB's library internals (`copyDefaults`, via `rawset(dest,
k, {})`), and it's accessed through `aceDB.profile` (an AceDB object
property backed by a metatable on first access, confirmed via
`dbmt.__index` reading earlier), not a direct `QuickRollSettingsDB.x`
path written by this addon's own code. Two distinct remaining
possibilities, now tested in parallel rather than guessed at one at a
time given how many rounds this has already taken:

**v1.19 adds two more isolated tests at once**:
- **`/qr test4`** - reproduces AceDB's exact container-creation method
  (`rawset(QuickRollSettingsDB, "diagRawsetTest", {})` instead of a plain
  `=`), then mutates `.bar` on a second run, same two-run-plus-reload
  protocol as `test3`. Isolates whether `rawset`-created containers
  specifically behave differently from plain-assigned ones.
- **`/qr test5`** - the most direct test possible: writes into the REAL
  `profile.raritySettings` table via a slash command
  (`profile.raritySettings[2] = "greed"`), using the exact same `profile`
  upvalue the rarity buttons themselves use - just triggered by typing a
  command instead of clicking a button. Single run, no two-step protocol
  needed (unlike test3/test4, this mutates the REAL thing we actually
  care about, so one `/reload` after running it is the whole test).
  - **If `/qr test5`'s change ALSO fails to survive**: confirms the bug is
    genuinely about this specific AceDB-managed table/section, not about
    the options panel's button code at all - narrows the next step to
    AceDB's `profile`/metatable machinery specifically (would need to
    look at whether `dbmt.__index`'s cached `rawset(self, "profile",
    profile)` onto the `aceDB` object itself, rather than onto
    `QuickRollSettingsDB` directly, matters somehow - `aceDB` itself isn't
    part of what gets saved, only `QuickRollSettingsDB` is, so this would
    need to be reconciled carefully).
  - **If `/qr test5`'s change survives**: huge, surprising finding - the
    bug would be specific to the OPTIONS PANEL's button closures
    specifically (e.g. some kind of stale-reference/closure-capture issue
    in `BuildOptionsPanel`'s cycle-button code), not AceDB or persistence
    at all - would need to re-read the button's `OnClick` handler
    (`BuildOptionsPanel()`, the `cycleButton:SetScript("OnClick", ...)`
    block) very carefully for exactly this.

Run `/qr test4` twice with a `/reload` between (same protocol as
`test3`), and `/qr test5` once followed by one `/reload` - can be done in
the same overall test session. Then check the file for both
`diagRawsetTest.bar` and `profiles.Default.raritySettings`.

## UPDATE 2027-01-01 (later still): v1.19 came back - test4 (rawset
## container) ALSO survives; test5 (writing the REAL profile.raritySettings
## directly, bypassing the button entirely) FAILED, same as the button
## always has. This is the most important result of the whole
## investigation - it points at a specific, well-precedented mechanism on
## this exact client, already documented once before in this file.

Read the live file after the full test4+test5 protocol:

```
["diagRawsetTest"] = { ["bar"] = "21:17:31" },   -- survived (test4)
["profiles"] = { ["Default"] = {} },             -- still empty (test5 failed)
```

`test4` (a `rawset`-created container, matching AceDB's own
`copyDefaults` pattern exactly, mutated in place on a second run) survived
fine - rules out `rawset` vs plain assignment as the distinguishing
factor. `test5` - writing `profile.raritySettings[2] = "greed"` directly
via a slash command, using the exact same `profile` upvalue the real
rarity buttons use, with NO button/closure involved at all - still did
not survive. **This rules out the options-panel button code as the
cause.** The bug is specifically about writes made through the `profile`
(`aceDB.profile`) reference itself, no matter how they're triggered.

**The one theory that reconciles every single result in this entire
investigation, and lines up with already-documented history of this
exact client**: this project's OWN 2026-12-23 entry already established
that this "Forever" client's native SavedVariables restore step does not
reliably complete before an addon's file executes (that's the entire
reason the original symlink-based restore workaround existed, before
being removed on 2026-12-25 on the strength of AH QuickPost's comparison).
AceDB-3.0's `:New("QuickRollSettingsDB", ...)` does `tbl = _G[name]`
**once**, at file-load time, and caches that table as `aceDB.sv` - and
from there, `profile` (a module-level upvalue, also captured once,
never re-fetched) is a reference reached through `aceDB.sv.profiles.
Default`. If the restore step on this client completes LATE - after
`AceDB:New()` has already run and grabbed whatever `_G["QuickRollSettingsDB"]`
was at that moment (nil, or an empty table) - then `_G["QuickRollSettingsDB"]`
gets REPLACED by the real, disk-loaded table sometime after, while
`aceDB.sv` (and `profile`, and `db`) are left pointing at the original,
now-orphaned, no-longer-reachable table. Every write through `profile`
from that point on mutates an object nothing will ever save again.

**This also explains, in one stroke, why every diagnostic value that DID
survive, survived**: `/qr test` through `/qr test4` all wrote using the
literal global name directly in the writing statement
(`QuickRollSettingsDB.xxx = ...`) - which in Lua always re-reads whatever
`_G["QuickRollSettingsDB"]` CURRENTLY is, at the moment each line
executes (there is no hidden caching of a global name reference the way
there is for a `local` upvalue) - so these always land in the real,
final, post-restore table, regardless of how early AceDB's own reference
became stale.

**It also reconciles the AH QuickPost comparison that led to removing the
original workaround on 2026-12-25, rather than contradicting it**: that
conclusion ("the native mechanism works fine, AH QuickPost proves it")
is still correct for AH QuickPost specifically, almost certainly because
AH QuickPost's own code always reads/writes its SavedVariables via the
literal global name directly, the same pattern that's worked in every
`/qr test*` diagnostic here, rather than caching a long-lived local
reference to it once at load time the way `local profile = aceDB.profile`
does. Both conclusions can be true at once: the underlying client bug
(delayed restore) was real and consistent the whole time; it simply only
bites code that caches a reference across the restore's completion,
which AceDB-based code does by design and AH QuickPost's own code style
happens not to.

**v1.20: added `/qr test6`**, a pure read-only check - `aceDB.sv ==
QuickRollSettingsDB` (a direct table identity comparison, Lua compares
tables by reference) - run any time, no reload needed, answer prints
immediately to chat.
- **If it prints `false`**: confirms the theory outright - `aceDB.sv` is
  a different, orphaned table from the current global. The fix would be
  to delay `LibStub("AceDB-3.0"):New(...)` itself - e.g. run it from a
  `PLAYER_LOGIN` or `ADDON_LOADED`/`PLAYER_ENTERING_WORLD` handler instead
  of unconditionally at file-load time - so it captures `_G["QuickRollSettingsDB"]`
  only after this client's own (slow/delayed) restore has actually
  finished, rather than immediately when the file executes.
- **If it prints `true`**: the identity theory is wrong despite how well
  it fits everything else, and this needs yet another angle - worth
  checking at that point whether the SAME check, run a second time much
  later in the session (not just once early), ever flips from `true` to
  `false` mid-session (which would mean the global gets reassigned WHILE
  already playing, not just during an early load-time race).

## UPDATE 2027-01-01 (later still): v1.20 confirmed it - `aceDB.sv ==
## QuickRollSettingsDB? false`. Root cause found. v1.21 is the real fix,
## not another diagnostic - and removes the entire `/qr test*` family now
## that the question they existed to answer is finally answered.

Chat, right after a normal login, frame-by-frame confirmed:

```
QuickRoll: diag: aceDB.sv == QuickRollSettingsDB? false
```

Confirmed. `AceDB-3.0:New("QuickRollSettingsDB", ...)`, called
unconditionally at ordinary file-load time (the standard, normally-correct
pattern every addon uses), captured a reference to whatever
`QuickRollSettingsDB` happened to be at that exact moment - on this
client, a pre-restore table - which then got silently replaced by the
real, disk-loaded table moments later (this client's SavedVariables
restore not reliably completing before an addon's own file executes was
already documented once before, in the 2026-12-23 entry above, from
before the AceDB switch - it turned out to still be true afterward, just
hitting in a different, much harder-to-see way: nothing crashed, no
error, the UI and every in-memory read looked completely correct all
session, because `profile`/`db`/`aceDB.sv` all consistently referenced
the SAME orphaned table - it just wasn't the one anything ever saves).
This explains every single result across the entire `/qr test`-`test6`
sequence in one stroke: every write that used the literal global name
directly (`QuickRollSettingsDB.xxx = ...`) always re-read whatever the
global CURRENTLY was and therefore always landed correctly; every write
that went through `profile`/`aceDB.sv` (however it was triggered - a
button click, a direct slash-command write, mutating an existing table,
even AceDB's own `PLAYER_LOGOUT` cleanup) mutated the orphaned copy and
was lost.

**v1.21: the actual fix, not another diagnostic.** Restructured the file
so `aceDB`/`db`/`profile`/`activeProfileName` are declared (as `nil`)
near the top - before every closure that reads them, so they work as
shared upvalues throughout the file exactly as before - but are only
given their real values inside a new `InitializeAddon()` function, called
through a new `WaitForStableSavedVariables()` helper that polls
`QuickRollSettingsDB`'s table identity every 0.1s and only proceeds once
it's held steady across 10 consecutive checks (1 second), capped at 5
seconds total elapsed as a safety net so a pathological case still
initializes eventually instead of hanging forever. `InitializeAddon()`
now contains everything that used to run unconditionally at file-load
time: the one-time old-format migration, the `isFirstLoginForThisCharacter`/
`aceCharKey` computation, the actual `AceDB:New()` call, the
`preferredDefaultProfile` redirect, profile/callback setup, the
(moved-in, no-longer-separately-PLAYER_LOGIN-triggered) default-keybind
assignment (`EnsureDefaultKeybind()`, folded in from the old standalone
`bindLoader` frame), and the final `BuildOptionsPanel()` call and
"Loaded" print - all of it now happens only once the global's identity is
confirmed stable, closing the gap at its source instead of patching
around it afterward.

Added defensive `if not db then return end` / `if not db or not profile
then return end` guards in `TryAttachAlwaysRow`, the loot-roll event
handler, and the `StaticPopup_Show` hook, plus a `"Still loading - try
again in a moment"` guard in the slash command handler - protects against
the (very unlikely, since the whole stabilization wait is usually well
under a second) edge case of a loot roll, bind popup, or `/qr` happening
before `InitializeAddon()` has run for the first time this session.

**Every `/qr test`/`test2`-`test6` diagnostic branch, the v1.14/v1.15
`PLAYER_LOGOUT` diag frame, and their leftover `QuickRollSettingsDB`
sibling keys (`diagTestMarker`, `diagNestTest`, `diagMutateTest`,
`diagRawsetTest`, `diagRaritySettingsCountAtLogout`) are removed
entirely** - per this project's own stated intent for every one of
them, now that the question each was built to answer is conclusively
answered. `InitializeAddon()` also clears out any of these keys still
sitting in an existing save file, once, as a small cleanup.

**Not yet confirmed working** - same rule as always: needs a real test
where a rarity rule is changed, a `/reload` happens, and the change is
still there afterward, before calling this resolved. Given how
thoroughly the mechanism was isolated this time (a direct, repeated,
multi-angle confirmation of the exact root cause, not a guess), this is
expected to actually fix it - but confirm before closing this out.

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

## UPDATE 2027-01-02: confirmed still failing in a real group-loot scenario,
## with a new, important clue - the v1.22 diagnostic print itself never
## fired. v1.24 closes the exact gap that made this silent.

Persistence is long since fixed (v1.21) and the v1.22 diagnostic print
(added earlier this same day specifically so a failure would be visible in
chat) was live and deployed. A real screenshot from a 5-player Scholomance
group showed the native "Looting Skin of Shadow will bind it to you."
popup still sitting on screen - but **neither of v1.22's two prints
("Auto-confirmed..." or "Didn't auto-confirm...") appeared anywhere in
chat for this item**, even though an adjacent QuickRoll print ("Auto-Greed:
[Skin of Shadow]", from the separate roll-decision feature) fired
correctly in the same chat frame moments earlier - ruling out "the addon
hadn't loaded/initialized yet" as the cause, since that print path also
needs `db`/`profile` to be ready.

**Root cause of the SILENCE specifically (confirmed by reading the code,
not guessed)**: `IsBindLootPopup(which, data)` returns `false` when none of
its three match paths (`which == "LOOT_BIND"`, a string-text match, or a
`LOOT_BIND_CONFIRM`-event-corroborated slot match) succeed - and the hook's
very next line was `if not matchedVia then return end`, with no print of
any kind on that path. A popup StaticPopup_Show fires for that nothing
recognizes as loot-bind-shaped produces **zero chat output**, identical to
a popup never firing at all - exactly what made this specific miss
untraceable from chat alone.

**Most likely actual trigger for THIS popup not matching (probable, not
directly observed)**: this file's own v1.2 entry above already documents
a real prior case (Frayed Abomination Stitching) where this client's
loot-bind dialog used a non-`"LOOT_BIND"` key *and* the text fallback also
failed, reasoned at the time to most likely be because this server's
version of the dialog sets `.text` to a function rather than a plain
string - the old text fallback's `type(text) == "string"` check would
never match a function-valued `.text`, regardless of what it would
actually render. This group-loot screenshot is consistent with hitting
that same already-diagnosed gap again, just never fixed until now.

**v1.24 fix**: replaced reading `StaticPopupDialogs[which].text` directly
with `GetResolvedPopupText(which)`, which calls the real Blizzard
`StaticPopup_Visible(which)` to find whichever `StaticPopupN` frame is
currently showing that key, and reads `popup.text:GetText()` - the
ALREADY-RESOLVED rendered string. Since `hooksecurefunc` runs our hook
*after* Blizzard's own `StaticPopup_Show` has already executed and set
that FontString, this works regardless of whether the source `.text` was
a plain string or a function, without this addon ever needing to guess
that function's own call signature (which would have been fragile -
Blizzard calls it as `function(self, data, data2)` with the POPUP FRAME
as `self`, not anything this hook's own arguments give it directly).

**Also added**: a narrow, one-time-per-key diagnostic print for the case
where a popup *still* doesn't match any of the three heuristics, gated on
a real `LOOT_BIND_CONFIRM` event having fired within the last 5 seconds
(a loot-bind-specific signal, not "any popup at all" - avoids spamming on
unrelated dialogs). If this exact scenario ever recurs despite the v1.24
fix, this should now at least print something (`diag: popup key '...'
didn't match...`) instead of staying completely silent - closing the
evidence gap even if v1.24's specific fix doesn't turn out to be
sufficient on its own.

**Not yet confirmed working** - same rule as always in this file: this is
a well-reasoned fix for an already-partially-diagnosed gap (not a blind
guess), verified by hand-tracing the Lua logic and the real documented
Blizzard `StaticPopup_Visible`/FontString APIs (no local Lua interpreter
or WoW client access available to run it directly), but needs a real
group-loot bind-on-pickup item to loot and a clean look at chat afterward
before calling this resolved. If it fires the new `diag:` print instead of
"Auto-confirmed..."/"Didn't auto-confirm...", that's valuable evidence
for the next round, not a failure of this fix to report back.
