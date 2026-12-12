-- Consultas del flujo "Convocatorias – BOP Sevilla" (n8n · nodos Postgres · Execute Query).
-- Cada bloque va en su nodo; los $1, $2… se rellenan en Options → Query Parameters.

-- ════════════════════════════════════════════════════════════════
-- Nodo "Config"  (sin parámetros)
-- ════════════════════════════════════════════════════════════════
SELECT
  (SELECT jsonb_object_agg(clave, valor) FROM config WHERE clave LIKE 'conv_%') AS cfg,
  (SELECT json_agg(json_build_object('nombre', nombre, 'nombre_norm', nombre_norm, 'alias', alias, 'km', km_sevilla))
     FROM municipios) AS municipios;


-- ════════════════════════════════════════════════════════════════
-- Nodo "Guardar publicaciones"
-- $1 = {{ [ JSON.stringify($json.publicaciones) ] }}
-- Guarda las publicaciones nuevas y crea una convocatoria por cada relevante.
-- Devuelve SOLO las convocatorias recién creadas (para ir a por su PDF).
-- ════════════════════════════════════════════════════════════════
WITH datos AS (
  SELECT * FROM jsonb_to_recordset($1::jsonb) AS d(
    id TEXT, boletin TEXT, fecha DATE, titulo TEXT, organismo TEXT, municipio TEXT, seccion TEXT,
    tipo TEXT, url TEXT, relevante BOOLEAN, motivo_filtro TEXT, crea_conv BOOLEAN, conv JSONB)
), nuevas AS (
  SELECT d.* FROM datos d
  WHERE NOT EXISTS (SELECT 1 FROM publicaciones p WHERE p.id = d.id)
), convs AS (
  INSERT INTO convocatorias (origen, organismo, municipio, puesto, oficio, vinculo, num_plazas, plazo_desde, estado)
  SELECT n.id, n.conv->>'organismo', n.conv->>'municipio', n.conv->>'puesto', n.conv->>'oficio',
         n.conv->>'vinculo', (n.conv->>'num_plazas')::INT, n.conv->>'plazo_desde', n.conv->>'estado'
  FROM nuevas n
  WHERE n.crea_conv
  ON CONFLICT (origen) DO NOTHING
  RETURNING id, origen
), pubs AS (
  INSERT INTO publicaciones (id, boletin, fecha, titulo, organismo, municipio, seccion, tipo, url,
                             relevante, motivo_filtro, convocatoria_id)
  SELECT n.id, n.boletin, n.fecha, n.titulo, n.organismo, n.municipio, n.seccion, n.tipo, n.url,
         n.relevante, n.motivo_filtro, c.id
  FROM nuevas n LEFT JOIN convs c ON c.origen = n.id
  ON CONFLICT (id) DO NOTHING
  RETURNING id, fecha, municipio, url, convocatoria_id
)
SELECT * FROM pubs WHERE convocatoria_id IS NOT NULL;


-- ════════════════════════════════════════════════════════════════
-- Nodo "Guardar plazo"
-- $1 convocatoria_id · $2 publicación · $3 texto del PDF · $4 url del PDF
-- $5 plazo_dias · $6 'habiles' | 'naturales' · $7 plazo_desde (BOP/BOE/BOJA) · $8 sistema · $9 examen
-- Si el plazo cuenta desde el BOP se calcula ya; si cuenta desde el BOE, queda esperando.
-- ════════════════════════════════════════════════════════════════
WITH pub AS (
  UPDATE publicaciones SET texto = NULLIF($3, ''), url_pdf = NULLIF($4, '')
  WHERE id = $2
  RETURNING fecha
)
UPDATE convocatorias c SET
  plazo_dias   = COALESCE(NULLIF($5, '')::INT, c.plazo_dias),
  plazo_desde  = COALESCE(NULLIF($7, ''), c.plazo_desde),
  sistema      = COALESCE(NULLIF($8, ''), c.sistema),
  examen       = COALESCE(NULLIF($9, '')::BOOLEAN, c.examen),
  plazo_inicio = CASE WHEN COALESCE(NULLIF($7, ''), c.plazo_desde) = 'BOP' AND NULLIF($5, '') IS NOT NULL
                      THEN pub.fecha + 1 END,
  plazo_fin    = CASE WHEN COALESCE(NULLIF($7, ''), c.plazo_desde) <> 'BOP' OR NULLIF($5, '') IS NULL THEN NULL
                      WHEN $6 = 'naturales' THEN pub.fecha + NULLIF($5, '')::INT
                      ELSE fin_plazo(pub.fecha, NULLIF($5, '')::INT, c.municipio) END,
  estado       = CASE WHEN COALESCE(NULLIF($7, ''), c.plazo_desde) = 'BOE' AND c.estado = 'nueva'
                      THEN 'esperando_boe' ELSE c.estado END,
  actualizada  = now()
FROM pub
WHERE c.id = $1::INT
RETURNING c.id, c.puesto, c.plazo_dias, c.plazo_desde, c.plazo_fin, c.sistema, c.examen;


-- ════════════════════════════════════════════════════════════════
-- Nodo "Resumen"
-- $1 = momento en que empezó la ejecución (para saber qué es nuevo de hoy)
-- ════════════════════════════════════════════════════════════════
WITH cerrar AS (
  -- Las que no has movido y ya pasaron de plazo se cierran solas
  UPDATE convocatorias SET estado = 'plazo_cerrado', actualizada = now()
  WHERE estado IN ('nueva', 'interesa') AND plazo_fin < current_date
  RETURNING id
), cfg AS (
  SELECT jsonb_object_agg(clave, valor) AS v FROM config WHERE clave LIKE 'conv_%'
), conv AS (
  SELECT c.*, m.km_sevilla AS km, m.min_sevilla AS minutos,
         CASE WHEN c.plazo_fin IS NULL THEN NULL
              ELSE (SELECT count(*) FROM generate_series(current_date, c.plazo_fin, '1 day') g(d)
                    WHERE EXTRACT(ISODOW FROM g.d) < 6
                      AND NOT EXISTS (SELECT 1 FROM festivos f WHERE f.fecha = g.d::DATE
                                        AND (f.ambito = 'andalucia' OR f.municipio = c.municipio))) END AS habiles_restantes,
         (SELECT url FROM publicaciones p WHERE p.convocatoria_id = c.id ORDER BY p.fecha LIMIT 1) AS url
  FROM convocatorias c LEFT JOIN municipios m ON m.nombre = c.municipio
)
SELECT
  (SELECT v FROM cfg) AS cfg,
  (SELECT COALESCE(json_agg(conv ORDER BY plazo_fin NULLS LAST), '[]') FROM conv
     WHERE creada >= $1::TIMESTAMPTZ
       AND (plazo_fin IS NULL OR plazo_fin >= current_date)) AS nuevas,
  (SELECT COALESCE(json_agg(conv ORDER BY plazo_fin), '[]') FROM conv, cfg
     WHERE creada < $1::TIMESTAMPTZ
       AND estado IN ('nueva', 'interesa')
       AND plazo_fin >= current_date
       AND habiles_restantes <= (cfg.v->>'conv_dias_aviso_cierre')::INT) AS cierran,
  (SELECT COALESCE(json_agg(json_build_object('organismo', organismo, 'fecha', fecha, 'url', url)), '[]')
     FROM publicaciones WHERE tipo = 'oep' AND encontrada >= $1::TIMESTAMPTZ) AS oep,
  -- Plazas que ya conocíamos (del BOP) y hoy han salido en el BOE: se abre el plazo
  (SELECT COALESCE(json_agg(conv ORDER BY plazo_fin), '[]') FROM conv
     WHERE creada < $1::TIMESTAMPTZ AND actualizada >= $1::TIMESTAMPTZ
       AND plazo_desde = 'BOE' AND plazo_fin >= current_date) AS abren,
  -- Novedades (listas, tribunal, resultados…) de las convocatorias que te interesan o sigues
  (SELECT COALESCE(json_agg(json_build_object('puesto', c.puesto, 'municipio', COALESCE(c.municipio, c.organismo),
                                              'estado', c.estado, 'tipo', p.tipo, 'boletin', p.boletin,
                                              'titulo', p.titulo, 'url', p.url) ORDER BY p.fecha), '[]')
     FROM publicaciones p JOIN convocatorias c ON c.id = p.convocatoria_id
     WHERE p.encontrada >= $1::TIMESTAMPTZ
       AND p.id IS DISTINCT FROM c.origen AND p.id NOT LIKE c.origen || '#%'
       AND c.estado NOT IN ('nueva', 'esperando_boe', 'descartada', 'plazo_cerrado')) AS novedades;


-- ════════════════════════════════════════════════════════════════
-- Nodo "Guardar BOE"   $1 = {{ [ JSON.stringify($json.boe) ] }}
-- ════════════════════════════════════════════════════════════════
SELECT guardar_boe($1::jsonb) AS resultado;


-- ════════════════════════════════════════════════════════════════
-- Nodo "Guardar BOJA"   $1 = {{ [ JSON.stringify($json.boja) ] }}
-- ════════════════════════════════════════════════════════════════
SELECT guardar_boja($1::jsonb) AS resultado;


-- ════════════════════════════════════════════════════════════════
-- Nodo "Enlazar seguimiento"  (sin parámetros)
-- ════════════════════════════════════════════════════════════════
SELECT enlazar_seguimiento() AS resultado;

-- ════════════════════════════════════════════════════════════════
-- Nodo "Pendientes IA"  (sin parámetros)
-- ════════════════════════════════════════════════════════════════
-- Convocatorias con el texto de sus bases que Ollama aún no ha leído (las de días anteriores también:
-- si un día Ollama estaba apagado, se recuperan). Los textos cortos (<2000) son anuncios del BOE que
-- solo remiten a las bases: no merece la pena.
SELECT c.id, t.texto
FROM convocatorias c
CROSS JOIN LATERAL (SELECT p.texto FROM publicaciones p
                    WHERE p.convocatoria_id = c.id AND length(p.texto) >= 2000
                    ORDER BY length(p.texto) DESC LIMIT 1) t
WHERE c.extraido_por = 'regex'
  AND c.estado NOT IN ('plazo_cerrado', 'descartada')
ORDER BY c.id
LIMIT 20;

-- ════════════════════════════════════════════════════════════════
-- Nodo "Guardar IA"   $1 convocatoria · $2 JSON con lo extraído ('' si Ollama falló → no se toca)
-- ════════════════════════════════════════════════════════════════
-- Sistema y examen: manda lo que sacaron las reglas fijas; la IA solo rellena si estaban vacíos.
-- No se toca `actualizada` (el resumen la usa para detectar "abre el plazo en el BOE").
UPDATE convocatorias c SET
  requisitos      = NULLIF(x.j->>'requisitos', ''),
  titulacion      = NULLIF(x.j->>'titulacion', ''),
  tasa            = (x.j->>'tasa')::NUMERIC,
  empadronamiento = (x.j->>'empadronamiento')::BOOLEAN,
  presentacion    = NULLIF(x.j->>'presentacion', ''),
  url_sede        = COALESCE(c.url_sede, NULLIF(x.j->>'url_sede', '')),
  sistema         = COALESCE(c.sistema, NULLIF(x.j->>'sistema', '')),
  examen          = COALESCE(c.examen, (x.j->>'examen')::BOOLEAN),
  extraido_por    = 'ollama'
FROM (SELECT NULLIF($2, '')::JSONB AS j) x
WHERE c.id = $1::INT AND x.j IS NOT NULL
RETURNING c.id, c.puesto, c.titulacion, c.tasa;
