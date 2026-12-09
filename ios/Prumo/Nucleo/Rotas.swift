import SwiftUI

/// As quatro abas, com os ids do PWA (`compras` é a Casa, pelo nome antigo). A Agenda e o
/// Backlog do PWA ficam dentro do Hoje, nos botões do topo.
enum Aba: String, CaseIterable, Hashable {
    case hoje, notas, compras, contas

    var titulo: String {
        switch self {
        case .hoje: "Hoje"
        case .notas: "Notas"
        case .compras: "Casa"
        case .contas: "Contas"
        }
    }
    var icone: String {
        switch self {
        case .hoje: "checkmark.circle"
        case .notas: "doc.text"
        case .compras: "house"
        case .contas: "creditcard"
        }
    }
}

/// Qual aba está aberta e o que abrir nela (links `prumo://` e toques em notificações).
@Observable
final class Rotas {
    var aba: Aba = .hoje
    var ajustesAberto = false
    /// Algo para a aba aberta mostrar ao chegar: ("nota", id), ("lista", id), ("dia", data),
    /// ("backlog", ""), ("agenda", "")...
    var destino: (tipo: String, id: String)?

    /// `prumo://hoje`, `prumo://notas/<id>`, `prumo://casa/<lista>`, `prumo://ajustes`.
    /// `prumo://agenda` e `prumo://backlog` abrem o Hoje com a tela empilhada.
    func abrir(_ url: URL) {
        let partes = ([url.host()] + url.pathComponents.filter { $0 != "/" }).compactMap { $0 }
        guard let primeira = partes.first else { return }
        let resto = partes.dropFirst().first
        switch primeira {
        case "ajustes": ajustesAberto = true
        // Sem dia, volta para hoje e fecha o que estiver empilhado (Backlog, Calendário).
        case "hoje": aba = .hoje; destino = ("dia", resto ?? "")
        case "agenda": aba = .hoje; destino = ("agenda", "")
        case "backlog": aba = .hoje; destino = ("backlog", "")
        case "notas": aba = .notas; if let resto { destino = ("nota", resto) }
        case "casa", "compras": aba = .compras; if let resto { destino = ("lista", resto) }
        case "contas": aba = .contas
        default: break
        }
    }
}
