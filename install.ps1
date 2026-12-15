<#
.SYNOPSIS
  refsH (Windows) Claude Code Status Enhancer: non-destructive installer.
.DESCRIPTION
  - Our files live in their own folder: ~\.claude\status-enhancer\
  - ~\.claude\settings.json : only the "statusLine" key is added, and only if none exists.
    The rest of the file is left byte-for-byte as it was. A timestamped backup is made first.
  - ~\.claude\CLAUDE.md : touched ONLY with -WithRefs (one guarded import line)
  Nothing is touched until every preflight check passes.
.PARAMETER DryRun     Show what would happen, change nothing.
.PARAMETER WithRefs   Also enable the optional "refs" message (re-runs the status line).
.PARAMETER Uninstall  Remove only what this installer added.
.PARAMETER ClaudeHome Use another folder instead of ~\.claude (for testing).
#>
[CmdletBinding()]
param([switch]$DryRun, [switch]$WithRefs, [switch]$Uninstall, [string]$ClaudeHome)

$ErrorActionPreference = 'Stop'
$utf8 = New-Object Text.UTF8Encoding($false)
if (-not $ClaudeHome) { $ClaudeHome = Join-Path $env:USERPROFILE '.claude' }
$here = $PSScriptRoot
$Ours = Join-Path $ClaudeHome 'status-enhancer'
$Set = Join-Path $ClaudeHome 'settings.json'
$Clm = Join-Path $ClaudeHome 'CLAUDE.md'
$Import = '@~/.claude/status-enhancer/refs.md'
$Mark = '# status-enhancer (managed line, remove with install.ps1 -Uninstall)'
$ScriptTag = 'status-enhancer/statusline.ps1'
$psPath = (Join-Path $Ours 'statusline.ps1').Replace('\', '/')
$CmdText = 'powershell -NoProfile -ExecutionPolicy Bypass -File "' + $psPath + '"'
$CmdJson = $CmdText.Replace('\', '\\').Replace('"', '\"')
$Block = '"statusLine": {"type": "command", "command": "' + $CmdJson + '"}'
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'

function Say($m) { Write-Host "* $m" }
function Die($m) { Write-Host "x $m" -ForegroundColor Red; Write-Host '  Nothing was changed.' -ForegroundColor Red; exit 1 }
function Dry($m) { Write-Host "  [dry-run] $m" }
function Test-Json($text) { try { $o = $text | ConvertFrom-Json; return ($null -ne $o -and $o -isnot [array] -and $o -isnot [string]) } catch { return $false } }

# ---------- preflight: nothing is touched until every check passes ----------
if ($env:OS -ne 'Windows_NT') { Die 'This installer is for Windows. On macOS use install.sh.' }
if ($PSVersionTable.PSVersion.Major -lt 5) { Die 'Windows PowerShell 5.1 or newer is required.' }
foreach ($f in 'statusline.ps1', 'refs-snippet.md', 'config.example.ps1') { if (-not (Test-Path (Join-Path $here "files\$f"))) { Die "Missing $here\files\$f" } }
$setText = $null
if (Test-Path -LiteralPath $Set) {
  if (-not (Test-Path -LiteralPath $Set -PathType Leaf)) { Die "$Set is not a regular file." }
  $setText = [IO.File]::ReadAllText($Set)
  if ($setText.Trim() -and -not (Test-Json $setText)) { Die "$Set is not valid JSON (or not an object). Fix it first; I will not touch it." }
}
if ((Test-Path -LiteralPath $Clm) -and -not (Test-Path -LiteralPath $Clm -PathType Leaf)) { Die "$Clm is not a regular file." }

function Get-StatusLineCommand($text) {
  if (-not $text -or -not $text.Trim()) { return $null }
  $o = $text | ConvertFrom-Json
  $p = $o.PSObject.Properties['statusLine']
  if (-not $p) { return $null }
  if ($null -eq $p.Value) { return '' }
  return [string]$p.Value.command
}

# ---------- uninstall ----------
if ($Uninstall) {
  $cur = Get-StatusLineCommand $setText
  if ($null -ne $cur -and $cur -like "*$ScriptTag*") {
    $b = "$Set.bak-$stamp"
    $new = $null
    foreach ($rx in '(?s)[ \t]*\r?\n?[ \t]*"statusLine"\s*:\s*\{[^{}]*\}[ \t]*,?', '(?s),\s*"statusLine"\s*:\s*\{[^{}]*\}') {
      $try = [regex]::Replace($setText, $rx, '', 1)
      if ((Test-Json $try) -and $null -eq (Get-StatusLineCommand $try)) { $new = $try; break }
    }
    if ($null -eq $new) { Die 'Could not remove the statusLine key cleanly. Remove it by hand from settings.json.' }
    if ($DryRun) { Dry "back up settings.json to $b and remove our statusLine key" }
    else { Copy-Item -LiteralPath $Set -Destination $b; [IO.File]::WriteAllText($Set, $new, $utf8); Say "Removed statusLine from settings.json (backup: $b)" }
  } else { Say 'settings.json statusLine is not ours: left alone' }
  if ((Test-Path -LiteralPath $Clm) -and ((Get-Content -LiteralPath $Clm) -contains $Import)) {
    $b = "$Clm.bak-$stamp"
    if ($DryRun) { Dry "back up CLAUDE.md to $b and remove the import line" }
    else {
      Copy-Item -LiteralPath $Clm -Destination $b
      $txt = [IO.File]::ReadAllText($Clm)
      $rx = '(?:\r?\n)?' + [regex]::Escape($Mark) + '\r?\n' + [regex]::Escape($Import) + '(?:\r?\n)?'
      if ($txt -match $rx) { $txt = [regex]::Replace($txt, $rx, '', 1) }   # exactly what we appended
      else { $txt = ((@(Get-Content -LiteralPath $Clm | Where-Object { $_ -ne $Import -and $_ -ne $Mark })) -join "`r`n") + "`r`n" }
      [IO.File]::WriteAllText($Clm, $txt, $utf8)
      Say "Removed import line from CLAUDE.md (backup: $b)"
    }
  }
  if (Test-Path -LiteralPath $Ours) {
    $cfg = Join-Path $Ours 'config.ps1'; $ex = Join-Path $here 'files\config.example.ps1'
    if ((Test-Path $cfg) -and ([IO.File]::ReadAllText($cfg) -ne [IO.File]::ReadAllText($ex))) {
      $cb = Join-Path $ClaudeHome "status-enhancer-config.bak-$stamp.ps1"
      if ($DryRun) { Dry "keep your edited config at $cb" } else { Copy-Item -LiteralPath $cfg -Destination $cb; Say "Kept your edited config at $cb" }
    }
    if ($DryRun) { Dry "remove $Ours" } else { Remove-Item -LiteralPath $Ours -Recurse -Force; Say "Removed $Ours" }
  }
  Write-Host 'Done (uninstall).'; exit 0
}

# ---------- 1. our own folder (safe to overwrite: we own it) ----------
if ($DryRun) { Dry "create $Ours and copy statusline.ps1, refs.md, config.ps1 (only if missing)" }
else {
  New-Item -ItemType Directory -Force $Ours | Out-Null
  Copy-Item (Join-Path $here 'files\statusline.ps1') (Join-Path $Ours 'statusline.ps1') -Force
  Copy-Item (Join-Path $here 'files\refs-snippet.md') (Join-Path $Ours 'refs.md') -Force
  $cfg = Join-Path $Ours 'config.ps1'
  if (-not (Test-Path $cfg)) { Copy-Item (Join-Path $here 'files\config.example.ps1') $cfg }   # your config is never overwritten
}
if (-not $DryRun) { Say "Files placed in $Ours" }

# ---------- 2. optional "refs": append one import line to CLAUDE.md ----------
if ($WithRefs) {
  if ((Test-Path -LiteralPath $Clm) -and ((Get-Content -LiteralPath $Clm) -contains $Import)) { Say 'CLAUDE.md already imports refs: nothing to do' }
  else {
    if ($DryRun) { Dry "append import line to $Clm (backup first if it exists)" }
    else {
      New-Item -ItemType Directory -Force $ClaudeHome | Out-Null
      if (Test-Path -LiteralPath $Clm) { $b = "$Clm.bak-$stamp"; Copy-Item -LiteralPath $Clm -Destination $b; Say "Backed up CLAUDE.md to $b" }
      $old = ''; if (Test-Path -LiteralPath $Clm) { $old = [IO.File]::ReadAllText($Clm) }
      if ($old -and -not $old.EndsWith("`n")) { $old += "`r`n" }
      [IO.File]::WriteAllText($Clm, ($old + "`r`n$Mark`r`n$Import`r`n"), $utf8)
    }
    if (-not $DryRun) { Say 'Added refs import line to CLAUDE.md (existing content untouched)' }
  }
} else { Say 'refs shortcut not enabled (add -WithRefs to enable)' }

# ---------- 3. settings.json: add statusLine only if absent ----------
$cur = Get-StatusLineCommand $setText
if ($null -eq $setText -or -not $setText.Trim()) {
  if ($DryRun) { Dry "create $Set with statusLine" }
  else { New-Item -ItemType Directory -Force $ClaudeHome | Out-Null; [IO.File]::WriteAllText($Set, "{`r`n  $Block`r`n}`r`n", $utf8) }
  if (-not $DryRun) { Say 'Created settings.json with statusLine' }
}
elseif ($null -ne $cur -and $cur -like "*$ScriptTag*") { Say 'settings.json statusLine already ours: nothing to do' }
elseif ($null -ne $cur) {
  Say 'settings.json already has a different statusLine: LEFT ALONE.'
  Write-Host "  To use ours, set: `"statusLine`": {`"type`":`"command`",`"command`":`"$CmdJson`"}"
}
else {
  $o = $setText | ConvertFrom-Json
  $empty = (@($o.PSObject.Properties).Count -eq 0)
  $i = $setText.IndexOf('{')
  $nl = "`r`n"; if ($setText -notmatch "`r`n") { $nl = "`n" }
  if ($empty) { $new = $setText.Substring(0, $i + 1) + $nl + '  ' + $Block + $nl + '}' + $nl }
  else { $new = $setText.Insert($i + 1, $nl + '  ' + $Block + ',') }
  if (-not (Test-Json $new) -or ((Get-StatusLineCommand $new) -notlike "*$ScriptTag*")) { Die 'Merge check failed; settings.json untouched.' }
  $b = "$Set.bak-$stamp"
  if ($DryRun) { Dry "back up settings.json to $b and add our statusLine key" }
  else { Copy-Item -LiteralPath $Set -Destination $b; [IO.File]::WriteAllText($Set, $new, $utf8); Say "Added statusLine to settings.json (backup: $b)" }
}

# ---------- 4. font hint (never fatal) ----------
Write-Host 'Done. For arrows and icons install a Nerd Font such as MesloLGS NF and select it in Windows Terminal'
Write-Host '(Settings > Profiles > Defaults > Appearance > Font face). Without it the line uses plain characters.'
Write-Host 'Then restart Claude Code.'
