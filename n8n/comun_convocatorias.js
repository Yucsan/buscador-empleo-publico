// Código común de los nodos Code de convocatorias (BOP, BOE, BOJA).
// generar_workflow_bop.py lo pone DELANTE del código de cada nodo que lo usa: no es un nodo por sí mismo.
// Necesita el nodo "Config" con { cfg, municipios }.

const { cfg, municipios } = $('Config').first().json;

// ─── Utilidades ───
const limpiar = (s) => String(s || '').replace(/\s+/g, ' ').trim();
const norm = (s) => limpiar(s).toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '')
  .replace(/[^a-zñ0-9 ]/g, ' ').replace(/\s+/g, ' ').trim();
const deHtml = (s) => limpiar(String(s || '')
  .replace(/<[^>]+>/g, ' ')
  .replace(/&nbsp;/g, ' ').replace(/&amp;/g, '&').replace(/&quot;/g, '"').replace(/&#39;/g, "'")
  .replace(/&laquo;/g, '«').replace(/&raquo;/g, '»')
  .replace(/&([a-z])(acute|tilde|uml);/gi, (m, l, t) => ({ acute: { a: 'á', e: 'é', i: 'í', o: 'ó', u: 'ú', A: 'Á', E: 'É', I: 'Í', O: 'Ó', U: 'Ú' }, tilde: { n: 'ñ', N: 'Ñ' }, uml: { u: 'ü', U: 'Ü' } }[t.toLowerCase()][l] || m))
  .replace(/&#(\d+);/g, (m, n) => String.fromCharCode(+n)));
const contiene = (texto, palabras) => palabras.find((p) => norm(texto).includes(norm(p)));

// ─── Municipio a partir del organismo ───
// En el BOP el organismo suele ser el municipio ("La Campana"); a veces sin tildes ("Moron de la Frontera").
// Algunos organismos de la capital o de la Diputación se asignan a Sevilla (para km).
const ALIAS_ORGANISMO = {
  'area del empleado publico': 'Sevilla',
  'instituto municipal de deportes': 'Sevilla',
  'gerencia de urbanismo y medio ambiente': 'Sevilla',
  'diputacion provincial de sevilla': 'Sevilla',
};
const porNorm = new Map(municipios.map((m) => [m.nombre_norm, m]));
for (const m of municipios) for (const a of m.alias || []) porNorm.set(norm(a), m);
const municipioDe = (organismo) => {
  const n = norm(organismo);
  if (ALIAS_ORGANISMO[n]) return porNorm.get(norm(ALIAS_ORGANISMO[n]));
  if (porNorm.has(n)) return porNorm.get(n);
  // "Algaba, La" → "La Algaba"
  const coma = n.match(/^(.+) (la|el|los|las)$/);
  if (coma && porNorm.has(`${coma[2]} ${coma[1]}`)) return porNorm.get(`${coma[2]} ${coma[1]}`);
  // Organismos que llevan el municipio dentro: "Mancomunidad … de Écija"
  return municipios.find((m) => m.nombre_norm.length > 5 && n.endsWith(' ' + m.nombre_norm)) || null;
};

// ─── Tipo de publicación según el principio del título ───
const ES_EMPLEO = /(provisi[oó]n|plazas?\b|bolsa|contrataci[oó]n laboral|nombramiento|selecci[oó]n|selectiv|funcionari|personal laboral|interin)/i;
const tipoDe = (t) => {
  if (/^(Correcci[oó]n de errores|Rectificaci[oó]n|Modificaci[oó]n)/i.test(t)) return 'correccion';
  if (/^Lista provisional/i.test(t)) return 'lista_provisional';
  if (/^(Lista definitiva|Elevando a definitiva|Relaci[oó]n definitiva)/i.test(t)
      || /(composici[oó]n del tribunal|fecha de comienzo de las pruebas|fecha de (celebraci[oó]n|realizaci[oó]n) )/i.test(t)) return 'lista_definitiva';
  if (/^(Nombramiento|Relaci[oó]n de (personas )?aprobad|Resultado|Constituci[oó]n de (la )?bolsa|Propuesta de (nombramiento|contrataci[oó]n)|Terminaci[oó]n de la fase)/i.test(t)) return 'resultado';
  if (/^Apertura de (un )?nuevo plazo/i.test(t)) return 'nuevo_plazo';
  if (/^(Oferta de empleo p[uú]blico|Ampliaci[oó]n de la oferta de empleo|Oferta extraordinaria de empleo)/i.test(t)) return 'oep';
  if (/^(Bases|Convocatoria)\b/i.test(t) && ES_EMPLEO.test(t)) return 'bases';
  return 'otro';
};

// ─── Oficio (categoría normalizada) ───
const OFICIOS = [
  ['ayuda_domicilio', /ayuda a domicilio/],
  ['limpieza', /limpi/],
  ['peon', /\bpeon/],
  ['jardineria', /jardin/],
  ['conserje', /conserje|ordenanza(?! fiscal| reguladora| municipal)/],
  ['mantenimiento', /mantenimiento|operari[oa]s?|servicios generales|auxiliar de servicios|oficial .*(obras|servicios)/],
];
const oficioDe = (t) => (OFICIOS.find(([, rx]) => rx.test(norm(t))) || ['otro'])[0];
// Plazas solo para quien ya trabaja en ese ayuntamiento: no te sirven
const esPromocionInterna = (t) => /promoci[oó]n interna/i.test(t) && !/turno libre/i.test(t);

// ─── Datos que se pueden sacar del título ───
const NUMEROS = { una: 1, un: 1, dos: 2, tres: 3, cuatro: 4, cinco: 5, seis: 6, siete: 7, ocho: 8, nueve: 9, diez: 10, once: 11, doce: 12, quince: 15, veinte: 20 };
const numPlazas = (t) => {
  const m = t.match(/\b(\d+|una|dos|tres|cuatro|cinco|seis|siete|ocho|nueve|diez|once|doce|quince|veinte|[a-záéíóú]+(?:\s+y\s+[a-záéíóú]+)?)\s+plazas?\b/i);
  if (!m) return null;
  const w = m[1].toLowerCase();
  return /^\d+$/.test(w) ? +w : (NUMEROS[w] ?? null);
};
const vinculoDe = (t) => {
  if (/Prevenci[oó]n de la Exclusi[oó]n Social/i.test(t)) return 'programa_social';
  if (/plazas?\b.*vacantes? en la plantilla|\(OEP/i.test(t)) return 'plaza_fija';   // "plaza … y creación de bolsa" sigue siendo fija
  if (/bolsa|contrataci[oó]n laboral temporal/i.test(t)) return 'bolsa_temporal';
  if (/interin/i.test(t)) return 'interinidad';
  return null;
};
const puestoDe = (t) => {
  const pats = [
    /categor[ií]a de (.+?)(?:\s*\(|, | para (?:la|el) | de (?:este|esta) |$)/i,
    /plazas? de ([^,(]+?)(?:\s*\(|, vacantes?| vacantes?|,|$)/i,
    /bolsa de (?:trabajo|empleo)(?: extraordinaria)? para (?:la (?:contrataci[oó]n laboral temporal|prestaci[oó]n) (?:de|del) |el nombramiento [^,]*? de )?(.+?)(?:\s*\(|$)/i,
  ];
  for (const rx of pats) { const m = t.match(rx); if (m) return limpiar(m[1]).replace(/^(un|una|el|la)\s+/i, ''); }
  return limpiar(t).slice(0, 120);
};
