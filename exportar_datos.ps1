# Exporta los datos de este PC a la carpeta traspaso\ para llevarlos a otro equipo.
# Uso (en la carpeta del proyecto):  powershell -ExecutionPolicy Bypass -File exportar_datos.ps1
#
# Copia: .env, volumen de n8n (usuario, flujos, credenciales, ejecuciones), volumen de la base de datos
# y ademas un volcado SQL de respaldo. traspaso\ contiene secretos: no la subas a git ni la compartas.

$ErrorActionPreference = "Continue"   # los errores de docker se miran con $LASTEXITCODE
Set-Location $PSScriptRoot
$destino = Join-Path $PSScriptRoot "traspaso"
$imagen = "postgres:17-alpine"   # ya descargada; trae tar

docker info --format '{{.ServerVersion}}' *> $null
if ($LASTEXITCODE -ne 0) { Write-Host "Docker no esta en marcha. Usa 'Arrancar n8n.bat' primero." -ForegroundColor Red; exit 1 }

New-Item -ItemType Directory -Force $destino | Out-Null
Copy-Item .env (Join-Path $destino ".env") -Force

Write-Host "Volcado SQL de respaldo..." -ForegroundColor Yellow
docker compose up -d postgres | Out-Null
Start-Sleep 5
docker compose exec -T postgres sh -c 'pg_dump -U "$POSTGRES_USER" "$POSTGRES_DB" > /tmp/buscador.sql'
docker compose cp postgres:/tmp/buscador.sql (Join-Path $destino "buscador.sql")

Write-Host "Parando contenedores para copiar los volumenes sin cambios a medias..." -ForegroundColor Yellow
docker compose stop

foreach ($vol in "n8n_data", "db_data") {
    Write-Host "  copiando volumen $vol"
    docker run --rm -v "buscador_empleo_${vol}:/v:ro" -v "${destino}:/b" $imagen tar czf "/b/${vol}.tgz" -C /v .
    if ($LASTEXITCODE -ne 0) { Write-Host "Fallo al copiar $vol" -ForegroundColor Red; exit 1 }
}

Write-Host "Arrancando de nuevo..." -ForegroundColor Yellow
docker compose start | Out-Null

Get-ChildItem -Force $destino | Format-Table Name, @{n="MB"; e={[math]::Round($_.Length/1MB, 2)}}
Write-Host "Listo. Copia la carpeta traspaso\ al otro equipo (USB o similar) dentro de la carpeta del proyecto." -ForegroundColor Green
Write-Host "Ojo: si los dos equipos tienen n8n encendido a las 9:30, llegaran dos resumenes a Telegram." -ForegroundColor Yellow
