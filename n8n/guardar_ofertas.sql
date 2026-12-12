-- n8n · Nodo Postgres · Operation: Execute Query
-- Guarda cada oferta; si ya existía (mismo id) no hace nada.
-- RETURNING devuelve solo las ofertas NUEVAS → el siguiente nodo solo recibe esas.
--
-- Query Parameters (Options → Query Parameters), pegar como expresión:
-- {{ [ $json.id, $json.titulo, $json.empresa, $json.ubicacion, $json.modalidad, $json.url, $json.fuente, $json.alerta, $json.fecha_email ] }}

INSERT INTO ofertas (id, titulo, empresa, ubicacion, modalidad, url, fuente, alerta, fecha_email)
VALUES ($1, $2, NULLIF($3, ''), NULLIF($4, ''), NULLIF($5, ''), $6, $7, NULLIF($8, ''), NULLIF($9, '')::timestamptz)
ON CONFLICT (id) DO NOTHING
RETURNING id, titulo, empresa, ubicacion, url, alerta;
