$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $scriptDir 'syspass-rpc.ps1')

$repoRoot = Split-Path -Parent $scriptDir
$configPath = Join-Path $repoRoot 'config\syspass-structure.json'
$reportPath = Join-Path $repoRoot 'docs\syspass-structure-seed-report.md'

if (-not (Test-Path $configPath)) {
    throw "Config not found: $configPath"
}

$apiUrl = $env:SYSPASS_API_URL
$authToken = $env:SYSPASS_AUTH_TOKEN
$tokenPass = $env:SYSPASS_TOKEN_PASS
$tokenPassMethods = @(
    'account/create',
    'account/editPass',
    'account/viewPass'
)

if ([string]::IsNullOrWhiteSpace($apiUrl)) {
    throw 'SYSPASS_API_URL is required (example: http://localhost:8081/api.php)'
}
if ([string]::IsNullOrWhiteSpace($authToken)) {
    throw 'SYSPASS_AUTH_TOKEN is required'
}

$config = Get-Content -Raw -Path $configPath | ConvertFrom-Json

function Get-AuthParams {
    param(
        [string]$Method
    )

    $params = @{
        authToken = $authToken
    }

    if ($Method -and ($tokenPassMethods -contains $Method) -and -not [string]::IsNullOrWhiteSpace($tokenPass)) {
        $params.tokenPass = $tokenPass
    }

    return $params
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

    $params = Get-AuthParams -Method $SearchMethod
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

function Ensure-Client {
    param(
        $entry
    )

    $id = Find-ItemIdByName -SearchMethod 'client/search' -Name $entry.name
    if ($null -ne $id -and $id -gt 0) {
        $script:clientReused++
    } else {
        $params = Get-AuthParams -Method 'client/create'
        $params.name = $entry.name
        $params.description = $entry.description
        $params.global = 0

        $response = Invoke-SyspassRpc -Url $apiUrl -Method 'client/create' -Params $params
        $id = [int]$response.result.itemId
        $script:clientCreated++
    }

    $script:clientReport += [PSCustomObject]@{
        Name = $entry.name
        ID   = $id
    }
}

function Ensure-Category {
    param(
        $entry
    )

    $id = Find-ItemIdByName -SearchMethod 'category/search' -Name $entry.name
    if ($null -ne $id -and $id -gt 0) {
        $script:categoryReused++
    } else {
        $params = Get-AuthParams -Method 'category/create'
        $params.name = $entry.name
        $params.description = $entry.description

        $response = Invoke-SyspassRpc -Url $apiUrl -Method 'category/create' -Params $params
        $id = [int]$response.result.itemId
        $script:categoryCreated++
    }

    $script:categoryReport += [PSCustomObject]@{
        Name = $entry.name
        ID   = $id
    }
}

function Ensure-UserGroup {
    param(
        $entry
    )

    $id = Find-ItemIdByName -SearchMethod 'userGroup/search' -Name $entry.name
    if ($null -ne $id -and $id -gt 0) {
        $script:userGroupReused++
    } else {
        $params = Get-AuthParams -Method 'userGroup/create'
        $params.name = $entry.name
        $params.description = $entry.description
        $params.usersId = @()

        $response = Invoke-SyspassRpc -Url $apiUrl -Method 'userGroup/create' -Params $params
        $id = [int]$response.result.itemId
        $script:userGroupCreated++
    }

    $script:userGroupReport += [PSCustomObject]@{
        Name = $entry.name
        ID   = $id
    }
}

$script:clientCreated = 0
$script:clientReused = 0
$script:categoryCreated = 0
$script:categoryReused = 0
$script:userGroupCreated = 0
$script:userGroupReused = 0

$script:clientReport = @()
$script:categoryReport = @()
$script:userGroupReport = @()

$clients = @($config.clients)
$categories = @($config.categories)
$userGroups = @($config.userGroups)

foreach ($client in $clients) {
    Ensure-Client -entry $client
}

foreach ($category in $categories) {
    Ensure-Category -entry $category
}

foreach ($group in $userGroups) {
    Ensure-UserGroup -entry $group
}

$timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'

$builder = New-Object System.Text.StringBuilder
$null = $builder.AppendLine('# sysPass Structure Seed Report')
$null = $builder.AppendLine()
$null = $builder.AppendLine("Captured: $timestamp")
$null = $builder.AppendLine("API URL: $apiUrl")
$null = $builder.AppendLine()
$null = $builder.AppendLine('## Summary')
$null = $builder.AppendLine()
$null = $builder.AppendLine("- Clients: created $clientCreated, reused $clientReused")
$null = $builder.AppendLine("- Categories: created $categoryCreated, reused $categoryReused")
$null = $builder.AppendLine("- User Groups: created $userGroupCreated, reused $userGroupReused")
$null = $builder.AppendLine()

function Add-Table {
    param(
        [System.Text.StringBuilder]$Builder,
        [string]$Title,
        [array]$Items
    )

    $null = $Builder.AppendLine("## $Title")
    $null = $Builder.AppendLine()
    $null = $Builder.AppendLine('| Name | ID |')
    $null = $Builder.AppendLine('| --- | --- |')
    foreach ($item in $Items) {
        $null = $Builder.AppendLine("| $($item.Name) | $($item.ID) |")
    }
    $null = $Builder.AppendLine()
}

Add-Table -Builder $builder -Title 'Clients' -Items $clientReport
Add-Table -Builder $builder -Title 'Categories' -Items $categoryReport
Add-Table -Builder $builder -Title 'User Groups' -Items $userGroupReport

Set-Content -Path $reportPath -Value $builder.ToString() -Encoding ASCII
Write-Host "Wrote report to $reportPath"
