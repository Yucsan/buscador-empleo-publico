// n8n · Nodo Code ("Run Once for All Items", JavaScript) · v2
// Entrada: correos del Email Trigger (IMAP) de la etiqueta LinkedIn-Empleos
// Salida: una fila por oferta, sin duplicados
//
// Cada oferta del correo es un bloque: título / empresa / ubicación / (extras) / enlace

const limpiar = (s) => String(s || '').replace(/\s+/g, ' ').trim();

// Nombre de la alerta: correo de confirmación, correo diario o, si no, el asunto
const nombreAlerta = (texto, asunto) => {
  const m = texto.match(/^\s*Your job alert has been created:\s*(.+?)\.?\s*$/im)
    || texto.match(/^\s*Your job alert for\s+(.+?)\s*$/im)
    || asunto.match(/job alert for\s+(.+?)(?:\s+has been created.*)?$/i);
  return limpiar(m ? m[1] : asunto);
};

// Líneas de cabecera que aparecen antes de la primera oferta
const esCabecera = (l) =>
  /^Your job alert (has been created:|for )/i.test(l)
  || /^You.?ll receive notifications when new jobs/i.test(l)
  || /^[\d.,+]+ new jobs? match(es)? your preferences/i.test(l);

const modalidadDe = (t) => {
  if (/\b(remote|remoto)\b/i.test(t)) return 'Remoto';
  if (/\b(hybrid|h[ií]brido)\b/i.test(t)) return 'Híbrido';
  if (/\b(on-site|presencial)\b/i.test(t)) return 'Presencial';
  return '';
};

const ofertas = [];
const vistos = new Set();

for (const item of $input.all()) {
  const texto = item.json.text || '';
  const alerta = nombreAlerta(texto, limpiar(item.json.subject));
  let bloque = [];

  for (const linea of texto.split('\n').map(limpiar)) {
    if (!linea || esCabecera(linea)) continue;
    if (/^-{5,}$/.test(linea)) { bloque = []; continue; }

    const m = linea.match(/linkedin\.com\/(?:comm\/)?jobs\/view\/(\d+)/);
    if (!m) { bloque.push(linea); continue; }

    const id = m[1];
    const [titulo, empresa = '', ubicacion = ''] = bloque;
    bloque = [];
    if (!titulo || vistos.has(id)) continue;
    vistos.add(id);

    ofertas.push({
      json: {
        id: `linkedin-${id}`,
        titulo,
        empresa,
        ubicacion,
        modalidad: modalidadDe(ubicacion),
        url: `https://www.linkedin.com/jobs/view/${id}/`,
        fuente: 'LinkedIn',
        alerta,
        fecha_email: item.json.date || '',
        encontrada: new Date().toISOString(),
      },
    });
  }
}

return ofertas;
