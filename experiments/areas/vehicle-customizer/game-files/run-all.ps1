# Runs every probe in order and saves its output to results/, dated.
# scan-paths and parts come first and live in the mod's catalog/, since its build reads what they write to catalog/data/.
# Run with: powershell -File experiments/areas/vehicle-customizer/game-files/run-all.ps1
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$catalog = Join-Path $here '..\..\..\..\mods\vehicle-customizer\catalog'
$date = Get-Date -Format 'yyyy-MM-dd'
New-Item -ItemType Directory -Force "$here\data", "$here\results", "$catalog\data" | Out-Null
$probes = 'scan-paths', 'parts', 'appearances', 'part-classes', 'sizes-and-crystalcoat', 'options-per-car', 'paints', 'bikes', 'test-car', 'test-bike', 'record-ids', 'hella-wheels', 'sectors', 'garages'
foreach ($probe in $probes) {
    $script = if ($probe -in 'scan-paths', 'parts') { "$catalog\$probe.py" } else { "$here\$probe.py" }
    python -I $script | Out-File -Encoding utf8 "$here\results\$probe-$date.txt"
    "$probe exit $LASTEXITCODE"
}
