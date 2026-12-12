// n8n · Nodo Code "Mensaje" ("Run Once for All Items", JavaScript)
// Entrada: fila del nodo "Resumen" { cfg, nuevas, cierran, oep }.
// Salida: { mensaje } en HTML de Telegram. Se envía todos los días laborables, aunque no haya nada.

const { cfg, nuevas, cierran, oep, abren = [], novedades = [] } = $input.first().json;
const lectura = $('Clasificar').first().json.resumen;

const esc = (s) => String(s ?? '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
const DIAS = ['dom', 'lun', 'mar', 'mié', 'jue', 'vie', 'sáb'];
const MESES = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
const fechaCorta = (iso) => { const d = new Date(iso + 'T12:00:00'); return `${DIAS[d.getDay()]} ${d.getDate()} ${MESES[d.getMonth()]}`; };
const hoy = new Date().toISOString().slice(0, 10);

const VINCULO = { bolsa_temporal: 'Bolsa temporal', plaza_fija: 'Plaza fija', interinidad: 'Interinidad', programa_social: 'Programa social' };
const sinAviso = new Set(cfg.conv_oficios_sin_aviso || []);
const kmMax = (c) => (c.vinculo === 'plaza_fija' ? cfg.conv_km_max_fija : cfg.conv_km_max_temporal);
const dentro = (c) => c.km == null || c.km <= kmMax(c);

const plazoTexto = (c) => {
  if (c.plazo_fin) {
    const quedan = c.habiles_restantes != null ? ` · quedan ${c.habiles_restantes} días hábiles` : '';
    return `hasta el ${fechaCorta(c.plazo_fin.slice(0, 10))} (aprox.)${quedan}`;
  }
  if (c.plazo_desde === 'BOE') return `${c.plazo_dias || 20} días hábiles cuando salga en el BOE`;
  if (c.plazo_desde === 'BOJA') return `${c.plazo_dias ? c.plazo_dias + ' días hábiles ' : ''}cuando salga en el BOJA`;
  return 'sin calcular: mira las bases';
};

const linea = (c) => {
  const plazas = c.num_plazas > 1 ? ` (${c.num_plazas} plazas)` : '';
  const lugar = c.municipio || c.organismo;
  const km = c.km != null ? `, ${c.km} km · ≈${Math.round(c.km * 2 * cfg.conv_eur_km)} €/día` : '';
  const examen = c.examen === false ? 'sin examen' : c.examen === true ? 'con examen' : null;
  const SISTEMA = { concurso: 'concurso de méritos', oposicion: 'oposición', 'concurso-oposicion': 'concurso-oposición' };
  const detalle = [VINCULO[c.vinculo], SISTEMA[c.sistema], examen].filter(Boolean).join(' · ');
  const fuente = /boe\.es/.test(c.url || '') ? 'BOE' : /juntadeandalucia/.test(c.url || '') ? 'BOJA' : 'bases';
  const enlace = c.url ? ` <a href="${esc(c.url)}">${fuente}</a>` : '';
  // Datos leídos por Ollama (orientativos: manda el PDF)
  const euros = (n) => Number(n).toFixed(2).replace('.', ',').replace(',00', '');
  const ia = [c.titulacion,
    c.tasa == null ? null : Number(c.tasa) ? `tasa ${euros(c.tasa)} €` : 'sin tasa',
    c.empadronamiento === true ? 'exige empadronamiento' : c.empadronamiento === false ? 'no pide empadronamiento' : null,
  ].filter(Boolean).join(' · ');
  const req = c.requisitos ? `\n   Requisitos: ${esc(c.requisitos)}` : '';
  const lineaIa = ia ? `\n   ${esc(ia)}` : '';
  return `• <b>${esc(c.puesto)}</b>${plazas} — ${esc(lugar)}${km}\n   ${esc(detalle)}${lineaIa}${req}\n   Plazo: ${esc(plazoTexto(c))}${enlace}`;
};

const partes = [`📋 <b>Convocatorias Sevilla</b> · ${fechaCorta(hoy)}`];

const avisables = nuevas.filter((c) => !sinAviso.has(c.oficio));
const cerca = avisables.filter(dentro);
const lejos = avisables.filter((c) => !dentro(c));
const silenciadas = nuevas.filter((c) => sinAviso.has(c.oficio));

if (cerca.length) partes.push(`🆕 <b>Nuevas (${cerca.length})</b>\n` + cerca.map(linea).join('\n\n'));

const abrenAvisables = abren.filter((c) => !sinAviso.has(c.oficio) && dentro(c));
if (abrenAvisables.length) partes.push(`🟢 <b>Abre el plazo (salió en el BOE)</b>\n` + abrenAvisables.map(linea).join('\n\n'));

const cierranAvisables = cierran.filter((c) => !sinAviso.has(c.oficio) && dentro(c));
if (cierranAvisables.length) partes.push(`⏰ <b>Cierran pronto</b>\n` + cierranAvisables.map(linea).join('\n\n'));

const TIPO = { lista_provisional: 'Lista provisional', lista_definitiva: 'Lista definitiva / tribunal / fecha de examen',
  resultado: 'Resultado', correccion: 'Corrección', nuevo_plazo: 'Nuevo plazo', convocatoria_boe: 'Anuncio en el BOE' };
if (novedades.length) {
  partes.push(`🔔 <b>Novedades de las que sigues</b>\n` + novedades.map((n) =>
    `• <b>${esc(n.puesto)}</b> (${esc(n.municipio)}): ${esc(TIPO[n.tipo] || n.tipo)} en el ${n.boletin}` +
    (n.url ? ` <a href="${esc(n.url)}">ver</a>` : '')).join('\n'));
}

if (!cerca.length && !cierranAvisables.length && !abrenAvisables.length && !novedades.length) {
  partes.push('Hoy no hay convocatorias nuevas de tu oficio.');
}

const extra = [];
if (lejos.length) extra.push(`↔️ Más lejos de tu límite: ${lejos.map((c) => `${esc(c.puesto)} (${esc(c.municipio)}, ${c.km} km)`).join('; ')}`);
if (silenciadas.length) extra.push(`🔕 Sin aviso: ${silenciadas.length} de ${[...new Set(silenciadas.map((c) => c.oficio.replace('_', ' ')))].join(', ')} (en la pestaña)`);
if (oep.length) extra.push(`📅 Próximamente: ${oep.length} oferta(s) de empleo público (${[...new Set(oep.map((o) => esc(o.organismo)))].join(', ')})`);
if (extra.length) partes.push(extra.join('\n'));

const res = (nodo) => { try { return $(nodo).first().json.resultado || {}; } catch (e) { return {}; } };
const boe = res('Guardar BOE'), boja = res('Guardar BOJA');
partes.push(`<i>Leídos ${lectura.anuncios} anuncios de ${lectura.dias_leidos} boletín(es) del BOP` +
  `; nuevos de Sevilla: ${boe.boe_nuevas ?? 0} en el BOE y ${boja.boja_nuevas ?? 0} en el BOJA.</i>`);
const avisos = [...lectura.avisos];
try { const e = $('Leer BOJA').first().json.error; if (e) avisos.push(e); } catch (e) { /* sin BOJA */ }
if (avisos.length) partes.push('⚠️ ' + avisos.map(esc).join('\n⚠️ '));

return [{ json: { mensaje: partes.join('\n\n') } }];
