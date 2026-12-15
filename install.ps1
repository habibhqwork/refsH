# refsH Claude Code Status Enhancer: non-destructive installer for Windows (PowerShell 5.1 or 7).
#   - Our files live in their own folder: %USERPROFILE%\.claude\status-enhancer\
#   - settings.json : only the "statusLine" key is added, and only if none exists (timestamped backup first)
#   - CLAUDE.md : touched ONLY with -WithRefs (one guarded import line)
# Usage:  powershell -ExecutionPolicy Bypass -File .\install.ps1 [-DryRun] [-WithRefs] [-Uninstall]
param([switch]$DryRun, [switch]$WithRefs, [switch]$Uninstall)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$C = Join-Path $HOME '.claude'; $Ours = Join-Path $C 'status-enhancer'
$Set = Join-Path $C 'settings.json'; $Clm = Join-Path $C 'CLAUDE.md'
$ScriptPath = ((Join-Path $Ours 'statusline.ps1') -replace '\\', '/')
$Cmd = "powershell -NoProfile -ExecutionPolicy Bypass -File `"$ScriptPath`""
$Import = '@~/.claude/status-enhancer/refs.md'
$Mark = '# status-enhancer (managed line, remove with install.ps1 -Uninstall)'
$Utf8 = [Text.UTF8Encoding]::new($false)
function Say($m) { Write-Host "* $m" }
function Die($m) { Write-Host "x $m" -ForegroundColor Red; Write-Host '  Nothing was changed.'; exit 1 }
function Do($desc, [scriptblock]$act) { if ($DryRun) { Write-Host "  [dry-run] $desc" } else { & $act } }
function Stamp { Get-Date -Format 'yyyyMMdd-HHmmss' }

# ---------- preflight: nothing is touched until every check passes ----------
foreach ($f in 'statusline.ps1', 'refs-snippet.md', 'config.example.ps1') {
  if (-not (Test-Path (Join-Path $here "files\$f"))) { Die "Missing files\$f" } }
$settings = $null
if (Test-Path $Set) {
  if ((Get-Item $Set).PSIsContainer) { Die "$Set is not a regular file." }
  $raw = Get-Content $Set -Raw
  if ($raw -and $raw.Trim()) {
    try { $settings = $raw | ConvertFrom-Json } catch { Die "$Set is not valid JSON. Fix it first; I will not touch it." }
    if ($settings -isnot [pscustomobject]) { Die "$Set is not a JSON object." }
  }
}
if (-not $settings) { $settings = [pscustomobject]@{} }
$hasOurs = ($settings.PSObject.Properties.Name -contains 'statusLine') -and ($settings.statusLine.command -eq $Cmd)

# ---------- uninstall ----------
if ($Uninstall) {
  if ($hasOurs) {
    $b = "$Set.bak-$(Stamp)"
    Do "backup $Set" { Copy-Item $Set $b }
    Do "remove statusLine from $Set" {
      $settings.PSObject.Properties.Remove('statusLine')
      [IO.File]::WriteAllText($Set, ($settings | ConvertTo-Json -Depth 20), $Utf8) }
    Say "Removed statusLine from settings.json (backup: $b)"
  } else { Say 'settings.json statusLine is not ours: left alone' }
  if ((Test-Path $Clm) -and (Select-String -Path $Clm -SimpleMatch -Pattern $Import -Quiet)) {
    $b = "$Clm.bak-$(Stamp)"
    Do "backup $Clm" { Copy-Item $Clm $b }
    Do "remove import line from $Clm" {
      $keep = Get-Content $Clm | Where-Object { $_ -ne $Import -and $_ -ne $Mark }
      [IO.File]::WriteAllText($Clm, (($keep -join "`n") + "`n"), $Utf8) }
    Say "Removed import line from CLAUDE.md (backup: $b)"
  }
  if (Test-Path $Ours) {
    $cfg = Join-Path $Ours 'config.ps1'
    if ((Test-Path $cfg) -and ((Get-FileHash $cfg).Hash -ne (Get-FileHash (Join-Path $here 'files\config.example.ps1')).Hash)) {
      $cb = Join-Path $C "status-enhancer-config.bak-$(Stamp).ps1"
      Do "keep your edited config at $cb" { Copy-Item $cfg $cb }; Say "Kept your edited config at $cb"
    }
    Do "remove $Ours" { Remove-Item $Ours -Recurse -Force }; Say "Removed $Ours"
  }
  Write-Host 'Done (uninstall).'; exit 0
}

# ---------- install ----------
Do "create $Ours" { New-Item -ItemType Directory -Force $Ours | Out-Null }
Do 'copy statusline.ps1' { Copy-Item (Join-Path $here 'files\statusline.ps1') (Join-Path $Ours 'statusline.ps1') -Force }
$cfg = Join-Path $Ours 'config.ps1'
if (-not (Test-Path $cfg)) { Do 'create config.ps1 (never overwritten)' { Copy-Item (Join-Path $here 'files\config.example.ps1') $cfg } }
Say "Installed script to $Ours"

if ($settings.PSObject.Properties.Name -contains 'statusLine') {
  if ($hasOurs) { Say 'settings.json already points at this status line' }
  else { Say 'settings.json already has a different statusLine: left alone' }
} else {
  if (Test-Path $Set) { $b = "$Set.bak-$(Stamp)"; Do "backup $Set" { Copy-Item $Set $b }; Say "Backup: $b" }
  Do "add statusLine to $Set" {
    New-Item -ItemType Directory -Force $C | Out-Null
    $settings | Add-Member -NotePropertyName statusLine -NotePropertyValue ([pscustomobject]@{ type = 'command'; command = $Cmd })
    [IO.File]::WriteAllText($Set, ($settings | ConvertTo-Json -Depth 20), $Utf8) }
  Say 'Added statusLine to settings.json'
}

if ($WithRefs) {
  Do 'copy refs.md' { Copy-Item (Join-Path $here 'files\refs-snippet.md') (Join-Path $Ours 'refs.md') -Force }
  if (-not ((Test-Path $Clm) -and (Select-String -Path $Clm -SimpleMatch -Pattern $Import -Quiet))) {
    if (Test-Path $Clm) { $b = "$Clm.bak-$(Stamp)"; Do "backup $Clm" { Copy-Item $Clm $b } }
    Do "append import line to $Clm" { Add-Content -Path $Clm -Value "`n$Mark`n$Import" -Encoding utf8 }
    Say 'Enabled the refs shortcut'
  }
}
Write-Host 'Done. Set your terminal font to MesloLGS NF for the arrows, then restart Claude Code.'
