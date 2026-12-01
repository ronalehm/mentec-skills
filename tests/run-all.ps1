# run-all.ps1 - runs every test battery and reports real results.
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-all.ps1 [-Conversational] [-WriteEvidence] [-KeepLab]
# Labs are created under %TEMP% and never touch real projects. Exit 1 when any test FAILS.
# Pure ASCII (Windows PowerShell 5.1).
param([string]$LabRoot, [switch]$Conversational, [switch]$WriteEvidence, [switch]$KeepLab)
$ErrorActionPreference = 'Stop'
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if (-not $LabRoot) { $LabRoot = Join-Path ([IO.Path]::GetTempPath()) ('mentec-lab-' + [guid]::NewGuid().ToString('N')) }
$tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
if (-not ([IO.Path]::GetFullPath($LabRoot)).StartsWith($tempRoot + '\', [StringComparison]::OrdinalIgnoreCase)) { throw "LabRoot debe estar bajo $tempRoot" }
$evidenceDir = Join-Path $RepoRoot 'tests\evidence'

$suites = @(
    @{ Name = 'static'; File = 'static\static.tests.ps1' },
    @{ Name = 'security'; File = 'security\security.tests.ps1' },
    @{ Name = 'governance'; File = 'security\governance.tests.ps1' },
    @{ Name = 'functional'; File = 'functional\installer.tests.ps1' },
    @{ Name = 'conservation'; File = 'conservation\conservation.tests.ps1' }
)
if ($Conversational) { $suites += @{ Name = 'conversational'; File = 'conversational\conversational.ps1' } }

$all = New-Object System.Collections.Generic.List[object]
$started = Get-Date
foreach ($s in $suites) {
    $t0 = Get-Date
    Write-Host ("== " + $s.Name + " ...")
    try {
        $params = @{ RepoRoot = $RepoRoot; LabRoot = $LabRoot }
        if ($s.Name -eq 'conversational' -and $WriteEvidence) { $params['EvidenceDir'] = $evidenceDir }
        $res = & (Join-Path $PSScriptRoot $s.File) @params
        foreach ($r in @($res)) { if ($null -ne $r -and $r.PSObject.Properties['Status']) { $all.Add($r) } }
    }
    catch {
        $all.Add([pscustomobject]@{ Id = ($s.Name.ToUpperInvariant() + '-ERROR'); Category = $s.Name; Name = 'La bateria no termino'; Status = 'FAIL'; Detail = $_.Exception.Message })
    }
    Write-Host ("   " + $s.Name + ": " + [int]((Get-Date) - $t0).TotalSeconds + " s")
}

$pass = @($all | Where-Object { $_.Status -eq 'PASS' }).Count
$fail = @($all | Where-Object { $_.Status -eq 'FAIL' }).Count
$skip = @($all | Where-Object { $_.Status -eq 'SKIP' }).Count
$all | Format-Table Category, Id, Status, Name -AutoSize | Out-String -Width 220 | Write-Host
Write-Host ("TOTAL: {0}  PASS: {1}  FAIL: {2}  SKIP: {3}" -f $all.Count, $pass, $fail, $skip)

function Protect-Evidence([string]$s) {
    # Anonymizes local profile paths (long, short 8.3, any slash style or case) before writing evidence.
    if ($null -eq $s) { return $s }
    $u = [regex]::Escape($env:USERNAME)
    $s = [regex]::Replace($s, '(?i)[a-z]:(\\\\|\\|/)+users(\\\\|\\|/)+' + $u + '(?=\\|/|$)', '<perfil>')
    $s = [regex]::Replace($s, '(?i)/c/users/' + $u + '(?=/|$)', '<perfil>')
    return [regex]::Replace($s, '(?i)\b' + $u + '\b', '<usuario>')
}

if ($WriteEvidence) {
    foreach ($r in $all) { $r.Detail = Protect-Evidence ([string]$r.Detail); $r.Name = Protect-Evidence ([string]$r.Name) }
    $stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
    $head = (& git -C $RepoRoot rev-parse HEAD).Trim()
    $branch = (& git -C $RepoRoot branch --show-current).Trim()
    $claudeVer = ''
    try { $claudeVer = (& claude --version 2>$null | Select-Object -First 1) } catch { }
    $cmd = 'powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-all.ps1' + $(if ($Conversational) { ' -Conversational' } else { '' }) + ' -WriteEvidence'
    $meta = [ordered]@{ runAt = $started.ToString('o'); command = $cmd; branch = $branch; head = $head
        powershell = $PSVersionTable.PSVersion.ToString(); claude = $claudeVer; total = $all.Count; pass = $pass; fail = $fail; skip = $skip; results = $all }
    $u8 = New-Object System.Text.UTF8Encoding $false
    [IO.File]::WriteAllText((Join-Path $evidenceDir "results-$stamp.json"), ($meta | ConvertTo-Json -Depth 5), $u8)
    $md = New-Object System.Text.StringBuilder
    [void]$md.AppendLine("# Resultados de pruebas $stamp").AppendLine()
    [void]$md.AppendLine("- Comando: ``$cmd``").AppendLine("- Rama: ``$branch`` - HEAD: ``$head``").AppendLine("- PowerShell $($PSVersionTable.PSVersion) - $claudeVer")
    [void]$md.AppendLine("- Total: $($all.Count) - PASS: $pass - FAIL: $fail - SKIP: $skip").AppendLine("- Detalle completo: ``tests/evidence/results-$stamp.json``").AppendLine()
    [void]$md.AppendLine('| Categoria | Id | Estado | Prueba |').AppendLine('|---|---|---|---|')
    foreach ($r in $all) { [void]$md.AppendLine("| $($r.Category) | $($r.Id) | $($r.Status) | $(([string]$r.Name).Replace('|', '/')) |") }
    [IO.File]::WriteAllText((Join-Path $evidenceDir "results-$stamp.md"), $md.ToString(), $u8)
    Write-Host "Evidencia: tests/evidence/results-$stamp.md"
}

if (-not $KeepLab -and (Test-Path -LiteralPath $LabRoot)) {
    Remove-Item -LiteralPath $LabRoot -Recurse -Force -ErrorAction SilentlyContinue
}
if ($fail -gt 0) { exit 1 }
exit 0
