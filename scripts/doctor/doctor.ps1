<#
.SYNOPSIS
  Read-only comparison between the working copy (RepoRoot) and the installed
  mentec-skill-maintainer under ConfigDir. Exit 0 when there are zero differences.
#>
[CmdletBinding()]
param(
    [string]$RepoRoot,
    [string]$ConfigDir,
    [switch]$Json,
    [string]$Component = 'mentec-skill-maintainer'
)

Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

$Utf8NoBom = New-Object Text.UTF8Encoding $false
$differences = New-Object System.Collections.ArrayList
$info = New-Object System.Collections.ArrayList

function Add-Diff([string]$m) { [void]$differences.Add($m) }
function Add-Info([string]$m) { [void]$info.Add($m) }

function Get-Sha256Hex([byte[]]$bytes) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $hash = $sha.ComputeHash($bytes) } finally { $sha.Dispose() }
    return ([BitConverter]::ToString($hash) -replace '-', '').ToLowerInvariant()
}

function Read-JsonFile([string]$path) {
    return ([IO.File]::ReadAllText($path, [Text.Encoding]::UTF8) | ConvertFrom-Json)
}

if (-not $RepoRoot) { $RepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot) }
if (-not $ConfigDir) {
    if ($env:CLAUDE_CONFIG_DIR) { $ConfigDir = $env:CLAUDE_CONFIG_DIR } else { $ConfigDir = Join-Path $HOME '.claude' }
}
$RepoRoot = ([IO.Path]::GetFullPath($RepoRoot)).TrimEnd('\', '/')
$ConfigDir = ([IO.Path]::GetFullPath($ConfigDir)).TrimEnd('\', '/')

$maintDir = Join-Path $ConfigDir 'mentec-maintainer'
$guardsDirFs = (Join-Path $maintDir 'guards') -replace '\\', '/'
$manifestPath = Join-Path $maintDir 'install-manifest.json'

$comp = $null
$versionsPath = Join-Path $RepoRoot 'VERSIONS.json'
if (-not [IO.File]::Exists($versionsPath)) {
    Add-Diff "No se encontro VERSIONS.json en $RepoRoot"
} else {
    try {
        $versions = Read-JsonFile $versionsPath
        $prop = $versions.components.PSObject.Properties[$Component]
        if ($prop) { $comp = $prop.Value } else { Add-Diff "VERSIONS.json no define el componente $Component" }
    } catch { Add-Diff "VERSIONS.json no es JSON valido: $($_.Exception.Message)" }
}

$manifest = $null
if (-not [IO.File]::Exists($manifestPath)) {
    Add-Diff "No instalado: falta $manifestPath"
} else {
    try { $manifest = Read-JsonFile $manifestPath } catch { Add-Diff "install-manifest.json no es JSON valido" }
}

# 1. Version: working copy vs installed manifest.
if ($comp -and $manifest) {
    if ([string]$comp.version -ne [string]$manifest.version) {
        Add-Diff "Version distinta: repositorio $($comp.version) / instalada $($manifest.version)"
    }
}

# 2. Expected (rendered) content vs installed files.
if ($comp) {
    foreach ($item in @($comp.install)) {
        $src = Join-Path $RepoRoot ([string]$item.source)
        $dest = Join-Path $ConfigDir ([string]$item.target)
        if (-not [IO.File]::Exists($src)) { Add-Diff "Falta el origen en el repositorio: $($item.source)"; continue }
        $bytes = [IO.File]::ReadAllBytes($src)
        if ($item.render) {
            $text = [Text.Encoding]::UTF8.GetString($bytes)
            $bytes = $Utf8NoBom.GetBytes($text.Replace([string]$comp.renderToken, $guardsDirFs))
        }
        $expected = Get-Sha256Hex $bytes
        if (-not [IO.File]::Exists($dest)) { Add-Diff "Falta el archivo instalado: $($item.target)"; continue }
        $actual = Get-Sha256Hex ([IO.File]::ReadAllBytes($dest))
        if ($actual -ne $expected) { Add-Diff "Contenido distinto al repositorio: $($item.target)" }
    }
}

# 3. Install manifest hashes vs actual files (tampering).
if ($manifest) {
    foreach ($f in @($manifest.files)) {
        $dest = Join-Path $ConfigDir ([string]$f.target)
        if (-not [IO.File]::Exists($dest)) { Add-Diff "Manifiesto: falta $($f.target)"; continue }
        $actual = Get-Sha256Hex ([IO.File]::ReadAllBytes($dest))
        if ($actual -ne [string]$f.sha256) { Add-Diff "Manifiesto: hash alterado en $($f.target)" }
    }
}

# 4. Installed hooks.json and agent frontmatter.
$hooksPath = Join-Path $maintDir 'hooks.json'
if ([IO.File]::Exists($hooksPath)) {
    $hooks = $null
    try { $hooks = Read-JsonFile $hooksPath } catch { Add-Diff 'hooks.json instalado no es JSON valido' }
    if ($hooks) {
        $dah = $hooks.PSObject.Properties['disableAllHooks']
        if (-not $dah -or $dah.Value -ne $false) { Add-Diff 'hooks.json: disableAllHooks debe ser false' }
        $pre = @()
        if ($hooks.PSObject.Properties['hooks'] -and $hooks.hooks.PSObject.Properties['PreToolUse']) { $pre = @($hooks.hooks.PreToolUse) }
        if ($pre.Count -eq 0) { Add-Diff 'hooks.json: no hay entradas PreToolUse' }
        $commands = @()
        if ($hooks.PSObject.Properties['hooks']) {
            foreach ($ev in $hooks.hooks.PSObject.Properties) {
                foreach ($entry in @($ev.Value)) {
                    if (-not $entry.PSObject.Properties['hooks']) { continue }
                    foreach ($h in @($entry.hooks)) {
                        $of = $h.PSObject.Properties['onFailure']
                        # Only security guards (PreToolUse) must fail closed; the UserPromptSubmit notice must not block prompts.
                        if ($ev.Name -eq 'PreToolUse' -and (-not $of -or [string]$of.Value -ne 'block')) { Add-Diff "hooks.json: hook de $($ev.Name) sin onFailure=block" }
                        if ($ev.Name -eq 'PreToolUse' -and $h.PSObject.Properties['command']) { $commands += [string]$h.command }
                    }
                }
            }
        }
        $joined = ($commands -join "`n") -replace '\\', '/'
        foreach ($g in @('path-guard.ps1', 'bash-guard.ps1', 'approval-guard.ps1')) {
            if ($joined.IndexOf("$guardsDirFs/$g", [StringComparison]::OrdinalIgnoreCase) -lt 0) {
                Add-Diff "hooks.json: PreToolUse no referencia $guardsDirFs/$g"
            }
        }
    }
} elseif ($manifest) {
    Add-Diff 'Falta hooks.json instalado'
}

$agentPath = Join-Path $ConfigDir 'agents\mentec-skill-maintainer.md'
if ([IO.File]::Exists($agentPath)) {
    $text = [IO.File]::ReadAllText($agentPath, [Text.Encoding]::UTF8)
    $fm = [regex]::Match($text, '^\uFEFF?---\r?\n(.*?)\r?\n---', [Text.RegularExpressions.RegexOptions]::Singleline)
    if (-not $fm.Success) {
        Add-Diff 'Agente: sin frontmatter'
    } else {
        $body = $fm.Groups[1].Value
        if ($body -notmatch '(?m)^hooks:') { Add-Diff 'Agente: el frontmatter no declara hooks:' }
        if ($body.IndexOf($guardsDirFs, [StringComparison]::OrdinalIgnoreCase) -lt 0) { Add-Diff "Agente: el frontmatter no referencia $guardsDirFs" }
    }
} elseif ($manifest) {
    Add-Diff 'Falta el agente instalado'
}

# Informational: official version on origin/main (no fetch).
$prevEap = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
try {
    $official = $null
    if (Get-Command git -ErrorAction SilentlyContinue) {
        $raw = & git -C $RepoRoot show origin/main:VERSIONS.json 2>$null
        if ($LASTEXITCODE -eq 0 -and $raw) {
            try {
                $o = (@($raw) -join "`n") | ConvertFrom-Json
                $op = $o.components.PSObject.Properties[$Component]
                if ($op) { $official = [string]$op.Value.version }
            } catch { }
        }
    }
    if ($official) {
        $wc = ''
        if ($comp) { $wc = [string]$comp.version }
        Add-Info "Version oficial (origin/main, sin fetch): $official; copia de trabajo: $wc"
    } else {
        Add-Info "Version oficial no disponible en origin/main (sin fetch)."
    }
} catch {
    Add-Info 'Version oficial no disponible.'
} finally {
    $ErrorActionPreference = $prevEap
}

$settingsPath = Join-Path $ConfigDir 'settings.json'
if ([IO.File]::Exists($settingsPath)) {
    try {
        $s = Read-JsonFile $settingsPath
        $p = $s.PSObject.Properties['disableAllHooks']
        if ($p -and $p.Value -eq $true) {
            Add-Info "AVISO: settings.json tiene disableAllHooks=true; los guards solo se activan al lanzar con --settings $($maintDir -replace '\\','/')/hooks.json"
        }
    } catch { Add-Info 'AVISO: settings.json no es JSON valido.' }
}

$count = $differences.Count
if ($Json) {
    $obj = [ordered]@{ differences = @($differences.ToArray()); info = @($info.ToArray()); count = $count }
    Write-Output ($obj | ConvertTo-Json -Depth 4)
} else {
    Write-Output "Doctor mentec-skill-maintainer"
    Write-Output "Repositorio: $RepoRoot"
    Write-Output "ConfigDir:   $ConfigDir"
    foreach ($d in $differences) { Write-Output "  DIFERENCIA: $d" }
    foreach ($i in $info) { Write-Output "  INFO: $i" }
    Write-Output "Total de diferencias: $count"
}
if ($count -eq 0) { exit 0 } else { exit 1 }
