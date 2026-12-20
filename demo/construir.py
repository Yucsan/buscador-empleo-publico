"""Monta la demo estática en demo/_site a partir de la interfaz real (no la modifica).

Uso:  python demo/construir.py
Ver:  python -m http.server 8000 -d demo/_site
"""
import shutil
from pathlib import Path

DEMO = Path(__file__).parent
RAIZ = DEMO.parent
SITIO = DEMO / "_site"
REPO = "https://github.com/Yucsan/buscador-empleo-publico"

BANDA = f"""<div style="padding:10px 24px;background:#3b2f0b;color:#ffe8a3;font-size:14px;line-height:1.5">
  <b>Demo simulada</b> con anuncios de boletines oficiales a 20 de diciembre de 2026 y estados de ejemplo.
  Tus cambios se quedan en este navegador; aquí no se ejecutan n8n, la base de datos ni la IA.
  <a href="flujo-n8n.png" style="color:inherit">Ver el flujo de n8n</a> ·
  <a href="{REPO}" style="color:inherit">Código en GitHub</a> ·
  <button id="reiniciar-demo" type="button">Reiniciar demo</button>
</div>"""


def sustituir(texto, viejo, nuevo):
    if viejo not in texto:
        raise SystemExit(f"index.html ha cambiado: no encuentro {viejo!r}")
    return texto.replace(viejo, nuevo)


shutil.rmtree(SITIO, ignore_errors=True)
shutil.copytree(RAIZ / "interfaz" / "static", SITIO / "static")
html = (SITIO / "static" / "index.html").read_text(encoding="utf-8")
(SITIO / "static" / "index.html").unlink()
html = sustituir(html, 'href="/static/', 'href="static/')
html = sustituir(html, '<script src="/static/app.js"></script>',
                 '<script src="demo-api.js"></script>\n  <script src="static/app.js"></script>')
html = sustituir(html, "<body>", "<body>\n  " + BANDA)
html = sustituir(html, "<title>Buscador de trabajo</title>", "<title>Buscador de trabajo (demo)</title>")
(SITIO / "index.html").write_text(html, encoding="utf-8")
for f in ("demo-api.js", "convocatorias.json", "config.json"):
    shutil.copy(DEMO / f, SITIO / f)
shutil.copy(RAIZ / "docs" / "capturas" / "flujo-n8n.png", SITIO / "flujo-n8n.png")
print("Demo montada en", SITIO)
