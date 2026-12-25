// Pestaña LinkedIn. Usa $, esc, api, aviso y fecha de app.js.

let li = null;

const ESTADO_OFERTA = { nueva: 'Nueva', aprobada: 'Me interesa', postulada: 'Enviada', entrevista: 'Entrevista',
  rechazada: 'Rechazada', descartada: 'Descartada' };
function tarjetaOferta(o) {
  const lugar = [o.empresa, o.ubicacion, o.fecha_email ? fecha(o.fecha_email) : null,
    o.eval_fecha ? 'enviada al evaluador' : null].filter(Boolean).join(' · ');
  const opciones = li.estados.map((e) => `<option value="${e}"${e === o.estado ? ' selected' : ''}>${ESTADO_OFERTA[e]}</option>`).join('');
  const cuerpo = `<details><summary>${o.descripcion ? 'About the job' : 'Añadir la descripción'}</summary>
      <textarea class="descripcion" rows="10" aria-label="Descripción de la oferta"
        placeholder="Copia el About the job en LinkedIn y pégalo aquí (se guarda al salir del cuadro)">${esc(o.descripcion || '')}</textarea></details>`;
  return `<article class="tarjeta${o.estado === 'aprobada' ? ' interesa' : ''}" data-id="${esc(o.id)}">
    <div><h3>${esc(o.titulo)}</h3><div class="lugar">${esc(lugar)}</div></div>
    <div class="plazo"><a href="${esc(o.url)}" target="_blank" rel="noopener noreferrer">Ver en LinkedIn</a></div>
    <div class="cuerpo">
      ${o.alerta ? `<div class="chips"><span class="chip">${esc(o.alerta)}</span></div>` : ''}
      ${cuerpo}
    </div>
    <div class="acciones">
      <label class="tenue">Estado <select class="estado" aria-label="Estado">${opciones}</select></label>
      <textarea class="notas" placeholder="Tus notas (se guardan al salir del cuadro)" aria-label="Notas">${esc(o.notas || '')}</textarea>
    </div>
  </article>`;
}

// Las ofertas que pasan los filtros de la pantalla
function filtradas() {
  const texto = $('#li-texto').value.trim().toLowerCase();
  const escapar = (p) => p.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  const excluir = $('#li-senior').checked && li.excluidas.length
    ? new RegExp(`(^|[^\\p{L}])(${li.excluidas.map(escapar).join('|')})(?![\\p{L}])`, 'iu') : null;
  return li.ofertas.filter((o) =>
    (!texto || `${o.titulo} ${o.empresa} ${o.ubicacion} ${o.descripcion}`.toLowerCase().includes(texto))
    && (!$('#li-leidas').checked || o.descripcion)
    && ($('#li-descartadas').checked || o.estado !== 'descartada')
    && !(excluir && excluir.test(o.titulo)));
}

// Formato del evaluador de ofertas: cabecera "=== EMPRESA: x ===", línea URL y el texto
function textoEvaluador(ofertas) {
  return ofertas.filter((o) => o.descripcion).map((o) => [
    `=== EMPRESA: ${o.empresa || 'Sin empresa'} ===`, `URL: ${o.url}`, '',
    `Puesto: ${o.titulo}`, o.empresa ? `Empresa: ${o.empresa}` : null, o.ubicacion ? `Ubicación: ${o.ubicacion}` : null, '', o.descripcion,
  ].filter((l) => l !== null).join('\n')).join('\n\n') + '\n';
}

function exportar() {
  const ofertas = filtradas();
  const conTexto = ofertas.filter((o) => o.descripcion).length;
  if (!conTexto) { aviso('No hay ofertas con descripción que exportar'); return; }
  const enlace = document.createElement('a');
  enlace.href = URL.createObjectURL(new Blob([textoEvaluador(ofertas)], { type: 'text/plain;charset=utf-8' }));
  enlace.download = `ofertas_linkedin_${new Date().toLocaleDateString('sv')}.txt`;
  enlace.click();
  URL.revokeObjectURL(enlace.href);
  $('#li-mensaje').textContent = `${conTexto} ofertas exportadas a ${enlace.download} (carpeta Descargas)`
    + (ofertas.length > conTexto ? `; ${ofertas.length - conTexto} sin descripción quedan fuera.` : '.');
}

// Manda las más recientes que aún no se hayan enviado, hasta el máximo configurado
async function evaluar(boton) {
  const nuevas = filtradas().filter((o) => o.descripcion && !o.eval_fecha);
  const lote = nuevas.slice(0, li.eval_max);
  if (!lote.length) { $('#li-mensaje').textContent = 'No hay ofertas nuevas con descripción para evaluar.'; return; }
  boton.disabled = true;
  $('#li-mensaje').textContent = 'Enviando al evaluador…';
  try {
    await api('/api/ofertas/evaluar', { method: 'POST',
      body: JSON.stringify({ ids: lote.map((o) => o.id), texto: textoEvaluador(lote) }) });
    lote.forEach((o) => { o.eval_fecha = new Date().toISOString(); });
    pintarOfertas();
    $('#li-mensaje').textContent = `${lote.length} ofertas enviadas (quedan ${nuevas.length - lote.length} sin enviar).`;
    seguirEvaluacion();
  } catch (e) { $('#li-mensaje').textContent = e.message; }
  boton.disabled = false;
}

// Barra de progreso: pregunta al evaluador cada 3 s mientras esté evaluando
async function seguirEvaluacion() {
  clearTimeout(seguirEvaluacion.t);
  let e = null;
  try { e = (await api('/api/ofertas/evaluacion')).evaluacion; } catch (err) { /* se reintenta al volver a entrar */ }
  const caja = $('#li-progreso');
  caja.hidden = !e;
  if (!e) return;
  $('progress', caja).value = e.porcentaje;
  $('span', caja).textContent = e.estado === 'error' ? `La evaluación falló: ${e.error}` : e.paso;
  if (e.estado === 'en_marcha') seguirEvaluacion.t = setTimeout(seguirEvaluacion, 3000);
}

function pintarOfertas() {
  const visibles = filtradas();
  $('#ofertas').innerHTML = `<h2 class="grupo">Ofertas <span>(${visibles.length} de ${li.ofertas.length})</span></h2>`
    + (visibles.map(tarjetaOferta).join('') || '<p class="grupo-vacio">No hay ofertas con estos filtros.</p>');
}

async function cargarOfertas() {
  li = await api(`/api/ofertas?dias=${$('#li-dias').value}`);
  $('#li-evaluar').hidden = !li.evaluador;
  pintarOfertas();
  if (li.evaluador) seguirEvaluacion();
}

const fallo = (e) => aviso(e.message);
['#li-texto', '#li-senior', '#li-leidas', '#li-descartadas'].forEach((s) => $(s).addEventListener('input', () => li && pintarOfertas()));
$('#li-dias').addEventListener('change', () => cargarOfertas().catch(fallo));
$('#li-evaluar').addEventListener('click', (ev) => li && evaluar(ev.target));
$('#li-exportar').addEventListener('click', () => li && exportar());
$('#li-recargar').addEventListener('click', () => cargarOfertas().catch(fallo));

async function orden(boton, ruta) {
  boton.disabled = true;
  $('#li-mensaje').textContent = 'Un momento…';
  try {
    $('#li-mensaje').textContent = (await api(ruta, { method: 'POST' })).mensaje;
  } catch (e) { $('#li-mensaje').textContent = e.message; }
  boton.disabled = false;
  setTimeout(() => cargarOfertas().catch(fallo), 3000);
}
$('#li-buscar').addEventListener('click', (ev) => orden(ev.target, '/api/ofertas/buscar'));
async function guardarOferta(el, cambio) {
  const id = el.closest('.tarjeta').dataset.id;
  const o = li.ofertas.find((x) => x.id === id);
  const [campo, valor] = Object.entries(cambio)[0];
  if ((o[campo] || '') === valor) return;
  try {
    await api(`/api/ofertas/${encodeURIComponent(id)}`, { method: 'PATCH', body: JSON.stringify(cambio) });
    o[campo] = valor;
    aviso('Guardado');
  } catch (e) { aviso('No se pudo guardar: ' + e.message); }
}
$('#ofertas').addEventListener('change', (ev) => {
  if (ev.target.matches('select.estado')) guardarOferta(ev.target, { estado: ev.target.value });
});
$('#ofertas').addEventListener('focusout', (ev) => {
  if (ev.target.matches('textarea.notas')) guardarOferta(ev.target, { notas: ev.target.value });
  if (ev.target.matches('textarea.descripcion')) guardarOferta(ev.target, { descripcion: ev.target.value.trim() });
});

// La lista se carga al entrar en la pestaña
document.querySelector('nav button[data-tab="linkedin"]').addEventListener('click', () => cargarOfertas().catch(fallo));
if (!$('#tab-linkedin').hidden) cargarOfertas().catch(fallo);
