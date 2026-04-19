param(
    [string]$BackendHost = "127.0.0.1",
    [int]$BackendPort = 8000,
    [string]$FrontendHost = "127.0.0.1",
    [int]$FrontendPort = 3000,
    [int]$GatewayPort = 9090,
    [switch]$SkipFabricBootstrap
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$logsDir = Join-Path $repoRoot "runtime-logs"
New-Item -ItemType Directory -Path $logsDir -Force | Out-Null

$pythonExe = Join-Path $repoRoot "..\.venv\Scripts\python.exe"
if (-not (Test-Path $pythonExe)) {
    throw "Python executable not found at $pythonExe"
}

function Test-PortListening {
    param([string]$TargetHost, [int]$Port)

    try {
        $client = [System.Net.Sockets.TcpClient]::new()
        $asyncResult = $client.BeginConnect($TargetHost, $Port, $null, $null)
        $connected = $asyncResult.AsyncWaitHandle.WaitOne(700)
        if (-not $connected) {
            $client.Close()
            return $false
        }
        $client.EndConnect($asyncResult)
        $client.Close()
        return $true
    } catch {
        return $false
    }
}

function Start-DetachedProcess {
    param(
        [string]$Name,
        [string]$FilePath,
        [string[]]$Arguments,
        [string]$WorkingDirectory,
        [string]$StdOutLog,
        [string]$StdErrLog
    )

    $proc = Start-Process \
        -FilePath $FilePath \
        -ArgumentList $Arguments \
        -WorkingDirectory $WorkingDirectory \
        -RedirectStandardOutput $StdOutLog \
        -RedirectStandardError $StdErrLog \
        -PassThru

    Write-Host "[$Name] started (PID $($proc.Id))"
    return $proc
}

$started = @()

if (Test-PortListening -TargetHost $BackendHost -Port $BackendPort) {
    Write-Host "[backend] already listening on $BackendHost`:$BackendPort"
} else {
    $backendDir = Join-Path $repoRoot "backend"
    $backendOut = Join-Path $logsDir "backend.out.log"
    $backendErr = Join-Path $logsDir "backend.err.log"
    $proc = Start-DetachedProcess \
        -Name "backend" \
        -FilePath $pythonExe \
        -Arguments @("-m", "uvicorn", "main:app", "--host", $BackendHost, "--port", "$BackendPort") \
        -WorkingDirectory $backendDir \
        -StdOutLog $backendOut \
        -StdErrLog $backendErr
    $started += [pscustomobject]@{ service = "backend"; pid = $proc.Id }
}

if (Test-PortListening -TargetHost $FrontendHost -Port $FrontendPort) {
    Write-Host "[frontend] already listening on $FrontendHost`:$FrontendPort"
} else {
    $frontendDir = Join-Path $repoRoot "frontend"
    $frontendOut = Join-Path $logsDir "frontend.out.log"
    $frontendErr = Join-Path $logsDir "frontend.err.log"
    $proc = Start-DetachedProcess \
        -Name "frontend" \
        -FilePath $pythonExe \
        -Arguments @("-m", "http.server", "$FrontendPort", "--bind", $FrontendHost) \
        -WorkingDirectory $frontendDir \
        -StdOutLog $frontendOut \
        -StdErrLog $frontendErr
    $started += [pscustomobject]@{ service = "frontend"; pid = $proc.Id }
}

$dockerAvailable = $false
try {
    $null = Get-Command docker -ErrorAction Stop
    $dockerAvailable = $true
} catch {
    Write-Warning "docker command not found; cannot verify Fabric network state."
}

if (-not $SkipFabricBootstrap -and $dockerAvailable) {
    $fabricReady = $false
    try {
        $containerList = docker ps --format "{{.Names}}"
        if ($containerList -match "peer0.org1.example.com") {
            $fabricReady = $true
            Write-Host "[fabric] network appears to be already running"
        }
    } catch {
        Write-Warning "Unable to query Docker containers."
    }

    if (-not $fabricReady) {
        try {
            $null = Get-Command wsl -ErrorAction Stop
            Write-Host "[fabric] bootstrapping Fabric network via WSL (this may take a while)..."
            wsl bash -lc "cd '/mnt/d/Projects/Capstone/CP-ABE' && FABRIC_SKIP_SUDO=1 bash Scripts/run_fabric.sh"
        } catch {
            Write-Warning "WSL not available; skipping Fabric bootstrap."
        }
    }
}

if (Test-PortListening -TargetHost "127.0.0.1" -Port $GatewayPort) {
    Write-Host "[gateway] already listening on 127.0.0.1`:$GatewayPort"
} else {
    $gatewayDir = Join-Path $repoRoot "fabric-gateway"
    $gatewayEnv = Join-Path $gatewayDir ".env"
    $gatewayEnvExample = Join-Path $gatewayDir ".env.example"
    if (-not (Test-Path $gatewayEnv) -and (Test-Path $gatewayEnvExample)) {
        Copy-Item -Path $gatewayEnvExample -Destination $gatewayEnv
        Write-Host "[gateway] created .env from .env.example"
    }

    $gatewayCommand = @"
Set-Location '$gatewayDir'
Get-Content '.env' | ForEach-Object {
    if (`$_ -match '^\s*#' -or `$_ -notmatch '=') { return }
    `$parts = `$_ -split '=', 2
    `$k = `$parts[0].Trim()
    `$v = `$parts[1].Trim()
    if (`$k) { Set-Item -Path "Env:`$k" -Value `$v }
}
npm start
"@

    $gatewayOut = Join-Path $logsDir "gateway.out.log"
    $gatewayErr = Join-Path $logsDir "gateway.err.log"
    $proc = Start-DetachedProcess \
        -Name "gateway" \
        -FilePath "powershell.exe" \
        -Arguments @("-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", $gatewayCommand) \
        -WorkingDirectory $gatewayDir \
        -StdOutLog $gatewayOut \
        -StdErrLog $gatewayErr
    $started += [pscustomobject]@{ service = "gateway"; pid = $proc.Id }
}

$pidFile = Join-Path $logsDir "startup-pids.json"
$started | ConvertTo-Json | Set-Content -Path $pidFile -Encoding UTF8

Write-Host ""
Write-Host "Stack status:"
Write-Host "- Frontend: http://$FrontendHost`:$FrontendPort/index.html"
Write-Host "- Backend:  http://$BackendHost`:$BackendPort/health"
Write-Host "- Gateway:  http://127.0.0.1:$GatewayPort/health"
Write-Host ""
Write-Host "Logs directory: $logsDir"
Write-Host "PIDs file: $pidFile"
Write-Host ""
Write-Host "Tip: Re-run this script safely; it skips services already listening on the configured ports."
