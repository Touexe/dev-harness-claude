# Windows only: the harness from PowerShell and CMD, through scripts\run.cmd. No model is called.
# usage: pwsh -File tests\harness\windows.ps1      (also works in Windows PowerShell 5.1)
$harness = (Resolve-Path "$PSScriptRoot\..\..").Path
$fails = 0
function Check($name, $ok) { if ($ok) { "ok   $name" } else { "FAIL $name"; $script:fails++ } }
$top = Join-Path ([IO.Path]::GetTempPath()) ("harness ps " + [guid]::NewGuid().ToString('N').Substring(0, 6))  # a space on purpose
New-Item -ItemType Directory "$top\my app" | Out-Null
Set-Location "$top\my app"
git init -q
'{"name":"x","scripts":{"test":"node --test"}}' | Set-Content package.json
'require("node:test")("ok", () => {});' | Set-Content a.test.js
$env:HARNESS_SKIP_OPENSPEC = '1'

$out = & "$harness\scripts\run.cmd" install "..\my app" 2>&1 | Out-String
Check "install into a path with a space" ($LASTEXITCODE -eq 0 -and $out -match 'installed\.')
$out = & .\scripts\run.cmd gate 2>&1 | Out-String
Check "gate runs in Git Bash and passes" ($LASTEXITCODE -eq 0 -and $out -match '1 ran, 0 failed')
$out = cmd /c "scripts\run gate nothing-like-this" 2>&1 | Out-String
Check "from CMD, exit code comes through" ($LASTEXITCODE -eq 3)
$out = & .\scripts\run.cmd nope 2>&1 | Out-String
Check "unknown script lists the scripts" ($LASTEXITCODE -eq 2 -and $out -match 'gate')
$out = & .\scripts\run.cmd install 2>&1 | Out-String
Check "projects do not get the installer" ($LASTEXITCODE -eq 2)
Set-Location $harness
"windows: $fails failed"
exit $fails
