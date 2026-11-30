[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string] $BackupPath,

    [Parameter(Mandatory = $true)]
    [string] $ProjectName
)

$ErrorActionPreference = 'Stop'
$composeFile = Join-Path (Split-Path $PSScriptRoot -Parent) 'compose.yaml'
if ($ProjectName -cnotmatch '^taskpilot-restore-[a-z0-9][a-z0-9_-]*$') {
    throw 'ProjectName must start with taskpilot-restore- and contain only lowercase letters, digits, hyphens, or underscores.'
}
$source = (Resolve-Path -LiteralPath $BackupPath).Path
if (-not (Test-Path -LiteralPath $source -PathType Leaf) -or [System.IO.Path]::GetExtension($source) -ine '.bak') {
    throw 'BackupPath must identify an existing .bak file.'
}

foreach ($resource in @('container', 'volume', 'network')) {
    $listArgs = @('ls', '-q', '--filter', "label=com.docker.compose.project=$ProjectName")
    if ($resource -eq 'container') { $listArgs += '--all' }
    $existing = @(& docker $resource @listArgs)
    if ($LASTEXITCODE -ne 0) { throw "Could not inspect Docker ${resource}s." }
    if ($existing.Count -gt 0) { throw "Project $ProjectName already has Docker ${resource}s; refusing to restore." }
}
foreach ($resource in @('volume', 'network')) {
    $names = @(& docker $resource ls --format '{{.Name}}')
    if ($LASTEXITCODE -ne 0) { throw "Could not inspect Docker ${resource}s." }
    $expectedName = if ($resource -eq 'volume') { "${ProjectName}_sql_data" } else { "${ProjectName}_default" }
    if ($names -contains $expectedName) { throw "Docker $resource $expectedName already exists; refusing to restore." }
}

& docker compose -p $ProjectName -f $composeFile up -d db
if ($LASTEXITCODE -ne 0) { throw "Could not start isolated project $ProjectName." }
$containers = @(& docker compose -p $ProjectName -f $composeFile ps -q --status running db)
if ($LASTEXITCODE -ne 0 -or $containers.Count -ne 1) { throw "Expected one running database container for $ProjectName." }
$containerId = $containers[0].Trim()
$containerBackup = '/tmp/taskpilot-restore-' + [Guid]::NewGuid().ToString('N') + '.bak'

try {
    $ready = $false
    for ($attempt = 0; $attempt -lt 60; $attempt++) {
        $previousErrorPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            $result = & docker exec $containerId /bin/bash -c 'export SQLCMDPASSWORD=$MSSQL_SA_PASSWORD; echo U0VMRUNUIDE= | base64 -d | /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b -l 2' 2>&1
        }
        finally {
            $ErrorActionPreference = $previousErrorPreference
        }
        if ($LASTEXITCODE -eq 0) { $ready = $true; break }
        Start-Sleep -Seconds 2
    }
    if (-not $ready) { throw "SQL Server in $ProjectName did not become ready: $result" }
    & docker cp $source "${containerId}:${containerBackup}"
    if ($LASTEXITCODE -ne 0) { throw 'Could not copy the backup into the isolated database container.' }
    $uid = & docker exec $containerId id -u
    if ($LASTEXITCODE -ne 0 -or -not $uid -or $uid.Trim() -notmatch '^\d+$') { throw 'Could not determine the SQL Server container user.' }
    $uid = $uid.Trim()
    & docker exec --user 0 $containerId chown $uid $containerBackup
    if ($LASTEXITCODE -ne 0) { throw 'Could not assign the temporary backup to the SQL Server user.' }
    & docker exec --user 0 $containerId chmod 600 $containerBackup
    if ($LASTEXITCODE -ne 0) { throw 'Could not restrict permissions on the temporary backup.' }
    $queries = @(
        "IF DB_ID(N'TaskPilotDB') IS NOT NULL THROW 52000, 'Target database already exists.', 1; RESTORE VERIFYONLY FROM DISK = N'$containerBackup' WITH CHECKSUM;",
        "RESTORE DATABASE [TaskPilotDB] FROM DISK = N'$containerBackup' WITH CHECKSUM;"
    )
    foreach ($sql in $queries) {
        $encodedSql = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($sql))
        $command = "export SQLCMDPASSWORD=`$MSSQL_SA_PASSWORD; echo $encodedSql | base64 -d | /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b"
        & docker exec $containerId /bin/bash -c $command
        if ($LASTEXITCODE -ne 0) { throw "Verification or restore failed in project $ProjectName. The isolated project was kept for inspection." }
    }
}
finally {
    & docker exec --user 0 $containerId rm -f -- $containerBackup
    if ($LASTEXITCODE -ne 0) { Write-Warning "Could not remove temporary container backup: $containerBackup" }
}
Write-Output "Backup restored into isolated project $ProjectName."
