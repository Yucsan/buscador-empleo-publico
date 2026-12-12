// n8n · Nodo Code "Leer BOE" ("Run Once for All Items", JavaScript)
// Entrada: XML de cada anuncio del BOE de Administración Local de la provincia de Sevilla
//          (nodo HTTP "Texto BOE", campo `data`). Los items sin XML válido se ignoran.
// Utilidades en comun_convocatorias.js (se antepone a este código).
// Salida: UN item { boe: [...] } para la función SQL guardar_boe().
//
// Un anuncio típico:
//   "En el «Boletín Oficial de la Provincia de Sevilla» número 206, de 23 de octubre de 2026, se han publicado
//    las bases que han de regir la convocatoria para proveer: Una plaza de Oficial Primera Mantenimiento de la
//    plantilla de personal laboral fijo, por el sistema de oposición, en turno libre. […] El plazo de presentación
//    de solicitudes será de veinte días hábiles a contar desde el siguiente al de la publicación de esta
//    resolución en el «Boletín Oficial del Estado»."

const MES = { enero: 1, febrero: 2, marzo: 3, abril: 4, mayo: 5, junio: 6, julio: 7, agosto: 8, septiembre: 9, octubre: 10, noviembre: 11, diciembre: 12 };
const NUM = { ...NUMEROS, catorce: 14, dieciséis: 16, treinta: 30 };
const aNum = (w) => (/^\d+$/.test(w) ? +w : NUM[String(w).toLowerCase()] ?? null);
const xmlCampo = (x, tag) => deHtml((x.match(new RegExp(`<${tag}[^>]*>([\\s\\S]*?)</${tag}>`)) || [])[1]);

const boe = [];
for (const item of $input.all()) {
  const x = String(item.json.data || '');
  const id = xmlCampo(x, 'identificador');
  if (!/^BOE-A-\d{4}-\d+$/.test(id)) continue;
  const f = xmlCampo(x, 'fecha_publicacion');                        // AAAAMMDD
  const fecha = `${f.slice(0, 4)}-${f.slice(4, 6)}-${f.slice(6, 8)}`;
  const titulo = xmlCampo(x, 'titulo');
  const texto = deHtml((x.match(/<texto>([\s\S]*?)<\/texto>/) || [])[1]);

  // Organismo y municipio: "…, del Ayuntamiento de El Viso del Alcor (Sevilla), referente a…"
  const org = (titulo.match(/, (?:del|de la) (.+?) \(Sevilla\)/) || [])[1] || '';
  const organismo = org || 'Provincia de Sevilla';
  const munTxt = (org.match(/^Ayuntamiento de (.+)$/) || [])[1] || (/Diputaci[oó]n/i.test(org) ? 'Sevilla' : org);
  const mun = municipioDe(munTxt);

  // Fecha del BOP con las bases (para enlazar con lo que ya vimos en el BOP)
  const mb = texto.match(/Provincia de Sevilla[»"]?,? n[uú]mero \d+,? de (\d{1,2}) de ([a-z]+) de (\d{4})/i);
  const bop_fecha = mb && MES[mb[2].toLowerCase()]
    ? `${mb[3]}-${String(MES[mb[2].toLowerCase()]).padStart(2, '0')}-${mb[1].padStart(2, '0')}` : null;

  // Plazo
  const mp = texto.match(/plazo de presentaci[oó]n de (?:solicitudes|instancias) ser[aá] de (\w+) d[ií]as (h[aá]biles|naturales)/i);
  const plazo_dias = mp ? aNum(mp[1]) : null;
  const tipo_dias = mp ? (/natural/i.test(mp[2]) ? 'naturales' : 'habiles') : null;

  // Tipo: el BOE de Administración Local casi siempre abre plazo; lo demás son modificaciones/ampliaciones
  const abrePlazo = /se han publicado las bases/i.test(texto) && plazo_dias;
  const tipo = abrePlazo ? 'convocatoria_boe' : /ampl[ií]a|modifica|rectifica|correcci/i.test(titulo + texto.slice(0, 300)) ? 'correccion' : 'otro';

  // Plazas: lo que va entre "para proveer…:" y "Se ha publicado / Dichas bases / El plazo"
  const plazas = [];
  const lista = (texto.match(/para proveer[^:]*:\s*(.+?)\s*(?:Se ha publicado|Dichas bases|El plazo|Los sucesivos)/i) || [])[1] || '';
  const trozos = lista.split(/(?<=\.)\s+(?=(?:\d+|Una?|Dos|Tres|Cuatro|Cinco|Seis|Siete|Ocho|Nueve|Diez|Once|Doce|Quince|Veinte) (?:plazas?|puestos?)\b)/i);
  trozos.forEach((t, i) => {
    const m = t.match(/^(\w+) (?:plazas?|puestos?) de (.+?)(?:, pertenecientes?| de la plantilla| del cuerpo|, por el sistema|, mediante|\.|$)/i);
    if (!m) return;
    const puesto = limpiar(m[2]);
    const sistema = /concurso[\s-]+oposici[oó]n/i.test(t) ? 'concurso-oposicion'
      : /sistema de oposici[oó]n/i.test(t) ? 'oposicion' : /sistema de concurso/i.test(t) ? 'concurso' : null;
    const interna = /promoci[oó]n interna/i.test(t) && !/turno libre/i.test(t);
    const excluida = contiene(puesto, cfg.conv_palabras_excluir || []);
    const palabra = contiene(puesto, cfg.conv_palabras_oficio || []);
    const relevante = Boolean(abrePlazo && palabra && !interna && !excluida);
    plazas.push({
      n: i + 1, puesto, num: aNum(m[1].toLowerCase()), oficio: oficioDe(puesto), sistema, relevante,
      motivo: interna ? 'promoción interna' : excluida ? `excluida por "${excluida}"` : palabra ? `palabra: ${palabra}` : 'no es de oficio',
    });
  });

  const relevante = plazas.some((p) => p.relevante);
  boe.push({
    id, fecha, titulo, organismo, municipio: mun ? mun.nombre : null,
    url: `https://www.boe.es/diario_boe/txt.php?id=${id}`, texto, tipo, relevante,
    motivo_filtro: `tipo: ${tipo}; ` + (plazas.map((p) => `${p.puesto}: ${p.motivo}`).join('; ') || 'sin plazas'),
    bop_fecha, plazo_dias, tipo_dias, plazas,
  });
}

return [{ json: { boe } }];
