# T-596: builds assets/shader_seed, the game's shaders compiled, on a Windows PC with a real graphics card.
#   powershell -ExecutionPolicy Bypass -File tools\shader_seed\build_seed.ps1            (build, then verify)
#   powershell -ExecutionPolicy Bypass -File tools\shader_seed\build_seed.ps1 -VerifyOnly
# Run it from an imported checkout whenever materials, shaders or the engine version change.
#
# What it does. With a new, empty Godot user folder it plays the runs of tools/shader_seed/runs.json (the menu,
# every map through the loading card, a fight on every map on High and on Low) in a window off the screen, silent.
# Every shader those need is compiled into that folder. It then copies the device renderer's compiled files into
# assets/shader_seed/<api>/ (not the OpenGL renderer's: those are made for one graphics card) and writes
# manifest.json. The game (gravelight/autoload/shader_seed.gd) and the launcher put them into a player's folder
# before the first start, so nothing is left to compile there.
#
# The engine's compiler can crash on such first loads; that is why the seed exists (docs/PERFORMANCE.md, "First
# loads"). A run that crashes is started again and goes on from what the last one compiled. A run counts once it
# ends with exit code 0 and no "Shader cache miss" in its log. A run that does not end is stopped after -TimeoutS.
# The verify pass then plays the same runs once each with another empty user folder into which the seed was copied
# first, as the launcher does: every run must end with exit code 0, and it says how many shaders each still had to
# compile. A few can remain (a perk machine dealt to another spot, another kit on the dead): -Keep builds on from
# the last build's folder and adds them.
param(
  [string]$Engine = 'tools/dl_godot/Godot_v4.7.2-stable_win64_console.exe',
  [string]$Runs = 'tools/shader_seed/runs.json',
  [string]$Work = '',
  [int]$MaxTries = 8,
  [int]$TimeoutS = 1200,
  [string]$Only = '',
  [switch]$Keep,
  [switch]$NoVerify,
  [switch]$VerifyOnly
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if (-not $Work) { $Work = Join-Path $root '.smoke_logs\shader_seed' }
$exe = if ([IO.Path]::IsPathRooted($Engine)) { $Engine } else { Join-Path $root $Engine }
if (-not (Test-Path $exe)) { throw "No engine at $exe" }
$project = Get-Content (Join-Path $root 'project.godot') -Raw -Encoding UTF8
if ($project -notmatch '(?m)^config/custom_user_dir_name="([^"]+)"') { throw 'project.godot names no custom user folder' }
$userName = $Matches[1] -replace '/', '\'
$spec = Get-Content (Join-Path $root $Runs) -Raw -Encoding UTF8 | ConvertFrom-Json
$runList = @($spec.runs | Where-Object { -not $Only -or $_.name -match $Only })
if ($runList.Count -eq 0) { throw 'No run matches' }
$seedDir = Join-Path $root 'assets\shader_seed'

function Invoke-Run([object]$run, [string]$appdata, [string]$log, [bool]$seeding) {
  $a = @('--verbose', '--audio-driver', 'Dummy', '--position', '-4000,-4000', '--resolution', '1280x720', '--disable-vsync')
  if ($run.engine) { $a += ([string]$run.engine).Split(' ') }
  $a += @('--path', $root, [string]$run.scene)
  if ($run.args) { $a += '--'; $a += ([string]$run.args).Split(' ') }
  $env:APPDATA = $appdata
  if ($seeding) { Remove-Item Env:\CZ_NO_SHADER_SEED -ErrorAction SilentlyContinue } else { $env:CZ_NO_SHADER_SEED = '1' }
  $quoted = ($a | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
  $p = Start-Process -FilePath $exe -ArgumentList $quoted -PassThru -WindowStyle Hidden -RedirectStandardOutput $log -RedirectStandardError ($log + '.err')
  $null = $p.Handle
  $ended = $p.WaitForExit($TimeoutS * 1000)
  if (-not $ended) { & taskkill /PID $p.Id /T /F | Out-Null; $p.WaitForExit(15000) | Out-Null }
  $code = if ($ended) { $p.ExitCode } else { -1 }
  $misses = @(Select-String -Path $log -Pattern 'Shader cache miss' -SimpleMatch -ErrorAction SilentlyContinue).Count
  return [pscustomobject]@{ code = $code; misses = $misses; ended = $ended }
}

# True when the file is laid out as the engine writes a compiled shader: "GDSC", the format's number, a count,
# then that many blocks (a length and its bytes), ending exactly at the file's end. A crash can cut a file short.
function Test-CacheFile([string]$path) {
  $b = [IO.File]::ReadAllBytes($path)
  if ($b.Length -lt 12) { return $false }
  if ([Text.Encoding]::ASCII.GetString($b, 0, 4) -ne 'GDSC') { return $false }
  $blocks = [BitConverter]::ToUInt32($b, 8)
  [int64]$at = 12
  for ($i = 0; $i -lt $blocks; $i++) {
    if ($at + 4 -gt $b.Length) { return $false }
    $at = $at + 4 + [int64][BitConverter]::ToUInt32($b, [int]$at)
  }
  return ($at -eq $b.Length)
}

function Get-CacheDir([string]$appdata) { return Join-Path (Join-Path $appdata $userName) 'shader_cache' }

$report = @()
if (-not $VerifyOnly) {
  $appdata = Join-Path $Work 'build'
  if (-not $Keep -and (Test-Path $appdata)) { Remove-Item $appdata -Recurse -Force }
  New-Item -ItemType Directory -Force $appdata | Out-Null
  foreach ($run in $runList) {
    $tries = 0; $crashes = 0; $done = $false; $missed = 0
    while (-not $done -and $tries -lt $MaxTries) {
      $tries++
      $log = Join-Path $Work ("build_{0}_{1}.log" -f ($run.name -replace '[^\w]+', '_'), $tries)
      $r = Invoke-Run $run $appdata $log $false
      $missed += $r.misses
      if ($r.code -ne 0) { $crashes++ }
      $done = ($r.code -eq 0 -and $r.misses -eq 0)
      Write-Output ("build  {0,-28} try {1}: exit {2}, {3} compiled" -f $run.name, $tries, $r.code, $r.misses)
    }
    $report += [pscustomobject]@{ name = $run.name; tries = $tries; crashes = $crashes; compiled = $missed; ok = $done }
    if (-not $done) { throw "The run '$($run.name)' did not end clean in $MaxTries tries" }
  }
  # the harvest: the device renderer's files only
  $cache = Get-CacheDir $appdata
  $files = @(Get-ChildItem $cache -Recurse -File -Filter '*.cache' | Where-Object { $_.Directory.Parent.Name -notmatch 'GLES3$' })
  if ($files.Count -eq 0) { throw "Nothing was compiled into $cache" }
  $api = ($files[0].Name -split '\.')[-2]
  $out = Join-Path $seedDir $api
  if (Test-Path $out) { Remove-Item $out -Recurse -Force }
  $rels = @(); $bytes = 0; $cut = 0
  foreach ($f in $files) {
    if ($f.Name -notmatch ('\.' + [regex]::Escape($api) + '\.cache$')) { continue }
    if (-not (Test-CacheFile $f.FullName)) { $cut++; Remove-Item -LiteralPath $f.FullName -Force; continue }
    $rel = $f.FullName.Substring($cache.Length).TrimStart('\')
    $to = Join-Path $out $rel
    New-Item -ItemType Directory -Force (Split-Path -Parent $to) | Out-Null
    Copy-Item -LiteralPath $f.FullName -Destination $to
    $rels += ($rel -replace '\\', '/'); $bytes += $f.Length
  }
  $rels = @($rels | Sort-Object)
  $sha = [Security.Cryptography.SHA256]::Create()
  $id = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(($rels -join "`n"))) | Select-Object -First 8 | ForEach-Object { $_.ToString('x2') })
  $first = Get-ChildItem $Work -Filter 'build_*_1.log' | Select-Object -First 1
  $engineLine = (Select-String -Path $first.FullName -Pattern '^Godot Engine v(\S+)' | Select-Object -First 1)
  $engineVersion = if ($engineLine) { $engineLine.Matches[0].Groups[1].Value } else { '' }
  $manifest = [ordered]@{
    _doc = 'T-596: the game''s shaders, compiled (tools/shader_seed/build_seed.ps1 wrote this folder; do not edit it by hand). The game and the launcher copy what a player''s shader cache lacks before the first start. Build it again when materials, shaders or the engine version change.'
    api = $api; id = $id; engine = $engineVersion; built = (Get-Date).ToUniversalTime().ToString('yyyy-MM-dd'); files = $rels.Count; bytes = $bytes
    runs = @($runList | ForEach-Object { $_.name })
  }
  [IO.File]::WriteAllText((Join-Path $seedDir 'manifest.json'), (($manifest | ConvertTo-Json -Depth 4) -replace "`r`n", "`n") + "`n", [Text.UTF8Encoding]::new($false))
  if (-not (Test-Path (Join-Path $seedDir '.gdignore'))) { [IO.File]::WriteAllText((Join-Path $seedDir '.gdignore'), '') }
  Write-Output ("seed   {0} files, {1:N1} MB, api {2}, id {3}, engine {4}" -f $rels.Count, ($bytes / 1MB), $api, $id, $engineVersion)
  if ($cut -gt 0) { Write-Output ("seed   {0} file(s) cut short by a crash were left out and deleted: run again with -Keep to compile them" -f $cut) }
}

if (-not $NoVerify) {
  $m = Get-Content (Join-Path $seedDir 'manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json
  $appdata = Join-Path $Work 'verify'
  if (Test-Path $appdata) { Remove-Item $appdata -Recurse -Force }
  $cache = Get-CacheDir $appdata
  New-Item -ItemType Directory -Force $cache | Out-Null
  Copy-Item -Path (Join-Path (Join-Path $seedDir $m.api) '*') -Destination $cache -Recurse
  $bad = 0; $left = 0
  foreach ($run in $runList) {
    $log = Join-Path $Work ("verify_{0}.log" -f ($run.name -replace '[^\w]+', '_'))
    $r = Invoke-Run $run $appdata $log $true
    if ($r.code -ne 0) { $bad++ }
    $left += $r.misses
    Write-Output ("verify {0,-28} exit {1}, {2} left to compile" -f $run.name, $r.code, $r.misses)
  }
  if ($bad -gt 0) { throw "$bad run(s) did not end clean with the seed in place" }
  Write-Output ("verify PASS: every run ended clean; {0} shaders in all were still compiled (seed: {1} files)" -f $left, $m.files)
}
$report | Format-Table -AutoSize | Out-String | Write-Output
