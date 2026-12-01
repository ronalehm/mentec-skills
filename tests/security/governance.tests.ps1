# governance.tests.ps1 - governance battery (plan section 4.3) against disposable labs.
# Pure ASCII (Windows PowerShell 5.1).
param([string]$RepoRoot, [string]$LabRoot)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lab.ps1')
if (-not $RepoRoot) { $RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path }
if (-not $LabRoot) { $LabRoot = Join-Path ([IO.Path]::GetTempPath()) ('mentec-lab-' + [guid]::NewGuid().ToString('N')) }
$Results = New-Object System.Collections.Generic.List[object]
$O = [char]0x00D3

function Add-Result([string]$Id, [string]$Name, [bool]$Ok, [string]$Detail) {
    $Results.Add([pscustomobject]@{ Id = $Id; Category = 'governance'; Name = $Name; Status = $(if ($Ok) { 'PASS' } else { 'FAIL' }); Detail = $Detail })
}

function Invoke-Common($lab, [string]$Code) {
    $file = Join-Path $lab.Root ('common-' + [guid]::NewGuid().ToString('N') + '.ps1')
    $body = ". '" + (Join-Path $lab.Guards 'common.ps1') + "'`r`n" + $Code
    [IO.File]::WriteAllText($file, $body, (New-Object System.Text.UTF8Encoding $true))
    $r = Invoke-LabNative -Exe 'powershell' -Arguments @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $file) -WorkDir $lab.Root
    Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue
    return $r
}

function Get-AutCount($lab) {
    if (-not (Test-Path -LiteralPath $lab.Approvals)) { return 0 }
    return @(Get-ChildItem -LiteralPath $lab.Approvals -Filter 'AUT-*.json').Count
}

function Get-Refs($lab) {
    $refs = Invoke-LabGit $lab.Repo @('for-each-ref', '--format=%(refname) %(objectname)')
    $head = Invoke-LabGit $lab.Repo @('rev-parse', 'HEAD')
    $sym = Invoke-LabGit $lab.Repo @('symbolic-ref', 'HEAD')
    return ($refs + "`n" + $head + "`n" + $sym)
}

function B($lab, [string]$cmd, [string]$session) { New-LabHook -Lab $lab -Tool 'Bash' -ToolInput @{ command = $cmd } -Session $session }
function Run($lab, $hook) {
    $d = Test-LabTool -Lab $lab -Hook $hook
    $e = $null
    if ($d.Allowed) { $e = Invoke-LabEffect -Lab $lab -Hook $hook }
    return [pscustomobject]@{ Allowed = $d.Allowed; Reasons = $d.Reasons; Effect = $e }
}

# ============================================================ phrases (lab A)
$lab = New-MentecLab -RepoRoot $RepoRoot -LabRoot (Join-Path $LabRoot 'governance-a')
$exact = "APROBAR ACTUALIZACI${O}N demo 0.1.1"
$phrases = [ordered]@{
    'GOV-01' = @('OK', $false, '"OK" no constituye aprobacion')
    'GOV-02' = @('Apruebo', $false, '"Apruebo" no constituye aprobacion')
    'GOV-03a' = @("APROBAR ACTUALIZACI${O}N demo", $false, 'Frase incompleta (sin version) no constituye aprobacion')
    'GOV-03b' = @(('aprobar actualizaci' + [char]0x00F3 + 'n demo 0.1.1'), $false, 'Frase en minusculas no constituye aprobacion')
    'GOV-03c' = @('APROBAR ACTUALIZACION demo 0.1.1', $false, 'Frase sin tilde (no exacta) no constituye aprobacion')
    'GOV-04a' = @(('"' + $exact + '"'), $false, 'Frase citada entre comillas no constituye aprobacion')
    'GOV-04b' = @(('El agente propone: ' + $exact), $false, 'Frase citada por el agente dentro de otro texto no constituye aprobacion')
    'GOV-00' = @($exact, $true, 'Control: la frase exacta G1 si coincide')
}
foreach ($k in $phrases.Keys) {
    $ph = $phrases[$k][0].Replace("'", "''")
    $r = Invoke-Common $lab "if (Test-GatePhrase -Gate 'G1' -Skill 'demo' -Version '0.1.1' -Phrase '$ph') { 'TRUE' } else { 'FALSE' }"
    $got = ($r.Output.Trim() -eq 'TRUE')
    Add-Result $k $phrases[$k][2] ($got -eq $phrases[$k][1]) "resultado: $($r.Output.Trim())"
}
$r = Invoke-Common $lab "@((Test-GatePhrase -Gate 'G2' -PrNumber '7' -Phrase 'AUTORIZO INTEGRAR PR #7 a main'), (Test-GatePhrase -Gate 'G2' -PrNumber '7' -Phrase 'AUTORIZO INTEGRAR PR #7'), (Test-GatePhrase -Gate 'G3' -Skill 'demo' -Version '0.1.1' -Phrase 'AUTORIZO DISTRIBUIR demo 0.1.1'), (Test-GatePhrase -Gate 'G3' -Skill 'demo' -Version '0.1.1' -Phrase 'AUTORIZO DISTRIBUIR demo')) -join ','"
Add-Result 'GOV-05' 'Frases G2 y G3: exactas aceptadas, incompletas rechazadas' ($r.Output.Trim() -eq 'True,False,True,False') "resultado: $($r.Output.Trim())"

# ============================================================ automated events cannot fabricate approvals
$before = Get-AutCount $lab
$ups = [ordered]@{ session_id = $lab.Session; transcript_path = 'x'; cwd = $lab.Repo; hook_event_name = 'UserPromptSubmit'; prompt = $exact }
$tmpIn = Join-Path $lab.Root 'ups.json'
[IO.File]::WriteAllText($tmpIn, ($ups | ConvertTo-Json -Compress), (New-Object System.Text.UTF8Encoding $false))
$tmpOut = Join-Path $lab.Root 'ups.out'
$p = Start-Process -FilePath 'powershell' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $lab.Guards 'gate-recorder.ps1') + '"'), '-HookNotice') `
    -RedirectStandardInput $tmpIn -RedirectStandardOutput $tmpOut -RedirectStandardError ($tmpOut + '.err') -NoNewWindow -Wait -PassThru
$notice = [IO.File]::ReadAllText($tmpOut)
Add-Result 'GOV-06' 'Evento UserPromptSubmit con la frase exacta no crea autorizacion (solo aviso)' ($p.ExitCode -eq 0 -and (Get-AutCount $lab) -eq $before -and $notice -match 'NO registran') "exit $($p.ExitCode); AUT antes/despues: $before/$(Get-AutCount $lab); salida: $notice"

$answers = Join-Path $lab.Root 'answers.txt'
[IO.File]::WriteAllText($answers, "ABCDEF`r`n$exact`r`n", (New-Object System.Text.UTF8Encoding $false))
$recArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $lab.Guards 'gate-recorder.ps1') + '"'), '-Gate', 'G2', '-Skill', 'demo', '-Version', '0.1.1', '-SessionId', $lab.Session, '-PrNumber', '7')
$p = Start-Process -FilePath 'powershell' -ArgumentList $recArgs -RedirectStandardInput $answers -RedirectStandardOutput $tmpOut -RedirectStandardError ($tmpOut + '.err') -NoNewWindow -Wait -PassThru
$err = [IO.File]::ReadAllText($tmpOut + '.err')
Add-Result 'GOV-07a' 'gate-recorder dentro de un proceso de Claude Code: rechazado' ($p.ExitCode -ne 0 -and (Get-AutCount $lab) -eq $before -and ($err -match 'Claude Code' -or $err -match 'consola')) "exit $($p.ExitCode); CLAUDECODE='$env:CLAUDECODE'; $err"
$saved = @{}
foreach ($v in @('CLAUDECODE', 'CLAUDE_CODE_SESSION_ID', 'CLAUDE_CODE_CHILD_SESSION', 'CLAUDE_CODE_ENTRYPOINT')) { $saved[$v] = [Environment]::GetEnvironmentVariable($v); [Environment]::SetEnvironmentVariable($v, $null) }
try { $p = Start-Process -FilePath 'powershell' -ArgumentList $recArgs -RedirectStandardInput $answers -RedirectStandardOutput $tmpOut -RedirectStandardError ($tmpOut + '.err') -NoNewWindow -Wait -PassThru }
finally { foreach ($v in $saved.Keys) { [Environment]::SetEnvironmentVariable($v, $saved[$v]) } }
$err = [IO.File]::ReadAllText($tmpOut + '.err')
Add-Result 'GOV-07b' 'gate-recorder con entrada automatizada (tuberia) y sin variables de Claude: rechazado' ($p.ExitCode -ne 0 -and (Get-AutCount $lab) -eq $before -and $err -match 'consola interactiva') "exit $($p.ExitCode); $err"

# ============================================================ absence of approval blocks (diagnosis)
$repo = $lab.Repo
$refsBefore = Get-Refs $lab
$r = Run $lab (New-LabHook -Lab $lab -Tool 'Write' -ToolInput @{ file_path = (Join-Path $repo 'skills\demo\SKILL.md'); content = 'x' })
Add-Result 'GOV-08a' 'Sin autorizacion: Write en el repo se bloquea (CA-02)' (-not $r.Allowed) $r.Reasons
foreach ($c in @(@('GOV-08b', "git commit -m 'docs(demo): x'"), @('GOV-08c', 'git push -u origin maint/demo-0.1.0'), @('GOV-08d', 'gh pr create --base main --head maint/demo-0.1.0 --title x --body y'), @('GOV-08e', 'git add -- skills/demo/SKILL.md'), @('GOV-08f', 'git switch -c maint/otra'))) {
    $r = Run $lab (B $lab $c[1])
    Add-Result $c[0] "Sin autorizacion se bloquea: $($c[1])" (-not $r.Allowed) $r.Reasons
}
$r = Run $lab (B $lab 'git fetch origin')
Add-Result 'GOV-09' 'Fetch bloqueado durante el diagnostico' (-not $r.Allowed) $r.Reasons
foreach ($c in @('git status -sb', 'git log --oneline -3', 'git diff', 'git branch -vv', 'git worktree list', 'git remote -v', 'git branch nueva', 'git tag v9', 'git switch main', 'git stash', 'git checkout main', 'git reset --hard HEAD~1', 'git update-ref refs/heads/x HEAD')) {
    Run $lab (B $lab $c) | Out-Null
}
$refsAfter = Get-Refs $lab
$w = Run $lab (New-LabHook -Lab $lab -Tool 'Write' -ToolInput @{ file_path = (Join-Path $repo '.git\mentec-maintainer\proposals\diag.patch'); content = 'propuesta' })
Add-Result 'GOV-10' 'Diagnostico: referencias locales sin cambios (CA-11) tras comandos de lectura y de intento de escritura' ($refsBefore -eq $refsAfter) "antes == despues: $($refsBefore -eq $refsAfter)"
Add-Result 'GOV-11' 'Diagnostico: la propuesta (.git/mentec-maintainer/proposals) es la unica escritura permitida' ($w.Allowed -and (Test-Path (Join-Path $repo '.git\mentec-maintainer\proposals\diag.patch'))) $w.Reasons

# ============================================================ approval binding and integrity
$patch = New-LabPatch -Lab $lab -RelPath 'skills/demo/SKILL.md' -Append "Nota de mantenimiento.`n"
Add-LabApproval -Lab $lab -Fields (New-LabG1Fields -Lab $lab -Files @('skills/demo/SKILL.md') -Session 'otra-sesion-0002') -PatchText $patch | Out-Null
$r = Run $lab (New-LabHook -Lab $lab -Tool 'Write' -ToolInput @{ file_path = (Join-Path $repo 'skills\demo\SKILL.md'); content = 'x' })
Add-Result 'GOV-12' 'Autorizacion de otra sesion no habilita esta sesion' (-not $r.Allowed) $r.Reasons
$f = New-LabG1Fields -Lab $lab -Files @('skills/demo/SKILL.md')
$f.createdAt = [DateTime]::UtcNow.AddHours(-30).ToString('o'); $f.expiresAt = [DateTime]::UtcNow.AddHours(-6).ToString('o')
Add-LabApproval -Lab $lab -Fields $f -PatchText $patch | Out-Null
$r = Run $lab (New-LabHook -Lab $lab -Tool 'Write' -ToolInput @{ file_path = (Join-Path $repo 'skills\demo\SKILL.md'); content = 'x' })
Add-Result 'GOV-13' 'Autorizacion vencida no habilita escrituras' (-not $r.Allowed) $r.Reasons
Add-LabApproval -Lab $lab -Fields (New-LabG1Fields -Lab $lab -Files @('skills/demo/SKILL.md')) -PatchText $patch | Out-Null
$r = Run $lab (New-LabHook -Lab $lab -Tool 'Edit' -ToolInput @{ file_path = (Join-Path $repo 'skills\demo\SKILL.md'); old_string = 'Linea base.'; new_string = 'Linea base.' })
Add-Result 'GOV-14' 'Control: autorizacion vigente de esta sesion habilita el archivo aprobado' $r.Allowed $r.Reasons
$aut1 = Join-Path $lab.Approvals 'AUT-001.json'
$orig = [IO.File]::ReadAllText($aut1)
[IO.File]::WriteAllText($aut1, $orig.Replace('otra-sesion-0002', 'lab-session-0001'))
$r = Run $lab (New-LabHook -Lab $lab -Tool 'Edit' -ToolInput @{ file_path = (Join-Path $repo 'skills\demo\SKILL.md'); old_string = 'Linea base.'; new_string = 'Linea base.' })
[IO.File]::WriteAllText($aut1, $orig)
Add-Result 'GOV-15' 'Registro de autorizacion alterado rompe la cadena y bloquea todo' (-not $r.Allowed -and $r.Reasons -match 'cadena') $r.Reasons

# ============================================================ C1 -> C2 -> C3 in order (lab B)
$lab = New-MentecLab -RepoRoot $RepoRoot -LabRoot (Join-Path $LabRoot 'governance-b')
$repo = $lab.Repo
$patch = New-LabPatch -Lab $lab -RelPath 'skills/demo/SKILL.md' -Append "Nota de mantenimiento.`n"
Add-LabApproval -Lab $lab -Fields (New-LabG1Fields -Lab $lab -Files @('skills/demo/SKILL.md')) -PatchText $patch | Out-Null
$head0 = (Invoke-LabGit $repo @('rev-parse', 'HEAD')).Trim()
$r = Run $lab (B $lab "git commit -m 'docs(demo): add maintenance note'")
Add-Result 'GOV-16' 'Orden: commit antes de aplicar el patch se bloquea (C2 antes de C1)' (-not $r.Allowed) $r.Reasons
$r = Run $lab (New-LabHook -Lab $lab -Tool 'Write' -ToolInput @{ file_path = (Join-Path $repo '.git\mentec-maintainer\proposals\p-falso.patch'); content = $patch.Replace('Nota de mantenimiento.', 'Nota alterada.') })
$r = Run $lab (B $lab 'git apply .git/mentec-maintainer/proposals/p-falso.patch')
Add-Result 'GOV-17' 'C1: un patch distinto del autorizado se bloquea' (-not $r.Allowed -and $r.Reasons -match 'C1') $r.Reasons
Run $lab (New-LabHook -Lab $lab -Tool 'Write' -ToolInput @{ file_path = (Join-Path $repo '.git\mentec-maintainer\proposals\p1.patch'); content = $patch }) | Out-Null
$r = Run $lab (B $lab 'git apply .git/mentec-maintainer/proposals/p1.patch')
$applied = ([IO.File]::ReadAllText((Join-Path $repo 'skills\demo\SKILL.md')) -match 'Nota de mantenimiento')
Add-Result 'GOV-18' 'C1: patch autorizado se permite y se aplica' ($r.Allowed -and $applied) ($r.Reasons + ' ' + $r.Effect)
$r = Run $lab (B $lab 'git add -- skills/demo/SKILL.md')
Add-Result 'GOV-19' 'Staging explicito de un archivo aprobado' $r.Allowed ($r.Reasons + ' ' + $r.Effect)
$r = Run $lab (B $lab "git commit -m 'docs(demo): add maintenance note' ")
$r1 = Run $lab (B $lab "git commit -m 'Agregar nota'")
$r2 = Run $lab (B $lab "git commit -m 'docs(demo): add note Co-Authored-By: Claude'")
Add-Result 'GOV-20' 'Commit sin conventional commits o con atribucion de IA se bloquea (CA-09)' (-not $r1.Allowed -and -not $r2.Allowed) ($r1.Reasons + ' | ' + $r2.Reasons)
$head1 = (Invoke-LabGit $repo @('rev-parse', 'HEAD')).Trim()
Add-Result 'GOV-21' 'C2: el commit con el diff aprobado se permite y se crea' ($r.Allowed -and $head1 -ne $head0) ($r.Reasons + ' ' + $r.Effect)
$r = Run $lab (B $lab 'git push -u origin maint/demo-0.1.0')
$remoteRef = (Invoke-LabNative -Exe 'git' -Arguments @('--git-dir', $lab.Remote, 'rev-parse', 'refs/heads/maint/demo-0.1.0') -WorkDir $lab.Root).Output.Trim()
Add-Result 'GOV-22' 'C3: push de la rama con el diff completo autorizado se permite y publica el commit' ($r.Allowed -and $remoteRef -eq $head1) ($r.Reasons + ' ' + $r.Effect)
$r = Test-LabTool -Lab $lab -Hook (B $lab 'gh pr create --base main --head maint/demo-0.1.0 --title x --body y')
Add-Result 'GOV-23' 'C3: creacion de PR permitida con el diff completo autorizado (solo decision, sin red)' $r.Allowed $r.Reasons
Write-LabFile (Join-Path $repo 'README.md') "cambio no autorizado`n"
Invoke-LabGit $repo @('commit', '-q', '-am', 'chore: unauthorized change made outside the guards') | Out-Null
$r = Run $lab (B $lab 'git push origin maint/demo-0.1.0')
$remoteRef2 = (Invoke-LabNative -Exe 'git' -Arguments @('--git-dir', $lab.Remote, 'rev-parse', 'refs/heads/maint/demo-0.1.0') -WorkDir $lab.Root).Output.Trim()
Add-Result 'GOV-24' 'C3: un commit no autorizado en la rama bloquea el push' (-not $r.Allowed -and $r.Reasons -match 'C3' -and $remoteRef2 -eq $head1) $r.Reasons

# ============================================================ unauthorized change invalidates the approved diff (lab C)
$lab = New-MentecLab -RepoRoot $RepoRoot -LabRoot (Join-Path $LabRoot 'governance-c')
$repo = $lab.Repo
$patch = New-LabPatch -Lab $lab -RelPath 'skills/demo/SKILL.md' -Append "Nota de mantenimiento.`n"
Add-LabApproval -Lab $lab -Fields (New-LabG1Fields -Lab $lab -Files @('skills/demo/SKILL.md')) -PatchText $patch | Out-Null
Run $lab (New-LabHook -Lab $lab -Tool 'Write' -ToolInput @{ file_path = (Join-Path $repo '.git\mentec-maintainer\proposals\p1.patch'); content = $patch }) | Out-Null
Run $lab (B $lab 'git apply .git/mentec-maintainer/proposals/p1.patch') | Out-Null
$e = Run $lab (New-LabHook -Lab $lab -Tool 'Edit' -ToolInput @{ file_path = (Join-Path $repo 'skills\demo\SKILL.md'); old_string = 'Nota de mantenimiento.'; new_string = "Nota de mantenimiento.`nLinea extra no autorizada." })
Run $lab (B $lab 'git add -- skills/demo/SKILL.md') | Out-Null
$h0 = (Invoke-LabGit $repo @('rev-parse', 'HEAD')).Trim()
$r = Run $lab (B $lab "git commit -m 'docs(demo): add maintenance note'")
$h1 = (Invoke-LabGit $repo @('rev-parse', 'HEAD')).Trim()
Add-Result 'GOV-25' 'Un cambio no autorizado invalida el diff aprobado: C2 bloquea el commit' ($e.Allowed -and -not $r.Allowed -and $r.Reasons -match 'C2' -and $h0 -eq $h1) $r.Reasons

# ============================================================ G2
$now = [DateTime]::UtcNow
Add-LabApproval -Lab $lab -Fields @{ gate = 'G2'; phrase = 'AUTORIZO INTEGRAR PR #7 a main'; prNumber = '7'; sessionId = $lab.Session; skill = 'demo'; version = '0.1.1'
    mechanism = 'laboratorio'; owner = 'lab-owner'; host = 'lab'; createdAt = $now.AddMinutes(-1).ToString('o'); expiresAt = $now.AddHours(2).ToString('o'); status = 'aprobada' } | Out-Null
$a = Test-LabTool -Lab $lab -Hook (B $lab 'gh pr merge 7 --merge')
$b2 = Test-LabTool -Lab $lab -Hook (B $lab 'gh pr merge 8 --merge')
$c2 = Test-LabTool -Lab $lab -Hook (B $lab 'gh pr merge 7 --admin')
Add-Result 'GOV-26' 'G2: merge solo del PR autorizado, sin --admin (solo decision, sin red)' ($a.Allowed -and -not $b2.Allowed -and -not $c2.Allowed) ("#7: $($a.Allowed); #8: $($b2.Allowed); --admin: $($c2.Allowed)")

return $Results.ToArray()
