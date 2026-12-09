import SwiftUI

/// As abas, com os ids do PWA (`reunioes` é a Agenda e `compras` é a Casa, pelos nomes antigos
/// guardados nas preferências).
enum Aba: String, CaseIterable, Hashable {
    case hoje, reunioes, backlog, notas, compras, contas

    var titulo: String {
        switch self {
        case .hoje: "Hoje"
        case .reunioes: "Agenda"
        case .backlog: "Backlog"
        case .notas: "Notas"
        case .compras: "Casa"
        case .contas: "Contas"
        }
    }
    var icone: String {
        switch self {
        case .hoje: "checkmark.circle"
        case .reunioes: "calendar"
        case .backlog: "list.bullet"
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
    /// Algo para a aba aberta mostrar ao chegar: ("nota", id), ("lista", id), ("dia", data)...
    var destino: (tipo: String, id: String)?

    /// `prumo://hoje`, `prumo://notas/<id>`, `prumo://casa/<lista>`, `prumo://ajustes`.
    func abrir(_ url: URL) {
        let partes = ([url.host()] + url.pathComponents.filter { $0 != "/" }).compactMap { $0 }
        guard let primeira = partes.first else { return }
        let resto = partes.dropFirst().first
        switch primeira {
        case "ajustes": ajustesAberto = true
        case "hoje": aba = .hoje; if let resto { destino = ("dia", resto) }
        case "agenda": aba = .reunioes
        case "backlog": aba = .backlog
        case "notas": aba = .notas; if let resto { destino = ("nota", resto) }
        case "casa", "compras": aba = .compras; if let resto { destino = ("lista", resto) }
        case "contas": aba = .contas
        default: break
        }
    }
}
