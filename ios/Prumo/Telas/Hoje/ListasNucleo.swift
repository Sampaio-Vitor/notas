import SwiftUI
import UIKit

// O que Hoje, o Calendário (com os Próximos dias) e o Backlog têm em comum: as consultas e gravações das
// listas de tarefas (app.js: toggleTask, toggleStep, addStep, moveToSection, moveToDay,
// moveToToday, carry, deleteTasks, editOccurrence...), as folhas que as telas abrem e o estado
// de tela que não vai para o servidor (passos abertos, tarefas "assentando").

/// Funções JS próprias destas telas, sobre o model.js (as mesmas regras do PWA). Ficam globais
/// no motor; cada consulta garante que existam.
private let JS_LISTAS = #"""
if (typeof hjTarefa === 'undefined') {
  // A tarefa gravada, ou a ocorrência prevista de uma repetição (id r-<rep>-<data>), que só existe na tela.
  globalThis.hjTarefa = id => {
    const t = state.tasks[id];
    if (t) return t.deleted ? null : t;
    const m = /^r-.+-(\d{4}-\d{2}-\d{2})$/.exec(id);
    return m ? tasksForDay(state, m[1]).find(x => x.id === id) || null : null;
  };
  globalThis.hjCampos = t => { const {id, ...f} = t; return f; };
  globalThis.hjLinhas = list => list.map(t => ({t, p: taskSteps(state, t), d: !!taskDetails(state, t), v: !state.tasks[t.id]}));
  // No app a Agenda não é aba (fica no Calendário): as reuniões aparecem no Hoje, ligada ou não no PWA.
  globalThis.hjDoDia = date => tasksForDay(state, date);
  globalThis.hjAlternar = id => {
    const t = hjTarefa(id);
    if (!t) return [];
    if (!state.tasks[id]) return [{collection: 'tasks', id, patch: {...hjCampos(t), done: true}}];
    return taskDoneOps(state, t, !t.done);
  };
  globalThis.hjGravar = id => { const t = hjTarefa(id); return t && !state.tasks[id] ? [{collection: 'tasks', id, patch: hjCampos(t)}] : []; };
  globalThis.hjPasso = (id, text) => {
    const task = hjTarefa(id);
    if (!task) return [];
    const steps = taskSteps(state, task), order = steps.reduce((n, s) => Math.max(n, (s.order ?? 0) + 1), 0);
    return [...hjGravar(id), {collection: 'steps', id: uid(), patch: {task: origin(task), text, done: false, order}}, ...(task.done ? [{collection: 'tasks', id: task.id, patch: {done: false}}] : [])];
  };
  globalThis.hjSecao = (id, section, today) => {
    const t = hjTarefa(id), shown = !state.tasks[id];
    if (!t || t.section === section) return null;
    const ops = [{collection: 'tasks', id, patch: shown ? {...hjCampos(t), section} : {section}}];
    // Como no formulário: a ocorrência de hoje leva a repetição junto para os próximos dias.
    const r = t.date === today && t.repeat && state.repeats[t.repeat];
    if (r && !r.deleted) ops.push({collection: 'repeats', id: t.repeat, patch: {section}});
    const undo = [{collection: 'tasks', id, patch: {section: t.section}}, ...(ops[1] ? [{...ops[1], patch: {section: r.section}}] : [])];
    return {ops, undo};
  };
  globalThis.hjDia = (id, date, today) => {
    const t = hjTarefa(id), shown = !state.tasks[id];
    if (!t || t.date === date) return null;
    // A ocorrência movida deixa a repetição; a que vem de um dia passado volta como não feita.
    const patch = {date, ...(t.repeat ? {repeat: ''} : {}), ...(t.date && t.date < today && date >= today ? {done: false} : {})};
    const undo = {date: t.date, ...(t.repeat ? {repeat: t.repeat} : {}), ...('done' in patch ? {done: !!t.done} : {})};
    return {ops: [{collection: 'tasks', id, patch: shown ? {...hjCampos(t), ...patch} : patch}, ...(t.repeat ? detailsCarryOps(state, detailsKey(t), origin(t)) : [])], undo: [{collection: 'tasks', id, patch: undo}]};
  };
  globalThis.hjExcluir = ids => {
    const ops = [], undo = [];
    for (const id of ids) {
      const t = hjTarefa(id);
      if (!t) continue;
      if (!state.tasks[id]) {
        // A ocorrência prevista é gravada já excluída: some só deste dia.
        // Excluído fica excluído (model.js: apply): desfazer traz uma cópia, que segue ligada à repetição.
        ops.push({collection: 'tasks', id, patch: {...hjCampos(t), deleted: true}});
        undo.push({collection: 'tasks', id: uid(), patch: {...hjCampos(t), from: t.from || id}});
      } else {
        // Excluído fica excluído; desfazer traz uma cópia (com a origem, que guarda os passos).
        const {id: _, deleted, ...rest} = t;
        ops.push({collection: 'tasks', id, patch: {deleted: true}});
        undo.push({collection: 'tasks', id: uid(), patch: {...rest, from: rest.from || id}});
      }
    }
    return {ops, undo};
  };
  // Uma ocorrência que sai do seu dia deixa a repetição e leva os detalhes, como em hjDia:
  // ligada à regra, salvar a tarefa depois no formulário apagaria a regra.
  const hjSoltar = t => t.repeat ? detailsCarryOps(state, detailsKey(t), origin(t)) : [];
  globalThis.hjParaHoje = (ids, today) => ids.map(id => state.tasks[id]).filter(t => t && !t.deleted)
    .flatMap(t => [{collection: 'tasks', id: t.id, patch: {date: today, done: false, ...(t.repeat ? {repeat: ''} : {})}}, ...hjSoltar(t)]);
  globalThis.hjParaBacklog = id => {
    const t = hjTarefa(id);
    if (!t) return [];
    const patch = {date: '', done: false, ...(t.repeat ? {repeat: ''} : {})};
    return [{collection: 'tasks', id, patch: state.tasks[id] ? patch : {...hjCampos(t), ...patch}}, ...hjSoltar(t)];
  };
  globalThis.hjTrazer = (date, today) => {
    const tasks = pendingOn(state, date);
    return [...carryOps(tasks, today), {collection: 'days', id: date, patch: {date, reviewed: true}}];
  };
}
"""#

/// Uma operação lida do JS (para gravar ou guardar como Desfazer).
struct OpLida: Decodable {
    var collection: String, id: String, patch: [String: J]
    var op: Op { Op(collection, id, patch) }
}
private struct OpsComDesfazer: Decodable { var ops: [OpLida]; var undo: [OpLida] }

/// Uma tarefa com o que a linha mostra: passos, se tem detalhes, se é só prevista.
struct LinhaDia: Decodable, Identifiable, Hashable {
    var t: Tarefa
    var p: [Passo]
    var d: Bool
    var v: Bool
    var id: String { t.id }
    var feitos: Int { p.filter(\.done).count }
}

/// O dia de `date` "AAAA-MM-DD" de uma ocorrência prevista ("r-<rep>-<data>").
func diaDaOcorrencia(_ id: String) -> String? {
    guard id.hasPrefix("r-"), id.count > 13 else { return nil }
    let d = String(id.suffix(10))
    return d.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil ? d : nil
}

// MARK: - Consultas

extension Loja {
    fileprivate func prepararListas() { motor.rodar(JS_LISTAS) }

    /// As tarefas de um dia (com as previstas das repetições e as reuniões).
    func listasDoDia(_ data: String) -> [LinhaDia] {
        prepararListas()
        return ler("hjLinhas(hjDoDia(\(js(data))))", [])
    }
    /// Linhas para uma expressão JS que devolve tarefas.
    func listasLinhas(_ expr: String) -> [LinhaDia] {
        prepararListas()
        return ler("hjLinhas(\(expr))", [])
    }
    func listasTarefa(_ id: String) -> Tarefa? {
        prepararListas()
        return lerTalvez("hjTarefa(\(js(id)))")
    }
}

// MARK: - Gravações

/// Os gestos sobre tarefas, gravados como o PWA grava.
@MainActor
struct AcoesListas {
    let loja: Loja

    private func ops(_ expr: String) -> [Op] {
        loja.motor.rodar(JS_LISTAS)
        return ((loja.motor.valor(expr) as [OpLida]?) ?? []).map(\.op)
    }
    private func comDesfazer(_ expr: String) -> OpsComDesfazer? {
        loja.motor.rodar(JS_LISTAS)
        return loja.motor.valor(expr)
    }

    func alternar(_ id: String) {
        EstadoListas.shared.assentar(id)
        loja.commit(ops("hjAlternar(\(js(id)))"))
    }

    func alternarPasso(tarefa: String, passo: String) {
        // Ocorrência prevista: grava a tarefa antes.
        let antes = ops("hjGravar(\(js(tarefa)))")
        loja.motor.rodar(JS_LISTAS)
        let marcar: [OpLida] = loja.motor.valor("(t => t ? stepToggleOps(state, t, \(js(passo))) : [])(hjTarefa(\(js(tarefa))))") ?? []
        EstadoListas.shared.assentar(passo)
        if marcar.contains(where: { $0.collection == "tasks" }) { EstadoListas.shared.assentar(tarefa) }
        loja.commit(antes + marcar.map(\.op))
    }

    func adicionarPasso(_ tarefa: String, _ texto: String) {
        let t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        loja.commit(ops("hjPasso(\(js(tarefa)), \(js(String(t.prefix(500)))))"))
    }

    func moverParaSecao(_ id: String, _ secao: String) {
        guard let r = comDesfazer("hjSecao(\(js(id)), \(js(secao)), \(js(loja.hoje)))"), !r.ops.isEmpty else { return }
        loja.commit(r.ops.map(\.op))
        let undo = r.undo.map(\.op)
        loja.avisar("Movida para \(loja.nomeDaSecao(secao)).") { [loja] in loja.commit(undo) }
    }

    /// "hoje", "amanhã", "qui, 5 de nov"
    func rotuloDestino(_ data: String) -> String {
        data == loja.hoje ? "hoje" : data == Datas.somar(loja.hoje, dias: 1) ? "amanhã" : diaCurto(data)
    }

    func moverParaDia(_ id: String, _ data: String) {
        guard let r = comDesfazer("hjDia(\(js(id)), \(js(data)), \(js(loja.hoje)))"), !r.ops.isEmpty else { return }
        loja.commit(r.ops.map(\.op))
        EstadoListas.shared.soltou()
        let undo = r.undo.map(\.op)
        loja.avisar("Movida para \(rotuloDestino(data)).") { [loja] in loja.commit(undo) }
    }

    func moverParaHoje(_ ids: [String]) {
        mover(ids, paraHoje: true)
    }

    func moverParaBacklog(_ id: String) {
        mover([id], paraHoje: false)
    }

    /// A inversa guarda apenas os campos que o movimento altera, inclusive em lote.
    private func mover(_ ids: [String], paraHoje: Bool) {
        guard let primeiro = ids.first else { return }
        let operacoes = ops(paraHoje ? "hjParaHoje(\(js(ids)), \(js(loja.hoje)))" : "hjParaBacklog(\(js(primeiro)))")
        let inversa = operacoes.filter { $0.collection == "tasks" }.compactMap { op -> Op? in
            guard let t = loja.listasTarefa(op.id) else { return nil }
            return Op("tasks", t.id, ["date": .s(t.date), "done": .b(t.done), "repeat": .s(t.repeat)])
        }
        guard !inversa.isEmpty else { return }
        loja.commit(operacoes)
        let n = inversa.count
        let texto = paraHoje ? (n == 1 ? "Tarefa movida para hoje." : "\(n) tarefas movidas para hoje.") : "Tarefa movida para o Backlog."
        loja.avisar(texto) { [weak loja] in loja?.commit(inversa) }
    }

    func excluir(_ ids: [String]) {
        guard let r = comDesfazer("hjExcluir(\(js(ids)))"), !r.ops.isEmpty else { return }
        let previstas = ids.allSatisfy { loja.lerTalvez("state.tasks[\(js($0))] ? 1 : null") as Int? == nil }
        loja.commit(r.ops.map(\.op))
        let undo = r.undo.map(\.op), n = r.ops.count
        let texto = previstas ? "Excluída só neste dia." : n == 1 ? "Tarefa excluída." : "\(n) tarefas excluídas."
        loja.avisar(texto) { [loja] in
            loja.commit(undo)
            loja.avisar("Exclusão desfeita.")
        }
    }

    /// Traz as pendentes de um dia passado para hoje e marca o dia como revisto.
    func trazer(de data: String) {
        let o = ops("hjTrazer(\(js(data)), \(js(loja.hoje)))")
        let n = o.count - 1
        guard n > 0 else { return }
        loja.commit(o)
        loja.avisar(n == 1 ? "1 tarefa trazida para hoje." : "\(n) tarefas trazidas para hoje.")
    }

    func ignorar(_ data: String) {
        loja.commit("days", data, ["date": .s(data), "reviewed": true])
    }

    func copiarId(_ id: String) {
        UIPasteboard.general.string = id
        loja.avisar("Id da tarefa copiado.")
    }

    /// Ocorrência prevista: grava antes de abrir no formulário, para ela poder mudar sozinha.
    func gravarSePrevista(_ id: String) {
        let o = ops("hjGravar(\(js(id)))")
        if !o.isEmpty { loja.commit(o) }
    }
}

// MARK: - Estado de tela

/// O que só este aparelho lembra: quais tarefas mostram os passos, e quais acabaram de ser
/// marcadas (ficam no lugar um instante, para o toque registrar antes de a linha descer).
@MainActor @Observable
final class EstadoListas {
    static let shared = EstadoListas()

    private(set) var abertos: [String]
    private(set) var assentando: Set<String> = []
    /// Pedido para pôr o cursor no "Passo" de uma tarefa.
    var focarPasso: String?
    @ObservationIgnored private var relogio: Task<Void, Never>?

    private init() {
        abertos = UserDefaults.standard.stringArray(forKey: "prumo-passos-abertos") ?? []
    }

    func aberto(_ id: String) -> Bool { abertos.contains(id) }
    func mostrarPassos(_ id: String, _ abrir: Bool? = nil) {
        let abrir = abrir ?? !aberto(id)
        abertos.removeAll { $0 == id }
        if abrir { abertos.append(id) }
        abertos = Array(abertos.suffix(100))
        UserDefaults.standard.set(abertos, forKey: "prumo-passos-abertos")
    }
    func assentar(_ id: String) {
        assentando.insert(id)
        relogio?.cancel()
        relogio = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(duration: 0.42)) { self?.assentando.removeAll() }
        }
    }
    /// A tarefa sendo arrastada agora: com ela, Hoje mostra a faixa da semana para soltar noutro dia.
    private(set) var arrastando: String?

    /// A tarefa que levantou. O `onDrag` é chamado ao segurar, antes de saber se vira arraste ou
    /// menu de contexto; a faixa só aparece quando o arraste começa de fato (`EspiaoArraste`).
    @ObservationIgnored private var levantada: String?
    func arrastar(_ id: String) -> NSItemProvider {
        levantada = id
        return NSItemProvider(object: id as NSString)
    }
    func comecou() {
        guard let levantada else { return }
        withAnimation(.snappy) { arrastando = levantada }
    }
    func soltou() {
        levantada = nil
        withAnimation(.snappy) { arrastando = nil }
    }

    /// Feitas descem para o fim do grupo; a que acabou de mudar fica onde estava um instante.
    func afundada(_ id: String, feito: Bool) -> Bool { assentando.contains(id) ? !feito : feito }
    func ordenar(_ linhas: [LinhaDia]) -> [LinhaDia] {
        let porHora = linhas.enumerated().sorted { a, b in
            let (x, y) = (a.element.t, b.element.t)
            if x.time.isEmpty != y.time.isEmpty { return !x.time.isEmpty }
            if x.time != y.time { return x.time < y.time }
            return a.offset < b.offset
        }.map(\.element)
        return porHora.enumerated().sorted { a, b in
            let (x, y) = (afundada(a.element.id, feito: a.element.t.done), afundada(b.element.id, feito: b.element.t.done))
            return x != y ? !x : a.offset < b.offset
        }.map(\.element)
    }
}

/// O SwiftUI do iOS não avisa quando um arraste começa de fato nem quando acaba (soltou num dia,
/// soltou fora, desistiu). A lista é uma UICollectionView, e o delegado de arraste dela sabe: o
/// espião fica no lugar dele, repassa tudo e avisa `EstadoListas` no começo e no fim.
/// Segurar e abrir o menu de contexto não começa arraste, então a faixa nem aparece.
final class EspiaoArraste: NSObject, UICollectionViewDragDelegate {
    nonisolated(unsafe) weak var original: (any UICollectionViewDragDelegate)?

    /// Põe o espião na lista que contém `view`, se ainda não estiver lá.
    static func vigiar(_ view: UIView) {
        var v: UIView? = view.superview
        while let atual = v, !(atual is UICollectionView) { v = atual.superview }
        guard let lista = v as? UICollectionView else { return }
        guard let atual = lista.dragDelegate, !(atual is EspiaoArraste) else { return }
        let espiao = EspiaoArraste()
        espiao.original = atual
        objc_setAssociatedObject(lista, &chave, espiao, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        lista.dragDelegate = espiao
    }
    nonisolated(unsafe) private static var chave = 0

    nonisolated override func responds(to seletor: Selector!) -> Bool {
        super.responds(to: seletor) || (original?.responds(to: seletor) ?? false)
    }
    nonisolated override func forwardingTarget(for seletor: Selector!) -> Any? {
        original?.responds(to: seletor) == true ? original : nil
    }

    func collectionView(_ cv: UICollectionView, itemsForBeginning session: any UIDragSession, at indexPath: IndexPath) -> [UIDragItem] {
        original?.collectionView(cv, itemsForBeginning: session, at: indexPath) ?? []
    }
    func collectionView(_ cv: UICollectionView, dragSessionWillBegin session: any UIDragSession) {
        original?.collectionView?(cv, dragSessionWillBegin: session)
        EstadoListas.shared.comecou()
    }
    func collectionView(_ cv: UICollectionView, dragSessionDidEnd session: any UIDragSession) {
        original?.collectionView?(cv, dragSessionDidEnd: session)
        EstadoListas.shared.soltou()
    }
}

/// Uma vista invisível numa linha da lista, só para pôr o `EspiaoArraste` na lista.
struct SondaArraste: UIViewRepresentable {
    func makeUIView(context: Context) -> Sonda { Sonda() }
    func updateUIView(_ uiView: Sonda, context: Context) {}
    final class Sonda: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { EspiaoArraste.vigiar(self) }
        }
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
    }
}

// MARK: - Folhas

/// O que as telas de tarefas abrem por cima.
enum FolhaListas: Identifiable {
    case editar(String)
    case nova(quando: String, data: String? = nil, reuniao: Bool = false)
    case repeticao(String)
    case afazer(String)
    case escolherData(String)

    var id: String {
        switch self {
        case .editar(let id): "e-\(id)"
        case .nova(let q, let d, let r): "n-\(q)-\(d ?? "")-\(r)"
        case .repeticao(let id): "r-\(id)"
        case .afazer(let id): "a-\(id)"
        case .escolherData(let id): "d-\(id)"
        }
    }
}

extension EnvironmentValues {
    /// Abre uma folha na tela onde a linha está.
    @Entry var abrirFolhaListas: (FolhaListas) -> Void = { _ in }
    /// O Backlog põe "Selecionar" no menu da tarefa.
    @Entry var selecionarNoBacklog: ((String) -> Void)? = nil
}

/// As folhas, presas à tela que as abre.
struct FolhasListas: ViewModifier {
    @Binding var folha: FolhaListas?
    @Environment(Loja.self) private var loja

    func body(content: Content) -> some View {
        content
            .environment(\.abrirFolhaListas) { f in folha = f }
            .sheet(item: $folha) { f in
                switch f {
                case .editar(let id): TarefaSheet(id: id)
                case .nova(let quando, let data, let reuniao): TarefaSheet(quando: quando, data: data, reuniao: reuniao)
                case .repeticao(let id): TarefaSheet(repeticao: id)
                case .afazer(let id): AfazerSheet(id: id)
                case .escolherData(let id): EscolherDataSheet(id: id)
                }
            }
    }
}

extension View {
    func folhasListas(_ folha: Binding<FolhaListas?>) -> some View { modifier(FolhasListas(folha: folha)) }
}
