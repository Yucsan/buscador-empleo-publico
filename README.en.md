# Local job finder (n8n + PostgreSQL + FastAPI + Ollama)

<p align="center">
  <a href="https://yucsan.github.io/buscador-empleo-publico/"><img src="docs/boton-demo-en.svg" width="440" alt="Try the live demo"></a><br>
  <sub>Simulated demo with sample data.</sub>
</p>

**[Leer este README en español](README.md)**

A **free, local** system that gathers job openings in one place:

- **Public-sector job calls in the province of Seville** (BOP, BOE and BOJA gazettes): job pools and posts for
  labourers, cleaners, operatives, porters… It checks them every working day, calculates the deadline in
  working days, reads the call rules with a local language model (Ollama) and sends a summary by **Telegram**.
- **LinkedIn openings**: extracted from the job-alert emails that arrive in your inbox (IMAP). No scraping:
  it only reads the emails LinkedIn already sends you.
- **Local web interface** to browse the public calls, track them (status and notes) and change the settings.

Everything runs on your PC with Docker. There is no external server and no paid service. The interface, the
Telegram summaries and the database names are in Spanish, as the sources are.

```
          ┌────────────── Docker Compose (127.0.0.1 only) ──────────────┐
BOP ─┐    │  ┌───────┐      ┌──────────────┐      ┌──────────────────┐  │
BOE ─┼──► │  │  n8n  │ ───► │ PostgreSQL 17│ ◄─── │ FastAPI web app  │  │ ◄── browser
BOJA ┘    │  │ :5678 │      │    :5434     │      │      :8080       │  │     http://localhost:8080
IMAP ───► │  └───┬───┘      └──────────────┘      └──────────────────┘  │
          └──────┼───────────────────────────────────────────────────────┘
                 ├──► Ollama (on the host, :11434) — reads the call rules and returns JSON
                 └──► Telegram — daily summary
```

---

## With the job evaluator

The LinkedIn tab can send openings to my **[job-to-CV evaluator](https://github.com/Yucsan/evaluador-ofertas-cv-publico)** (in Spanish), which compares them with a
profile and rates them with a traffic light. Enable it with `EVALUADOR_URL=http://host.docker.internal:8000` in `.env`
(then `docker compose up -d interfaz`), with the evaluator running on your PC.

*Screenshots use made-up data.*

![LinkedIn tab with the Evaluate button and progress bar](docs/capturas/linkedin-evaluar.png)

![Evaluator results with traffic-light ratings](docs/capturas/evaluador-semaforo.png)

![Reviewing an opening and its cover letter in the evaluator](docs/capturas/evaluador-revision.png)

## Full version (private)

This repository is the public version. I also use a private one with features I don't publish, out of respect for
third-party terms of service and to protect my data: additional automations that complete the information of each
opening.

---

## Screenshots

Demo instance: real notices from official gazettes, with sample follow-up statuses. The interface is in Spanish.

**Job notices**: deadline in working days, distance, commuting cost and follow-up status.

![Job notices tab with deadlines, distance and status](docs/capturas/convocatorias.png)

**n8n workflow for job notices** (33 nodes): reads the three gazettes, fills in the details with a local LLM and sends the summary.

![n8n workflow with the gazette, Ollama and Telegram branches](docs/capturas/flujo-n8n.png)

**Settings**: filters and alerts, editable without touching code.

![Settings tab](docs/capturas/configuracion.png)

---

## 1. Requirements

| What | What for | Required? |
|---|---|---|
| [Docker Desktop](https://www.docker.com/products/docker-desktop/) | n8n, PostgreSQL and the web interface | Yes |
| [Python 3](https://www.python.org/) | Generating the n8n workflows from the code | Yes (only to generate) |
| [Ollama](https://ollama.com/) with a model (e.g. `qwen3.5:9b`) | Reading the rules of each call | No: without it the summary is still sent, without that data |
| A Telegram bot (created with [@BotFather](https://t.me/BotFather)) | Receiving the daily summary | No: without it the node stays disabled |
| A mailbox with IMAP and LinkedIn job alerts | LinkedIn workflow | No |

The start-up scripts (`.bat` / `.ps1`) are for Windows. On Linux or macOS `docker compose up -d` is enough.

---

## 2. Step-by-step installation

### Step 1. Download the project
```powershell
git clone https://github.com/<your-user>/<this-repo>.git
```
```powershell
cd <this-repo>
```

### Step 2. Create the `.env` file
Copy the template and replace the password with your own:
```powershell
Copy-Item .env.example .env
```
```powershell
notepad .env
```
`.env` is listed in `.gitignore`: it is never committed.

### Step 3. Start the containers
Double-click **`Arrancar n8n.bat`** (it opens Docker Desktop if needed, starts the three containers and opens
n8n), or:
```powershell
docker compose up -d --build
```

| Service | Address | Compose service |
|---|---|---|
| n8n (workflows) | http://localhost:5678 | `n8n` |
| Web interface (job calls and settings) | http://localhost:8080 | `interfaz` |
| PostgreSQL | `localhost:5434` from the PC · `postgres:5432` from n8n | `postgres` |

Everything listens on `127.0.0.1` only: it is not reachable from other computers. If a port is already taken,
change it in `.env` (`PUERTO_N8N`, `PUERTO_DB`, `PUERTO_INTERFAZ`). The commands in this README use
`docker compose exec <service>` and are run **from the project folder**. The first time, PostgreSQL creates
the tables with `db/init.sql` and `db/convocatorias.sql`.

### Step 4. Create your n8n user
Open http://localhost:5678 and create the owner account (it is local: there is no email recovery; if you
forget it, `docker compose exec n8n n8n user-management:reset`).

### Step 5. Create the credentials in n8n
In n8n: **Overview → Credentials → Create credential**. Use **exactly** these names, because the generators
look them up by name:

| Name | Type | Data |
|---|---|---|
| `Postgres account` | Postgres | Host `postgres`, port `5432`, database, user and password from your `.env` |
| `Telegram bot convocatorias` | Telegram API | The token @BotFather gives you (optional) |
| `IMAP account` | IMAP | Your mail provider's IMAP server and an app password (optional, for LinkedIn) |

### Step 6. Generate and import the workflows
With n8n running, the generators query the id of each credential (without taking secrets out of the
container) and write the workflow JSON:
```powershell
python n8n/generar_workflow_bop.py
```
```powershell
docker compose cp n8n/convocatorias_bop_sevilla.workflow.json n8n:/tmp/wf.json
```
```powershell
docker compose exec n8n n8n import:workflow --input=/tmp/wf.json
```
For LinkedIn, do the same with `n8n/generar_workflow_linkedin.py` and
`n8n/linkedin_recoger_ofertas.workflow.json`.

The JSON files in the repository are generated **without credentials**: if you import them as they are,
assign the credentials by hand in each node (the Telegram node comes disabled).

> From Git Bash, prefix commands that contain `/tmp/...` paths with `MSYS_NO_PATHCONV=1`.

### Step 7. Configure and publish
1. Open http://localhost:8080 → **Configuración** (Settings) and set your `conv_telegram_chat_id` (the id of
   the chat where you want the summary; you can find it by writing to the bot and opening
   `https://api.telegram.org/bot<TOKEN>/getUpdates`).
2. If you use Ollama, check `conv_ollama_url` (`http://host.docker.internal:11434`) and `conv_ollama_modelo`.
3. In n8n, open each workflow and click **Publish** so that it runs on its own. Test it first with
   **Execute workflow**.

### Stopping
Double-click **`Parar n8n.bat`** (or `docker compose stop`). Data is kept in Docker volumes.

---

## 3. n8n workflows

The workflows are **not edited by hand in n8n**: they are generated with Python from the files in `n8n/`
(JavaScript of the Code nodes, SQL and the Ollama prompt). That way the code is versioned and can be
reviewed. Importing overwrites the workflow (same id) and unpublishes it: you have to click **Publish** again.

### 3.1 Job calls – BOP Sevilla (33 nodes)

- **When:** Monday to Friday at 9:30 (node "Laborables 9:30").
- **What it does:**
  1. Reads the settings (`config` table).
  2. **BOP Sevilla** (provincial gazette): HTML page of each daily issue; it re-reads the last
     `conv_dias_atras` days to catch up on the days the PC was off.
  3. Classifies each announcement (call rules, new deadline, lists, annual job offer…) and filters by trade
     and distance.
  4. For new calls: record page → PDF of the rules → text → deadline (working days, with holidays).
  5. **BOE** (national gazette, open-data daily summary API, section 2B) and **BOJA** (regional gazette, Atom
     feed, sections 2.2 and 5.2).
  6. Links later publications (lists, selection boards, results) to their call.
  7. **Ollama** reads the pending rules and returns schema-constrained JSON: qualification, fee, requirements,
     exam… With defences against made-up data: the fee and the residency requirement are only accepted if the
     text mentions them, and the fixed rules take precedence over the AI.
  8. Builds the summary and sends it by **Telegram**, even if there is nothing new.
- Politeness towards public websites: one request every 2 s and **never** the BOP search engine (it has
  reCAPTCHA).
- Full design (tables, statuses, deadlines, rules): **[docs/DISENO.md](docs/DISENO.md)** (in Spanish).

Run it by hand from PowerShell:
```powershell
docker compose exec -e N8N_RUNNERS_BROKER_PORT=5690 n8n n8n execute --id=ConvocatoriasSE1
```

### 3.2 LinkedIn – Collect openings (5 nodes)

- **When:** every time an email arrives in the `LinkedIn-Empleos` IMAP folder (configurable in the generator).
- **What it does:** the Code node ([n8n/extraer_ofertas_linkedin.js](n8n/extraer_ofertas_linkedin.js))
  extracts the openings from the email and inserts them into the `ofertas` table
  ([n8n/guardar_ofertas.sql](n8n/guardar_ofertas.sql)), without duplicates (`ON CONFLICT (id) DO NOTHING`).
- **Preparing the mail (Gmail example):** create job alerts in LinkedIn delivered by email, a filter for
  sender `jobalerts-noreply@linkedin.com` → label `LinkedIn-Empleos`, enable IMAP and create an app password
  for the "IMAP account" credential.
- No scraping and no automatic applications: you apply by hand.

---

## 4. Web interface (http://localhost:8080)

FastAPI + build-free HTML/JS, in `interfaz/`. Tabs: **Convocatorias** (job calls: editable status and notes,
filters by trade and km, "Upcoming" with the annual job offers), **LinkedIn** (see below) and
**Configuración** (all the `config` keys). Details in **[interfaz/LEEME.md](interfaz/LEEME.md)** (in Spanish).

### LinkedIn tab

- Lists the openings received by email, with status, notes and filters. It never visits LinkedIn: to keep a job
  description, copy it and paste it into the card.
- **Buscar ahora** (search now): reads the mailbox immediately. Copy `.env.correo.example` to `.env.correo`, fill it
  in and run `docker compose up -d interfaz`. The LinkedIn workflow must be published (it has a local webhook).
- **Exportar .txt**: downloads the visible openings that have a description.
- **Evaluar** (optional, hidden by default): with `EVALUADOR_URL` in `.env`, sends them to your own scoring service
  (`POST /api/evaluar` with `{"texto": …}` and `GET /api/cola`). My [evaluator](https://github.com/Yucsan/evaluador-ofertas-cv-publico) does this.
- On an existing database, apply `db/linkedin.sql` first (the command is in its header).

---

## 5. Settings (`config` table, editable from the web interface)

| Key | What for |
|---|---|
| `conv_palabras_oficio` / `conv_palabras_excluir` | Which announcements count as "your trade" and which are discarded |
| `conv_km_max_temporal` / `conv_km_max_fija` | Maximum distance from the city of Seville (50 / 80 km) |
| `conv_eur_km` | Cost per km to calculate the commute |
| `conv_oficios_sin_aviso` | Trades that are shown but not notified |
| `conv_incluir_programa_social` | Include the social-exclusion prevention programme (registered residents only) |
| `conv_dias_aviso_cierre` | Warn when this many working days are left |
| `conv_dias_atras` | Days of BOP re-read on each run |
| `conv_telegram_chat_id` | Telegram chat that receives the summary |
| `conv_ollama_url` / `conv_ollama_modelo` | Where Ollama is and which model it uses |
| `conv_hora_resumen` | **Not wired up yet**: the real time is the one in the "Laborables 9:30" node |

---

## 6. Database

- `db/init.sql`: `ofertas`, `cv` and `config` tables.
- `db/convocatorias.sql`: `municipios` (106 in the province, with road distance in km), `festivos` (Andalusian
  and local holidays), `convocatorias`, `publicaciones`, functions (`fin_plazo`, `guardar_boe`,
  `guardar_boja`, `enlazar_seguimiento`…) and `conv_*` keys.
- Both are applied automatically **only when the database is first created**. On an existing database, changes
  are applied by hand.

---

## 7. Backups and moving to another computer

The data lives in Docker volumes (`n8n_data`: user, workflows, credentials and executions; `db_data`:
database) and is not committed to git.

Full copy to the `traspaso\` folder (it contains secrets: do not upload or share it):
```powershell
powershell -ExecutionPolicy Bypass -File exportar_datos.ps1
```
On the other computer, with the project cloned and the `traspaso\` folder copied into it:
```powershell
powershell -ExecutionPolicy Bypass -File importar_datos.ps1
```
`importar_datos.ps1` never overwrites volumes that already exist.

Database only (saved in `data/`, outside git):
```powershell
docker compose exec postgres sh -c 'pg_dump -U "$POSTGRES_USER" "$POSTGRES_DB" > /tmp/backup.sql'
```
```powershell
docker compose cp postgres:/tmp/backup.sql "data\backup_$(Get-Date -Format yyyyMMdd).sql"
```

---

## 8. Structure

| Folder / file | Contents |
|---|---|
| `docker-compose.yml` | The three services |
| `.env.example` | Template for database credentials and ports (copy to `.env`) |
| `Arrancar n8n.bat`, `arrancar_n8n.ps1`, `Parar n8n.bat` | Start and stop on Windows |
| `exportar_datos.ps1`, `importar_datos.ps1` | Move data to another computer (`traspaso\` folder, outside git) |
| `n8n/` | Workflow code (JS, SQL, Ollama prompt), generators and generated JSON |
| `db/` | SQL schema and municipality and holiday data |
| `interfaz/` | Local web interface (FastAPI) |
| `docs/DISENO.md` | Design of the job-call system |
| `LICENSE` | MIT license |

---

## 9. Known issues

| Symptom | Fix |
|---|---|
| Docker does not start after a reboot ("initializing Secrets Engine … engine.sock") | Use `Arrancar n8n.bat`, which moves the stuck socket folder out of the way |
| `n8n execute` fails because of the broker port | Add `-e N8N_RUNNERS_BROKER_PORT=5690` |
| The Telegram summary does not arrive | Check that the workflow is **published**, that the Telegram node has a credential and is not disabled, and the `conv_telegram_chat_id` |
| The PC was off at 9:30 | n8n does not recover missed runs: run the workflow by hand; nothing is lost because it re-reads the last days |
| Ollama does not respond | Open Ollama; n8n looks for it at `http://host.docker.internal:11434` |
| The LinkedIn extractor misses a field | Known bug with some email formats (shifted fields) |

---

## 10. To do

- Wire `conv_hora_resumen` to the workflow's real schedule.
- Fix the LinkedIn extractor on emails with shifted fields and accept recommendation emails ("New jobs similar
  to…", sender `jobs-noreply@linkedin.com`).

---

## License

[MIT](LICENSE) © 2026 Yucsan.
