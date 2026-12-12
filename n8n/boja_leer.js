// n8n · Nodo Code "Leer BOJA" ("Run Once for All Items", JavaScript)
// Entrada: feed Atom del BOJA (nodo HTTP "Feed BOJA", campo `data`): trae el sumario de los ~5 últimos boletines.
// Utilidades en comun_convocatorias.js (se antepone a este código).
// Se queda con:
//   · 5.2 Otros anuncios oficiales y 2.2 Oposiciones: anuncios de ayuntamientos de la provincia de Sevilla.
//   · 2.2 Oposiciones de la Junta/organismos andaluces que sean de oficio (valen para toda Andalucía).
// Salida: UN item { boja: [...] } para la función SQL guardar_boja().

const xml = String($input.first().json.data || '');
if (!xml.includes('<feed')) return [{ json: { boja: [], error: 'El BOJA no respondió; se mirará en la próxima ejecución' } }];
const MES = { enero: 1, febrero: 2, marzo: 3, abril: 4, mayo: 5, junio: 6, julio: 7, agosto: 8, septiembre: 9, octubre: 10, noviembre: 11, diciembre: 12 };

const tipoBoja = (t) => {
  if (/correcci[oó]n de errores|se modifica|rectifica|se anula|dejan sin efecto/i.test(t)) return 'correccion';
  if (/lista provisional/i.test(t)) return 'lista_provisional';
  if (/lista definitiva|composici[oó]n del tribunal|fecha de (comienzo|celebraci[oó]n)/i.test(t)) return 'lista_definitiva';
  if (/se nombra|nombramiento|aprobad[oa]s|resultado|se ofertan vacantes/i.test(t)) return 'resultado';
  if (/oferta de empleo p[uú]blico/i.test(t)) return 'oep';
  if (/(bases|convoca)/i.test(t) && ES_EMPLEO.test(t)) return 'bases';
  return 'otro';
};

const boja = [];
const vistos = new Set();
for (const e of xml.split('<entry>').slice(1)) {
  const tituloBoletin = deHtml((e.match(/<title>([\s\S]*?)<\/title>/) || [])[1]);
  const mf = tituloBoletin.match(/de (\d{1,2}) de ([a-z]+) de (\d{4})/i);
  if (!mf || !MES[mf[2].toLowerCase()]) continue;
  const fecha = `${mf[3]}-${String(MES[mf[2].toLowerCase()]).padStart(2, '0')}-${mf[1].padStart(2, '0')}`;
  const contenido = (e.match(/<content[^>]*>([\s\S]*)<\/content>/) || [])[1] || '';

  let seccion = '', organo = '';
  const rx = /<p><strong>([^<]+)<\/strong><\/p>|<p>([^<]+)<\/p>|<li>([\s\S]*?)<\/li>/g;
  let m;
  while ((m = rx.exec(contenido))) {
    if (m[1]) { seccion = deHtml(m[1]); continue; }
    if (m[2]) { organo = deHtml(m[2]); continue; }
    const li = m[3];
    const enlace = (li.match(/href="([^"]+\/boja\/(\d{4})\/(\d+)\/(\d+)\.html)"/) || []);
    if (!enlace[1]) continue;
    const id = `BOJA-${enlace[2]}-${enlace[3]}-${enlace[4]}`;
    if (vistos.has(id)) continue;
    vistos.add(id);
    const sec = (seccion.match(/^(\d\.\d)/) || [])[1];
    if (sec !== '2.2' && sec !== '5.2') continue;

    const titulo = deHtml((li.match(/<a [^>]*>([\s\S]*?)<\/a>/) || [])[1]);
    const ayto = (titulo.match(/del (?:Excmo\.\s+)?Ayuntamiento de ([^,(]+?)(?:,| \(|$)/i) || [])[1];
    const mun = ayto ? municipioDe(ayto) : null;
    const tipo = tipoBoja(titulo);
    const palabra = contiene(titulo, cfg.conv_palabras_oficio || []);
    const excluida = contiene(titulo, cfg.conv_palabras_excluir || []);
    const deLaJunta = sec === '2.2' && !ayto && !/Universidad/i.test(organo);

    if (!mun && !(deLaJunta && palabra)) continue;      // otro sitio de Andalucía: no interesa

    const relevante = Boolean(['bases', 'nuevo_plazo'].includes(tipo) && palabra && !excluida && !esPromocionInterna(titulo));
    const vinculo = vinculoDe(titulo) || (/plazas?\b/i.test(titulo) ? 'plaza_fija' : null);
    boja.push({
      id, fecha, titulo, seccion: sec,
      organismo: ayto ? `Ayuntamiento de ${ayto}` : organo,
      municipio: mun ? mun.nombre : null,
      tipo, relevante,
      motivo_filtro: `tipo: ${tipo}` + (excluida ? `; excluida por "${excluida}"` : palabra ? `; palabra: ${palabra}` : ''),
      url: enlace[1].replace(/^http:/, 'https:'),
      url_pdf: ((li.match(/href="([^"]+\.pdf)"/) || [])[1] || '').replace(/^http:/, 'https:') || null,
      puesto: puestoDe(titulo), oficio: oficioDe(titulo), vinculo, num_plazas: numPlazas(titulo),
    });
  }
}

return [{ json: { boja } }];
