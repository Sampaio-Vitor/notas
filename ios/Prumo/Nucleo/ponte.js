// O lado JavaScript do app: o estado e a fila de alterações, sobre as mesmas regras do
// servidor (public/model.js, carregado antes deste arquivo). É o que o app.js do PWA faz
// em commitMany, ensureLocal e sync; a rede fica com o Swift.
let state = initialState(), queue = [];
// Operações que o servidor recusaria (só em depuração; ver Motor.swift).
const recusadas = [];

function carregar(json) {
  const saved = JSON.parse(json);
  state = normalize(saved.state || initialState());
  queue = Array.isArray(saved.queue) ? saved.queue : [];
  return saved.user || null;
}
const salvo = user => JSON.stringify({user, state, queue});
function limpar() { state = initialState(); queue = []; }

// Um gesto vira um lote: o servidor aplica tudo ou nada.
// Os limites de texto do servidor (validacao.mjs), em unidades UTF-16 como lá: um texto colado
// longo demais é cortado aqui, em vez de o servidor recusar (e descartar) o lote inteiro.
const LIMITES = {memos: {body: MEMO_MAX, title: MEMO_TITLE_MAX}, details: {body: DETAILS_MAX}};
function caber(op) {
  for (const [k, v] of Object.entries(op.patch || {})) {
    const max = LIMITES[op.collection]?.[k] ?? 10000;
    if (typeof v !== 'string' || v.length <= max) continue;
    let s = v.slice(0, max);
    if (/[\uD800-\uDBFF]$/.test(s)) s = s.slice(0, -1); // não deixa meio emoji
    op.patch[k] = s;
  }
  return op;
}
function registrar(ops) {
  if (!ops || !ops.length) return 0;
  const batchId = uid();
  for (const op of guardBillOps(state, ops)) {
    caber(op);
    op.opId = uid(); op.batchId = batchId;
    // Em depuração o validate() do servidor está carregado: uma operação que ele recusaria fica registrada.
    if (typeof validate === 'function' && !validate(JSON.parse(JSON.stringify(op)))) recusadas.push(op);
    apply(state, op); queue.push(op);
  }
  return ops.length;
}
const virarDia = today => registrar(rollover(state, today));

function proximoLote() {
  if (!queue.length) return null;
  const first = queue[0], boundary = first.batchId ? queue.findIndex(op => op.batchId !== first.batchId) : 1;
  return queue.slice(0, boundary < 0 ? queue.length : boundary);
}
const tirarLote = n => { queue.splice(0, n); };
// Um lote que o servidor nunca vai aceitar sai da fila, e com ele as alterações seguintes nos
// mesmos registros (criariam no servidor um registro pela metade). Devolve o que saiu.
function descartarLote(n) {
  const batch = queue.splice(0, n), keys = new Set(batch.map(op => `${op.collection}:${op.id}`));
  const dependent = queue.filter(op => keys.has(`${op.collection}:${op.id}`));
  for (let i = queue.length - 1; i >= 0; i--) if (keys.has(`${queue[i].collection}:${queue[i].id}`)) queue.splice(i, 1);
  return JSON.stringify([...batch, ...dependent]).slice(0, 1500);
}
// O estado do servidor com o que ainda está na fila por cima.
function rebase(remote) {
  remote = normalize(JSON.parse(remote));
  for (const op of queue) apply(remote, op);
  state = remote;
}
