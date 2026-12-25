-- Pestaña LinkedIn de la interfaz. Se aplica sola al crear la base de datos; en una ya creada, a mano:
--   docker compose exec -T postgres sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < db/linkedin.sql

ALTER TABLE ofertas ADD COLUMN IF NOT EXISTS eval_fecha TIMESTAMPTZ;   -- enviada al evaluador (opcional)

INSERT INTO config (clave, valor, descripcion) VALUES
  ('li_dias',     '7',  '"Buscar ahora": además de los correos sin leer, revisa los de estos últimos días'),
  ('li_eval_max', '20', 'Máximo de ofertas que envía cada pulsación de "Evaluar" (si hay evaluador)')
ON CONFLICT (clave) DO NOTHING;
