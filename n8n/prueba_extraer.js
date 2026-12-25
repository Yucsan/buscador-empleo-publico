// Prueba rápida del extractor: node n8n/prueba_extraer.js
const fs = require('fs');
const assert = require('assert');
const correr = (text) => new Function('$input', fs.readFileSync(__dirname + '/extraer_ofertas_linkedin.js', 'utf8'))(
  { all: () => [{ json: { text, subject: 's' } }] });

const reco = correr('Hi Ana,\nAcme is hiring for a Junior Developer role. This is based on your alert for “Developer”.\nJunior Developer\nView job: https://www.linkedin.com/comm/jobs/view/111/');
assert.strictEqual(reco[0].json.titulo, 'Junior Developer');
assert.strictEqual(reco[0].json.empresa, 'Acme');
assert.strictEqual(reco[0].json.alerta, 'Developer');
assert.strictEqual(reco[0].json.ubicacion, '');

const normal = correr('Data Analyst\nAcme\nSevilla (Hybrid)\nView job: https://www.linkedin.com/comm/jobs/view/222/');
assert.strictEqual(normal[0].json.titulo, 'Data Analyst');
assert.strictEqual(normal[0].json.ubicacion, 'Sevilla (Hybrid)');
const otras = correr('See all jobs on LinkedIn: https://www.linkedin.com/comm/jobs/search-results/?a=1\nNew jobs from your other alerts\n<strong class="x">Junior Developer</strong> jobs in Spain\nJava Developer\nAcme\nMadrid\nView job: https://www.linkedin.com/comm/jobs/view/333/');
assert.strictEqual(otras[0].json.titulo, 'Java Developer');
assert.strictEqual(otras[0].json.empresa, 'Acme');
assert.strictEqual(otras[0].json.ubicacion, 'Madrid');
assert.strictEqual(otras[0].json.alerta, 'Junior Developer');
console.log('OK');
