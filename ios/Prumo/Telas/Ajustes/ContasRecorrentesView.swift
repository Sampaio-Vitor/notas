import SwiftUI

/// Ajustes → Contas recorrentes (app.js: pageMonthly): uma linha por cadeia, com o dia, o ritmo
/// e o valor. Tocar abre a conta pelo catálogo; deslizar ou segurar edita e exclui direto (app.js:
/// billActions), com a mesma confirmação da aba Contas.
struct ContasRecorrentesView: View {
    @Environment(Loja.self) private var loja
    @State private var aberta: ContaAberta?
    @State private var excluir: ExclusaoConta?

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
                            .swipeActions(edge: .trailing) {
                                Button("Excluir", systemImage: "trash") { pedirExclusao(l.b.id) }.tint(.red)
                                Button("Editar", systemImage: "pencil") { aberta = ContaAberta(id: l.b.id) }.tint(.gray)
                            }
                            .contextMenu {
                                Button("Editar…", systemImage: "pencil") { aberta = ContaAberta(id: l.b.id) }
                                Divider()
                                Button("Excluir…", systemImage: "trash", role: .destructive) { pedirExclusao(l.b.id) }
                            }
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
        .confirmarExclusaoConta($excluir)
    }

    private func pedirExclusao(_ id: String) {
        excluir = loja.contasTalvez("exclusao(\(js(id)), true)")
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
