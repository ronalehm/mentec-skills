# approval-guard.ps1 - PreToolUse guard for every tool (matcher "*").
#
# - Default deny: only the tools the maintainer needs are accepted.
# - Write tools require a current G1 approval (AUT-###) bound to this session and branch, and the
#   target must be one of the approved files. Governance files also require the approval to carry
#   the AUTORIZO GOBIERNO phrase. Proposal patches under .git/mentec-maintainer/proposals are the only
#   writes allowed during diagnosis (PLAN ONLY).
# - Bash is delegated to bash-guard.ps1 (which applies the same approval rules plus C1, C2, C3).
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

    $readOnly = @('Read', 'Grep', 'Glob', 'TodoWrite')
    $writeTools = @{ 'Write' = 'file_path'; 'Edit' = 'file_path'; 'MultiEdit' = 'file_path'; 'NotebookEdit' = 'notebook_path' }

    if ($readOnly -contains $tool) { Exit-Allow }
    if ($tool -eq 'Bash') { Exit-Allow }   # decided by bash-guard.ps1
    if (-not $writeTools.ContainsKey($tool)) {
        Exit-Deny "herramienta no permitida para el mantenedor: '$tool'"
    }

    $raw = [string](Get-Prop $toolInput $writeTools[$tool])
    if ([string]::IsNullOrEmpty($raw)) { Exit-Deny "$tool sin ruta de destino" }
    $full = Resolve-CanonicalPath -Path $raw -BaseDir $cwd
    if (-not (Test-PathInside $full $cfg.RepoRoot)) { Exit-Deny "destino fuera del repositorio autorizado: $full" }
    $rel = Get-RepoRelativePath -FullPath $full -RepoRoot $cfg.RepoRoot
    if (Test-ProposalPath $rel) { Exit-Allow }

    $branch = Get-CurrentBranch $cfg.RepoRoot
    $aut = Get-ActiveApproval -Cfg $cfg -SessionId $session -Branch $branch
    if ($null -eq $aut) {
        Exit-Deny ("no hay autorizacion G1 vigente para esta sesion y rama (diagnostico PLAN ONLY). " +
                   "El propietario debe registrarla con gate-recorder.ps1 fuera de Claude Code. Sesion: $session; rama: '$branch'")
    }
    $rec = $aut.Record
    $files = @(Get-Prop $rec 'files') | ForEach-Object { ([string]$_).Replace('\', '/') }
    $inScope = $false
    foreach ($f in $files) { if ($f.Equals($rel, [StringComparison]::OrdinalIgnoreCase)) { $inScope = $true } }
    if (-not $inScope) { Exit-Deny "el archivo '$rel' no esta dentro del alcance aprobado en $($rec.id)" }
    if ((Test-GovernancePath $rel) -and -not [bool](Get-Prop $rec 'governance')) {
        Exit-Deny "'$rel' es un componente de gobierno: requiere AUTORIZO GOBIERNO registrado en la autorizacion ($($rec.id))"
    }
    Exit-Allow
}
catch {
    [Console]::Error.WriteLine('mentec-guard DENEGADO (error, fail-closed): ' + $_.Exception.Message)
    exit 2
}
