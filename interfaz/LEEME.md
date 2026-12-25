# Interfaz local — http://localhost:8080

Página para ver y seguir las convocatorias (y más adelante las ofertas de LinkedIn) y cambiar la configuración.
Lee y escribe en la misma base de datos que llena n8n.

## Abrirla
- Se arranca sola con Docker (servicio `interfaz` de `docker-compose.yml`).
  "Arrancar n8n.bat" la levanta junto con n8n y la base de datos.
- Abre http://localhost:8080 en el navegador (o el puerto `PUERTO_INTERFAZ` de tu `.env`). Solo es accesible desde este PC.

## Qué hay
- **Convocatorias**: agrupadas en plazo abierto · esperando al BOE · sin plazo calculado · las que sigo ·
  cerradas. Filtros por texto, oficio y límite de km. En cada tarjeta: km, minutos y coste del trayecto,
  plazo en días hábiles, datos leídos por la IA, enlaces a las bases y la sede, publicaciones en boletines,
  **estado** (se guarda al cambiarlo) y **notas** (se guardan al salir del cuadro). Abajo, "Próximamente" (OEP).
- **LinkedIn**: ofertas de las alertas, con estado, notas y descripción pegada a mano; "Buscar ahora", "Exportar .txt"
  y, si hay `EVALUADOR_URL`, "Evaluar".
- **Configuración**: todas las claves de la tabla `config`; cada una conserva su tipo (número, sí/no, texto, lista).

## Cambiar el código
- `static/` (HTML, CSS, JS): basta con recargar el navegador.
- `app.py`: `docker compose restart interfaz`.
- `requirements.txt` o `Dockerfile`: `docker compose up -d --build interfaz`.
