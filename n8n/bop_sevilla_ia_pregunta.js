// n8n · Nodo Code "Pregunta IA" ("Run Once for Each Item", JavaScript)
// Entrada: fila de "Pendientes IA" { id, texto }.
// Salida: { id, url, cuerpo } → el nodo HTTP "Ollama" envía `cuerpo` a /api/chat.
// La pregunta está en n8n/ollama_pregunta_bases.txt (el generador la mete aquí en __PREGUNTA__).

const cfg = $('Config').first().json.cfg;
const PREGUNTA = __PREGUNTA__;

// Los anexos (temario, modelo de solicitud, baremo) no aportan nada y alargan mucho: se cortan.
let texto = String($json.texto || '').replace(/\s+/g, ' ');
const anexo = texto.search(/ANEXO\s+I\b/);
if (anexo > 3000) texto = texto.slice(0, anexo);
texto = texto.slice(0, 24000);

const ESQUEMA = {
  type: 'object',
  properties: {
    requisitos_especificos: { type: 'array', items: { type: 'string' } },
    titulacion: { type: ['string', 'null'] },
    tasa_euros: { type: ['number', 'null'] },
    empadronamiento: { type: ['boolean', 'null'] },
    examen: { type: ['boolean', 'null'] },
    sistema: { type: ['string', 'null'], enum: ['concurso', 'oposicion', 'concurso-oposicion', null] },
    donde_presentar: { type: ['string', 'null'] },
    url_sede: { type: ['string', 'null'] },
  },
  required: ['requisitos_especificos', 'titulacion', 'tasa_euros', 'empadronamiento', 'examen', 'sistema',
    'donde_presentar', 'url_sede'],
};

const cuerpo = {
  model: cfg.conv_ollama_modelo || 'qwen3.5:9b',
  stream: false,
  think: false,
  format: ESQUEMA,
  keep_alive: '2m',                       // libera la gráfica poco después de terminar
  options: { temperature: 0, num_ctx: 16384 },
  messages: [{ role: 'user', content: PREGUNTA + '\n\nTEXTO DE LAS BASES:\n' + texto }],
};

// Pistas para descartar inventos: si el texto no habla de tasa o de empadronamiento, la IA no puede saberlo.
const pistas = {
  tasa: /\btasas?\b|derechos de examen/i.test(texto),
  empadronamiento: /empadronad|padr[oó]n municipal/i.test(texto),
};

return { json: { id: $json.id, pistas, url: (cfg.conv_ollama_url || 'http://host.docker.internal:11434') + '/api/chat',
  cuerpo: JSON.stringify(cuerpo) } };
