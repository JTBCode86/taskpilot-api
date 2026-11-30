$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$suffix = [Guid]::NewGuid().ToString('N')
$project = "taskpilot-staging-test-$suffix"
$network = "$project-edge"
$runner = "$project-runner"
$fixture = Join-Path ([System.IO.Path]::GetTempPath()) $project
$composeFiles = @(
    '-f', (Join-Path $repo 'compose.yaml'),
    '-f', (Join-Path $repo 'compose.staging.yaml'),
    '-f', (Join-Path $PSScriptRoot 'compose.staging-test.yaml')
)
$variables = @(
    'MSSQL_SA_PASSWORD', 'TASKPILOT_JWT_KEY', 'TASKPILOT_DOMAIN',
    'TASKPILOT_STAGING_ALLOWED_CIDR', 'TASKPILOT_CADDY_IP',
    'TASKPILOT_TEST_EDGE_NETWORK'
)
$original = @{}
foreach ($name in $variables) {
    $original[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
}
$networkCreated = $false
$projectStarted = $false
$fixtureCreated = $false
$runnerBuilt = $false

function Invoke-Compose {
    & docker compose -p $project @composeFiles --profile staging @args
    if ($LASTEXITCODE -ne 0) { throw "Docker Compose failed with exit code $LASTEXITCODE." }
}

try {
    if (Test-Path -LiteralPath $fixture) { throw "Temporary test path already exists: $fixture" }
    $existingContainers = & docker ps -aq --filter "label=com.docker.compose.project=$project"
    if ($LASTEXITCODE -ne 0) { throw 'Could not inspect Docker containers.' }
    $existingVolumes = & docker volume ls -q --filter "label=com.docker.compose.project=$project"
    if ($LASTEXITCODE -ne 0) { throw 'Could not inspect Docker volumes.' }
    if ($existingContainers -or $existingVolumes) { throw "Temporary project already exists: $project" }
    foreach ($image in @("$project-api", "$project-caddy", $runner)) {
        $existingImage = & docker image ls --format '{{.Repository}}' --filter "reference=$image"
        if ($LASTEXITCODE -ne 0) { throw 'Could not inspect Docker images.' }
        if ($existingImage) { throw "Temporary image already exists: $image" }
    }

    & docker network create $network
    if ($LASTEXITCODE -ne 0) { throw 'Could not create isolated edge network.' }
    $networkCreated = $true
    $subnet = & docker network inspect $network --format '{{(index .IPAM.Config 0).Subnet}}'
    if ($LASTEXITCODE -ne 0 -or $subnet -notmatch '^(\d+)\.(\d+)\.(\d+)\.0/(\d+)$' -or [int]$Matches[4] -gt 24) {
        throw "Unexpected Docker subnet: $subnet"
    }
    $prefix = "$($Matches[1]).$($Matches[2]).$($Matches[3])"
    $env:TASKPILOT_CADDY_IP = "$prefix.240"
    $allowedIp = "$prefix.241"
    $blockedIp = "$prefix.242"
    $env:TASKPILOT_TEST_EDGE_NETWORK = $network
    $env:TASKPILOT_STAGING_ALLOWED_CIDR = "$allowedIp/32"
    $env:TASKPILOT_DOMAIN = 'taskpilot.local'
    $env:MSSQL_SA_PASSWORD = 'Db_' + [Guid]::NewGuid().ToString('N') + '_9a'
    $env:TASKPILOT_JWT_KEY = [Guid]::NewGuid().ToString('N') + [Guid]::NewGuid().ToString('N')

    & docker build -t $runner -f (Join-Path $PSScriptRoot 'Dockerfile.staging-e2e') $repo
    if ($LASTEXITCODE -ne 0) { throw 'Could not build the browser test image.' }
    $runnerBuilt = $true
    New-Item -ItemType Directory -Path $fixture | Out-Null
    $fixtureCreated = $true
    $projectStarted = $true
    Invoke-Compose up --build -d caddy

    $ready = $false
    for ($attempt = 0; $attempt -lt 90; $attempt++) {
        & docker compose -p $project @composeFiles --profile staging exec -T caddy sh -c 'test -f /data/caddy/pki/authorities/local/root.crt'
        if ($LASTEXITCODE -eq 0) { $ready = $true; break }
        Start-Sleep -Seconds 2
    }
    if (-not $ready) { throw 'Caddy did not create its local test CA.' }
    $caddyId = & docker compose -p $project @composeFiles --profile staging ps -q caddy
    if ($LASTEXITCODE -ne 0 -or -not $caddyId) { throw 'Could not find the test Caddy container.' }
    & docker cp "${caddyId}:/data/caddy/pki/authorities/local/root.crt" (Join-Path $fixture 'root.crt')
    if ($LASTEXITCODE -ne 0) { throw 'Could not copy the public test CA.' }

    foreach ($client in @(@('allowed', $allowedIp), @('blocked', $blockedIp))) {
        & docker run --rm --network $network --ip $client[1] `
            --mount "type=bind,source=$fixture,target=/test-ca,readonly" `
            -e "ALLOWED_IP=$allowedIp" -e "CADDY_IP=$env:TASKPILOT_CADDY_IP" `
            $runner bash /staging-client.sh $client[0]
        if ($LASTEXITCODE -ne 0) { throw "Staging $($client[0]) client test failed." }
    }
    Write-Output 'Isolated staging HTTPS tests passed.'
}
finally {
    $cleanupFailed = $false
    if ($projectStarted) {
        & docker compose -p $project @composeFiles --profile staging down --volumes --remove-orphans
        if ($LASTEXITCODE -ne 0) { $cleanupFailed = $true }
    }
    if ($networkCreated) {
        & docker network rm $network
        if ($LASTEXITCODE -ne 0) { $cleanupFailed = $true }
    }
    if ($projectStarted) {
        foreach ($image in @("$project-api", "$project-caddy")) {
            $existingImage = & docker image ls --format '{{.Repository}}' --filter "reference=$image"
            if ($LASTEXITCODE -ne 0) { $cleanupFailed = $true; continue }
            if ($existingImage) {
                & docker image rm $image
                if ($LASTEXITCODE -ne 0) { $cleanupFailed = $true }
            }
        }
    }
    if ($runnerBuilt) {
        & docker image rm $runner
        if ($LASTEXITCODE -ne 0) { $cleanupFailed = $true }
    }
    if ($fixtureCreated -and (Test-Path -LiteralPath $fixture)) {
        $certificate = Join-Path $fixture 'root.crt'
        if (Test-Path -LiteralPath $certificate) { Remove-Item -LiteralPath $certificate -Force }
        Remove-Item -LiteralPath $fixture -Force
    }
    foreach ($name in $variables) {
        [Environment]::SetEnvironmentVariable($name, $original[$name], 'Process')
    }
    if ($cleanupFailed) { throw "Failed to clean up temporary staging project $project." }
}
