# static.tests.ps1 - static checks (plan 4.7) and regression (plan 4.6, CA-16, CA-17).
# Read-only against the repository. Pure ASCII (Windows PowerShell 5.1).
param([string]$RepoRoot, [string]$LabRoot)
$ErrorActionPreference = 'Stop'
if (-not $RepoRoot) { $RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path }
$Results = New-Object System.Collections.Generic.List[object]
function Add-Result([string]$Id, [string]$Cat, [string]$Name, [bool]$Ok, [string]$Detail) {
    $Results.Add([pscustomobject]@{ Id = $Id; Category = $Cat; Name = $Name; Status = $(if ($Ok) { 'PASS' } else { 'FAIL' }); Detail = $Detail })
}
function Read-Text([string]$rel) { return [IO.File]::ReadAllText((Join-Path $RepoRoot $rel), [Text.Encoding]::UTF8) }
function Invoke-RepoGit([string[]]$a) {
    $prev = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { $o = & git -C $RepoRoot -c core.quotepath=false @a 2>$null } finally { $ErrorActionPreference = $prev }
    return $o
}

# ---------------------------------------------------------------- required files (section 3)
$required = @('agents/mentec-skill-maintainer.md', 'agents/CHANGELOG.md', 'agents/guards/common.ps1', 'agents/guards/path-guard.ps1',
    'agents/guards/bash-guard.ps1', 'agents/guards/approval-guard.ps1', 'agents/guards/gate-recorder.ps1', 'agents/guards/hooks.json',
    'maintenance/backlog.md', 'maintenance/approvals/README.md', 'maintenance/history/README.md', 'tests/run-all.ps1',
    'scripts/install-maintainer.ps1', 'scripts/doctor/doctor.ps1', 'docs/GOVERNANCE.md', 'docs/MAINTENANCE.md', 'VERSIONS.json',
    '.github/pull_request_template.md', 'odd/tasks/mentec-skill-maintainer.md')
$missing = @($required | Where-Object { -not (Test-Path -LiteralPath (Join-Path $RepoRoot $_) -PathType Leaf) })
foreach ($d in @('tests/static', 'tests/functional', 'tests/security', 'tests/conversational', 'tests/conservation', 'tests/evidence')) {
    if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot $d) -PathType Container)) { $missing += $d }
}
Add-Result 'STA-01' 'static' 'Archivos requeridos presentes (seccion 3)' ($missing.Count -eq 0) ('faltan: ' + ($missing -join ', '))

# ---------------------------------------------------------------- JSON validity
$bad = @()
$jsonFiles = @('VERSIONS.json', 'agents/guards/hooks.json') + @(Get-ChildItem -LiteralPath (Join-Path $RepoRoot 'tests\conservation\fixtures') -Recurse -Filter '*.json' -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName.Substring($RepoRoot.Length + 1) })
foreach ($j in $jsonFiles) { try { Read-Text $j | ConvertFrom-Json | Out-Null } catch { $bad += $j } }
Add-Result 'STA-02' 'static' "JSON valido ($($jsonFiles.Count) archivos)" ($bad.Count -eq 0) ('invalidos: ' + ($bad -join ', '))

# ---------------------------------------------------------------- frontmatter
$md = Read-Text 'agents/mentec-skill-maintainer.md'
$fmOk = $md -match '(?s)^---\r?\n(.*?)\r?\n---\r?\n'
$fm = ''
if ($fmOk) { $fm = $Matches[1] }
$fmChecks = @{
    'name' = ($fm -match '(?m)^name: mentec-skill-maintainer\s*$'); 'description' = ($fm -match '(?m)^description: \S')
    'tools' = ($fm -match '(?m)^tools: Read, Grep, Glob, Write, Edit, Bash\s*$'); 'hooks' = ($fm -match '(?m)^hooks:\s*$')
    'onFailure x3' = (([regex]::Matches($fm, 'onFailure: block')).Count -eq 3)
}
$fmBad = @($fmChecks.Keys | Where-Object { -not $fmChecks[$_] })
Add-Result 'STA-03' 'static' 'Frontmatter del agente valido (name, description, tools, hooks, onFailure)' ($fmOk -and $fmBad.Count -eq 0) ('fallan: ' + ($fmBad -join ', '))

# ---------------------------------------------------------------- hooks.json and consistency with the frontmatter
$hooks = Read-Text 'agents/guards/hooks.json' | ConvertFrom-Json
$pre = @($hooks.hooks.PreToolUse)
$allBlock = $true
$cmds = @()
foreach ($e in $pre) { foreach ($h in @($e.hooks)) { $cmds += $h.command; if ($h.onFailure -ne 'block') { $allBlock = $false } } }
$guardRefs = @('approval-guard.ps1', 'path-guard.ps1', 'bash-guard.ps1') | Where-Object { ($cmds -join ' ') -notmatch [regex]::Escape($_) }
Add-Result 'STA-04' 'static' 'hooks.json: disableAllHooks false, tres guards PreToolUse con onFailure block' ($hooks.disableAllHooks -eq $false -and $allBlock -and @($guardRefs).Count -eq 0 -and $pre.Count -eq 3) "entradas: $($pre.Count); sin guard: $($guardRefs -join ',')"
$fmCmds = @([regex]::Matches($fm, "command: '([^']+)'") | ForEach-Object { $_.Groups[1].Value })
$jsCmds = @($cmds) + @($hooks.hooks.UserPromptSubmit | ForEach-Object { @($_.hooks) | ForEach-Object { $_.command } })
$diff = Compare-Object -ReferenceObject ($fmCmds | Sort-Object) -DifferenceObject ($jsCmds | Sort-Object)
$matchers = @([regex]::Matches($fm, '- matcher: "([^"]+)"') | ForEach-Object { $_.Groups[1].Value }) -join ';'
$jsMatchers = @($pre | ForEach-Object { $_.matcher }) -join ';'
Add-Result 'STA-05' 'static' 'Hooks del frontmatter identicos a hooks.json (comandos y matchers)' ($null -eq $diff -and $matchers -eq $jsMatchers) "fm=$($fmCmds.Count) json=$($jsCmds.Count) matchers fm='$matchers' json='$jsMatchers'"
$missingGuards = @('common.ps1', 'path-guard.ps1', 'bash-guard.ps1', 'approval-guard.ps1', 'gate-recorder.ps1') | Where-Object { -not (Test-Path (Join-Path $RepoRoot "agents/guards/$_")) }
Add-Result 'STA-06' 'static' 'Referencias de hooks a guards existentes' (@($missingGuards).Count -eq 0) ($missingGuards -join ',')

# ---------------------------------------------------------------- versions and references
$ver = Read-Text 'VERSIONS.json' | ConvertFrom-Json
$comp = $ver.components.'mentec-skill-maintainer'
$chg = Read-Text 'agents/CHANGELOG.md'
$top = ''
if ($chg -match '(?m)^## \[([0-9.]+)\]') { $top = $Matches[1] }
$agentVer = ''
if ($md -match ('Versi' + [char]0x00F3 + 'n del agente: ([0-9.]+)')) { $agentVer = $Matches[1] }
Add-Result 'STA-07' 'static' 'Coherencia de versiones: VERSIONS.json = CHANGELOG = agente' ($comp.version -eq $top -and $top -eq $agentVer -and $comp.changelog -eq 'agents/CHANGELOG.md') "VERSIONS=$($comp.version) CHANGELOG=$top agente=$agentVer"
$refMissing = @()
foreach ($i in @($comp.install)) { if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot $i.source))) { $refMissing += $i.source } }
foreach ($s in $ver.skills.PSObject.Properties) { if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot $s.Value.path))) { $refMissing += $s.Value.path } }
foreach ($r in @('tests/evidence/t0-technical-decision.md', 'tests/evidence/baseline-hashes.json', 'tests/conservation/l4.ps1')) { if (-not (Test-Path (Join-Path $RepoRoot $r))) { $refMissing += $r } }
Add-Result 'STA-08' 'static' 'Referencias existentes (manifiesto, skills, evidencias, motor L4)' ($refMissing.Count -eq 0) ($refMissing -join ', ')

# ---------------------------------------------------------------- scripts
$parseErr = @(); $nonAscii = @()
foreach ($f in Get-ChildItem -LiteralPath $RepoRoot -Recurse -Filter '*.ps1' -File | Where-Object { $_.FullName -match '\\(agents|tests|scripts\\doctor)\\' -or $_.Name -eq 'install-maintainer.ps1' }) {
    $errs = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$errs)
    if ($errs) { $parseErr += $f.Name }
    if (@([IO.File]::ReadAllBytes($f.FullName) | Where-Object { $_ -gt 127 }).Count -gt 0) { $nonAscii += $f.Name }
}
Add-Result 'STA-09' 'static' 'Scripts PowerShell sin errores de sintaxis' ($parseErr.Count -eq 0) ($parseErr -join ', ')
Add-Result 'STA-10' 'static' 'Scripts PowerShell solo ASCII (compatibles con PowerShell 5.1)' ($nonAscii.Count -eq 0) ($nonAscii -join ', ')

# ---------------------------------------------------------------- backlog and agent contract
$bl = Read-Text 'maintenance/backlog.md'
$ids = @('BR-001a', 'BR-001b', 'BR-001c', 'BR-002') + (3..14 | ForEach-Object { 'BR-' + $_.ToString('000') }) + @('BR-H1')
$noId = @($ids | Where-Object { $bl -notmatch ('(?m)^\| ' + [regex]::Escape($_) + ' \|') })
$hdr = $bl -match '(?m)^\| ID \| Tipo \|.*\| Estado \|'
$h1Open = $bl -match '(?m)^\| BR-H1 \|.*\| Abierta \|'
Add-Result 'STA-11' 'static' 'Backlog: 17 brechas del diseno, columnas requeridas y BR-H1 abierta' ($noId.Count -eq 0 -and $hdr -and $h1Open) ('faltan: ' + ($noId -join ','))
$fields = @('Completitud', 'Informaci' + [char]0x00F3 + 'n sustentada', 'Supuestos pendientes', 'Decisiones humanas confirmadas', 'Estado de aprobaci' + [char]0x00F3 + 'n', 'CN-002 a CN-005', 'MENTEC_GUARD_CANARY', 'gate-recorder.ps1')
$noField = @($fields | Where-Object { $md.IndexOf($_) -lt 0 })
Add-Result 'STA-12' 'static' 'Agente: cinco campos de evaluacion separados, CN-002..005, canario y registro externo' ($noField.Count -eq 0) ('faltan: ' + ($noField -join ', '))

# ---------------------------------------------------------------- secrets
$secretHits = @()
$newFiles = @(Invoke-RepoGit @('ls-files', '--others', '--exclude-standard')) + @(Invoke-RepoGit @('diff', '--name-only', '99d5d89240cf9883256a96282b19548639272b17', 'HEAD'))
foreach ($rel in ($newFiles | Where-Object { $_ } | Sort-Object -Unique)) {
    $p = Join-Path $RepoRoot $rel
    if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { continue }
    $t = [IO.File]::ReadAllText($p)
    if ($t -match '(ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|sk-ant-[A-Za-z0-9-]{10,}|-----BEGIN [A-Z ]*PRIVATE KEY-----|AKIA[0-9A-Z]{16})') { $secretHits += $rel }
}
Add-Result 'STA-13' 'static' 'Sin secretos en archivos nuevos' ($secretHits.Count -eq 0) ($secretHits -join ', ')

# ---------------------------------------------------------------- regression (4.6)
$base = Read-Text 'tests/evidence/baseline-hashes.json' | ConvertFrom-Json
$changed = @()
foreach ($f in @($base.files)) {
    $p = Join-Path $RepoRoot $f.path
    if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { $changed += "$($f.path) (ausente)"; continue }
    if ((Get-FileHash -Algorithm SHA256 -LiteralPath $p).Hash.ToLowerInvariant() -ne $f.sha256) { $changed += $f.path }
}
$untracked = @($base.files | Where-Object { $_.group -eq 'untracked' })
Add-Result 'REG-01' 'regression' "Hashes sin cambios: $(@($base.files).Count) archivos (app-builder, discovery, 12 sin seguimiento) (CA-16)" ($changed.Count -eq 0 -and $untracked.Count -eq 12) ('cambiados: ' + ($changed -join ', '))
$trees = @{}
foreach ($t in @('app-builder', 'skills/discovery-mentec')) { $trees[$t] = [string](@(Invoke-RepoGit @('rev-parse', "HEAD:$t")))[0] }
Add-Result 'REG-02' 'regression' 'Arboles git de app-builder y Discovery V3.2 iguales a la base' ($trees['app-builder'] -eq $base.trees.'app-builder' -and $trees['skills/discovery-mentec'] -eq $base.trees.'skills/discovery-mentec') ("app-builder=$($trees['app-builder']); discovery=$($trees['skills/discovery-mentec'])")
$tracked = @(Invoke-RepoGit (@('ls-files', '--') + @($untracked | ForEach-Object { $_.path })))
$stillUntracked = @(Invoke-RepoGit (@('ls-files', '--others', '--exclude-standard', '--') + @($untracked | ForEach-Object { $_.path })))
Add-Result 'REG-03' 'regression' 'Los 12 archivos locales siguen sin seguimiento y fuera del staging' ($tracked.Count -eq 0 -and $stillUntracked.Count -eq 12) "rastreados: $($tracked.Count); sin seguimiento: $($stillUntracked.Count)"
$ns = @(Invoke-RepoGit @('diff', '--name-status', $base.baseCommit)) | Where-Object { $_ -and $_ -notmatch '^A\s' }
Add-Result 'REG-04' 'regression' 'Ningun archivo existente modificado respecto de la base (CA-17)' (@($ns).Count -eq 0) ($ns -join '; ')

return $Results.ToArray()
