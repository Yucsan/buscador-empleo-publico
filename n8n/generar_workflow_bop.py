"""Genera n8n/convocatorias_bop_sevilla.workflow.json a partir de los .js y .sql de esta carpeta.

Uso (tras cambiar cualquier .js o bop_sevilla.sql):
    python n8n/generar_workflow_bop.py
    docker compose cp n8n/convocatorias_bop_sevilla.workflow.json n8n:/tmp/wf.json
    docker compose exec n8n n8n import:workflow --input=/tmp/wf.json      (sobrescribe el flujo, mismo id)
"""
import json
import re
import uuid
from pathlib import Path

CARPETA = Path(__file__).resolve().parent
# Id fijo del flujo: al reimportar se sobrescribe el mismo flujo en vez de crear otro.
ID_FLUJO = 'ConvocatoriasSE1'

# Credenciales de n8n. Créalas antes en n8n (Overview → Credentials) con estos nombres exactos:
# el generador busca su id por tipo y nombre. Si no existen, el nodo queda sin credencial asignada
# (Postgres) o desactivado (Telegram) y hay que asignarla a mano en n8n o volver a generar.
NOMBRE_CRED_PG = 'Postgres account'
NOMBRE_CRED_TELEGRAM = 'Telegram bot convocatorias'


def credenciales_n8n():
    """Devuelve {(tipo, nombre): id} de las credenciales del contenedor n8n (vacío si no responde)."""
    import subprocess
    try:
        salida = subprocess.run(
            # "docker compose exec" desde la raíz del proyecto (respeta COMPOSE_PROJECT_NAME si lo usas)
            ['docker', 'compose', 'exec', '-T', 'n8n', 'sh', '-c',
             'n8n export:credentials --all --output=/tmp/c.json >/dev/null 2>&1; '
             # solo id, tipo y nombre: los secretos nunca salen del contenedor (se exportan cifrados y se borran)
             """node -e "for (const c of require('/tmp/c.json')) console.log([c.id, c.type, c.name].join('|'))"; """
             'rm -f /tmp/c.json'],
            capture_output=True, text=True, encoding='utf-8', timeout=120, cwd=CARPETA.parent).stdout
    except Exception:
        return {}
    encontradas = {}
    for linea in (salida or '').splitlines():
        cid, tipo, nombre = (linea.split('|', 2) + ['', ''])[:3]
        encontradas[(tipo, nombre)] = cid
    return encontradas


CREDS = credenciales_n8n() if __name__ == '__main__' else {}


def credencial(tipo, nombre):
    cid = CREDS.get((tipo, nombre))
    return {tipo: {'id': cid, 'name': nombre}} if cid else None


CRED_PG = credencial('postgres', NOMBRE_CRED_PG)


UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/130 Safari/537.36'


def leer(nombre):
    return (CARPETA / nombre).read_text(encoding='utf-8')


def bloques_sql():
    sql = leer('bop_sevilla.sql')
    out = {}
    for m in re.finditer(r'-- Nodo "([^"]+)"(.*?)(?=\n-- ═+\n-- Nodo "|\Z)', sql, re.S):
        out[m.group(1)] = re.sub(r'^.*?\n-- ═+\n', '', m.group(2), count=1, flags=re.S).strip()
    return out


def http(nombre, url, formato, pos, cabeceras=None, **extra):
    resp = {'neverError': True, 'responseFormat': formato}
    if formato == 'text':
        resp['outputPropertyName'] = 'data'
    return {'parameters': {
        'url': url, 'sendHeaders': True,
        'headerParameters': {'parameters': [{'name': 'User-Agent', 'value': UA}] + [
            {'name': k, 'value': v} for k, v in (cabeceras or {}).items()]},
        'options': {'batching': {'batch': {'batchSize': 1, 'batchInterval': 2000}},   # 1 petición cada 2 s
                    'response': {'response': resp}, 'timeout': 60000}},
        'name': nombre, 'type': 'n8n-nodes-base.httpRequest', 'typeVersion': 4.2, 'position': pos, **extra}


def code(nombre, js, pos, modo=None, comun=False, **extra):
    p = {'jsCode': (leer('comun_convocatorias.js') + '\n' + js) if comun else js}
    if modo:
        p['mode'] = modo
    return {'parameters': p, 'name': nombre, 'type': 'n8n-nodes-base.code', 'typeVersion': 2, 'position': pos, **extra}


def pg(nombre, consulta, pos, params=None, **extra):
    nodo = {'parameters': {'operation': 'executeQuery', 'query': consulta,
                           'options': {'queryReplacement': params} if params else {}},
            'name': nombre, 'type': 'n8n-nodes-base.postgres', 'typeVersion': 2.8, 'position': pos,
            **({'credentials': CRED_PG} if CRED_PG else {})}
    nodo.update(extra)
    return nodo


def filtro(nombre, campo, pos):
    return {'parameters': {'conditions': {
        'options': {'caseSensitive': True, 'leftValue': '', 'typeValidation': 'loose', 'version': 2},
        'conditions': [{'id': str(uuid.uuid5(uuid.NAMESPACE_URL, nombre)), 'leftValue': campo, 'rightValue': '',
                        'operator': {'type': 'string', 'operation': 'notEmpty', 'singleValue': True}}],
        'combinator': 'and'}, 'options': {}},
        'name': nombre, 'type': 'n8n-nodes-base.filter', 'typeVersion': 2.2, 'position': pos}


FECHAS = '''// Últimos N días laborables (hoy incluido; N = config conv_dias_atras): si el PC estuvo apagado, se recuperan.
// Los ya guardados se ignoran solos (cada publicación tiene id único).
const n = Number($('Config').first().json.cfg.conv_dias_atras) || 5;
const inicio = new Date().toISOString();
const dias = [];
const d = new Date();
let contados = 0;
while (contados < n) {
  if (d.getDay() >= 1 && d.getDay() <= 5) {
    contados++;
    const f = [String(d.getDate()).padStart(2, '0'), String(d.getMonth() + 1).padStart(2, '0'), d.getFullYear()].join('-');
    // La web muestra 50 anuncios por página: se piden 2 páginas por día (la 2.ª suele venir vacía)
    for (const pagina of [2, 1]) {
      dias.push({ json: { fecha: f, pagina, inicio, url: `https://bopsevilla.dipusevilla.es/publica/consulta-de-bops/buscador/BOP-${f}/?page=${pagina}` } });
    }
  }
  d.setDate(d.getDate() - 1);
}
return dias.reverse();'''

ENLACE_PDF = '''// Saca el enlace al PDF de la ficha del anuncio y conserva los datos de la convocatoria.
const a = $('¿Convocatoria nueva?').item.json;
const m = String($json.data || '').match(/href="([^"]+Documentos-Anuncios-en-PDF[^"]+\\.pdf)"/);
return { json: { ...a, url_pdf: m ? 'https://bopsevilla.dipusevilla.es' + m[1] : null } };'''

FECHAS_BOE = '''// Sumarios del BOE de los últimos días (el BOE sale de lunes a sábado).
const n = Number($('Config').first().json.cfg.conv_dias_atras) || 5;
const dias = Math.ceil(n * 7 / 5) + 1;
const out = [];
for (let i = 0; i < dias; i++) {
  const d = new Date(Date.now() - i * 86400000);
  if (d.getDay() === 0) continue;
  const f = d.getFullYear() + String(d.getMonth() + 1).padStart(2, '0') + String(d.getDate()).padStart(2, '0');
  out.push({ json: { url: `https://www.boe.es/datosabiertos/api/boe/sumario/${f}` } });
}
return out.reverse();'''

ANUNCIOS_BOE = r'''// Del sumario: sección II.B (Oposiciones y concursos) › Administración Local › "(Sevilla)" en el título.
const L = (x) => (Array.isArray(x) ? x : x ? [x] : []);
const out = [];
const vistos = new Set();
for (const it of $input.all()) {
  const s = it.json && it.json.data && it.json.data.sumario;
  if (!s) continue;                                      // día sin BOE
  for (const di of L(s.diario)) for (const sec of L(di.seccion)) {
    if (sec.codigo !== '2B') continue;
    for (const dep of L(sec.departamento)) {
      if (!/ADMINISTRACI[OÓ]N LOCAL/i.test(dep.nombre)) continue;
      const items = [...L(dep.item)];
      for (const ep of L(dep.epigrafe)) items.push(...L(ep.item));
      for (const a of items) {
        if (!/\(Sevilla\)/.test(a.titulo) || vistos.has(a.identificador)) continue;
        vistos.add(a.identificador);
        const xml = typeof a.url_xml === 'string' ? a.url_xml : a.url_xml && a.url_xml.texto;
        out.push({ json: { id: a.identificador, titulo: a.titulo,
          url_xml: xml || `https://www.boe.es/diario_boe/xml.php?id=${a.identificador}` } });
      }
    }
  }
}
return out;'''

PARAMS_PLAZO = ("={{ [ String($json.convocatoria_id), $json.publicacion, $json.texto ?? '', $json.url_pdf ?? '', "
                "String($json.plazo_dias ?? ''), $json.tipo_dias ?? '', $json.plazo_desde ?? '', $json.sistema ?? '', "
                "$json.examen == null ? '' : String($json.examen) ] }}")


def main():
    q = bloques_sql()
    cred_tg = credencial('telegramApi', NOMBRE_CRED_TELEGRAM)
    print('Postgres:', 'credencial encontrada' if CRED_PG else f'sin credencial "{NOMBRE_CRED_PG}" (asígnala en n8n)')
    print('Telegram:', 'credencial encontrada' if cred_tg else f'sin credencial "{NOMBRE_CRED_TELEGRAM}" (nodo desactivado)')
    nodos = [
        {'parameters': {'rule': {'interval': [{'field': 'cronExpression', 'expression': '0 30 9 * * 1-5'}]}},
         'name': 'Laborables 9:30', 'type': 'n8n-nodes-base.scheduleTrigger', 'typeVersion': 1.2, 'position': [0, 300]},
        {'parameters': {}, 'name': 'Probar ahora', 'type': 'n8n-nodes-base.manualTrigger', 'typeVersion': 1,
         'position': [0, 500]},
        pg('Config', q['Config'], [220, 300]),
        code('Fechas', FECHAS, [440, 300]),
        http('BOP del día', '={{ $json.url }}', 'text', [660, 300]),
        code('Clasificar', leer('bop_sevilla_clasificar.js'), [880, 300], comun=True),
        pg('Guardar publicaciones', q['Guardar publicaciones'], [1100, 300],
           '={{ [ JSON.stringify($json.publicaciones) ] }}', alwaysOutputData=True),
        # Rama de arriba (se ejecuta primero): PDF de cada convocatoria nueva → plazo
        filtro('¿Convocatoria nueva?', '={{ $json.convocatoria_id }}', [1320, 100]),
        http('Ficha del anuncio', '={{ $json.url }}', 'text', [1540, 100]),
        code('Enlace PDF', ENLACE_PDF, [1760, 100], 'runOnceForEachItem'),
        filtro('¿Hay PDF?', '={{ $json.url_pdf }}', [1980, 100]),
        http('PDF de las bases', '={{ $json.url_pdf }}', 'file', [2200, 100]),
        {'parameters': {'operation': 'pdf', 'options': {}}, 'name': 'Texto del PDF',
         'type': 'n8n-nodes-base.extractFromFile', 'typeVersion': 1, 'position': [2420, 100]},
        code('Leer bases', leer('bop_sevilla_leer_bases.js'), [2640, 100], 'runOnceForEachItem'),
        pg('Guardar plazo', q['Guardar plazo'], [2860, 100], PARAMS_PLAZO),
        # Rama de abajo (después): BOE → BOJA → enlazar seguimiento → resumen → Telegram
        code('Fechas BOE', FECHAS_BOE, [1320, 500]),
        http('Sumario BOE', '={{ $json.url }}', 'json', [1540, 500], {'Accept': 'application/json'}),
        code('Anuncios BOE Sevilla', ANUNCIOS_BOE, [1760, 500], alwaysOutputData=True),
        http('Texto BOE', '={{ $json.url_xml }}', 'text', [1980, 500], onError='continueRegularOutput'),
        code('Leer BOE', leer('boe_leer.js'), [2200, 500], comun=True),
        pg('Guardar BOE', q['Guardar BOE'], [2420, 500], '={{ [ JSON.stringify($json.boe) ] }}', executeOnce=True),
        # La web de la Junta a veces no responde: se reintenta y, si falla, se sigue sin BOJA ese día
        http('Feed BOJA', 'https://www.juntadeandalucia.es/boja/distribucion/boja.xml', 'text', [2640, 500],
             {'Accept': 'application/atom+xml, application/xml, text/xml'},
             executeOnce=True, retryOnFail=True, maxTries=3, waitBetweenTries=5000, onError='continueRegularOutput'),
        code('Leer BOJA', leer('boja_leer.js'), [2860, 500], comun=True),
        pg('Guardar BOJA', q['Guardar BOJA'], [3080, 500], '={{ [ JSON.stringify($json.boja) ] }}', executeOnce=True),
        pg('Enlazar seguimiento', q['Enlazar seguimiento'], [3300, 500], executeOnce=True),
        # Rama IA: va por encima de "Resumen" para que n8n la ejecute antes (orden v1: de arriba abajo).
        # Si no hay pendientes, la rama se corta ahí y el resumen sale igual; si Ollama está apagado, también.
        pg('Pendientes IA', q['Pendientes IA'], [3520, 300], executeOnce=True),
        code('Pregunta IA', leer('bop_sevilla_ia_pregunta.js').replace(
            '__PREGUNTA__', json.dumps(leer('ollama_pregunta_bases.txt').strip(), ensure_ascii=False)),
             [3740, 300], 'runOnceForEachItem'),
        {'parameters': {'method': 'POST', 'url': '={{ $json.url }}', 'sendBody': True, 'specifyBody': 'json',
                        'jsonBody': '={{ $json.cuerpo }}',
                        'options': {'batching': {'batch': {'batchSize': 1, 'batchInterval': 0}},   # de una en una
                                    'response': {'response': {'neverError': True, 'responseFormat': 'json'}},
                                    'timeout': 600000}},
         'name': 'Ollama', 'type': 'n8n-nodes-base.httpRequest', 'typeVersion': 4.2, 'position': [3960, 300],
         'onError': 'continueRegularOutput'},
        code('Respuesta IA', leer('bop_sevilla_ia_respuesta.js'), [4180, 300], 'runOnceForEachItem'),
        pg('Guardar IA', q['Guardar IA'], [4400, 300], "={{ [ String($json.id), $json.datos ] }}"),
        pg('Resumen', q['Resumen'], [3520, 500], "={{ [ $('Fechas').first().json.inicio ] }}", executeOnce=True),
        code('Mensaje', leer('bop_sevilla_mensaje.js'), [3740, 500]),
        {'parameters': {'chatId': "={{ $('Config').first().json.cfg.conv_telegram_chat_id }}", 'text': '={{ $json.mensaje }}',
                        'additionalFields': {'parse_mode': 'HTML', 'disable_web_page_preview': True,
                                             'appendAttribution': False}},
         'name': 'Telegram', 'type': 'n8n-nodes-base.telegram', 'typeVersion': 1.2, 'position': [3960, 500],
         'retryOnFail': True, 'maxTries': 3, 'waitBetweenTries': 5000,   # cortes de red puntuales
         **({'credentials': cred_tg} if cred_tg else {'disabled': True})},
    ]
    for n in nodos:
        n['id'] = str(uuid.uuid5(uuid.NAMESPACE_URL, 'bop-sevilla/' + n['name']))

    conexiones = {}

    def unir(a, destinos):
        conexiones[a] = {'main': [[{'node': b, 'type': 'main', 'index': 0} for b in destinos]]}

    cadena = ['Config', 'Fechas', 'BOP del día', 'Clasificar', 'Guardar publicaciones']
    unir('Laborables 9:30', ['Config'])
    unir('Probar ahora', ['Config'])
    for a, b in zip(cadena, cadena[1:]):
        unir(a, [b])
    unir('Guardar publicaciones', ['¿Convocatoria nueva?', 'Fechas BOE'])
    abajo = ['Fechas BOE', 'Sumario BOE', 'Anuncios BOE Sevilla', 'Texto BOE', 'Leer BOE', 'Guardar BOE',
             'Feed BOJA', 'Leer BOJA', 'Guardar BOJA', 'Enlazar seguimiento']
    for a, b in zip(abajo, abajo[1:]):
        unir(a, [b])
    unir('Enlazar seguimiento', ['Pendientes IA', 'Resumen'])
    ia = ['Pendientes IA', 'Pregunta IA', 'Ollama', 'Respuesta IA', 'Guardar IA']
    for a, b in zip(ia, ia[1:]):
        unir(a, [b])
    pdf = ['¿Convocatoria nueva?', 'Ficha del anuncio', 'Enlace PDF', '¿Hay PDF?', 'PDF de las bases',
           'Texto del PDF', 'Leer bases', 'Guardar plazo']
    for a, b in zip(pdf, pdf[1:]):
        unir(a, [b])
    unir('Resumen', ['Mensaje'])
    unir('Mensaje', ['Telegram'])

    flujo = {'id': ID_FLUJO, 'name': 'Convocatorias – BOP Sevilla', 'nodes': nodos, 'connections': conexiones,
             'active': False, 'settings': {'executionOrder': 'v1', 'timezone': 'Europe/Madrid'}, 'pinData': {}}
    destino = CARPETA / 'convocatorias_bop_sevilla.workflow.json'
    destino.write_text(json.dumps(flujo, ensure_ascii=False, indent=1), encoding='utf-8')
    print(f'Generado {destino.name} ({len(nodos)} nodos)')


if __name__ == '__main__':
    main()
