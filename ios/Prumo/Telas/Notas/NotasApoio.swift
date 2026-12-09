import SwiftUI

// Leituras e gravações da aba Notas, com as regras do model.js (seção Notas) e as mesmas
// operações que o app.js manda.

let MEMO_MAX = 50000, MEMO_TITLE_MAX = 200, TRASH_DAYS = 30
/// Os detalhes de uma tarefa (model.js: DETAILS_MAX), em unidades UTF-16 como o servidor conta.
let DETAILS_MAX = 20000

/// Corta um texto em `max` unidades UTF-16 sem partir um caractere (um emoji conta 2 ou mais).
func caber(_ texto: String, _ max: Int) -> String {
    guard texto.utf16.count > max else { return texto }
    var usado = 0, fim = texto.startIndex
    for i in texto.indices {
        let n = texto[i].utf16.count
        if usado + n > max { break }
        usado += n
        fim = texto.index(after: i)
    }
    return String(texto[..<fim])
}

/// Uma nota como a lista mostra: o registro (sem o texto) e o que o model.js calcula dela.
struct LinhaNota: Decodable, Identifiable, Hashable {
    var id: String, section: String, pinned: Bool, agent: String
    var trashed: Int, trashedAgent: String
    var titulo: String, resumo: String, resumoCurto: String
    var feitas: Int, caixas: Int, nova: Bool, quando: Int
    /// Na busca, a linha onde a primeira palavra aparece.
    var linha: String
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Chave.self)
        id = c.s("id"); section = c.s("section"); pinned = c.b("pinned"); agent = c.s("agent")
        trashed = c.i("trashed"); trashedAgent = c.s("trashedAgent")
        titulo = c.s("titulo"); resumo = c.s("resumo"); resumoCurto = c.s("resumoCurto")
        feitas = c.i("feitas"); caixas = c.i("caixas"); nova = c.b("nova"); quando = c.i("quando")
        linha = c.s("linha")
    }
    /// "2 de 5" caixas feitas.
    var progresso: String { caixas > 0 ? "\(feitas) de \(caixas)" : "" }
}

/// Monta a LinhaNota no JS (sem o texto, que pode ter 50 mil caracteres).
private let LINHA_JS = "(({memo: m, line}) => ({id: m.id, section: m.section || '', pinned: !!m.pinned, agent: m.agent || '', trashed: m.trashed || 0, trashedAgent: m.trashedAgent || '', titulo: memoTitle(m), resumo: memoSnippet(m), resumoCurto: memoSnippet(m, 90), feitas: memoTasks(m.body).done, caixas: memoTasks(m.body).total, nova: memoUnseen(m), quando: memoStamp(m), linha: line || ''}))"

extension Loja {
    /// As notas da lista, fixadas primeiro e depois pela última edição, filtradas pela seção e
    /// pela busca (model.js: sortMemos, searchMemos).
    func notasLinhas(secao: String, busca: String) -> [LinhaNota] {
        ler("searchMemos(sortMemos(liveMemos(state)).filter(m => !\(js(secao)) || m.section === \(js(secao))), \(js(busca))).map(\(LINHA_JS))", [])
    }
    var notasTotal: Int { lerNumero("liveMemos(state).length") }
    /// Apagadas nos últimos 30 dias, a mais recente primeiro.
    var notasApagadas: [LinhaNota] {
        ler("trashedMemos(state, Date.now()).map(m => (\(LINHA_JS))({memo: m, line: ''}))", [])
    }
    /// As seções que têm notas, na ordem de Ajustes.
    var secoesDeNotas: [Secao] {
        let usadas = Set(ler("liveMemos(state).map(m => m.section || '')", [String]()))
        return secoes.filter { usadas.contains($0.id) }
    }
    /// A nota, se existe e não foi apagada de vez (pode estar em Apagadas).
    func nota(_ id: String) -> Memo? {
        lerTalvez("(m => m && !m.deleted ? m : null)(own(state.memos, \(js(id))))")
    }
    func buscaVazia(_ q: String) -> Bool { lerTexto("itemKey(\(js(q)))").isEmpty }

    // MARK: Gravação

    func fixarNota(_ id: String, _ fixa: Bool) { commit("memos", id, ["pinned": .b(fixa)]) }
    func secaoDaNota(_ id: String, _ secao: String) { commit("memos", id, ["section": .s(secao)]) }

    /// Apagar manda para Apagadas, com Desfazer.
    func apagarNota(_ id: String) {
        guard let m = nota(id), m.trashed == 0 else { return }
        commit("memos", id, ["trashed": .i(agoraMs())])
        avisar("Nota apagada.") { [weak self] in
            self?.commit("memos", id, ["trashed": 0])
            self?.avisar("Nota recuperada.")
        }
    }
    func recuperarNota(_ id: String) {
        guard let m = nota(id), m.trashed > 0 else { return }
        commit("memos", id, ["trashed": 0])
        avisar("Nota recuperada.")
    }
    /// Apaga de vez: o registro fica (uma alteração atrasada não a traz de volta), sem o texto.
    func apagarDeVez(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        commit(ids.map { Op("memos", $0, ["deleted": true, "title": "", "body": ""]) })
        avisar(ids.count == 1 ? "Nota apagada de vez." : "\(ids.count) notas apagadas de vez.")
    }
    /// Marca a caixa da linha (0-based) e regrava a nota.
    func marcarCaixaDaNota(_ id: String, linha: Int) {
        guard let m = nota(id), m.trashed == 0 else { return }
        guard let corpo: String = lerTalvez("toggleMemoTask(\(js(m.body)), \(linha))") else { return }
        commit("memos", id, ["body": .s(corpo)])
    }
    /// Abrir uma nota que um agente escreveu tira o ponto. A hora nunca é antes da própria nota:
    /// com o relógio do aparelho atrás do servidor, ela ficaria nova para sempre.
    func marcarNotaVista(_ id: String) {
        guard let m = nota(id), m.trashed == 0, lerBool("memoUnseen(own(state.memos, \(js(id))))") else { return }
        commit("memos", id, ["seen": .i(max(agoraMs(), m.edited))])
    }
}

// MARK: - Datas das notas (app.js: memoWhen, memoWhenLong, memoGroups)

private func horaDe(_ d: Date) -> String {
    let c = Datas.calendario.dateComponents([.hour, .minute], from: d)
    return String(format: "%d:%02d", c.hour ?? 0, c.minute ?? 0)
}
private func diaMes(_ d: Date) -> String {
    let c = Datas.calendario.dateComponents([.year, .month, .day], from: d)
    let ano = Datas.calendario.component(.year, from: Date())
    return String(format: "%d/%02d", c.day ?? 1, c.month ?? 1) + (c.year == ano ? "" : String(format: "/%02d", (c.year ?? 0) % 100))
}

/// Na lista: "10:42" hoje, "qua" na última semana, "21/11" antes.
func quandoNota(_ ms: Int, hoje: String) -> String {
    let d = dataDeMs(ms), dia = Datas.chave(d)
    if dia >= hoje { return horaDe(d) }
    if dia > Datas.somar(hoje, dias: -7) { return String(SEMANA[Datas.diaDaSemana(dia)].prefix(3)).lowercased() }
    return diaMes(d)
}
/// Numa frase: "hoje às 10:42", "ontem às 18:05", "em 21 de novembro".
func quandoNotaLongo(_ ms: Int, hoje: String) -> String {
    let d = dataDeMs(ms), dia = Datas.chave(d)
    if dia >= hoje { return "hoje às \(horaDe(d))" }
    if dia == Datas.somar(hoje, dias: -1) { return "ontem às \(horaDe(d))" }
    let ano = Datas.calendario.component(.year, from: d)
    return "em \(Datas.dia(dia)) de \(MESES[Datas.mes(dia) - 1])\(ano == Datas.calendario.component(.year, from: Date()) ? "" : " de \(ano)")"
}
/// Em Apagadas: "hoje", "ontem" ou "21/11".
func quandoApagou(_ ms: Int, hoje: String) -> String {
    let d = dataDeMs(ms), dia = Datas.chave(d)
    if dia >= hoje { return "hoje" }
    if dia == Datas.somar(hoje, dias: -1) { return "ontem" }
    return diaMes(d)
}
/// Quantos dias faltam para sumir de Apagadas.
func diasRestantes(_ trashed: Int) -> String {
    let falta = Double(trashed + TRASH_DAYS * 86_400_000 - agoraMs()) / 86_400_000
    return plural(max(1, Int(falta.rounded(.up))), "dia", "dias")
}

/// Pela última edição: Hoje, Últimos 7 dias, depois mês a mês.
func gruposDeNotas(_ lista: [LinhaNota], hoje: String) -> [(nome: String, itens: [LinhaNota])] {
    let semana = Datas.somar(hoje, dias: -7)
    var grupos: [(nome: String, itens: [LinhaNota])] = []
    for m in lista {
        let dia = Datas.chave(dataDeMs(m.quando))
        let nome = dia >= hoje ? "Hoje" : dia > semana ? "Últimos 7 dias" : nomeMes(String(dia.prefix(7)), hoje: hoje)
        if grupos.last?.nome == nome { grupos[grupos.count - 1].itens.append(m) } else { grupos.append((nome, [m])) }
    }
    return grupos
}

// MARK: - Peças

/// "✦ Claude": quem escreveu (ou apagou), em amarelo.
struct EtiquetaAgente: View {
    var nome: String
    var body: some View {
        Text("\(Image(systemName: "sparkle")) \(nome)")
            .foregroundStyle(Color.amarelo)
    }
}

/// Destinos da pilha da aba Notas.
enum DestinoNotas: Hashable {
    case nota(String)
    case apagadas
}
