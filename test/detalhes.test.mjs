import {test} from 'node:test';
import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {initialState, apply, rollover, carryOps, taskDetails, detailsKey, detailsCarryOps, DETAILS_MAX} from '../public/model.js';
import {spaceTool} from '../mcp-espaco.mjs';
import {validate} from '../validacao.mjs';

// Wednesday, 4 November 2026.
const HOJE = '2026-11-04';
let n = 0;
const novoId = () => `d${++n}`;
const run = (s, ops) => ops.forEach(op => apply(s, op));
function estado() {
  const s = initialState(['Pessoal', 'Trabalho']);
  run(s, [
    {collection: 'tasks', id: 'a', patch: {text: 'Revisar proposta', section: 's1', date: HOJE, time: '', done: false, repeat: ''}},
    {collection: 'details', id: 'a', patch: {body: '## Contexto\n- Prazo: sexta'}},
    {collection: 'tasks', id: 'b', patch: {text: 'Sem detalhes', section: 's0', date: HOJE, time: '', done: false, repeat: ''}},
    {collection: 'tasks', id: 'ontem', patch: {text: 'Ficou de ontem', section: 's0', date: '2026-11-03', time: '', done: false, repeat: ''}},
    {collection: 'details', id: 'ontem', patch: {body: 'link: https://exemplo.com'}},
    // Every weekday.
    {collection: 'repeats', id: 'treino', patch: {text: 'Treino', section: 's0', time: '07:00', end: '08:00', days: '12345', monthDay: 0}},
    {collection: 'details', id: 'rep-treino', patch: {body: '- [ ] Agachamento\n- [ ] Supino'}},
  ]);
  run(s, rollover(s, HOJE));
  return s;
}
// Runs a tool and applies what it wrote, as the server would after validating it.
function roda(s, name, args = {}) {
  const r = spaceTool(s, name, args, HOJE, novoId, 'robo');
  for (const op of r.ops) { assert.ok(validate(JSON.parse(JSON.stringify({opId: 'x', ...op}))), JSON.stringify(op)); apply(s, op); }
  return r;
}

// ---------- Modelo ----------

test('detalhes: da origem da tarefa, e os de uma repetição valem para todas as ocorrências', () => {
  const s = estado();
  assert.equal(taskDetails(s, s.tasks.a).body, '## Contexto\n- Prazo: sexta');
  assert.equal(taskDetails(s, s.tasks.b), null, 'são opcionais');
  const occ = s.tasks[`r-treino-${HOJE}`];
  assert.equal(detailsKey(occ), 'rep-treino');
  assert.match(taskDetails(s, occ).body, /Agachamento/);
  // A copy carried to today keeps the details of the task it came from.
  run(s, carryOps([s.tasks.ontem], HOJE));
  assert.equal(taskDetails(s, s.tasks[`c-ontem-${HOJE}`]).body, 'link: https://exemplo.com');
  // Emptied, they are gone.
  apply(s, {collection: 'details', id: 'a', patch: {body: ''}});
  assert.equal(taskDetails(s, s.tasks.a), null);
});

test('detalhes: copiados para o novo dono só quando ele não tem os seus', () => {
  const s = estado();
  assert.deepEqual(detailsCarryOps(s, 'rep-treino', 'x'), [{collection: 'details', id: 'x', patch: {body: '- [ ] Agachamento\n- [ ] Supino'}}]);
  assert.deepEqual(detailsCarryOps(s, 'rep-treino', 'a'), [], 'o novo dono já tem detalhes');
  assert.deepEqual(detailsCarryOps(s, 'b', 'x'), [], 'nada para levar');
  assert.deepEqual(detailsCarryOps(s, 'a', 'a'), []);
});

test('detalhes: validação aceita até 20.000 caracteres e nada além de body, edited e agent', () => {
  const op = patch => validate({opId: 'x', collection: 'details', id: 'rep-treino', patch});
  assert.equal(op({body: 'x'.repeat(DETAILS_MAX), edited: 1, agent: ''}), true);
  assert.equal(op({body: 'x'.repeat(DETAILS_MAX + 1)}), false);
  assert.equal(op({body: 'x', deleted: true}), false, 'esvaziar é body vazio, não apagar o registro');
  assert.equal(op({titulo: 'x'}), false);
});

// ---------- MCP ----------

test('MCP: as listas só avisam que há detalhes; tarefa_ler traz o texto', () => {
  const s = estado();
  const dia = roda(s, 'tarefas_dia').result.secoes.flatMap(g => g.tarefas);
  const por = texto => dia.find(t => t.texto === texto);
  assert.equal(por('Revisar proposta').tem_detalhes, true);
  assert.equal('tem_detalhes' in por('Sem detalhes'), false);
  assert.equal(por('Treino').tem_detalhes, true);
  assert.equal('detalhes' in por('Revisar proposta'), false, 'a lista não traz o texto');
  assert.equal(roda(s, 'tarefas_backlog').result.ficaram_para_tras[0].tem_detalhes, true);

  const lida = roda(s, 'tarefa_ler', {id: 'a'}).result;
  assert.deepEqual([lida.texto, lida.data, lida.detalhes, lida.detalhes_em], ['Revisar proposta', HOJE, '## Contexto\n- Prazo: sexta', null]);
  assert.equal(roda(s, 'tarefa_ler', {id: 'b'}).result.detalhes, '');
  // An occurrence not stored yet (Thursday) reads the repeat's details.
  assert.match(roda(s, 'tarefa_ler', {id: 'r-treino-2026-11-05'}).result.detalhes, /Supino/);
  assert.throws(() => roda(s, 'tarefa_ler', {id: 'nao-existe'}), /não encontrada/);
});

test('MCP: tarefa_criar com detalhes, avulsa ou repetida', () => {
  const s = estado();
  const r = roda(s, 'tarefa_criar', {texto: 'Ligar para o banco', quando: 'hoje', detalhes: 'Protocolo **123**\r\n\n'});
  assert.equal(r.result.tem_detalhes, true);
  assert.equal(s.details[r.result.id].body, 'Protocolo **123**');
  const rep = roda(s, 'tarefa_criar', {texto: 'Revisão semanal', quando: 'hoje', repetir: {regra: 'semanal'}, detalhes: '- inbox zero'});
  assert.equal(s.details[`rep-${rep.result.repeticao}`].body, '- inbox zero');
  assert.equal(roda(s, 'tarefa_ler', {id: rep.result.id}).result.detalhes, '- inbox zero');
  const sem = roda(s, 'tarefa_criar', {texto: 'Simples', quando: 'backlog'});
  assert.equal(sem.ops.length, 1, 'sem detalhes, nenhum registro');
  assert.throws(() => roda(s, 'tarefa_criar', {texto: 'Grande', quando: 'hoje', detalhes: 'x'.repeat(DETAILS_MAX + 1)}), /limite é 20000/);
});

test('MCP: tarefa_editar acrescenta, troca e substitui os detalhes', () => {
  const s = estado();
  roda(s, 'tarefa_editar', {id: 'b', detalhes_acrescentar: 'Primeira linha'});
  assert.equal(s.details.b.body, 'Primeira linha');
  roda(s, 'tarefa_editar', {id: 'b', detalhes_acrescentar: '- [ ] segunda'});
  assert.equal(s.details.b.body, 'Primeira linha\n- [ ] segunda');
  roda(s, 'tarefa_editar', {id: 'b', detalhes_trocar: {de: 'Primeira', para: 'Primeiríssima'}});
  assert.equal(s.details.b.body, 'Primeiríssima linha\n- [ ] segunda');
  assert.throws(() => roda(s, 'tarefa_editar', {id: 'b', detalhes_trocar: {de: 'não está', para: 'x'}}), /tarefa_ler/);
  assert.throws(() => roda(s, 'tarefa_editar', {id: 'b', detalhes: 'a', detalhes_acrescentar: 'b'}), /só um de/);
  // The same text changes nothing; "" takes them off.
  assert.equal(roda(s, 'tarefa_editar', {id: 'b', detalhes: 'Primeiríssima linha\n- [ ] segunda'}).ops.filter(o => o.collection === 'details').length, 0);
  const sem = roda(s, 'tarefa_editar', {id: 'b', detalhes: ''});
  assert.equal(s.details.b.body, '');
  assert.equal('tem_detalhes' in sem.result, false);
  // In an occurrence, the repeat's details change, for every day.
  roda(s, 'tarefa_editar', {id: 'r-treino-2026-11-05', detalhes_acrescentar: '- [ ] Remada'});
  assert.equal(s.details['rep-treino'].body, '- [ ] Agachamento\n- [ ] Supino\n- [ ] Remada');
});

test('MCP: os detalhes acompanham a tarefa que entra ou sai de uma repetição', () => {
  const s = estado();
  // An occurrence moved to another day leaves the repeat and takes a copy of its details.
  const occ = `r-treino-${HOJE}`;
  roda(s, 'tarefa_mover', {id: occ, quando: 'amanha'});
  assert.equal(taskDetails(s, s.tasks[occ]).body, '- [ ] Agachamento\n- [ ] Supino');
  assert.equal(s.details['rep-treino'].body, '- [ ] Agachamento\n- [ ] Supino', 'a repetição continua com os seus');
  // A task that starts repeating takes its details to the repeat.
  const r = roda(s, 'tarefa_editar', {id: 'a', repetir: {regra: 'diaria'}});
  const rid = s.tasks.a.repeat;
  assert.ok(rid);
  assert.equal(s.details[`rep-${rid}`].body, '## Contexto\n- Prazo: sexta');
  assert.equal(r.result.tem_detalhes, true);
  // And stopping keeps them on the task.
  roda(s, 'tarefa_editar', {id: 'a', detalhes_acrescentar: 'mais', repetir: {regra: 'nao'}});
  assert.equal(taskDetails(s, s.tasks.a).body, '## Contexto\n- Prazo: sexta\nmais');
});

// ---------- Servidor ----------

async function launch(dir, env) {
  const child = spawn(process.execPath, ['server.mjs'], {env: {...process.env, PORT: '0', DATA_DIR: dir, APP_PASSWORD: '', APP_USERS: '', MCP_TOKENS: '', MCP_AGENT_NAMES: '', ...env}, stdio: ['ignore', 'pipe', 'pipe']});
  const url = await new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(Error('startup timeout')), 5000);
    child.stdout.on('data', b => { const m = b.toString().match(/http:\/\/[^\s]+/); if (m) { clearTimeout(timer); resolve(m[0]); } });
    child.once('exit', code => reject(Error(`exit ${code}`)));
  });
  return {child, url};
}
const stop = child => new Promise(resolve => { child.once('exit', resolve); child.kill('SIGTERM'); });
const ROBO = 'token-do-robo-com-mais-de-24-caracteres';

test('detalhes no servidor: o agente escreve, o servidor carimba quem e quando; marcar a caixa não é escrever', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'notas-detalhes-'));
  let proc;
  try {
    proc = await launch(dir, {APP_USERS: 'ana:Ana:senha-do-ana', MCP_TOKENS: `robo:${ROBO}:ana`, MCP_AGENT_NAMES: 'robo:Robô'});
    const {url} = proc;
    let k = 0;
    const call = async (name, args) => (await (await fetch(url + '/mcp', {method: 'POST', headers: {'Content-Type': 'application/json', Authorization: `Bearer ${ROBO}`}, body: JSON.stringify({jsonrpc: '2.0', id: ++k, method: 'tools/call', params: {name, arguments: args}})})).json()).result;
    const ana = (await fetch(url + '/api/login', {method: 'POST', body: JSON.stringify({user: 'ana', password: 'senha-do-ana'})})).headers.get('set-cookie').split(';')[0];
    const estado = async () => (await fetch(url + '/api/state', {headers: {cookie: ana}})).json();
    const envia = ops => fetch(url + '/api/operations', {method: 'POST', headers: {cookie: ana, 'Content-Type': 'application/json'}, body: JSON.stringify(ops)});

    const antes = Date.now();
    const criada = await call('tarefa_criar', {texto: 'Revisar proposta', quando: 'hoje', detalhes: '- [ ] Plano de saúde'});
    assert.equal(criada.isError, false);
    const id = criada.structuredContent.id;
    let s = await estado();
    assert.equal(s.details[id].agent, 'Robô');
    assert.ok(s.details[id].edited >= antes);
    const lida = (await call('tarefa_ler', {id})).structuredContent;
    assert.deepEqual([lida.detalhes, lida.detalhes_por], ['- [ ] Plano de saúde', 'Robô']);

    // Ticking the box in the app keeps who wrote them; the app cannot choose the stamp.
    const escrita = s.details[id].edited;
    assert.equal((await envia([{opId: 'tick', collection: 'details', id, patch: {body: '- [x] Plano de saúde', edited: Date.now() + 5000, agent: 'Fulano'}}])).status, 200);
    s = await estado();
    assert.deepEqual([s.details[id].body, s.details[id].agent, s.details[id].edited], ['- [x] Plano de saúde', 'Robô', escrita]);
    // Writing them in the app takes the agent's name off.
    assert.equal((await envia([{opId: 'escreve', collection: 'details', id, patch: {body: '- [x] Plano de saúde\nLigar na sexta', edited: Date.now()}}])).status, 200);
    s = await estado();
    assert.equal(s.details[id].agent, '');
    assert.equal('detalhes_por' in (await call('tarefa_ler', {id})).structuredContent, false);
    // Over the limit, the app's change is refused as invalid.
    const demais = await envia([{opId: 'grande', collection: 'details', id, patch: {body: 'x'.repeat(DETAILS_MAX + 1)}}]);
    assert.equal(demais.status, 400);
  } finally {
    if (proc?.child.exitCode === null) await stop(proc.child);
    await rm(dir, {recursive: true, force: true});
  }
});
