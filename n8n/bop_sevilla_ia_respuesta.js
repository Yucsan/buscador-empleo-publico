// n8n · Nodo Code "Respuesta IA" ("Run Once for Each Item", JavaScript)
// Entrada: respuesta de Ollama (/api/chat) o un error si Ollama no estaba encendido.
// Salida: { id, datos } → "Guardar IA". `datos` = '' si no hay respuesta válida (se reintenta otro día).

const { id, pistas = {} } = $('Pregunta IA').item.json;
let r = null;
try { r = JSON.parse($json.message.content); } catch (e) { /* Ollama apagado o respuesta rara */ }
if (!r || typeof r !== 'object') return { json: { id, datos: '' } };

// El modelo no siempre respeta "no incluyas los requisitos generales": se quitan aquí con reglas fijas.
const GENERICO = /nacionalidad|capacidad funcional|dieciséis|16 años|jubilaci[oó]n|separad[oa]|inhabilita|incompatib|incapacidad|incurs[oa]|titulaci[oó]n|certificado de escolaridad|graduado|\bESO\b|discapacidad|derechos de examen|tasa/i;
const requisitos = (Array.isArray(r.requisitos_especificos) ? r.requisitos_especificos : [])
  .map((s) => String(s).trim().replace(/\.$/, ''))
  .filter((s) => s && !GENERICO.test(s));

// Solo el dominio de la sede: la IA a veces inventa la ruta (…/info). (Sin `new URL`: no existe en el runner de n8n.)
const dominio = String(r.url_sede || '').match(/^(?:https?:\/\/)?([a-z0-9-]+(?:\.[a-z0-9-]+)+)/i);
const url_sede = dominio ? `https://${dominio[1].toLowerCase()}/` : null;

const SISTEMAS = ['concurso', 'oposicion', 'concurso-oposicion'];
const datos = {
  requisitos: requisitos.join('; '),
  titulacion: r.titulacion ? String(r.titulacion).replace(/\.$/, '') : null,
  tasa: pistas.tasa && typeof r.tasa_euros === 'number' && r.tasa_euros >= 0 && r.tasa_euros < 500 ? r.tasa_euros : null,
  empadronamiento: pistas.empadronamiento && typeof r.empadronamiento === 'boolean' ? r.empadronamiento : null,
  examen: typeof r.examen === 'boolean' ? r.examen : null,
  sistema: SISTEMAS.includes(r.sistema) ? r.sistema : null,
  presentacion: r.donde_presentar ? String(r.donde_presentar).replace(/\.$/, '') : null,
  url_sede,
};
return { json: { id, datos: JSON.stringify(datos) } };
