$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $scriptDir 'syspass-rpc.ps1')

$repoRoot = Split-Path -Parent $scriptDir
$configPath = Join-Path $repoRoot 'config\syspass-structure.json'
$reportPath = Join-Path $repoRoot 'docs\syspass-structure-verify.md'

if (-not (Test-Path $configPath)) {
    throw "Config not found: $configPath"
}

$apiUrl = $env:SYSPASS_API_URL
$authToken = $env:SYSPASS_AUTH_TOKEN

if ([string]::IsNullOrWhiteSpace($apiUrl)) {
    throw 'SYSPASS_API_URL is required (example: http://localhost:8081/api.php)'
}
if ([string]::IsNullOrWhiteSpace($authToken)) {
    throw 'SYSPASS_AUTH_TOKEN is required'
}

$config = Get-Content -Raw -Path $configPath | ConvertFrom-Json

function Get-AuthParams {
    return @{
        authToken = $authToken
    }
}

function Get-ResultArray {
    param(
        $response
    )

    if ($null -eq $response -or $null -eq $response.result) {
        return @()
    }

    return @($response.result.result)
}

function Find-ItemIdByName {
    param(
        [string]$SearchMethod,
        [string]$Name
    )

    $params = Get-AuthParams
    $params.text = $Name
    $params.count = 200

    $response = Invoke-SyspassRpc -Url $apiUrl -Method $SearchMethod -Params $params
    $items = Get-ResultArray -response $response
    if (-not $items) {
        return $null
    }

    $match = $items | Where-Object { $_.name -ceq $Name } | Select-Object -First 1
    if ($null -ne $match) {
        return [int]$match.id
    }

    return $null
}

function Verify-Items {
    param(
        [array]$Items,
        [string]$SearchMethod
    )

    $results = @()
    foreach ($entry in $Items) {
        $id = Find-ItemIdByName -SearchMethod $SearchMethod -Name $entry.name
        $status = if ($null -ne $id -and $id -gt 0) { 'FOUND' } else { 'MISSING' }
        $results += [PSCustomObject]@{
            Name   = $entry.name
            Status = $status
            ID     = if ($id) { $id } else { '' }
        }
    }

    return $results
}

$clients = @($config.clients)
$categories = @($config.categories)
$userGroups = @($config.userGroups)

$clientReport = Verify-Items -Items $clients -SearchMethod 'client/search'
$categoryReport = Verify-Items -Items $categories -SearchMethod 'category/search'
$userGroupReport = Verify-Items -Items $userGroups -SearchMethod 'userGroup/search'

function Get-Counts {
    param(
        [array]$Items
    )

    $found = ($Items | Where-Object { $_.Status -eq 'FOUND' }).Count
    $missing = ($Items | Where-Object { $_.Status -eq 'MISSING' }).Count
    return @{
        Found = $found
        Missing = $missing
    }
}

$clientCounts = Get-Counts -Items $clientReport
$categoryCounts = Get-Counts -Items $categoryReport
$userGroupCounts = Get-Counts -Items $userGroupReport

Write-Host 'Clients'
$clientReport | Format-Table Name, Status, ID -AutoSize
Write-Host ''
Write-Host 'Categories'
$categoryReport | Format-Table Name, Status, ID -AutoSize
Write-Host ''
Write-Host 'User Groups'
$userGroupReport | Format-Table Name, Status, ID -AutoSize

$timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'

$builder = New-Object System.Text.StringBuilder
$null = $builder.AppendLine('# sysPass Structure Verification')
$null = $builder.AppendLine()
$null = $builder.AppendLine("Captured: $timestamp")
$null = $builder.AppendLine("API URL: $apiUrl")
$null = $builder.AppendLine()
$null = $builder.AppendLine('## Summary')
$null = $builder.AppendLine()
$null = $builder.AppendLine("- Clients: found $($clientCounts.Found), missing $($clientCounts.Missing)")
$null = $builder.AppendLine("- Categories: found $($categoryCounts.Found), missing $($categoryCounts.Missing)")
$null = $builder.AppendLine("- User Groups: found $($userGroupCounts.Found), missing $($userGroupCounts.Missing)")
$null = $builder.AppendLine()

function Add-Table {
    param(
        [System.Text.StringBuilder]$Builder,
        [string]$Title,
        [array]$Items
    )

    $null = $Builder.AppendLine("## $Title")
    $null = $Builder.AppendLine()
    $null = $Builder.AppendLine('| Name | Status | ID |')
    $null = $Builder.AppendLine('| --- | --- | --- |')
    foreach ($item in $Items) {
        $null = $Builder.AppendLine("| $($item.Name) | $($item.Status) | $($item.ID) |")
    }
    $null = $Builder.AppendLine()
}

Add-Table -Builder $builder -Title 'Clients' -Items $clientReport
Add-Table -Builder $builder -Title 'Categories' -Items $categoryReport
Add-Table -Builder $builder -Title 'User Groups' -Items $userGroupReport

Set-Content -Path $reportPath -Value $builder.ToString() -Encoding ASCII
Write-Host "Wrote report to $reportPath"
