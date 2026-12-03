import {test} from 'node:test';
import assert from 'node:assert/strict';
import {initialState, apply, carryOps, lastPending, taskSteps, taskDoneOps, stepToggleOps} from '../public/model.js';
import {validate} from '../validacao.mjs';
import {spaceTool} from '../mcp-espaco.mjs';

const run = (s, ops) => ops.forEach(op => apply(s, op));
function estado() {
  const s = initialState();
  run(s, [
    {collection: 'tasks', id: 't', patch: {text: 'Revisar relatório', section: 's0', date: '2026-11-23', time: '', done: false, repeat: ''}},
    {collection: 'steps', id: 'p2', patch: {task: 't', text: 'Conferir números', done: false, order: 1}},
    {collection: 'steps', id: 'p1', patch: {task: 't', text: 'Ler seção 3', done: true, order: 0}},
    {collection: 'steps', id: 'p3', patch: {task: 't', text: 'Mandar para revisão', done: false, order: 2}},
    {collection: 'steps', id: 'px', patch: {task: 't', text: 'Apagado', done: false, order: 3, deleted: true}},
  ]);
  return s;
}

test('passos: na ordem, sem os apagados', () => {
  assert.deepEqual(taskSteps(estado(), estado().tasks.t).map(s => s.id), ['p1', 'p2', 'p3']);
});

test('passos: o último marcado conclui a tarefa; desmarcar um a reabre', () => {
  const s = estado();
  assert.deepEqual(stepToggleOps(s, s.tasks.t, 'p2'), [{collection: 'steps', id: 'p2', patch: {done: true}}]);
  run(s, stepToggleOps(s, s.tasks.t, 'p2'));
  run(s, stepToggleOps(s, s.tasks.t, 'p3'));
  assert.equal(s.tasks.t.done, true);
  run(s, stepToggleOps(s, s.tasks.t, 'p1'));
  assert.equal(s.tasks.t.done, false);
  assert.equal(s.steps.p1.done, false);
  assert.deepEqual(stepToggleOps(s, s.tasks.t, 'nao-existe'), []);
});

test('passos: concluir a tarefa marca os que faltavam; reabrir não mexe neles', () => {
  const s = estado();
  const ops = taskDoneOps(s, s.tasks.t, true);
  assert.deepEqual(ops.map(op => op.id), ['t', 'p2', 'p3']);
  run(s, ops);
  assert.ok(taskSteps(s, s.tasks.t).every(p => p.done));
  assert.deepEqual(taskDoneOps(s, s.tasks.t, false), [{collection: 'tasks', id: 't', patch: {done: false}}]);
});

test('passos: tarefa incompleta vai inteira para o dia seguinte, com o que já foi marcado', () => {
  const s = estado();
  const pending = lastPending(s, '2026-11-24');
  assert.deepEqual(pending.tasks.map(t => t.id), ['t']);
  run(s, carryOps(pending.tasks, '2026-11-24'));
  const copy = s.tasks['c-t-2026-11-24'];
  assert.deepEqual(taskSteps(s, copy).map(p => [p.id, p.done]), [['p1', true], ['p2', false], ['p3', false]]);
  // Carried again, still the same steps.
  run(s, carryOps([copy], '2026-11-25'));
  assert.equal(taskSteps(s, s.tasks['c-t-2026-11-25']).length, 3);
});

test('passos: validação', () => {
  const op = patch => ({opId: 'x', collection: 'steps', id: 'p', patch});
  assert.ok(validate(op({task: 't', text: 'a', done: false, order: 0})));
  assert.ok(validate(op({deleted: true})));
  assert.ok(!validate(op({order: 1.5})));
  assert.ok(!validate(op({done: 'sim'})));
  assert.ok(!validate(op({cor: 'azul'})));
});

test('passos no MCP: aparecem na tarefa e concluir marca os que faltavam', () => {
  const s = estado();
  const dia = spaceTool(s, 'tarefas_dia', {data: '2026-11-23'}, '2026-11-23', () => 'n').result;
  assert.deepEqual(dia.secoes[0].tarefas[0].passos, [{id: 'p1', texto: 'Ler seção 3', feito: true}, {id: 'p2', texto: 'Conferir números', feito: false}, {id: 'p3', texto: 'Mandar para revisão', feito: false}]);
  const r = spaceTool(s, 'tarefa_concluir', {id: 't'}, '2026-11-23', () => 'n');
  assert.deepEqual(r.ops.map(op => `${op.collection}:${op.id}`), ['tasks:t', 'steps:p2', 'steps:p3']);
  apply(s, {collection: 'tasks', id: 'u', patch: {text: 'Sem passos', section: 's0', date: '2026-11-23', time: '', done: false, repeat: ''}});
  const semPassos = spaceTool(s, 'tarefas_dia', {data: '2026-11-23'}, '2026-11-23', () => 'n').result.secoes[0].tarefas.find(t => t.id === 'u');
  assert.ok(!('passos' in semPassos));
});

// ----- Passos escritos pelo MCP -----
const HOJE = '2026-11-23';
let seq = 0;
const novo = () => `n${++seq}`;
const mcp = (s, name, args) => {
  const r = spaceTool(s, name, args, HOJE, novo, 'robo');
  for (const op of r.ops) { assert.ok(validate({opId: 'x', ...op}), JSON.stringify(op)); apply(s, op); }
  return r.result;
};
const passos = (s, id) => mcp(s, 'tarefa_ler', {id}).passos?.map(p => [p.texto, p.feito]);

test('MCP: tarefa_criar com passos, na ordem, e tarefa_ler traz os ids', () => {
  const s = estado();
  const r = mcp(s, 'tarefa_criar', {texto: 'Viagem', quando: 'hoje', passos: [' Comprar  passagem ', 'Reservar hotel']});
  assert.deepEqual(r.passos.map(p => p.texto), ['Comprar passagem', 'Reservar hotel']);
  const lida = mcp(s, 'tarefa_ler', {id: r.id});
  assert.deepEqual(lida.passos.map(p => p.id), r.passos.map(p => p.id));
  assert.deepEqual(passos(s, r.id), [['Comprar passagem', false], ['Reservar hotel', false]]);
  assert.throws(() => spaceTool(s, 'tarefa_criar', {texto: 'X', quando: 'hoje', passos: ['ok', '  ']}, HOJE, novo), /de 1 a 500/);
  assert.throws(() => spaceTool(s, 'tarefa_criar', {texto: 'X', quando: 'hoje', passos: ['a'], repetir: {regra: 'diaria'}}, HOJE, novo), /não valem com repetir/);
});

test('MCP: marcar o último passo conclui; desmarcar reabre; acrescentar reabre', () => {
  const s = estado();
  mcp(s, 'tarefa_editar', {id: 't', passos_marcar: [{id: 'p2', feito: true}, {id: 'p3', feito: true}]});
  assert.equal(s.tasks.t.done, true);
  const r = mcp(s, 'tarefa_editar', {id: 't', passos_marcar: [{id: 'p1', feito: false}]});
  assert.equal(r.feita, false);
  assert.equal(s.tasks.t.done, false);
  mcp(s, 'tarefa_editar', {id: 't', passos_marcar: [{id: 'p1', feito: true}]});
  assert.equal(s.tasks.t.done, true);
  mcp(s, 'tarefa_editar', {id: 't', passos_acrescentar: ['Arquivar']});
  assert.equal(s.tasks.t.done, false);
  assert.deepEqual(passos(s, 't').at(-1), ['Arquivar', false]);
  assert.equal(s.steps[mcp(s, 'tarefa_ler', {id: 't'}).passos.at(-1).id].order, 3);
});

test('MCP: remover e trocar a lista inteira mantém o que bate pelo texto', () => {
  const s = estado();
  mcp(s, 'tarefa_editar', {id: 't', passos_remover: ['p2']});
  assert.deepEqual(passos(s, 't'), [['Ler seção 3', true], ['Mandar para revisão', false]]);
  const r = mcp(s, 'tarefa_editar', {id: 't', passos: ['mandar para REVISÃO', 'Novo', 'Ler seção 3']});
  assert.deepEqual(r.passos.map(p => p.id).filter(id => id.startsWith('p')), ['p3', 'p1']);
  assert.deepEqual(passos(s, 't'), [['mandar para REVISÃO', false], ['Novo', false], ['Ler seção 3', true]]);
  mcp(s, 'tarefa_editar', {id: 't', passos: []});
  assert.equal(passos(s, 't'), undefined);
});

test('MCP: passo de outra tarefa, ou passos junto com passos_*, dá erro e não grava', () => {
  const s = estado();
  apply(s, {collection: 'tasks', id: 'u', patch: {text: 'Outra', section: 's0', date: HOJE, time: '', done: false, repeat: ''}});
  assert.throws(() => spaceTool(s, 'tarefa_editar', {id: 'u', passos_marcar: [{id: 'p1', feito: true}]}, HOJE, novo), /não é desta tarefa/);
  assert.throws(() => spaceTool(s, 'tarefa_editar', {id: 't', passos_remover: ['nada']}, HOJE, novo), /não é desta tarefa/);
  assert.throws(() => spaceTool(s, 'tarefa_editar', {id: 't', passos: ['a'], passos_acrescentar: ['b']}, HOJE, novo), /lista inteira/);
  assert.throws(() => spaceTool(s, 'tarefa_editar', {id: 't', passos_marcar: [{id: 'p1'}]}, HOJE, novo), /feito/);
});

test('MCP: passos numa tarefa levada para outro dia ficam na origem', () => {
  const s = estado();
  run(s, carryOps([s.tasks.t], '2026-11-24'));
  const copy = 'c-t-2026-11-24';
  spaceTool(s, 'tarefa_editar', {id: copy, passos_acrescentar: ['Mais um']}, '2026-11-24', novo).ops.forEach(op => apply(s, op));
  assert.equal(taskSteps(s, s.tasks.t).at(-1).text, 'Mais um');
  assert.equal(taskSteps(s, s.tasks[copy]).length, 4);
});

test('MCP: passos numa ocorrência de repetição ainda não gravada gravam a ocorrência', () => {
  const s = estado();
  apply(s, {collection: 'repeats', id: 'gym', patch: {text: 'Academia', section: 's0', time: '', end: '', days: '0123456', monthDay: 0, weeks: 1, start: HOJE}});
  const id = 'r-gym-2026-11-26';
  assert.equal(s.tasks[id], undefined);
  const r = spaceTool(s, 'tarefa_editar', {id, passos_acrescentar: ['Alongar']}, HOJE, novo);
  r.ops.forEach(op => { assert.ok(validate({opId: 'x', ...op})); apply(s, op); });
  assert.equal(s.tasks[id].date, '2026-11-26');
  assert.deepEqual(taskSteps(s, s.tasks[id]).map(p => p.text), ['Alongar']);
  // Só esta ocorrência: a do dia seguinte não tem passos.
  assert.equal(taskSteps(s, {id: 'r-gym-2026-11-27'}).length, 0);
});
