# refsH (Windows): Claude Code Status Enhancer, PowerShell port of statusline.sh.
# Needs Windows PowerShell 5.1 or newer. No jq, bash or Git required (git segments appear only if git is installed).
# Optional user config (never overwritten by the installer): ~/.claude/status-enhancer/config.ps1
# This file is ASCII-only on purpose; every symbol is built from a char code.
$ErrorActionPreference = 'SilentlyContinue'
$inv = [Globalization.CultureInfo]::InvariantCulture
$ClaudeHome = Join-Path $env:USERPROFILE '.claude'
$cfgPath = $env:SL_CONFIG
if (-not $cfgPath) { $cfgPath = Join-Path $ClaudeHome 'status-enhancer\config.ps1' }
if (Test-Path -LiteralPath $cfgPath) { . $cfgPath }

# Setting lookup: config.ps1 variable first, then environment variable, then default.
function Cfg([string]$name, [string]$default) {
  $v = Get-Variable -Name $name -ValueOnly -ErrorAction SilentlyContinue
  if ($null -eq $v) { $v = [Environment]::GetEnvironmentVariable($name) }
  if ($null -eq $v -or "$v" -eq '') { return $default }
  return "$v"
}
function Flag([string]$name, [string]$default) { return ((Cfg $name $default) -eq '1') }

$preset = Cfg 'SL_PRESET' 'full'
$dflt = '1'; if ($preset -eq 'minimal') { $dflt = '0' }
$ShowAge     = Flag 'SL_SHOW_AGE' $dflt
$ShowVersion = Flag 'SL_SHOW_VERSION' $dflt
$ShowNet     = Flag 'SL_SHOW_NET' $dflt
$ShowDisk    = Flag 'SL_SHOW_DISK' $dflt
$ShowLimits  = Flag 'SL_SHOW_LIMITS' $dflt
$ShowCache   = Flag 'SL_SHOW_CACHE' $dflt
$ShowCost    = Flag 'SL_SHOW_COST' '0'
$ProjSegs    = Flag 'SL_PROJECT_SEGMENTS' '0'

# Powerline/Nerd glyphs only if a Nerd/Powerline font is installed (override: SL_GLYPHS=1|0); else plain text
$glyphs = Cfg 'SL_GLYPHS' 'auto'
if ($glyphs -eq 'auto') {
  $glyphs = '0'
  $keys = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts', 'HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts'
  foreach ($k in $keys) {
    $p = Get-ItemProperty -Path $k
    if ($p) { foreach ($n in $p.PSObject.Properties.Name) { if ($n -match 'nerd|powerline|meslolgs| NF') { $glyphs = '1' } } }
  }
}
if ($glyphs -eq '1') {
  $SEP = [string][char]0xE0B0; $OSI = [string][char]0xF17A; $BRI = [string][char]0xE0A0
} else {
  $SEP = ''; $OSI = 'win'; $BRI = [string][char]0x2387
}
$UP = [string][char]0x21E1; $DOWN = [string][char]0x21E3; $WARN = [string][char]0x26A0
$REFRESH = [string][char]0x21BB; $DIAMOND = [string][char]0x25C6; $BOLT = [string][char]0x26A1
$DOT = [string][char]0x25CF; $RING = [string][char]0x25CB
$ESC = [string][char]27

function Pct($v) {
  if ($null -eq $v -or "$v" -eq '') { return $null }
  return [int][math]::Floor([double]::Parse("$v", $inv))
}

function Test-Exe([string]$name) {
  foreach ($d in ($env:PATH -split ';')) {
    if ($d) { foreach ($x in '.exe', '.cmd', '.bat') { if (Test-Path -LiteralPath (Join-Path $d ($name + $x))) { return $true } } }
  }
  return $false
}

function Get-Width {
  $c = 0
  if ($env:SL_COLS) { try { $c = [int]$env:SL_COLS } catch {} }
  if ($c -ge 20) { return $c }
  try { $c = [Console]::WindowWidth } catch {}
  if ($c -lt 20) { try { $c = $Host.UI.RawUI.WindowSize.Width } catch {} }
  if ($c -lt 20 -and $env:COLUMNS) { try { $c = [int]$env:COLUMNS } catch {} }
  if ($c -lt 20) { $c = 100 }
  return $c
}

function Seg($fg, $bg, $txt) { return [pscustomobject]@{ fg = $fg; bg = $bg; txt = [string]$txt } }

# Wraps segments to the terminal width and draws the powerline arrows. Returns an array of lines.
function Render($segs, $cols) {
  $lines = @(); $out = ''; $prev = $null; $w = 0
  foreach ($s in $segs) {
    $bg = [int]$s.bg
    $sw = $s.txt.Length + 3
    if ($null -ne $prev -and ($w + $sw) -gt ($cols - 4)) {
      $out += ('{0}[0m{0}[38;5;{1}m{2}{0}[0m' -f $ESC, $prev, $SEP)
      $lines += $out; $out = ''; $prev = $null; $w = 0
    }
    if ($null -ne $prev -and $prev -eq $bg) {
      switch ($bg) { 70 { $bg = 114 } 178 { $bg = 221 } 160 { $bg = 203 } 238 { $bg = 241 } 240 { $bg = 243 } default { $bg = $bg + 1 } }
    }
    if ($null -ne $prev) { $out += ('{0}[38;5;{1}m{0}[48;5;{2}m{3}' -f $ESC, $prev, $bg, $SEP) }
    $out += ('{0}[38;5;{1}m{0}[48;5;{2}m {3} ' -f $ESC, $s.fg, $bg, $s.txt)
    $prev = $bg; $w += $sw
  }
  if ($null -ne $prev) { $out += ('{0}[0m{0}[38;5;{1}m{2}{0}[0m' -f $ESC, $prev, $SEP) }
  $lines += $out
  return $lines
}

function Write-Lines($lines) {
  $text = (($lines | Where-Object { $_ -ne '' }) -join "`n") + "`n"
  $bytes = (New-Object Text.UTF8Encoding($false)).GetBytes($text)
  $so = [Console]::OpenStandardOutput()
  $so.Write($bytes, 0, $bytes.Length); $so.Flush()
}

try {
  # ---------- input (Claude Code pipes JSON on stdin)
  $raw = ''
  if ([Console]::IsInputRedirected) {
    $sr = New-Object IO.StreamReader([Console]::OpenStandardInput(), (New-Object Text.UTF8Encoding($false)))
    $raw = $sr.ReadToEnd()
  }
  $j = $null
  if ($raw.Trim()) { try { $j = $raw | ConvertFrom-Json } catch {} }

  $dir = $j.workspace.current_dir; if (-not $dir) { $dir = $j.cwd }; if (-not $dir) { $dir = (Get-Location).Path }
  $model = $j.model.display_name
  $ctx = Pct $j.context_window.used_percentage
  $r5 = Pct $j.rate_limits.five_hour.used_percentage
  $r5at = $j.rate_limits.five_hour.resets_at
  $r7 = Pct $j.rate_limits.seven_day.used_percentage
  $effort = [string]$j.effort.level
  $think = ($j.thinking.enabled -eq $true); $fast = ($j.fast_mode -eq $true)
  $cost = $j.cost.total_cost_usd
  $warm = $j.prompt_cache.warm
  $cols = Get-Width

  $dshort = [string]$dir
  if ($env:USERPROFILE -and $dshort.StartsWith($env:USERPROFILE, [StringComparison]::OrdinalIgnoreCase)) { $dshort = '~' + $dshort.Substring($env:USERPROFILE.Length) }
  $dshort = $dshort.Replace('\', '/')

  # ---------- line 1: os, dir, git, last commit, unpushed
  $l1 = @((Seg 255 240 "$OSI "), (Seg 255 31 $dshort))
  $gi = @(); $pj = @(); $tl = @(); $nt = @(); $dk = @()
  $root = ''
  $haveGit = Test-Exe 'git'
  $inRepo = $false
  if ($haveGit) { $null = git -C "$dir" rev-parse --git-dir 2>$null; $inRepo = ($LASTEXITCODE -eq 0) }
  if ($inRepo) {
    $root = (git -C "$dir" rev-parse --show-toplevel 2>$null | Select-Object -First 1)
    $br = (git -C "$dir" symbolic-ref --short HEAD 2>$null | Select-Object -First 1)
    if (-not $br) { $br = (git -C "$dir" rev-parse --short HEAD 2>$null | Select-Object -First 1) }
    $st = @(git -C "$dir" status --porcelain 2>$null | Where-Object { $_ })
    $staged = @($st | Where-Object { $_ -match '^[MADRC]' }).Count
    $unst = @($st | Where-Object { $_ -match '^.[MD]' }).Count
    $untr = @($st | Where-Object { $_ -match '^\?\?' }).Count
    $g = "$BRI $br"; $a = 0; $b = 0
    $abOut = @(git -C "$dir" rev-list --left-right --count '@{u}...HEAD' 2>$null)
    $abRaw = $abOut[0]
    $hasUp = ($LASTEXITCODE -eq 0 -and $abRaw)
    if ($hasUp) {
      $parts = ("$abRaw").Trim() -split '\s+'
      $b = [int]$parts[0]; $a = [int]$parts[1]
      if ($a) { $g += " $UP$a" }; if ($b) { $g += " $DOWN$b" }
    }
    if ($staged) { $g += " +$staged" }; if ($unst) { $g += " !$unst" }; if ($untr) { $g += " ?$untr" }
    $gbg = 70; if ($st.Count -gt 0) { $gbg = 178 }
    $gi += (Seg 16 $gbg $g)
    $lc = (git -C "$dir" log -1 --format='%cr' 2>$null | Select-Object -First 1)
    if ($lc) {
      $lc = "$lc" -replace ' seconds? ago', 's' -replace ' minutes? ago', 'm' -replace ' hours? ago', 'h' -replace ' days? ago', 'd' -replace ' weeks? ago', 'w' -replace ' months? ago', 'mo' -replace ' years? ago', 'y'
      if ($ShowAge) { $gi += (Seg 252 238 $lc) }
    }
    $null = git -C "$dir" rev-parse HEAD 2>$null; $hasHead = ($LASTEXITCODE -eq 0)
    if (-not $hasUp -and $hasHead) { $gi += (Seg 255 160 'no upstream') }
    elseif ($a -gt 0) { $gi += (Seg 255 160 "$WARN $a unpushed") }
  }

  # ---------- line 2: claude (model, mode, ctx, cache, limits, session)
  $m = [string]$model
  if ($effort) {
    $e = $effort.ToLower()
    switch ($e) { 'low' { $ec = 'L' } 'medium' { $ec = 'M' } 'xhigh' { $ec = 'xH' } 'high' { $ec = 'H' } 'max' { $ec = 'MX' } default { $ec = $e } }
    $m += " $([char]0xB7) $ec"
  }
  if ($think) { $m += " $DIAMOND" + 'think' }
  if ($fast) { $m += " $BOLT" + 'fast' }
  $l2 = @(); if ($m) { $l2 += (Seg 16 208 $m) }
  if ($null -ne $ctx) { $l2 += (Seg 255 25 "ctx $ctx%") }
  if ($ShowLimits -and $null -ne $r5) {
    $t = ''
    if ($r5at) {
      try {
        $when = $null
        $num = 0.0
        if ([double]::TryParse("$r5at", [Globalization.NumberStyles]::Float, $inv, [ref]$num)) { $when = [DateTimeOffset]::FromUnixTimeSeconds([long]$num).ToLocalTime() }
        else { $when = [DateTimeOffset]::Parse("$r5at", $inv).ToLocalTime() }
        $t = " $REFRESH" + $when.ToString('h:mmtt', $inv)
      } catch {}
    }
    $l2 += (Seg 255 91 "5h $r5%$t")
  }
  if ($ShowCost -and $null -ne $cost) { $l2 += (Seg 16 220 ('$' + ([double]$cost).ToString('0.00', $inv))) }
  if ($ShowLimits -and $null -ne $r7) { $l2 += (Seg 255 30 "7d $r7%") }
  if ($ShowCache -and $null -ne $warm) {
    if ($warm -eq $true) { $l2 += (Seg 16 70 'cache warm') } else { $l2 += (Seg 255 166 'cache cold') }
  }

  # ---------- line 3: windows + project
  if ($ShowNet) {
    $ifaces = @([Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object { $_.OperationalStatus -eq 'Up' -and $_.NetworkInterfaceType -ne 'Loopback' })
    $online = @($ifaces | Where-Object { $_.GetIPProperties().GatewayAddresses.Count -gt 0 }).Count -gt 0
    if ($online) {
      $vpn = @($ifaces | Where-Object { $_.NetworkInterfaceType -eq 'Ppp' -or "$($_.Name) $($_.Description)" -match 'vpn|wireguard|wintun|tap-windows|anyconnect|fortinet|globalprotect|nordlynx|proton' }).Count -gt 0
      if ($vpn) { $nt += (Seg 255 62 'online + VPN') } else { $nt += (Seg 255 94 'online') }
    } else { $nt += (Seg 255 160 'offline') }
  }
  if ($ShowDisk) {
    try {
      $drv = New-Object IO.DriveInfo([IO.Path]::GetPathRoot([string]$dir))
      $gb = $drv.AvailableFreeSpace / 1GB
      if ($gb -ge 1000) { $free = ('{0}T' -f ($gb / 1024).ToString('0.0', $inv)) } else { $free = ('{0}G' -f [math]::Floor($gb)) }
      $dk += (Seg 255 60 "disk $free free")
    } catch {}
  }
  $base = $root; if (-not $base) { $base = [string]$dir }
  $sp = @()
  if ($ProjSegs) {
    $vs = ''
    if ((Test-Path (Join-Path $base 'package.json')) -or (Test-Path (Join-Path $dir 'package.json'))) {
      $nv = (node -v 2>$null | Select-Object -First 1); if ($nv) { $vs += " node $("$nv".TrimStart('v'))" }
    }
    if ((Test-Path (Join-Path $base 'composer.json')) -or (Test-Path (Join-Path $dir 'composer.json')) -or @(Get-ChildItem -Path (Join-Path $base '*.php') -File).Count -gt 0) {
      $pv = (php -r 'echo PHP_VERSION;' 2>$null | Select-Object -First 1); if ($pv) { $vs += " php $pv" }
    }
    if ($vs) { $tl += (Seg 16 109 $vs.Trim()) }
    if ((Test-Path (Join-Path $base '.wp-env.json')) -or (Test-Path (Join-Path $base 'docker-compose.yml'))) {
      $running = $null
      if (Test-Exe 'docker') { $running = (docker ps -q 2>$null | Select-Object -First 1) }
      if ($running) { $sp = @((Seg 16 70 "$DOT local site up")) } else { $sp = @((Seg 255 166 "$RING local site down")) }
    }
  }
  $ver = ''
  if ($ShowVersion) {
    $cands = @()
    foreach ($pat in 'style.css', '*.php', '*\style.css', 'themes\*\style.css') { $cands += @(Get-ChildItem -Path (Join-Path $base $pat) -File) }
    foreach ($f in $cands) {
      $hit = Select-String -LiteralPath $f.FullName -Pattern '^\s*(\*\s*)?Version:' -List | Select-Object -First 1
      if ($hit) { $ver = ($hit.Line -replace '.*Version:\s*', '').Trim(); break }
    }
    if (-not $ver -and (Test-Path (Join-Path $base 'package.json'))) {
      try { $ver = [string](Get-Content -Raw (Join-Path $base 'package.json') | ConvertFrom-Json).version } catch {}
    }
    if ($ver) { $pj += (Seg 16 141 "v$ver") }
  }
  $pj += $sp

  $all1 = @($l1) + @($pj) + @($gi) + @($tl) + @($dk) + @($nt)
  $lines = @(Render $all1 $cols) + @(Render $l2 $cols)
  Write-Lines $lines
} catch {
  Write-Lines @('refsH: status line error: ' + $_.Exception.Message)
}
