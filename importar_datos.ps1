# Importa en este equipo los datos exportados con exportar_datos.ps1 (carpeta traspaso\).
# Uso (en la carpeta del proyecto):  powershell -ExecutionPolicy Bypass -File importar_datos.ps1
#
# Solo funciona si este equipo aun NO tiene los volumenes del buscador: nunca sobrescribe datos.

$ErrorActionPreference = "Continue"   # los errores de docker se miran con $LASTEXITCODE
Set-Location $PSScriptRoot
$origen = Join-Path $PSScriptRoot "traspaso"
$imagen = "postgres:17-alpine"

docker info --format '{{.ServerVersion}}' *> $null
if ($LASTEXITCODE -ne 0) { Write-Host "Docker no esta en marcha. Abre Docker Desktop y vuelve a intentarlo." -ForegroundColor Red; exit 1 }

foreach ($f in ".env", "n8n_data.tgz", "db_data.tgz") {
    if (-not (Test-Path (Join-Path $origen $f))) { Write-Host "Falta traspaso\$f" -ForegroundColor Red; exit 1 }
}

foreach ($vol in "n8n_data", "db_data") {
    docker volume inspect "buscador_empleo_$vol" *> $null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "Ya existe el volumen buscador_empleo_$vol en este equipo: no se toca." -ForegroundColor Red
        Write-Host "Si de verdad quieres reemplazarlo, borralo tu antes (docker compose down -v) y repite." -ForegroundColor Red
        exit 1
    }
}

if (Test-Path .env) { Write-Host ".env ya existe: se conserva el actual." } else { Copy-Item (Join-Path $origen ".env") .env }

foreach ($vol in "n8n_data", "db_data") {
    Write-Host "Restaurando volumen $vol..." -ForegroundColor Yellow
    docker volume create --label com.docker.compose.project=buscador_empleo --label "com.docker.compose.volume=$vol" "buscador_empleo_$vol" | Out-Null
    docker run --rm -v "buscador_empleo_${vol}:/v" -v "${origen}:/b:ro" $imagen tar xzf "/b/${vol}.tgz" -C /v
    if ($LASTEXITCODE -ne 0) { Write-Host "Fallo al restaurar $vol" -ForegroundColor Red; exit 1 }
}

Write-Host "Levantando los contenedores (la primera vez construye la interfaz)..." -ForegroundColor Yellow
docker compose up -d --build

Write-Host "Listo: n8n e interfaz en los puertos de tu .env (por defecto 5678 y 8080), con el mismo usuario y contrasena de n8n" -ForegroundColor Green
Write-Host "Cuando compruebes que todo va bien, borra la carpeta traspaso\ (tiene secretos)." -ForegroundColor Yellow
