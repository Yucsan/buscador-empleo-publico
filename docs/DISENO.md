# Convocatorias públicas (provincia de Sevilla) — diseño

Documento de diseño del flujo de convocatorias: tablas, estados, plazos y reglas.
Las secciones "Implementación" describen lo que ya está construido.

## 1. Idea clave: un proceso, muchas publicaciones

Una misma convocatoria aparece varias veces y en varios boletines:

```
BOP  Bases de la convocatoria ......... (aquí empieza todo; bolsas: abre el plazo)
BOE  Anuncio de convocatoria .......... (plazas fijas: abre el plazo de 20 días hábiles)
BOJA Extracto (a veces)
BOP  Lista provisional de admitidos ... (10 días para subsanar)
BOP  Lista definitiva + tribunal + fecha de examen
BOP  Resultado / bolsa constituida / nombramiento
```

Por eso se usan **dos tablas**:

- `publicaciones`: cada anuncio tal cual sale en un boletín (lo que lee n8n). Nunca se duplica: su id es el código oficial (CVE).
- `convocatorias`: el proceso real al que te puedes presentar, con su plazo y tu estado. Agrupa sus publicaciones.

Las ofertas de LinkedIn siguen en `ofertas` (otra pestaña). No se mezclan: tienen ciclos de vida distintos.

## 2. Tabla `publicaciones`

| Campo | Tipo | Ejemplo / notas |
|---|---|---|
| `id` | TEXT PK | `BOP-SE-2026-230019`, `BOE-A-2026-25308`, `BOJA26-234-...` |
| `boletin` | TEXT | `BOP` · `BOE` · `BOJA` |
| `fecha` | DATE | 2026-11-27 |
| `titulo` | TEXT | título completo del anuncio |
| `organismo` | TEXT | La Puebla de Cazalla / Área del Empleado Público / Consejería… |
| `seccion` | TEXT | BOJA `5.2`, BOE `2B`, BOP categoría si existe |
| `tipo` | TEXT | ver tabla de tipos (sección 4) |
| `url` | TEXT | página del anuncio |
| `url_pdf` | TEXT | PDF del anuncio |
| `texto` | TEXT | texto extraído del PDF (solo de las relevantes) |
| `relevante` | BOOLEAN | pasa el filtro de oficio |
| `motivo_filtro` | TEXT | "palabra: limpieza; tipo: bases" (para afinar el filtro) |
| `convocatoria_id` | INT FK | NULL hasta que se enlaza |
| `encontrada` | TIMESTAMPTZ | cuándo la leyó n8n |

Se guardan **todas** las publicaciones (también las no relevantes, sin texto): ocupan poco (~40/día)
y permiten revisar después si el filtro se dejó algo.

## 3. Tabla `convocatorias`

| Campo | Tipo | Notas |
|---|---|---|
| `id` | SERIAL PK | |
| `organismo` | TEXT | municipio o entidad |
| `puesto` | TEXT | "Peón de Limpieza", "Limpieza eventos (Feria, Navidad…)" |
| `oficio` | TEXT | categoría normalizada: limpieza · peón · conserje · mantenimiento · jardinería · ayuda a domicilio · otro |
| `vinculo` | TEXT | `bolsa_temporal` · `plaza_fija` · `interinidad` · `programa_social` |
| `sistema` | TEXT | `concurso` (sin examen) · `oposicion` · `concurso-oposicion` |
| `num_plazas` | INT | NULL en bolsas |
| `plazo_dias` | INT | 10, 20… |
| `plazo_desde` | TEXT | `BOP` o `BOE` (de qué publicación se cuenta) |
| `plazo_inicio` | DATE | calculado |
| `plazo_fin` | DATE | calculado (aproximado, ver sección 6) |
| `requisitos` | TEXT | resumen |
| `titulacion` | TEXT | certificado escolaridad / ESO / ninguna |
| `tasa` | NUMERIC | € |
| `empadronamiento` | BOOLEAN | si exige estar empadronado |
| `examen` | BOOLEAN | hay prueba o no |
| `presentacion` | TEXT | sede electrónica / registro / ambos + URL |
| `km_sevilla` | INT | desde tabla de municipios |
| `estado` | TEXT | ver sección 5 |
| `extraido_por` | TEXT | `regex` · `ollama` · `manual` |
| `notas` | TEXT | tuyas |
| `creada`, `actualizada` | TIMESTAMPTZ | |

Tablas auxiliares:

- `municipios (nombre, km_sevilla, transporte)` — los 106 municipios de la provincia; se rellena una vez.
- `festivos (fecha, ambito)` — nacionales + Andalucía + Sevilla; para contar días hábiles.

## 4. Tipo de publicación (según el inicio del título)

| Empieza por… | `tipo` | ¿Crea convocatoria? |
|---|---|---|
| Bases de la convocatoria… / creación de una bolsa… | `bases` | **Sí** |
| Apertura de nuevo plazo… | `nuevo_plazo` | Sí (o reabre una existente) |
| BOE "referente a la convocatoria…" / "convoca…" | `convocatoria_boe` | No: enlaza y fija el plazo |
| Oferta de empleo público | `oep` | No: aviso de plazas futuras |
| Lista provisional… | `lista_provisional` | No: enlaza |
| Lista definitiva… / tribunal / fecha de comienzo | `lista_definitiva` | No: enlaza |
| Nombramiento… / resultado / bolsa constituida | `resultado` | No: enlaza |
| Corrección de errores / modificación… | `correccion` | No: enlaza |
| Extracto…, becas, subvenciones, ordenanzas… | `otro` | No |

## 5. Estados de una convocatoria (tu seguimiento)

```
nueva → interesa → presentada → admitida → examen → en_bolsa / aprobada → contratada
   ↘ descartada            ↘ excluida (subsanar)        ↘ no_superada
esperando_boe   (plaza fija: bases publicadas, plazo aún no abierto)
plazo_cerrado   (automático si no te presentaste y pasó plazo_fin)
```

Cuando una convocatoria está en `presentada` o después, sus nuevas publicaciones (listas, fechas de examen)
te llegan como aviso aunque no tengan palabras de oficio.

## 6. Plazos

- Bolsas temporales: normalmente **10 días hábiles desde el día siguiente al BOP**.
- Plazas fijas: **20 días hábiles desde el día siguiente al BOE** → hasta que salga el BOE, estado `esperando_boe`.
- Días hábiles: lunes a viernes menos festivos nacionales, autonómicos y locales.
  Los festivos locales de cada pueblo no los tenemos → el `plazo_fin` se muestra como **aproximado**
  y se avisa con margen (3 días antes).
- Ejemplo: La Puebla de Cazalla, BOP 27-nov, 10 días hábiles → del 30-nov al 15-dic (7 y 8-dic son festivos).
  Función SQL: `fin_plazo('2026-11-27', 10, 'La Puebla de Cazalla')` → 2026-12-15.
- Festivos cargados: Andalucía 2026 y 2027 (decretos oficiales) y locales 2027 de 100 municipios.
  Faltan los locales de 2026 (solo afectan a lo que queda de diciembre) y 6 municipios que no los comunicaron.
  Cada año: cargar el decreto autonómico (BOJA, mayo) y la resolución de fiestas locales (BOJA, octubre).

## 7. Enlazar publicaciones con su convocatoria

1. **BOE → BOP**: el texto del BOE dice "En el «Boletín Oficial de la Provincia de Sevilla» número N, de fecha F,
   se han publicado las bases…". Se busca la publicación BOP con ese número/fecha y mismo municipio. Fiable.
2. **Listas, tribunales, resultados** (BOP): mismo `organismo` + mismo `puesto` normalizado
   (sin tildes, singular, sin "vacante en la plantilla…") + abierta en los últimos 18 meses.
3. Si hay más de un candidato o ninguno → queda sin enlazar y la interfaz te pide elegir.
   Los procesos anteriores a que empecemos no existen en la tabla: esas publicaciones quedan sueltas (no pasa nada).

## 8. Extracción de datos de las bases

- **Del título** (regex, gratis): organismo, puesto, nº de plazas, bolsa/plaza fija, OEP.
- **Del PDF** (solo publicaciones `bases`/`nuevo_plazo` relevantes, ~2-5 por semana):
  - Regex: "plazo … de N días hábiles", "contados desde … Boletín Oficial de la Provincia/del Estado".
  - Ollama (local) con una pregunta fija que devuelve JSON: requisitos, titulación, tasa, empadronamiento, examen, cómo presentar.
  - Siempre se guarda el enlace al PDF: **lo que diga la IA es orientativo; manda el PDF**.
- Un sistema RAG no hace falta en esta fase: basta con una pregunta fija sobre el texto de las bases.

**Hecho (paso 4, 3-dic-2026):** rama IA del flujo, entre "Enlazar seguimiento" y "Resumen":
`Pendientes IA` (convocatorias `extraido_por = regex`, no cerradas, con texto ≥ 2000 caracteres; máx. 20 por ejecución)
→ `Pregunta IA` (corta anexos y limita a 24 000 caracteres) → `Ollama` (`/api/chat`, `qwen3.5:9b`, JSON con esquema,
temperatura 0) → `Respuesta IA` → `Guardar IA` (marca `extraido_por = ollama`).
- Pregunta en `n8n/ollama_pregunta_bases.txt`; código en `bop_sevilla_ia_pregunta.js` / `bop_sevilla_ia_respuesta.js`.
- Config: `conv_ollama_url` (`http://host.docker.internal:11434`) y `conv_ollama_modelo`.
- Defensas contra inventos (probadas con las bases reales): los requisitos generales se quitan con reglas fijas aunque
  el modelo los devuelva; la tasa y el empadronamiento solo se aceptan si el texto habla de ellos; de la sede solo se
  guarda el dominio; `sistema` y `examen` de las reglas fijas mandan sobre la IA; no se toca `actualizada`.
- ~10 s por convocatoria con una GPU de 8 GB. Si Ollama está apagado, la rama falla en silencio, el resumen sale igual
  y esas convocatorias se reintentan al día siguiente.
- Fallos conocidos: a veces deja la titulación vacía aunque esté en el texto (p. ej. Lora del Río). Es orientativo.

## 9. Filtro de oficio (configurable desde la interfaz, tabla `config`)

- `conv_palabras_oficio`: peón, limpieza, limpiador, operario, conserje, ordenanza, mantenimiento, jardinero, auxiliar de servicios, ayuda a domicilio…
- `conv_palabras_excluir`: beca, subvención, extracto núm, ordenanza fiscal, padrón, licitación…
- `conv_km_max_temporal`: 50 — distancia máxima (desde Sevilla capital) para bolsas y contratos temporales.
- `conv_km_max_fija`: 80 — distancia máxima para plazas fijas (compensa más ir lejos o mudarse).
  Lo que quede fuera de rango no se descarta: va a un apartado plegado "Más lejos" y no genera aviso.
  Cada tarjeta muestra los km y un coste aproximado del trayecto diario (ida y vuelta × €/km configurable, `conv_eur_km`: 0,12).
- `conv_incluir_programa_social`: false (Programa de Prevención de la Exclusión Social: solo empadronados en exclusión).
- `conv_hora_resumen`: 9:30 (el BOP sale de madrugada). La hora real está en el disparador del flujo.
- `conv_dias_atras`: 5 — días laborables del BOP que se releen en cada ejecución (recupera días con el PC apagado).

## Implementación (paso 2, hecho 3-dic-2026)

Flujo n8n **Convocatorias – BOP Sevilla**: se genera con `python n8n/generar_workflow_bop.py` a partir de
`n8n/bop_sevilla_clasificar.js`, `bop_sevilla_leer_bases.js`, `bop_sevilla_mensaje.js` y `bop_sevilla.sql`.
Tras cambiar cualquiera: regenerar e importar (`docker compose cp` + `n8n import:workflow`, sobrescribe el mismo id).
La web del BOP pagina de 50 en 50: se piden `?page=1` y `?page=2` de cada día.

## Implementación (paso 3, hecho 3-dic-2026): BOE, BOJA y seguimiento

Mismo flujo, rama de abajo: `Fechas BOE → Sumario BOE → Anuncios BOE Sevilla → Texto BOE → Leer BOE → Guardar BOE
→ Feed BOJA → Leer BOJA → Guardar BOJA → Enlazar seguimiento → Resumen → Mensaje → Telegram`.

- Código común de los nodos Code en `n8n/comun_convocatorias.js` (el generador lo antepone).
- **BOE** (`boe_leer.js` + función SQL `guardar_boe`): sección 2B › Administración Local › "(Sevilla)".
  Lee del texto la fecha del BOP con las bases, cada plaza (puesto, nº, sistema, turno) y el plazo.
  - Si la plaza ya estaba "esperando BOE" **y el BOP citado es el mismo** → se le pone el plazo ("Abre el plazo").
    Mismo puesto con otra fecha de BOP es otra convocatoria (p. ej. un mismo ayuntamiento con 5 plazas en abril y 2 en noviembre).
  - Si no la teníamos y es de oficio (turno libre) → se crea. El BOE puede salir **meses** después del BOP
    (Carmona: BOP dic-2024 → BOE nov-2026), así que esto es lo normal.
- **BOJA** (`boja_leer.js` + `guardar_boja`): feed Atom, secciones 2.2 y 5.2; solo ayuntamientos de la provincia
  y convocatorias de oficio de la Junta. Si la web no responde, se reintenta 3 veces y el resumen lo avisa.
- **Seguimiento** (`enlazar_seguimiento`): listas, tribunales, resultados y correcciones del BOP se enganchan a su
  convocatoria (mismo municipio + el puesto aparece en el título; si encaja con varias, no se enlaza).
  Si aparece la lista de admitidos de una convocatoria en `nueva`/`interesa`, pasa a `plazo_cerrado`.
- Se excluye la **promoción interna** (solo para quien ya trabaja en ese ayuntamiento).
- Resumen nuevo: "🟢 Abre el plazo (salió en el BOE)" y "🔔 Novedades de las que sigues" (estados `interesa` en adelante).

Pendiente: los PDF del BOJA no se leen (rara vez aportan algo para Sevilla); el plazo de las bolsas que no lo
dicen con una frase reconocible queda como "mira las bases" hasta el paso 4 (Ollama).

## 10. Flujo en n8n (lunes a viernes)

```
09:00 ─┬─ BOP: página del día → lista de anuncios ─┐
       ├─ BOE: API sumario → 2B Administración Local → título contiene "(Sevilla)" → texto
       └─ BOJA: feed Atom → secciones 2.2 y 5.2 → Sevilla/municipio de la provincia
                         │
             guardar en `publicaciones` (ON CONFLICT DO NOTHING RETURNING → solo nuevas)
                         │
             clasificar tipo + filtro de oficio
                         │
         bases/nuevo_plazo relevantes → PDF → regex + Ollama → crear `convocatorias`
         resto → intentar enlazar con convocatoria existente
                         │
             Telegram: "2 convocatorias nuevas · 1 plazo cierra en 3 días · 1 lista publicada de una tuya"
```

Reglas de cortesía: una petición cada 2 s, User-Agent de navegador (el BOJA lo exige), nunca el buscador del BOP (tiene reCAPTCHA).

## 11. Pestaña "Convocatorias" en la interfaz

- Arriba: contadores (abiertas que te interesan · cierran esta semana · en seguimiento).
- Lista ordenada por `plazo_fin` (lo que cierra antes, primero), con: puesto, municipio y km, bolsa/fija,
  examen sí/no, días que quedan, estado.
- Filtros: oficio, km máximo, solo sin examen, estado.
- Detalle: datos extraídos, enlace al PDF y a la sede electrónica, historial de publicaciones (línea de tiempo), notas, cambiar estado.
- Bandeja "Sin enlazar": publicaciones que el sistema no supo asignar.

## 12. Preguntas abiertas

1. ~~Distancia~~ → decidido: km configurable, por defecto 50 (temporal) / 80 (fija).
2. ~~Ayuda a domicilio~~ → decidido: se muestra con etiqueta "requiere certificado", sin aviso a Telegram (`conv_oficios_sin_aviso`: ["ayuda a domicilio"]).
3. ~~OEP~~ → decidido: apartado aparte "Próximamente" con las plazas de oficio anunciadas; sin aviso.
4. ~~Telegram~~ → decidido: resumen todos los días laborables a las 9:30, aunque sea "hoy no hay nada nuevo"
   (incluye: nuevas, plazos que cierran en ≤3 días, novedades de las que sigues, nº de OEP nuevas).

Todas las preguntas abiertas están resueltas (3-dic-2026). Siguiente paso: construir.
