import SwiftUI

/// Ajustes → Contas recorrentes (app.js: pageMonthly): uma linha por cadeia, com o dia, o ritmo
/// e o valor. Tocar abre a conta pelo catálogo.
struct ContasRecorrentesView: View {
    @Environment(Loja.self) private var loja
    @State private var aberta: ContaAberta?

    private struct Linha: Decodable { var b: Conta; var every: Int }
    private struct ContaAberta: Identifiable { var id: String }

    var body: some View {
        let linhas: [Linha] = loja.ler(
            "billCatalog(state, \(js(String(loja.hoje.prefix(7))))).filter(b => b.recurring).map(b => ({b, every: billEvery(billRule(state, b))}))",
            [Linha]())
        List {
            if linhas.isEmpty {
                Vazio(texto: "Nenhuma conta se repete.")
            } else {
                Section {
                    ForEach(linhas, id: \.b.id) { l in
                        Button { aberta = ContaAberta(id: l.b.id) } label: { linha(l) }
                            .buttonStyle(.plain)
                    }
                } header: {
                    Text("Voltam no ritmo de cada uma, como não pagas.").textCase(nil)
                }
                .listRowBackground(Color.grupo)
            }
        }
        .fundoPrumo()
        .navigationTitle("Contas recorrentes")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $aberta) { ContaSheet(id: $0.id, doCatalogo: true) }
    }

    private func linha(_ l: Linha) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(l.b.text).foregroundStyle(.white)
                Text((l.b.due > 0 ? "Dia \(l.b.due) · " : "") + ritmo(l.every))
                    .font(.subheadline).foregroundStyle(Color.secundario)
            }
            Spacer()
            Text(dinheiro(l.b.amount)).monospacedDigit().foregroundStyle(.white)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.linha)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    /// app.js: everyLabel
    private func ritmo(_ n: Int) -> String {
        n == 1 ? "Todo mês" : n == 12 ? "Todo ano" : "A cada \(n) meses"
    }
}
