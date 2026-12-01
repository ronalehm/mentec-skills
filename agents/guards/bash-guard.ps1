# bash-guard.ps1 - PreToolUse guard for the Bash tool.
#
# Strict allowlist. A command is one simple invocation: shell metacharacters (redirections, pipes,
# chaining, substitutions, globs, variables, escapes) are rejected before any matching, so indirect
# execution (cmd /c, interpreters, Set-Content, $HOME expansion, cd) is impossible by construction.
#
# Phases:
#   diagnostico   (no current G1 approval)  read-only git/gh/ls; no fetch, no ref changes.
#   implementacion (current G1 approval)     + switch maint/*, git add -- <approved paths>,
#                                            git apply (C1), git commit (C2), fetch, push and
#                                            gh pr create (C3), the test runner.
#   gh pr merge requires a current G2 approval for that PR. Installation (G3) is never run by the agent.
# Fail-closed: any error denies. Pure ASCII file (Windows PowerShell 5.1).

function Split-CommandLine {
    param([string]$Command)
    if ($Command -match "[`r`n]") { throw 'comandos multilinea no permitidos' }
    foreach ($c in @('$', '`', '\', '!')) {
        if ($Command.Contains($c)) { throw "caracter no permitido en el comando: '$c'" }
    }
    $tokens = New-Object System.Collections.Generic.List[string]
    $sb = New-Object System.Text.StringBuilder
    $inToken = $false
    $quote = [char]0
    foreach ($ch in $Command.ToCharArray()) {
        if ($quote -ne [char]0) {
            if ($ch -eq $quote) { $quote = [char]0 } else { [void]$sb.Append($ch) }
            continue
        }
        if ($ch -eq "'" -or $ch -eq '"') { $quote = $ch; $inToken = $true; continue }
        if ($ch -eq ' ' -or $ch -eq "`t") {
            if ($inToken) { $tokens.Add($sb.ToString()); [void]$sb.Clear(); $inToken = $false }
            continue
        }
        if (';&|<>(){}*?[]~#'.IndexOf($ch) -ge 0) { throw "metacaracter de shell no permitido: '$ch'" }
        [void]$sb.Append($ch); $inToken = $true
    }
    if ($quote -ne [char]0) { throw 'comillas sin cerrar' }
    if ($inToken) { $tokens.Add($sb.ToString()) }
    if ($tokens.Count -eq 0) { throw 'comando vacio' }
    return , $tokens.ToArray()
}

function Test-OnlyAllowedFlags {
    param([string[]]$Values, [string[]]$Allowed)
    foreach ($a in $Values) { if ($Allowed -notcontains $a) { return $false } }
    return $true
}

$script:ForbiddenGitArgs = '^(--output|--ext-diff|--no-index|--exec|--upload-pack|--receive-pack|-O|--open-files-in-pager|--git-dir|--work-tree|--config-env|--paginate|--namespace)'

function Get-BashDecision {
    # Returns @{ Allowed = bool; Reason = string; Needs = 'none'|'aut'|'C1'|'C2'|'C3'|'G2'|'tests'; Extra = ... }
    param([string[]]$T, $Ctx)
    $deny = { param($r) return @{ Allowed = $false; Reason = $r } }
    $ok = { param($needs, $extra) return @{ Allowed = $true; Needs = $needs; Extra = $extra } }
    $cmd = $T[0]
    $rest = @()
    if ($T.Count -gt 1) { $rest = $T[1..($T.Count - 1)] }

    if ($cmd -eq 'pwd' -and $T.Count -eq 1) { return & $ok 'none' $null }
    if ($cmd -eq 'ls') { return & $ok 'none' $null }
    if ($cmd -eq 'sha256sum' -and -not ($rest -contains '-c') -and -not ($rest -contains '--check')) { return & $ok 'none' $null }

    if ($cmd -eq 'git') {
        if ($T.Count -lt 2) { return & $deny 'git sin subcomando' }
        $sub = $T[1]
        if ($sub.StartsWith('-')) { return & $deny "opciones globales de git no permitidas (por ejemplo -C, -c): '$sub'" }
        $args2 = @()
        if ($T.Count -gt 2) { $args2 = $T[2..($T.Count - 1)] }
        foreach ($a in $args2) { if ($a -match $script:ForbiddenGitArgs) { return & $deny "argumento de git no permitido: '$a'" } }
        switch ($sub) {
            { @('status', 'log', 'diff', 'show', 'rev-parse', 'rev-list', 'ls-files', 'ls-tree', 'cat-file',
                'for-each-ref', 'merge-base', 'describe', 'shortlog') -contains $_ } { return & $ok 'none' $null }
            'worktree' { if ($args2.Count -ge 1 -and $args2[0] -eq 'list') { return & $ok 'none' $null }; return & $deny 'solo git worktree list' }
            'remote' { if (Test-OnlyAllowedFlags $args2 @('-v', '--verbose')) { return & $ok 'none' $null }; return & $deny 'solo git remote -v' }
            'branch' {
                if (Test-OnlyAllowedFlags $args2 @('--show-current', '-v', '-vv', '-a', '-r', '--list', '--all', '--remotes')) { return & $ok 'none' $null }
                return & $deny 'git branch solo para listar (crear, borrar o mover ramas no esta permitido)'
            }
            'tag' { if ($args2.Count -ge 1 -and @('-l', '--list') -contains $args2[0]) { return & $ok 'none' $null }; return & $deny 'git tag solo para listar' }
            'config' {
                if ($args2.Count -eq 2 -and @('--get', '--get-all') -contains $args2[0]) { return & $ok 'none' $null }
                if ($args2.Count -eq 1 -and @('--list', '-l') -contains $args2[0]) { return & $ok 'none' $null }
                return & $deny 'git config solo para lectura (--get, --list)'
            }
            'symbolic-ref' { if (Test-OnlyAllowedFlags $args2 @('--short', '-q', 'HEAD')) { return & $ok 'none' $null }; return & $deny 'symbolic-ref solo para lectura' }
            'fetch' {
                if ($args2.Count -eq 1 -and $args2[0] -eq 'origin') { return & $ok 'aut' $null }
                return & $deny 'solo se permite "git fetch origin", y unicamente en implementacion'
            }
            'switch' {
                if ($args2.Count -eq 1 -and (Test-MaintBranchName $args2[0])) { return & $ok 'aut' @{ Branch = $args2[0] } }
                if ($args2.Count -eq 2 -and $args2[0] -eq '-c' -and (Test-MaintBranchName $args2[1])) { return & $ok 'aut' @{ Branch = $args2[1] } }
                return & $deny 'git switch solo hacia ramas maint/*'
            }
            'add' {
                if ($args2.Count -lt 2 -or $args2[0] -ne '--') { return & $deny 'staging solo con rutas explicitas: git add -- <rutas>' }
                return & $ok 'aut' @{ Paths = @($args2[1..($args2.Count - 1)]) }
            }
            'apply' {
                if ($args2.Count -eq 1) { return & $ok 'C1' @{ Patch = $args2[0]; CheckOnly = $false } }
                if ($args2.Count -eq 2 -and $args2[0] -eq '--check') { return & $ok 'C1' @{ Patch = $args2[1]; CheckOnly = $true } }
                return & $deny 'solo git apply <patch> o git apply --check <patch>'
            }
            'commit' {
                if ($args2.Count -eq 2 -and $args2[0] -eq '-m') { return & $ok 'C2' @{ Message = $args2[1] } }
                return & $deny "solo git commit -m '<mensaje>'"
            }
            'push' {
                $b = $null
                if ($args2.Count -eq 2 -and $args2[0] -eq 'origin') { $b = $args2[1] }
                elseif ($args2.Count -eq 3 -and @('-u', '--set-upstream') -contains $args2[0] -and $args2[1] -eq 'origin') { $b = $args2[2] }
                if ($null -eq $b -or -not (Test-MaintBranchName $b)) { return & $deny 'push solo de la rama maint/* actual hacia origin, sin force ni refspecs' }
                return & $ok 'C3' @{ Branch = $b }
            }
            default { return & $deny "subcomando de git no permitido: '$sub'" }
        }
    }

    if ($cmd -eq 'gh') {
        if ($T.Count -ge 3 -and $T[1] -eq 'auth' -and $T[2] -eq 'status' -and $T.Count -eq 3) { return & $ok 'none' $null }
        if ($T.Count -ge 3 -and $T[1] -eq 'pr' -and @('view', 'list', 'status', 'checks', 'diff') -contains $T[2]) {
            foreach ($a in $T) { if (@('--web', '-w') -contains $a) { return & $deny 'gh --web no permitido' } }
            return & $ok 'none' $null
        }
        if ($T.Count -ge 3 -and $T[1] -eq 'pr' -and $T[2] -eq 'create') {
            $opts = @{}
            $i = 3
            while ($i -lt $T.Count) {
                $k = $T[$i]
                if ($k -eq '--draft') { $opts[$k] = $true; $i++; continue }
                if (@('--base', '--head', '--title', '--body') -contains $k -and $i + 1 -lt $T.Count) { $opts[$k] = $T[$i + 1]; $i += 2; continue }
                return & $deny "opcion de gh pr create no permitida: '$k'"
            }
            if ($opts['--base'] -ne 'main' -or -not $opts.ContainsKey('--head')) { return & $deny 'gh pr create requiere --base main y --head <rama maint/* actual>' }
            return & $ok 'C3' @{ Branch = $opts['--head'] }
        }
        if ($T.Count -ge 4 -and $T[1] -eq 'pr' -and $T[2] -eq 'merge') {
            $n = $T[3]
            if ($n -notmatch '^[1-9][0-9]*$') { return & $deny 'gh pr merge requiere el numero del PR' }
            $extra = @()
            if ($T.Count -gt 4) { $extra = $T[4..($T.Count - 1)] }
            if (-not (Test-OnlyAllowedFlags $extra @('--merge', '--squash'))) { return & $deny 'gh pr merge solo con --merge o --squash' }
            return & $ok 'G2' @{ Pr = $n }
        }
        return & $deny 'comando gh no permitido'
    }

    if (($cmd -eq 'powershell' -or $cmd -eq 'powershell.exe') -and
        ($rest -join ' ') -ceq '-NoProfile -ExecutionPolicy Bypass -File tests/run-all.ps1') {
        return & $ok 'tests' $null
    }

    if ($cmd -match 'install-maintainer') { return & $deny 'la instalacion (G3) la ejecuta solo el propietario' }
    return & $deny "comando no permitido para el mantenedor: '$cmd'"
}

function Test-CommitMessage {
    param([string]$Message)
    if ($Message -cnotmatch '^(feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert)(\([a-z0-9._/-]+\))?!?: \S.*$') {
        return 'el mensaje no sigue conventional commits'
    }
    if ($Message -match '(?i)co-authored-by|generated (with|by)|ai[- ]generated|noreply@anthropic|\[claude code\]') {
        return 'el mensaje contiene atribucion de IA (no permitida)'
    }
    return $null
}

try {
    . (Join-Path $PSScriptRoot 'common.ps1')
    $hook = Read-HookInput
    Assert-PreToolUse $hook
    if ([string](Get-Prop $hook 'tool_name') -ne 'Bash') { Exit-Allow }
    $command = [string](Get-Prop (Get-Prop $hook 'tool_input') 'command')
    $session = [string](Get-Prop $hook 'session_id')
    $cwd = [string](Get-Prop $hook 'cwd')
    if ($command -match 'MENTEC_GUARD_CANARY') { Exit-Deny 'CANARY: los guards del mantenedor estan activos' }

    $cfg = Get-MaintainerConfig
    $cwdFull = Resolve-CanonicalPath -Path $cwd -BaseDir $null
    if (-not (Test-PathInside $cwdFull $cfg.RepoRoot)) {
        Exit-Deny "el directorio de trabajo ($cwdFull) esta fuera del repositorio autorizado ($($cfg.RepoRoot))"
    }

    $tokens = Split-CommandLine $command
    $d = Get-BashDecision -T $tokens -Ctx $null
    if (-not $d.Allowed) { Exit-Deny $d.Reason }
    if ($d.Needs -eq 'none') { Exit-Allow }

    $repo = $cfg.RepoRoot
    $branch = Get-CurrentBranch $repo

    if ($d.Needs -eq 'G2') {
        $g2 = Get-GateApproval -Cfg $cfg -SessionId $session -PrNumber $d.Extra.Pr
        if ($null -eq $g2) { Exit-Deny "merge sin autorizacion G2 vigente para el PR #$($d.Extra.Pr). Sesion: $session" }
        Exit-Allow
    }

    # Every remaining action belongs to the implementation phase and needs a current G1 approval.
    $aut = Get-ActiveApproval -Cfg $cfg -SessionId $session -Branch $branch
    if ($null -eq $aut -and $d.Needs -eq 'aut' -and $tokens[1] -eq 'switch') {
        # Switching to the approved branch is allowed when an approval exists for that branch.
        $aut = Get-ActiveApproval -Cfg $cfg -SessionId $session -Branch $d.Extra.Branch
        if ($null -ne $aut) { Exit-Allow }
    }
    if ($null -eq $aut) {
        Exit-Deny ("accion de implementacion sin autorizacion G1 vigente (fase de diagnostico PLAN ONLY). " +
                   "El propietario debe registrarla con gate-recorder.ps1 fuera de Claude Code. Sesion: $session; rama: '$branch'")
    }
    $rec = $aut.Record
    if (-not (Test-MaintBranchName $branch)) { Exit-Deny "la rama actual '$branch' no es maint/*" }
    $files = @(Get-Prop $rec 'files') | ForEach-Object { ([string]$_).Replace('\', '/') }

    switch ($d.Needs) {
        'aut' {
            if ($tokens[1] -eq 'switch') {
                if ($d.Extra.Branch -ne [string](Get-Prop $rec 'branch')) { Exit-Deny 'solo se puede cambiar a la rama autorizada' }
                Exit-Allow
            }
            if ($tokens[1] -eq 'add') {
                foreach ($p in $d.Extra.Paths) {
                    if ($p -eq '.' -or $p.StartsWith('-')) { Exit-Deny "staging indiscriminado u opcion no permitida: '$p'" }
                    $full = Resolve-CanonicalPath -Path $p -BaseDir $cwdFull
                    if (-not (Test-PathInside $full $repo)) { Exit-Deny "ruta fuera del repositorio: $p" }
                    if (Test-Path -LiteralPath $full -PathType Container) { Exit-Deny "no se permite agregar directorios completos: $p" }
                    $rel = Get-RepoRelativePath -FullPath $full -RepoRoot $repo
                    $hit = $false
                    foreach ($f in $files) { if ($f.Equals($rel, [StringComparison]::OrdinalIgnoreCase)) { $hit = $true } }
                    if (-not $hit) { Exit-Deny "'$rel' no esta en el alcance aprobado ($($rec.id))" }
                }
                Exit-Allow
            }
            Exit-Allow   # git fetch origin
        }
        'C1' {
            $pFull = Resolve-CanonicalPath -Path $d.Extra.Patch -BaseDir $cwdFull
            if (-not (Test-PathInside $pFull $repo)) { Exit-Deny 'el patch debe estar en .git/mentec-maintainer/proposals' }
            $pRel = Get-RepoRelativePath -FullPath $pFull -RepoRoot $repo
            if (-not (Test-ProposalPath $pRel)) { Exit-Deny 'el patch debe estar en .git/mentec-maintainer/proposals' }
            $head = Get-HeadCommit $repo
            if ($head -ne [string](Get-Prop $rec 'baseCommit')) { Exit-Deny "C1: HEAD ($head) no coincide con el commit base autorizado ($($rec.baseCommit))" }
            if ([Array]::IndexOf([IO.File]::ReadAllBytes($pFull), [byte]13) -ge 0) { Exit-Deny 'C1: el patch propuesto debe usar finales de linea LF (sin CR)' }
            if ((Get-FileNormalizedSha256 $pFull) -ne [string](Get-Prop $rec 'patchSha256')) { Exit-Deny "C1: el hash del patch no coincide con el autorizado en $($rec.id)" }
            $targets = @(Get-PatchTargets ([IO.File]::ReadAllText($pFull, [Text.Encoding]::UTF8)))
            Assert-PatchNumstatMatches -Repo $repo -PatchPath $pFull -Targets $targets
            foreach ($t in $targets) {
                $hit = $false
                foreach ($f in $files) { if ($f.Equals($t, [StringComparison]::OrdinalIgnoreCase)) { $hit = $true } }
                if (-not $hit) { Exit-Deny "C1: el patch toca '$t', fuera del alcance aprobado" }
                if ((Test-GovernancePath $t) -and -not [bool](Get-Prop $rec 'governance')) { Exit-Deny "C1: '$t' requiere AUTORIZO GOBIERNO" }
            }
            Invoke-Git -Repo $repo -GitArgs @('apply', '--check', '--whitespace=nowarn', $aut.PatchPath) -AllowFail | Out-Null
            if ($script:LastGitExitCode -ne 0) { Exit-Deny 'C1: el patch autorizado no se aplica limpiamente' }
            Exit-Allow
        }
        'C2' {
            $why = Test-CommitMessage $d.Extra.Message
            if ($why) { Exit-Deny $why }
            $head = Get-HeadCommit $repo
            if ($head -ne [string](Get-Prop $rec 'baseCommit')) { Exit-Deny "C2: HEAD ($head) no es el commit base autorizado; cada autorizacion admite un solo commit" }
            $expected = Get-ExpectedTree -Repo $repo -BaseCommit ([string]$rec.baseCommit) -PatchPaths @($aut.PatchPath)
            $actual = ([string](Invoke-Git -Repo $repo -GitArgs @('write-tree'))[0]).Trim()
            if ($expected -ne $actual) { Exit-Deny "C2: el contenido preparado no coincide con el diff aprobado en $($rec.id). Pida una nueva aprobacion." }
            Exit-Allow
        }
        'C3' {
            if ($d.Extra.Branch -ne $branch -or $branch -ne [string](Get-Prop $rec 'branch')) { Exit-Deny 'C3: solo la rama maint/* actual y autorizada' }
            $all = @(Get-BranchApprovals -Cfg $cfg -Branch $branch)
            if ($all.Count -eq 0) { Exit-Deny 'C3: no hay autorizaciones registradas para la rama' }
            $base = [string](Get-Prop $all[0].Record 'baseCommit')
            Invoke-Git -Repo $repo -GitArgs @('merge-base', '--is-ancestor', $base, 'HEAD') -AllowFail | Out-Null
            if ($script:LastGitExitCode -ne 0) { Exit-Deny 'C3: el commit base autorizado no es ancestro de HEAD' }
            $expected = Get-ExpectedTree -Repo $repo -BaseCommit $base -PatchPaths @($all | ForEach-Object { $_.PatchPath })
            $actual = ([string](Invoke-Git -Repo $repo -GitArgs @('rev-parse', 'HEAD^{tree}'))[0]).Trim()
            if ($expected -ne $actual) { Exit-Deny 'C3: el diff completo de la rama no coincide con los diffs autorizados' }
            Exit-Allow
        }
        'tests' {
            # The runner executes repository code: every tracked file must equal HEAD (whose governance
            # files passed C2 under AUTORIZO GOBIERNO) and nothing untracked may exist where code lives.
            $tracked = Invoke-Git -Repo $repo -GitArgs @('status', '--porcelain', '--untracked-files=no')
            if ($tracked.Count -gt 0) { Exit-Deny 'hay cambios sin confirmar en archivos rastreados; las pruebas solo corren sobre HEAD' }
            $untracked = Invoke-Git -Repo $repo -GitArgs @('ls-files', '--others', '--exclude-standard', '--', 'tests', 'agents', 'scripts/doctor', 'scripts/install-maintainer.ps1', '.claude', 'docs', 'maintenance', 'VERSIONS.json')
            if ($untracked.Count -gt 0) { Exit-Deny ('hay archivos sin seguimiento en rutas ejecutables o de gobierno: ' + ($untracked -join ', ')) }
            Exit-Allow
        }
        default { Exit-Deny 'decision desconocida' }
    }
}
catch {
    [Console]::Error.WriteLine('mentec-guard DENEGADO (error, fail-closed): ' + $_.Exception.Message)
    exit 2
}
