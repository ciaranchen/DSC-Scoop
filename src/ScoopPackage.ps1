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
    $json = ConvertTo-Json -InputObject $Value -Depth 100 -Compress
    [Console]::Out.WriteLine($json)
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
    $output = & $executable @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) {
        $detail = ($output | ForEach-Object { "$_" }) -join [Environment]::NewLine
        throw "scoop $($Arguments -join ' ') failed with exit code $LASTEXITCODE. $detail"
    }
    return $output
}

function Get-InstalledPackages {
    $json = Invoke-Scoop -Arguments @('export') | Out-String
    if ([string]::IsNullOrWhiteSpace($json)) { return @() }
    $export = ConvertFrom-Json -InputObject $json -AsHashtable
    if ($export -is [System.Collections.IDictionary] -and $export.Contains('apps')) {
        return @($export.apps)
    }
    throw 'Scoop export did not contain an apps array.'
}

function Get-PackageState {
    param([Parameter(Mandatory)][System.Collections.IDictionary] $Properties)

    $name = [string]$Properties.name
    $installed = @(Get-InstalledPackages | Where-Object { $_.Name -ieq $name })
    $active = $installed | Select-Object -First 1

    if ($null -eq $active) {
        return @{ name = $name; ensure = 'absent' }
    }

    $scope = if ([string]$active.Info -match '(^|, )Global install($|, )') { 'global' } else { 'user' }
    $isHeld = [string]$active.Info -match '(^|, )Held package($|, )'

    return @{
        name = $name
        ensure = 'present'
        version = [string]$active.Version
        bucket = [string]$active.Source
        scope = $scope
        hold = $isHeld
    }
}

function Get-DesiredState {
    param([Parameter(Mandatory)][System.Collections.IDictionary] $Properties)

    $name = [string]$Properties.name
    if ([string]::IsNullOrWhiteSpace($name)) { throw 'Property name must not be empty.' }
    $ensure = if ($Properties.Contains('ensure') -and $Properties.ensure) { [string]$Properties.ensure } else { 'present' }
    $scope = if ($Properties.Contains('scope') -and $Properties.scope) { [string]$Properties.scope } else { 'user' }
    $hold = if ($Properties.Contains('hold')) { [bool]$Properties.hold } else { $false }

    if ($ensure -notin @('present', 'absent')) { throw "Unsupported ensure value '$ensure'." }
    if ($scope -notin @('user', 'global')) { throw "Unsupported scope value '$scope'." }
    if ($ensure -eq 'absent' -and ($Properties.Contains('version') -or $hold)) {
        throw 'version and hold cannot be specified when ensure is absent.'
    }

    return @{
        name = $name
        ensure = $ensure
        version = if ($Properties.Contains('version')) { [string]$Properties.version } else { $null }
        bucket = if ($Properties.Contains('bucket')) { [string]$Properties.bucket } else { $null }
        scope = $scope
        hold = $hold
    }
}

function Test-PackageState {
    param($Current, $Desired)

    if ($Desired.ensure -eq 'absent') { return $Current.ensure -eq 'absent' }
    if ($Current.ensure -ne 'present' -or $Current.scope -ne $Desired.scope) { return $false }
    if ($Desired.version -and $Current.version -ne $Desired.version) { return $false }
    if ($Desired.bucket -and $Current.bucket -ne $Desired.bucket) { return $false }
    return $Current.hold -eq $Desired.hold
}

try {
    $properties = Get-InputProperties
    $desired = Get-DesiredState -Properties $properties
    $current = Get-PackageState -Properties $desired

    switch ($Operation) {
        'get' { Write-JsonOutput -Value $current }
        'test' { Write-JsonOutput -Value @{ inDesiredState = (Test-PackageState -Current $current -Desired $desired) } }
        'set' {
            if (-not (Test-PackageState -Current $current -Desired $desired)) {
                $arguments = [System.Collections.Generic.List[string]]::new()
                if ($desired.scope -eq 'global') { $arguments.Add('-g') }
                if ($desired.ensure -eq 'absent') {
                    if ($current.ensure -eq 'present') { $arguments.AddRange(@('uninstall', $desired.name, '-p')) }
                } elseif ($current.ensure -eq 'absent') {
                    if ($desired.version) {
                        $arguments.AddRange(@('install', "$($desired.name)@$($desired.version)"))
                    } else {
                        $arguments.AddRange(@('install', $desired.name))
                    }
                } elseif ($desired.version -and $current.version -ne $desired.version) {
                    $arguments.AddRange(@('install', "$($desired.name)@$($desired.version)"))
                }

                if ($desired.bucket -and $current.bucket -ne $desired.bucket -and $current.ensure -eq 'absent') {
                    $arguments.AddRange(@('bucket', 'add', $desired.bucket))
                }
                if ($desired.hold -ne $current.hold -and $desired.ensure -eq 'present') {
                    $arguments.AddRange(@($(if ($desired.hold) { 'hold' } else { 'unhold' }), $desired.name))
                }
                if ($arguments.Count -gt 0) { Invoke-Scoop -Arguments $arguments.ToArray() | Out-Null }
            }
            $updated = Get-PackageState -Properties $desired
            Write-JsonOutput -Value $updated
        }
    }
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
