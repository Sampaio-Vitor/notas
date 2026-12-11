import SwiftUI

// A Casa (app.js: shoppingParts … hojeCasaGroup): Compras, listas de afazeres e notas fixas de
// todo mundo. As consultas e as operações ficam em JavaScript, ao lado do model.js, para
// gravar exatamente o que o PWA grava; a interface só lê e desenha.

/// Funções da Casa no motor (prefixo `casa_` para não colidir com o model.js).
private let CASA_JS = #"""
var casa_listName = id => id === 'compras' ? 'Compras' : (state.lists[id] && state.lists[id].name) || '';
var casa_doneToday = today => c => !!c.doneAt && dayKey(new Date(c.doneAt)) === today;
var casa_notes = () => live(state, 'notes').filter(n => n.title || n.body)
  .sort((a, b) => (a.order ?? 0) - (b.order ?? 0) || (a.added || 0) - (b.added || 0))
  .map(n => ({...n, snippet: n.title && n.body ? memoSnippet(n, 200) : '', label: n.title || String(n.body || '').split('\n')[0]}));
// "Pra você": o que outra pessoa pediu.
var casa_forYou = me => liveChores(state).filter(c => !c.done && c.who === me && c.by && c.by !== me)
  .sort((a, b) => (a.date || '9999').localeCompare(b.date || '9999') || (a.added || 0) - (b.added || 0));
function casa_news(me, now, days) {
  const since = now - days * 864e5, events = [];
  for (const c of liveChores(state)) {
    if (c.by && c.by !== me && c.added > since) events.push({at: c.added, who: c.by, verb: c.who === me ? 'pediu' : 'adicionou', item: c.text, tail: c.who === me ? 'pra você' : '', where: casa_listName(c.list), fresh: true});
    if (c.done && c.doneBy && c.doneBy !== me && c.doneAt > since) events.push({at: c.doneAt, who: c.doneBy, verb: 'fez', item: c.text, tail: '', where: casa_listName(c.list), fresh: false});
  }
  for (const i of listed(state)) {
    if (i.by && i.by !== me && i.added > since && !i.done) events.push({at: i.added, who: i.by, verb: 'pôs', item: i.text, tail: '', where: 'Compras', fresh: true});
    if (i.done && i.boughtBy && i.boughtBy !== me && i.bought > since) events.push({at: i.bought, who: i.boughtBy, verb: 'pegou', item: i.text, tail: '', where: 'Compras', fresh: false});
  }
  for (const n of live(state, 'notes')) if (n.editedBy && n.editedBy !== me && n.edited > since) events.push({at: n.edited, who: n.editedBy, verb: 'editou', item: n.title || 'uma nota', tail: '', where: 'Notas fixas', fresh: true});
  return events.sort((a, b) => b.at - a.at);
}
// O mais novo do que se mostra: gravado como visto, um relógio atrasado não deixa o ponto aceso.
var casa_lastAt = (me, now) => Math.max(0, ...casa_news(me, now, 7).filter(e => e.fresh).map(e => e.at || 0));
var casa_unseen = (me, now) => casa_news(me, now, 7).some(e => e.fresh && e.at > ((state.prefs && state.prefs.casa && state.prefs.casa.seen) || 0));
function casa_tiles(today) {
  const toBuy = listed(state).filter(i => !i.done).sort((a, b) => (b.added || 0) - (a.added || 0));
  return {compras: {count: toBuy.length, preview: toBuy.slice(0, 3).map(i => i.text).join(', ')},
    lists: liveLists(state).map(l => { const open = liveChores(state, l.id).filter(c => !c.done);
      return {id: l.id, name: l.name, count: open.length, late: open.filter(c => c.date && c.date < today).length, preview: open.slice(0, 2).map(c => c.text).join(', ')}; })};
}
function casa_shopping() {
  const items = listed(state);
  return {toBuy: items.filter(i => !i.done).sort((a, b) => (b.added || 0) - (a.added || 0)),
    inCart: items.filter(i => i.done).sort((a, b) => a.text.localeCompare(b.text, 'pt-BR'))};
}
// addItem: nome repetido não duplica; o que já saiu da lista (ou está no carrinho) volta.
function casa_itemOps(raw, me, now) {
  const text = String(raw).trim().replace(/\s+/g, ' '), key = itemKey(text);
  if (!key) return {ops: [], dup: ''};
  const same = listed(state).find(i => itemKey(i.text) === key);
  if (same && !same.done) return {ops: [], dup: same.text};
  const id = same ? same.id : itemId(text);
  return {ops: [{collection: 'shopping', id, patch: {...(same ? {} : {text}), done: false, listed: true, added: now, by: me}}], dup: ''};
}
// toggleChore: concluir um que se repete agenda o próximo; desmarcar o desfaz.
function casa_toggleOps(id, today, now) {
  const c = state.chores[id];
  if (!c) return [];
  const ops = [];
  if (!c.done) {
    const next = c.cycle && c.date && !(c.next && state.chores[c.next] && !state.chores[c.next].deleted) ? nextCycleDate(c.date, c.cycle, today) : '';
    const nextId = next ? uid() : '';
    ops.push({collection: 'chores', id, patch: {done: true, ...(nextId ? {next: nextId} : {})}});
    if (nextId) ops.push({collection: 'chores', id: nextId, patch: {text: c.text, list: c.list, who: c.who || '', date: next, cycle: c.cycle, done: false, added: now}});
  } else {
    ops.push({collection: 'chores', id, patch: {done: false, next: ''}});
    const next = c.next && state.chores[c.next];
    if (next && !next.done && !next.deleted) ops.push({collection: 'chores', id: next.id, patch: {deleted: true}});
  }
  return ops;
}
// choreGroups: Atrasadas, Hoje, Esta semana, Mais adiante, Quando der; as feitas à parte.
function casa_groups(list, filter, me, today, settling) {
  const test = filter === 'mine' ? c => c.who === me || c.who === '' : filter === 'others' ? c => c.who && c.who !== me : () => true;
  const all = liveChores(state, list), items = all.filter(test), week = shiftDay(today, 6), s = new Set(settling);
  const open = items.filter(c => !c.done || s.has(c.id)), done = items.filter(c => c.done && !s.has(c.id)).sort((a, b) => (b.doneAt || 0) - (a.doneAt || 0));
  const byDate = (a, b) => (a.date || '').localeCompare(b.date || '') || (a.added || 0) - (b.added || 0);
  const groups = [['Atrasadas', c => c.date && c.date < today], ['Hoje', c => c.date === today], ['Esta semana', c => c.date > today && c.date <= week], ['Mais adiante', c => c.date > week], ['Quando der', c => !c.date]]
    .map(([title, t]) => ({title, rows: open.filter(t).sort(byDate)})).filter(g => g.rows.length);
  return {groups, done, total: all.length, empty: !open.length && !done.length, count: open.filter(c => !c.done).length};
}
// deleteChores: a cópia guarda o que a pessoa escreveu; quem criou e quem fez são do servidor.
var casa_copies = ids => ids.map(id => state.chores[id]).filter(c => c && !c.deleted)
  .map(({text, list, who, date, cycle, done, added}) => ({text, list, who: who || '', date: date || '', cycle: cycle || '', done: !!done, ...(added ? {added} : {})}));
var casa_copyOps = copies => copies.map(patch => ({collection: 'chores', id: uid(), patch}));
"""#

extension Loja {
    /// Põe as funções da Casa no motor uma vez.
    func casaPreparar() {
        if !motor.booleano("typeof casa_toggleOps === 'function'") { motor.rodar(CASA_JS) }
    }
    func casaLer<T: Decodable>(_ expr: String, _ padrao: T) -> T {
        casaPreparar()
        return ler(expr, padrao)
    }
    var euId: String { eu?.id ?? "" }

    func nomeDaPessoa(_ id: String) -> String { id == euId ? "Você" : pessoa(id)?.name ?? "" }
    func corDaPessoa(_ id: String) -> Color { pessoa(id).map { Color(hex: $0.color) } ?? .secundario }
    var outrasPessoas: [Pessoa] { pessoas.filter { $0.id != euId } }
    /// "Vitor e Mari" (app.js: casaNames).
    var nomesDaCasa: String {
        let n = pessoas.map(\.name)
        return n.count < 2 ? "Listas e notas" : n.dropLast().joined(separator: ", ") + " e " + n.last!
    }
    func nomeDaLista(_ id: String) -> String {
        id == "compras" ? "Compras" : lerTexto("(state.lists[\(js(id))] && state.lists[\(js(id))].name) || ''")
    }
    var listasDaCasa: [Lista] { ler("liveLists(state)", []) }
    func listaExiste(_ id: String) -> Bool {
        id == "compras" || lerBool("state.lists[\(js(id))] && !state.lists[\(js(id))].deleted")
    }
    func afazer(_ id: String) -> Afazer? { lerTalvez("state.chores[\(js(id))]") }

    /// Durante a confirmação, outra pessoa pode reabrir ou mover um afazer.
    func limparConcluidos(_ confirmados: [String], lista: String, filtro: FiltroCasa) {
        let atuais: [String] = casaLer("casa_groups(\(js(lista)), \(js(filtro.rawValue)), \(js(euId)), \(js(hoje)), []).done.map(c => c.id)", [])
        let ids = Set(atuais)
        excluirAfazeres(confirmados.filter { ids.contains($0) })
    }

    /// Exclui afazeres com Desfazer (registros excluídos não voltam: volta uma cópia).
    func excluirAfazeres(_ ids: [String]) {
        casaPreparar()
        let copias = String(decoding: motor.json("casa_copies(\(js(ids)))"), as: UTF8.self)
        let n = motor.numero("casa_copies(\(js(ids))).length")
        guard n > 0 else { return }
        commit(ids.map { Op("chores", $0, ["deleted": true]) })
        avisar(n == 1 ? "Excluído." : "\(n) excluídos.") { [weak self] in
            self?.casaPreparar()
            self?.commitJS("casa_copyOps(\(copias))")
            self?.avisar("Exclusão desfeita.")
        }
    }

    /// Marca a Casa como vista (app.js: markCasaSeen).
    func marcarCasaVista() {
        guard casaTemNovidade else { return }
        let agora = agoraMs()
        commit("prefs", "casa", ["seen": .i(max(agora, lerNumero("casa_lastAt(\(js(euId)), \(agora))")))])
    }

    // Compras

    /// Põe no carrinho (comprado agora) ou tira dele (app.js: toggleCart).
    func alternarCarrinho(_ id: String) {
        let feito = lerBool("state.shopping[\(js(id))]?.done")
        commit("shopping", id, feito ? ["done": false, "bought": 0] : ["done": true, "bought": .i(agoraMs())])
    }
    func adicionarItem(_ texto: String) {
        casaPreparar()
        let agora = agoraMs()
        let expr = "casa_itemOps(\(js(texto)), \(js(euId)), \(agora))"
        let dup = lerTexto("\(expr).dup")
        if !dup.isEmpty { avisar("\(dup) já está na lista."); return }
        commitJS("\(expr).ops")
    }
    func removerItem(_ id: String) { commit("shopping", id, ["listed": false, "done": false]) }
}

// MARK: - Tipos de leitura da Casa

struct CasaNota: Decodable, Identifiable, Hashable {
    var id: String, title: String, body: String, snippet: String, label: String
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Chave.self)
        id = c.s("id"); title = c.s("title"); body = c.s("body"); snippet = c.s("snippet"); label = c.s("label")
    }
}

struct CasaEvento: Decodable, Hashable {
    var at: Int, who: String, verb: String, item: String, tail: String, `where`: String, fresh: Bool
}

struct CasaCartoes: Decodable {
    struct Compras: Decodable { var count: Int; var preview: String }
    struct ListaCartao: Decodable, Identifiable { var id: String, name: String, count: Int, late: Int, preview: String }
    var compras: Compras
    var lists: [ListaCartao]
}

/// Cores das listas na ordem (app.js: LIST_COLORS).
let CORES_LISTA = ["#30d158", "#64d2ff", "#bf5af2", "#ff9f0a", "#ff375f", "#5e5ce6", "#ac8e68"]

// MARK: - Textos

/// "agora", "há 5 min", "há 2 h", "ontem", "5 de dez" (app.js: whenAgo).
func haQuanto(_ ms: Int, hoje: String = Datas.hoje()) -> String {
    let min = Int((Double(agoraMs() - ms) / 60000).rounded())
    if min < 1 { return "agora" }
    if min < 60 { return "há \(min) min" }
    let dia = Datas.chave(dataDeMs(ms))
    if dia == hoje { return "há \(Int((Double(min) / 60).rounded())) h" }
    if dia == Datas.somar(hoje, dias: -1) { return "ontem" }
    return "\(Datas.dia(dia)) de \(MESES[Datas.mes(dia) - 1].prefix(3))"
}

/// "Hoje", "Amanhã", "Ontem", "Qui" nesta semana, "5 de dez" (app.js: choreDay).
func diaDoAfazer(_ d: String, hoje: String) -> String {
    if d == hoje { return "Hoje" }
    if d == Datas.somar(hoje, dias: 1) { return "Amanhã" }
    if d == Datas.somar(hoje, dias: -1) { return "Ontem" }
    if d > hoje && d <= Datas.somar(hoje, dias: 6) { return String(SEMANA[Datas.diaDaSemana(d)].prefix(3)) }
    return "\(Datas.dia(d)) de \(MESES[Datas.mes(d) - 1].prefix(3))"
}

// MARK: - Peças

/// O círculo de concluir com a cor de quem adicionou (app.js: n-check n-who).
struct MarcaQuem: View {
    var feito: Bool
    var cor: Color
    var rotulo: String
    var acao: () -> Void
    var body: some View {
        Button(action: acao) {
            ZStack {
                Circle().strokeBorder(cor, lineWidth: 1.8)
                    .background(Circle().fill(feito ? cor : .clear))
                if feito { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.black) }
            }
            .frame(width: 24, height: 24)
            .opacity(feito ? 0.75 : 1)
            .animation(.spring(duration: 0.25), value: feito)
            .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: feito) { _, novo in novo }
        .accessibilityLabel(rotulo)
    }
}

/// O disco de quem faz; metade de cada cor quando qualquer um pode (app.js: whoDisc).
struct DiscoQuem: View {
    @Environment(Loja.self) private var loja
    var quem: String
    var tamanho: CGFloat = 20
    var body: some View {
        if loja.compartilhado {
            if quem.isEmpty {
                HStack(spacing: 0) {
                    ForEach(loja.pessoas.prefix(2)) { p in Rectangle().fill(Color(hex: p.color)) }
                }
                .frame(width: tamanho, height: tamanho).clipShape(Circle())
                .accessibilityLabel("Qualquer um")
            } else if let p = loja.pessoa(quem) {
                Avatar(pessoa: p, tamanho: tamanho)
                    .accessibilityLabel(quem == loja.euId ? "Você faz" : "\(p.name) faz")
            }
        }
    }
}

/// Legenda das cores das pessoas (app.js: n-legend).
struct LegendaPessoas: View {
    @Environment(Loja.self) private var loja
    var body: some View {
        HStack(spacing: 14) {
            ForEach(loja.pessoas) { p in
                HStack(spacing: 6) { Bolinha(cor: Color(hex: p.color)); Text(p.name) }
            }
        }
        .font(.footnote).foregroundStyle(Color.secundario)
    }
}
