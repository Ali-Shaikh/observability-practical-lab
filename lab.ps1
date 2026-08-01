#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [string]$Command = 'help',

    [Parameter(Position = 1)]
    [string]$Argument = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:RootDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$script:ImageConfig = Join-Path $script:RootDir 'config\images.env'
$script:LabLabel = 'cloudsprocket.lab=observability'
$script:LabLabelValue = 'observability'
$script:NetworkName = 'opl-net'
$script:PortMin = 8300
$script:PortMax = 8399
$script:MinimumFreeBytes = 5GB

function Write-LabError {
    param([string]$Message)
    Write-Host ('Error: {0}' -f $Message) -ForegroundColor Red
    exit 1
}

function Import-ImageConfig {
    if (-not (Test-Path -LiteralPath $script:ImageConfig -PathType Leaf)) {
        Write-LabError ('Image configuration is missing: {0}' -f $script:ImageConfig)
    }
    $images = @{}
    foreach ($line in Get-Content -LiteralPath $script:ImageConfig) {
        $trimmed = $line.Trim()
        if ([string]::IsNullOrWhiteSpace($trimmed) -or $trimmed.StartsWith('#')) { continue }
        $parts = $trimmed -split '=', 2
        if ($parts.Count -eq 2) { $images[$parts[0].Trim()] = $parts[1].Trim() }
    }
    foreach ($required in @('PROMETHEUS_IMAGE', 'GRAFANA_IMAGE', 'LOKI_IMAGE', 'ALLOY_IMAGE', 'VALKEY_IMAGE', 'POSTGRES_IMAGE', 'ALERTMANAGER_IMAGE')) {
        if (-not $images.ContainsKey($required)) {
            Write-LabError ('{0} is missing from config/images.env' -f $required)
        }
    }
    return $images
}

function Test-DockerCli {
    return $null -ne (Get-Command docker -ErrorAction SilentlyContinue)
}

function Assert-DockerCli {
    if (-not (Test-DockerCli)) {
        Write-LabError 'Docker was not found. Install Docker Engine or Docker Desktop, then try again.'
    }
}

function Get-DockerContext {
    $contextOutput = @(& docker context show 2> $null)
    if ($LASTEXITCODE -ne 0) { return '' }
    return (($contextOutput -join "`n").Trim())
}

function Assert-DockerDaemon {
    Assert-DockerCli
    & docker info > $null 2>&1
    if ($LASTEXITCODE -eq 0) { return }

    $context = Get-DockerContext
    if ($context -like 'desktop-*') {
        Write-LabError 'Docker Desktop is not reachable. Start Docker Desktop and wait until the engine is ready.'
    }
    Write-LabError 'The Docker daemon is not reachable. Start the Docker Engine service and try again.'
}

function Resolve-LabBash {
    # Git for Windows' default install adds Git\cmd to PATH, which carries
    # git.exe but not bash.exe (that lives in Git\bin). A PATH lookup alone
    # therefore rejects machines that do have Git Bash, which cost the Docker
    # lab a release. Fall back to the install root implied by git.exe, then to
    # the standard locations.
    $onPath = Get-Command bash -ErrorAction SilentlyContinue
    if ($null -ne $onPath -and $onPath.Source) { return [string]$onPath.Source }

    $candidates = New-Object System.Collections.Generic.List[string]

    $git = Get-Command git -ErrorAction SilentlyContinue
    if ($null -ne $git -and $git.Source) {
        $gitRoot = Split-Path -Parent (Split-Path -Parent ([string]$git.Source))
        if (-not [string]::IsNullOrWhiteSpace($gitRoot)) {
            $candidates.Add((Join-Path $gitRoot 'bin\bash.exe'))
            $candidates.Add((Join-Path $gitRoot 'usr\bin\bash.exe'))
        }
    }

    foreach ($root in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:LOCALAPPDATA)) {
        if (-not [string]::IsNullOrWhiteSpace($root)) {
            $candidates.Add((Join-Path $root 'Git\bin\bash.exe'))
        }
    }

    foreach ($candidate in $candidates) {
        if (-not [string]::IsNullOrWhiteSpace($candidate) -and (Test-Path -LiteralPath $candidate -PathType Leaf)) {
            return [string]$candidate
        }
    }

    return ''
}

function Get-NetworkLabel {
    $value = @(& docker network inspect --format '{{index .Labels "cloudsprocket.lab"}}' $script:NetworkName 2> $null)
    if ($LASTEXITCODE -ne 0) { return '' }
    return (($value -join '').Trim())
}

function Invoke-LabNetworkPreparation {
    & docker network inspect $script:NetworkName > $null 2>&1
    if ($LASTEXITCODE -eq 0) {
        if ((Get-NetworkLabel) -ne $script:LabLabelValue) {
            Write-LabError ('Network {0} already exists without the {1} ownership label. Rename or remove it yourself.' -f $script:NetworkName, $script:LabLabel)
        }
        Write-Host ('Network {0} is ready.' -f $script:NetworkName)
        return
    }

    & docker network create --label $script:LabLabel $script:NetworkName > $null
    if ($LASTEXITCODE -ne 0) {
        Write-LabError ('Could not create network {0}.' -f $script:NetworkName)
    }
    Write-Host ('Created labelled network {0}.' -f $script:NetworkName)
}

function Get-LabelledId {
    param([string]$Kind)
    switch ($Kind) {
        'container' { $ids = @(& docker container ls --all --quiet --filter ('label={0}' -f $script:LabLabel) 2> $null) }
        'network'   { $ids = @(& docker network ls --quiet --filter ('label={0}' -f $script:LabLabel) 2> $null) }
        'volume'    { $ids = @(& docker volume ls --quiet --filter ('label={0}' -f $script:LabLabel) 2> $null) }
        'image'     { $ids = @(& docker image ls --all --quiet --filter ('label={0}' -f $script:LabLabel) 2> $null) }
        default     { $ids = @() }
    }
    return @($ids | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
}

function Invoke-LabelledRemoval {
    param([string]$Kind, [string]$Noun)
    # Wrap at the call site: PowerShell unwraps a single-element array on
    # return, and .Count then fails under Set-StrictMode.
    $ids = @(Get-LabelledId -Kind $Kind)
    if ($ids.Count -eq 0) {
        Write-Host ('No labelled lab {0}s to remove.' -f $Noun)
        return
    }
    switch ($Kind) {
        'container' { & docker container rm --force @ids > $null 2>&1 }
        'network'   { & docker network rm @ids > $null 2>&1 }
        'volume'    { & docker volume rm @ids > $null 2>&1 }
        'image'     { & docker image rm --force @ids > $null 2>&1 }
    }
    Write-Host ('Removed {0} labelled lab {1}(s).' -f $ids.Count, $Noun)
}

function Format-ByteCount {
    param([double]$Bytes)
    $units = @('B', 'KiB', 'MiB', 'GiB', 'TiB')
    $i = 0
    while ($Bytes -ge 1024 -and $i -lt ($units.Count - 1)) {
        $Bytes = $Bytes / 1024
        $i++
    }
    return ('{0:N2} {1}' -f $Bytes, $units[$i])
}

function Invoke-LabUp {
    $failures = Invoke-LabDoctor
    if ($failures -ne 0) {
        Write-LabError 'Doctor found blocking problems. Fix the reported items, then run .\lab.ps1 up.'
    }
    Write-Host
    Write-Host 'Preparing the observability workspace...'
    Invoke-LabNetworkPreparation
    # The stack itself arrives in PR 2. This alpha prepares the labelled
    # workspace so the safety contract is provable before anything runs in it.
    Write-Host
    Write-Host 'Workspace ready.'
    Write-Host 'The observability stack lands in a later alpha; run .\lab.ps1 status to see what exists.'
}

function Invoke-LabDown {
    Assert-DockerDaemon
    Write-Host 'Stopping labelled lab containers only.'
    Invoke-LabelledRemoval -Kind 'container' -Noun 'container'
}

function Invoke-LabReset {
    Assert-DockerDaemon
    Write-Host ('Removing only resources carrying {0}.' -f $script:LabLabel)
    Invoke-LabelledRemoval -Kind 'container' -Noun 'container'
    Invoke-LabelledRemoval -Kind 'network' -Noun 'network'
    Invoke-LabelledRemoval -Kind 'volume' -Noun 'volume'
    Invoke-LabelledRemoval -Kind 'image' -Noun 'image'
    Write-Host 'Shared upstream images and BuildKit cache were left untouched.'
    Write-Host
    Invoke-LabNetworkPreparation
}

function Invoke-LabStatus {
    Assert-DockerDaemon
    Write-Host 'Observability Practical Lab status'
    Write-Host

    & docker network inspect $script:NetworkName > $null 2>&1
    if ($LASTEXITCODE -eq 0) {
        Write-Host ('Baseline network: ready ({0})' -f $script:NetworkName)
    }
    else {
        Write-Host 'Baseline network: not ready; run .\lab.ps1 up'
    }
    Write-Host

    $rows = @(& docker container ls --all --filter ('label={0}' -f $script:LabLabel) --format '{{.Names}}`t{{.Status}}`t{{.Ports}}' 2> $null)
    $rows = @($rows | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($rows.Count -gt 0) {
        Write-Host 'Labelled containers:'
        $rows | ForEach-Object { Write-Host $_ }
    }
    else {
        Write-Host 'Labelled containers: none'
    }
    Write-Host

    $imageIds = @(Get-LabelledId -Kind 'image')
    [double]$total = 0
    foreach ($id in $imageIds) {
        $size = (@(& docker image inspect --format '{{.Size}}' $id 2> $null) -join '').Trim()
        if ($size -match '^\d+$') { $total += [double]$size }
    }
    Write-Host ('Labelled image sizes: {0} across {1} image reference(s)' -f (Format-ByteCount $total), $imageIds.Count)
}

function Get-PortHolder {
    param([int]$Port)
    $rows = @(& docker container ls --format '{{.Names}}`t{{index .Labels "cloudsprocket.lab"}}' --filter ('publish={0}' -f $Port) 2> $null)
    foreach ($row in $rows) {
        if ([string]::IsNullOrWhiteSpace($row)) { continue }
        $parts = $row -split "`t", 2
        return [pscustomobject]@{
            Name  = $parts[0]
            Owner = if ($parts.Count -gt 1) { $parts[1] } else { '' }
        }
    }
    return $null
}

function Invoke-LabDoctor {
    $failures = 0
    Write-Host 'Observability Practical Lab doctor'
    Write-Host

    if (Test-DockerCli) {
        Write-Host 'PASS  Docker CLI is installed.'
    }
    else {
        Write-Host 'FAIL  Docker was not found. Install Docker Engine or Docker Desktop.'
        Write-Host
        Write-Host 'Doctor found 1 blocking problem(s).'
        return 1
    }

    & docker info > $null 2>&1
    if ($LASTEXITCODE -eq 0) {
        $serverVersion = (@(& docker version --format '{{.Server.Version}}' 2> $null) -join '').Trim()
        if ([string]::IsNullOrWhiteSpace($serverVersion)) { $serverVersion = 'unknown' }
        Write-Host ('PASS  Docker daemon {0} is reachable.' -f $serverVersion)
    }
    else {
        Write-Host 'FAIL  Docker Engine is not reachable. Start the Docker service and try again.'
        $failures++
    }

    & docker compose version > $null 2>&1
    if ($LASTEXITCODE -eq 0) {
        $composeVersion = (@(& docker compose version --short 2> $null) -join '').Trim()
        if ([string]::IsNullOrWhiteSpace($composeVersion)) { $composeVersion = 'unknown' }
        Write-Host ('PASS  Docker Compose plugin {0} is available.' -f $composeVersion)
    }
    else {
        Write-Host 'FAIL  The Docker Compose plugin was not found. Install Compose v2.'
        $failures++
    }

    try {
        $drive = (Get-Item -LiteralPath $script:RootDir).PSDrive
        if ($null -ne $drive -and $null -ne $drive.Free -and $drive.Free -ge $script:MinimumFreeBytes) {
            Write-Host 'PASS  The workspace drive has at least 5 GiB free.'
        }
        else {
            Write-Host 'WARN  Less than 5 GiB free on the workspace drive. Image pulls may fail.'
        }
    }
    catch {
        Write-Host 'WARN  Could not determine free disk space on the workspace drive.'
    }

    $conflict = $false
    foreach ($port in @($script:PortMin, ($script:PortMin + 1), ($script:PortMin + 2), ($script:PortMin + 3))) {
        $holder = Get-PortHolder -Port $port
        if ($null -ne $holder -and $holder.Owner -ne $script:LabLabelValue) {
            Write-Host ('FAIL  Port {0} is held by container {1} (unlabelled). Stop it before using this lab.' -f $port, $holder.Name)
            $conflict = $true
        }
    }
    if ($conflict) { $failures++ }
    else { Write-Host ('PASS  Ports {0}-{1} are available or already owned by this lab.' -f $script:PortMin, $script:PortMax) }

    $stale = @(& docker container ls --all --filter ('label={0}' -f $script:LabLabel) --filter 'status=exited' --format '{{.Names}}' 2> $null)
    $stale = @($stale | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($stale.Count -gt 0) {
        Write-Host 'WARN  Labelled containers are stopped. Run .\lab.ps1 up to recover or .\lab.ps1 reset for a clean state.'
    }
    else {
        Write-Host 'PASS  No stale labelled containers were found.'
    }

    $labBash = Resolve-LabBash
    if ([string]::IsNullOrWhiteSpace($labBash)) {
        Write-Host 'FAIL  bash was not found, and exercise checks and incidents will run through it. Install Git for Windows, which includes Git Bash, or enable WSL. If it is already installed, bash.exe usually sits in "C:\Program Files\Git\bin".'
        $failures++
    }
    else {
        Write-Host ('PASS  bash is available for checks and incidents ({0}).' -f $labBash)
    }

    if ($env:CODESPACES -eq 'true') {
        Write-Host 'PASS  Codespaces Docker-in-Docker is isolated from your local Docker daemon.'
        Write-Host 'INFO  Personal accounts include 120 core-hours and 15 GB storage monthly. Stop the Codespace when finished.'
    }

    Write-Host
    if ($failures -eq 0) {
        Write-Host 'Doctor found no blocking problems.'
    }
    else {
        Write-Host ('Doctor found {0} blocking problem(s).' -f $failures)
    }
    return [int]$failures
}

function Invoke-NotYet {
    param([string]$Verb, [string]$Arrives)
    Write-LabError ("'{0}' is reserved and arrives in {1}. Run .\lab.ps1 help to see what this alpha supports." -f $Verb, $Arrives)
}

function Show-LabUsage {
    @'
Usage: .\lab.ps1 <command> [argument]

Commands:
  up                 Prepare the labelled network for the lab
  down               Stop and remove labelled lab containers only
  reset              Recreate the clean baseline using label-only cleanup
  status             Show lab containers and labelled image sizes
  doctor             Check Docker, Compose, disk and ports
  version            Print the lab version
  help               Show this help

Reserved, not available in this alpha:
  check <exercise>   Run an exercise self-check
  incident <name>    Inject a fault into the running stack
  incidents          List available incidents
  resolve            Clear every injected fault
'@ | Write-Host
}

$null = Import-ImageConfig

switch ($Command) {
    'up'        { Invoke-LabUp }
    'down'      { Invoke-LabDown }
    'reset'     { Invoke-LabReset }
    'status'    { Invoke-LabStatus }
    'doctor'    { $rc = Invoke-LabDoctor; exit $rc }
    'check'     { Invoke-NotYet -Verb 'check' -Arrives 'the exercises alpha' }
    'incident'  { Invoke-NotYet -Verb 'incident' -Arrives 'the incidents alpha' }
    'incidents' { Invoke-NotYet -Verb 'incidents' -Arrives 'the incidents alpha' }
    'resolve'   { Invoke-NotYet -Verb 'resolve' -Arrives 'the incidents alpha' }
    'version'   { (Get-Content -LiteralPath (Join-Path $script:RootDir 'VERSION') -Raw).Trim() | Write-Host }
    { $_ -in @('help', '-h', '--help') } { Show-LabUsage }
    default     { Write-LabError ("Unknown command '{0}'. Run .\lab.ps1 help." -f $Command) }
}
