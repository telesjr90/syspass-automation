$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = Split-Path -Parent $scriptDir
$docsDir = Join-Path $repoRoot 'docs'
$outputPath = Join-Path $docsDir 'syspass-db-schema-capture.md'

if (-not (Test-Path $docsDir)) {
    New-Item -ItemType Directory -Path $docsDir -Force | Out-Null
}

function Invoke-ComposeExec {
    param(
        [string[]]$ExecArgs
    )

    $previousErrorActionPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $output = & docker compose exec -T @ExecArgs 2>&1
        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
    $outputText = ($output -join "`n").TrimEnd()

    if ($exitCode -ne 0) {
        if ($outputText) {
            Write-Error $outputText
        }
        exit $exitCode
    }

    return $outputText
}

function Get-SysPassDbName {
    param([string]$showDatabasesOutput)

    $dbNames = @()
    foreach ($line in ($showDatabasesOutput -split '\r?\n')) {
        $trimmed = $line.Trim()
        if (-not $trimmed) {
            continue
        }
        if ($trimmed -match '^\|\s*(.+?)\s*\|$') {
            $name = $Matches[1].Trim()
            if ($name -and $name -ne 'Database' -and $name -match '^[A-Za-z0-9_]+$') {
                $dbNames += $name
            }
            continue
        }
        if ($trimmed.StartsWith('+') -or $trimmed -eq 'Database') {
            continue
        }
        if ($trimmed -match '^[A-Za-z0-9_]+$') {
            $dbNames += $trimmed
        }
    }

    $systemDbs = @('information_schema', 'mysql', 'performance_schema', 'sys')
    $candidate = $dbNames | Where-Object { $systemDbs -notcontains $_ -and $_ -match 'syspass' } | Select-Object -First 1
    return $candidate
}

function Add-Section {
    param(
        [System.Text.StringBuilder]$Builder,
        [string]$Title,
        [string]$Command,
        [string]$Output
    )

    $null = $Builder.AppendLine("## $Title")
    $null = $Builder.AppendLine()
    $null = $Builder.AppendLine('Command:')
    $null = $Builder.AppendLine('```powershell')
    $null = $Builder.AppendLine($Command)
    $null = $Builder.AppendLine('```')
    $null = $Builder.AppendLine()
    $null = $Builder.AppendLine('Output:')
    $null = $Builder.AppendLine('```text')
    if ($Output) {
        $null = $Builder.AppendLine($Output)
    }
    $null = $Builder.AppendLine('```')
    $null = $Builder.AppendLine()
}

$cmdShowDatabases = 'docker compose exec -T db mysql -uroot -psyspass -e "SHOW DATABASES;"'
$outputShowDatabases = Invoke-ComposeExec -ExecArgs @('db', 'mysql', '-uroot', '-psyspass', '-e', 'SHOW DATABASES;')

$dbName = Get-SysPassDbName -showDatabasesOutput $outputShowDatabases
$fallbackUsed = $false
if (-not $dbName) {
    $dbName = 'syspass'
    $fallbackUsed = $true
}

$cmdShowTables = 'docker compose exec -T db mysql -uroot -psyspass -D ' + $dbName + ' -e "SHOW TABLES;"'
$outputShowTables = Invoke-ComposeExec -ExecArgs @('db', 'mysql', '-uroot', '-psyspass', '-D', $dbName, '-e', 'SHOW TABLES;')

$cmdDump = 'docker compose exec -T db sh -lc "mysqldump -uroot -psyspass --no-data --skip-comments --compact ' + $dbName + '"'
$outputDump = Invoke-ComposeExec -ExecArgs @('db', 'sh', '-lc', "mysqldump -uroot -psyspass --no-data --skip-comments --compact $dbName")

$timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'
$dbNote = if ($fallbackUsed) {
    "Database used: $dbName (fallback; no sysPass-like database found)"
} else {
    "Database used: $dbName (detected from SHOW DATABASES)"
}

$builder = New-Object System.Text.StringBuilder
$null = $builder.AppendLine('# sysPass DB Schema Capture')
$null = $builder.AppendLine()
$null = $builder.AppendLine("Captured: $timestamp")
$null = $builder.AppendLine($dbNote)
$null = $builder.AppendLine()

Add-Section -Builder $builder -Title 'SHOW DATABASES' -Command $cmdShowDatabases -Output $outputShowDatabases
Add-Section -Builder $builder -Title "SHOW TABLES ($dbName)" -Command $cmdShowTables -Output $outputShowTables
Add-Section -Builder $builder -Title "mysqldump --no-data ($dbName)" -Command $cmdDump -Output $outputDump

Set-Content -Path $outputPath -Value $builder.ToString() -Encoding ASCII
Write-Host "Wrote schema capture to $outputPath"
