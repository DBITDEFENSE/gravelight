# T-634: brings assets/shader_seed up to date without building it again.
#   powershell -ExecutionPolicy Bypass -File tools\shader_seed\top_up.ps1            (add what is missing)
#   powershell -ExecutionPolicy Bypass -File tools\shader_seed\top_up.ps1 -Check     (say what is missing; exit 1 if any)
# Run it on the PC the game is made on before a push to master that touched a material, a shader or a model. A
# shader that is not in the seed is compiled on every other player's PC in the middle of a load, where the engine's
# compiler crashes more often than not (4 of 5 loads of One Front with five shaders missing, 1 January 2027).
#
# It plays the runs of runs.json that match -Runs in a hidden window, each with a player folder that holds only the
# seed, and adds the files those compiled. Before that it takes what this PC's own player folder has
# compiled since the seed was built (-Since), which holds what was met while playing.
param(
  [string]$Engine = 'tools/dl_godot/Godot_v4.7.2-stable_win64_console.exe',
  [string]$Runs = '^load ',
  [string]$Since = '',
  [int]$TimeoutS = 600,
  [int]$MaxTries = 6,
  [switch]$OwnOnly,
  [switch]$Check
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$exe = if ([IO.Path]::IsPathRooted($Engine)) { $Engine } else { Join-Path $root $Engine }
$seedDir = Join-Path $root 'assets\shader_seed'
$m = Get-Content (Join-Path $seedDir 'manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$seed = Join-Path $seedDir $m.api
$project = Get-Content (Join-Path $root 'project.godot') -Raw -Encoding UTF8
if ($project -notmatch '(?m)^config/custom_user_dir_name="([^"]+)"') { throw 'project.godot names no custom user folder' }
$userName = $Matches[1] -replace '/', '\'
$own = Join-Path (Join-Path $env:APPDATA $userName) 'shader_cache'
$work = Join-Path $root '.smoke_logs\shader_top_up'
New-Item -ItemType Directory -Force $work | Out-Null

# Laid out as the engine writes a compiled shader, ending exactly at the file's end (a crash can cut one short).
function Test-CacheFile([string]$path) {
  $b = [IO.File]::ReadAllBytes($path)
  if ($b.Length -lt 12 -or [Text.Encoding]::ASCII.GetString($b, 0, 4) -ne 'GDSC') { return $false }
  $blocks = [BitConverter]::ToUInt32($b, 8); [int64]$at = 12
  for ($i = 0; $i -lt $blocks; $i++) {
    if ($at + 4 -gt $b.Length) { return $false }
    $at = $at + 4 + [int64][BitConverter]::ToUInt32($b, [int]$at)
  }
  return ($at -eq $b.Length)
}

$script:missing = @()
function Add-From([string]$cache, [datetime]$from) {
  if (-not (Test-Path $cache)) { return 0 }
  $n = 0
  foreach ($f in Get-ChildItem $cache -Recurse -File -Filter "*.$($m.api).cache") {
    if ($f.LastWriteTime -lt $from) { continue }
    $rel = $f.FullName.Substring($cache.Length).TrimStart('\')
    $to = Join-Path $seed $rel
    if ((Test-Path -LiteralPath $to) -or ($script:missing -contains $rel) -or -not (Test-CacheFile $f.FullName)) { continue }
    $script:missing += $rel; $n++
    if (-not $Check) { New-Item -ItemType Directory -Force (Split-Path -Parent $to) | Out-Null; Copy-Item -LiteralPath $f.FullName -Destination $to }
  }
  return $n
}

$built = if ($Since) { [datetime]$Since } else { [datetime]$m.built }
Write-Output ("own    {0} added from this PC's own player folder (written since {1:yyyy-MM-dd})" -f (Add-From $own $built), $built)

$bad = 0
if (-not $OwnOnly) {
  $realAppData = $env:APPDATA
  $spec = Get-Content (Join-Path $root 'tools/shader_seed/runs.json') -Raw -Encoding UTF8 | ConvertFrom-Json
  foreach ($run in @($spec.runs | Where-Object { $_.name -match $Runs })) {
    $appdata = Join-Path $work 'player'
    if (Test-Path $appdata) { Remove-Item $appdata -Recurse -Force }
    $cache = Join-Path (Join-Path $appdata $userName) 'shader_cache'
    New-Item -ItemType Directory -Force $cache | Out-Null
    Copy-Item -Path (Join-Path $seed '*') -Destination $cache -Recurse
    $start = (Get-Date).AddSeconds(-1); $tries = 0; $done = $false
    Get-ChildItem $cache -Recurse -File | ForEach-Object { $_.LastWriteTime = $start.AddDays(-1) }
    while (-not $done -and $tries -lt $MaxTries) {
      $tries++
      $log = Join-Path $work ("{0}_{1}.log" -f ($run.name -replace '[^\w]+', '_'), $tries)
      $a = @('--verbose', '--audio-driver', 'Dummy', '--position', '-4000,-4000', '--resolution', '1280x720', '--disable-vsync')
      if ($run.engine) { $a += ([string]$run.engine).Split(' ') }
      $a += @('--path', $root, [string]$run.scene)
      if ($run.args) { $a += '--'; $a += ([string]$run.args).Split(' ') }
      $quoted = ($a | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
      $env:APPDATA = $appdata
      try { $p = Start-Process -FilePath $exe -ArgumentList $quoted -PassThru -WindowStyle Hidden -RedirectStandardOutput $log -RedirectStandardError ($log + '.err'); $null = $p.Handle } finally { $env:APPDATA = $realAppData }
      $ended = $p.WaitForExit($TimeoutS * 1000)
      if (-not $ended) { & taskkill /PID $p.Id /T /F | Out-Null }
      $code = if ($ended) { $p.ExitCode } else { 'stopped' }
      $compiled = @(Select-String -Path $log -Pattern 'Shader cache miss' -SimpleMatch -ErrorAction SilentlyContinue).Count
      $added = Add-From $cache $start
      $done = ($code -eq 0 -and $compiled -eq 0) -or ($Check -and $code -eq 0)
      Write-Output ("run    {0,-30} try {1}: exit {2}, {3} compiled, {4} new for the seed" -f $run.name, $tries, $code, $compiled, $added)
    }
    if (-not $done) { $bad++ }
  }
}

if ($Check) {
  Write-Output ("check  {0} shader(s) missing from the seed" -f $script:missing.Count)
  if ($script:missing.Count -gt 0 -or $bad -gt 0) { exit 1 }
  exit 0
}
$files = @(Get-ChildItem $seed -Recurse -File -Filter '*.cache')
$rels = @($files | ForEach-Object { $_.FullName.Substring($seed.Length).TrimStart('\') -replace '\\', '/' } | Sort-Object)
$sha = [Security.Cryptography.SHA256]::Create()
$m.id = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(($rels -join "`n"))) | Select-Object -First 8 | ForEach-Object { $_.ToString('x2') })
$m.built = (Get-Date).ToUniversalTime().ToString('yyyy-MM-dd'); $m.files = $rels.Count; $m.bytes = ($files | Measure-Object Length -Sum).Sum
[IO.File]::WriteAllText((Join-Path $seedDir 'manifest.json'), (($m | ConvertTo-Json -Depth 4) -replace "`r`n", "`n") + "`n", [Text.UTF8Encoding]::new($false))
Write-Output ("seed   {0} files, {1:N1} MB, id {2}; {3} added" -f $m.files, ($m.bytes / 1MB), $m.id, $script:missing.Count)
if ($bad -gt 0) { Write-Output "$bad run(s) never ended clean"; exit 1 }
