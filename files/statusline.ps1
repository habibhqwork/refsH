# refsH Claude Code Status Enhancer: Windows port of statusline.sh (powerline status line).
# Installed by install.ps1 to %USERPROFILE%\.claude\status-enhancer\statusline.ps1
# Works in Windows PowerShell 5.1 and PowerShell 7 (pwsh). No jq needed.
# Options (environment variables or %USERPROFILE%\.claude\status-enhancer\config.ps1), same names as the macOS version:
#   SL_PRESET=minimal  SL_SHOW_COST=1  SL_PROJECT_SEGMENTS=1  SL_GLYPHS=0  SL_SHOW_AGE|VERSION|NET|DISK|LIMITS|CACHE=0
$ErrorActionPreference = 'SilentlyContinue'
[Console]::InputEncoding  = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$E = [char]27
$cfg = if ($env:SL_CONFIG) { $env:SL_CONFIG } else { Join-Path $HOME '.claude\status-enhancer\config.ps1' }
if (Test-Path $cfg) { . $cfg }
function Opt($name, $default) { $v = [Environment]::GetEnvironmentVariable($name); if ($v -eq $null -or $v -eq '') { $default } else { $v -eq '1' } }
$dflt = ($env:SL_PRESET -ne 'minimal')
$ShowAge = Opt 'SL_SHOW_AGE' $dflt; $ShowVersion = Opt 'SL_SHOW_VERSION' $dflt; $ShowNet = Opt 'SL_SHOW_NET' $dflt
$ShowDisk = Opt 'SL_SHOW_DISK' $dflt; $ShowLimits = Opt 'SL_SHOW_LIMITS' $dflt; $ShowCache = Opt 'SL_SHOW_CACHE' $dflt
$ShowCost = Opt 'SL_SHOW_COST' $false; $ProjSeg = Opt 'SL_PROJECT_SEGMENTS' $false

# Nerd/Powerline glyphs only if such a font is installed (override: $env:SL_GLYPHS = 1 or 0)
$glyphs = $env:SL_GLYPHS
if (-not $glyphs) {
  $fontDirs = "$env:WINDIR\Fonts", "$env:LOCALAPPDATA\Microsoft\Windows\Fonts"
  $hit = Get-ChildItem $fontDirs -File | Where-Object { $_.Name -match 'nerd|powerline|meslolgs|NF[-. ]' } | Select-Object -First 1
  $glyphs = if ($hit) { '1' } else { '0' }
}
if ($glyphs -eq '1') { $SEP = [string][char]0xE0B0; $OSI = [string][char]0xF17A; $BRI = [string][char]0xE0A0 }
else { $SEP = ''; $OSI = 'win'; $BRI = [string][char]0x2387 }

$in = [Console]::In.ReadToEnd() | ConvertFrom-Json
function J($path) { $v = $in; foreach ($p in $path.Split('.')) { if ($null -eq $v) { return $null }; $v = $v.$p }; $v }
$dir = J 'workspace.current_dir'; if (-not $dir) { $dir = J 'cwd' }
$model = J 'model.display_name'; $ctx = J 'context_window.used_percentage'
$r5 = J 'rate_limits.five_hour.used_percentage'; $r5at = J 'rate_limits.five_hour.resets_at'
$r7 = J 'rate_limits.seven_day.used_percentage'; $effort = J 'effort.level'
$think = J 'thinking.enabled'; $fast = J 'fast_mode'; $cost = J 'cost.total_cost_usd'; $warm = J 'prompt_cache.warm'
$d = if ($dir -and $dir.StartsWith($HOME)) { '~' + $dir.Substring($HOME.Length) } else { $dir }

$COLS = 0
try { $COLS = [Console]::WindowWidth } catch {}
if (-not $COLS -or $COLS -lt 20) { $COLS = if ($env:COLUMNS) { [int]$env:COLUMNS } else { 100 } }

function Render([string[]]$segs) {
  $out = ''; $prev = ''; $w = 0
  foreach ($s in $segs) {
    if (-not $s) { continue }
    $fg, $bg, $txt = $s.Split(' ', 3)
    $sw = $txt.Length + 3
    if ($prev -and ($w + $sw -gt $COLS - 4)) {
      $out += "$E[0m$E[38;5;${prev}m$SEP$E[0m"; [Console]::WriteLine($out); $out = ''; $prev = ''; $w = 0
    }
    if ($prev -eq $bg) { $bg = switch ($bg) { '70' {'114'} '178' {'221'} '160' {'203'} '238' {'241'} '240' {'243'} default { [string]([int]$bg + 1) } } }
    if ($prev) { $out += "$E[38;5;${prev}m$E[48;5;${bg}m$SEP" }
    $out += "$E[38;5;${fg}m$E[48;5;${bg}m $txt "; $prev = $bg; $w += $sw
  }
  $out += "$E[0m$E[38;5;${prev}m$SEP$E[0m"; [Console]::WriteLine($out)
}

# ---------- line 1: os, dir, git, last commit, unpushed
$l1 = @("255 240 $OSI ", "255 31 $d"); $gi = @(); $pj = @(); $tl = @(); $nt = @(); $dk = @(); $root = ''
if ($dir -and (git -C $dir rev-parse --git-dir 2>$null)) {
  $root = git -C $dir rev-parse --show-toplevel
  $br = git -C $dir symbolic-ref --short HEAD 2>$null; if (-not $br) { $br = git -C $dir rev-parse --short HEAD }
  $st = @(git -C $dir status --porcelain 2>$null)
  $staged = @($st | Where-Object { $_ -match '^[MADRC]' }).Count
  $unst = @($st | Where-Object { $_ -match '^.[MD]' }).Count
  $untr = @($st | Where-Object { $_ -match '^\?\?' }).Count
  $g = "$BRI $br"; $a = 0; $b = 0
  $ab = git -C $dir rev-list --left-right --count '@{u}...HEAD' 2>$null
  if ($ab) { $b, $a = ($ab -split '\s+') | ForEach-Object { [int]$_ }; if ($a) { $g += " ⇡$a" }; if ($b) { $g += " ⇣$b" } }
  if ($staged) { $g += " +$staged" }; if ($unst) { $g += " !$unst" }; if ($untr) { $g += " ?$untr" }
  $bg = if ($st.Count) { 178 } else { 70 }
  $gi += "16 $bg $g"
  $lc = git -C $dir log -1 --format='%cr' 2>$null
  if ($ShowAge -and $lc) {
    $lc = $lc -replace ' seconds? ago','s' -replace ' minutes? ago','m' -replace ' hours? ago','h' -replace ' days? ago','d' -replace ' weeks? ago','w' -replace ' months? ago','mo' -replace ' years? ago','y'
    $gi += "252 238 $lc"
  }
  if (-not $ab -and (git -C $dir rev-parse HEAD 2>$null)) { $gi += '255 160 no upstream' }
  elseif ($a) { $gi += "255 160 ⚠ $a unpushed" }
}

# ---------- line 2: claude (model, effort, ctx, cost, limits, cache)
$m = "$model"
if ($effort) {
  $short = @{ low = 'L'; medium = 'M'; high = 'H'; xhigh = 'xH'; max = 'MX' }[$effort.ToLower()]
  $m += ' · ' + $(if ($short) { $short } else { $effort })
}
if ($think -eq $true) { $m += ' ◆think' }; if ($fast -eq $true) { $m += ' ⚡fast' }
$l2 = @("16 208 $m")
if ($null -ne $ctx) { $l2 += "255 25 ctx $([int][math]::Floor($ctx))%" }
if ($ShowCost -and $null -ne $cost) { $l2 += '16 220 ' + ('${0:N2}' -f [double]$cost) }
if ($ShowLimits -and $null -ne $r5) {
  $t = ''; if ($r5at) { $t = ' ↻' + [DateTimeOffset]::FromUnixTimeSeconds([long]$r5at).LocalDateTime.ToString('h:mmtt') }
  $l2 += "255 91 5h $([int][math]::Floor($r5))%$t"
}
if ($ShowLimits -and $null -ne $r7) { $l2 += "255 30 7d $([int][math]::Floor($r7))%" }
if ($ShowCache -and $null -ne $warm) { if ($warm -eq $true) { $l2 += '16 70 cache warm' } else { $l2 += '255 166 cache cold' } }

# ---------- line 3 bits: network, disk, tools, project
$nics = [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object { $_.OperationalStatus -eq 'Up' -and $_.NetworkInterfaceType -ne 'Loopback' }
if (-not $ShowNet) {}
elseif ([Net.NetworkInformation.NetworkInterface]::GetIsNetworkAvailable() -and $nics) {
  $vpn = $nics | Where-Object { $_.NetworkInterfaceType -eq 'Ppp' -or $_.Description -match 'VPN|WireGuard|TAP-|Tunnel|OpenVPN|Tailscale' }
  if ($vpn) { $nt += '255 62 online + VPN' } else { $nt += '255 94 online' }
} else { $nt += '255 160 offline' }
$drv = [IO.DriveInfo]::new($env:SystemDrive)
if ($ShowDisk -and $drv.IsReady) { $dk += "255 60 disk $([math]::Round($drv.AvailableFreeSpace / 1GB))G free" }
$base = if ($root) { $root } else { $dir }
$vs = ''
if ($ProjSeg -and ((Test-Path "$base/package.json") -or (Test-Path "$dir/package.json"))) { $vs += ' node ' + ((node -v 2>$null) -replace '^v','') }
if ($ProjSeg -and ((Test-Path "$base/composer.json") -or (Test-Path "$dir/composer.json") -or (Get-ChildItem "$base/*.php" -File))) {
  $vs += ' php ' + (php -r 'echo PHP_VERSION;' 2>$null) }
if ($vs) { $tl += '16 109 ' + $vs.Trim() }
$sp = @()
if ($ProjSeg -and ((Test-Path "$base/.wp-env.json") -or (Test-Path "$base/docker-compose.yml"))) {
  if (docker ps -q 2>$null | Select-Object -First 1) { $sp = @('16 70 ● local site up') } else { $sp = @('255 166 ○ local site down') }
}
$verFiles = @(Get-ChildItem "$base/style.css", "$base/*.php", "$base/*/style.css", "$base/themes/*/style.css" -File)
$ver = ''
if ($verFiles) {
  $hit = $verFiles | Select-String -Pattern '^\s*(\*\s*)?Version:\s*(.+?)\s*$' | Select-Object -First 1
  if ($hit) { $ver = $hit.Matches[0].Groups[2].Value }
}
if (-not $ver -and (Test-Path "$base/package.json")) { $ver = (Get-Content "$base/package.json" -Raw | ConvertFrom-Json).version }
if ($ShowVersion -and $ver) { $pj += "16 141 v$ver" }
$pj += $sp

Render ($l1 + $pj + $gi + $tl + $dk + $nt); Render $l2
