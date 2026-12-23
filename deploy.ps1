# Copies the addon's source files into the live WoW AddOns folder for testing.
# Matches the .toc's file list - update both if a new source file is added.
$dest = "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\QuickRoll"
New-Item -ItemType Directory -Force -Path $dest | Out-Null

$files = @(
    "QuickRoll.toc",
    "QuickRoll.lua",
    "Bindings.xml"
)

foreach ($f in $files) {
    Copy-Item -Path (Join-Path $PSScriptRoot $f) -Destination $dest -Force
}

Write-Host "Deployed to $dest"
