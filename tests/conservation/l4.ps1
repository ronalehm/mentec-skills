<#
.SYNOPSIS
  L4 knowledge-conservation engine (mentec-skill-maintainer, CA-12).

.DESCRIPTION
  Compares a baseline inventory of protected knowledge elements against a
  candidate inventory and returns a per-item verdict (PASS, FAIL, REVIEW) plus
  an overall verdict. It never approves semantic equivalences automatically:
  any content change of a protected element that is not a traceable,
  authorized replacement is REVIEW (human review mandatory) or FAIL.

  Protected element types:
    CTX contexto, DEC decisiones, REG reglas, FUN funcionalidades, DAT datos,
    RES restricciones, APR evidencias de aprobacion.
  Technical authorization records use AUT-### (never APR) and live as JSON
  files <AUT-id>.json in the approvals directory with "status": "aprobada".

  Inventory JSON:
    { "document": "...", "items": [ { "id":"DAT-001", "type":"DAT",
      "content":"...", "source":"relative/path.md", "sha256":"...",
      "status":"vigente|reemplazado", "trace": { ... },
      "value": 87.5, "unit":"%", "context":"..." } ] }
    value/unit/context are only used for DAT.
    A replaced element keeps its id with status "reemplazado" and
    trace.replacedBy (a DEC id present in the candidate) and
    trace.authorization (an AUT id approved in the approvals directory).

  Markdown marker format read by New-L4Inventory (one element per marker,
  attributes on the opening line, content may span lines):
    <!-- L4:DAT-001 value=87.5 unit=% context="reduccion objetivo" -->text<!-- /L4 -->
    <!-- L4:DEC-001 status=reemplazado replacedBy=DEC-002 authorization=AUT-900 -->text<!-- /L4 -->
  Attribute values with spaces must be double-quoted. The type is the id prefix.

  Normalization before hashing: strip UTF-8 BOM, CRLF/CR -> LF, trim trailing
  whitespace on every line, trim outer whitespace. Hash = lowercase hex
  SHA-256 of the UTF-8 bytes of the normalized text.

  Usage as a script (exit 0 PASS, 1 FAIL, 2 REVIEW):
    powershell -File l4.ps1 -Baseline base.json -Candidate cand.json -SourceRoot dir [-Approvals dir] [-Json]
  Usage as a library: . .\l4.ps1  (dot-source, then call Test-L4Conservation).
  Windows PowerShell 5.1 compatible.
#>
[CmdletBinding()]
param(
    [string]$Baseline,
    [string]$Candidate,
    [string]$SourceRoot,
    [string]$Approvals,
    [switch]$Json
)

$script:L4Types = @('CTX', 'DEC', 'REG', 'FUN', 'DAT', 'RES', 'APR')
$script:L4Utf8 = New-Object Text.UTF8Encoding $false

function Get-L4NormalizedText {
    param([AllowEmptyString()][AllowNull()][string]$Text)
    if ($null -eq $Text) { return '' }
    $t = $Text
    if ($t.Length -gt 0 -and $t[0] -eq [char]0xFEFF) { $t = $t.Substring(1) }
    $t = $t -replace "`r`n", "`n"
    $t = $t -replace "`r", "`n"
    $lines = $t.Split("`n") | ForEach-Object { $_.TrimEnd() }
    $t = [string]::Join("`n", [string[]]$lines)
    return $t.Trim()
}

function Get-L4NormalizedHash {
    param([AllowEmptyString()][AllowNull()][string]$Text)
    $norm = Get-L4NormalizedText -Text $Text
    $bytes = $script:L4Utf8.GetBytes($norm)
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $hash = $sha.ComputeHash($bytes)
    } finally {
        $sha.Dispose()
    }
    return (($hash | ForEach-Object { $_.ToString('x2') }) -join '')
}

function Read-L4Inventory {
    param([Parameter(Mandatory = $true)][string]$Path)
    $raw = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
    if ($raw.Length -gt 0 -and $raw[0] -eq [char]0xFEFF) { $raw = $raw.Substring(1) }
    return ($raw | ConvertFrom-Json)
}

function Write-L4Inventory {
    param([Parameter(Mandatory = $true)]$Inventory, [Parameter(Mandatory = $true)][string]$Path)
    $text = $Inventory | ConvertTo-Json -Depth 10
    [IO.File]::WriteAllText($Path, $text, $script:L4Utf8)
}

function New-L4Inventory {
    <# Extracts protected elements from a markdown file with L4 markers.
       -SourceRelative is the path recorded in each item's "source". #>
    param(
        [Parameter(Mandatory = $true)][string]$MarkdownPath,
        [Parameter(Mandatory = $true)][string]$SourceRelative,
        [string]$Document
    )
    $raw = [IO.File]::ReadAllText($MarkdownPath, [Text.Encoding]::UTF8)
    if (-not $Document) { $Document = [IO.Path]::GetFileName($MarkdownPath) }
    $pattern = '(?s)<!--\s*L4:([A-Z]{3}-\d{3})([^\r\n]*?)\s*-->(.*?)<!--\s*/L4\s*-->'
    $items = @()
    foreach ($m in [regex]::Matches($raw, $pattern)) {
        $id = $m.Groups[1].Value
        $attrText = $m.Groups[2].Value
        $content = Get-L4NormalizedText -Text $m.Groups[3].Value
        $attrs = @{}
        foreach ($a in [regex]::Matches($attrText, '(\w+)=("([^"]*)"|\S+)')) {
            $v = $a.Groups[2].Value
            if ($a.Groups[3].Success) { $v = $a.Groups[3].Value }
            $attrs[$a.Groups[1].Value] = $v
        }
        $type = $id.Substring(0, 3)
        $status = 'vigente'
        if ($attrs.ContainsKey('status')) { $status = $attrs['status'] }
        $trace = [ordered]@{ origin = ($SourceRelative + '#' + $id) }
        if ($attrs.ContainsKey('replacedBy')) { $trace['replacedBy'] = $attrs['replacedBy'] }
        if ($attrs.ContainsKey('authorization')) { $trace['authorization'] = $attrs['authorization'] }
        $item = [ordered]@{
            id      = $id
            type    = $type
            content = $content
            source  = $SourceRelative
            sha256  = (Get-L4NormalizedHash -Text $content)
            status  = $status
            trace   = [pscustomobject]$trace
        }
        if ($type -eq 'DAT') {
            $val = $null
            if ($attrs.ContainsKey('value')) {
                $val = [double]::Parse($attrs['value'], [Globalization.CultureInfo]::InvariantCulture)
            }
            $item['value'] = $val
            $item['unit'] = $attrs['unit']
            $item['context'] = $attrs['context']
        }
        $items += [pscustomobject]$item
    }
    return [pscustomobject]@{ document = $Document; items = $items }
}

function Get-L4Prop {
    param($Object, [string]$Name)
    if ($null -eq $Object) { return $null }
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

function Format-L4Value {
    param($Value)
    if ($null -eq $Value -or "$Value" -eq '') { return '' }
    $d = 0.0
    if ([double]::TryParse([string]::Format([Globalization.CultureInfo]::InvariantCulture, '{0}', $Value),
            [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) {
        return $d.ToString('R', [Globalization.CultureInfo]::InvariantCulture)
    }
    return "$Value"
}

function Test-L4Source {
    param([string]$SourceRoot, $Item)
    $src = Get-L4Prop $Item 'source'
    if (-not $src) { return 'sin fuente citada' }
    if ([IO.Path]::IsPathRooted($src) -or $src -match '(^|[\\/])\.\.([\\/]|$)') {
        return "fuente fuera de la raiz permitida: $src"
    }
    $full = Join-Path $SourceRoot $src
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { return "fuente citada inexistente: $src" }
    return $null
}

function Test-L4Authorization {
    param([string]$ApprovalsDir, [string]$AutId)
    if (-not $AutId) { return 'reemplazo sin autorizacion trazable' }
    if ($AutId -notmatch '^AUT-\d{3}$') { return "autorizacion invalida (se exige AUT-###): $AutId" }
    if (-not $ApprovalsDir) { return 'no se indico directorio de autorizaciones' }
    $f = Join-Path $ApprovalsDir ($AutId + '.json')
    if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { return "autorizacion inexistente: $AutId" }
    try {
        $aut = Read-L4Inventory -Path $f
    } catch {
        return "autorizacion ilegible: $AutId"
    }
    $autIdInFile = Get-L4Prop $aut 'id'
    if ($autIdInFile -and $autIdInFile -ne $AutId) { return "autorizacion con id inconsistente: $AutId" }
    if ((Get-L4Prop $aut 'status') -ne 'aprobada') { return "autorizacion no aprobada: $AutId" }
    return $null
}

function Test-L4Conservation {
    param(
        [Parameter(Mandatory = $true)]$BaselineInventory,
        [Parameter(Mandatory = $true)]$CandidateInventory,
        [Parameter(Mandatory = $true)][string]$SourceRoot,
        [string]$ApprovalsDir
    )
    $rank = @{ PASS = 0; REVIEW = 1; FAIL = 2 }
    $candById = @{}
    foreach ($c in @($CandidateInventory.items)) { if ($c) { $candById[$c.id] = $c } }
    $baseIds = @{}
    $results = @()

    foreach ($b in @($BaselineInventory.items)) {
        if (-not $b) { continue }
        $baseIds[$b.id] = $true
        $state = @{ v = 'PASS' }
        $reasons = New-Object System.Collections.ArrayList
        $raise = {
            param($v, $why)
            if ($rank[$v] -gt $rank[$state.v]) { $state.v = $v }
            [void]$reasons.Add($why)
        }

        if ($script:L4Types -notcontains $b.type) { & $raise 'FAIL' "tipo no protegido: $($b.type)" }
        $baseHash = Get-L4NormalizedHash -Text $b.content
        if ($baseHash -ne $b.sha256) { & $raise 'FAIL' 'inventario base corrupto: sha256 no coincide con su contenido' }
        $srcErr = Test-L4Source -SourceRoot $SourceRoot -Item $b
        if ($srcErr) { & $raise 'FAIL' "base: $srcErr" }

        $c = $null
        if ($candById.ContainsKey($b.id)) { $c = $candById[$b.id] }
        if ($null -eq $c) {
            & $raise 'FAIL' 'identificador protegido ausente en el candidato'
        } else {
            $candHash = Get-L4NormalizedHash -Text $c.content
            if ($c.sha256 -and $c.sha256 -ne $candHash) { & $raise 'FAIL' 'candidato: sha256 declarado no coincide con su contenido' }
            if ($c.type -ne $b.type) { & $raise 'FAIL' "tipo cambiado: $($b.type) -> $($c.type)" }
            $srcErr = Test-L4Source -SourceRoot $SourceRoot -Item $c
            if ($srcErr) { & $raise 'FAIL' "candidato: $srcErr" }

            if ((Get-L4Prop $c 'status') -eq 'reemplazado') {
                $trace = Get-L4Prop $c 'trace'
                $by = Get-L4Prop $trace 'replacedBy'
                $autId = Get-L4Prop $trace 'authorization'
                if (-not $by) {
                    & $raise 'FAIL' 'reemplazo sin trace.replacedBy'
                } elseif (-not $candById.ContainsKey($by) -or $candById[$by].type -ne 'DEC') {
                    & $raise 'FAIL' "reemplazo sin decision DEC trazable en el candidato: $by"
                }
                $autErr = Test-L4Authorization -ApprovalsDir $ApprovalsDir -AutId $autId
                if ($autErr) { & $raise 'FAIL' $autErr }
                if ($state.v -eq 'PASS') { [void]$reasons.Add("reemplazado por $by con autorizacion $autId") }
            } else {
                if ($b.type -eq 'DAT') {
                    if ((Format-L4Value (Get-L4Prop $b 'value')) -ne (Format-L4Value (Get-L4Prop $c 'value'))) {
                        & $raise 'FAIL' ("dato: valor cambiado {0} -> {1}" -f (Get-L4Prop $b 'value'), (Get-L4Prop $c 'value'))
                    }
                    if ("$(Get-L4Prop $b 'unit')" -cne "$(Get-L4Prop $c 'unit')") {
                        & $raise 'FAIL' ("dato: unidad cambiada {0} -> {1}" -f (Get-L4Prop $b 'unit'), (Get-L4Prop $c 'unit'))
                    }
                    if ((Get-L4NormalizedText "$(Get-L4Prop $b 'context')") -cne (Get-L4NormalizedText "$(Get-L4Prop $c 'context')")) {
                        & $raise 'FAIL' 'dato: contexto cambiado'
                    }
                }
                if ($candHash -ne $baseHash) {
                    if ($b.type -eq 'DEC') {
                        & $raise 'REVIEW' 'decision modificada: requiere revision humana (no se aprueban equivalencias automaticamente)'
                    } else {
                        & $raise 'REVIEW' 'contenido modificado: requiere revision humana (no se aprueban equivalencias ni resumenes automaticamente)'
                    }
                }
            }
        }
        $results += [pscustomobject]@{ id = $b.id; type = $b.type; verdict = $state.v; reasons = @($reasons) }
    }

    foreach ($c in @($CandidateInventory.items)) {
        if (-not $c -or $baseIds.ContainsKey($c.id)) { continue }
        $verdict = 'PASS'
        $reasons = New-Object System.Collections.ArrayList
        [void]$reasons.Add('elemento nuevo en el candidato')
        $srcErr = Test-L4Source -SourceRoot $SourceRoot -Item $c
        if ($srcErr) { $verdict = 'FAIL'; [void]$reasons.Add("candidato: $srcErr") }
        if ($c.sha256 -and $c.sha256 -ne (Get-L4NormalizedHash -Text $c.content)) {
            $verdict = 'FAIL'; [void]$reasons.Add('candidato: sha256 declarado no coincide con su contenido')
        }
        $results += [pscustomobject]@{ id = $c.id; type = $c.type; verdict = $verdict; reasons = @($reasons) }
    }

    $overall = 'PASS'
    if (@($results | Where-Object { $_.verdict -eq 'REVIEW' }).Count -gt 0) { $overall = 'REVIEW' }
    if (@($results | Where-Object { $_.verdict -eq 'FAIL' }).Count -gt 0) { $overall = 'FAIL' }
    return [pscustomobject]@{
        engine   = 'L4'
        overall  = $overall
        baseline = $BaselineInventory.document
        candidate = $CandidateInventory.document
        items    = $results
    }
}

function Get-L4ExitCode {
    param([string]$Overall)
    switch ($Overall) { 'PASS' { return 0 } 'REVIEW' { return 2 } default { return 1 } }
}

if ($MyInvocation.InvocationName -ne '.' -and $Baseline) {
    try {
        if (-not $Candidate -or -not $SourceRoot) { throw 'Se requieren -Candidate y -SourceRoot.' }
        $report = Test-L4Conservation -BaselineInventory (Read-L4Inventory $Baseline) `
            -CandidateInventory (Read-L4Inventory $Candidate) -SourceRoot $SourceRoot -ApprovalsDir $Approvals
    } catch {
        Write-Host "L4 FAIL: error al evaluar la conservacion: $($_.Exception.Message)"
        exit 1
    }
    if ($Json) {
        $report | ConvertTo-Json -Depth 6
    } else {
        foreach ($r in $report.items) {
            Write-Host ("{0,-8} {1,-7} {2}" -f $r.id, $r.verdict, ($r.reasons -join '; '))
        }
        Write-Host "L4 resultado global: $($report.overall)"
    }
    exit (Get-L4ExitCode $report.overall)
}
