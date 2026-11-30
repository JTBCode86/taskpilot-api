$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$composeFile = Join-Path $repo 'compose.yaml'
$id = [Guid]::NewGuid().ToString('N')
$sourceProject = "taskpilot-restore-source-$id"
$restoreProject = "taskpilot-restore-test-$id"
$invalidProject = "taskpilot-restore-invalid-$id"
$collisionProject = "taskpilot-restore-collision-$id"
$stoppedProject = "taskpilot-restore-stopped-$id"
$fixture = Join-Path ([System.IO.Path]::GetTempPath()) "taskpilot-backup-test-$id"
$originalProject = $env:COMPOSE_PROJECT_NAME
$originalPassword = $env:MSSQL_SA_PASSWORD
$env:MSSQL_SA_PASSWORD = 'LocalBackupTest_123Aa'
$env:COMPOSE_PROJECT_NAME = $sourceProject
$fixtureCreated = $false
$sourceStarted = $false
$restoreStarted = $false
$invalidStarted = $false
$collisionCreated = $false
$stoppedContainer = $null

function Invoke-Compose([string] $project, [string[]] $composeArgs) {
    & docker compose -p $project -f $composeFile @composeArgs
    if ($LASTEXITCODE -ne 0) { throw "Docker Compose failed for $project." }
}

function Invoke-Sql([string] $project, [string] $query) {
    $encodedSql = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($query))
    $command = "export SQLCMDPASSWORD=`$MSSQL_SA_PASSWORD; echo $encodedSql | base64 -d | /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b -d TaskPilotDB"
    & docker compose -p $project -f $composeFile exec -T db /bin/bash -c $command
    if ($LASTEXITCODE -ne 0) { throw "SQL assertion failed for $project." }
}

function Assert-Failure([scriptblock] $action) {
    $failed = $false
    try { & $action } catch { $failed = $true }
    if (-not $failed) { throw 'Expected the operation to fail.' }
}

try {
    if (Test-Path -LiteralPath $fixture) { throw "Temporary test path already exists: $fixture" }
    foreach ($project in @($sourceProject, $restoreProject, $invalidProject, $collisionProject, $stoppedProject)) {
        foreach ($resource in @('container', 'volume', 'network')) {
            $listArgs = @('ls', '-q', '--filter', "label=com.docker.compose.project=$project")
            if ($resource -eq 'container') { $listArgs += '--all' }
            $existing = @(& docker $resource @listArgs)
            if ($LASTEXITCODE -ne 0 -or $existing.Count -gt 0) { throw "Cannot use test project $project; Docker ${resource}s may already exist." }
        }
    }
    $volumeNames = @(& docker volume ls --format '{{.Name}}')
    if ($LASTEXITCODE -ne 0) { throw 'Could not inspect Docker volumes.' }
    $networkNames = @(& docker network ls --format '{{.Name}}')
    if ($LASTEXITCODE -ne 0) { throw 'Could not inspect Docker networks.' }
    foreach ($project in @($sourceProject, $restoreProject, $invalidProject, $collisionProject, $stoppedProject)) {
        if ($volumeNames -contains "${project}_sql_data" -or $networkNames -contains "${project}_default") {
            throw "Cannot use test project $project; its volume or network already exists."
        }
    }
    New-Item -ItemType Directory -Path $fixture | Out-Null
    $fixtureCreated = $true
    $backup = Join-Path $fixture 'backup.bak'
    $invalid = Join-Path $fixture 'invalid.bak'

    $sourceStarted = $true
    Invoke-Compose $sourceProject @('up', '-d', 'db')
    Invoke-Compose $sourceProject @('run', '--rm', '--no-deps', 'db-init')
    Invoke-Sql $sourceProject "INSERT INTO dbo.Tasks (UserId, StatusId, Title, PriorityLevel) VALUES (1, 1, N'backup sentinel', 1);"
    & (Join-Path $repo 'docker\Backup-Database.ps1') -Destination $backup
    if (-not (Test-Path -LiteralPath $backup -PathType Leaf)) { throw 'Backup file was not created.' }
    $hash = (Get-FileHash -LiteralPath $backup -Algorithm SHA256).Hash
    Assert-Failure { & (Join-Path $repo 'docker\Backup-Database.ps1') -Destination $backup }
    if ((Get-FileHash -LiteralPath $backup -Algorithm SHA256).Hash -ne $hash) { throw 'Existing backup was modified.' }
    Invoke-Sql $sourceProject "DELETE FROM dbo.Tasks WHERE Title = N'backup sentinel';"

    Assert-Failure { & (Join-Path $repo 'docker\Restore-Database.ps1') -BackupPath $backup -ProjectName $sourceProject }
    & docker volume create "${collisionProject}_sql_data"
    if ($LASTEXITCODE -ne 0) { throw 'Could not create the collision test volume.' }
    $collisionCreated = $true
    Assert-Failure { & (Join-Path $repo 'docker\Restore-Database.ps1') -BackupPath $backup -ProjectName $collisionProject }
    & docker volume inspect "${collisionProject}_sql_data" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'The pre-existing volume was removed.' }
    $stoppedContainer = & docker create --label "com.docker.compose.project=$stoppedProject" mcr.microsoft.com/mssql/server:2022-latest
    if ($LASTEXITCODE -ne 0 -or -not $stoppedContainer) { throw 'Could not create the stopped container fixture.' }
    Assert-Failure { & (Join-Path $repo 'docker\Restore-Database.ps1') -BackupPath $backup -ProjectName $stoppedProject }
    & docker inspect $stoppedContainer | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'The pre-existing stopped container was removed.' }
    $restoreStarted = $true
    & (Join-Path $repo 'docker\Restore-Database.ps1') -BackupPath $backup -ProjectName $restoreProject
    Invoke-Sql $restoreProject "IF NOT EXISTS (SELECT 1 FROM dbo.Tasks WHERE Title = N'backup sentinel') THROW 52001, 'Restored task is missing.', 1; IF NOT EXISTS (SELECT 1 FROM dbo.TaskPilotSchemaVersion WHERE VersionNumber = 3) THROW 52002, 'Migration history is missing.', 1;"
    & docker compose -p $restoreProject -f $composeFile exec -T db /bin/bash -c 'if compgen -G "/tmp/taskpilot-restore-*.bak" > /dev/null; then exit 1; fi'
    if ($LASTEXITCODE -ne 0) { throw 'Temporary restore backup was not removed.' }
    Invoke-Sql $sourceProject "IF EXISTS (SELECT 1 FROM dbo.Tasks WHERE Title = N'backup sentinel') THROW 52003, 'Source database was modified.', 1;"
    Assert-Failure { & (Join-Path $repo 'docker\Restore-Database.ps1') -BackupPath $backup -ProjectName $restoreProject }
    Invoke-Compose $restoreProject @('run', '--rm', '--no-deps', 'db-init')

    [System.IO.File]::WriteAllText($invalid, 'not a SQL Server backup')
    $invalidStarted = $true
    Assert-Failure { & (Join-Path $repo 'docker\Restore-Database.ps1') -BackupPath $invalid -ProjectName $invalidProject }
    $sql = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes("IF DB_ID(N'TaskPilotDB') IS NOT NULL THROW 52004, 'Invalid backup created a database.', 1;"))
    $command = "export SQLCMDPASSWORD=`$MSSQL_SA_PASSWORD; echo $sql | base64 -d | /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b"
    & docker compose -p $invalidProject -f $composeFile exec -T db /bin/bash -c $command
    if ($LASTEXITCODE -ne 0) { throw 'Invalid backup modified the destination.' }
    Write-Output 'Database backup and isolated restore tests passed.'
}
finally {
    $cleanupFailed = $false
    foreach ($item in @(
        @{ Project = $invalidProject; Started = $invalidStarted },
        @{ Project = $restoreProject; Started = $restoreStarted },
        @{ Project = $sourceProject; Started = $sourceStarted }
    )) {
        if ($item.Started) {
            & docker compose -p $item.Project -f $composeFile down --volumes --remove-orphans
            if ($LASTEXITCODE -ne 0) { $cleanupFailed = $true }
        }
    }
    if ($collisionCreated) {
        & docker volume rm "${collisionProject}_sql_data"
        if ($LASTEXITCODE -ne 0) { $cleanupFailed = $true }
    }
    if ($stoppedContainer) {
        & docker rm $stoppedContainer
        if ($LASTEXITCODE -ne 0) { $cleanupFailed = $true }
    }
    if ($fixtureCreated -and (Test-Path -LiteralPath $fixture)) {
        Remove-Item -LiteralPath $fixture -Recurse -Force
    }
    $env:COMPOSE_PROJECT_NAME = $originalProject
    $env:MSSQL_SA_PASSWORD = $originalPassword
    if ($cleanupFailed) { throw 'Failed to clean up temporary backup test projects.' }
}
