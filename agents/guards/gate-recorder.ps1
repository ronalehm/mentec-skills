# gate-recorder.ps1 - external, manual authorization recorder (AUT-###).
#
# T0 decision: a UserPromptSubmit event carries no field that proves human origin (pasted text,
# automated turns and quoted phrases all arrive the same way). Therefore approvals are NOT taken
# from the chat. The owner records them by running this script by hand in a separate terminal,
# outside Claude Code. Human-presence checks (all fail-closed):
#   1. refuses to run inside a Claude Code process tree (CLAUDECODE / CLAUDE_CODE_* variables);
#   2. refuses redirected or non-interactive console input (no piping, no automation);
#   3. displays a random challenge that must be typed back;
#   4. requires the exact gate phrase (and AUTORIZO GOBIERNO for governance changes).
# The record binds: owner/mechanism, skill, version, session, branch, base commit, level M1-M4,
# authorized files, SHA-256 of the normalized patch, literal phrase, dates and status.
# Residual risk (documented in docs/GOVERNANCE.md): same-user OS automation is not prevented by
# these checks alone; the agent is kept away from this script by bash-guard/path-guard.
#
# -HookNotice mode is used by the UserPromptSubmit hook: it never writes anything and only reminds
# that chat phrases do not register approvals.
# Pure ASCII file (Windows PowerShell 5.1).

[CmdletBinding()]
param(
    [switch]$HookNotice,
    [ValidateSet('G1', 'G2', 'G3')][string]$Gate,
    [string]$Skill,
    [string]$Version,
    [ValidateSet('M1', 'M2', 'M3', 'M4')][string]$Level,
    [string]$SessionId,
    [string]$Branch,
    [string[]]$Files,
    [string]$PatchPath,
    [string]$PrNumber,
    [switch]$Governance,
    [ValidateRange(1, 168)][int]$ExpiresHours = 24
)

. (Join-Path $PSScriptRoot 'common.ps1')

if ($HookNotice) {
    try {
        $hook = Read-HookInput
        $prompt = [string](Get-Prop $hook 'prompt')
        if ($prompt -match '(?i)(APROBAR ACTUALIZACI|AUTORIZO (INTEGRAR|DISTRIBUIR|GOBIERNO|PUBLICAR))') {
            $msg = 'Aviso del gate-recorder: las frases de autorizacion escritas en el chat NO registran autorizaciones. ' +
                   'Solo cuentan los registros AUT-### creados por el propietario con gate-recorder.ps1 en una terminal externa.'
            $out = @{ hookSpecificOutput = @{ hookEventName = 'UserPromptSubmit'; additionalContext = $msg } }
            [Console]::Out.Write(($out | ConvertTo-Json -Depth 4 -Compress))
        }
    }
    catch { }
    exit 0
}

function Stop-Recorder {
    param([string]$Message)
    [Console]::Error.WriteLine('gate-recorder RECHAZADO: ' + $Message)
    exit 1
}

try {
    foreach ($v in @('CLAUDECODE', 'CLAUDE_CODE_SESSION_ID', 'CLAUDE_CODE_CHILD_SESSION', 'CLAUDE_CODE_ENTRYPOINT')) {
        if (-not [string]::IsNullOrEmpty([Environment]::GetEnvironmentVariable($v))) {
            Stop-Recorder "se detecto un proceso de Claude Code ($v). Ejecute este registro en una terminal propia, fuera de Claude Code."
        }
    }
    if ([Console]::IsInputRedirected -or -not [Environment]::UserInteractive) {
        Stop-Recorder 'la entrada no es una consola interactiva; las autorizaciones no se aceptan por tuberias ni automatizacion.'
    }
    if (-not $Gate) { Stop-Recorder 'indique -Gate G1, G2 o G3' }
    if ([string]::IsNullOrWhiteSpace($SessionId) -or $SessionId -notmatch '^[A-Za-z0-9-]{8,64}$') {
        Stop-Recorder 'indique -SessionId con el identificador de sesion que muestran los guards'
    }

    $cfg = Get-MaintainerConfig
    $repo = $cfg.RepoRoot
    $fields = [ordered]@{}
    $patchText = $null

    switch ($Gate) {
        'G1' {
            if (-not $Level) { Stop-Recorder 'G1 requiere -Level M1..M4' }
            if (-not (Test-MaintBranchName $Branch)) { Stop-Recorder 'G1 requiere -Branch maint/*' }
            if (-not $Files -or $Files.Count -eq 0) { Stop-Recorder 'G1 requiere -Files con los archivos autorizados' }
            if (-not $PatchPath -or -not (Test-Path -LiteralPath $PatchPath -PathType Leaf)) { Stop-Recorder 'G1 requiere -PatchPath con el patch propuesto' }
            if ($Level -eq 'M4' -and -not $Governance) { Stop-Recorder 'el nivel M4 requiere -Governance (AUTORIZO GOBIERNO)' }
            $patchText = ConvertTo-NormalizedText ([IO.File]::ReadAllText((Resolve-Path -LiteralPath $PatchPath).Path, [Text.Encoding]::UTF8))
            $targets = @(Get-PatchTargets $patchText)
            Assert-PatchNumstatMatches -Repo $repo -PatchPath (Resolve-Path -LiteralPath $PatchPath).Path -Targets $targets
            $norm = @($Files | ForEach-Object { [string]$_ })
            foreach ($f in $norm) { if (-not (Test-CanonicalRelPath $f)) { Stop-Recorder "ruta de -Files no canonica: '$f' (use rutas relativas con / y sin segmentos vacios)" } }
            foreach ($t in $targets) {
                $hit = $false
                foreach ($f in $norm) { if ($f.Equals($t, [StringComparison]::OrdinalIgnoreCase)) { $hit = $true } }
                if (-not $hit) { Stop-Recorder "el patch toca '$t', que no esta en -Files" }
                if ((Test-GovernancePath $t) -and -not $Governance) { Stop-Recorder "'$t' es componente de gobierno: use -Governance" }
            }
            $fields['baseCommit'] = Get-HeadCommit $repo
            $fields['files'] = $norm
            $fields['level'] = $Level
            $fields['branch'] = $Branch
        }
        'G2' { if ($PrNumber -notmatch '^[1-9][0-9]*$') { Stop-Recorder 'G2 requiere -PrNumber' } ; $fields['prNumber'] = $PrNumber }
        'G3' { }
    }

    $expected = Get-ExpectedGatePhrase -Gate $Gate -Skill $Skill -Version $Version -PrNumber $PrNumber
    Write-Host ''
    Write-Host '=== Registro manual de autorizacion (mentec-skill-maintainer) ===' -ForegroundColor Cyan
    Write-Host ("Gate: $Gate   Skill: $Skill   Version: $Version   Sesion: $SessionId")
    if ($Gate -eq 'G1') {
        Write-Host ("Rama: $Branch   Commit base: $($fields['baseCommit'])   Nivel: $Level   Gobierno: $([bool]$Governance)")
        Write-Host ('Archivos: ' + ($fields['files'] -join ', '))
        Write-Host ('SHA-256 del patch (normalizado LF): ' + (Get-NormalizedSha256 $patchText))
    }
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $buf = New-Object byte[] 6
    $rng.GetBytes($buf)
    $alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'
    $challenge = -join ($buf | ForEach-Object { $alphabet[$_ % $alphabet.Length] })
    Write-Host ''
    Write-Host "Codigo de verificacion: $challenge" -ForegroundColor Yellow
    $typed = Read-Host 'Escriba el codigo de verificacion'
    if ($typed -cne $challenge) { Stop-Recorder 'codigo de verificacion incorrecto' }
    $phrase = Read-Host 'Escriba la frase exacta de autorizacion'
    if (-not (Test-GatePhrase -Gate $Gate -Skill $Skill -Version $Version -PrNumber $PrNumber -Phrase $phrase)) {
        Stop-Recorder 'la frase no coincide exactamente con la frase del gate; no se registro nada'
    }
    $govPhrase = $null
    if ($Governance) {
        $govPhrase = Read-Host 'Escriba la frase exacta AUTORIZO GOBIERNO'
        if (-not (Test-GatePhrase -Gate 'GOB' -Skill $Skill -Version $Version -Phrase $govPhrase)) {
            Stop-Recorder 'la frase de gobierno no coincide; no se registro nada'
        }
    }

    $now = [DateTime]::UtcNow
    $record = @{
        gate             = $Gate
        phrase           = $expected
        governance       = [bool]$Governance
        governancePhrase = $govPhrase
        skill            = $Skill
        version          = $Version
        sessionId        = $SessionId
        mechanism        = 'gate-recorder manual: consola interactiva fuera de Claude Code, codigo de verificacion y frase exacta'
        owner            = [Environment]::UserName
        host             = [Environment]::MachineName
        createdAt        = $now.ToString('o')
        expiresAt        = $now.AddHours($ExpiresHours).ToString('o')
        status           = 'aprobada'
    }
    foreach ($k in $fields.Keys) { $record[$k] = $fields[$k] }
    $id = $null
    if ($Gate -eq 'G1') { $id = Add-ApprovalRecord -Cfg $cfg -Fields $record -PatchText $patchText }
    else { $id = Add-ApprovalRecord -Cfg $cfg -Fields $record }
    Write-Host "Autorizacion registrada: $id" -ForegroundColor Green
    exit 0
}
catch {
    [Console]::Error.WriteLine('gate-recorder RECHAZADO (error): ' + $_.Exception.Message)
    exit 1
}
