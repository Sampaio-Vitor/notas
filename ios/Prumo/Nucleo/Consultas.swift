import Foundation

// Consultas usadas por mais de uma tela. Cada área tem as suas no próprio arquivo.
extension Loja {
    /// Seções na ordem de Ajustes.
    var secoes: [Secao] { ler("sortedSections(state)", []) }
    func nomeDaSecao(_ id: String) -> String {
        secoes.first { $0.id == id }?.name ?? "Sem seção"
    }

    /// Tarefas avulsas planejadas para um dia que passou (ponto vermelho no botão do Backlog).
    var temAtrasadas: Bool { lerBool("overdueTasks(state, \(js(hoje))).length") }
    /// Notas escritas por um agente que a pessoa ainda não abriu.
    var notasNaoVistas: Int { lerNumero("liveMemos(state).filter(memoUnseen).length") }

    /// Há mais de uma pessoa (a Casa mostra quem fez o quê).
    var compartilhado: Bool { pessoas.count > 1 }
    func pessoa(_ id: String) -> Pessoa? { pessoas.first { $0.id == id } }
}
