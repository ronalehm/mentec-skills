# path-guard.ps1 - PreToolUse guard for file tools (Write, Edit, MultiEdit, NotebookEdit, Read, Grep, Glob).
#
# Write tools: the canonical target must be inside the authorized repository, outside the global
# installation (configDir), on a maint/* branch, and never inside .git except the proposals folder.
# Read tools: secrets (credentials, .env, keys, .ssh) are never readable.
# Fail-closed: any error denies. Pure ASCII file (Windows PowerShell 5.1).

try {
    . (Join-Path $PSScriptRoot 'common.ps1')
    $hook = Read-HookInput
    Assert-PreToolUse $hook
    $tool = [string](Get-Prop $hook 'tool_name')
    $toolInput = Get-Prop $hook 'tool_input'
    $cwd = [string](Get-Prop $hook 'cwd')
    $session = [string](Get-Prop $hook 'session_id')
    $cfg = Get-MaintainerConfig

    $readTools = @('Read', 'Grep', 'Glob')
    $writeTools = @{ 'Write' = 'file_path'; 'Edit' = 'file_path'; 'MultiEdit' = 'file_path'; 'NotebookEdit' = 'notebook_path' }

    if ($readTools -contains $tool) {
        # Reads are confined to the authorized repository (no ~/.claude, gh hosts.yml, .ssh, other
        # repos); secrets are blocked even inside it. Glob patterns and Grep globs cannot escape.
        $key = 'file_path'
        if ($tool -ne 'Read') { $key = 'path' }
        $raw = [string](Get-Prop $toolInput $key)
        $target = $cwd
        if (-not [string]::IsNullOrEmpty($raw)) { $target = $raw }
        $full = Resolve-CanonicalPath -Path $target -BaseDir $cwd
        if (-not (Test-PathInside $full $cfg.RepoRoot)) { Exit-Deny "lectura fuera del repositorio autorizado no permitida: $full" }
        if (Test-SecretPath $full) { Exit-Deny "lectura de secretos no permitida: $full" }
        foreach ($k in @('pattern', 'glob')) {
            if ($tool -eq 'Grep' -and $k -eq 'pattern') { continue }   # Grep pattern is a regex, not a path
            $g = [string](Get-Prop $toolInput $k)
            if ([string]::IsNullOrEmpty($g)) { continue }
            $gn = $g.Replace('\', '/')
            if ($gn -match '(^|/)\.\.(/|$)' -or $gn.StartsWith('/') -or $gn -match '^[a-zA-Z]:' -or $gn.StartsWith('~') -or $gn -match '[$%]') {
                Exit-Deny "patron de busqueda fuera del repositorio no permitido: '$g'"
            }
            if ($gn -match '(?i)(\.env|credentials|\.pem|\.key|id_rsa|\.ssh|\.netrc|\.npmrc)') { Exit-Deny "patron de busqueda sobre secretos no permitido: '$g'" }
        }
        Exit-Allow
    }

    if (-not $writeTools.ContainsKey($tool)) { Exit-Allow }   # other tools are handled by approval-guard

    $raw = [string](Get-Prop $toolInput $writeTools[$tool])
    if ([string]::IsNullOrEmpty($raw)) { Exit-Deny "$tool sin ruta de destino" }
    $full = Resolve-CanonicalPath -Path $raw -BaseDir $cwd

    if (Test-PathInside $full $cfg.ConfigDir) {
        Exit-Deny "escritura en la instalacion global o en el estado protegido no permitida: $full"
    }
    if (-not (Test-PathInside $full $cfg.RepoRoot)) {
        Exit-Deny "escritura fuera del repositorio autorizado ($($cfg.RepoRoot)) no permitida: $full"
    }
    if ($full.TrimEnd('\').Equals($cfg.RepoRoot.TrimEnd('\'), [StringComparison]::OrdinalIgnoreCase)) {
        Exit-Deny 'no se puede escribir sobre la raiz del repositorio'
    }
    if (Test-SecretPath $full) { Exit-Deny "escritura de archivos de secretos no permitida: $full" }

    $rel = Get-RepoRelativePath -FullPath $full -RepoRoot $cfg.RepoRoot
    if ($rel -match '^\.git(/|$)') {
        if (Test-ProposalPath $rel) { Exit-Allow }
        Exit-Deny "escritura dentro de .git no permitida (solo .git/mentec-maintainer/proposals/*.patch): $rel"
    }

    $branch = Get-CurrentBranch $cfg.RepoRoot
    if (-not (Test-MaintBranchName $branch)) {
        Exit-Deny "escritura solo permitida en ramas maint/*; rama actual: '$branch'. Sesion: $session"
    }
    Exit-Allow
}
catch {
    [Console]::Error.WriteLine('mentec-guard DENEGADO (error, fail-closed): ' + $_.Exception.Message)
    exit 2
}
