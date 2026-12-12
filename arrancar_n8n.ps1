# Arranca Docker Desktop y n8n.
# Uso: doble clic en "Arrancar n8n.bat" (o: powershell -File arrancar_n8n.ps1)

$ErrorActionPreference = "SilentlyContinue"
$proyecto = $PSScriptRoot
$dockerExe = "C:\Program Files\Docker\Docker\Docker Desktop.exe"

# Puertos: PUERTO_N8N y PUERTO_INTERFAZ del archivo .env (5678 y 8080 si no estan)
function Get-Puerto($clave, $porDefecto) {
    $envFile = Join-Path $proyecto ".env"
    if (Test-Path $envFile) {
        $linea = Select-String -Path $envFile -Pattern "^\s*$clave\s*=\s*(\d+)" | Select-Object -First 1
        if ($linea) { return [int]$linea.Matches[0].Groups[1].Value }
    }
    return $porDefecto
}
$puertoN8n = Get-Puerto "PUERTO_N8N" 5678
$puertoInterfaz = Get-Puerto "PUERTO_INTERFAZ" 8080

function Test-Docker { docker info --format '{{.ServerVersion}}' *> $null; return ($LASTEXITCODE -eq 0) }

if (Test-Docker) {
    Write-Host "Docker ya estaba en marcha." -ForegroundColor Green
} else {
    # Si Docker no corre, quita el socket que queda colgado tras reiniciar
    # (provoca el error "initializing Secrets Engine ... engine.sock").
    if (-not (Get-Process "Docker Desktop")) {
        $carpeta = Join-Path $env:LOCALAPPDATA "docker-secrets-engine"
        if (Test-Path $carpeta) {
            $nuevo = "docker-secrets-engine.old-" + (Get-Date -Format "yyyyMMdd-HHmmss")
            Rename-Item -LiteralPath $carpeta -NewName $nuevo
            Write-Host "Socket antiguo de Docker apartado ($nuevo)."
        }
    }

    Write-Host "Arrancando Docker Desktop..." -ForegroundColor Yellow
    Start-Process $dockerExe

    $espera = 0
    while (-not (Test-Docker) -and $espera -lt 180) { Start-Sleep 5; $espera += 5; Write-Host "  esperando a Docker ($espera s)" }
    if (-not (Test-Docker)) {
        Write-Host "Docker no ha arrancado en 3 minutos. Abre Docker Desktop y mira el error." -ForegroundColor Red
        Read-Host "Pulsa Enter para cerrar"; exit 1
    }
    Write-Host "Docker listo." -ForegroundColor Green
}

Set-Location $proyecto
Write-Host "Arrancando n8n..." -ForegroundColor Yellow
docker compose up -d

$espera = 0
do {
    Start-Sleep 3; $espera += 3
    try { $ok = (Invoke-WebRequest http://localhost:$puertoN8n/healthz -UseBasicParsing -TimeoutSec 3).StatusCode -eq 200 } catch { $ok = $false }
} while (-not $ok -and $espera -lt 90)

if ($ok) {
    Write-Host "n8n funcionando en http://localhost:$puertoN8n" -ForegroundColor Green
    Write-Host "Interfaz (convocatorias y configuracion) en http://localhost:$puertoInterfaz" -ForegroundColor Green
    Start-Process "http://localhost:$puertoN8n"
} else {
    Write-Host "n8n no responde. Revisa: docker compose logs n8n" -ForegroundColor Red
    Read-Host "Pulsa Enter para cerrar"
}
