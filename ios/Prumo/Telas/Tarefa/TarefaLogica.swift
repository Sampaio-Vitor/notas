import Foundation

// A lógica do formulário de tarefa (app.js: taskSheet), separada da view para dar para testar:
// `loja.contextoTarefa(...)` lê o que o formulário precisa ao abrir e monta o estado inicial;
// `loja.salvarTarefaOps(form, contexto)` devolve as operações do Salvar (um lote só), como o
// `form.onsubmit` do PWA; `excluirTarefaOps` e `pararDeRepetirOps` fazem os outros botões.

/// Hoje / Outro dia / Backlog; `dia` é o próprio dia de uma tarefa de dia passado.
enum QuandoTarefa: String, Hashable { case dia, hoje, outroDia, backlog }

/// As opções de Repetir (app.js: repeatKind).
nonisolated enum RegraRepeticao: String, CaseIterable, Hashable {
    case nao, todoDia, diasUteis, escolhidos, quinzenal, mensal
    var titulo: String {
        switch self {
        case .nao: "Não repete"
        case .todoDia: "Todo dia"
        case .diasUteis: "Dias úteis"
        case .escolhidos: "Dias escolhidos"
        case .quinzenal: "A cada 2 semanas"
        case .mensal: "Todo mês"
        }
    }
    /// app.js: repeatKind
    init(_ r: Repeticao?) {
        guard let r else { self = .nao; return }
        if r.monthDay > 0 { self = .mensal }
        else if r.weeks > 1 && !r.days.isEmpty { self = .quinzenal }
        else if r.days == "0123456" { self = .todoDia }
        else if r.days == "12345" { self = .diasUteis }
        else { self = r.days.isEmpty ? .nao : .escolhidos }
    }
    var usaDias: Bool { [.todoDia, .diasUteis, .escolhidos, .quinzenal].contains(self) }
}

/// Um passo na lista do formulário. `id` vazio é passo novo (ainda não gravado).
struct PassoForm: Identifiable, Equatable {
    var id = UUID()
    /// O id gravado; vazio num passo novo.
    var idPasso = ""
    var texto: String
    var feito = false
}

/// O que está nos campos do formulário.
struct FormTarefa: Equatable {
    var texto = ""
    var secao = ""
    var quando: QuandoTarefa = .hoje
    /// A data de Outro dia ("AAAA-MM-DD").
    var data = ""
    var reuniao = false
    /// "HH:MM"; vazio é sem horário.
    var inicio = ""
    var fim = ""
    var regra: RegraRepeticao = .nao
    /// Dias da semana (0 = domingo).
    var dias: Set<Int> = [1, 2, 3, 4, 5]
    /// "A partir de", da repetição a cada 2 semanas.
    var aPartirDe = ""
    var diaDoMes = 1
    var concluida = false
    var passos: [PassoForm] = []
    var novoPasso = ""
    var detalhes = ""
    /// Tarefas do backlog escolhidas para trazer ao dia.
    var trazer: [String] = []

    /// Os dias marcados como o model.js guarda ("135").
    var diasTexto: String { dias.sorted().map(String.init).joined() }
}

/// O que o formulário sabe ao abrir (não muda enquanto ele está aberto).
struct ContextoTarefa {
    var hoje: String
    /// A tarefa editada: gravada ou ocorrência prevista de uma repetição.
    var tarefa: Tarefa?
    /// Todos os campos da tarefa (sem `id`), para gravar uma ocorrência prevista inteira.
    var campos: [String: J] = [:]
    /// A tarefa é uma ocorrência prevista, ainda não gravada.
    var prevista = false
    /// A repetição da tarefa (ou a editada), se ainda existe.
    var repeticao: Repeticao?
    /// `repeatId || task?.repeat || ''` do app.js.
    var idRepeticao = ""
    var editandoRepeticao = false
    /// Uma tarefa de dia passado pode ficar nele, ou ir para hoje, outro dia ou o backlog.
    var diaPassado = ""
    /// Os passos que a tarefa tinha.
    var passos: [Passo] = []
    /// De quem são os detalhes mostrados (model.js: detailsKey); vazio numa tarefa nova.
    var chaveDetalhes = ""
    var detalhes: Detalhes?
    var titulo = "Nova tarefa"
    /// A aba Backlog está ligada.
    var backlogLigado = true
    /// Tarefa nova com backlog: dá para trazer tarefas de lá.
    var podeTrazer = false
    /// Aberto pelo Backlog ("Tarefa salva no backlog." não precisa ser dito lá).
    var abertoNoBacklog = false
    var inicial = FormTarefa()

    var nova: Bool { tarefa == nil && !editandoRepeticao }
    var ehReuniao: Bool { inicial.reuniao }
}

/// O resultado do Salvar: as operações, o aviso a mostrar e, se não dá para salvar, o motivo.
struct SalvarTarefa {
    var ops: [Op] = []
    var mensagem = ""
    var erro: String?
}

/// Uma operação devolvida pelo model.js.
struct OpDoModelo: Decodable {
    var collection: String
    var id: String
    var patch: [String: J]
    var op: Op { Op(collection, id, patch) }
}

/// Repete aparece em Hoje sem dia passado, no próprio dia passado e em Outro dia (menos ao mover
/// uma ocorrência de uma repetição).
func tarefaPodeRepetir(_ quando: QuandoTarefa, _ c: ContextoTarefa) -> Bool {
    if c.editandoRepeticao { return true }
    switch quando {
    case .dia: return true
    case .hoje: return c.diaPassado.isEmpty
    case .outroDia: return (c.tarefa?.repeat ?? "").isEmpty
    case .backlog: return false
    }
}

/// A chave do lembrete da última seção escolhida neste aparelho (app.js: lastSection).
let CHAVE_ULTIMA_SECAO = "tarefa-ultima-secao"

extension Loja {
    // MARK: - Abrir

    /// Monta o contexto e o formulário inicial. Nil quando a tarefa (ou repetição) não existe mais.
    func contextoTarefa(id: String? = nil, repeticao repeatId: String? = nil, quando: String? = nil,
                        data presetData: String? = nil, reuniao: Bool = false, horario: String? = nil,
                        hoje: String? = nil) -> ContextoTarefa? {
        let hoje = hoje ?? self.hoje
        var c = ContextoTarefa(hoje: hoje)
        c.abertoNoBacklog = quando == "backlog"

        // A tarefa: gravada, ou a ocorrência prevista de um dia que ainda não abriu.
        if let id {
            let exprGravada = "(t => t && !t.deleted ? t : null)(own(state.tasks, \(js(id))))"
            var expr = exprGravada
            if lerTalvez(exprGravada) as Tarefa? == nil, id.hasPrefix("r-"), id.count > 13 {
                let dia = String(id.suffix(10))
                expr = "(own(state.tasks, \(js(id))) ? null : tasksForDay(state, \(js(dia))).find(t => t.id === \(js(id))) || null)"
                c.prevista = true
            }
            guard let t: Tarefa = lerTalvez(expr) else {
                // Some a ocorrência prevista (ou a tarefa): edita a repetição, se houver.
                return nil
            }
            c.tarefa = t
            var campos: [String: J] = ler(expr, [:])
            campos["id"] = nil
            campos["deleted"] = nil
            c.campos = campos
        } else if repeatId != nil {
            c.editandoRepeticao = true
        }
        let task = c.tarefa
        let rid = repeatId ?? task?.repeat ?? ""
        c.idRepeticao = rid
        if !rid.isEmpty {
            c.repeticao = lerTalvez("(r => r && !r.deleted ? r : null)(own(state.repeats, \(js(rid))))")
        }
        if c.editandoRepeticao && c.repeticao == nil { return nil }
        let rep = c.repeticao

        let secoes = self.secoes
        let lembrada = UserDefaults.standard.string(forKey: CHAVE_ULTIMA_SECAO) ?? ""
        let ultima = secoes.contains { $0.id == lembrada } ? lembrada : secoes.first?.id ?? ""
        let fonteSecao = c.editandoRepeticao ? rep?.section : task?.section
        let secao = fonteSecao.flatMap { s in secoes.contains { $0.id == s } ? s : nil } ?? ultima

        if !c.editandoRepeticao, let task, !task.date.isEmpty, task.date < hoje { c.diaPassado = task.date }
        let quandoInicial: QuandoTarefa
        if c.editandoRepeticao { quandoInicial = .hoje }
        else if !c.diaPassado.isEmpty { quandoInicial = .dia }
        else if let task { quandoInicial = task.date.isEmpty ? .backlog : task.date > hoje ? .outroDia : .hoje }
        else { quandoInicial = quando == "backlog" ? .backlog : quando == "later" ? .outroDia : .hoje }

        let ehReuniao = c.editandoRepeticao ? rep?.meeting ?? false : task?.meeting ?? reuniao
        let regra = RegraRepeticao(rep)
        let dias = rep != nil && regra != .mensal ? rep!.days : "12345"
        let primeiroDia = regra == .quinzenal && !(rep?.start ?? "").isEmpty ? rep!.start : presetData ?? hoje
        c.titulo = c.editandoRepeticao ? "Editar repetição" : task != nil ? "Editar tarefa" : ehReuniao ? "Nova reunião" : "Nova tarefa"

        // O Backlog sempre existe no app (botão no topo do Hoje), seja qual for a aba no PWA.
        c.backlogLigado = true
        c.podeTrazer = c.nova && c.backlogLigado && lerBool("live(state, 'tasks').some(t => t.date === '')")

        if let task {
            c.passos = ler("taskSteps(state, \(js(["id": task.id, "from": task.from])))", [])
        }
        c.chaveDetalhes = c.editandoRepeticao ? "rep-\(rid)" : task.map { $0.repeat.isEmpty ? $0.origem : "rep-\($0.repeat)" } ?? ""
        if !c.chaveDetalhes.isEmpty { c.detalhes = lerTalvez("detailsAt(state, \(js(c.chaveDetalhes)))") }

        var f = FormTarefa()
        f.texto = (c.editandoRepeticao ? rep?.text : task?.text) ?? ""
        f.secao = secao
        f.quando = quandoInicial
        let amanha = Datas.somar(hoje, dias: 1)
        let dataLater = quandoInicial == .outroDia ? (task?.date ?? presetData ?? amanha) : amanha
        f.data = dataLater > hoje ? dataLater : amanha
        f.reuniao = ehReuniao
        let inicio = (c.editandoRepeticao ? rep?.time : task?.time) ?? horario ?? ""
        f.inicio = inicio.isEmpty ? (horario ?? "") : inicio
        let fimGravado = (c.editandoRepeticao ? rep?.end : task?.end) ?? ""
        f.fim = f.inicio.isEmpty ? "" : fimDe(time: f.inicio, end: fimGravado)
        f.regra = regra
        f.dias = Set(dias.compactMap { Int(String($0)) })
        f.aPartirDe = primeiroDia
        f.diaDoMes = (rep?.monthDay ?? 0) > 0 ? rep!.monthDay : Datas.dia(hoje)
        f.concluida = task?.done ?? false
        // Os feitos ficam embaixo, como na lista.
        let ordenados = c.passos.filter { !$0.done } + c.passos.filter(\.done)
        f.passos = ordenados.map { PassoForm(idPasso: $0.id, texto: $0.text, feito: $0.done) }
        f.detalhes = c.detalhes?.body ?? ""
        c.inicial = f
        return c
    }

    // MARK: - Salvar

    /// As operações do Salvar (app.js: taskSheet → form.onsubmit), num lote só.
    func salvarTarefaOps(_ f: FormTarefa, _ c: ContextoTarefa, gerarId: () -> String = { novoId() }) -> SalvarTarefa {
        let hoje = c.hoje
        let task = c.tarefa
        let value = f.texto.trimmingCharacters(in: .whitespacesAndNewlines)
        let chosenWhen: QuandoTarefa = c.editandoRepeticao ? .hoje : f.quando
        let pulling = chosenWhen != .backlog && !f.trazer.isEmpty && c.podeTrazer
        if value.isEmpty && !pulling { return SalvarTarefa(erro: "Escreva a tarefa.") }
        let onDay = chosenWhen == .dia, onToday = chosenWhen == .hoje, dated = chosenWhen != .backlog
        let pastDay = c.diaPassado
        let leavingPast = !pastDay.isEmpty && !onDay
        let later = chosenWhen == .outroDia ? f.data : ""
        if chosenWhen == .outroDia && !(later > hoje) { return SalvarTarefa(erro: "Escolha uma data a partir de amanhã.") }

        // As trazidas mantêm a seção e o horário; só o dia muda.
        let pulled = pulling ? f.trazer.filter { lerBool("(t => t && !t.deleted && t.date === '')(own(state.tasks, \(js($0))))") } : []
        let pullOps = pulled.map { Op("tasks", $0, ["date": .s(later.isEmpty ? hoje : later), "done": false]) }
        let pullMessage = pulled.isEmpty ? "" :
            "\(pulled.count == 1 ? "1 tarefa trazida" : "\(pulled.count) tarefas trazidas") para \(later.isEmpty ? "hoje" : proximoDia(later, hoje: hoje))."
        if value.isEmpty { return SalvarTarefa(ops: pullOps, mensagem: pullMessage) }

        let time = dated ? f.inicio : ""
        let meeting = dated && f.reuniao
        let end = time.isEmpty ? "" : (f.fim.isEmpty ? fimDe(time: time, end: "") : f.fim)
        if !end.isEmpty && end <= time { return SalvarTarefa(erro: "O fim precisa ser depois do início.") }
        let rule = f.regra
        let chosen = f.diasTexto
        let taskRepeat = task?.repeat ?? ""
        let wantsRepeat = (onDay || (onToday && pastDay.isEmpty) || (!later.isEmpty && taskRepeat.isEmpty))
            && (rule == .mensal || (rule != .nao && !chosen.isEmpty))
        // Uma repetição marcada para outro dia começa nele; editar mantém o início que ela tinha.
        var start = !later.isEmpty ? later : c.repeticao?.start ?? ""
        if wantsRepeat && rule == .quinzenal {
            let from = !later.isEmpty ? later : f.aPartirDe
            if from.isEmpty { return SalvarTarefa(erro: "Escolha a partir de quando repete.") }
            start = from
            var guarda = 0
            while !chosen.contains(String(Datas.diaDaSemana(start))) && guarda < 7 { start = Datas.somar(start, dias: 1); guarda += 1 }
        }

        var ops: [Op] = []
        var owner = ""
        var rid = c.idRepeticao
        var template: [String: J]?
        if (!later.isEmpty || leavingPast) && !taskRepeat.isEmpty {
            // Mover uma ocorrência para outro dia deixa a repetição em paz.
            rid = ""
        } else if wantsRepeat {
            if rid.isEmpty { rid = gerarId() }
            let t: [String: J] = [
                "text": .s(value), "section": .s(f.secao), "time": .s(time), "end": .s(end),
                "days": .s(rule == .mensal ? "" : chosen), "monthDay": .i(rule == .mensal ? f.diaDoMes : 0),
                "weeks": .i(rule == .quinzenal ? 2 : 1), "start": .s(start), "meeting": .b(meeting),
            ]
            template = t
            ops.append(Op("repeats", rid, t))
        } else if !rid.isEmpty {
            ops.append(Op("repeats", rid, ["deleted": true]))
            rid = ""
        }

        var message = ""
        if !later.isEmpty && later != task?.date { message = "Agendada para \(proximoDia(later, hoje: hoje))." }
        else if leavingPast { message = onToday ? "Tarefa movida para hoje." : "Tarefa movida para o backlog." }

        let campos: (String) -> [String: J] = { date in
            ["text": .s(value), "section": .s(f.secao), "time": .s(time), "end": .s(end), "meeting": .b(meeting), "repeat": .s(rid), "date": .s(date)]
        }
        if !c.editandoRepeticao && !later.isEmpty && wantsRepeat, let template {
            // A repetição cria a tarefa de cada dia, a primeira também.
            let first = repeteEm(template, later) ? later : proximaOcorrencia(template, hoje: hoje)
            if let task {
                ops.append(Op("tasks", task.id, ["deleted": true]))
                if first == later {
                    owner = "r-\(rid)-\(later)"
                    var p = campos(later); p["done"] = false
                    ops.append(Op("tasks", owner, p))
                }
            }
            message = first.map { "Repete a partir de \(proximoDia($0, hoje: hoje))." } ?? ""
        } else if !c.editandoRepeticao {
            if let task {
                let date = !later.isEmpty ? later : onDay ? pastDay : onToday ? hoje : ""
                // Trazida de um dia passado, recomeça não feita, a não ser que se marque aqui.
                let done = f.concluida, doneChanged = done != task.done
                var p = campos(date)
                if doneChanged { p["done"] = .b(done) } else if leavingPast { p["done"] = false }
                ops.append(Op("tasks", task.id, p))
                if doneChanged && done {
                    let resto: [OpDoModelo] = ler("taskDoneOps(state, \(js(["id": task.id, "from": task.from])), true).slice(1)", [])
                    ops += resto.map(\.op)
                }
                owner = task.origem
            } else if !later.isEmpty {
                owner = gerarId()
                var p = campos(later); p["repeat"] = ""; p["done"] = false
                ops.append(Op("tasks", owner, p))
            } else if wantsRepeat, let template, !repeteEm(template, hoje) {
                let next = proximaOcorrencia(template, hoje: hoje)
                message = next.map { "Repete a partir de \(proximoDia($0, hoje: hoje))." } ?? ""
            } else {
                let newId = wantsRepeat ? "r-\(rid)-\(hoje)" : gerarId()
                owner = newId
                var p = campos(onToday ? hoje : ""); p["done"] = false
                ops.append(Op("tasks", newId, p))
                if !onToday && !c.abertoNoBacklog { message = "Tarefa salva no backlog." }
            }
        }
        // Uma ocorrência prevista é gravada inteira.
        if c.prevista, let task { ops = completarPrevista(ops, task.id, c.campos) }

        // Os detalhes vão para onde a tarefa fica: a repetição, ou a própria tarefa (a origem).
        let detailsTarget = !rid.isEmpty ? "rep-\(rid)" : owner
        let draft = normalizarDetalhes(f.detalhes)
        var detailsOps: [Op] = []
        if !detailsTarget.isEmpty && draft != (lerTalvez("detailsAt(state, \(js(detailsTarget)))") as Detalhes?)?.body ?? "" {
            detailsOps = [Op("details", detailsTarget, ["body": .s(draft), "edited": .i(agoraMs())])]
        }
        let passos = owner.isEmpty ? [] : passosOps(f, owner: owner, c, gerarId: gerarId)
        return SalvarTarefa(ops: ops + passos + detailsOps + pullOps,
                            mensagem: [message, pullMessage].filter { !$0.isEmpty }.joined(separator: " "))
    }

    /// Os passos do formulário, na ordem, contra os que a tarefa tinha (app.js: stepOps). O que
    /// ficou em "Adicionar passo" conta também; passo deixado vazio sai.
    func passosOps(_ f: FormTarefa, owner: String, _ c: ContextoTarefa, gerarId: () -> String = { novoId() }) -> [Op] {
        let typed = f.novoPasso.trimmingCharacters(in: .whitespacesAndNewlines)
        let rows = (f.passos.map { (id: $0.idPasso, text: $0.texto.trimmingCharacters(in: .whitespacesAndNewlines), done: $0.feito) }
                    + (typed.isEmpty ? [] : [(id: "", text: typed, done: false)])).filter { !$0.text.isEmpty }
        var ops: [Op] = []
        var kept = Set<String>()
        for (order, row) in rows.enumerated() {
            if !row.id.isEmpty, let old = c.passos.first(where: { $0.id == row.id }) {
                kept.insert(row.id)
                if old.text != row.text || old.order != order || old.task != owner || old.done != row.done {
                    ops.append(Op("steps", row.id, ["text": .s(row.text), "order": .i(order), "task": .s(owner), "done": .b(row.done)]))
                }
            } else {
                ops.append(Op("steps", gerarId(), ["task": .s(owner), "text": .s(row.text), "done": .b(row.done), "order": .i(order)]))
            }
        }
        for s in c.passos where !kept.contains(s.id) { ops.append(Op("steps", s.id, ["deleted": true])) }
        // Um passo novo em aberto quer dizer que a tarefa ainda não terminou.
        if let task = c.tarefa, task.done, owner == task.origem, rows.contains(where: { $0.id.isEmpty && !$0.done }) {
            ops.append(Op("tasks", task.id, ["done": false]))
        }
        return ops
    }

    // MARK: - Outros botões

    /// Excluir (só este dia, numa repetição). Devolve também o Desfazer, que traz uma cópia de
    /// volta (um registro apagado não volta), como o deleteTasks do PWA.
    func excluirTarefaOps(_ c: ContextoTarefa, gerarId: () -> String = { novoId() }) -> (ops: [Op], mensagem: String, desfazer: [Op]) {
        guard let task = c.tarefa else { return ([], "", []) }
        var ops = [Op("tasks", task.id, ["deleted": true])]
        if c.prevista { ops = completarPrevista(ops, task.id, c.campos) }
        var copia = c.campos
        copia["from"] = .s(task.origem)
        let mensagem = !task.repeat.isEmpty ? "Excluída só neste dia." : task.meeting ? "Reunião excluída." : "Tarefa excluída."
        return (ops, mensagem, [Op("tasks", gerarId(), copia)])
    }

    /// Parar de repetir: a repetição sai e a tarefa fica, com os detalhes dela.
    func pararDeRepetirOps(_ c: ContextoTarefa) -> [Op] {
        guard !c.idRepeticao.isEmpty else { return [] }
        var ops = [Op("repeats", c.idRepeticao, ["deleted": true])]
        if let task = c.tarefa, !c.editandoRepeticao {
            ops.append(Op("tasks", task.id, ["repeat": ""]))
            let leva: [OpDoModelo] = ler("detailsCarryOps(state, \(js(c.chaveDetalhes)), \(js(task.origem)))", [])
            ops += leva.map(\.op)
            if c.prevista { ops = completarPrevista(ops, task.id, c.campos) }
        }
        return ops
    }

    /// Marcar uma caixa nos detalhes (model.js: toggleMemoTask); nil se a linha não é caixa.
    func marcarCaixaDetalhes(_ texto: String, linha: Int) -> String? {
        lerTalvez("toggleMemoTask(\(js(texto)), \(linha))")
    }

    // MARK: - Apoio

    func repeteEm(_ r: [String: J], _ dia: String) -> Bool { lerBool("repeatsOn(\(js(r)), \(js(dia)))") }
    /// O próximo dia (depois de hoje) em que a repetição cai (app.js: nextOccurrence).
    func proximaOcorrencia(_ r: [String: J], hoje: String) -> String? {
        lerTalvez("(r => { for (let i = 1; i <= 400; i++) { const d = shiftDay(\(js(hoje)), i); if (repeatsOn(r, d)) return d; } return null; })(\(js(r)))")
    }
    /// A frase sob Repetir: quando começa (ou a próxima vez, numa repetição que já existe).
    func fraseProxima(_ f: FormTarefa, _ c: ContextoTarefa) -> String {
        guard f.regra != .nao, f.regra == .mensal || !f.dias.isEmpty else { return "" }
        let quando: QuandoTarefa = c.editandoRepeticao ? .hoje : f.quando
        guard tarefaPodeRepetir(quando, c) else { return "" }
        let outro = quando == .outroDia
        var start = outro ? f.data : c.repeticao?.start ?? ""
        if f.regra == .quinzenal {
            start = outro ? f.data : f.aPartirDe
            var g = 0
            while !start.isEmpty && !f.diasTexto.contains(String(Datas.diaDaSemana(start))) && g < 7 { start = Datas.somar(start, dias: 1); g += 1 }
        }
        let t: [String: J] = ["days": .s(f.regra == .mensal ? "" : f.diasTexto), "monthDay": .i(f.regra == .mensal ? f.diaDoMes : 0),
                              "weeks": .i(f.regra == .quinzenal ? 2 : 1), "start": .s(start)]
        let comeca = outro || c.repeticao == nil
        let base = outro ? f.data : c.hoje
        if comeca && repeteEm(t, base) { return "Começa \(base == c.hoje ? "hoje" : proximoDia(base, hoje: c.hoje))." }
        guard let prox = proximaOcorrencia(t, hoje: c.hoje) else { return "" }
        return "\(comeca ? "Começa" : "Próxima:") \(proximoDia(prox, hoje: c.hoje))."
    }
}

/// O texto dos detalhes como é gravado: quebras de linha "\n" e sem espaço no fim.
func normalizarDetalhes(_ s: String) -> String {
    var t = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    while let u = t.unicodeScalars.last, CharacterSet.whitespacesAndNewlines.contains(u) { t.unicodeScalars.removeLast() }
    return t
}

/// Põe os campos de uma ocorrência prevista por baixo do primeiro patch dela, para o registro
/// nascer inteiro (app.js: editOccurrence grava a ocorrência antes de editar).
func completarPrevista(_ ops: [Op], _ id: String, _ campos: [String: J]) -> [Op] {
    var ops = ops
    if let i = ops.firstIndex(where: { $0.collection == "tasks" && $0.id == id }) {
        ops[i].patch = campos.merging(ops[i].patch) { _, novo in novo }
    }
    return ops
}

/// Rótulo da repetição (app.js: repeatLabel), para quem quiser mostrar.
func rotuloRepeticao(_ r: Repeticao) -> String {
    switch RegraRepeticao(r) {
    case .mensal: return "Todo mês, dia \(r.monthDay)"
    case .todoDia: return "Todo dia"
    case .diasUteis: return "Dias úteis"
    case .quinzenal: return "A cada \(r.weeks) semanas: " + r.days.compactMap { Int(String($0)) }.map { SEMANA[$0].prefix(3).lowercased() }.joined(separator: ", ")
    default:
        if r.days.count == 1, let d = Int(r.days) { return "\(d == 0 || d == 6 ? "Todo" : "Toda") \(SEMANA[d].lowercased())" }
        return r.days.compactMap { Int(String($0)) }.map { String(SEMANA[$0].prefix(3)) }.joined(separator: ", ")
    }
}
