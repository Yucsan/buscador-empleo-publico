-- Esquema del buscador de trabajo.
-- Se ejecuta solo la primera vez que se crea la base de datos.

-- Ofertas encontradas (LinkedIn, InfoJobs...)
CREATE TABLE IF NOT EXISTS ofertas (
    id            TEXT PRIMARY KEY,               -- p. ej. linkedin-1234567890
    titulo        TEXT NOT NULL,
    empresa       TEXT,
    ubicacion     TEXT,
    modalidad     TEXT,                           -- Remoto / Híbrido / Presencial
    url           TEXT NOT NULL,
    fuente        TEXT NOT NULL,                  -- LinkedIn / InfoJobs
    alerta        TEXT,                           -- búsqueda que la encontró
    descripcion   TEXT,                           -- texto completo (más adelante)
    fecha_email   TIMESTAMPTZ,
    encontrada    TIMESTAMPTZ NOT NULL DEFAULT now(),
    estado        TEXT NOT NULL DEFAULT 'nueva'
                  CHECK (estado IN ('nueva','avisada','aprobada','postulada','descartada','entrevista','rechazada')),
    puntuacion    INTEGER CHECK (puntuacion BETWEEN 0 AND 100),
    motivo        TEXT,                           -- explicación de la IA
    notas         TEXT,                           -- tus notas
    actualizada   TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ofertas_estado_idx ON ofertas (estado);
CREATE INDEX IF NOT EXISTS ofertas_encontrada_idx ON ofertas (encontrada DESC);

-- Tu CV (se guarda cada versión; la activa es la más reciente)
CREATE TABLE IF NOT EXISTS cv (
    id          SERIAL PRIMARY KEY,
    contenido   TEXT NOT NULL,
    creado      TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Configuración editable desde la interfaz
CREATE TABLE IF NOT EXISTS config (
    clave        TEXT PRIMARY KEY,
    valor        JSONB NOT NULL,
    descripcion  TEXT
);

INSERT INTO config (clave, valor, descripcion) VALUES
  ('horas_aviso',        '[9, 18]',                                        'Horas a las que te llega el resumen de ofertas'),
  ('puntuacion_minima',  '60',                                             'Solo te avisa de ofertas con esta puntuación o más'),
  ('max_anios_exp',      '2',                                              'Descarta ofertas que piden más años de experiencia'),
  ('palabras_excluidas', '["Senior","Sr.","Lead","Principal","Staff","Head","Architect"]', 'Si el título contiene alguna, se descarta'),
  ('solo_ingles_extranjero', 'true',                                       'Fuera de España, descartar ofertas que exigen idioma local'),
  ('portales_activos',   '["LinkedIn"]',                                   'Portales de los que se recogen ofertas')
ON CONFLICT (clave) DO NOTHING;
