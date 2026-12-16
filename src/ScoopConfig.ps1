[CmdletBinding()]
param(
    [Parameter(Mandatory, Position = 0)]
    [ValidateSet('get', 'set', 'test')]
    [string] $Operation
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Write-JsonOutput {
    param([Parameter(Mandatory)] $Value)
    [Console]::Out.WriteLine((ConvertTo-Json -InputObject $Value -Depth 100 -Compress))
}

function Get-InputProperties {
    $raw = [Console]::In.ReadToEnd()
    if ([string]::IsNullOrWhiteSpace($raw)) {
        throw 'DSC did not provide resource properties on standard input.'
    }

    $inputObject = ConvertFrom-Json -InputObject $raw -AsHashtable
    if ($inputObject -isnot [System.Collections.IDictionary]) {
        throw 'Resource input must be a JSON object.'
    }

    return $inputObject
}

function Get-ScoopExecutable {
    $command = Get-Command scoop -ErrorAction SilentlyContinue
    if ($null -eq $command) {
        throw 'Scoop was not found on PATH for the account running DSC.'
    }

    return $command.Source
}

function Invoke-Scoop {
    param([Parameter(Mandatory)][string[]] $Arguments)

    $executable = Get-ScoopExecutable
    $output = & $executable @Arguments *>&1
    if ($LASTEXITCODE -ne 0) {
        $detail = ($output | ForEach-Object { "$_" }) -join [Environment]::NewLine
        throw "scoop $($Arguments -join ' ') failed with exit code $LASTEXITCODE. $detail"
    }
    return $output
}

function Get-ConfigValue {
    param([Parameter(Mandatory)][string] $Name)

    $output = Invoke-Scoop -Arguments @('config', $Name) | Out-String

    # Scoop outputs "'name' is not set" when no custom value exists.
    $notSetPattern = "^\s*'$([regex]::Escape($Name))' is not set\s*$"
    if ($output -match $notSetPattern) {
        return $null
    }

    return $output.Trim()
}

function Get-ConfigState {
    param([Parameter(Mandatory)][System.Collections.IDictionary] $Properties)

    $name = [string]$Properties.name
    $value = Get-ConfigValue -Name $name

    if ($null -eq $value) {
        return @{ name = $name; ensure = 'absent' }
    }

    return @{ name = $name; ensure = 'present'; value = $value }
}

function Get-DesiredState {
    param([Parameter(Mandatory)][System.Collections.IDictionary] $Properties)

    $name = [string]$Properties.name
    if ([string]::IsNullOrWhiteSpace($name)) { throw 'Property name must not be empty.' }
    $ensure = $null
    if ($Properties.Contains('ensure') -and $null -ne $Properties.ensure) {
        $ensure = [string]$Properties.ensure
        if ($ensure -notin @('present', 'absent')) { throw "Unsupported ensure value '$ensure'." }
    }

    if ($ensure -eq 'present' -and -not $Properties.Contains('value')) {
        throw 'Property value is required when ensure is present.'
    }

    if ($ensure -eq 'absent' -and $Properties.Contains('value')) {
        throw 'Property value cannot be specified when ensure is absent.'
    }

    return @{
        name   = $name
        ensure = $ensure
        value  = if ($Properties.Contains('value')) { [string]$Properties.value } else { $null }
    }
}

function Test-ConfigState {
    param($Current, $Desired)

    if ($Desired.ensure -eq 'absent') { return $Current.ensure -eq 'absent' }
    if ($Current.ensure -ne 'present') { return $false }
    return $Current.value -eq $Desired.value
}

try {
    $properties = Get-InputProperties
    if ($Operation -eq 'get') {
        $desired = @{ name = [string]$properties.name }
        if ([string]::IsNullOrWhiteSpace($desired.name)) { throw 'Property name must not be empty.' }
    } else {
        $desired = Get-DesiredState -Properties $properties
    }
    $current = Get-ConfigState -Properties $desired

    switch ($Operation) {
        'get' { Write-JsonOutput -Value $current }
        'test' { Write-JsonOutput -Value @{ inDesiredState = (Test-ConfigState -Current $current -Desired $desired) } }
        'set' {
            if (-not (Test-ConfigState -Current $current -Desired $desired)) {
                if ($desired.ensure -eq 'absent') {
                    Invoke-Scoop -Arguments @('config', 'rm', $desired.name) | Out-Null
                } else {
                    Invoke-Scoop -Arguments @('config', $desired.name, $desired.value) | Out-Null
                }
            }
            $updated = Get-ConfigState -Properties $desired
            Write-JsonOutput -Value $updated
        }
    }
} catch {
    Write-JsonOutput -Value @{ error = $_.Exception.Message }
    exit 1
}