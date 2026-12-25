"""Pestaña LinkedIn: ofertas guardadas, lectura de correos a petición y envío opcional a un evaluador."""
import datetime as dt
import email
import imaplib
import json
import os
import urllib.error
import urllib.request
from email import policy
from zoneinfo import ZoneInfo

from fastapi import APIRouter, HTTPException
from pydantic import BaseModel

CARPETA = 'LinkedIn-Empleos'
WEBHOOK = os.getenv('N8N_WEBHOOK_CORREOS', 'http://n8n:5678/webhook/linkedin-correos')
ESTADOS = ['nueva', 'aprobada', 'postulada', 'entrevista', 'rechazada', 'descartada']
# Opcional: servicio propio en el PC que puntúe ofertas (POST /api/evaluar {texto}, GET /api/cola). No incluido.
EVALUADOR = os.getenv('EVALUADOR_URL', '').rstrip('/')
MESES = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']


def hoy_madrid():
    return dt.datetime.now(ZoneInfo('Europe/Madrid')).date()


def leer_correos(dias):
    """Correos sin leer o de los últimos `dias`. Solo lectura: no los marca como leídos."""
    usuario, clave = os.getenv('IMAP_USUARIO'), os.getenv('IMAP_CLAVE')
    if not usuario or not clave:
        return None
    d = hoy_madrid() - dt.timedelta(days=dias)
    desde = f'{d.day:02d}-{MESES[d.month - 1]}-{d.year}'
    correos = []
    with imaplib.IMAP4_SSL(os.getenv('IMAP_SERVIDOR', 'imap.gmail.com'), timeout=60) as buzon:
        buzon.login(usuario, clave.replace(' ', ''))
        estado, _ = buzon.select(f'"{CARPETA}"', readonly=True)
        if estado != 'OK':
            raise RuntimeError(f'No existe la etiqueta {CARPETA}')
        _, ids = buzon.search(None, f'(OR UNSEEN SINCE {desde})')
        for n in ids[0].split():
            _, datos = buzon.fetch(n, '(BODY.PEEK[])')
            m = email.message_from_bytes(datos[0][1], policy=policy.default)
            cuerpo = m.get_body(preferencelist=('plain',))
            fecha = m['date'].datetime.isoformat() if m['date'] else ''
            correos.append({'subject': str(m['subject'] or ''), 'date': fecha,
                            'text': cuerpo.get_content() if cuerpo else ''})
    return correos


class CambioOferta(BaseModel):
    estado: str | None = None
    notas: str | None = None
    descripcion: str | None = None   # el "About the job", pegado a mano


class Evaluacion(BaseModel):
    ids: list[str]
    texto: str


def enviar_al_evaluador(texto):
    peticion = urllib.request.Request(f'{EVALUADOR}/api/evaluar', data=json.dumps({'texto': texto}).encode(),
                                      headers={'Content-Type': 'application/json'})
    try:
        urllib.request.urlopen(peticion, timeout=60).close()
    except urllib.error.HTTPError as e:  # el evaluador explica el motivo en "detalle"
        try:
            motivo = json.load(e).get('detalle') or e.reason
        except ValueError:
            motivo = e.reason
        raise HTTPException(e.code, f'El evaluador dice: {motivo}') from e
    except OSError as e:
        raise HTTPException(503, 'El evaluador no responde: ábrelo con su abrir.bat y vuelve a pulsar.') from e


def crear_rutas(bd):
    rutas = APIRouter(prefix='/api/ofertas')

    def config(con):
        return {f['clave']: f['valor'] for f in con.execute('SELECT clave, valor FROM config').fetchall()}

    @rutas.get('')
    def listar(dias: int = 7):
        with bd() as con:
            filas = con.execute("""
                SELECT id, titulo, empresa, ubicacion, modalidad, url, alerta, fecha_email, estado, notas,
                       descripcion, eval_fecha
                FROM ofertas WHERE %(d)s = 0 OR fecha_email > now() - %(d)s * interval '1 day'
                ORDER BY fecha_email DESC NULLS LAST, id""", {'d': dias}).fetchall()
            excluidas = config(con).get('palabras_excluidas', [])
            maximo = config(con).get('li_eval_max', 20)
        return {'ofertas': filas, 'estados': ESTADOS, 'excluidas': excluidas, 'eval_max': maximo,
                'evaluador': bool(EVALUADOR)}

    @rutas.post('/buscar')
    def buscar():
        """Recoge ahora los correos, sin esperar a que entren solos."""
        with bd() as con:
            dias = int(config(con).get('li_dias', 7))
        try:
            correos = leer_correos(dias)
            if correos is None:
                return {'mensaje': 'Para buscar correos, rellena IMAP_USUARIO e IMAP_CLAVE en .env.correo.'}
            if correos:
                peticion = urllib.request.Request(WEBHOOK, data=json.dumps({'correos': correos}).encode(),
                                                  headers={'Content-Type': 'application/json'})
                urllib.request.urlopen(peticion, timeout=60).close()
        except Exception as e:  # el fallo se enseña en la página
            raise HTTPException(502, f'No se pudieron leer los correos: {e}') from e
        return {'mensaje': f'{len(correos)} correos revisados. Pulsa "Actualizar lista" en unos segundos.'}

    @rutas.post('/evaluar')
    def evaluar(envio: Evaluacion):
        if not EVALUADOR:
            raise HTTPException(404, 'No hay evaluador configurado')
        enviar_al_evaluador(envio.texto)
        with bd() as con:  # solo se marcan si el evaluador las ha aceptado
            con.execute('UPDATE ofertas SET eval_fecha = now() WHERE id = ANY(%s)', (envio.ids,))
        return {'enviadas': len(envio.ids)}

    @rutas.get('/evaluacion')
    def evaluacion():
        """Progreso de la evaluación en marcha (None si no hay o el evaluador está cerrado)."""
        try:
            with urllib.request.urlopen(f'{EVALUADOR}/api/cola', timeout=5) as r:
                return {'evaluacion': json.load(r).get('evaluacion')}
        except (OSError, ValueError):
            return {'evaluacion': None}

    @rutas.patch('/{oid}')
    def cambiar(oid: str, cambio: CambioOferta):
        campos = cambio.model_dump(exclude_unset=True, exclude_none=True)
        if not campos:
            raise HTTPException(400, 'Nada que cambiar')
        if 'estado' in campos and campos['estado'] not in ESTADOS:
            raise HTTPException(400, 'Estado no válido')
        sets = ', '.join(f'{k} = %({k})s' for k in campos)
        with bd() as con:
            fila = con.execute(f'UPDATE ofertas SET {sets}, actualizada = now() WHERE id = %(id)s RETURNING id',
                               {**campos, 'id': oid}).fetchone()
        if not fila:
            raise HTTPException(404, 'No existe')
        return fila

    return rutas
