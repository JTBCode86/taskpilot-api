[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string] $Destination
)

$ErrorActionPreference = 'Stop'
$composeFile = Join-Path (Split-Path $PSScriptRoot -Parent) 'compose.yaml'
$destinationPath = [System.IO.Path]::GetFullPath($Destination)
$parent = Split-Path -Parent $destinationPath
if (-not (Test-Path -LiteralPath $parent -PathType Container)) {
    throw "Destination directory does not exist: $parent"
}
if ([System.IO.Path]::GetExtension($destinationPath) -ine '.bak') {
    throw 'The destination must have a .bak extension.'
}

$containers = @(& docker compose -f $composeFile ps -q --status running db)
if ($LASTEXITCODE -ne 0 -or $containers.Count -ne 1) {
    throw 'Expected exactly one running Compose database container. Start the intended project first.'
}
$containerId = $containers[0].Trim()
$id = [Guid]::NewGuid().ToString('N')
$containerBackup = "/tmp/taskpilot-backup-$id.bak"
$temporaryBackup = Join-Path ([System.IO.Path]::GetTempPath()) "taskpilot-backup-$id.bak"
if (Test-Path -LiteralPath $temporaryBackup) {
    throw "Temporary backup path already exists: $temporaryBackup"
}
$createdDestination = $false
$completed = $false
try {
    $output = [System.IO.File]::Open($destinationPath, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
    $createdDestination = $true
    try {
        $sql = "BACKUP DATABASE [TaskPilotDB] TO DISK = N'$containerBackup' WITH COPY_ONLY, CHECKSUM; RESTORE VERIFYONLY FROM DISK = N'$containerBackup' WITH CHECKSUM;"
        $encodedSql = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($sql))
        $command = "export SQLCMDPASSWORD=`$MSSQL_SA_PASSWORD; echo $encodedSql | base64 -d | /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b"
        & docker exec $containerId /bin/bash -c $command
        if ($LASTEXITCODE -ne 0) { throw 'SQL Server backup or verification failed.' }
        & docker cp "${containerId}:${containerBackup}" $temporaryBackup
        if ($LASTEXITCODE -ne 0) { throw 'Could not copy the backup out of the database container.' }
        $containerHash = & docker exec $containerId sha256sum $containerBackup
        if ($LASTEXITCODE -ne 0 -or -not $containerHash) { throw 'Could not hash the container backup.' }
        $inputFile = [System.IO.File]::OpenRead($temporaryBackup)
        try { $inputFile.CopyTo($output) } finally { $inputFile.Dispose() }
        $output.Flush()
    }
    finally {
        $output.Dispose()
    }
    if ((Get-FileHash -LiteralPath $destinationPath -Algorithm SHA256).Hash -ine ($containerHash -split '\s+')[0]) {
        throw 'The copied backup does not match the SQL Server backup.'
    }
    $completed = $true
}
finally {
    & docker exec $containerId rm -f -- $containerBackup
    if ($LASTEXITCODE -ne 0) { Write-Warning "Could not remove temporary container backup: $containerBackup" }
    if (Test-Path -LiteralPath $temporaryBackup) {
        Remove-Item -LiteralPath $temporaryBackup -Force
    }
    if ($createdDestination -and -not $completed -and (Test-Path -LiteralPath $destinationPath)) {
        Remove-Item -LiteralPath $destinationPath -Force
    }
}
Write-Output "Verified backup saved to $destinationPath"
