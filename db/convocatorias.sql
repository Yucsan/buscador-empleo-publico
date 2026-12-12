-- Convocatorias públicas de la provincia de Sevilla (BOP, BOE, BOJA).
-- Diseño: convocatorias/DISENO.md
-- Se puede ejecutar varias veces sin romper nada (IF NOT EXISTS / ON CONFLICT).
-- No toca la tabla `ofertas` (LinkedIn).

-- ─── Municipios de la provincia (distancias desde Sevilla capital) ───
CREATE TABLE IF NOT EXISTS municipios (
    nombre       TEXT PRIMARY KEY,              -- nombre oficial: "La Puebla de Cazalla"
    nombre_norm  TEXT NOT NULL UNIQUE,          -- sin tildes, minúsculas: "la puebla de cazalla"
    alias        TEXT[] NOT NULL DEFAULT '{}',  -- otras formas en los boletines: "puebla de cazalla, la"
    ine          TEXT,
    km_sevilla   INTEGER NOT NULL,              -- por carretera
    min_sevilla  INTEGER,                       -- minutos en coche
    lat          NUMERIC(8,5),
    lon          NUMERIC(8,5)
);

-- ─── Festivos para contar días hábiles ───
CREATE TABLE IF NOT EXISTS festivos (
    fecha        DATE NOT NULL,
    ambito       TEXT NOT NULL CHECK (ambito IN ('andalucia','local')),  -- andalucia = nacionales + autonómicos
    municipio    TEXT REFERENCES municipios(nombre),
    descripcion  TEXT,
    CHECK ((ambito = 'local') = (municipio IS NOT NULL))
);
CREATE UNIQUE INDEX IF NOT EXISTS festivos_uq ON festivos (fecha, COALESCE(municipio, ''));

-- ─── Convocatorias: el proceso al que te presentas ───
CREATE TABLE IF NOT EXISTS convocatorias (
    id               SERIAL PRIMARY KEY,
    organismo        TEXT NOT NULL,                       -- tal como sale en el boletín
    municipio        TEXT REFERENCES municipios(nombre),  -- para km y festivos locales
    puesto           TEXT NOT NULL,
    oficio           TEXT NOT NULL DEFAULT 'otro'
                     CHECK (oficio IN ('limpieza','peon','conserje','mantenimiento','jardineria','ayuda_domicilio','otro')),
    vinculo          TEXT CHECK (vinculo IN ('bolsa_temporal','plaza_fija','interinidad','programa_social')),
    sistema          TEXT CHECK (sistema IN ('concurso','oposicion','concurso-oposicion')),
    num_plazas       INTEGER,
    plazo_dias       INTEGER,                             -- días hábiles
    plazo_desde      TEXT CHECK (plazo_desde IN ('BOP','BOE','BOJA')),
    plazo_inicio     DATE,
    plazo_fin        DATE,                                -- aproximado (festivos locales)
    requisitos       TEXT,
    titulacion       TEXT,
    tasa             NUMERIC(8,2),
    empadronamiento  BOOLEAN,
    examen           BOOLEAN,
    presentacion     TEXT,                                -- cómo y dónde presentar la solicitud
    url_sede         TEXT,
    estado           TEXT NOT NULL DEFAULT 'nueva'
                     CHECK (estado IN ('nueva','interesa','esperando_boe','presentada','admitida','excluida',
                                       'examen','en_bolsa','aprobada','contratada','no_superada',
                                       'descartada','plazo_cerrado')),
    extraido_por     TEXT NOT NULL DEFAULT 'regex' CHECK (extraido_por IN ('regex','ollama','manual')),
    notas            TEXT,
    creada           TIMESTAMPTZ NOT NULL DEFAULT now(),
    actualizada      TIMESTAMPTZ NOT NULL DEFAULT now()
);
-- Publicación que la creó (evita duplicar la convocatoria si n8n relee el mismo boletín)
ALTER TABLE convocatorias ADD COLUMN IF NOT EXISTS origen TEXT UNIQUE;
CREATE INDEX IF NOT EXISTS convocatorias_estado_idx ON convocatorias (estado);
CREATE INDEX IF NOT EXISTS convocatorias_plazo_idx  ON convocatorias (plazo_fin);

-- ─── Publicaciones: cada anuncio tal cual sale en un boletín ───
CREATE TABLE IF NOT EXISTS publicaciones (
    id               TEXT PRIMARY KEY,                    -- BOP-SE-2026-230019 / BOE-A-2026-25308 / BOJA26-234-...
    boletin          TEXT NOT NULL CHECK (boletin IN ('BOP','BOE','BOJA')),
    fecha            DATE NOT NULL,
    titulo           TEXT NOT NULL,
    organismo        TEXT,
    municipio        TEXT REFERENCES municipios(nombre),
    seccion          TEXT,
    tipo             TEXT NOT NULL DEFAULT 'otro'
                     CHECK (tipo IN ('bases','nuevo_plazo','convocatoria_boe','oep','lista_provisional',
                                     'lista_definitiva','resultado','correccion','otro')),
    url              TEXT,
    url_pdf          TEXT,
    texto            TEXT,                                -- solo de las relevantes
    relevante        BOOLEAN NOT NULL DEFAULT false,
    motivo_filtro    TEXT,
    convocatoria_id  INTEGER REFERENCES convocatorias(id) ON DELETE SET NULL,
    encontrada       TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS publicaciones_fecha_idx ON publicaciones (fecha DESC);
CREATE INDEX IF NOT EXISTS publicaciones_conv_idx  ON publicaciones (convocatoria_id);
CREATE INDEX IF NOT EXISTS publicaciones_relev_idx ON publicaciones (relevante, tipo);

-- ─── Días hábiles ───
-- Devuelve el último día de un plazo de `n` días hábiles que empieza a contar
-- el día siguiente a `publicado`. Salta sábados, domingos, festivos de Andalucía
-- y los locales del municipio (si se indica).
CREATE OR REPLACE FUNCTION fin_plazo(publicado DATE, n INTEGER, p_municipio TEXT DEFAULT NULL)
RETURNS DATE LANGUAGE plpgsql STABLE AS $$
DECLARE
    d DATE := publicado;
    contados INTEGER := 0;
BEGIN
    IF n IS NULL OR n <= 0 THEN RETURN NULL; END IF;
    WHILE contados < n LOOP
        d := d + 1;
        CONTINUE WHEN EXTRACT(ISODOW FROM d) IN (6, 7);
        CONTINUE WHEN EXISTS (
            SELECT 1 FROM festivos f
            WHERE f.fecha = d
              AND (f.ambito = 'andalucia' OR f.municipio = p_municipio));
        contados := contados + 1;
    END LOOP;
    RETURN d;
END $$;

-- ─── Texto normalizado (sin tildes, minúsculas, sin signos) para comparar puestos ───
CREATE EXTENSION IF NOT EXISTS unaccent;
CREATE OR REPLACE FUNCTION norm_txt(t TEXT) RETURNS TEXT LANGUAGE sql IMMUTABLE AS $$
    SELECT btrim(regexp_replace(lower(unaccent(COALESCE(t, ''))), '[^a-z0-9ñ]+', ' ', 'g'))
$$;
-- ¿Un puesto es el otro? ("Peón de Limpieza" ⊂ "dos plazas de Peón de Limpieza vacantes…")
CREATE OR REPLACE FUNCTION mismo_puesto(a TEXT, b TEXT) RETURNS BOOLEAN LANGUAGE sql IMMUTABLE AS $$
    SELECT length(norm_txt(a)) >= 5 AND length(norm_txt(b)) >= 5
       AND (norm_txt(a) LIKE '%' || norm_txt(b) || '%' OR norm_txt(b) LIKE '%' || norm_txt(a) || '%')
$$;

-- ─── BOE: guarda anuncios de Administración Local de Sevilla ───
-- Entrada: lista de anuncios del nodo "Leer BOE" (n8n/boe_leer.js).
-- Si una plaza ya la teníamos del BOP esperando al BOE → le pone el plazo (se abre hoy).
-- Si no la teníamos y es de oficio → crea la convocatoria (el BOP pudo salir hace meses).
CREATE OR REPLACE FUNCTION guardar_boe(datos JSONB) RETURNS JSONB LANGUAGE plpgsql AS $$
DECLARE
    a JSONB; p JSONB;
    v_conv INTEGER; v_c INTEGER; v_fecha DATE; v_inicio DATE; v_fin DATE;
    n_pub INTEGER := 0; n_creadas INTEGER := 0; n_abiertas INTEGER := 0;
BEGIN
    FOR a IN SELECT * FROM jsonb_array_elements(COALESCE(datos, '[]')) LOOP
        CONTINUE WHEN EXISTS (SELECT 1 FROM publicaciones WHERE id = a->>'id');
        v_conv := NULL;
        v_fecha := (a->>'fecha')::DATE;
        IF a->>'tipo' = 'convocatoria_boe' AND a->>'plazo_dias' IS NOT NULL THEN
            v_inicio := v_fecha + 1;
            v_fin := CASE WHEN a->>'tipo_dias' = 'naturales' THEN v_fecha + (a->>'plazo_dias')::INT
                          ELSE fin_plazo(v_fecha, (a->>'plazo_dias')::INT, a->>'municipio') END;
        ELSE
            v_inicio := NULL; v_fin := NULL;
        END IF;

        FOR p IN SELECT * FROM jsonb_array_elements(COALESCE(a->'plazas', '[]')) LOOP
            v_c := NULL;
            IF v_fin IS NOT NULL THEN
                SELECT c.id INTO v_c FROM convocatorias c
                WHERE c.municipio = a->>'municipio' AND c.plazo_desde = 'BOE' AND c.plazo_fin IS NULL
                  AND (
                       -- la conocemos por el BOP: tiene que ser el BOP que cita el BOE (mismo puesto en otra
                       -- fecha es OTRA convocatoria, p. ej. 5 plazas de abril ≠ 2 plazas de noviembre)
                       EXISTS (SELECT 1 FROM publicaciones pb WHERE pb.convocatoria_id = c.id
                                 AND pb.boletin = 'BOP' AND pb.fecha = (a->>'bop_fecha')::DATE)
                       -- la conocemos solo por el BOJA: basta con el puesto
                    OR (NOT EXISTS (SELECT 1 FROM publicaciones pb WHERE pb.convocatoria_id = c.id AND pb.boletin = 'BOP')
                        AND mismo_puesto(c.puesto, p->>'puesto')))
                ORDER BY mismo_puesto(c.puesto, p->>'puesto') DESC, c.id
                LIMIT 1;
            END IF;

            IF v_c IS NOT NULL THEN
                UPDATE convocatorias SET
                    plazo_dias = (a->>'plazo_dias')::INT, plazo_inicio = v_inicio, plazo_fin = v_fin,
                    sistema = COALESCE(sistema, p->>'sistema'),
                    num_plazas = COALESCE(num_plazas, (p->>'num')::INT),
                    estado = CASE WHEN estado <> 'esperando_boe' THEN estado
                                  WHEN v_fin < current_date THEN 'plazo_cerrado' ELSE 'nueva' END,
                    actualizada = now()
                WHERE id = v_c;
                n_abiertas := n_abiertas + 1;
                v_conv := COALESCE(v_conv, v_c);
            ELSIF (p->>'relevante')::BOOLEAN THEN
                INSERT INTO convocatorias (origen, organismo, municipio, puesto, oficio, vinculo, sistema, examen,
                                           num_plazas, plazo_dias, plazo_desde, plazo_inicio, plazo_fin, estado)
                VALUES (a->>'id' || '#' || (p->>'n'), a->>'organismo', a->>'municipio', p->>'puesto', p->>'oficio',
                        'plaza_fija', p->>'sistema',
                        CASE WHEN p->>'sistema' IN ('oposicion', 'concurso-oposicion') THEN TRUE
                             WHEN p->>'sistema' = 'concurso' THEN FALSE END,
                        (p->>'num')::INT, (a->>'plazo_dias')::INT, 'BOE', v_inicio, v_fin,
                        CASE WHEN v_fin < current_date THEN 'plazo_cerrado'
                             WHEN v_fin IS NULL THEN 'esperando_boe' ELSE 'nueva' END)
                ON CONFLICT (origen) DO NOTHING
                RETURNING id INTO v_c;
                IF v_c IS NOT NULL THEN
                    n_creadas := n_creadas + 1;
                    v_conv := COALESCE(v_conv, v_c);
                END IF;
            END IF;
        END LOOP;

        INSERT INTO publicaciones (id, boletin, fecha, titulo, organismo, municipio, seccion, tipo, url, texto,
                                   relevante, motivo_filtro, convocatoria_id)
        VALUES (a->>'id', 'BOE', v_fecha, a->>'titulo', a->>'organismo', a->>'municipio', '2B', a->>'tipo',
                a->>'url', a->>'texto', COALESCE((a->>'relevante')::BOOLEAN, FALSE), a->>'motivo_filtro', v_conv)
        ON CONFLICT (id) DO NOTHING;
        n_pub := n_pub + 1;
    END LOOP;
    RETURN jsonb_build_object('boe_nuevas', n_pub, 'boe_creadas', n_creadas, 'boe_plazos_abiertos', n_abiertas);
END $$;

-- ─── BOJA: guarda anuncios de ayuntamientos de Sevilla y convocatorias de la Junta ───
-- Entrada: lista del nodo "Leer BOJA" (n8n/boja_leer.js).
-- Si es relevante y ya tenemos esa convocatoria (mismo municipio y puesto) → se enlaza; si no → se crea.
CREATE OR REPLACE FUNCTION guardar_boja(datos JSONB) RETURNS JSONB LANGUAGE plpgsql AS $$
DECLARE
    a JSONB; v_c INTEGER;
    n_pub INTEGER := 0; n_creadas INTEGER := 0;
BEGIN
    FOR a IN SELECT * FROM jsonb_array_elements(COALESCE(datos, '[]')) LOOP
        CONTINUE WHEN EXISTS (SELECT 1 FROM publicaciones WHERE id = a->>'id');
        v_c := NULL;
        IF (a->>'relevante')::BOOLEAN THEN
            SELECT c.id INTO v_c FROM convocatorias c
            WHERE c.municipio IS NOT DISTINCT FROM a->>'municipio'
              AND c.estado NOT IN ('descartada', 'plazo_cerrado')
              AND mismo_puesto(c.puesto, a->>'puesto')
            ORDER BY c.id LIMIT 1;
            IF v_c IS NULL THEN
                INSERT INTO convocatorias (origen, organismo, municipio, puesto, oficio, vinculo, num_plazas,
                                           plazo_desde, estado)
                VALUES (a->>'id', a->>'organismo', a->>'municipio', a->>'puesto', a->>'oficio', a->>'vinculo',
                        (a->>'num_plazas')::INT,
                        CASE WHEN a->>'vinculo' = 'plaza_fija' THEN 'BOE' END,
                        CASE WHEN a->>'vinculo' = 'plaza_fija' THEN 'esperando_boe' ELSE 'nueva' END)
                ON CONFLICT (origen) DO NOTHING
                RETURNING id INTO v_c;
                IF v_c IS NOT NULL THEN n_creadas := n_creadas + 1; END IF;
            END IF;
        END IF;
        INSERT INTO publicaciones (id, boletin, fecha, titulo, organismo, municipio, seccion, tipo, url, url_pdf,
                                   relevante, motivo_filtro, convocatoria_id)
        VALUES (a->>'id', 'BOJA', (a->>'fecha')::DATE, a->>'titulo', a->>'organismo', a->>'municipio',
                a->>'seccion', a->>'tipo', a->>'url', a->>'url_pdf',
                COALESCE((a->>'relevante')::BOOLEAN, FALSE), a->>'motivo_filtro', v_c)
        ON CONFLICT (id) DO NOTHING;
        n_pub := n_pub + 1;
    END LOOP;
    RETURN jsonb_build_object('boja_nuevas', n_pub, 'boja_creadas', n_creadas);
END $$;

-- ─── Seguimiento: engancha listas, tribunales, resultados y correcciones a su convocatoria ───
-- Mismo municipio, el puesto aparece en el título y es posterior a la primera publicación.
-- Si encaja con más de una convocatoria, no se enlaza (queda en "Sin enlazar" para la interfaz).
CREATE OR REPLACE FUNCTION enlazar_seguimiento() RETURNS JSONB LANGUAGE sql AS $$
    WITH cand AS (
        SELECT p.id, c.id AS cid
        FROM publicaciones p
        JOIN convocatorias c ON c.municipio = p.municipio
        WHERE p.convocatoria_id IS NULL
          AND p.tipo IN ('lista_provisional', 'lista_definitiva', 'resultado', 'correccion', 'nuevo_plazo')
          AND length(norm_txt(c.puesto)) >= 5
          AND norm_txt(p.titulo) LIKE '%' || norm_txt(c.puesto) || '%'
          AND p.fecha >= (SELECT min(x.fecha) FROM publicaciones x WHERE x.convocatoria_id = c.id)
    ), unicos AS (
        SELECT id, min(cid) AS cid FROM cand GROUP BY id HAVING count(DISTINCT cid) = 1
    ), upd AS (
        UPDATE publicaciones p SET convocatoria_id = u.cid FROM unicos u WHERE p.id = u.id RETURNING p.id, u.cid
    ), cerradas AS (
        -- Si ya hay lista de admitidos y no te presentaste, el plazo de solicitudes terminó
        UPDATE convocatorias c SET estado = 'plazo_cerrado', actualizada = now()
        WHERE c.estado IN ('nueva', 'interesa', 'esperando_boe')
          AND (c.id IN (SELECT cid FROM upd u JOIN publicaciones p ON p.id = u.id
                        WHERE p.tipo IN ('lista_provisional', 'lista_definitiva', 'resultado'))
               OR EXISTS (SELECT 1 FROM publicaciones p WHERE p.convocatoria_id = c.id
                          AND p.tipo IN ('lista_provisional', 'lista_definitiva', 'resultado')))
        RETURNING c.id
    )
    SELECT jsonb_build_object('enlazadas', (SELECT count(*) FROM upd), 'cerradas_por_listas', (SELECT count(*) FROM cerradas))
$$;

-- ─── Configuración (editable desde la interfaz) ───
INSERT INTO config (clave, valor, descripcion) VALUES
  ('conv_palabras_oficio', '["peón","peon","limpieza","limpiador","limpiadora","operario","operaria","conserje","ordenanza","mantenimiento","jardinero","jardinería","auxiliar de servicios","servicios generales","ayuda a domicilio"]',
   'Convocatorias: palabras de oficio que hacen relevante un anuncio'),
  ('conv_palabras_excluir', '["beca","subvención","subvenciones","extracto núm","ordenanza fiscal","padrón","licitación","precio público"]',
   'Convocatorias: si el título contiene alguna, se ignora'),
  ('conv_km_max_temporal', '50',  'Convocatorias: km máximos desde Sevilla para bolsas y contratos temporales'),
  ('conv_km_max_fija',     '80',  'Convocatorias: km máximos desde Sevilla para plazas fijas'),
  ('conv_eur_km',          '0.12','Convocatorias: coste aproximado por km para calcular el trayecto diario'),
  ('conv_incluir_programa_social', 'false', 'Convocatorias: mostrar el Programa de Prevención de la Exclusión Social'),
  ('conv_oficios_sin_aviso', '["ayuda_domicilio"]', 'Convocatorias: oficios que se muestran pero no se avisan por Telegram'),
  ('conv_hora_resumen',    '"09:30"', 'Convocatorias: hora del resumen diario por Telegram (lunes a viernes)'),
  ('conv_dias_aviso_cierre', '3', 'Convocatorias: avisar cuando falten estos días hábiles o menos'),
  ('conv_telegram_chat_id', '""', 'Convocatorias: chat de Telegram al que se envía el resumen'),
  ('conv_dias_atras',      '5',  'Convocatorias: días laborables del BOP que se releen en cada ejecución (recupera días con el PC apagado)'),
  ('conv_ollama_url',      '"http://host.docker.internal:11434"', 'Convocatorias: dirección de Ollama vista desde n8n (Docker)'),
  ('conv_ollama_modelo',   '"qwen3.5:9b"', 'Convocatorias: modelo de Ollama que lee las bases (titulación, tasa, requisitos…)')
ON CONFLICT (clave) DO NOTHING;

-- ─── Festivos de Andalucía (nacionales + autonómicos) ───
-- 2026: Decreto 101/2025 (BOJA 93, 19-may-2025). 2027: Decreto 84/2026 (BOJA 84, 5-may-2026).
INSERT INTO festivos (fecha, ambito, descripcion) VALUES
  ('2026-01-01','andalucia','Año Nuevo'),
  ('2026-01-06','andalucia','Epifanía del Señor'),
  ('2026-02-28','andalucia','Día de Andalucía'),
  ('2026-04-02','andalucia','Jueves Santo'),
  ('2026-04-03','andalucia','Viernes Santo'),
  ('2026-05-01','andalucia','Fiesta del Trabajo'),
  ('2026-08-15','andalucia','Asunción de la Virgen'),
  ('2026-10-12','andalucia','Fiesta Nacional de España'),
  ('2026-11-02','andalucia','Todos los Santos (trasladado)'),
  ('2026-12-07','andalucia','Día de la Constitución (trasladado)'),
  ('2026-12-08','andalucia','Inmaculada Concepción'),
  ('2026-12-25','andalucia','Natividad del Señor'),
  ('2027-01-01','andalucia','Año Nuevo'),
  ('2027-01-06','andalucia','Epifanía del Señor'),
  ('2027-03-01','andalucia','Día de Andalucía (trasladado)'),
  ('2027-03-25','andalucia','Jueves Santo'),
  ('2027-03-26','andalucia','Viernes Santo'),
  ('2027-05-01','andalucia','Fiesta del Trabajo'),
  ('2027-08-16','andalucia','Asunción de la Virgen (trasladado)'),
  ('2027-10-12','andalucia','Fiesta Nacional de España'),
  ('2027-11-01','andalucia','Todos los Santos'),
  ('2027-12-06','andalucia','Día de la Constitución'),
  ('2027-12-08','andalucia','Inmaculada Concepción'),
  ('2027-12-25','andalucia','Natividad del Señor')
ON CONFLICT DO NOTHING;

-- Datos generados el 2026-12-03.
-- Municipios: Wikidata (código INE, coordenadas) + distancia y tiempo por carretera desde Sevilla capital (OSRM).
INSERT INTO municipios (nombre, nombre_norm, ine, km_sevilla, min_sevilla, lat, lon) VALUES
  ('Aguadulce', 'aguadulce', '41001', 102, 80, 37.25222, -4.99250),
  ('Alanís', 'alanis', '41002', 98, 111, 38.03750, -5.71528),
  ('Albaida del Aljarafe', 'albaida del aljarafe', '41003', 18, 29, 37.42550, -6.16506),
  ('Alcalá de Guadaíra', 'alcala de guadaira', '41004', 21, 27, 37.33333, -5.85000),
  ('Alcalá del Río', 'alcala del rio', '41005', 18, 23, 37.51833, -5.97833),
  ('Alcolea del Río', 'alcolea del rio', '41006', 54, 59, 37.61459, -5.66844),
  ('Algámitas', 'algamitas', '41008', 105, 101, 37.01653, -5.14886),
  ('Almadén de la Plata', 'almaden de la plata', '41009', 68, 64, 37.87364, -6.08050),
  ('Almensilla', 'almensilla', '41010', 20, 21, 37.31000, -6.11305),
  ('Arahal', 'arahal', '41011', 51, 46, 37.26250, -5.54528),
  ('Aznalcázar', 'aznalcazar', '41012', 29, 28, 37.30397, -6.25089),
  ('Aznalcóllar', 'aznalcollar', '41013', 39, 39, 37.51958, -6.27164),
  ('Badolatosa', 'badolatosa', '41014', 136, 111, 37.30861, -4.67278),
  ('Benacazón', 'benacazon', '41015', 20, 20, 37.35260, -6.19669),
  ('Bollullos de la Mitación', 'bollullos de la mitacion', '41016', 18, 19, 37.33990, -6.13768),
  ('Bormujos', 'bormujos', '41017', 9, 13, 37.37083, -6.07083),
  ('Brenes', 'brenes', '41018', 24, 29, 37.55056, -5.87306),
  ('Burguillos', 'burguillos', '41019', 32, 33, 37.58581, -5.96725),
  ('Camas', 'camas', '41021', 5, 10, 37.40201, -6.03316),
  ('Cantillana', 'cantillana', '41023', 34, 43, 37.60888, -5.82444),
  ('Carmona', 'carmona', '41024', 37, 33, 37.47111, -5.64222),
  ('Carrión de los Céspedes', 'carrion de los cespedes', '41025', 33, 28, 37.36813, -6.32942),
  ('Casariche', 'casariche', '41026', 128, 100, 37.29389, -4.75944),
  ('Castilblanco de los Arroyos', 'castilblanco de los arroyos', '41027', 44, 51, 37.67173, -5.98849),
  ('Castilleja de Guzmán', 'castilleja de guzman', '41028', 7, 14, 37.40889, -6.05750),
  ('Castilleja de la Cuesta', 'castilleja de la cuesta', '41029', 6, 11, 37.38639, -6.05167),
  ('Castilleja del Campo', 'castilleja del campo', '41030', 36, 31, 37.38618, -6.33463),
  ('Cazalla de la Sierra', 'cazalla de la sierra', '41032', 82, 94, 37.93202, -5.75963),
  ('Cañada Rosal', 'canada rosal', '41901', 85, 71, 37.59722, -5.20972),
  ('Constantina', 'constantina', '41033', 90, 92, 37.87757, -5.62185),
  ('Coria del Río', 'coria del rio', '41034', 16, 23, 37.28500, -6.05167),
  ('Coripe', 'coripe', '41035', 81, 85, 36.97028, -5.44139),
  ('Dos Hermanas', 'dos hermanas', '41038', 16, 25, 37.28361, -5.92222),
  ('El Castillo de las Guardas', 'el castillo de las guardas', '41031', 55, 46, 37.69362, -6.31391),
  ('El Coronil', 'el coronil', '41036', 53, 49, 37.08229, -5.63338),
  ('El Cuervo de Sevilla', 'el cuervo de sevilla', '41903', 71, 56, 36.85111, -6.04167),
  ('El Garrobo', 'el garrobo', '41043', 39, 33, 37.62447, -6.17113),
  ('El Madroño', 'el madrono', '41057', 76, 74, 37.64528, -6.51028),
  ('El Palmar de Troya', 'el palmar de troya', '41904', 47, 45, 37.06328, -5.80632),
  ('El Pedroso', 'el pedroso', '41073', 67, 77, 37.84222, -5.76361),
  ('El Real de la Jara', 'el real de la jara', '41080', 76, 60, 37.95028, -6.15528),
  ('El Ronquillo', 'el ronquillo', '41083', 46, 36, 37.72556, -6.17694),
  ('El Rubio', 'el rubio', '41084', 109, 90, 37.35556, -4.98889),
  ('El Saucejo', 'el saucejo', '41090', 111, 93, 37.07000, -5.09667),
  ('El Viso del Alcor', 'el viso del alcor', '41102', 34, 38, 37.38861, -5.71889),
  ('Espartinas', 'espartinas', '41040', 15, 18, 37.38150, -6.12592),
  ('Estepa', 'estepa', '41041', 114, 89, 37.29167, -4.87917),
  ('Fuentes de Andalucía', 'fuentes de andalucia', '41042', 67, 54, 37.46333, -5.34444),
  ('Gelves', 'gelves', '41044', 9, 14, 37.33958, -6.02601),
  ('Gerena', 'gerena', '41045', 27, 26, 37.52911, -6.15388),
  ('Gilena', 'gilena', '41046', 111, 89, 37.25139, -4.91361),
  ('Gines', 'gines', '41047', 11, 14, 37.38749, -6.07799),
  ('Guadalcanal', 'guadalcanal', '41048', 148, 122, 38.09194, -5.82111),
  ('Guillena', 'guillena', '41049', 22, 22, 37.54647, -6.05705),
  ('Herrera', 'herrera', '41050', 122, 94, 37.36167, -4.85000),
  ('Huévar del Aljarafe', 'huevar del aljarafe', '41051', 28, 23, 37.35611, -6.27667),
  ('Isla Mayor', 'isla mayor', '41902', 41, 49, 37.13247, -6.16481),
  ('La Algaba', 'la algaba', '41007', 14, 16, 37.46167, -6.01361),
  ('La Campana', 'la campana', '41022', 71, 57, 37.56712, -5.42745),
  ('La Luisiana', 'la luisiana', '41056', 73, 56, 37.52611, -5.24917),
  ('La Puebla de Cazalla', 'la puebla de cazalla', '41077', 73, 60, 37.22306, -5.31056),
  ('La Puebla de los Infantes', 'la puebla de los infantes', '41078', 85, 91, 37.77861, -5.38917),
  ('La Puebla del Río', 'la puebla del rio', '41079', 19, 24, 37.26722, -6.06250),
  ('La Rinconada', 'la rinconada', '41081', 14, 19, 37.48778, -5.97889),
  ('La Roda de Andalucía', 'la roda de andalucia', '41082', 134, 100, 37.20083, -4.77917),
  ('Lantejuela', 'lantejuela', '41052', 85, 69, 37.35361, -5.22278),
  ('Las Cabezas de San Juan', 'las cabezas de san juan', '41020', 56, 47, 36.98002, -5.93671),
  ('Las Navas de la Concepción', 'las navas de la concepcion', '41066', 112, 124, 37.93306, -5.46583),
  ('Lebrija', 'lebrija', '41053', 68, 61, 36.91944, -6.07806),
  ('Lora de Estepa', 'lora de estepa', '41054', 121, 92, 37.26861, -4.82778),
  ('Lora del Río', 'lora del rio', '41055', 61, 59, 37.65722, -5.52667),
  ('Los Corrales', 'los corrales', '41037', 113, 91, 37.09921, -4.98307),
  ('Los Molares', 'los molares', '41063', 42, 40, 37.15528, -5.71944),
  ('Los Palacios y Villafranca', 'los palacios y villafranca', '41069', 33, 31, 37.16000, -5.92361),
  ('Mairena del Alcor', 'mairena del alcor', '41058', 28, 34, 37.37306, -5.74750),
  ('Mairena del Aljarafe', 'mairena del aljarafe', '41059', 10, 14, 37.34444, -6.06528),
  ('Marchena', 'marchena', '41060', 66, 59, 37.32972, -5.41639),
  ('Marinaleda', 'marinaleda', '41061', 113, 92, 37.37111, -4.95806),
  ('Martín de la Jara', 'martin de la jara', '41062', 113, 90, 37.10667, -4.96222),
  ('Montellano', 'montellano', '41064', 65, 61, 36.99556, -5.57222),
  ('Morón de la Frontera', 'moron de la frontera', '41065', 68, 60, 37.12222, -5.45167),
  ('Olivares', 'olivares', '41067', 17, 27, 37.41861, -6.15583),
  ('Osuna', 'osuna', '41068', 92, 73, 37.23722, -5.10306),
  ('Palomares del Río', 'palomares del rio', '41070', 13, 19, 37.32222, -6.05778),
  ('Paradas', 'paradas', '41071', 57, 51, 37.29028, -5.49667),
  ('Pedrera', 'pedrera', '41072', 114, 92, 37.22306, -4.89667),
  ('Peñaflor', 'penaflor', '41074', 78, 77, 37.70722, -5.34694),
  ('Pilas', 'pilas', '41075', 39, 34, 37.30167, -6.30250),
  ('Pruna', 'pruna', '41076', 98, 92, 36.97361, -5.22306),
  ('Salteras', 'salteras', '41085', 12, 21, 37.41833, -6.11139),
  ('San Juan de Aznalfarache', 'san juan de aznalfarache', '41086', 7, 10, 37.35972, -6.02778),
  ('San Nicolás del Puerto', 'san nicolas del puerto', '41088', 106, 109, 37.99361, -5.65306),
  ('Sanlúcar la Mayor', 'sanlucar la mayor', '41087', 23, 22, 37.38583, -6.20167),
  ('Santiponce', 'santiponce', '41089', 9, 12, 37.43861, -6.03833),
  ('Sevilla', 'sevilla', '41091', 0, 0, 37.38861, -5.99500),
  ('Tocina', 'tocina', '41092', 39, 47, 37.60972, -5.73333),
  ('Tomares', 'tomares', '41093', 6, 11, 37.37389, -6.04500),
  ('Umbrete', 'umbrete', '41094', 16, 18, 37.37000, -6.15778),
  ('Utrera', 'utrera', '41095', 33, 34, 37.18246, -5.78175),
  ('Valencina de la Concepción', 'valencina de la concepcion', '41096', 9, 16, 37.41611, -6.07667),
  ('Villamanrique de la Condesa', 'villamanrique de la condesa', '41097', 40, 41, 37.24639, -6.30639),
  ('Villanueva de San Juan', 'villanueva de san juan', '41100', 98, 93, 37.05028, -5.17556),
  ('Villanueva del Ariscal', 'villanueva del ariscal', '41098', 18, 23, 37.39583, -6.14139),
  ('Villanueva del Río y Minas', 'villanueva del rio y minas', '41099', 48, 58, 37.66000, -5.71389),
  ('Villaverde del Río', 'villaverde del rio', '41101', 29, 34, 37.58806, -5.87333),
  ('Écija', 'ecija', '41039', 90, 67, 37.54111, -5.07944)
ON CONFLICT (nombre) DO NOTHING;

-- Festivos locales 2027, provincia de Sevilla: Resolución de 23-oct-2026 (BOJA 210, 29-oct-2026).
-- Sin comunicar en esa resolución: Aguadulce, Algámitas, Aznalcóllar, Constantina, Marinaleda, San Nicolás del Puerto.
INSERT INTO festivos (fecha, ambito, municipio, descripcion) VALUES
  ('2027-05-31', 'local', 'Alanís', 'Fiesta local'),
  ('2027-09-08', 'local', 'Alanís', 'Fiesta local'),
  ('2027-01-20', 'local', 'Albaida del Aljarafe', 'Fiesta local'),
  ('2027-05-27', 'local', 'Albaida del Aljarafe', 'Fiesta local'),
  ('2027-06-04', 'local', 'Alcalá de Guadaíra', 'Fiesta local'),
  ('2027-09-21', 'local', 'Alcalá de Guadaíra', 'Fiesta local'),
  ('2027-09-09', 'local', 'Alcalá del Río', 'Fiesta local'),
  ('2027-09-10', 'local', 'Alcalá del Río', 'Fiesta local'),
  ('2027-05-10', 'local', 'Alcolea del Río', 'Fiesta local'),
  ('2027-09-08', 'local', 'Alcolea del Río', 'Fiesta local'),
  ('2027-05-17', 'local', 'Almadén de la Plata', 'Fiesta local'),
  ('2027-08-13', 'local', 'Almadén de la Plata', 'Fiesta local'),
  ('2027-06-28', 'local', 'Almensilla', 'Fiesta local'),
  ('2027-10-04', 'local', 'Almensilla', 'Fiesta local'),
  ('2027-07-22', 'local', 'Arahal', 'Fiesta local'),
  ('2027-09-06', 'local', 'Arahal', 'Fiesta local'),
  ('2027-05-17', 'local', 'Aznalcázar', 'Fiesta local'),
  ('2027-05-27', 'local', 'Aznalcázar', 'Fiesta local'),
  ('2027-08-06', 'local', 'Badolatosa', 'Fiesta local'),
  ('2027-09-08', 'local', 'Badolatosa', 'Fiesta local'),
  ('2027-08-05', 'local', 'Benacazón', 'Fiesta local'),
  ('2027-08-06', 'local', 'Benacazón', 'Fiesta local'),
  ('2027-09-17', 'local', 'Bollullos de la Mitación', 'Fiesta local'),
  ('2027-10-25', 'local', 'Bollullos de la Mitación', 'Fiesta local'),
  ('2027-05-12', 'local', 'Bormujos', 'Fiesta local'),
  ('2027-08-27', 'local', 'Bormujos', 'Fiesta local'),
  ('2027-05-27', 'local', 'Brenes', 'Fiesta local'),
  ('2027-10-08', 'local', 'Brenes', 'Fiesta local'),
  ('2027-06-11', 'local', 'Burguillos', 'Fiesta local'),
  ('2027-10-01', 'local', 'Burguillos', 'Fiesta local'),
  ('2027-03-19', 'local', 'Camas', 'Fiesta local'),
  ('2027-09-10', 'local', 'Camas', 'Fiesta local'),
  ('2027-03-19', 'local', 'Cantillana', 'Fiesta local'),
  ('2027-09-08', 'local', 'Cantillana', 'Fiesta local'),
  ('2027-05-14', 'local', 'Carmona', 'Fiesta local'),
  ('2027-09-08', 'local', 'Carmona', 'Fiesta local'),
  ('2027-05-27', 'local', 'Carrión de los Céspedes', 'Fiesta local'),
  ('2027-10-04', 'local', 'Carrión de los Céspedes', 'Fiesta local'),
  ('2027-03-29', 'local', 'Casariche', 'Fiesta local'),
  ('2027-07-26', 'local', 'Casariche', 'Fiesta local'),
  ('2027-08-30', 'local', 'Castilblanco de los Arroyos', 'Fiesta local'),
  ('2027-09-13', 'local', 'Castilblanco de los Arroyos', 'Fiesta local'),
  ('2027-06-28', 'local', 'Castilleja de Guzmán', 'Fiesta local'),
  ('2027-10-07', 'local', 'Castilleja de Guzmán', 'Fiesta local'),
  ('2027-03-29', 'local', 'Castilleja de la Cuesta', 'Fiesta local'),
  ('2027-09-17', 'local', 'Castilleja de la Cuesta', 'Fiesta local'),
  ('2027-05-27', 'local', 'Castilleja del Campo', 'Fiesta local'),
  ('2027-08-09', 'local', 'Castilleja del Campo', 'Fiesta local'),
  ('2027-02-05', 'local', 'Cazalla de la Sierra', 'Fiesta local'),
  ('2027-08-09', 'local', 'Cazalla de la Sierra', 'Fiesta local'),
  ('2027-07-26', 'local', 'Cañada Rosal', 'Fiesta local'),
  ('2027-08-27', 'local', 'Cañada Rosal', 'Fiesta local'),
  ('2027-09-08', 'local', 'Coria del Río', 'Fiesta local'),
  ('2027-09-20', 'local', 'Coria del Río', 'Fiesta local'),
  ('2027-05-10', 'local', 'Coripe', 'Fiesta local'),
  ('2027-06-29', 'local', 'Coripe', 'Fiesta local'),
  ('2027-04-29', 'local', 'Dos Hermanas', 'Fiesta local'),
  ('2027-07-26', 'local', 'Dos Hermanas', 'Fiesta local'),
  ('2027-06-24', 'local', 'El Castillo de las Guardas', 'Fiesta local'),
  ('2027-08-09', 'local', 'El Castillo de las Guardas', 'Fiesta local'),
  ('2027-08-12', 'local', 'El Coronil', 'Fiesta local'),
  ('2027-08-13', 'local', 'El Coronil', 'Fiesta local'),
  ('2027-05-31', 'local', 'El Cuervo de Sevilla', 'Fiesta local'),
  ('2027-10-07', 'local', 'El Cuervo de Sevilla', 'Fiesta local'),
  ('2027-08-23', 'local', 'El Garrobo', 'Fiesta local'),
  ('2027-10-11', 'local', 'El Garrobo', 'Fiesta local'),
  ('2027-02-08', 'local', 'El Madroño', 'Fiesta local'),
  ('2027-05-28', 'local', 'El Madroño', 'Fiesta local'),
  ('2027-07-16', 'local', 'El Palmar de Troya', 'Fiesta local'),
  ('2027-10-02', 'local', 'El Palmar de Troya', 'Fiesta local'),
  ('2027-08-02', 'local', 'El Pedroso', 'Fiesta local'),
  ('2027-09-08', 'local', 'El Pedroso', 'Fiesta local'),
  ('2027-08-23', 'local', 'El Real de la Jara', 'Fiesta local'),
  ('2027-08-24', 'local', 'El Real de la Jara', 'Fiesta local'),
  ('2027-08-06', 'local', 'El Ronquillo', 'Fiesta local'),
  ('2027-09-08', 'local', 'El Ronquillo', 'Fiesta local'),
  ('2027-05-03', 'local', 'El Rubio', 'Fiesta local'),
  ('2027-08-02', 'local', 'El Rubio', 'Fiesta local'),
  ('2027-04-26', 'local', 'El Saucejo', 'Fiesta local'),
  ('2027-10-07', 'local', 'El Saucejo', 'Fiesta local'),
  ('2027-05-03', 'local', 'El Viso del Alcor', 'Fiesta local'),
  ('2027-09-13', 'local', 'El Viso del Alcor', 'Fiesta local'),
  ('2027-05-12', 'local', 'Espartinas', 'Fiesta local'),
  ('2027-09-03', 'local', 'Espartinas', 'Fiesta local'),
  ('2027-05-17', 'local', 'Estepa', 'Fiesta local'),
  ('2027-09-03', 'local', 'Estepa', 'Fiesta local'),
  ('2027-02-08', 'local', 'Fuentes de Andalucía', 'Fiesta local'),
  ('2027-08-23', 'local', 'Fuentes de Andalucía', 'Fiesta local'),
  ('2027-04-16', 'local', 'Gelves', 'Fiesta local'),
  ('2027-08-30', 'local', 'Gelves', 'Fiesta local'),
  ('2027-05-28', 'local', 'Gerena', 'Fiesta local'),
  ('2027-05-31', 'local', 'Gerena', 'Fiesta local'),
  ('2027-10-07', 'local', 'Gilena', 'Fiesta local'),
  ('2027-12-29', 'local', 'Gilena', 'Fiesta local'),
  ('2027-05-12', 'local', 'Gines', 'Fiesta local'),
  ('2027-05-27', 'local', 'Gines', 'Fiesta local'),
  ('2027-03-29', 'local', 'Guadalcanal', 'Fiesta local'),
  ('2027-08-30', 'local', 'Guadalcanal', 'Fiesta local'),
  ('2027-03-29', 'local', 'Guillena', 'Fiesta local'),
  ('2027-09-08', 'local', 'Guillena', 'Fiesta local'),
  ('2027-06-25', 'local', 'Herrera', 'Fiesta local'),
  ('2027-08-06', 'local', 'Herrera', 'Fiesta local'),
  ('2027-01-20', 'local', 'Huévar del Aljarafe', 'Fiesta local'),
  ('2027-05-17', 'local', 'Huévar del Aljarafe', 'Fiesta local'),
  ('2027-07-16', 'local', 'Isla Mayor', 'Fiesta local'),
  ('2027-09-29', 'local', 'Isla Mayor', 'Fiesta local'),
  ('2027-06-07', 'local', 'La Algaba', 'Fiesta local'),
  ('2027-09-17', 'local', 'La Algaba', 'Fiesta local'),
  ('2027-05-10', 'local', 'La Campana', 'Fiesta local'),
  ('2027-09-10', 'local', 'La Campana', 'Fiesta local'),
  ('2027-05-03', 'local', 'La Luisiana', 'Fiesta local'),
  ('2027-08-13', 'local', 'La Luisiana', 'Fiesta local'),
  ('2027-01-05', 'local', 'La Puebla de Cazalla', 'Fiesta local'),
  ('2027-09-13', 'local', 'La Puebla de Cazalla', 'Fiesta local'),
  ('2027-06-07', 'local', 'La Puebla de los Infantes', 'Fiesta local'),
  ('2027-08-19', 'local', 'La Puebla de los Infantes', 'Fiesta local'),
  ('2027-01-20', 'local', 'La Puebla del Río', 'Fiesta local'),
  ('2027-05-27', 'local', 'La Puebla del Río', 'Fiesta local'),
  ('2027-03-19', 'local', 'La Rinconada', 'Fiesta local'),
  ('2027-09-15', 'local', 'La Rinconada', 'Fiesta local'),
  ('2027-07-02', 'local', 'La Roda de Andalucía', 'Fiesta local'),
  ('2027-09-08', 'local', 'La Roda de Andalucía', 'Fiesta local'),
  ('2027-05-31', 'local', 'Lantejuela', 'Fiesta local'),
  ('2027-10-07', 'local', 'Lantejuela', 'Fiesta local'),
  ('2027-06-24', 'local', 'Las Cabezas de San Juan', 'Fiesta local'),
  ('2027-09-13', 'local', 'Las Cabezas de San Juan', 'Fiesta local'),
  ('2027-06-29', 'local', 'Las Navas de la Concepción', 'Fiesta local'),
  ('2027-09-08', 'local', 'Las Navas de la Concepción', 'Fiesta local'),
  ('2027-09-09', 'local', 'Lebrija', 'Fiesta local'),
  ('2027-09-10', 'local', 'Lebrija', 'Fiesta local'),
  ('2027-09-29', 'local', 'Lora de Estepa', 'Fiesta local'),
  ('2027-10-01', 'local', 'Lora de Estepa', 'Fiesta local'),
  ('2027-05-27', 'local', 'Lora del Río', 'Fiesta local'),
  ('2027-09-08', 'local', 'Lora del Río', 'Fiesta local'),
  ('2027-05-03', 'local', 'Los Corrales', 'Fiesta local'),
  ('2027-08-02', 'local', 'Los Corrales', 'Fiesta local'),
  ('2027-05-10', 'local', 'Los Molares', 'Fiesta local'),
  ('2027-07-29', 'local', 'Los Molares', 'Fiesta local'),
  ('2027-08-05', 'local', 'Los Palacios y Villafranca', 'Fiesta local'),
  ('2027-09-23', 'local', 'Los Palacios y Villafranca', 'Fiesta local'),
  ('2027-04-12', 'local', 'Mairena del Alcor', 'Fiesta local'),
  ('2027-09-08', 'local', 'Mairena del Alcor', 'Fiesta local'),
  ('2027-01-23', 'local', 'Mairena del Aljarafe', 'Fiesta local'),
  ('2027-06-25', 'local', 'Mairena del Aljarafe', 'Fiesta local'),
  ('2027-01-20', 'local', 'Marchena', 'Fiesta local'),
  ('2027-05-27', 'local', 'Marchena', 'Fiesta local'),
  ('2027-07-26', 'local', 'Martín de la Jara', 'Fiesta local'),
  ('2027-10-07', 'local', 'Martín de la Jara', 'Fiesta local'),
  ('2027-05-17', 'local', 'Montellano', 'Fiesta local'),
  ('2027-08-09', 'local', 'Montellano', 'Fiesta local'),
  ('2027-09-17', 'local', 'Morón de la Frontera', 'Fiesta local'),
  ('2027-09-20', 'local', 'Morón de la Frontera', 'Fiesta local'),
  ('2027-05-27', 'local', 'Olivares', 'Fiesta local'),
  ('2027-08-05', 'local', 'Olivares', 'Fiesta local'),
  ('2027-05-17', 'local', 'Osuna', 'Fiesta local'),
  ('2027-09-08', 'local', 'Osuna', 'Fiesta local'),
  ('2027-05-17', 'local', 'Palomares del Río', 'Fiesta local'),
  ('2027-09-06', 'local', 'Palomares del Río', 'Fiesta local'),
  ('2027-05-10', 'local', 'Paradas', 'Fiesta local'),
  ('2027-07-15', 'local', 'Paradas', 'Fiesta local'),
  ('2027-02-11', 'local', 'Pedrera', 'Fiesta local'),
  ('2027-06-14', 'local', 'Pedrera', 'Fiesta local'),
  ('2027-09-08', 'local', 'Peñaflor', 'Fiesta local'),
  ('2027-11-02', 'local', 'Peñaflor', 'Fiesta local'),
  ('2027-03-29', 'local', 'Pilas', 'Fiesta local'),
  ('2027-06-28', 'local', 'Pilas', 'Fiesta local'),
  ('2027-05-03', 'local', 'Pruna', 'Fiesta local'),
  ('2027-08-23', 'local', 'Pruna', 'Fiesta local'),
  ('2027-02-02', 'local', 'Salteras', 'Fiesta local'),
  ('2027-02-08', 'local', 'Salteras', 'Fiesta local'),
  ('2027-05-27', 'local', 'San Juan de Aznalfarache', 'Fiesta local'),
  ('2027-06-24', 'local', 'San Juan de Aznalfarache', 'Fiesta local'),
  ('2027-04-30', 'local', 'Sanlúcar la Mayor', 'Fiesta local'),
  ('2027-05-27', 'local', 'Sanlúcar la Mayor', 'Fiesta local'),
  ('2027-10-01', 'local', 'Santiponce', 'Fiesta local'),
  ('2027-10-04', 'local', 'Santiponce', 'Fiesta local'),
  ('2027-04-14', 'local', 'Sevilla', 'Fiesta local'),
  ('2027-05-27', 'local', 'Sevilla', 'Fiesta local'),
  ('2027-05-13', 'local', 'Tocina', 'Fiesta local'),
  ('2027-09-14', 'local', 'Tocina', 'Fiesta local'),
  ('2027-05-27', 'local', 'Tomares', 'Fiesta local'),
  ('2027-09-03', 'local', 'Tomares', 'Fiesta local'),
  ('2027-05-17', 'local', 'Umbrete', 'Fiesta local'),
  ('2027-08-24', 'local', 'Umbrete', 'Fiesta local'),
  ('2027-06-24', 'local', 'Utrera', 'Fiesta local'),
  ('2027-09-08', 'local', 'Utrera', 'Fiesta local'),
  ('2027-05-27', 'local', 'Valencina de la Concepción', 'Fiesta local'),
  ('2027-10-11', 'local', 'Valencina de la Concepción', 'Fiesta local'),
  ('2027-05-17', 'local', 'Villamanrique de la Condesa', 'Fiesta local'),
  ('2027-09-13', 'local', 'Villamanrique de la Condesa', 'Fiesta local'),
  ('2027-03-29', 'local', 'Villanueva de San Juan', 'Fiesta local'),
  ('2027-06-24', 'local', 'Villanueva de San Juan', 'Fiesta local'),
  ('2027-03-19', 'local', 'Villanueva del Ariscal', 'Fiesta local'),
  ('2027-07-26', 'local', 'Villanueva del Ariscal', 'Fiesta local'),
  ('2027-05-31', 'local', 'Villanueva del Río y Minas', 'Fiesta local'),
  ('2027-12-04', 'local', 'Villanueva del Río y Minas', 'Fiesta local'),
  ('2027-05-03', 'local', 'Villaverde del Río', 'Fiesta local'),
  ('2027-09-08', 'local', 'Villaverde del Río', 'Fiesta local'),
  ('2027-09-08', 'local', 'Écija', 'Fiesta local'),
  ('2027-09-17', 'local', 'Écija', 'Fiesta local')
ON CONFLICT DO NOTHING;
