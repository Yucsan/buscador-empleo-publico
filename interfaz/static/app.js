// Interfaz local del buscador de trabajo (sin dependencias).

const $ = (sel, raiz = document) => raiz.querySelector(sel);
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

const ESTADO = {
  nueva: 'Nueva', interesa: 'Me interesa', esperando_boe: 'Esperando BOE', presentada: 'Presentada',
  admitida: 'Admitida', excluida: 'Excluida', examen: 'Examen', en_bolsa: 'En la bolsa', aprobada: 'Aprobada',
  contratada: 'Contratada', no_superada: 'No superada', descartada: 'Descartada', plazo_cerrado: 'Plazo cerrado',
};
const SIGO = new Set(['presentada', 'admitida', 'excluida', 'examen', 'en_bolsa', 'aprobada', 'contratada', 'no_superada']);
const VINCULO = { bolsa_temporal: 'Bolsa temporal', plaza_fija: 'Plaza fija', interinidad: 'Interinidad', programa_social: 'Programa social' };
const SISTEMA = { concurso: 'Concurso de méritos', oposicion: 'Oposición', 'concurso-oposicion': 'Concurso-oposición' };
const OFICIO = { limpieza: 'Limpieza', peon: 'Peón', conserje: 'Conserje', mantenimiento: 'Mantenimiento',
  jardineria: 'Jardinería', ayuda_domicilio: 'Ayuda a domicilio', otro: 'Otro' };
const TIPO_PUB = { bases: 'Bases', nuevo_plazo: 'Nuevo plazo', convocatoria_boe: 'Anuncio BOE', oep: 'OEP',
  lista_provisional: 'Lista provisional', lista_definitiva: 'Lista definitiva', resultado: 'Resultado',
  correccion: 'Corrección', otro: 'Anuncio' };

const MESES = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
const fecha = (iso) => { if (!iso) return ''; const [a, m, d] = iso.slice(0, 10).split('-'); return `${+d} ${MESES[m - 1]} ${a}`; };
const euros = (n) => Number(n).toFixed(2).replace('.', ',').replace(',00', '');

let datos = null;
let cfg = {};

function aviso(texto) {
  const el = $('#aviso');
  el.textContent = texto;
  el.hidden = false;
  clearTimeout(aviso.t);
  aviso.t = setTimeout(() => { el.hidden = true; }, 2200);
}

async function api(url, opciones = {}) {
  const r = await fetch(url, { headers: { 'Content-Type': 'application/json' }, ...opciones });
  if (!r.ok) {
    let msg = r.statusText;
    try { msg = (await r.json()).detail || msg; } catch (e) { /* sin cuerpo */ }
    throw new Error(msg);
  }
  return r.json();
}

// ─── Pestañas ───
document.querySelectorAll('nav button').forEach((b) => b.addEventListener('click', () => {
  document.querySelectorAll('nav button').forEach((x) => x.setAttribute('aria-selected', x === b));
  document.querySelectorAll('.tab').forEach((t) => { t.hidden = t.id !== 'tab-' + b.dataset.tab; });
  location.hash = b.dataset.tab;
}));
if (location.hash) document.querySelector(`nav button[data-tab="${location.hash.slice(1)}"]`)?.click();

// ─── Convocatorias ───
const kmMax = (c) => (c.vinculo === 'plaza_fija' ? cfg.conv_km_max_fija : cfg.conv_km_max_temporal);
const dentro = (c) => c.km == null || kmMax(c) == null || c.km <= kmMax(c);

function grupoDe(c) {
  if (SIGO.has(c.estado)) return 'sigo';
  if (c.estado === 'plazo_cerrado' || c.estado === 'descartada') return 'cerradas';
  if (c.estado === 'esperando_boe') return 'boe';
  return c.plazo_fin ? 'abiertas' : 'sin_plazo';
}

const GRUPOS = [
  ['abiertas', 'Plazo abierto', 'Ordenadas por fecha de cierre'],
  ['boe', 'Esperando al BOE', 'El plazo empieza cuando salgan en el BOE'],
  ['sin_plazo', 'Sin plazo calculado', 'Mira las bases para saber hasta cuándo'],
  ['sigo', 'Las que sigo', 'Presentadas, en examen, en bolsa…'],
  ['cerradas', 'Cerradas y descartadas', ''],
];

function badgePlazo(c) {
  if (c.estado === 'esperando_boe') {
    return `<span class="dias gris">${c.plazo_dias || 20} días hábiles desde el BOE</span>`;
  }
  if (!c.plazo_fin) return '<span class="dias gris">Sin plazo</span>';
  const q = c.habiles_restantes;
  if (q == null) return `<span class="dias gris">Cerró el ${fecha(c.plazo_fin)}</span>`;
  const color = q <= 3 ? 'rojo' : q <= 7 ? 'ambar' : 'verde';
  return `<span class="dias ${color}">${q === 1 ? 'Último día hábil' : `Quedan ${q} días hábiles`}</span>
    <div class="tenue">hasta el ${fecha(c.plazo_fin)} (aprox.)</div>`;
}

function tarjeta(c) {
  const plazas = c.num_plazas > 1 ? ` · ${c.num_plazas} plazas` : '';
  const lugar = [c.municipio || c.organismo,
    c.km != null ? `${c.km} km` : null,
    c.minutos != null ? `${c.minutos} min en coche` : null,
    c.km != null && cfg.conv_eur_km ? `≈${Math.round(c.km * 2 * cfg.conv_eur_km)} €/día ida y vuelta` : null,
  ].filter(Boolean).join(' · ');

  const chips = [OFICIO[c.oficio], VINCULO[c.vinculo], SISTEMA[c.sistema],
    c.examen === true ? 'Con examen' : c.examen === false ? 'Sin examen' : null]
    .filter(Boolean).map((t) => `<span class="chip">${esc(t)}</span>`);
  if (!dentro(c)) chips.push(`<span class="chip aviso">Más lejos de tu límite (${kmMax(c)} km)</span>`);
  if ((cfg.conv_oficios_sin_aviso || []).includes(c.oficio)) chips.push('<span class="chip">Sin aviso en Telegram</span>');

  const ia = [c.titulacion, c.tasa == null ? null : Number(c.tasa) ? `tasa ${euros(c.tasa)} €` : 'sin tasa',
    c.empadronamiento === true ? 'exige empadronamiento' : c.empadronamiento === false ? 'no pide empadronamiento' : null]
    .filter(Boolean).join(' · ');
  const lineasIa = [];
  if (ia) lineasIa.push(esc(ia));
  if (c.requisitos) lineasIa.push('Requisitos: ' + esc(c.requisitos));
  if (c.presentacion) lineasIa.push('Se presenta en: ' + esc(c.presentacion));
  const bloqueIa = lineasIa.length
    ? `<div class="ia">${lineasIa.join('<br>')}${c.extraido_por === 'ollama' ? ' <small>(leído por IA, orientativo: manda el PDF)</small>' : ''}</div>` : '';

  const bases = c.publicaciones.find((p) => p.url_pdf) || c.publicaciones[0];
  const enlaces = [];
  if (bases?.url_pdf) enlaces.push(`<a href="${esc(bases.url_pdf)}" target="_blank" rel="noopener">Bases (PDF)</a>`);
  else if (bases?.url) enlaces.push(`<a href="${esc(bases.url)}" target="_blank" rel="noopener">Anuncio</a>`);
  if (c.url_sede) enlaces.push(`<a href="${esc(c.url_sede)}" target="_blank" rel="noopener">Sede electrónica</a>`);

  const pubs = c.publicaciones.map((p) => `<li>${fecha(p.fecha)} · <b>${p.boletin}</b> · ${esc(TIPO_PUB[p.tipo] || p.tipo)}:
      ${p.url ? `<a href="${esc(p.url)}" target="_blank" rel="noopener">${esc(p.titulo)}</a>` : esc(p.titulo)}</li>`).join('');

  const opciones = datos.estados.map((e) => `<option value="${e}"${e === c.estado ? ' selected' : ''}>${ESTADO[e]}</option>`).join('');

  const interesa = c.estado === 'interesa';
  return `<article class="tarjeta${dentro(c) ? '' : ' lejos'}${interesa ? ' interesa' : ''}" data-id="${c.id}">
    <div>
      ${interesa ? '<span class="marca-interesa">★ Me interesa</span>' : ''}
      <h3>${esc(c.puesto)}${plazas}</h3>
      <div class="lugar">${esc(lugar)}</div>
    </div>
    <div class="plazo">${badgePlazo(c)}</div>
    <div class="cuerpo">
      <div class="chips">${chips.join('')}</div>
      ${bloqueIa}
      ${enlaces.length ? `<div class="enlaces">${enlaces.join('')}</div>` : ''}
      ${pubs ? `<details><summary>Publicaciones en boletines (${c.publicaciones.length})</summary><ol>${pubs}</ol></details>` : ''}
    </div>
    <div class="acciones">
      <label class="tenue">Estado <select class="estado" aria-label="Estado">${opciones}</select></label>
      <textarea class="notas" placeholder="Tus notas (se guardan al salir del cuadro)" aria-label="Notas">${esc(c.notas || '')}</textarea>
    </div>
  </article>`;
}

function pintarConvocatorias() {
  const texto = $('#f-texto').value.trim().toLowerCase();
  const oficio = $('#f-oficio').value;
  const soloCerca = $('#f-km').checked;
  const verCerradas = $('#f-cerradas').checked;

  const visibles = datos.convocatorias.filter((c) =>
    (!texto || `${c.puesto} ${c.municipio || ''} ${c.organismo}`.toLowerCase().includes(texto))
    && (!oficio || c.oficio === oficio)
    && (!soloCerca || dentro(c) || SIGO.has(c.estado)));

  const fuera = datos.convocatorias.filter((c) => !dentro(c) && !SIGO.has(c.estado) && grupoDe(c) !== 'cerradas').length;
  let html = '';
  for (const [clave, titulo, ayuda] of GRUPOS) {
    if (clave === 'cerradas' && !verCerradas) continue;
    const lista = visibles.filter((c) => grupoDe(c) === clave);
    if (!lista.length && clave !== 'abiertas') continue;
    html += `<h2 class="grupo">${titulo} <span>(${lista.length})${ayuda ? ' · ' + ayuda : ''}</span></h2>`;
    html += lista.length ? lista.map(tarjeta).join('') : '<p class="grupo-vacio">Ahora mismo no hay ninguna.</p>';
  }
  if (soloCerca && fuera) html += `<p class="tenue">Hay ${fuera} más lejos de tu límite de km: quita el filtro para verlas.</p>`;

  if (datos.oep.length && !texto && !oficio) {
    html += `<h2 class="grupo">Próximamente <span>· Ofertas de empleo público: plazas que se convocarán más adelante</span></h2>`;
    html += datos.oep.slice(0, 8).map((o) => `<div class="oep">${fecha(o.fecha)} · <b>${esc(o.municipio || o.organismo || '')}</b> ·
      ${o.url ? `<a href="${esc(o.url)}" target="_blank" rel="noopener">${esc(o.titulo)}</a>` : esc(o.titulo)}</div>`).join('');
  }
  $('#listas').innerHTML = html;
}

async function cargarConvocatorias() {
  datos = await api('/api/convocatorias');
  const oficios = [...new Set(datos.convocatorias.map((c) => c.oficio))];
  $('#f-oficio').innerHTML = '<option value="">Todos los oficios</option>' +
    oficios.map((o) => `<option value="${o}">${OFICIO[o] || o}</option>`).join('');
  $('#lectura').textContent = 'Último boletín leído: ' +
    datos.lectura.map((l) => `${l.boletin} ${fecha(l.ultima)}`).join(' · ');
  pintarConvocatorias();
}

['#f-texto', '#f-oficio', '#f-km', '#f-cerradas'].forEach((s) => $(s).addEventListener('input', pintarConvocatorias));

$('#listas').addEventListener('change', async (ev) => {
  if (!ev.target.matches('select.estado')) return;
  const id = ev.target.closest('.tarjeta').dataset.id;
  try {
    await api(`/api/convocatorias/${id}`, { method: 'PATCH', body: JSON.stringify({ estado: ev.target.value }) });
    datos.convocatorias.find((c) => c.id == id).estado = ev.target.value;
    aviso('Estado guardado');
    pintarConvocatorias();
  } catch (e) { aviso('No se pudo guardar: ' + e.message); }
});

$('#listas').addEventListener('focusout', async (ev) => {
  if (!ev.target.matches('textarea.notas')) return;
  const id = ev.target.closest('.tarjeta').dataset.id;
  const c = datos.convocatorias.find((x) => x.id == id);
  if ((c.notas || '') === ev.target.value) return;
  try {
    await api(`/api/convocatorias/${id}`, { method: 'PATCH', body: JSON.stringify({ notas: ev.target.value }) });
    c.notas = ev.target.value;
    aviso('Notas guardadas');
  } catch (e) { aviso('No se pudo guardar: ' + e.message); }
});

// ─── Configuración ───
const NOTAS_CFG = {
  conv_hora_resumen: 'La hora real del resumen está fijada en el flujo de n8n (lunes a viernes 9:30); cambiar este valor todavía no la mueve.',
  conv_ollama_url: 'Dirección vista desde Docker; normalmente no hay que tocarla.',
  conv_oficios_sin_aviso: 'Usa los nombres internos: limpieza, peon, conserje, mantenimiento, jardineria, ayuda_domicilio.',
};

function editor(fila) {
  const v = fila.valor;
  if (typeof v === 'boolean') return `<label><input type="checkbox" class="valor" ${v ? 'checked' : ''}> Sí</label>`;
  if (typeof v === 'number') return `<input type="number" class="valor" step="any" value="${v}">`;
  if (Array.isArray(v)) return `<textarea class="valor" placeholder="Uno por línea">${esc(v.join('\n'))}</textarea>`;
  return `<input type="text" class="valor" value="${esc(v)}">`;
}

function leerEditor(fila, el) {
  const v = fila.valor;
  const input = $('.valor', el);
  if (typeof v === 'boolean') return input.checked;
  if (typeof v === 'number') return Number(input.value);
  if (Array.isArray(v)) {
    const lineas = input.value.split('\n').map((s) => s.trim()).filter(Boolean);
    return v.every((x) => typeof x === 'number') && lineas.every((s) => !isNaN(s)) ? lineas.map(Number) : lineas;
  }
  return input.value;
}

async function cargarConfig() {
  const filas = await api('/api/config');
  cfg = Object.fromEntries(filas.map((f) => [f.clave, f.valor]));
  const grupos = [['Convocatorias públicas', filas.filter((f) => f.clave.startsWith('conv_'))],
    ['LinkedIn y ofertas', filas.filter((f) => !f.clave.startsWith('conv_'))]];
  $('#config').innerHTML = grupos.map(([titulo, lista]) => `<div class="cfg-grupo"><h2 class="grupo">${titulo}</h2>
    ${lista.map((f) => `<div class="cfg-fila" data-clave="${esc(f.clave)}">
      <div><div class="nombre">${esc((f.descripcion || f.clave).replace(/^Convocatorias: (.)/, (m, l) => l.toUpperCase()))}</div>
           <div class="clave">${esc(f.clave)}</div></div>
      <button class="guardar" disabled>Guardar</button>
      <div class="editor">${editor(f)}</div>
      ${NOTAS_CFG[f.clave] ? `<div class="nota">${esc(NOTAS_CFG[f.clave])}</div>` : ''}
    </div>`).join('')}</div>`).join('');

  document.querySelectorAll('.cfg-fila').forEach((el) => {
    const fila = filas.find((f) => f.clave === el.dataset.clave);
    const boton = $('button', el);
    $('.valor', el).addEventListener('input', () => { boton.disabled = false; });
    boton.addEventListener('click', async () => {
      try {
        const r = await api(`/api/config/${encodeURIComponent(fila.clave)}`,
          { method: 'PUT', body: JSON.stringify({ valor: leerEditor(fila, el) }) });
        fila.valor = r.valor;
        cfg[fila.clave] = r.valor;
        boton.disabled = true;
        aviso('Guardado');
        if (datos) pintarConvocatorias();
      } catch (e) { aviso('No se pudo guardar: ' + e.message); }
    });
  });
}

(async () => {
  try {
    await cargarConfig();
    await cargarConvocatorias();
  } catch (e) {
    $('#listas').innerHTML = `<div class="vacio">No se pudo leer la base de datos: ${esc(e.message)}.<br>¿Está Docker arrancado?</div>`;
  }
})();
