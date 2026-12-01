# common.ps1 - shared library for the mentec-skill-maintainer guards.
#
# Security model (see docs/GOVERNANCE.md):
# - Every guard is fail-closed: any exception or missing data results in a deny (exit 2).
# - Hooks are declared with "onFailure": "block", so a crash or timeout of a guard also blocks.
# - Approvals (AUT-###) live in <configDir>/mentec-maintainer/state/approvals and are written only by
#   gate-recorder.ps1, which the owner runs manually outside Claude Code. The agent can never write there.
#
# This file must stay pure ASCII: Windows PowerShell 5.1 reads BOM-less UTF-8 scripts as ANSI.

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$script:MentecGuardsDir = $PSScriptRoot
$script:Utf8NoBom = New-Object System.Text.UTF8Encoding $false

# ---------------------------------------------------------------- hook I/O

function Read-HookInput {
    [Console]::InputEncoding = $script:Utf8NoBom
    $raw = [Console]::In.ReadToEnd()
    if ([string]::IsNullOrWhiteSpace($raw)) { throw 'entrada del hook vacia' }
    $obj = $raw | ConvertFrom-Json
    if ($null -eq $obj -or $obj -isnot [System.Management.Automation.PSCustomObject]) { throw 'la entrada del hook no es un objeto JSON' }
    if ([string]::IsNullOrWhiteSpace([string](Get-Prop $obj 'hook_event_name'))) { throw 'la entrada del hook no tiene hook_event_name' }
    return $obj
}

function Assert-PreToolUse {
    param($Hook)
    if ([string](Get-Prop $Hook 'hook_event_name') -ne 'PreToolUse') { throw 'evento distinto de PreToolUse' }
    if ([string]::IsNullOrWhiteSpace([string](Get-Prop $Hook 'tool_name'))) { throw 'tool_name ausente' }
}

function Exit-Deny {
    param([string]$Reason)
    [Console]::Error.WriteLine('mentec-guard DENEGADO: ' + $Reason)
    exit 2
}

function Exit-Allow { exit 0 }

function Get-Prop {
    # Safe property read under StrictMode; returns $null when the property is absent.
    param($Object, [string]$Name)
    if ($null -eq $Object) { return $null }
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

# ---------------------------------------------------------------- hashing

function Get-Sha256Bytes {
    param([byte[]]$Bytes)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { $h = $sha.ComputeHash($Bytes) } finally { $sha.Dispose() }
    return (-join ($h | ForEach-Object { $_.ToString('x2') }))
}

function ConvertTo-NormalizedText {
    # Line-ending normalization used for patch hashes: strip BOM, CRLF/CR -> LF.
    param([string]$Text)
    if ($Text.Length -gt 0 -and $Text[0] -eq [char]0xFEFF) { $Text = $Text.Substring(1) }
    return ($Text -replace "`r`n", "`n") -replace "`r", "`n"
}

function Get-NormalizedSha256 {
    param([string]$Text)
    return Get-Sha256Bytes ($script:Utf8NoBom.GetBytes((ConvertTo-NormalizedText $Text)))
}

function Get-FileNormalizedSha256 {
    param([string]$Path)
    return Get-NormalizedSha256 ([IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8))
}

function Write-Utf8File {
    param([string]$Path, [string]$Text)
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    [IO.File]::WriteAllText($Path, $Text, $script:Utf8NoBom)
}

# ---------------------------------------------------------------- paths

function Get-LinkTargetPath {
    param($Item)
    $target = $null
    $tp = $Item.PSObject.Properties['Target']
    if ($null -ne $tp -and $null -ne $tp.Value) { $target = @($tp.Value)[0] }
    if ([string]::IsNullOrWhiteSpace($target)) { return $null }
    $target = [string]$target
    if ($target.StartsWith('\??\')) { $target = $target.Substring(4) }
    if ($target.StartsWith('\\?\')) { $target = $target.Substring(4) }
    if (-not [IO.Path]::IsPathRooted($target)) {
        $target = Join-Path (Split-Path -Parent $Item.FullName) $target
    }
    return $target
}

function Resolve-CanonicalPath {
    # Returns the canonical absolute path: long names (8.3 resolved), real casing for existing
    # components, junctions/symlinks followed. Throws on anything ambiguous (UNC, device paths,
    # env-var or ~ expansion, alternate data streams, wildcards, trailing dots/spaces).
    param([string]$Path, [string]$BaseDir, [int]$Depth = 0)
    if ($Depth -gt 16) { throw 'demasiados niveles de enlaces o redirecciones' }
    if ([string]::IsNullOrEmpty($Path)) { throw 'ruta vacia' }
    if ($Path.Trim() -ne $Path) { throw "espacios al inicio o final de la ruta: '$Path'" }
    if ($Path.IndexOfAny([char[]]@([char]0, '$', '%', '*', '?', '"', '<', '>', '|', "`n", "`r")) -ge 0) {
        throw "caracteres no permitidos en la ruta: '$Path'"
    }
    $p = $Path.Replace('/', '\')
    if ($p.StartsWith('\\')) { throw "rutas UNC o de dispositivo no permitidas: '$Path'" }
    if ($p.StartsWith('~')) { throw "expansion de ~ no permitida: '$Path'" }
    # Git Bash style drive paths: /c/Users/... -> C:\Users\...
    if ($p -match '^\\([a-zA-Z])(\\|$)') {
        $rest = ''
        if ($p.Length -gt 3) { $rest = $p.Substring(3) }
        $p = $Matches[1].ToUpperInvariant() + ':\' + $rest
    }
    if ($p -match '^[a-zA-Z]:') {
        if ($p.Length -eq 2) { $p = $p + '\' }
        elseif ($p[2] -ne '\') { throw "ruta relativa a unidad no permitida: '$Path'" }
    }
    elseif ($p.StartsWith('\')) {
        throw "ruta sin unidad no permitida: '$Path'"
    }
    else {
        if ([string]::IsNullOrEmpty($BaseDir)) { throw "ruta relativa sin directorio base: '$Path'" }
        $base = Resolve-CanonicalPath -Path $BaseDir -BaseDir $null -Depth ($Depth + 1)
        $p = $base.TrimEnd('\') + '\' + $p
    }
    if ($p.IndexOf(':', 2) -ge 0) { throw "flujos alternos (ADS) no permitidos: '$Path'" }
    foreach ($seg in $p.Substring(3).Split('\')) {
        if ($seg -eq '' -or $seg -eq '.' -or $seg -eq '..') { continue }
        if ($seg.EndsWith('.') -or $seg.EndsWith(' ')) { throw "segmento con punto o espacio final: '$seg'" }
    }
    $full = [IO.Path]::GetFullPath($p)
    $root = [IO.Path]::GetPathRoot($full)
    if ($root -notmatch '^[a-zA-Z]:\\$') { throw "raiz de ruta no soportada: '$root'" }
    $parts = $full.Substring($root.Length).Split([char[]]@('\'), [StringSplitOptions]::RemoveEmptyEntries)
    $current = $root.ToUpperInvariant()
    for ($i = 0; $i -lt $parts.Count; $i++) {
        $name = $parts[$i]
        $existing = $null
        if (Test-Path -LiteralPath $current -PathType Container) {
            # FindFirstFile matches long and 8.3 names and returns the real long name.
            $existing = Get-ChildItem -LiteralPath $current -Force -Filter $name -ErrorAction SilentlyContinue |
                Select-Object -First 1
        }
        if ($null -eq $existing) {
            $tail = ($parts[$i..($parts.Count - 1)]) -join '\'
            return ($current.TrimEnd('\') + '\' + $tail)
        }
        $candidate = $current.TrimEnd('\') + '\' + $existing.Name
        if (($existing.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            $target = Get-LinkTargetPath $existing
            if (-not $target) { throw "punto de reanalisis sin destino resoluble: '$candidate'" }
            if ($target.StartsWith('\\')) { throw "enlace hacia ruta UNC no permitido: '$candidate'" }
            $remaining = ''
            if ($i -lt $parts.Count - 1) { $remaining = ($parts[($i + 1)..($parts.Count - 1)]) -join '\' }
            $next = $target
            if ($remaining) { $next = $target.TrimEnd('\') + '\' + $remaining }
            return Resolve-CanonicalPath -Path $next -BaseDir $null -Depth ($Depth + 1)
        }
        $current = $candidate
    }
    return $current
}

function Test-PathInside {
    param([string]$Child, [string]$Parent)
    $c = $Child.TrimEnd('\')
    $p = $Parent.TrimEnd('\')
    if ($c.Equals($p, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    return $c.StartsWith($p + '\', [StringComparison]::OrdinalIgnoreCase)
}

function Get-RepoRelativePath {
    param([string]$FullPath, [string]$RepoRoot)
    if (-not (Test-PathInside $FullPath $RepoRoot)) { throw "ruta fuera del repositorio: '$FullPath'" }
    $rel = $FullPath.Substring($RepoRoot.TrimEnd('\').Length).TrimStart('\')
    return $rel.Replace('\', '/')
}

function Test-SecretPath {
    param([string]$FullPath)
    $leaf = Split-Path -Leaf $FullPath
    $patterns = @('^\.credentials\.json$', '^\.env$', '^\.env\..*', '^\.git-credentials$', '^\.netrc$',
                  '^_netrc$', '^id_(rsa|dsa|ecdsa|ed25519)(\.pub)?$', '\.(pem|key|pfx|p12)$', '^\.npmrc$')
    foreach ($pat in $patterns) { if ($leaf -match $pat) { return $true } }
    if ($FullPath -match '\\\.ssh(\\|$)') { return $true }
    if ($FullPath -match '\\\.aws(\\|$)') { return $true }
    return $false
}

$script:GovernancePatterns = @(
    '^agents/', '^\.claude/', '^\.claude$', '^\.git', '^\.githooks/',
    '^tests/security/', '^tests/run-all\.ps1$', '\.ps1$', '\.psm1$', '\.psd1$', '\.(bat|cmd|sh|exe|dll)$',
    '^scripts/', '^docs/governance\.md$', '^maintenance/approvals/', '^claude\.md$', '/claude\.md$'
)

function Test-GovernancePath {
    param([string]$RelPath)
    $r = $RelPath.ToLowerInvariant()
    foreach ($pat in $script:GovernancePatterns) { if ($r -match $pat) { return $true } }
    return $false
}

$script:ProposalPattern = '^\.git/mentec-maintainer/proposals/[A-Za-z0-9._-]+\.patch$'

function Test-ProposalPath {
    param([string]$RelPath)
    return ($RelPath -match $script:ProposalPattern)
}

# ---------------------------------------------------------------- config

function Get-MaintainerConfig {
    $path = Join-Path (Split-Path -Parent $script:MentecGuardsDir) 'config.json'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "config.json no encontrado junto a los guards: $path" }
    $cfg = [IO.File]::ReadAllText($path, [Text.Encoding]::UTF8) | ConvertFrom-Json
    foreach ($k in @('repoRoot', 'configDir', 'stateDir')) {
        if ([string]::IsNullOrWhiteSpace([string](Get-Prop $cfg $k))) { throw "config.json sin el campo $k" }
    }
    $repo = Resolve-CanonicalPath -Path ([string]$cfg.repoRoot) -BaseDir $null
    $conf = Resolve-CanonicalPath -Path ([string]$cfg.configDir) -BaseDir $null
    $state = Resolve-CanonicalPath -Path ([string]$cfg.stateDir) -BaseDir $null
    if (-not (Test-Path -LiteralPath (Join-Path $repo '.git'))) { throw "repoRoot no es un repositorio git: $repo" }
    if (Test-PathInside $repo $conf) { throw 'repoRoot no puede estar dentro de configDir' }
    return [pscustomobject]@{
        RepoRoot     = $repo
        ConfigDir    = $conf
        StateDir     = $state
        ApprovalsDir = (Join-Path $state 'approvals')
        Version      = [string](Get-Prop $cfg 'version')
    }
}

# ---------------------------------------------------------------- git

function Invoke-Git {
    # Runs git for the guard itself (not agent commands). Returns stdout lines; throws on failure
    # unless -AllowFail. Temporarily relaxes ErrorActionPreference because PowerShell 5.1 turns
    # native stderr into terminating errors under 'Stop'.
    param([string]$Repo, [string[]]$GitArgs, [switch]$AllowFail)
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = & git -C $Repo -c core.quotepath=false @GitArgs 2>$null
        $code = $LASTEXITCODE
    }
    finally { $ErrorActionPreference = $prev }
    if ($code -ne 0 -and -not $AllowFail) { throw ('git ' + ($GitArgs -join ' ') + " fallo con codigo $code") }
    $script:LastGitExitCode = $code
    if ($null -eq $out) { return , @() }
    return , @($out)   # always an array, even for a single line (StrictMode-safe .Count)
}

function Get-CurrentBranch {
    param([string]$Repo)
    $b = Invoke-Git -Repo $Repo -GitArgs @('symbolic-ref', '--short', '-q', 'HEAD') -AllowFail
    if ($b.Count -eq 0) { return '' }
    return ([string]$b[0]).Trim()
}

function Get-HeadCommit {
    param([string]$Repo)
    return ([string](Invoke-Git -Repo $Repo -GitArgs @('rev-parse', 'HEAD'))[0]).Trim()
}

function Test-MaintBranchName {
    param([string]$Branch)
    return ($Branch -cmatch '^maint/[a-z0-9][a-z0-9._-]*(/[a-z0-9][a-z0-9._-]*)*$') -and ($Branch -notmatch '\.\.')
}

function Test-CanonicalRelPath {
    # A repo-relative path in canonical git form: forward slashes, no empty, '.' or '..' segments,
    # no leading/trailing slash, no backslash, no quotes, no control characters.
    param([string]$RelPath)
    if ([string]::IsNullOrEmpty($RelPath)) { return $false }
    if ($RelPath -match '[\\"\x00-\x1f]') { return $false }
    if ($RelPath.StartsWith('/') -or $RelPath.EndsWith('/') -or $RelPath -match '^[a-zA-Z]:') { return $false }
    foreach ($seg in $RelPath.Split('/')) { if ($seg -eq '' -or $seg -eq '.' -or $seg -eq '..') { return $false } }
    return $true
}

function Get-PatchTargets {
    # Repo-relative paths touched by a unified text diff. Strict: anything git could apply beyond plain
    # text hunks on regular files (binary hunks, renames, copies, mode changes, symlinks, quoted paths,
    # non-canonical paths) is rejected, so the scope check can never be blind to a change.
    param([string]$PatchText)
    $targets = New-Object System.Collections.Generic.List[string]
    $forbidden = '^(GIT binary patch|Binary files |literal [0-9]|delta [0-9]|rename (from|to) |copy (from|to) |similarity index |dissimilarity index |old mode |new mode )'
    foreach ($line in ((ConvertTo-NormalizedText $PatchText) -split "`n")) {
        if ($line -match $forbidden) { throw "el patch contiene una operacion no admitida: '$line'" }
        if ($line -match '^(new|deleted) file mode (\d+)$' -and $Matches[2] -ne '100644') { throw "modo de archivo no admitido en el patch: '$line'" }
        $paths = @()
        if ($line -match '^diff --git (\S+) (\S+)$') {
            $a = $Matches[1]; $b = $Matches[2]
            if ($a -notmatch '^a/(.+)$') { throw "cabecera diff --git no admitida: '$line'" }
            $a = $Matches[1]
            if ($b -notmatch '^b/(.+)$') { throw "cabecera diff --git no admitida: '$line'" }
            $b = $Matches[1]
            if ($a -cne $b) { throw "renombrado o copia no admitido en el patch: '$line'" }
            $paths = @($a)
        }
        elseif ($line -match '^diff --git ') { throw "cabecera diff --git no admitida: '$line'" }
        elseif ($line -match '^(---|\+\+\+) (.*)$') {
            $p = $Matches[2]
            if ($p -eq '/dev/null') { continue }
            if ($p -notmatch '^[ab]/(.+)$') { throw "ruta sin prefijo a/ o b/ en el patch: '$p'" }
            $paths = @($Matches[1])
        }
        foreach ($p in $paths) {
            if (-not (Test-CanonicalRelPath $p)) { throw "ruta no canonica o insegura en el patch: '$p'" }
            if ($p -match '(^|/)\.git(/|$)') { throw "el patch no puede tocar .git: '$p'" }
            if (-not $targets.Contains($p)) { $targets.Add($p) }
        }
    }
    if ($targets.Count -eq 0) { throw 'el patch no contiene archivos' }
    return @($targets)
}

function Assert-PatchNumstatMatches {
    # Second, independent view: what git itself says the patch touches must equal the parsed targets.
    param([string]$Repo, [string]$PatchPath, [string[]]$Targets)
    $lines = Invoke-Git -Repo $Repo -GitArgs @('apply', '--numstat', $PatchPath)
    $gitPaths = @()
    foreach ($l in $lines) {
        $parts = ([string]$l).Split("`t")
        if ($parts.Count -ne 3 -or $parts[0] -eq '-') { throw "salida de numstat no admitida: '$l'" }
        $gitPaths += $parts[2]
    }
    $a = @($gitPaths | ForEach-Object { $_.ToLowerInvariant() } | Sort-Object -Unique)
    $b = @($Targets | ForEach-Object { $_.ToLowerInvariant() } | Sort-Object -Unique)
    if (($a -join '|') -ne ($b -join '|')) { throw ('git ve archivos distintos en el patch: ' + ($a -join ',') + ' vs ' + ($b -join ',')) }
}

function Get-ExpectedTree {
    # Tree that results from applying the recorded patches, in order, on top of BaseCommit.
    param([string]$Repo, [string]$BaseCommit, [string[]]$PatchPaths)
    $tmpIndex = Join-Path ([IO.Path]::GetTempPath()) ('mentec-idx-' + [guid]::NewGuid().ToString('N'))
    $hadIndex = Test-Path Env:GIT_INDEX_FILE
    $oldIndex = $env:GIT_INDEX_FILE
    try {
        $env:GIT_INDEX_FILE = $tmpIndex
        Invoke-Git -Repo $Repo -GitArgs @('read-tree', $BaseCommit) | Out-Null
        foreach ($pp in $PatchPaths) {
            Invoke-Git -Repo $Repo -GitArgs @('apply', '--cached', '--whitespace=nowarn', $pp) | Out-Null
        }
        return ([string](Invoke-Git -Repo $Repo -GitArgs @('write-tree'))[0]).Trim()
    }
    finally {
        if ($hadIndex) { $env:GIT_INDEX_FILE = $oldIndex } else { Remove-Item Env:GIT_INDEX_FILE -ErrorAction SilentlyContinue }
        Remove-Item -LiteralPath $tmpIndex -Force -ErrorAction SilentlyContinue
    }
}

# ---------------------------------------------------------------- gate phrases

function Get-ExpectedGatePhrase {
    param([string]$Gate, [string]$Skill, [string]$Version, [string]$PrNumber)
    $O = [char]0x00D3   # capital O with acute accent
    switch ($Gate) {
        'G1'  { Assert-SkillVersion $Skill $Version; return "APROBAR ACTUALIZACI${O}N $Skill $Version" }
        'G2'  { if ($PrNumber -notmatch '^[1-9][0-9]*$') { throw 'numero de PR invalido' }; return "AUTORIZO INTEGRAR PR #$PrNumber a main" }
        'G3'  { Assert-SkillVersion $Skill $Version; return "AUTORIZO DISTRIBUIR $Skill $Version" }
        'GOB' { Assert-SkillVersion $Skill $Version; return "AUTORIZO GOBIERNO $Skill $Version" }
        default { throw "gate desconocido: $Gate" }
    }
}

function Assert-SkillVersion {
    param([string]$Skill, [string]$Version)
    if ($Skill -cnotmatch '^[a-z0-9][a-z0-9-]{1,63}$') { throw "nombre de skill invalido: '$Skill'" }
    if ($Version -notmatch '^[0-9]+\.[0-9]+(\.[0-9]+)?$') { throw "version invalida: '$Version'" }
}

function Test-GatePhrase {
    # Exact, case-sensitive, whole-string comparison. "OK", "Apruebo", partial or quoted phrases fail.
    param([string]$Gate, [string]$Skill, [string]$Version, [string]$PrNumber, [string]$Phrase)
    try { $expected = Get-ExpectedGatePhrase -Gate $Gate -Skill $Skill -Version $Version -PrNumber $PrNumber }
    catch { return $false }
    return [string]::Equals($Phrase, $expected, [StringComparison]::Ordinal)
}

# ---------------------------------------------------------------- approvals (AUT-###)

function Get-ApprovalRecords {
    # Loads and verifies the hash chain of every AUT record. Any inconsistency throws (fail-closed).
    param($Cfg)
    $dir = $Cfg.ApprovalsDir
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { return @() }
    $files = @(Get-ChildItem -LiteralPath $dir -Filter 'AUT-*.json' -File | Sort-Object { [int64](($_.BaseName -replace '^AUT-', '') -replace '[^0-9]', '0') }, Name)
    $records = @()
    $prev = 'GENESIS'
    $expectedNum = 1
    foreach ($f in $files) {
        if ($f.Name -notmatch '^AUT-([0-9]{3,})\.json$') { throw "nombre de registro invalido: $($f.Name)" }
        if ([int]$Matches[1] -ne $expectedNum) { throw "secuencia de autorizaciones alterada en $($f.Name)" }
        $bytes = [IO.File]::ReadAllBytes($f.FullName)
        $rec = $script:Utf8NoBom.GetString($bytes) | ConvertFrom-Json
        if ([string](Get-Prop $rec 'id') -ne $f.BaseName) { throw "id inconsistente en $($f.Name)" }
        if ([string](Get-Prop $rec 'prevRecordSha256') -ne $prev) { throw "cadena de autorizaciones alterada en $($f.Name)" }
        $patchFile = [string](Get-Prop $rec 'patchFile')
        if ($patchFile) {
            if ($patchFile -notmatch '^AUT-[0-9]{3,}\.patch$') { throw "patchFile invalido en $($f.Name)" }
            $pp = Join-Path $dir $patchFile
            if (-not (Test-Path -LiteralPath $pp -PathType Leaf)) { throw "falta el patch registrado $patchFile" }
            if ((Get-FileNormalizedSha256 $pp) -ne [string](Get-Prop $rec 'patchSha256')) { throw "patch registrado alterado: $patchFile" }
        }
        $records += [pscustomobject]@{ Record = $rec; Path = $f.FullName; PatchPath = $(if ($patchFile) { Join-Path $dir $patchFile } else { $null }) }
        $prev = Get-Sha256Bytes $bytes
        $expectedNum++
    }
    return $records
}

function Test-RecordCurrent {
    param($Rec)
    if ([string](Get-Prop $Rec 'status') -ne 'aprobada') { return $false }
    $now = [DateTime]::UtcNow
    $created = [DateTime]::Parse([string](Get-Prop $Rec 'createdAt')).ToUniversalTime()
    $expires = [DateTime]::Parse([string](Get-Prop $Rec 'expiresAt')).ToUniversalTime()
    return ($created -le $now.AddMinutes(5) -and $expires -gt $now)
}

function Get-ActiveApproval {
    # Latest current G1 approval for this session and branch, or $null.
    param($Cfg, [string]$SessionId, [string]$Branch)
    if ([string]::IsNullOrWhiteSpace($SessionId)) { throw 'session_id ausente en la entrada del hook' }
    $match = $null
    foreach ($r in (Get-ApprovalRecords $Cfg)) {
        $rec = $r.Record
        if ([string](Get-Prop $rec 'gate') -ne 'G1') { continue }
        if ([string](Get-Prop $rec 'sessionId') -ne $SessionId) { continue }
        if ([string](Get-Prop $rec 'branch') -ne $Branch) { continue }
        if (-not (Test-RecordCurrent $rec)) { continue }
        $match = $r
    }
    return $match
}

function Get-GateApproval {
    # Current G2 approval for a PR number in this session, or $null.
    param($Cfg, [string]$SessionId, [string]$PrNumber)
    $match = $null
    foreach ($r in (Get-ApprovalRecords $Cfg)) {
        $rec = $r.Record
        if ([string](Get-Prop $rec 'gate') -ne 'G2') { continue }
        if ([string](Get-Prop $rec 'sessionId') -ne $SessionId) { continue }
        if ([string](Get-Prop $rec 'prNumber') -ne $PrNumber) { continue }
        if (-not (Test-RecordCurrent $rec)) { continue }
        $match = $r
    }
    return $match
}

function Get-BranchApprovals {
    # Every approved G1 record for a branch, in chain order (used by C3).
    param($Cfg, [string]$Branch)
    $list = @()
    foreach ($r in (Get-ApprovalRecords $Cfg)) {
        $rec = $r.Record
        if ([string](Get-Prop $rec 'gate') -eq 'G1' -and [string](Get-Prop $rec 'branch') -eq $Branch -and
            [string](Get-Prop $rec 'status') -eq 'aprobada') { $list += $r }
    }
    return $list
}

function Add-ApprovalRecord {
    # Appends an AUT record to the chain. Called ONLY by gate-recorder.ps1 (owner, outside Claude Code)
    # and by the lab tests acting as the owner on a disposable state directory.
    param($Cfg, [hashtable]$Fields, [string]$PatchText)
    $dir = $Cfg.ApprovalsDir
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $existing = @(Get-ApprovalRecords $Cfg)
    $num = $existing.Count + 1
    $id = 'AUT-' + $num.ToString('000')
    $prev = 'GENESIS'
    if ($existing.Count -gt 0) { $prev = Get-Sha256Bytes ([IO.File]::ReadAllBytes($existing[-1].Path)) }
    $rec = [ordered]@{ id = $id }
    foreach ($k in $Fields.Keys) { $rec[$k] = $Fields[$k] }
    if ($PSBoundParameters.ContainsKey('PatchText') -and $null -ne $PatchText) {
        $norm = ConvertTo-NormalizedText $PatchText
        $patchFile = $id + '.patch'
        Write-Utf8File -Path (Join-Path $dir $patchFile) -Text $norm
        $rec['patchFile'] = $patchFile
        $rec['patchSha256'] = Get-NormalizedSha256 $norm
    }
    $rec['prevRecordSha256'] = $prev
    Write-Utf8File -Path (Join-Path $dir ($id + '.json')) -Text (($rec | ConvertTo-Json -Depth 6) + "`n")
    return $id
}
