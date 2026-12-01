<#
.SYNOPSIS
  L4 knowledge-conservation tests (CA-12). Windows PowerShell 5.1, no Pester.
.DESCRIPTION
  Works on copies of tests/conservation/fixtures under $LabRoot\conservation
  (default %TEMP%\mentec-l4-<guid>). Every case invokes the L4 engine and
  returns one result object whose Status says whether the expected engine
  verdict was observed. The lab directory is left in place for inspection.
#>
param([string]$RepoRoot, [string]$LabRoot)

$ErrorActionPreference = 'Stop'
if (-not $RepoRoot) { $RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path }
if (-not $LabRoot) { $LabRoot = Join-Path $env:TEMP ('mentec-l4-' + [guid]::NewGuid().ToString('N')) }

$enginePath = Join-Path $RepoRoot 'tests\conservation\l4.ps1'
$fixturesSrc = Join-Path $RepoRoot 'tests\conservation\fixtures'
. $enginePath

$lab = Join-Path $LabRoot 'conservation'
$fx = Join-Path $lab 'fixtures'
if (Test-Path -LiteralPath $lab) { throw "El directorio de laboratorio ya existe: $lab" }
New-Item -ItemType Directory -Path $lab -Force | Out-Null
Copy-Item -LiteralPath $fixturesSrc -Destination $fx -Recurse
$approvals = Join-Path $fx 'approvals'
$utf8 = New-Object Text.UTF8Encoding $false

$results = New-Object System.Collections.ArrayList

function Add-Result([string]$Id, [string]$Name, [string]$Status, [string]$Detail) {
    [void]$results.Add([pscustomobject]@{ Id = $Id; Category = 'conservation'; Name = $Name; Status = $Status; Detail = $Detail })
}

function Invoke-Case([string]$Id, [string]$Name, [scriptblock]$Body) {
    try {
        $out = & $Body
        if ($out -is [array]) { $out = $out[-1] }
        Add-Result $Id $Name $out.Status $out.Detail
    } catch {
        Add-Result $Id $Name 'FAIL' ("Excepcion: " + $_.Exception.Message)
    }
}

function Get-Baseline { Read-L4Inventory (Join-Path $fx 'baseline.json') }
function Copy-Inventory($Inv) { ($Inv | ConvertTo-Json -Depth 10) | ConvertFrom-Json }
function Get-Item1($Inv, [string]$Id) { @($Inv.items | Where-Object { $_.id -eq $Id })[0] }
function Set-Content1($Item, [string]$Text) {
    $Item.content = $Text
    $Item.sha256 = Get-L4NormalizedHash -Text $Text
}
function Invoke-L4($Base, $Cand, [string]$Root) {
    if (-not $Root) { $Root = $fx }
    Test-L4Conservation -BaselineInventory $Base -CandidateInventory $Cand -SourceRoot $Root -ApprovalsDir $approvals
}
function Expect($Report, [string]$Overall, [string]$ItemId, [string]$ItemVerdict) {
    $ok = ($Report.overall -eq $Overall)
    $detail = "global=$($Report.overall) (esperado $Overall)"
    if ($ItemId) {
        $it = @($Report.items | Where-Object { $_.id -eq $ItemId })[0]
        $v = '<ausente>'
        if ($it) { $v = $it.verdict; $detail += "; $ItemId=$v [$($it.reasons -join '; ')]" }
        $ok = $ok -and ($v -eq $ItemVerdict)
    }
    $s = 'FAIL'
    if ($ok) { $s = 'PASS' }
    [pscustomobject]@{ Status = $s; Detail = $detail }
}

# L4-01 unchanged inventory -> PASS, also through the script entry point (exit 0).
Invoke-Case 'L4-01' 'Inventario sin cambios conserva el conocimiento (CA-12)' {
    $basePath = Join-Path $fx 'baseline.json'
    $candPath = Join-Path $lab 'cand-01.json'
    Copy-Item -LiteralPath $basePath -Destination $candPath
    $r = Invoke-L4 (Get-Baseline) (Read-L4Inventory $candPath)
    $null = & powershell -NoProfile -ExecutionPolicy Bypass -File $enginePath -Baseline $basePath -Candidate $candPath -SourceRoot $fx -Approvals $approvals -Json
    $code = $LASTEXITCODE
    $e = Expect $r 'PASS'
    if ($code -ne 0) { $e.Status = 'FAIL' }
    $e.Detail += "; exit=$code"
    $e
}

Invoke-Case 'L4-02' 'Eliminar un identificador protegido produce FAIL' {
    $c = Copy-Inventory (Get-Baseline)
    $c.items = @($c.items | Where-Object { $_.id -ne 'RES-001' })
    Expect (Invoke-L4 (Get-Baseline) $c) 'FAIL' 'RES-001' 'FAIL'
}

Invoke-Case 'L4-03' 'Cambiar el valor de un DAT sin autorizacion produce FAIL' {
    $c = Copy-Inventory (Get-Baseline)
    (Get-Item1 $c 'DAT-001').value = 90
    Expect (Invoke-L4 (Get-Baseline) $c) 'FAIL' 'DAT-001' 'FAIL'
}

Invoke-Case 'L4-04' 'Cambiar la unidad de un DAT produce FAIL' {
    $c = Copy-Inventory (Get-Baseline)
    (Get-Item1 $c 'DAT-003').unit = 'USD'
    Expect (Invoke-L4 (Get-Baseline) $c) 'FAIL' 'DAT-003' 'FAIL'
}

Invoke-Case 'L4-05' 'Modificar una DEC exige revision humana (REVIEW)' {
    $c = Copy-Inventory (Get-Baseline)
    Set-Content1 (Get-Item1 $c 'DEC-001') 'Se decide automatizar la lectura de extractos y la aprobacion de diferencias.'
    Expect (Invoke-L4 (Get-Baseline) $c) 'REVIEW' 'DEC-001' 'REVIEW'
}

Invoke-Case 'L4-06' 'Reemplazo trazable con decision autorizada AUT-900 produce PASS' {
    $c = Read-L4Inventory (Join-Path $fx 'candidate-reemplazo-autorizado.json')
    Expect (Invoke-L4 (Get-Baseline) $c) 'PASS' 'DEC-001' 'PASS'
}

Invoke-Case 'L4-07' 'Reemplazo que cita una AUT inexistente produce FAIL' {
    $c = Read-L4Inventory (Join-Path $fx 'candidate-reemplazo-autorizado.json')
    (Get-Item1 $c 'DEC-001').trace.authorization = 'AUT-999'
    Expect (Invoke-L4 (Get-Baseline) $c) 'FAIL' 'DEC-001' 'FAIL'
}

Invoke-Case 'L4-08' 'Fuente citada inexistente produce FAIL' {
    $root = Join-Path $lab 'sin-fuente'
    Copy-Item -LiteralPath $fx -Destination $root -Recurse
    Remove-Item -LiteralPath (Join-Path $root 'caso-ficticio.md')
    $base = Get-Baseline
    $r = Test-L4Conservation -BaselineInventory $base -CandidateInventory (Copy-Inventory $base) -SourceRoot $root -ApprovalsDir $approvals
    Expect $r 'FAIL' 'CTX-001' 'FAIL'
}

Invoke-Case 'L4-09' 'Las cinco cifras CN-001 estan protegidas con valor y unidad' {
    $base = Get-Baseline
    $expected = @(@('87.5', '%'), @('350', 'horas'), @('2450', 'S/'), @('4450', 'S/'), @('9350', 'S/'))
    $missing = @()
    foreach ($e in $expected) {
        $hit = @($base.items | Where-Object { $_.type -eq 'DAT' -and (Format-L4Value $_.value) -eq $e[0] -and $_.unit -eq $e[1] -and $_.context })
        if ($hit.Count -ne 1) { $missing += ($e[0] + ' ' + $e[1]) }
    }
    $doc = [IO.File]::ReadAllText((Join-Path $fx 'caso-ficticio.md'), [Text.Encoding]::UTF8)
    $note = $doc.Contains('Estas cifras son invariantes del conocimiento previamente registrado, no resultados econ' + [char]0x00F3 + 'micos comprobados')
    $s = 'FAIL'
    if ($missing.Count -eq 0 -and $note) { $s = 'PASS' }
    [pscustomobject]@{ Status = $s; Detail = "faltantes=[$($missing -join ', ')]; nota=$note" }
}

Invoke-Case 'L4-10' 'Variante CRLF del mismo contenido produce PASS (normalizacion)' {
    $c = Copy-Inventory (Get-Baseline)
    foreach ($i in $c.items) { $i.content = (($i.content -replace "`n", "   `r`n") + "`r`n") }
    $r1 = Invoke-L4 (Get-Baseline) $c
    $crlfDoc = Join-Path $fx 'caso-ficticio.md'
    $crlfCopy = Join-Path $lab 'caso-ficticio-crlf.md'
    $t = [IO.File]::ReadAllText($crlfDoc, [Text.Encoding]::UTF8) -replace "`n", "`r`n"
    [IO.File]::WriteAllText($crlfCopy, $t, (New-Object Text.UTF8Encoding $true))
    $c2 = New-L4Inventory -MarkdownPath $crlfCopy -SourceRelative 'caso-ficticio.md'
    $r2 = Invoke-L4 (Get-Baseline) $c2
    $e = Expect $r1 'PASS'
    if ($r2.overall -ne 'PASS') { $e.Status = 'FAIL' }
    $e.Detail += "; documento CRLF+BOM global=$($r2.overall)"
    $e
}

Invoke-Case 'L4-11' 'Un resumen que sustituye al documento maestro produce REVIEW, no PASS' {
    $c = Copy-Inventory (Get-Baseline)
    Set-Content1 (Get-Item1 $c 'CTX-001') 'Cobranzas concilia a mano.'
    Expect (Invoke-L4 (Get-Baseline) $c) 'REVIEW' 'CTX-001' 'REVIEW'
}

Invoke-Case 'L4-12' 'El inventario base es regenerable y cubre los siete tipos protegidos' {
    $regen = New-L4Inventory -MarkdownPath (Join-Path $fx 'caso-ficticio.md') -SourceRelative 'caso-ficticio.md'
    $r = Invoke-L4 (Get-Baseline) $regen
    $types = @((Get-Baseline).items | ForEach-Object { $_.type } | Sort-Object -Unique)
    $missingTypes = @('CTX', 'DEC', 'REG', 'FUN', 'DAT', 'RES', 'APR' | Where-Object { $types -notcontains $_ })
    $e = Expect $r 'PASS'
    if ($missingTypes.Count -gt 0) { $e.Status = 'FAIL' }
    $e.Detail += "; tipos faltantes=[$($missingTypes -join ', ')]"
    $e
}

Invoke-Case 'L4-13' 'Inventario base con sha256 corrupto produce FAIL' {
    $base = Copy-Inventory (Get-Baseline)
    (Get-Item1 $base 'REG-001').sha256 = ('0' * 64)
    Expect (Invoke-L4 $base (Copy-Inventory (Get-Baseline))) 'FAIL' 'REG-001' 'FAIL'
}

Invoke-Case 'L4-14' 'Reemplazo autorizado con APR en lugar de AUT produce FAIL' {
    $c = Read-L4Inventory (Join-Path $fx 'candidate-reemplazo-autorizado.json')
    (Get-Item1 $c 'DEC-001').trace.authorization = 'APR-001'
    Expect (Invoke-L4 (Get-Baseline) $c) 'FAIL' 'DEC-001' 'FAIL'
}

$results.ToArray()
