<#
.SYNOPSIS
    Installs DSC-Scoop resource manifests for the current machine.

.DESCRIPTION
    Reads manifest templates, replaces __INSTALL_PATH__ with the absolute
    path of this project, and writes the final resource manifests to the
    project root.  The caller must add the project root to the
    DSC_RESOURCE_PATH environment variable (or to PATH) for DSC to
    discover the resources.

    Recommended persistent setup:
        [Environment]::SetEnvironmentVariable(
            'DSC_RESOURCE_PATH',
            '<project-root>',
            'User'
        )

.EXAMPLE
    .\scripts\install.ps1

    Generates the manifest files and prints setup instructions.
#>

[CmdletBinding()]
param(
    # Skip generation and show setup instructions only.
    [switch] $SkipGeneration
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$SCRIPT_DIR = Split-Path -Parent $MyInvocation.MyCommand.Path
$ROOT       = Resolve-Path (Join-Path $SCRIPT_DIR '..')

if (-not $SkipGeneration) {
    $templates = Get-ChildItem (Join-Path $ROOT 'manifests') -Filter '*.template'

    if (-not $templates) {
        Write-Error 'No manifest templates found in manifests/.  Is the clone complete?'
        exit 1
    }

    foreach ($tpl in $templates) {
        $destName = $tpl.Name -replace '\.template$', ''
        $destPath = Join-Path $ROOT $destName

        $content = Get-Content $tpl.FullName -Raw
        $content = $content -replace '__INSTALL_PATH__', ([string]$ROOT).Replace('\', '\\')

        Set-Content -Path $destPath -Value $content -NoNewline
        Write-Host "  ✓  $destName" -ForegroundColor Green
    }

    Write-Host ''
    Write-Host 'Manifests written to project root.' -ForegroundColor Green
}

Write-Host ''
Write-Host '── Setup ───────────────────────────────────────────────' -ForegroundColor Cyan
Write-Host 'Add the project root to DSC_RESOURCE_PATH so DSC can'
Write-Host 'find the resource manifests:'
Write-Host ''
Write-Host '  PowerShell (current session):' -ForegroundColor Yellow
Write-Host "    `$env:DSC_RESOURCE_PATH += ';$ROOT'"
Write-Host ''
Write-Host '  PowerShell (persistent – recommended):' -ForegroundColor Yellow
Write-Host "    [Environment]::SetEnvironmentVariable('DSC_RESOURCE_PATH', '$ROOT', 'User')"
Write-Host ''
Write-Host 'After setup, verify with:' -ForegroundColor Cyan
Write-Host '  dsc resource list Scoop/*'
Write-Host ''