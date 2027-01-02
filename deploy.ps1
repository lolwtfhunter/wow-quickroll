# Copies the addon's source files into the live WoW AddOns folder for testing.
# Matches the .toc's file list - update both if a new source file is added.
$dest = "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\QuickRoll"
New-Item -ItemType Directory -Force -Path $dest | Out-Null

$files = @(
    "QuickRoll.toc",
    "UIKit.lua",
    "QuickRoll.lua",
    "Bindings.xml"
)

foreach ($f in $files) {
    Copy-Item -Path (Join-Path $PSScriptRoot $f) -Destination $dest -Force
}

# AceDB-3.0 + its dependencies (LibStub, CallbackHandler-1.0) - see CLAUDE.md
# "switched to AceDB-3.0" entry. Copied wholesale so an update to any vendored
# library file here also reaches the live install.
Copy-Item -Path (Join-Path $PSScriptRoot "Libs") -Destination $dest -Recurse -Force

# No SavedVariables workaround needed - see CLAUDE.md "course correction"
# (2026-12-25). A prior symlink/capture/merge trick (QuickRollCapture.lua,
# QuickRollSettingsDB_Restore.lua, QuickRollMerge.lua) was removed after the
# sibling AH QuickPost project proved the client's native SavedVariables
# restore/save works fine with a plain ## SavedVariables declaration and no
# workaround at all. If stale copies of those three files are still sitting
# in the installed AddOns folder from before this change, clean them up so
# they don't linger (they're no longer listed in the .toc, so WoW ignores
# them either way, but leaving them around is confusing).
$staleFiles = @("QuickRollCapture.lua", "QuickRollSettingsDB_Restore.lua", "QuickRollMerge.lua", "QuickRollDB_Restore.lua")
foreach ($f in $staleFiles) {
    $p = Join-Path $dest $f
    if (Test-Path $p) { Remove-Item -Path $p -Force; Write-Host "Removed stale workaround file: $f" }
}

Write-Host "Deployed to $dest"
