<#
.SYNOPSIS
  Functional tests for scripts/install-maintainer.ps1 and scripts/doctor/doctor.ps1.
  Everything runs inside a lab folder under %TEMP%; the real Claude config dir is never touched.
  Returns an array of result objects (Id, Category, Name, Status, Detail).
#>
param(
    [string]$RepoRoot,
    [string]$LabRoot
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2

$Utf8NoBom = New-Object Text.UTF8Encoding $false
if (-not $RepoRoot) { $RepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot) }
$RepoRoot = ([IO.Path]::GetFullPath($RepoRoot)).TrimEnd('\')

if ($LabRoot) {
    $lab = Join-Path $LabRoot 'functional'
} else {
    $lab = Join-Path ([IO.Path]::GetTempPath()) ("mentec-func-" + [guid]::NewGuid().ToString('N'))
}
$lab = [IO.Path]::GetFullPath($lab)
[void][IO.Directory]::CreateDirectory($lab)

$results = New-Object System.Collections.ArrayList

function Add-Result([string]$id, [string]$name, [string]$status, [string]$detail) {
    [void]$results.Add([pscustomobject]@{ Id = $id; Category = 'functional'; Name = $name; Status = $status; Detail = $detail })
}

function Write-Text([string]$p, [string]$t) {
    $d = [IO.Path]::GetDirectoryName($p)
    if (-not [IO.Directory]::Exists($d)) { [void][IO.Directory]::CreateDirectory($d) }
    [IO.File]::WriteAllText($p, $t, $Utf8NoBom)
}

function Read-Text([string]$p) { return [IO.File]::ReadAllText($p, [Text.Encoding]::UTF8) }

function Get-Sha([string]$p) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $h = $sha.ComputeHash([IO.File]::ReadAllBytes($p)) } finally { $sha.Dispose() }
    return ([BitConverter]::ToString($h) -replace '-', '').ToLowerInvariant()
}

function Get-TreeSnapshot([string]$dir) {
    if (-not [IO.Directory]::Exists($dir)) { return '' }
    $items = Get-ChildItem -LiteralPath $dir -Recurse -Force | Sort-Object FullName | ForEach-Object {
        if ($_.PSIsContainer) { "D " + $_.FullName.Substring($dir.Length) } else { "F " + $_.FullName.Substring($dir.Length) + " " + (Get-Sha $_.FullName) }
    }
    return (@($items) -join "`n")
}

function Invoke-Script([string]$script, [string[]]$arguments) {
    $all = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script) + $arguments
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = & powershell.exe @all 2>&1 | ForEach-Object { $_.ToString() }
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prev
    }
    return [pscustomobject]@{ ExitCode = $code; Output = (@($out) -join "`n") }
}

function Invoke-Test([string]$id, [string]$name, [scriptblock]$body) {
    try {
        $detail = & $body
        Add-Result $id $name 'PASS' ([string]$detail)
    } catch {
        Add-Result $id $name 'FAIL' $_.Exception.Message
    }
}

function Assert([bool]$cond, [string]$msg) { if (-not $cond) { throw $msg } }

# ------------------------------------------------------------------ lab source tree
$src = Join-Path $lab 'source root'
[void][IO.Directory]::CreateDirectory($src)
Copy-Item -LiteralPath (Join-Path $RepoRoot 'VERSIONS.json') -Destination (Join-Path $src 'VERSIONS.json')
Write-Text (Join-Path $src 'scripts\install-maintainer.ps1') (Read-Text (Join-Path $RepoRoot 'scripts\install-maintainer.ps1'))
Write-Text (Join-Path $src 'scripts\doctor\doctor.ps1') (Read-Text (Join-Path $RepoRoot 'scripts\doctor\doctor.ps1'))
$installer = Join-Path $src 'scripts\install-maintainer.ps1'
$doctor = Join-Path $src 'scripts\doctor\doctor.ps1'

$versions = Read-Text (Join-Path $src 'VERSIONS.json') | ConvertFrom-Json
$comp = $versions.components.'mentec-skill-maintainer'
$token = [string]$comp.renderToken

$stubHooks = @"
{
  "disableAllHooks": false,
  "hooks": {
    "PreToolUse": [
      { "matcher": "Write|Edit|MultiEdit|NotebookEdit", "hooks": [ { "type": "command", "command": "powershell -NoProfile -File \"$token/path-guard.ps1\"", "onFailure": "block" } ] },
      { "matcher": "Bash|PowerShell", "hooks": [ { "type": "command", "command": "powershell -NoProfile -File \"$token/bash-guard.ps1\"", "onFailure": "block" } ] },
      { "matcher": ".*", "hooks": [ { "type": "command", "command": "powershell -NoProfile -File \"$token/approval-guard.ps1\"", "onFailure": "block" } ] }
    ]
  }
}
"@
$stubAgent = @"
---
name: mentec-skill-maintainer
description: lab stub
hooks:
  PreToolUse:
    - matcher: "Write|Edit"
      hooks:
        - type: command
          command: powershell -NoProfile -File "$token/path-guard.ps1"
---
Lab stub agent.
"@

$stubbed = @()
foreach ($item in @($comp.install)) {
    $real = Join-Path $RepoRoot ([string]$item.source)
    $dest = Join-Path $src ([string]$item.source)
    if ([IO.File]::Exists($real)) {
        $d = [IO.Path]::GetDirectoryName($dest)
        if (-not [IO.Directory]::Exists($d)) { [void][IO.Directory]::CreateDirectory($d) }
        Copy-Item -LiteralPath $real -Destination $dest
    } else {
        $stubbed += [string]$item.source
        $name = [IO.Path]::GetFileName([string]$item.source)
        if ($name -eq 'hooks.json') { Write-Text $dest $stubHooks }
        elseif ($name -like '*.md') { Write-Text $dest $stubAgent }
        else { Write-Text $dest ("# lab stub: $name`r`nexit 0`r`n") }
    }
}

$oAcute = [string][char]0x00F3
$backlog = "# Backlog`r`n`r`n| ID | Tipo | Skill/caso | Prioridad | Estado | Versi${oAcute}n objetivo |`r`n|---|---|---|---|---|---|`r`n| BR-H1 | Hallazgo | mentec-skill-maintainer | Alta | Abierta | 0.1.0 |`r`n"
Write-Text (Join-Path $src 'maintenance\backlog.md') $backlog

$cfgRoot = Join-Path $lab 'config dirs'
function New-ConfigDir([string]$name) { return (Join-Path $cfgRoot ("claude config " + $name)) }

function Get-BackupDirs([string]$cfg) {
    $b = Join-Path $cfg 'mentec-maintainer\backups'
    if (-not [IO.Directory]::Exists($b)) { return @() }
    return @(Get-ChildItem -LiteralPath $b -Directory | ForEach-Object { $_.Name })
}

# ------------------------------------------------------------------ tests
Invoke-Test 'FUN-01' 'dry-run escribe nada' {
    $cfg = New-ConfigDir 'dryrun'
    $r = Invoke-Script $installer @('-ConfigDir', $cfg, '-SourceRoot', $src, '-LabInstall', '-DryRun')
    Assert ($r.ExitCode -eq 0) "exit $($r.ExitCode): $($r.Output)"
    Assert (-not [IO.Directory]::Exists($cfg)) 'dry-run created the config dir'
    Assert ($r.Output -match 'CREAR') 'plan does not show CREAR'
    "exit 0; plan shown; $cfg not created"
}

$mainCfg = New-ConfigDir 'main'
Invoke-Test 'FUN-02' 'instalacion de laboratorio' {
    $r = Invoke-Script $installer @('-ConfigDir', $mainCfg, '-SourceRoot', $src, '-LabInstall')
    Assert ($r.ExitCode -eq 0) "exit $($r.ExitCode): $($r.Output)"
    foreach ($item in @($comp.install)) {
        Assert ([IO.File]::Exists((Join-Path $mainCfg ([string]$item.target)))) "missing $($item.target)"
    }
    $m = Read-Text (Join-Path $mainCfg 'mentec-maintainer\install-manifest.json') | ConvertFrom-Json
    Assert ($m.version -eq $comp.version) 'manifest version mismatch'
    $c = Read-Text (Join-Path $mainCfg 'mentec-maintainer\config.json') | ConvertFrom-Json
    Assert ($c.repoRoot -eq ($src -replace '\\', '/')) "config.repoRoot=$($c.repoRoot)"
    Assert ([IO.Directory]::Exists((Join-Path $mainCfg 'mentec-maintainer\state\approvals'))) 'state/approvals missing'
    $agent = Read-Text (Join-Path $mainCfg 'agents\mentec-skill-maintainer.md')
    $guards = (Join-Path $mainCfg 'mentec-maintainer\guards') -replace '\\', '/'
    Assert ($agent.IndexOf($token) -lt 0) 'render token left in agent'
    Assert ($agent.IndexOf($guards) -ge 0) 'agent not rendered with guards dir'
    $guardSrc = Join-Path $src 'agents\guards\common.ps1'
    Assert ((Get-Sha $guardSrc) -eq (Get-Sha (Join-Path $mainCfg 'mentec-maintainer\guards\common.ps1'))) 'non-render file not byte-identical'
    "installed $(@($comp.install).Count) files + manifest + config; render ok"
}

Invoke-Test 'FUN-03' 'reinstalacion idempotente' {
    $before = @(Get-BackupDirs $mainCfg)
    $hashesBefore = Get-TreeSnapshot (Join-Path $mainCfg 'agents')
    $r = Invoke-Script $installer @('-ConfigDir', $mainCfg, '-SourceRoot', $src, '-LabInstall')
    Assert ($r.ExitCode -eq 0) "exit $($r.ExitCode): $($r.Output)"
    $after = @(Get-BackupDirs $mainCfg)
    Assert ($before.Count -ge 1) 'first install created no backup'
    Assert ($before.Count -eq $after.Count) "backup created on idempotent run ($($before.Count) -> $($after.Count))"
    Assert ($r.Output -notmatch '(?m)^\s+(CREAR|ACTUALIZAR)\s') 'plan reported changes'
    Assert ($r.Output -match 'SIN CAMBIOS') 'SIN CAMBIOS not reported'
    Assert ($hashesBefore -eq (Get-TreeSnapshot (Join-Path $mainCfg 'agents'))) 'hashes changed'
    "exit 0; all SIN CAMBIOS; backups=$($after.Count)"
}

Invoke-Test 'FUN-04' 'verificacion de hashes y deteccion de alteracion' {
    $m = Read-Text (Join-Path $mainCfg 'mentec-maintainer\install-manifest.json') | ConvertFrom-Json
    foreach ($f in @($m.files)) {
        Assert ((Get-Sha (Join-Path $mainCfg ([string]$f.target))) -eq $f.sha256) "hash mismatch $($f.target)"
    }
    $cfg = New-ConfigDir 'tamper'
    $r = Invoke-Script $installer @('-ConfigDir', $cfg, '-SourceRoot', $src, '-LabInstall')
    Assert ($r.ExitCode -eq 0) "install exit $($r.ExitCode)"
    $victim = Join-Path $cfg 'mentec-maintainer\guards\path-guard.ps1'
    [IO.File]::AppendAllText($victim, "`r`n# tampered", $Utf8NoBom)
    $d = Invoke-Script $doctor @('-RepoRoot', $src, '-ConfigDir', $cfg, '-Json')
    Assert ($d.ExitCode -eq 1) "doctor exit $($d.ExitCode)"
    $j = $d.Output | ConvertFrom-Json
    Assert ($j.count -gt 0) 'doctor count 0 after tampering'
    Assert ((@($j.differences) -join ' ') -match 'path-guard') 'tampered file not named'
    "$(@($m.files).Count) manifest hashes match; tamper -> doctor count=$($j.count) exit 1"
}

Invoke-Test 'FUN-05' 'rollback restaura y no toca state/' {
    $cfg = New-ConfigDir 'rollback'
    $agentPath = Join-Path $cfg 'agents\mentec-skill-maintainer.md'
    Write-Text $agentPath "PREVIOUS AGENT"
    $prevSha = Get-Sha $agentPath
    $statePath = Join-Path $cfg 'mentec-maintainer\state\approvals\keep.json'
    Write-Text $statePath '{"keep":true}'
    $stateBefore = Get-TreeSnapshot (Join-Path $cfg 'mentec-maintainer\state')
    $r = Invoke-Script $installer @('-ConfigDir', $cfg, '-SourceRoot', $src, '-LabInstall')
    Assert ($r.ExitCode -eq 0) "install exit $($r.ExitCode): $($r.Output)"
    Assert ($r.Output -match 'ACTUALIZAR\s+agents/mentec-skill-maintainer.md') 'pre-existing agent not ACTUALIZAR'
    Assert ((Get-Sha $agentPath) -ne $prevSha) 'agent not replaced'
    $rb = Invoke-Script $installer @('-ConfigDir', $cfg, '-SourceRoot', $src, '-LabInstall', '-Rollback')
    Assert ($rb.ExitCode -eq 0) "rollback exit $($rb.ExitCode): $($rb.Output)"
    Assert ((Get-Sha $agentPath) -eq $prevSha) 'pre-existing file not restored'
    foreach ($item in @($comp.install)) {
        if ([string]$item.target -eq 'agents/mentec-skill-maintainer.md') { continue }
        Assert (-not [IO.File]::Exists((Join-Path $cfg ([string]$item.target)))) "created file not removed: $($item.target)"
    }
    Assert (-not [IO.File]::Exists((Join-Path $cfg 'mentec-maintainer\install-manifest.json'))) 'manifest not removed'
    Assert (-not [IO.File]::Exists((Join-Path $cfg 'mentec-maintainer\config.json'))) 'config not removed'
    Assert ($stateBefore -eq (Get-TreeSnapshot (Join-Path $cfg 'mentec-maintainer\state'))) 'state/ changed'
    'pre-existing restored; created removed; state/ unchanged'
}

Invoke-Test 'FUN-06' 'CLAUDE_CONFIG_DIR respetado sin -ConfigDir' {
    $cfg = New-ConfigDir 'envvar'
    $old = $env:CLAUDE_CONFIG_DIR
    try {
        $env:CLAUDE_CONFIG_DIR = $cfg
        $r = Invoke-Script $installer @('-SourceRoot', $src, '-LabInstall')
    } finally {
        $env:CLAUDE_CONFIG_DIR = $old
    }
    Assert ($r.ExitCode -eq 0) "exit $($r.ExitCode): $($r.Output)"
    Assert ([IO.File]::Exists((Join-Path $cfg 'mentec-maintainer\install-manifest.json'))) 'not installed in CLAUDE_CONFIG_DIR'
    Assert ($env:CLAUDE_CONFIG_DIR -eq $old) 'env not restored'
    "installed into $cfg"
}

Invoke-Test 'FUN-07' 'rutas con espacios' {
    Assert ($src.Contains(' ') -and $mainCfg.Contains(' ')) 'lab paths have no spaces'
    $c = Read-Text (Join-Path $mainCfg 'mentec-maintainer\config.json') | ConvertFrom-Json
    Assert ($c.configDir -eq ($mainCfg -replace '\\', '/')) "configDir=$($c.configDir)"
    $hooks = Read-Text (Join-Path $mainCfg 'mentec-maintainer\hooks.json')
    Assert ($hooks.IndexOf((($mainCfg -replace '\\', '/') + '/mentec-maintainer/guards/path-guard.ps1')) -ge 0) 'hooks not rendered with spaced path'
    "source='$src' config='$mainCfg'"
}

Invoke-Test 'FUN-08' 'doctor detecta diferencias de version' {
    $vPath = Join-Path $src 'VERSIONS.json'
    $orig = Read-Text $vPath
    try {
        Write-Text $vPath ($orig -replace '"version":\s*"0\.1\.0"', '"version": "9.9.9"')
        Assert ((Read-Text $vPath) -match '9\.9\.9') 'version not altered in lab'
        $d = Invoke-Script $doctor @('-RepoRoot', $src, '-ConfigDir', $mainCfg, '-Json')
    } finally {
        Write-Text $vPath $orig
    }
    Assert ($d.ExitCode -eq 1) "doctor exit $($d.ExitCode): $($d.Output)"
    $j = $d.Output | ConvertFrom-Json
    Assert ($j.count -gt 0) 'count 0'
    Assert ((@($j.differences) -join ' ') -match '9\.9\.9') 'version difference not reported'
    "count=$($j.count) exit 1"
}

Invoke-Test 'FUN-09' 'doctor cero diferencias tras instalacion correcta' {
    $d = Invoke-Script $doctor @('-RepoRoot', $src, '-ConfigDir', $mainCfg, '-Json')
    $j = $d.Output | ConvertFrom-Json
    Assert ($d.ExitCode -eq 0) "doctor exit $($d.ExitCode): $(@($j.differences) -join '; ')"
    Assert ($j.count -eq 0) "count=$($j.count)"
    $t = Invoke-Script $doctor @('-RepoRoot', $src, '-ConfigDir', $mainCfg)
    Assert ($t.ExitCode -eq 0 -and $t.Output -match 'Total de diferencias: 0') 'text mode not 0'
    'count=0 exit 0 (json and text)'
}

Invoke-Test 'FUN-10' 'rechazo sin -LabInstall con BR-H1 abierta' {
    $cfg = New-ConfigDir 'refused'
    $r = Invoke-Script $installer @('-ConfigDir', $cfg, '-SourceRoot', $src)
    Assert ($r.ExitCode -eq 1) "exit $($r.ExitCode)"
    Assert ($r.Output -match 'BR-H1') 'refusal does not name BR-H1'
    Assert (-not [IO.Directory]::Exists($cfg)) 'config dir was created'
    'exit 1; BR-H1 named; nothing written'
}

Invoke-Test 'FUN-11' 'rechazo de -LabInstall fuera de temp' {
    $cfg = 'C:\mentec-nonexistent-' + [guid]::NewGuid().ToString('N')
    $r = Invoke-Script $installer @('-ConfigDir', $cfg, '-SourceRoot', $src, '-LabInstall')
    Assert ($r.ExitCode -eq 1) "exit $($r.ExitCode)"
    Assert (-not [IO.Directory]::Exists($cfg)) "dir created: $cfg"
    "exit 1; $cfg not created"
}

Invoke-Test 'FUN-12' 'abortar si falta un archivo fuente del manifiesto' {
    $src2 = Join-Path $lab 'source missing'
    Copy-Item -LiteralPath $src -Destination $src2 -Recurse
    Remove-Item -LiteralPath (Join-Path $src2 'agents\guards\gate-recorder.ps1')
    $cfg = New-ConfigDir 'missing'
    $r = Invoke-Script (Join-Path $src2 'scripts\install-maintainer.ps1') @('-ConfigDir', $cfg, '-SourceRoot', $src2, '-LabInstall')
    Assert ($r.ExitCode -eq 1) "exit $($r.ExitCode)"
    Assert (-not [IO.Directory]::Exists($cfg)) 'config dir was created'
    'exit 1; nothing written'
}

Invoke-Test 'FUN-00' 'arbol fuente del laboratorio completo' {
    foreach ($item in @($comp.install)) {
        Assert ([IO.File]::Exists((Join-Path $src ([string]$item.source)))) "lab source missing: $($item.source)"
    }
    $kind = 'real sources'
    if ($stubbed.Count -gt 0) { $kind = 'stubs used for: ' + ($stubbed -join ', ') }
    "$kind; lab=$lab"
}

return $results.ToArray()
