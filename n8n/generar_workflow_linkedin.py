"""Genera n8n/linkedin_recoger_ofertas.workflow.json a partir de extraer_ofertas_linkedin.js y guardar_ofertas.sql.

Flujo: correo de alertas de LinkedIn (IMAP) → extraer ofertas → guardarlas en la tabla `ofertas` sin duplicados.

Uso:
    python n8n/generar_workflow_linkedin.py
    docker compose cp n8n/linkedin_recoger_ofertas.workflow.json n8n:/tmp/wf.json
    docker compose exec n8n n8n import:workflow --input=/tmp/wf.json      (sobrescribe el flujo, mismo id)

Antes, crea en n8n las credenciales "IMAP account" (tu servidor de correo, con contraseña de aplicación)
y "Postgres account" (ver README). La carpeta o etiqueta de correo se configura con CARPETA_CORREO.
"""
import json
import re
import uuid

from generar_workflow_bop import CARPETA, NOMBRE_CRED_PG, code, credenciales_n8n

ID_FLUJO = 'LinkedInOfertas1'
CARPETA_CORREO = 'LinkedIn-Empleos'      # etiqueta de Gmail (o carpeta IMAP) donde llegan las alertas
NOMBRE_CRED_IMAP = 'IMAP account'


def leer(nombre):
    return (CARPETA / nombre).read_text(encoding='utf-8')


def main():
    creds = credenciales_n8n()

    def cred(tipo, nombre):
        cid = creds.get((tipo, nombre))
        print(f'{tipo}:', 'credencial encontrada' if cid else f'sin credencial "{nombre}" (asígnala en n8n)')
        return {'credentials': {tipo: {'id': cid, 'name': nombre}}} if cid else {}

    # La consulta va sin los comentarios de cabecera (explican cómo se pega a mano en n8n).
    consulta = re.sub(r'^--.*\n', '', leer('guardar_ofertas.sql'), flags=re.M).strip()
    parametros = ('={{ [ $json.id, $json.titulo, $json.empresa, $json.ubicacion, $json.modalidad, '
                  '$json.url, $json.fuente, $json.alerta, $json.fecha_email ] }}')

    nodos = [
        {'parameters': {'mailbox': CARPETA_CORREO, 'postProcessAction': 'read', 'format': 'resolved',
                        'options': {}},
         'name': 'Correo de LinkedIn', 'type': 'n8n-nodes-base.emailReadImap', 'typeVersion': 2,
         'position': [0, 300], **cred('imap', NOMBRE_CRED_IMAP)},
        {'parameters': {'jsCode': leer('extraer_ofertas_linkedin.js')},
         'name': 'Extraer ofertas', 'type': 'n8n-nodes-base.code', 'typeVersion': 2, 'position': [220, 300]},
        {'parameters': {'operation': 'executeQuery', 'query': consulta,
                        'options': {'queryReplacement': parametros}},
         'name': 'Guardar ofertas', 'type': 'n8n-nodes-base.postgres', 'typeVersion': 2.8, 'position': [440, 300],
         **cred('postgres', NOMBRE_CRED_PG)},
    ]
    # Segunda entrada: el botón "Buscar ahora" de la interfaz envía aquí los correos.
    boton = [
        {'parameters': {'httpMethod': 'POST', 'path': 'linkedin-correos', 'options': {}},
         'name': 'Buscar ahora', 'type': 'n8n-nodes-base.webhook', 'typeVersion': 2, 'position': [-224, 476],
         'webhookId': 'linkedin-correos'},
        code('Repartir correos', 'return $input.first().json.body.correos.map((json) => ({ json }));', [0, 476]),
    ]
    for n in nodos + boton:
        n['id'] = str(uuid.uuid5(uuid.NAMESPACE_URL, 'linkedin/' + n['name']))

    nombres = [n['name'] for n in nodos]
    conexiones = {a: {'main': [[{'node': b, 'type': 'main', 'index': 0}]]} for a, b in zip(nombres, nombres[1:])}

    for a, b in (('Buscar ahora', 'Repartir correos'), ('Repartir correos', 'Extraer ofertas')):
        conexiones[a] = {'main': [[{'node': b, 'type': 'main', 'index': 0}]]}
    nodos += boton

    flujo = {'id': ID_FLUJO, 'name': 'LinkedIn – Recoger ofertas', 'nodes': nodos, 'connections': conexiones,
             'active': False, 'settings': {'executionOrder': 'v1', 'timezone': 'Europe/Madrid'}, 'pinData': {}}
    destino = CARPETA / 'linkedin_recoger_ofertas.workflow.json'
    destino.write_text(json.dumps(flujo, ensure_ascii=False, indent=1), encoding='utf-8')
    print(f'Generado {destino.name} ({len(nodos)} nodos)')


if __name__ == '__main__':
    main()
