@echo off
cd /d "%~dp0"
echo Parando n8n y la base de datos...
docker compose stop
echo.
echo Listo. Ya puedes apagar el PC.
timeout /t 5
