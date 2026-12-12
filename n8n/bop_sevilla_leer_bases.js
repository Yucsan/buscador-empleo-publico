// n8n · Nodo Code "Leer bases" ("Run Once for Each Item", JavaScript)
// Entrada: texto del PDF de las bases (nodo Extract From File → campo `text`).
// Saca con reglas fijas: plazo (días hábiles/naturales y desde qué boletín), sistema y si hay examen.
// Lo demás (requisitos, tasa, empadronamiento) lo hará Ollama más adelante.

const anuncio = $('Enlace PDF').item.json;
const texto = String($json.text || '').replace(/\s+/g, ' ');

const NUM = { uno: 1, cinco: 5, siete: 7, diez: 10, doce: 12, quince: 15, veinte: 20, treinta: 30 };
const aNumero = (s) => (/^\d+$/.test(s) ? +s : NUM[s.toLowerCase()] ?? null);

// ─── Plazo ───
// "El plazo de presentación de solicitudes será de 10 días hábiles, contados desde el día siguiente
//  al de la fecha de publicación … en el «Boletín Oficial de la Provincia de Sevilla»"
let plazo_dias = null, tipo_dias = null, plazo_desde = null;
const rxPlazo = /plazo (?:de|para la) presentaci[oó]n de (?:las )?(?:solicitudes|instancias)[^.]{0,200}?\b(\d{1,2}|cinco|diez|quince|veinte|treinta)\s*(?:\(\d+\)\s*)?d[ií]as\s+(h[aá]biles|naturales)?([^.]{0,300})/i;
// Otra redacción habitual: "deberán presentar solicitud en el plazo de 10 días hábiles contados…"
const rxPlazo2 = /presentar (?:la |su )?solicitud[^.]{0,80}?en el plazo (?:m[aá]ximo )?de\s+(\d{1,2}|cinco|diez|quince|veinte|treinta)\s*(?:\(\d+\)\s*)?d[ií]as\s+(h[aá]biles|naturales)?([^.]{0,300})/i;
// Y otra: "Establecer un plazo de diez días hábiles para presentar solicitudes, contado desde…"
const rxPlazo3 = /plazo de\s+(\d{1,2}|cinco|diez|quince|veinte|treinta)\s*(?:\(\d+\)\s*)?d[ií]as\s+(h[aá]biles|naturales)?\s*para (?:la )?presenta(?:r|ci[oó]n de) (?:las |su )?(?:solicitud|instancia)([^.]{0,300})/i;
const m = texto.match(rxPlazo) || texto.match(rxPlazo2) || texto.match(rxPlazo3);
if (m) {
  plazo_dias = aNumero(m[1]);
  tipo_dias = /natural/i.test(m[2] || '') ? 'naturales' : 'habiles';
  const resto = m[3];
  if (/Bolet[ií]n Oficial del Estado|\bBOE\b/i.test(resto)) plazo_desde = 'BOE';
  else if (/Bolet[ií]n Oficial de la Provincia|\bBOP\b/i.test(resto)) plazo_desde = 'BOP';
  else if (/Bolet[ií]n Oficial de la Junta|\bBOJA\b/i.test(resto)) plazo_desde = 'BOJA';
}

// ─── Sistema selectivo ───
let sistema = null;
if (/concurso[\s-]+oposici[oó]n/i.test(texto)) sistema = 'concurso-oposicion';
else if (/(?:sistema|procedimiento)(?: selectivo)?[^.]{0,40}\bconcurso(?: de m[eé]ritos)?\b/i.test(texto)) sistema = 'concurso';
else if (/(?:sistema|procedimiento)(?: selectivo)?[^.]{0,40}\boposici[oó]n\b/i.test(texto)) sistema = 'oposicion';

// Examen: oposición y concurso-oposición siempre; en concurso, solo si habla de prueba/ejercicio/entrevista
let examen = null;
if (sistema === 'oposicion' || sistema === 'concurso-oposicion') examen = true;
else if (sistema === 'concurso') examen = /\b(prueba (?:pr[aá]ctica|te[oó]rica|de conocimientos)|ejercicio (?:pr[aá]ctico|te[oó]rico)|entrevista)\b/i.test(texto);

return {
  json: {
    convocatoria_id: anuncio.convocatoria_id,
    publicacion: anuncio.id,
    url_pdf: anuncio.url_pdf,
    texto: texto.slice(0, 200000),
    plazo_dias, tipo_dias, plazo_desde, sistema, examen,
  },
};
