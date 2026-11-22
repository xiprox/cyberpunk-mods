# Installs the mod (game\) into the game, only with the game closed, then checks the copies match.
# The crew gets the mod's folder through the log collector's Mods tab, listed at the end.
$ErrorActionPreference = 'Stop'
$g = 'C:\Program Files (x86)\Steam\steamapps\common\Cyberpunk 2077'
$p = Join-Path (Split-Path -Parent $PSScriptRoot) 'game'
if (Get-Process Cyberpunk2077 -ErrorAction SilentlyContinue) {
    throw "The game is running: close it first."
}
$rel = 'r6\scripts\PassengerTakeControl'
$from = Join-Path $p $rel
$to = Join-Path $g $rel
New-Item -ItemType Directory -Force $to | Out-Null
Copy-Item "$from\*" $to -Recurse -Force
$bad = Get-ChildItem $from -Recurse -File | Where-Object {
    $twin = Join-Path $to $_.FullName.Substring($from.Length + 1)
    -not (Test-Path $twin) -or (Get-FileHash $_.FullName).Hash -ne (Get-FileHash $twin).Hash
}
if ($bad) { throw "not copied right: $($bad.FullName -join ', ')" }
"installed $rel"
""
"For the crew, share this folder in the log collector's Mods tab:"
"  $rel"
