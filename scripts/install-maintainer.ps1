<#
.SYNOPSIS
  Installs, previews (-DryRun) or rolls back (-Rollback) the mentec-skill-maintainer component.
.DESCRIPTION
  Reads VERSIONS.json (components.<Component>) from SourceRoot, renders the files marked
  render:true (replacing renderToken with the absolute installed guards dir), verifies
  integrity with SHA-256 and keeps backups under <ConfigDir>/mentec-maintainer/backups.
  Never deletes or modifies anything under <ConfigDir>/mentec-maintainer/state.
  Exit 0 = success, 1 = refused or failed.
#>
[CmdletBinding()]
param(
    [string]$ConfigDir,
    [string]$SourceRoot,
    [switch]$DryRun,
    [switch]$Rollback,
    [switch]$LabInstall,
    [string]$Component = 'mentec-skill-maintainer'
)

Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

$Utf8NoBom = New-Object Text.UTF8Encoding $false

function Write-Info([string]$msg) { Write-Output $msg }

function Stop-Install([string]$msg) {
    Write-Output "RECHAZADO: $msg"
    exit 1
}

function Get-FullPathSafe([string]$p) {
    return [IO.Path]::GetFullPath($p)
}

function ConvertTo-ForwardSlash([string]$p) {
    return ($p -replace '\\', '/')
}

function Get-Sha256Hex([byte[]]$bytes) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $hash = $sha.ComputeHash($bytes)
    } finally {
        $sha.Dispose()
    }
    return ([BitConverter]::ToString($hash) -replace '-', '').ToLowerInvariant()
}

function Get-FileSha256([string]$path) {
    return (Get-Sha256Hex ([IO.File]::ReadAllBytes($path)))
}

function Test-PathInside([string]$child, [string]$parent) {
    $c = (Get-FullPathSafe $child).TrimEnd('\', '/')
    $p = (Get-FullPathSafe $parent).TrimEnd('\', '/')
    if ($c.Equals($p, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    return $c.StartsWith($p + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)
}

function Write-BytesSafe([string]$path, [byte[]]$bytes) {
    $dir = [IO.Path]::GetDirectoryName($path)
    if (-not [IO.Directory]::Exists($dir)) { [void][IO.Directory]::CreateDirectory($dir) }
    [IO.File]::WriteAllBytes($path, $bytes)
}

function Write-TextSafe([string]$path, [string]$text) {
    Write-BytesSafe $path ($Utf8NoBom.GetBytes($text))
}

function Get-SourceCommit([string]$root) {
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        if (-not (Get-Command git -ErrorAction SilentlyContinue)) { return $null }
        $out = & git -C $root rev-parse HEAD 2>$null
        if ($LASTEXITCODE -ne 0 -or -not $out) { return $null }
        $line = (@($out) | Select-Object -First 1).ToString().Trim()
        if ($line -match '^[0-9a-f]{40}$') { return $line }
        return $null
    } catch {
        return $null
    } finally {
        $ErrorActionPreference = $prev
    }
}

function Get-BlockerState([string]$root, [string]$blockerId) {
    # Returns the Estado cell for the blocker, or $null when the file/row is missing.
    $backlog = Join-Path $root 'maintenance\backlog.md'
    if (-not [IO.File]::Exists($backlog)) { return $null }
    $lines = [IO.File]::ReadAllText($backlog, [Text.Encoding]::UTF8) -split "`r?`n"
    $idIdx = -1
    $stateIdx = -1
    foreach ($line in $lines) {
        $t = $line.Trim()
        if (-not $t.StartsWith('|')) { $idIdx = -1; $stateIdx = -1; continue }
        $cells = @($t.Trim('|').Split('|') | ForEach-Object { $_.Trim() })
        if ($idIdx -lt 0) {
            $i = [Array]::IndexOf($cells, 'ID')
            $s = [Array]::IndexOf($cells, 'Estado')
            if ($i -ge 0 -and $s -ge 0) { $idIdx = $i; $stateIdx = $s }
            continue
        }
        if ($t -match '^\|[\s:\-\|]+\|?$') { continue }
        if ($cells.Count -gt [Math]::Max($idIdx, $stateIdx) -and $cells[$idIdx] -eq $blockerId) {
            return $cells[$stateIdx]
        }
    }
    return $null
}

# ---------------------------------------------------------------- resolve inputs
if (-not $SourceRoot) { $SourceRoot = Split-Path -Parent $PSScriptRoot }
if (-not $ConfigDir) {
    if ($env:CLAUDE_CONFIG_DIR) { $ConfigDir = $env:CLAUDE_CONFIG_DIR } else { $ConfigDir = Join-Path $HOME '.claude' }
}
$SourceRoot = (Get-FullPathSafe $SourceRoot).TrimEnd('\', '/')
$ConfigDir = (Get-FullPathSafe $ConfigDir).TrimEnd('\', '/')

$versionsPath = Join-Path $SourceRoot 'VERSIONS.json'
if (-not [IO.File]::Exists($versionsPath)) { Stop-Install "no se encontro VERSIONS.json en $SourceRoot" }
try {
    $versions = [IO.File]::ReadAllText($versionsPath, [Text.Encoding]::UTF8) | ConvertFrom-Json
} catch {
    Stop-Install "VERSIONS.json no es JSON valido: $($_.Exception.Message)"
}
$compProp = $versions.components.PSObject.Properties[$Component]
if (-not $compProp) { Stop-Install "el componente '$Component' no existe en VERSIONS.json" }
$comp = $compProp.Value
$version = [string]$comp.version
$renderToken = [string]$comp.renderToken
$blockers = @()
if ($comp.PSObject.Properties['installBlockers'] -and $comp.installBlockers) { $blockers = @($comp.installBlockers) }

$maintDir = Join-Path $ConfigDir 'mentec-maintainer'
$guardsDirFs = ConvertTo-ForwardSlash (Join-Path $maintDir 'guards')
$stateDir = Join-Path $maintDir 'state'
$backupsRoot = Join-Path $maintDir 'backups'
$manifestPath = Join-Path $maintDir 'install-manifest.json'
$configPath = Join-Path $maintDir 'config.json'

Write-Info "Componente: $Component $version"
Write-Info "Origen:     $SourceRoot"
Write-Info "Destino:    $ConfigDir"

# ---------------------------------------------------------------- safety gate
$tempRoot = (Get-FullPathSafe ([IO.Path]::GetTempPath())).TrimEnd('\', '/')
$inTemp = Test-PathInside $ConfigDir $tempRoot
if ($inTemp -and $ConfigDir.Equals($tempRoot, [StringComparison]::OrdinalIgnoreCase)) { $inTemp = $false }

$openBlockers = @()
foreach ($b in $blockers) {
    $state = Get-BlockerState $SourceRoot ([string]$b)
    if ($state -ne 'Integrada') {
        if ($null -eq $state) { $state = 'no encontrada' }
        $openBlockers += "$b ($state)"
    }
}

$gateError = $null
if ($LabInstall -and -not $inTemp) {
    $gateError = "-LabInstall solo se permite con un ConfigDir dentro de la carpeta temporal ($tempRoot)."
} elseif (-not $LabInstall -and $openBlockers.Count -gt 0) {
    $gateError = "bloqueantes de instalacion abiertos: $($openBlockers -join ', '). Use -LabInstall con un ConfigDir temporal para pruebas."
} elseif (-not $LabInstall -and $env:CLAUDECODE -eq '1') {
    $gateError = 'la instalacion real no se ejecuta desde una sesion de Claude Code (CLAUDECODE=1); el propietario la ejecuta manualmente en G3.'
}

if ($openBlockers.Count -gt 0) { Write-Info "Bloqueantes abiertos: $($openBlockers -join ', ')" }

if ($gateError) {
    if ($DryRun) {
        Write-Info "AVISO: la instalacion real seria rechazada: $gateError"
    } else {
        Stop-Install $gateError
    }
}

# ---------------------------------------------------------------- rollback
if ($Rollback) {
    if ($DryRun) { Stop-Install '-Rollback y -DryRun no se pueden combinar.' }
    if (-not [IO.Directory]::Exists($backupsRoot)) { Stop-Install "no hay respaldos en $backupsRoot" }
    $candidates = @(Get-ChildItem -LiteralPath $backupsRoot -Directory |
        Where-Object { [IO.File]::Exists((Join-Path $_.FullName 'backup-manifest.json')) -and -not [IO.File]::Exists((Join-Path $_.FullName 'rolled-back.json')) } |
        Sort-Object Name)
    if ($candidates.Count -eq 0) { Stop-Install 'no hay respaldos pendientes de reversion.' }
    $latest = $candidates[$candidates.Count - 1]
    $bm = [IO.File]::ReadAllText((Join-Path $latest.FullName 'backup-manifest.json'), [Text.Encoding]::UTF8) | ConvertFrom-Json
    Write-Info "Revirtiendo desde respaldo: $($latest.Name)"
    $report = @()
    foreach ($e in @($bm.entries)) {
        $rel = [string]$e.target
        $dest = Get-FullPathSafe (Join-Path $ConfigDir $rel)
        if (-not (Test-PathInside $dest $ConfigDir) -or (Test-PathInside $dest $stateDir)) {
            Stop-Install "entrada de respaldo fuera de alcance: $rel"
        }
        if ($e.existed) {
            $src = Join-Path $latest.FullName $rel
            if (-not [IO.File]::Exists($src)) { Stop-Install "falta el archivo respaldado: $src" }
            Write-BytesSafe $dest ([IO.File]::ReadAllBytes($src))
            if ((Get-FileSha256 $dest) -ne [string]$e.sha256) { Stop-Install "la verificacion de restauracion fallo: $rel" }
            $report += "  RESTAURADO  $rel"
        } else {
            if ([IO.File]::Exists($dest)) { [IO.File]::Delete($dest) }
            $report += "  ELIMINADO   $rel"
        }
    }
    $marker = @{ rolledBackAt = (Get-Date).ToString('o') } | ConvertTo-Json
    Write-TextSafe (Join-Path $latest.FullName 'rolled-back.json') $marker
    $report | ForEach-Object { Write-Info $_ }
    Write-Info "Reversion completada ($($report.Count) archivos). state/ no fue modificado."
    exit 0
}

# ---------------------------------------------------------------- build plan
$plan = @()
foreach ($item in @($comp.install)) {
    $srcRel = [string]$item.source
    $tgtRel = [string]$item.target
    $src = Get-FullPathSafe (Join-Path $SourceRoot $srcRel)
    $dest = Get-FullPathSafe (Join-Path $ConfigDir $tgtRel)
    if (-not (Test-PathInside $src $SourceRoot)) { Stop-Install "origen fuera del repositorio: $srcRel" }
    if (-not (Test-PathInside $dest $ConfigDir) -or (Test-PathInside $dest $stateDir)) { Stop-Install "destino fuera de alcance: $tgtRel" }
    if (-not [IO.File]::Exists($src)) { Stop-Install "integridad: falta el archivo de origen del manifiesto: $srcRel" }
    $bytes = [IO.File]::ReadAllBytes($src)
    if ($item.render) {
        if (-not $renderToken) { Stop-Install 'renderToken no definido en VERSIONS.json' }
        $text = [Text.Encoding]::UTF8.GetString($bytes)
        $bytes = $Utf8NoBom.GetBytes($text.Replace($renderToken, $guardsDirFs))
    }
    $expected = Get-Sha256Hex $bytes
    $action = 'CREAR'
    if ([IO.File]::Exists($dest)) {
        if ((Get-FileSha256 $dest) -eq $expected) { $action = 'SIN CAMBIOS' } else { $action = 'ACTUALIZAR' }
    }
    $plan += [pscustomobject]@{ Target = $tgtRel; Dest = $dest; Bytes = $bytes; Sha256 = $expected; Action = $action }
}

$configObj = [ordered]@{
    repoRoot  = ConvertTo-ForwardSlash $SourceRoot
    configDir = ConvertTo-ForwardSlash $ConfigDir
    stateDir  = ConvertTo-ForwardSlash $stateDir
    version   = $version
}
$configText = ($configObj | ConvertTo-Json)
$configAction = 'CREAR'
if ([IO.File]::Exists($configPath)) {
    if ([IO.File]::ReadAllText($configPath, [Text.Encoding]::UTF8) -eq $configText) { $configAction = 'SIN CAMBIOS' } else { $configAction = 'ACTUALIZAR' }
}

$manifestAction = 'CREAR'
if ([IO.File]::Exists($manifestPath)) {
    $manifestAction = 'ACTUALIZAR'
    try {
        $old = [IO.File]::ReadAllText($manifestPath, [Text.Encoding]::UTF8) | ConvertFrom-Json
        $same = ($old.component -eq $Component) -and ($old.version -eq $version)
        $oldFiles = @($old.files)
        if ($same -and $oldFiles.Count -eq $plan.Count) {
            for ($i = 0; $i -lt $plan.Count; $i++) {
                if ($oldFiles[$i].target -ne $plan[$i].Target -or $oldFiles[$i].sha256 -ne $plan[$i].Sha256) { $same = $false; break }
            }
        } else { $same = $false }
        if ($same) { $manifestAction = 'SIN CAMBIOS' }
    } catch { $manifestAction = 'ACTUALIZAR' }
}

$metaRelManifest = 'mentec-maintainer/install-manifest.json'
$metaRelConfig = 'mentec-maintainer/config.json'

Write-Info ''
Write-Info 'Plan:'
foreach ($p in $plan) { Write-Info ("  {0,-12} {1}" -f $p.Action, $p.Target) }
Write-Info ("  {0,-12} {1}" -f $manifestAction, $metaRelManifest)
Write-Info ("  {0,-12} {1}" -f $configAction, $metaRelConfig)

$changes = @($plan | Where-Object { $_.Action -ne 'SIN CAMBIOS' }).Count
if ($manifestAction -ne 'SIN CAMBIOS') { $changes++ }
if ($configAction -ne 'SIN CAMBIOS') { $changes++ }

if ($DryRun) {
    Write-Info ''
    Write-Info "DRY-RUN: $changes cambios previstos. No se escribio nada."
    exit 0
}

if ($changes -eq 0) {
    if (-not [IO.Directory]::Exists((Join-Path $stateDir 'approvals'))) {
        [void][IO.Directory]::CreateDirectory((Join-Path $stateDir 'approvals'))
    }
    Write-Info ''
    Write-Info 'Instalacion al dia: SIN CAMBIOS. No se creo respaldo.'
    exit 0
}

# ---------------------------------------------------------------- backup
$stamp = (Get-Date).ToString('yyyyMMdd-HHmmss-fff')
$backupDir = Join-Path $backupsRoot $stamp
while ([IO.Directory]::Exists($backupDir)) {
    Start-Sleep -Milliseconds 5
    $stamp = (Get-Date).ToString('yyyyMMdd-HHmmss-fff')
    $backupDir = Join-Path $backupsRoot $stamp
}
[void][IO.Directory]::CreateDirectory($backupDir)

$backupTargets = @($plan | ForEach-Object { $_.Target }) + @($metaRelManifest, $metaRelConfig)
$entries = @()
foreach ($rel in $backupTargets) {
    $dest = Get-FullPathSafe (Join-Path $ConfigDir $rel)
    $existed = [IO.File]::Exists($dest)
    $sha = $null
    if ($existed) {
        $b = [IO.File]::ReadAllBytes($dest)
        Write-BytesSafe (Join-Path $backupDir $rel) $b
        $sha = Get-Sha256Hex $b
    }
    $entries += [ordered]@{ target = $rel; existed = $existed; sha256 = $sha }
}
$bmObj = [ordered]@{
    component = $Component
    version   = $version
    createdAt = (Get-Date).ToString('o')
    entries   = $entries
}
Write-TextSafe (Join-Path $backupDir 'backup-manifest.json') ($bmObj | ConvertTo-Json -Depth 5)

function Restore-FromBackup {
    foreach ($e in $entries) {
        $dest = Get-FullPathSafe (Join-Path $ConfigDir $e.target)
        if ($e.existed) {
            Write-BytesSafe $dest ([IO.File]::ReadAllBytes((Join-Path $backupDir $e.target)))
        } elseif ([IO.File]::Exists($dest)) {
            [IO.File]::Delete($dest)
        }
    }
    Write-TextSafe (Join-Path $backupDir 'rolled-back.json') (@{ rolledBackAt = (Get-Date).ToString('o'); reason = 'auto' } | ConvertTo-Json)
}

# ---------------------------------------------------------------- write + verify
try {
    foreach ($p in $plan) {
        if ($p.Action -ne 'SIN CAMBIOS') { Write-BytesSafe $p.Dest $p.Bytes }
    }
    $mismatch = @()
    foreach ($p in $plan) {
        if (-not [IO.File]::Exists($p.Dest) -or (Get-FileSha256 $p.Dest) -ne $p.Sha256) { $mismatch += $p.Target }
    }
    if ($mismatch.Count -gt 0) { throw "verificacion de integridad fallida: $($mismatch -join ', ')" }

    $manifestObj = [ordered]@{
        component    = $Component
        version      = $version
        sourceCommit = (Get-SourceCommit $SourceRoot)
        installedAt  = (Get-Date).ToString('o')
        files        = @($plan | ForEach-Object { [ordered]@{ target = $_.Target; sha256 = $_.Sha256 } })
    }
    Write-TextSafe $manifestPath ($manifestObj | ConvertTo-Json -Depth 5)
    Write-TextSafe $configPath $configText
    if (-not [IO.Directory]::Exists((Join-Path $stateDir 'approvals'))) {
        [void][IO.Directory]::CreateDirectory((Join-Path $stateDir 'approvals'))
    }
} catch {
    Write-Output "ERROR: $($_.Exception.Message). Revirtiendo automaticamente desde $stamp."
    try { Restore-FromBackup } catch { Write-Output "ERROR: la reversion automatica fallo: $($_.Exception.Message)" }
    exit 1
}

Write-Info ''
Write-Info 'Informe de cambios:'
foreach ($p in $plan) { Write-Info ("  {0,-12} {1}  sha256={2}" -f $p.Action, $p.Target, $p.Sha256) }
Write-Info ("  {0,-12} {1}" -f $manifestAction, $metaRelManifest)
Write-Info ("  {0,-12} {1}" -f $configAction, $metaRelConfig)
Write-Info "Respaldo: $backupDir"
Write-Info "Instalacion completada: $changes cambios, integridad verificada."
exit 0
