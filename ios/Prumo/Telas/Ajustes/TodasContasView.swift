import SwiftUI

/// Ajustes → Todas as contas (app.js: viewAllBills): uma linha por conta, as que se repetem e as
/// avulsas ainda não pagas, sem limite de data. Busca pelo nome e filtra por tipo. Tocar abre a
/// conta pelo catálogo; deslizar ou segurar edita e exclui, com a mesma confirmação da aba Contas.
struct TodasContasView: View {
    @Environment(Loja.self) private var loja
    @State private var busca = ""
    @State private var filtro = "all"
    @State private var aberta: ContaAberta?
    @State private var excluir: ExclusaoConta?

    private struct ContaAberta: Identifiable { var id: String }

    var body: some View {
        let linhas: [LinhaConta] = loja.contasLer("todas(\(js(busca)), \(js(filtro)))", [])
        List {
            FaixaStatus()
            Picker("Filtrar contas", selection: $filtro) {
                Text("Todas").tag("all")
                Text("Recorrentes").tag("recurring")
                Text("Avulsas").tag("single")
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0))
            if linhas.isEmpty {
                Vazio(texto: !busca.isEmpty || filtro != "all" ? "Nenhuma conta encontrada." : "Nenhuma conta cadastrada.")
            } else {
                Section {
                    ForEach(linhas) { b in
                        Button { aberta = ContaAberta(id: b.id) } label: { linha(b) }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing) {
                                Button("Excluir", systemImage: "trash") { pedirExclusao(b.id) }.tint(.red)
                                Button("Editar", systemImage: "pencil") { aberta = ContaAberta(id: b.id) }.tint(.gray)
                            }
                            .contextMenu {
                                Button("Editar…", systemImage: "pencil") { aberta = ContaAberta(id: b.id) }
                                Divider()
                                Button("Excluir…", systemImage: "trash", role: .destructive) { pedirExclusao(b.id) }
                            }
                    }
                } header: {
                    Text("\(plural(linhas.count, "conta", "contas")) · sem limite de data").textCase(nil)
                }
                .listRowBackground(Color.grupo)
            }
        }
        .fundoPrumo()
        .searchable(text: $busca, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar conta")
        .navigationTitle("Todas as contas")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $aberta) { ContaSheet(id: $0.id, doCatalogo: true) }
        .confirmarExclusaoConta($excluir)
    }

    private func pedirExclusao(_ id: String) {
        excluir = loja.contasTalvez("exclusao(\(js(id)), true)")
    }

    private func linha(_ b: LinhaConta) -> some View {
        LinhaComValor {
            VStack(alignment: .leading, spacing: 3) {
                Text(b.text).foregroundStyle(.white)
                Text(b.regra).font(.footnote).foregroundStyle(Color.secundario)
                Text(b.quando).font(.footnote).foregroundStyle(b.atrasada ? Color.atrasado : Color.amarelo)
                if !b.cartao.isEmpty { Text(b.cartao).font(.footnote).foregroundStyle(Color.secundario) }
            }
        } valor: {
            ValorConta(centavos: b.amount).font(.subheadline).foregroundStyle(.white)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}
