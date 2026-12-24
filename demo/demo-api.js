// Demo en GitHub Pages: sustituye la API de FastAPI por datos de ejemplo.
// Los cambios se guardan solo en el navegador de quien visita (localStorage).
(() => {
  const CLAVE = 'demo-buscador-v1';
  const real = window.fetch.bind(window);
  const leer = () => { try { return JSON.parse(localStorage.getItem(CLAVE)) || {}; } catch (e) { return {}; } };
  const guardar = (x) => { try { localStorage.setItem(CLAVE, JSON.stringify(x)); } catch (e) { /* modo privado */ } };
  const json = (cuerpo, status = 200) => new Response(JSON.stringify(cuerpo), { status, headers: { 'Content-Type': 'application/json' } });
  const original = async (nombre) => (await real(nombre)).json();

  window.fetch = async (url, opciones = {}) => {
    if (!String(url).startsWith('/api/')) return real(url, opciones);
    const metodo = opciones.method || 'GET';
    const cuerpo = opciones.body ? JSON.parse(opciones.body) : null;
    const [, , recurso, id] = String(url).split('/');
    const cambios = leer();
    cambios.convocatorias ||= {};
    cambios.config ||= {};

    if (recurso === 'convocatorias' && metodo === 'GET') {
      const d = await original('convocatorias.json');
      d.convocatorias.forEach((c) => Object.assign(c, cambios.convocatorias[c.id]));
      return json(d);
    }
    if (recurso === 'config' && metodo === 'GET') {
      const filas = await original('config.json');
      filas.forEach((f) => { if (f.clave in cambios.config) f.valor = cambios.config[f.clave]; });
      return json(filas.filter((f) => f.clave.startsWith('conv_')));
    }
    if (recurso === 'convocatorias' && metodo === 'PATCH') {
      cambios.convocatorias[id] = { ...cambios.convocatorias[id], ...cuerpo };
      guardar(cambios);
      return json({ id: Number(id), ...cambios.convocatorias[id] });
    }
    if (recurso === 'config' && metodo === 'PUT') {
      const clave = decodeURIComponent(id);
      cambios.config[clave] = cuerpo.valor;
      guardar(cambios);
      return json({ clave, valor: cuerpo.valor });
    }
    return json({ detail: 'No disponible en la demo' }, 404);
  };

  document.addEventListener('click', (ev) => {
    if (ev.target.id !== 'reiniciar-demo') return;
    try { localStorage.removeItem(CLAVE); } catch (e) { /* nada */ }
    location.reload();
  });
})();
