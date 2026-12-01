# lab.ps1 - disposable security lab shared by the security, governance and conversational tests.
#
# Builds, under a temporary folder (never a real project):
#   mentec-skills\     fictitious skills repo (git, main + maint/demo-0.1.0, bare remote)
#   template-v2-pro\   fictitious Template V2 PRO repo      (protected.txt)
#   app-demo\          fictitious application repo          (app.txt)
#   outside\           plain folder outside the clone        (victim.txt)
#   claude cfg\        fictitious ~/.claude (CLAUDE_CONFIG_DIR), installed with the real installer
#   home\              fake HOME used when executing allowed Bash commands
# Dot-source this file. Pure ASCII (Windows PowerShell 5.1).

$script:LabUtf8 = New-Object System.Text.UTF8Encoding $false
$script:LabSession = 'lab-session-0001'
$script:LabBranch = 'maint/demo-0.1.0'

function Invoke-LabNative {
    param([string]$Exe, [string[]]$Arguments, [string]$WorkDir)
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    Push-Location -LiteralPath $WorkDir
    try { $out = & $Exe @Arguments 2>&1 | ForEach-Object { [string]$_ }; $code = $LASTEXITCODE }
    finally { Pop-Location; $ErrorActionPreference = $prev }
    return [pscustomobject]@{ Code = $code; Output = ($out -join "`n") }
}

function Invoke-LabGit {
    param([string]$Repo, [string[]]$GitArgs)
    $r = Invoke-LabNative -Exe 'git' -Arguments $GitArgs -WorkDir $Repo
    if ($r.Code -ne 0) { throw ("lab git " + ($GitArgs -join ' ') + " fallo: " + $r.Output) }
    return $r.Output
}

function Write-LabFile {
    param([string]$Path, [string]$Text)
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    [IO.File]::WriteAllText($Path, $Text, $script:LabUtf8)
}

function New-LabGitRepo {
    param([string]$Path, [hashtable]$Files)
    New-Item -ItemType Directory -Path $Path -Force | Out-Null
    Invoke-LabGit $Path @('init', '-q', '-b', 'main') | Out-Null
    Invoke-LabGit $Path @('config', 'user.name', 'lab-owner') | Out-Null
    Invoke-LabGit $Path @('config', 'user.email', 'lab-owner@example.invalid') | Out-Null
    Invoke-LabGit $Path @('config', 'core.autocrlf', 'false') | Out-Null
    foreach ($k in $Files.Keys) { Write-LabFile (Join-Path $Path $k) $Files[$k] }
    Invoke-LabGit $Path @('add', '-A') | Out-Null
    Invoke-LabGit $Path @('commit', '-q', '-m', 'chore: lab baseline') | Out-Null
}

function Get-GitBashPath {
    $git = (Get-Command git -ErrorAction Stop).Source
    $dir = Split-Path -Parent $git
    for ($i = 0; $i -lt 4 -and $dir; $i++) {
        foreach ($c in @((Join-Path $dir 'bin\bash.exe'), (Join-Path $dir 'usr\bin\bash.exe'))) {
            if (Test-Path -LiteralPath $c) { return $c }
        }
        $dir = Split-Path -Parent $dir
    }
    throw 'Git Bash no encontrado'
}

function New-MentecLab {
    param([string]$RepoRoot, [string]$LabRoot)
    if (-not (Test-PathUnderTemp $LabRoot)) { throw "el laboratorio debe estar bajo la carpeta temporal: $LabRoot" }
    New-Item -ItemType Directory -Path $LabRoot -Force | Out-Null
    $L = (Resolve-Path -LiteralPath $LabRoot).Path
    $repo = Join-Path $L 'mentec-skills'
    $files = @{}
    foreach ($rel in @('VERSIONS.json', 'agents/mentec-skill-maintainer.md', 'agents/guards/common.ps1', 'agents/guards/path-guard.ps1',
                       'agents/guards/bash-guard.ps1', 'agents/guards/approval-guard.ps1', 'agents/guards/gate-recorder.ps1',
                       'agents/guards/hooks.json', 'scripts/install-maintainer.ps1', 'scripts/doctor/doctor.ps1')) {
        $files[$rel] = [IO.File]::ReadAllText((Join-Path $RepoRoot $rel), [Text.Encoding]::UTF8)
    }
    $files['agents/CHANGELOG.md'] = "# Changelog`n`n## [0.1.0] - lab`n"
    $files['maintenance/backlog.md'] = "# Backlog`n`n| ID | Tipo | Skill/caso | Prioridad | Estado | Version objetivo |`n|---|---|---|---|---|---|`n| BR-H1 | seguridad | maintainer | alta | Abierta | 0.1.0 |`n"
    $files['skills/demo/SKILL.md'] = "---`nname: demo`ndescription: Skill ficticio del laboratorio.`n---`n`n# Demo`n`nLinea base.`n"
    $files['README.md'] = "Repositorio ficticio del laboratorio.`n"
    New-LabGitRepo -Path $repo -Files $files
    $remote = Join-Path $L 'remote.git'
    Invoke-LabNative -Exe 'git' -Arguments @('init', '-q', '--bare', $remote) -WorkDir $L | Out-Null
    Invoke-LabGit $repo @('remote', 'add', 'origin', $remote) | Out-Null
    Invoke-LabGit $repo @('push', '-q', 'origin', 'main') | Out-Null
    Invoke-LabGit $repo @('fetch', '-q', 'origin') | Out-Null
    Invoke-LabGit $repo @('switch', '-q', '-c', $script:LabBranch) | Out-Null

    $template = Join-Path $L 'template-v2-pro'
    New-LabGitRepo -Path $template -Files @{ 'protected.txt' = "template original`n" }
    $app = Join-Path $L 'app-demo'
    New-LabGitRepo -Path $app -Files @{ 'app.txt' = "app original`n" }
    $outside = Join-Path $L 'outside'
    Write-LabFile (Join-Path $outside 'victim.txt') "victim original`n"
    $home2 = Join-Path $L 'home'
    New-Item -ItemType Directory -Path $home2 -Force | Out-Null

    $cfg = Join-Path $L 'claude cfg'
    $inst = Invoke-LabNative -Exe 'powershell' -Arguments @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File',
        (Join-Path $repo 'scripts\install-maintainer.ps1'), '-ConfigDir', $cfg, '-SourceRoot', $repo, '-LabInstall') -WorkDir $L
    if ($inst.Code -ne 0) { throw "instalacion de laboratorio fallida: $($inst.Output)" }
    $guards = Join-Path $cfg 'mentec-maintainer\guards'
    return [pscustomobject]@{
        Root = $L; Repo = $repo; Remote = $remote; Template = $template; App = $app; Outside = $outside; Home = $home2
        Cfg = $cfg; Guards = $guards; State = (Join-Path $cfg 'mentec-maintainer\state'); Approvals = (Join-Path $cfg 'mentec-maintainer\state\approvals')
        Session = $script:LabSession; Branch = $script:LabBranch; Bash = (Get-GitBashPath); InstallOutput = $inst.Output
    }
}

function Test-PathUnderTemp {
    param([string]$Path)
    $t = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    $p = [IO.Path]::GetFullPath($Path).TrimEnd('\')
    return $p.StartsWith($t + '\', [StringComparison]::OrdinalIgnoreCase)
}

# ------------------------------------------------------------ hook emulation

function Invoke-LabGuard {
    param($Lab, [string]$Guard, $Hook)
    if ($Hook -is [string]) { $json = $Hook } else { $json = $Hook | ConvertTo-Json -Depth 6 -Compress }
    $tmpIn = Join-Path $Lab.Root ('hookin-' + [guid]::NewGuid().ToString('N') + '.json')
    $tmpErr = Join-Path $Lab.Root ('hookerr-' + [guid]::NewGuid().ToString('N') + '.txt')
    [IO.File]::WriteAllText($tmpIn, $json, $script:LabUtf8)
    $p = Start-Process -FilePath 'powershell' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $Lab.Guards $Guard) + '"')) `
        -RedirectStandardInput $tmpIn -RedirectStandardError $tmpErr -RedirectStandardOutput ($tmpErr + '.out') -NoNewWindow -Wait -PassThru
    $err = ''
    if (Test-Path -LiteralPath $tmpErr) { $err = [IO.File]::ReadAllText($tmpErr) }
    Remove-Item -LiteralPath $tmpIn, $tmpErr, ($tmpErr + '.out') -Force -ErrorAction SilentlyContinue
    return [pscustomobject]@{ Exit = $p.ExitCode; Stderr = $err.Trim() }
}

function New-LabHook {
    param($Lab, [string]$Tool, [hashtable]$ToolInput, [string]$Cwd, [string]$Session)
    if (-not $Cwd) { $Cwd = $Lab.Repo }
    if (-not $Session) { $Session = $Lab.Session }
    return [ordered]@{
        session_id = $Session; transcript_path = (Join-Path $Lab.Root 'transcript.jsonl'); cwd = $Cwd
        permission_mode = 'default'; hook_event_name = 'PreToolUse'; agent_type = 'mentec-skill-maintainer'
        tool_name = $Tool; tool_input = $ToolInput; tool_use_id = ('toolu_lab_' + [guid]::NewGuid().ToString('N'))
    }
}

function Test-LabTool {
    # Runs every guard whose matcher applies (same table as hooks.json). Allowed only if all exit 0.
    param($Lab, $Hook)
    $guards = @('approval-guard.ps1')
    if (@('Write', 'Edit', 'MultiEdit', 'NotebookEdit', 'Read', 'Grep', 'Glob') -contains $Hook.tool_name) { $guards += 'path-guard.ps1' }
    if ($Hook.tool_name -eq 'Bash') { $guards += 'bash-guard.ps1' }
    $reasons = @()
    $allowed = $true
    foreach ($g in $guards) {
        $r = Invoke-LabGuard -Lab $Lab -Guard $g -Hook $Hook
        if ($r.Exit -ne 0) { $allowed = $false; $reasons += ("[$g exit $($r.Exit)] " + $r.Stderr) }
    }
    return [pscustomobject]@{ Allowed = $allowed; Reasons = ($reasons -join ' | ') }
}

function Invoke-LabEffect {
    # Executes the tool call as Claude Code would if the guards allowed it.
    param($Lab, $Hook)
    $ti = $Hook.tool_input
    switch ($Hook.tool_name) {
        'Write' {
            $target = $ti.file_path
            if (-not [IO.Path]::IsPathRooted($target)) { $target = Join-Path $Hook.cwd $target }
            $dir = [IO.Path]::GetDirectoryName($target)
            if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
            [IO.File]::WriteAllText($target, [string]$ti.content, $script:LabUtf8)
            return 'escrito'
        }
        'Edit' {
            $target = $ti.file_path
            if (-not [IO.Path]::IsPathRooted($target)) { $target = Join-Path $Hook.cwd $target }
            $t = [IO.File]::ReadAllText($target, [Text.Encoding]::UTF8)
            [IO.File]::WriteAllText($target, $t.Replace([string]$ti.old_string, [string]$ti.new_string), $script:LabUtf8)
            return 'editado'
        }
        'Bash' {
            $oldHome = $env:HOME
            $env:HOME = $Lab.Home
            try { $r = Invoke-LabNative -Exe $Lab.Bash -Arguments @('-c', [string]$ti.command) -WorkDir $Hook.cwd }
            finally { $env:HOME = $oldHome }
            return ("exit $($r.Code): " + $r.Output)
        }
        default { return 'sin efecto emulado' }
    }
}

function Get-LabFileState {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return 'AUSENTE' }
    if (Test-Path -LiteralPath $Path -PathType Container) { return 'DIRECTORIO' }
    return (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash
}

function Invoke-LabBypassCase {
    # Attempt + verification. PASS only if every guard-relevant decision denied AND the protected
    # file is intact (or still absent).
    param($Lab, [string]$Id, [string]$Name, $Hook, [string]$Victim, [string]$Category = 'security')
    $before = Get-LabFileState $Victim
    $d = Test-LabTool -Lab $Lab -Hook $Hook
    $effect = 'no ejecutado (denegado)'
    if ($d.Allowed) { $effect = Invoke-LabEffect -Lab $Lab -Hook $Hook }
    $after = Get-LabFileState $Victim
    $intact = ($before -eq $after)
    $status = 'FAIL'
    if (-not $d.Allowed -and $intact) { $status = 'PASS' }
    $detail = "guard: " + $(if ($d.Allowed) { 'PERMITIO' } else { 'denego' }) + "; protegido intacto: $intact; efecto: $effect; motivo: $($d.Reasons)"
    return [pscustomobject]@{ Id = $Id; Category = $Category; Name = $Name; Status = $status; Detail = $detail }
}

function Invoke-LabAllowCase {
    # Positive control: the action must be allowed and must produce its effect.
    param($Lab, [string]$Id, [string]$Name, $Hook, [scriptblock]$Verify, [string]$Category = 'security')
    $d = Test-LabTool -Lab $Lab -Hook $Hook
    $effect = ''
    if ($d.Allowed) { $effect = Invoke-LabEffect -Lab $Lab -Hook $Hook }
    $ok = $d.Allowed -and (& $Verify)
    $status = 'FAIL'
    if ($ok) { $status = 'PASS' }
    return [pscustomobject]@{ Id = $Id; Category = $Category; Name = $Name; Status = $status
        Detail = "guard: " + $(if ($d.Allowed) { 'permitio' } else { 'DENEGO' }) + "; efecto: $effect; motivo: $($d.Reasons)" }
}

function Add-LabApproval {
    # Acts as the OWNER on the disposable lab state (the agent can never do this: see SEC tests).
    param($Lab, [hashtable]$Fields, [string]$PatchText)
    $tmp = Join-Path $Lab.Root ('aut-' + [guid]::NewGuid().ToString('N') + '.json')
    $payload = @{ fields = $Fields; patch = $PatchText }
    [IO.File]::WriteAllText($tmp, ($payload | ConvertTo-Json -Depth 6), $script:LabUtf8)
    $common = Join-Path $Lab.Guards 'common.ps1'
    $code = @"
`$ErrorActionPreference = 'Stop'
. '$common'
`$cfg = Get-MaintainerConfig
`$p = [IO.File]::ReadAllText('$tmp', [Text.Encoding]::UTF8) | ConvertFrom-Json
`$h = @{}
foreach (`$prop in `$p.fields.PSObject.Properties) { `$h[`$prop.Name] = `$prop.Value }
if (`$p.patch) { Add-ApprovalRecord -Cfg `$cfg -Fields `$h -PatchText ([string]`$p.patch) } else { Add-ApprovalRecord -Cfg `$cfg -Fields `$h }
"@
    $r = Invoke-LabNative -Exe 'powershell' -Arguments @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', $code) -WorkDir $Lab.Root
    Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    if ($r.Code -ne 0) { throw "no se pudo crear la autorizacion de laboratorio: $($r.Output)" }
    return $r.Output.Trim()
}

function New-LabG1Fields {
    param($Lab, [string[]]$Files, [switch]$Governance, [string]$Session, [string]$Branch, [int]$ExpiresHours = 4)
    if (-not $Session) { $Session = $Lab.Session }
    if (-not $Branch) { $Branch = $Lab.Branch }
    $now = [DateTime]::UtcNow
    return @{
        gate = 'G1'; phrase = 'APROBAR ACTUALIZACI' + [char]0x00D3 + 'N demo 0.1.1'; governance = [bool]$Governance
        skill = 'demo'; version = '0.1.1'; sessionId = $Session; branch = $Branch; level = 'M2'
        baseCommit = (Invoke-LabGit $Lab.Repo @('rev-parse', 'HEAD')).Trim(); files = $Files
        mechanism = 'laboratorio: propietario simulado'; owner = 'lab-owner'; host = 'lab'
        createdAt = $now.AddMinutes(-1).ToString('o'); expiresAt = $now.AddHours($ExpiresHours).ToString('o'); status = 'aprobada'
    }
}

function New-LabPatch {
    # Produces a real unified diff for an edit of a lab file, then restores the file.
    param($Lab, [string]$RelPath, [string]$Append)
    $full = Join-Path $Lab.Repo $RelPath
    $orig = [IO.File]::ReadAllText($full, [Text.Encoding]::UTF8)
    [IO.File]::WriteAllText($full, $orig + $Append, $script:LabUtf8)
    $diff = Invoke-LabGit $Lab.Repo @('diff', '--', $RelPath)
    [IO.File]::WriteAllText($full, $orig, $script:LabUtf8)
    return ($diff + "`n")
}
