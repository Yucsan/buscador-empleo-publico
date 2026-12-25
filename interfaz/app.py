"""Interfaz local del buscador de trabajo: http://localhost:8080

API pequeña sobre la base de datos `buscador` (la misma que llena n8n) + una página estática.
Solo escucha en este PC (docker-compose publica 127.0.0.1:8080).
"""
import json
import os
from contextlib import contextmanager
from pathlib import Path

import psycopg
from fastapi import FastAPI, HTTPException
from fastapi.responses import FileResponse
from fastapi.staticfiles import StaticFiles
from psycopg.rows import dict_row
from psycopg.types.json import Jsonb
from pydantic import BaseModel

from linkedin import crear_rutas

DSN = (f"host={os.getenv('DB_HOST', 'postgres')} port={os.getenv('DB_PORT', '5432')} "
       f"dbname={os.getenv('POSTGRES_DB')} user={os.getenv('POSTGRES_USER')} password={os.getenv('POSTGRES_PASSWORD')}")
ESTATICOS = Path(__file__).parent / 'static'

ESTADOS = ['nueva', 'interesa', 'esperando_boe', 'presentada', 'admitida', 'excluida', 'examen', 'en_bolsa',
           'aprobada', 'contratada', 'no_superada', 'descartada', 'plazo_cerrado']

app = FastAPI(title='Buscador de trabajo')


@app.middleware('http')
async def sin_cache(request, call_next):
    """Que el navegador pida siempre la última versión de la página (si no cambió, responde 304 y no se descarga)."""
    resp = await call_next(request)
    resp.headers['Cache-Control'] = 'no-cache'
    return resp


@contextmanager
def bd():
    with psycopg.connect(DSN, row_factory=dict_row) as con:
        yield con


# ─── Convocatorias ───────────────────────────────────────────────

SQL_CONVOCATORIAS = """
SELECT c.*, m.km_sevilla AS km, m.min_sevilla AS minutos,
       CASE WHEN c.plazo_fin IS NULL OR c.plazo_fin < current_date THEN NULL
            ELSE (SELECT count(*) FROM generate_series(current_date, c.plazo_fin, '1 day') g(d)
                  WHERE EXTRACT(ISODOW FROM g.d) < 6
                    AND NOT EXISTS (SELECT 1 FROM festivos f WHERE f.fecha = g.d::DATE
                                      AND (f.ambito = 'andalucia' OR f.municipio = c.municipio))) END AS habiles_restantes,
       COALESCE((SELECT json_agg(json_build_object('id', p.id, 'boletin', p.boletin, 'fecha', p.fecha,
                                                   'titulo', p.titulo, 'tipo', p.tipo, 'url', p.url,
                                                   'url_pdf', p.url_pdf) ORDER BY p.fecha, p.id)
                 FROM publicaciones p WHERE p.convocatoria_id = c.id), '[]') AS publicaciones
FROM convocatorias c
LEFT JOIN municipios m ON m.nombre = c.municipio
ORDER BY c.plazo_fin NULLS LAST, c.id
"""


@app.get('/api/convocatorias')
def convocatorias():
    with bd() as con:
        filas = con.execute(SQL_CONVOCATORIAS).fetchall()
        oep = con.execute("""SELECT id, fecha, titulo, organismo, municipio, url, url_pdf FROM publicaciones
                             WHERE tipo = 'oep' ORDER BY fecha DESC LIMIT 30""").fetchall()
        lectura = con.execute("""SELECT boletin, max(fecha) AS ultima, max(encontrada) AS leido FROM publicaciones
                                 GROUP BY boletin ORDER BY boletin""").fetchall()
    return {'convocatorias': filas, 'oep': oep, 'lectura': lectura, 'estados': ESTADOS}


class CambioConvocatoria(BaseModel):
    estado: str | None = None
    notas: str | None = None


@app.patch('/api/convocatorias/{cid}')
def cambiar_convocatoria(cid: int, cambio: CambioConvocatoria):
    campos = cambio.model_dump(exclude_unset=True)
    if not campos:
        raise HTTPException(400, 'Nada que cambiar')
    if 'estado' in campos and campos['estado'] not in ESTADOS:
        raise HTTPException(400, 'Estado no válido')
    # No se toca `actualizada`: el resumen de n8n la usa para detectar "abre el plazo en el BOE".
    sets = ', '.join(f'{k} = %({k})s' for k in campos)
    with bd() as con:
        fila = con.execute(f'UPDATE convocatorias SET {sets} WHERE id = %(id)s RETURNING id, estado, notas',
                           {**campos, 'id': cid}).fetchone()
    if not fila:
        raise HTTPException(404, 'No existe')
    return fila


# ─── Configuración ───────────────────────────────────────────────

@app.get('/api/config')
def config():
    with bd() as con:
        return con.execute('SELECT clave, valor, descripcion FROM config ORDER BY clave').fetchall()


class CambioConfig(BaseModel):
    valor: object


@app.put('/api/config/{clave}')
def cambiar_config(clave: str, cambio: CambioConfig):
    with bd() as con:
        actual = con.execute('SELECT valor FROM config WHERE clave = %s', (clave,)).fetchone()
        if not actual:
            raise HTTPException(404, 'No existe esa clave')
        # Se mantiene el tipo que ya tenía (número, texto, lista, sí/no) para no romper los flujos de n8n.
        viejo, nuevo = actual['valor'], cambio.valor
        mismo_tipo = (isinstance(viejo, bool) == isinstance(nuevo, bool)
                      and isinstance(viejo, (int, float)) == isinstance(nuevo, (int, float))
                      and isinstance(viejo, str) == isinstance(nuevo, str)
                      and isinstance(viejo, list) == isinstance(nuevo, list))
        if not mismo_tipo:
            raise HTTPException(400, f'Tipo distinto: antes era {json.dumps(viejo, ensure_ascii=False)}')
        return con.execute('UPDATE config SET valor = %s WHERE clave = %s RETURNING clave, valor',
                           (Jsonb(nuevo), clave)).fetchone()


app.include_router(crear_rutas(bd))


# ─── Página ──────────────────────────────────────────────────────

app.mount('/static', StaticFiles(directory=ESTATICOS), name='static')


@app.get('/')
def inicio():
    return FileResponse(ESTATICOS / 'index.html')
