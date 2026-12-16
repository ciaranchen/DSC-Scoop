[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$mockRoot = Join-Path ([System.IO.Path]::GetTempPath()) "dsc-scoop-tests-$([guid]::NewGuid().ToString('N'))"
$mockBin = Join-Path $mockRoot 'bin'
New-Item -ItemType Directory -Path $mockBin -Force | Out-Null

$env:PATH = "$mockBin;$env:PATH"
$env:DSC_RESOURCE_PATH = $root

$mockScoop = @'
param([Parameter(ValueFromRemainingArguments = $true)][string[]] $Arguments)
if ($Arguments.Count -ge 1 -and $Arguments[0] -eq 'export') {
    '{"buckets":[{"Name":"main","Source":"https://github.com/ScoopInstaller/Main"}],"apps":[{"Name":"git","Version":"2.45.0","Source":"main","Info":""}]}'
    exit 0
}
if ($Arguments.Count -ge 2 -and $Arguments[0] -eq 'config') {
    if ($Arguments[1] -eq 'aria2-enabled') { 'True'; exit 0 }
    "'$($Arguments[1])' is not set"
    exit 0
}
[Console]::Error.WriteLine("Unexpected Scoop command: $($Arguments -join ' ')")
exit 1
'@

try {
    Set-Content -Path (Join-Path $mockBin 'scoop.ps1') -Value $mockScoop -Encoding utf8
    $shim = @"
@echo off
pwsh -NoLogo -NoProfile -NonInteractive -File "%~dp0scoop.ps1" %*
"@
    Set-Content -Path (Join-Path $mockBin 'scoop.cmd') -Value $shim -Encoding ascii -NoNewline

    & (Join-Path $PSScriptRoot '..\scripts\install.ps1')

    $scripts = Get-ChildItem (Join-Path $root 'src') -Filter '*.ps1'
    foreach ($script in $scripts) {
        $parseErrors = $null
        [System.Management.Automation.Language.Parser]::ParseFile($script.FullName, [ref]$null, [ref]$parseErrors) | Out-Null
        if ($parseErrors.Count) { throw "PowerShell syntax errors in $($script.Name): $($parseErrors -join '; ')" }
    }

    $expectedTypes = @('Scoop/Package', 'Scoop/Bucket', 'Scoop/Config')
    $manifestTypes = @(Get-ChildItem $root -Filter 'Scoop.*.dsc.resource.json' | ForEach-Object {
        (Get-Content $_.FullName -Raw | ConvertFrom-Json).type
    })
    foreach ($type in $expectedTypes) {
        if ($type -notin $manifestTypes) { throw "Generated manifest missing resource '$type'." }
    }

    $dscVersion = (& dsc --version 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) { throw 'DSC v3 is not available on PATH.' }
    Write-Host "Testing with $dscVersion"

    $checks = @(
        @{ type = 'Scoop/Package'; input = '{"name":"git"}'; expected = 'present' },
        @{ type = 'Scoop/Bucket'; input = '{"name":"main"}'; expected = 'present' },
        @{ type = 'Scoop/Config'; input = '{"name":"aria2-enabled"}'; expected = 'present' }
    )
    foreach ($check in $checks) {
        $result = & dsc resource get --resource $check.type --input $check.input | ConvertFrom-Json
        if ($LASTEXITCODE -ne 0 -or $result.actualState.ensure -ne $check.expected) {
            throw "Resource get failed for $($check.type): $($result | ConvertTo-Json -Compress)"
        }
        $testInput = if ($check.type -eq 'Scoop/Config') {
            '{"name":"aria2-enabled","ensure":"present","value":"True"}'
        } else {
            $check.input.TrimEnd('}') + ',"ensure":"present"}'
        }
        $testOutput = & dsc resource test --resource $check.type --input $testInput 2>&1
        if ($LASTEXITCODE -ne 0) { throw "Resource test failed for $($check.type): $testOutput" }
        Write-Host "PASS $($check.type) get/test"
    }

    & dsc config test --file (Join-Path $root 'test/dsc-test.yaml')
    if ($LASTEXITCODE -ne 0) { throw 'dsc config test failed.' }
    Write-Host 'PASS dsc config test'
}
finally {
    Remove-Item $mockRoot -Recurse -Force -ErrorAction SilentlyContinue
}
