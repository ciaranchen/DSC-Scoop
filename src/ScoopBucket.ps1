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
    if ([string]::IsNullOrWhiteSpace($raw)) { throw 'DSC did not provide resource properties on standard input.' }
    $inputObject = ConvertFrom-Json -InputObject $raw -AsHashtable
    if ($inputObject -isnot [System.Collections.IDictionary]) { throw 'Resource input must be a JSON object.' }
    return $inputObject
}

function Invoke-Scoop {
    param([Parameter(Mandatory)][string[]] $Arguments)
    $command = Get-Command scoop -ErrorAction SilentlyContinue
    if ($null -eq $command) { throw 'Scoop was not found on PATH for the account running DSC.' }
    $output = & $command.Source @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) {
        $detail = ($output | ForEach-Object { "$_" }) -join [Environment]::NewLine
        throw "scoop $($Arguments -join ' ') failed with exit code $LASTEXITCODE. $detail"
    }
    return $output
}

function Get-Buckets {
    $json = Invoke-Scoop -Arguments @('export') | Out-String
    if ([string]::IsNullOrWhiteSpace($json)) { throw 'Scoop export returned no bucket data.' }
    $export = ConvertFrom-Json -InputObject $json -AsHashtable
    if ($export -isnot [System.Collections.IDictionary] -or -not $export.Contains('buckets')) {
        throw 'Scoop export did not contain a buckets array.'
    }
    return @($export.buckets)
}

try {
    $properties = Get-InputProperties
    $name = [string]$properties.name
    if ([string]::IsNullOrWhiteSpace($name)) { throw 'Property name must not be empty.' }
    $ensure = if ($properties.Contains('ensure') -and $properties.ensure) { [string]$properties.ensure } else { 'present' }
    if ($ensure -notin @('present', 'absent')) { throw "Unsupported ensure value '$ensure'." }
    $source = if ($properties.Contains('source')) { [string]$properties.source } else { $null }
    $branch = if ($properties.Contains('branch')) { [string]$properties.branch } else { $null }
    $revision = if ($properties.Contains('revision')) { [string]$properties.revision } else { $null }
    if ($ensure -eq 'absent' -and ($source -or $branch -or $revision)) {
        throw 'source, branch, and revision cannot be specified when ensure is absent.'
    }
    if ($branch -and -not $source) { throw 'branch requires source.' }
    if ($revision) { throw 'revision pinning is not supported by Scoop bucket commands yet.' }

    $bucket = @(Get-Buckets | Where-Object { $_.Name -ieq $name } | Select-Object -First 1)
    $current = if ($bucket.Count) {
        $b = @{ name = $name; ensure = 'present' }; if ($bucket[0].Source) { $b.source = [string]$bucket[0].Source }; $b
    } else {
        @{ name = $name; ensure = 'absent' }
    }
    $desired = @{ name = $name; ensure = $ensure; source = $source; branch = $branch; revision = $revision }

    $matches = if ($ensure -eq 'absent') { $current.ensure -eq 'absent' } else {
        $current.ensure -eq 'present' -and (-not $source -or $current.source -eq $source)
    }

    switch ($Operation) {
        'get' { Write-JsonOutput -Value $current }
        'test' { Write-JsonOutput -Value @{ inDesiredState = $matches } }
        'set' {
            if (-not $matches) {
                if ($ensure -eq 'absent') {
                    Invoke-Scoop -Arguments @('bucket', 'rm', $name) | Out-Null
                } elseif ($current.ensure -eq 'absent') {
                    $arguments = @('bucket', 'add', $name)
                    if ($source) { $arguments += $source }
                    Invoke-Scoop -Arguments $arguments | Out-Null
                } else {
                    throw "Bucket '$name' already exists with a different source; Scoop cannot update its source safely."
                }
            }
            $bucket = @(Get-Buckets | Where-Object { $_.Name -ieq $name } | Select-Object -First 1)
            if ($ensure -eq 'present' -and -not $bucket.Count) { throw "Bucket '$name' is still absent after set." }
            if ($ensure -eq 'absent' -and $bucket.Count) { throw "Bucket '$name' is still present after set." }
            $result = if ($bucket.Count) {
                $b = @{ name = $name; ensure = 'present' }; if ($bucket[0].Source) { $b.source = [string]$bucket[0].Source }; $b
            } else {
                @{ name = $name; ensure = 'absent' }
            }
            Write-JsonOutput -Value $result
        }
    }
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
