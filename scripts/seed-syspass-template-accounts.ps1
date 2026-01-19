param(
    [switch]$MatrixMode
)

$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $scriptDir 'syspass-rpc.ps1')

$repoRoot = Split-Path -Parent $scriptDir
$templateConfigPath = Join-Path $repoRoot 'config\syspass-template-accounts.json'
$structureConfigPath = Join-Path $repoRoot 'config\syspass-structure.json'
$reportPath = Join-Path $repoRoot 'docs\syspass-template-accounts-report.md'

if (-not (Test-Path $templateConfigPath)) {
    throw "Config not found: $templateConfigPath"
}
if (-not (Test-Path $structureConfigPath)) {
    throw "Config not found: $structureConfigPath"
}

$apiUrl = $env:SYSPASS_API_URL
$authToken = $env:SYSPASS_AUTH_TOKEN
$tokenPass = $env:SYSPASS_TOKEN_PASS

if ([string]::IsNullOrWhiteSpace($apiUrl)) {
    throw 'SYSPASS_API_URL is required (example: http://localhost:8081/api.php)'
}
if ([string]::IsNullOrWhiteSpace($authToken)) {
    throw 'SYSPASS_AUTH_TOKEN is required'
}
if ([string]::IsNullOrWhiteSpace($tokenPass)) {
    throw 'SYSPASS_TOKEN_PASS is required for account/create'
}

$templateConfigRaw = Get-Content -Raw -Path $templateConfigPath | ConvertFrom-Json
$structureConfig = Get-Content -Raw -Path $structureConfigPath | ConvertFrom-Json

$templates = @()
$matrixTemplate = $null

if ($templateConfigRaw -is [System.Collections.IEnumerable] -and -not ($templateConfigRaw -is [pscustomobject])) {
    $templates = @($templateConfigRaw)
} else {
    if ($null -ne $templateConfigRaw.templates) {
        $templates = @($templateConfigRaw.templates)
    }
    if ($null -ne $templateConfigRaw.matrixTemplate) {
        $matrixTemplate = $templateConfigRaw.matrixTemplate
    }
}

$defaultTemplate = [PSCustomObject]@{
    name = 'TEMPLATE - <CLIENT> - <CATEGORY> - Shared Vault'
    client = '<CLIENT>'
    category = '<CATEGORY>'
    userGroup = '<USERGROUP>'
    login = 'template'
    url = 'https://example.invalid'
    notes = 'Template placeholder. Replace with real credential entry. Owner group: <USERGROUP>. Client: <CLIENT>. Category: <CATEGORY>.'
}

function Replace-Tokens {
    param(
        [string]$Value,
        [string]$Client,
        [string]$Category,
        [string]$UserGroup
    )

    if ($null -eq $Value) {
        return $null
    }

    $out = $Value.Replace('<CLIENT>', $Client)
    $out = $out.Replace('<CATEGORY>', $Category)
    $out = $out.Replace('<USERGROUP>', $UserGroup)
    return $out
}

function Resolve-TemplateEntry {
    param(
        $Template,
        [string]$Client,
        [string]$Category,
        [string]$UserGroup
    )

    $loginValue = if ($null -ne $Template.login -and $Template.login -ne '') { $Template.login } else { 'template' }
    $urlValue = if ($null -ne $Template.url -and $Template.url -ne '') { $Template.url } else { 'https://example.invalid' }
    $notesValue = if ($null -ne $Template.notes -and $Template.notes -ne '') { $Template.notes } else { $defaultTemplate.notes }

    $resolved = [PSCustomObject]@{
        name = Replace-Tokens -Value $Template.name -Client $Client -Category $Category -UserGroup $UserGroup
        client = Replace-Tokens -Value $Template.client -Client $Client -Category $Category -UserGroup $UserGroup
        category = Replace-Tokens -Value $Template.category -Client $Client -Category $Category -UserGroup $UserGroup
        userGroup = Replace-Tokens -Value $Template.userGroup -Client $Client -Category $Category -UserGroup $UserGroup
        login = Replace-Tokens -Value $loginValue -Client $Client -Category $Category -UserGroup $UserGroup
        url = Replace-Tokens -Value $urlValue -Client $Client -Category $Category -UserGroup $UserGroup
        notes = Replace-Tokens -Value $notesValue -Client $Client -Category $Category -UserGroup $UserGroup
    }

    foreach ($field in @('name','client','category','userGroup','login','url','notes')) {
        if ($resolved.$field -match '<CLIENT>|<CATEGORY>|<USERGROUP>') {
            throw "Unresolved token in template field '$field': $($resolved.$field)"
        }
    }

    return $resolved
}

function Get-MatrixMappings {
    param(
        [string[]]$AllCategories
    )

    # Mapping rules for -MatrixMode:
    # - Staff groups map to their region client with all categories.
    # - Contractor groups map to contractor clients with Operations + Implementation.
    $contractorCategories = $AllCategories | Where-Object { $_ -in @('Operations', 'Implementation') }
    if (-not $contractorCategories) {
        $contractorCategories = $AllCategories
    }

    return @(
        @{ UserGroup = 'Staff_HQ_NorthAmerica'; Client = 'HQ NorthAmerica'; Categories = $AllCategories }
        @{ UserGroup = 'Staff_UK'; Client = 'UK_Staff'; Categories = $AllCategories }
        @{ UserGroup = 'Staff_DE_Germany'; Client = 'DE_Germany_Staff'; Categories = $AllCategories }
        @{ UserGroup = 'Staff_PT_Portugal'; Client = 'PT_Portugal_Staff'; Categories = $AllCategories }
        @{ UserGroup = 'Staff_AU'; Client = 'AU_Staff'; Categories = $AllCategories }
        @{ UserGroup = 'Contractors_Global'; Client = 'Global_Contractors'; Categories = $contractorCategories }
        @{ UserGroup = 'Contractors_Agencies_Vendors'; Client = 'Agencies_&_Vendors'; Categories = $contractorCategories }
    )
}

$clientNames = @($structureConfig.clients | ForEach-Object { $_.name })
$categoryNames = @($structureConfig.categories | ForEach-Object { $_.name })
$userGroupNames = @($structureConfig.userGroups | ForEach-Object { $_.name })

$generatedTemplates = @()

if ($MatrixMode) {
    $matrixBase = $matrixTemplate
    if ($null -eq $matrixBase) {
        $matrixBase = $defaultTemplate
    }

    foreach ($rule in (Get-MatrixMappings -AllCategories $categoryNames)) {
        if ($userGroupNames -notcontains $rule.UserGroup) {
            Write-Host "Skipping matrix rule (missing user group): $($rule.UserGroup)"
            continue
        }
        if ($clientNames -notcontains $rule.Client) {
            Write-Host "Skipping matrix rule (missing client): $($rule.Client)"
            continue
        }
        foreach ($category in $rule.Categories) {
            if ($categoryNames -notcontains $category) {
                Write-Host "Skipping matrix category (missing category): $category"
                continue
            }
            $generatedTemplates += Resolve-TemplateEntry -Template $matrixBase -Client $rule.Client -Category $category -UserGroup $rule.UserGroup
        }
    }
}

foreach ($template in $templates) {
    $generatedTemplates += Resolve-TemplateEntry -Template $template -Client $template.client -Category $template.category -UserGroup $template.userGroup
}

$dedupedTemplates = @()
$seen = @{}
foreach ($entry in $generatedTemplates) {
    $key = ($entry.name + '|' + $entry.client + '|' + $entry.category + '|' + $entry.userGroup).ToLowerInvariant()
    if (-not $seen.ContainsKey($key)) {
        $seen[$key] = $true
        $dedupedTemplates += $entry
    }
}

$script:apiErrors = @()

function Invoke-RpcSafe {
    param(
        [string]$Method,
        [hashtable]$Params
    )

    try {
        return Invoke-SyspassRpc -Url $apiUrl -Method $Method -Params $Params
    } catch {
        $script:apiErrors += [PSCustomObject]@{
            Method = $Method
            Error  = $_.Exception.Message
        }
        throw
    }
}

function Get-AuthParams {
    param(
        [string]$Method
    )

    $params = @{
        authToken = $authToken
    }

    if ($Method -eq 'account/create') {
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

$clientIdCache = @{}
$categoryIdCache = @{}
$userGroupIdCache = @{}

function Resolve-IdByName {
    param(
        [string]$SearchMethod,
        [string]$Name,
        [hashtable]$Cache
    )

    if ($Cache.ContainsKey($Name)) {
        return $Cache[$Name]
    }

    $params = Get-AuthParams -Method $SearchMethod
    $params.text = $Name
    $params.count = 200
    $response = Invoke-RpcSafe -Method $SearchMethod -Params $params
    $items = Get-ResultArray -response $response
    $match = $items | Where-Object { $_.name -ceq $Name } | Select-Object -First 1
    $id = if ($null -ne $match) { [int]$match.id } else { $null }
    $Cache[$Name] = $id
    return $id
}

function Find-AccountId {
    param(
        [string]$Name,
        [int]$ClientId,
        [int]$CategoryId,
        [int]$UserGroupId
    )

    $params = Get-AuthParams -Method 'account/search'
    $params.text = $Name
    $params.clientId = $ClientId
    $params.categoryId = $CategoryId
    $params.count = 200

    $response = Invoke-RpcSafe -Method 'account/search' -Params $params
    $items = Get-ResultArray -response $response
    if (-not $items) {
        return $null
    }

    $matches = $items | Where-Object { $_.name -ceq $Name }
    if ($matches) {
        $matches = $matches | Where-Object {
            ($null -eq $_.clientId -or $_.clientId -eq $ClientId) -and
            ($null -eq $_.categoryId -or $_.categoryId -eq $CategoryId) -and
            ($null -eq $_.userGroupId -or $_.userGroupId -eq $UserGroupId)
        }
    }

    $match = $matches | Select-Object -First 1
    return if ($null -ne $match) { [int]$match.id } else { $null }
}

$createdCount = 0
$reusedCount = 0
$skippedCount = 0
$createdReport = @()

try {
    foreach ($entry in $dedupedTemplates) {
        $clientId = Resolve-IdByName -SearchMethod 'client/search' -Name $entry.client -Cache $clientIdCache
        $categoryId = Resolve-IdByName -SearchMethod 'category/search' -Name $entry.category -Cache $categoryIdCache
        $userGroupId = Resolve-IdByName -SearchMethod 'userGroup/search' -Name $entry.userGroup -Cache $userGroupIdCache

        if (-not $clientId -or -not $categoryId -or -not $userGroupId) {
            Write-Host "Skipping template (missing IDs): $($entry.name)"
            $skippedCount++
            continue
        }

        $existingId = Find-AccountId -Name $entry.name -ClientId $clientId -CategoryId $categoryId -UserGroupId $userGroupId
        if ($existingId) {
            $reusedCount++
            continue
        }

        $params = Get-AuthParams -Method 'account/create'
        $params.name = $entry.name
        $params.categoryId = $categoryId
        $params.clientId = $clientId
        $params.login = $entry.login
        $params.pass = 'CHANGE_ME'
        $params.url = $entry.url
        $params.notes = $entry.notes
        $params.isPrivate = 0
        $params.isPrivateGroup = 0
        $params.userGroupId = $userGroupId

        $response = Invoke-RpcSafe -Method 'account/create' -Params $params
        $accountId = [int]$response.result.itemId
        $createdCount++

        $createdReport += [PSCustomObject]@{
            Name = $entry.name
            Client = $entry.client
            Category = $entry.category
            UserGroup = $entry.userGroup
            AccountId = $accountId
        }
    }
} catch {
    if ($script:apiErrors.Count -gt 0) {
        Write-Host 'API mismatch detected. Methods attempted:'
        foreach ($err in $script:apiErrors) {
            Write-Host " - $($err.Method): $($err.Error)"
        }
    }
    throw
}

$timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'

$builder = New-Object System.Text.StringBuilder
$null = $builder.AppendLine('# sysPass Template Accounts Report')
$null = $builder.AppendLine()
$null = $builder.AppendLine("Captured: $timestamp")
$null = $builder.AppendLine("API URL: $apiUrl")
$null = $builder.AppendLine()
$null = $builder.AppendLine('## Summary')
$null = $builder.AppendLine()
$null = $builder.AppendLine("- Created: $createdCount")
$null = $builder.AppendLine("- Reused: $reusedCount")
$null = $builder.AppendLine("- Skipped (missing IDs): $skippedCount")
$null = $builder.AppendLine()

$null = $builder.AppendLine('## Created Accounts')
$null = $builder.AppendLine()
$null = $builder.AppendLine('| Name | Client | Category | User Group | Account ID |')
$null = $builder.AppendLine('| --- | --- | --- | --- | --- |')
foreach ($item in $createdReport) {
    $null = $builder.AppendLine("| $($item.Name) | $($item.Client) | $($item.Category) | $($item.UserGroup) | $($item.AccountId) |")
}
$null = $builder.AppendLine()

Set-Content -Path $reportPath -Value $builder.ToString() -Encoding ASCII
Write-Host "Wrote report to $reportPath"
