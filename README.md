# Buscador de empleo local (n8n + PostgreSQL + FastAPI + Ollama)

<p align="center">
  <a href="https://yucsan.github.io/buscador-empleo-publico/"><img src="docs/boton-demo.svg" width="440" alt="Probar la demo en el navegador"></a><br>
  <sub>Demo simulada, con datos de ejemplo.</sub>
</p>

**[Read this README in English](README.en.md)**

Sistema **local y gratuito** que reúne ofertas de empleo en un solo sitio:

- **Convocatorias públicas de la provincia de Sevilla** (BOP, BOE y BOJA): bolsas y plazas de peón, limpieza,
  operario, conserje… Las revisa cada día laborable, calcula el plazo en días hábiles, lee las bases con un
  modelo de lenguaje local (Ollama) y manda un resumen por **Telegram**.
- **Ofertas de LinkedIn**: las extrae de los correos de alertas de empleo que llegan a tu buzón (IMAP).
  Sin scraping: solo se leen los correos que LinkedIn ya te envía.
- **Interfaz web local** para ver las convocatorias, seguirlas (estado y notas) y cambiar la configuración.

Todo corre en tu PC con Docker. No hay servidor externo ni servicios de pago.

```
          ┌────────────── Docker Compose (solo 127.0.0.1) ──────────────┐
BOP ─┐    │  ┌───────┐      ┌──────────────┐      ┌──────────────────┐  │
BOE ─┼──► │  │  n8n  │ ───► │ PostgreSQL 17│ ◄─── │ Interfaz FastAPI │  │ ◄── navegador
BOJA ┘    │  │ :5678 │      │    :5434     │      │      :8080       │  │     http://localhost:8080
IMAP ───► │  └───┬───┘      └──────────────┘      └──────────────────┘  │
          └──────┼───────────────────────────────────────────────────────┘
                 ├──► Ollama (en el anfitrión, :11434) — lee las bases y devuelve JSON
                 └──► Telegram — resumen diario
```

---

## Con el evaluador de ofertas

La pestaña LinkedIn puede enviar las ofertas a mi **[Evaluador de ofertas contra el CV](https://github.com/Yucsan/evaluador-ofertas-cv-publico)**, que las compara con
un perfil y las marca con un semáforo. Se activa con `EVALUADOR_URL=http://host.docker.internal:8000` en `.env`
(y `docker compose up -d interfaz`), con el evaluador abierto en el PC.

*Capturas con datos inventados.*

![Pestaña LinkedIn con el botón Evaluar y la barra de progreso](docs/capturas/linkedin-evaluar.png)

![Semáforo de resultados del evaluador](docs/capturas/evaluador-semaforo.png)

![Revisión de una oferta con su carta en el evaluador](docs/capturas/evaluador-revision.png)

## Versión completa (privada)

Este repositorio es la versión pública. Uso además una versión privada con funciones que no publico, por respeto a
las condiciones de servicios de terceros y para proteger mis datos: automatizaciones adicionales para completar la
información de cada oferta.

---

## Capturas

Instancia de demostración: anuncios reales de boletines oficiales, con estados de seguimiento de ejemplo.

**Convocatorias**: plazo en días hábiles, distancia, coste del trayecto y seguimiento.

![Pestaña Convocatorias con plazos, distancia y estado de cada anuncio](docs/capturas/convocatorias.png)

**Flujo de convocatorias en n8n** (33 nodos): lee BOP, BOE y BOJA, completa los datos con un LLM local y envía el resumen.

![Flujo de n8n con las ramas de BOP, BOE, BOJA, Ollama y Telegram](docs/capturas/flujo-n8n.png)

**Configuración**: filtros y avisos, editables sin tocar código.

![Pestaña Configuración](docs/capturas/configuracion.png)

---

## 1. Requisitos

| Qué | Para qué | ¿Obligatorio? |
|---|---|---|
| [Docker Desktop](https://www.docker.com/products/docker-desktop/) | n8n, PostgreSQL y la interfaz | Sí |
| [Python 3](https://www.python.org/) | Generar los flujos de n8n a partir del código | Sí (solo para generar) |
| [Ollama](https://ollama.com/) con un modelo (p. ej. `qwen3.5:9b`) | Leer las bases de cada convocatoria | No: sin él el resumen sale igual, sin esos datos |
| Un bot de Telegram (creado con [@BotFather](https://t.me/BotFather)) | Recibir el resumen diario | No: sin él el nodo queda desactivado |
| Un buzón con IMAP y alertas de empleo de LinkedIn | Flujo de LinkedIn | No |

Los scripts de arranque (`.bat` / `.ps1`) son para Windows. En Linux o macOS basta con `docker compose up -d`.

---

## 2. Instalación paso a paso

### Paso 1. Descargar el proyecto
```powershell
git clone https://github.com/<tu-usuario>/<este-repo>.git
```
```powershell
cd <este-repo>
```

### Paso 2. Crear el archivo `.env`
Copia la plantilla y cambia la contraseña por una tuya:
```powershell
Copy-Item .env.example .env
```
```powershell
notepad .env
```
`.env` está en `.gitignore`: nunca se sube a git.

### Paso 3. Arrancar los contenedores
Doble clic en **`Arrancar n8n.bat`** (abre Docker Desktop si hace falta, levanta los tres contenedores y abre n8n),
o bien:
```powershell
docker compose up -d --build
```

| Servicio | Dirección | Servicio de Compose |
|---|---|---|
| n8n (flujos) | http://localhost:5678 | `n8n` |
| Interfaz (convocatorias y configuración) | http://localhost:8080 | `interfaz` |
| PostgreSQL | `localhost:5434` desde el PC · `postgres:5432` desde n8n | `postgres` |

Todo escucha solo en `127.0.0.1`: no es accesible desde otros equipos. Si algún puerto ya está ocupado,
cámbialo en `.env` (`PUERTO_N8N`, `PUERTO_DB`, `PUERTO_INTERFAZ`). Los comandos de este README usan
`docker compose exec <servicio>` y se ejecutan **desde la carpeta del proyecto**. La primera vez, PostgreSQL crea las
tablas con `db/init.sql` y `db/convocatorias.sql`.

### Paso 4. Crear tu usuario de n8n
Abre http://localhost:5678 y crea la cuenta de propietario (es local: no hay recuperación por correo; si la
olvidas, `docker compose exec n8n n8n user-management:reset`).

### Paso 5. Crear las credenciales en n8n
En n8n: **Overview → Credentials → Create credential**. Usa **exactamente** estos nombres, porque los
generadores los buscan por nombre:

| Nombre | Tipo | Datos |
|---|---|---|
| `Postgres account` | Postgres | Host `postgres`, puerto `5432`, base de datos, usuario y contraseña los de tu `.env` |
| `Telegram bot convocatorias` | Telegram API | El token que te da @BotFather (opcional) |
| `IMAP account` | IMAP | Servidor IMAP de tu correo y una contraseña de aplicación (opcional, para LinkedIn) |

### Paso 6. Generar e importar los flujos
Con n8n en marcha, los generadores consultan el id de cada credencial (sin sacar los secretos del contenedor)
y escriben el JSON del flujo:
```powershell
python n8n/generar_workflow_bop.py
```
```powershell
docker compose cp n8n/convocatorias_bop_sevilla.workflow.json n8n:/tmp/wf.json
```
```powershell
docker compose exec n8n n8n import:workflow --input=/tmp/wf.json
```
Para LinkedIn, lo mismo con `n8n/generar_workflow_linkedin.py` y `n8n/linkedin_recoger_ofertas.workflow.json`.

Los JSON que vienen en el repositorio están generados **sin credenciales**: si los importas tal cual, asigna
las credenciales a mano en cada nodo (el nodo Telegram viene desactivado).

> Desde Git Bash, antepón `MSYS_NO_PATHCONV=1` a los comandos que llevan rutas `/tmp/...`.

### Paso 7. Configurar y publicar
1. Abre http://localhost:8080 → **Configuración** y pon tu `conv_telegram_chat_id` (el id del chat donde
   quieres el resumen; puedes verlo escribiendo al bot y abriendo `https://api.telegram.org/bot<TOKEN>/getUpdates`).
2. Si usas Ollama, revisa `conv_ollama_url` (`http://host.docker.internal:11434`) y `conv_ollama_modelo`.
3. En n8n, abre cada flujo y pulsa **Publish** para que se ejecute solo. Pruébalo antes con **Execute workflow**.

### Parar
Doble clic en **`Parar n8n.bat`** (o `docker compose stop`). Los datos se conservan en volúmenes de Docker.

---

## 3. Flujos de n8n

Los flujos **no se editan a mano en n8n**: se generan con Python a partir de los archivos de `n8n/`
(JavaScript de los nodos Code, SQL y el prompt de Ollama). Así el código está versionado y se puede revisar.
La importación sobrescribe el flujo (mismo id) y lo despublica: después hay que volver a darle a **Publish**.

### 3.1 Convocatorias – BOP Sevilla (33 nodos)

- **Cuándo:** lunes a viernes a las 9:30 (nodo "Laborables 9:30").
- **Qué hace:**
  1. Lee la configuración (tabla `config`).
  2. **BOP Sevilla**: página HTML de cada boletín diario; relee los últimos `conv_dias_atras` días para recuperar
     los días que el PC estuvo apagado.
  3. Clasifica cada anuncio (bases, nuevo plazo, listas, OEP…) y filtra por oficio y distancia.
  4. Para convocatorias nuevas: ficha → PDF de las bases → texto → plazo (días hábiles con festivos).
  5. **BOE** (API de datos abiertos del sumario, sección 2B) y **BOJA** (feed Atom, secciones 2.2 y 5.2).
  6. Enlaza publicaciones posteriores (listas, tribunales, resultados) con su convocatoria.
  7. **Ollama** lee las bases pendientes y devuelve JSON con esquema: titulación, tasa, requisitos, examen…
     Con defensas contra inventos: la tasa y el empadronamiento solo se aceptan si el texto los menciona, y las
     reglas fijas mandan sobre la IA.
  8. Prepara el resumen y lo envía por **Telegram**, aunque no haya nada nuevo.
- Cortesía con las webs públicas: una petición cada 2 s y **nunca** el buscador del BOP (tiene reCAPTCHA).
- Diseño completo (tablas, estados, plazos, reglas): **[docs/DISENO.md](docs/DISENO.md)**.

Lanzarlo a mano desde PowerShell:
```powershell
docker compose exec -e N8N_RUNNERS_BROKER_PORT=5690 n8n n8n execute --id=ConvocatoriasSE1
```

### 3.2 LinkedIn – Recoger ofertas (5 nodos)

- **Cuándo:** cada vez que llega un correo a la carpeta IMAP `LinkedIn-Empleos` (configurable en el generador).
- **Qué hace:** el nodo Code ([n8n/extraer_ofertas_linkedin.js](n8n/extraer_ofertas_linkedin.js)) extrae las
  ofertas del correo y las inserta en la tabla `ofertas` ([n8n/guardar_ofertas.sql](n8n/guardar_ofertas.sql)),
  sin duplicados (`ON CONFLICT (id) DO NOTHING`).
- **Preparar el correo (ejemplo con Gmail):** crea alertas de empleo en LinkedIn con envío por correo, un filtro
  remitente `jobalerts-noreply@linkedin.com` → etiqueta `LinkedIn-Empleos`, activa IMAP y crea una contraseña
  de aplicación para la credencial "IMAP account".
- El botón "Buscar ahora" de la interfaz entra por un webhook local (`linkedin-correos`) en el mismo flujo.
- Nada de scraping ni de candidaturas automáticas: las candidaturas se hacen a mano.

---

## 4. Interfaz (http://localhost:8080)

FastAPI + HTML/JS sin compilación, en `interfaz/`. Pestañas **Convocatorias** (estado y notas editables,
filtros por oficio y km, "Próximamente" con las OEP), **LinkedIn** (ver abajo) y **Configuración** (todas las
claves de `config`). Detalles en **[interfaz/LEEME.md](interfaz/LEEME.md)**.

### Pestaña LinkedIn

- Lista las ofertas recibidas por correo, con estado, notas y filtros. No entra en LinkedIn: si quieres guardar
  la descripción de una oferta, la copias y la pegas en su tarjeta.
- **Buscar ahora:** recoge los correos al momento. Copia `.env.correo.example` como `.env.correo`, rellénalo y
  ejecuta `docker compose up -d interfaz`. El flujo de LinkedIn tiene que estar publicado.
- **Exportar .txt:** descarga las ofertas visibles que tengan descripción.
- **Evaluar** (opcional, oculto por defecto): con `EVALUADOR_URL` en `.env` envía esas ofertas a un servicio propio
  que las puntúe (`POST /api/evaluar` con `{"texto": …}` y `GET /api/cola`). Sirve mi [evaluador](https://github.com/Yucsan/evaluador-ofertas-cv-publico).
- En una base de datos ya creada, aplica antes `db/linkedin.sql` (el comando está en su cabecera).

---

## 5. Configuración (tabla `config`, editable desde la interfaz)

| Clave | Para qué |
|---|---|
| `conv_palabras_oficio` / `conv_palabras_excluir` | Qué anuncios cuentan como "de tu oficio" y cuáles se descartan |
| `conv_km_max_temporal` / `conv_km_max_fija` | Distancia máxima desde Sevilla capital (50 / 80 km) |
| `conv_eur_km` | Coste por km para calcular el trayecto |
| `conv_oficios_sin_aviso` | Oficios que se muestran pero no se avisan |
| `conv_incluir_programa_social` | Incluir el Programa de Prevención de la Exclusión Social (solo empadronados) |
| `conv_dias_aviso_cierre` | Avisar cuando falten estos días hábiles |
| `conv_dias_atras` | Días del BOP que se releen en cada ejecución |
| `conv_telegram_chat_id` | Chat de Telegram que recibe el resumen |
| `conv_ollama_url` / `conv_ollama_modelo` | Dónde está Ollama y qué modelo usa |
| `conv_hora_resumen` | **No conectada todavía**: la hora real es la del nodo "Laborables 9:30" |

---

## 6. Base de datos

- `db/init.sql`: tablas `ofertas`, `cv` y `config`.
- `db/convocatorias.sql`: `municipios` (106 de la provincia, con km por carretera), `festivos` (Andalucía y
  locales), `convocatorias`, `publicaciones`, funciones (`fin_plazo`, `guardar_boe`, `guardar_boja`,
  `enlazar_seguimiento`…) y claves `conv_*`.
- Ambos se aplican solos **solo al crear la base de datos por primera vez**. En una base ya creada, los
  cambios se aplican a mano.

---

## 7. Copias de seguridad y cambio de equipo

Los datos viven en volúmenes de Docker (`n8n_data`: usuario, flujos, credenciales y ejecuciones; `db_data`:
base de datos) y no van a git.

Copia completa a la carpeta `traspaso\` (contiene secretos: no la subas ni la compartas):
```powershell
powershell -ExecutionPolicy Bypass -File exportar_datos.ps1
```
En el otro equipo, con el proyecto clonado y la carpeta `traspaso\` copiada dentro:
```powershell
powershell -ExecutionPolicy Bypass -File importar_datos.ps1
```
`importar_datos.ps1` nunca sobrescribe volúmenes que ya existan.

Solo la base de datos (queda en `data/`, fuera de git):
```powershell
docker compose exec postgres sh -c 'pg_dump -U "$POSTGRES_USER" "$POSTGRES_DB" > /tmp/backup.sql'
```
```powershell
docker compose cp postgres:/tmp/backup.sql "data\backup_$(Get-Date -Format yyyyMMdd).sql"
```

---

## 8. Estructura

| Carpeta / archivo | Contenido |
|---|---|
| `docker-compose.yml` | Los tres servicios |
| `.env.example` | Plantilla de credenciales de la base de datos y puertos (copiar a `.env`) |
| `Arrancar n8n.bat`, `arrancar_n8n.ps1`, `Parar n8n.bat` | Arranque y parada en Windows |
| `exportar_datos.ps1`, `importar_datos.ps1` | Llevar los datos a otro equipo (carpeta `traspaso\`, fuera de git) |
| `n8n/` | Código de los flujos (JS, SQL, prompt de Ollama), generadores y JSON generados |
| `db/` | Esquema SQL y datos de municipios y festivos |
| `interfaz/` | Interfaz web local (FastAPI) |
| `docs/DISENO.md` | Diseño del sistema de convocatorias |
| `LICENSE` | Licencia MIT |

---

## 9. Problemas conocidos

| Síntoma | Solución |
|---|---|
| Docker no arranca tras reiniciar ("initializing Secrets Engine … engine.sock") | Usar `Arrancar n8n.bat`, que aparta la carpeta del socket colgado |
| `n8n execute` falla por el puerto del broker | Añadir `-e N8N_RUNNERS_BROKER_PORT=5690` |
| No llega el resumen de Telegram | Comprobar que el flujo está **publicado**, que el nodo Telegram tiene credencial y no está desactivado, y el `conv_telegram_chat_id` |
| El PC estaba apagado a las 9:30 | n8n no recupera ejecuciones perdidas: lanzar el flujo a mano; no se pierde nada porque relee los últimos días |
| Ollama no responde | Abrir Ollama; n8n lo busca en `http://host.docker.internal:11434` |
| El extractor de LinkedIn pierde algún campo | Fallo conocido en algunos formatos de correo (campos desplazados) |

---

## 10. Pendiente

- Conectar `conv_hora_resumen` con el horario real del flujo.
- Corregir el extractor de LinkedIn en correos con campos desplazados y admitir los correos de
  recomendaciones ("New jobs similar to…", remitente `jobs-noreply@linkedin.com`).

---

## Licencia

[MIT](LICENSE) © 2026 Yucsan.
