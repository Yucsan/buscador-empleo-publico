# Demo simulada

La interfaz real (`interfaz/static/`) con datos de ejemplo en lugar de la API: se publica en
https://yucsan.github.io/buscador-empleo-publico/ con GitHub Actions.

```bash
python demo/construir.py
python -m http.server 8000 -d demo/_site
```
