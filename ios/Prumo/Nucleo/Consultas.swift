import Foundation

// Consultas usadas por mais de uma tela. Cada área tem as suas no próprio arquivo.
extension Loja {
    /// Seções na ordem de Ajustes.
    var secoes: [Secao] { ler("sortedSections(state)", []) }
    func nomeDaSecao(_ id: String) -> String {
        secoes.first { $0.id == id }?.name ?? "Sem seção"
    }

    /// Abas ligadas por esta pessoa (model.js: tabPrefs). Hoje sempre aparece.
    var abasLigadas: [Aba] {
        let p: [String: Bool] = ler("tabPrefs(state)", [:])
        return Aba.allCases.filter { $0 == .hoje || p[$0.rawValue] ?? false }
    }
    /// Com a Agenda ligada, reuniões saem do Hoje.
    var reunioesAParte: Bool { lerBool("tabPrefs(state).reunioes") }

    /// Tarefas avulsas planejadas para um dia que passou (ponto vermelho no Backlog).
    var temAtrasadas: Bool { lerBool("overdueTasks(state, \(js(hoje))).length") }
    /// Notas escritas por um agente que a pessoa ainda não abriu.
    var notasNaoVistas: Int { lerNumero("liveMemos(state).filter(memoUnseen).length") }

    /// Há mais de uma pessoa (a Casa mostra quem fez o quê).
    var compartilhado: Bool { pessoas.count > 1 }
    func pessoa(_ id: String) -> Pessoa? { pessoas.first { $0.id == id } }
}
