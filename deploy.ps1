# Copies the addon's source files into the live WoW AddOns folder for testing.
# Matches the .toc's file list - update both if a new source file is added.
$dest = "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\QuickRoll"
New-Item -ItemType Directory -Force -Path $dest | Out-Null

$files = @(
    "QuickRoll.toc",
    "QuickRollCapture.lua",
    "QuickRollMerge.lua",
    "QuickRoll.lua",
    "Bindings.xml"
)

foreach ($f in $files) {
    Copy-Item -Path (Join-Path $PSScriptRoot $f) -Destination $dest -Force
}

# Works around a confirmed WoW Forever client bug (SavedVariables are written
# correctly but never restored into memory on a cold client start -
# see https://github.com/nobewayo/ForeverSVFix and CLAUDE.md "SavedVariables
# persistence" section): symlink the account's live save file INTO the addon
# folder and list it first in the .toc, so the broken native restore step is
# bypassed entirely - WoW's normal (working) per-file execution loads the
# saved table as plain Lua before QuickRoll.lua's own EnsureDB() runs.
# Idempotent - only (re)creates the link if it's missing or stale. The saved
# FILE on disk is always "QuickRoll.lua" (named after the addon/folder, not
# the Lua global it declares) even after the 2026-12-23 QuickRollDB ->
# QuickRollSettingsDB variable rename - only the restore symlink's own
# filename changed, to match.
$restoreLinkName = "QuickRollSettingsDB_Restore.lua"
$oldRestoreLinkName = "QuickRollDB_Restore.lua" # pre-rename name - clean up if still present
$oldRestoreLink = Join-Path $dest $oldRestoreLinkName
if (Test-Path $oldRestoreLink) { Remove-Item -Path $oldRestoreLink -Force }

$wtfAccountsDir = "C:\Program Files (x86)\World of Warcraft\_forever_\WTF\Account"
$candidateSaveFiles = Get-ChildItem -Path $wtfAccountsDir -Directory -ErrorAction SilentlyContinue |
    ForEach-Object { Join-Path $_.FullName "SavedVariables\QuickRoll.lua" } |
    Where-Object { Test-Path $_ }
$accountSaveFile = $candidateSaveFiles | Select-Object -First 1

if ($candidateSaveFiles.Count -gt 1) {
    Write-Warning "Multiple WoW accounts on this machine already have a saved QuickRoll.lua ($($candidateSaveFiles -join ', ')) - picked the first one found ($accountSaveFile), which may not be the account you actually log into next. If settings look wrong after login, delete $restoreLinkName and re-run this script right after confirming which account is active."
}

if ($accountSaveFile) {
    $restoreLink = Join-Path $dest $restoreLinkName
    $existing = Get-Item -Path $restoreLink -Force -ErrorAction SilentlyContinue
    if (-not ($existing -and $existing.LinkType -eq "SymbolicLink" -and $existing.Target -eq $accountSaveFile)) {
        if ($existing) { Remove-Item -Path $restoreLink -Force }
        New-Item -ItemType SymbolicLink -Path $restoreLink -Target $accountSaveFile | Out-Null
        Write-Host "Linked $restoreLinkName -> $accountSaveFile"
    }
} else {
    Write-Warning "No existing WTF\Account\*\SavedVariables\QuickRoll.lua found yet - $restoreLinkName not created. This is expected on a brand-new install before the addon has ever saved once; re-run deploy.ps1 after the first login/logout."
}

Write-Host "Deployed to $dest"
