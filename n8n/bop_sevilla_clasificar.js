// n8n · Nodo Code "Clasificar" ("Run Once for All Items", JavaScript)
// Entrada: una página por día del BOP de Sevilla (nodo HTTP Request, campo `data` con el HTML).
//          Los días sin boletín (fines de semana, festivos) llegan como 404 y se ignoran.
// Necesita: nodo "Config" con { cfg, municipios } (bop_sevilla.sql). Utilidades en comun_convocatorias.js.
// Salida: UN item { publicaciones: [...], resumen: {...} } para guardarlo todo en una sola consulta.
//
// Diseño y reglas: convocatorias/DISENO.md

const BASE = 'https://bopsevilla.dipusevilla.es';

// ─── Leer las páginas ───
const publicaciones = [];
const avisos = [];
const vistos = new Set();
const porDia = {};                                     // fecha → { total, leidos } (la web pagina de 50 en 50)

for (const item of $input.all()) {
  const html = String(item.json.data || '');
  const cab = html.match(/BOP n[uú]m\. (\d+)(?:\s*<\/strong>)?\s*del (\d\d)\/(\d\d)\/(\d{4})/);
  if (!cab) continue;                                  // 404: ese día no hubo BOP
  const fecha = `${cab[4]}-${cab[3]}-${cab[2]}`;
  porDia[fecha] = porDia[fecha] || { total: 0, leidos: 0 };
  const total = (html.match(/Resultados del \d+ al \d+ de (\d+)/) || [])[1];
  if (total) porDia[fecha].total = +total;

  const bloques = html.split('<li class="elementoListado').slice(1);

  for (const b of bloques) {
    const id = deHtml((b.match(/campo_3">([\s\S]*?)<\/div>/) || [])[1]);
    if (!/^BOP-SE-\d{4}-\d+$/.test(id) || vistos.has(id)) continue;
    vistos.add(id);
    porDia[fecha].leidos++;
    const titulo = deHtml((b.match(/<h3 class="titulo_elemento">([\s\S]*?)<\/h3>/) || [])[1]);
    const organismo = deHtml((b.match(/campo_1">([\s\S]*?)<\/div>\s*<\/div>/) || [])[1]);
    const enlace = (b.match(/href="(\/publica\/buscador-anuncios\/anuncio\/[^"]+)"/) || [])[1];

    const mun = municipioDe(organismo);
    const tipo = tipoDe(titulo);
    const oficio = oficioDe(titulo);
    const vinculo = vinculoDe(titulo);
    const excluida = contiene(titulo, cfg.conv_palabras_excluir || []);
    const palabra = contiene(titulo, cfg.conv_palabras_oficio || []);

    let relevante = false;
    let motivo = `tipo: ${tipo}`;
    if (excluida) motivo += `; excluida por "${excluida}"`;
    else if (esPromocionInterna(titulo)) motivo += '; promoción interna';
    else if (['bases', 'nuevo_plazo'].includes(tipo)) {
      if (vinculo === 'programa_social') {
        relevante = cfg.conv_incluir_programa_social === true;
        motivo += '; programa de exclusión social';
      } else if (palabra) {
        relevante = true;
        motivo += `; palabra: ${palabra}`;
      }
    } else if (tipo === 'oep') {
      motivo += '; OEP (plazas futuras: revisar PDF)';
    }

    const p = {
      id, boletin: 'BOP', fecha, titulo, organismo,
      municipio: mun ? mun.nombre : null,
      seccion: null, tipo,
      url: enlace ? BASE + enlace : null,
      relevante, motivo_filtro: motivo,
      crea_conv: relevante,                // solo las relevantes crean convocatoria
    };
    if (relevante) {
      p.conv = {
        organismo, municipio: p.municipio,
        puesto: puestoDe(titulo),
        oficio: vinculo === 'programa_social' && oficio === 'otro' ? 'peon' : oficio,
        vinculo, num_plazas: numPlazas(titulo),
        plazo_desde: vinculo === 'plaza_fija' ? 'BOE' : 'BOP',
        estado: vinculo === 'plaza_fija' ? 'esperando_boe' : 'nueva',
      };
    }
    publicaciones.push(p);
  }
}

for (const [fecha, d] of Object.entries(porDia)) {
  if (d.total && d.leidos < d.total) avisos.push(`BOP ${fecha}: la página dice ${d.total} anuncios y se han leído ${d.leidos}`);
}

return [{
  json: {
    publicaciones,
    resumen: {
      dias_leidos: Object.keys(porDia).length,
      anuncios: publicaciones.length,
      relevantes: publicaciones.filter((p) => p.relevante).length,
      oep: publicaciones.filter((p) => p.tipo === 'oep').length,
      avisos,
    },
  },
}];
