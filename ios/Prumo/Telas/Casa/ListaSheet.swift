import SwiftUI

/// Criar, renomear ou excluir uma lista da Casa (app.js: listSheet). `aoCriar` recebe o id da
/// lista nova (para abri-la); `aoExcluir` sai da página da lista.
struct ListaSheet: View {
    var id: String? = nil
    var aoCriar: ((String) -> Void)? = nil
    var aoExcluir: (() -> Void)? = nil
    @Environment(Loja.self) private var loja
    @Environment(\.dismiss) private var fechar
    @State private var nome = ""
    @State private var carregado = false
    @State private var confirmar = false
    @FocusState private var foco: Bool

    private var existe: Bool { id.map { loja.listaExiste($0) } ?? false }
    private var quantos: Int { id.map { loja.lerNumero("liveChores(state, \(js($0))).length") } ?? 0 }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Nome (ex.: Viagem, Presentes)", text: $nome)
                    .focused($foco)
                    .onSubmit(salvar)
                    .onChange(of: nome) { _, v in if v.count > 60 { nome = String(v.prefix(60)) } }
                if existe, let id {
                    let n = quantos
                    let rotulo = "Excluir lista\(n > 0 ? " e \(plural(n, "item", "itens"))" : "")"
                    Section {
                        Button(rotulo, role: .destructive) { confirmar = true }
                            .frame(maxWidth: .infinity)
                            .confirmationDialog("Excluir a lista \(loja.nomeDaLista(id))\(n > 0 ? " e \(plural(n, "item", "itens"))" : "") para todos?",
                                                isPresented: $confirmar, titleVisibility: .visible) {
                                Button(rotulo, role: .destructive) { excluir(id) }
                            }
                    }
                }
            }
            .fundoPrumo()
            .navigationTitle(existe ? "Lista" : "Nova lista")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { fechar() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(existe ? "Salvar" : "Criar", action: salvar).disabled(limpo.isEmpty)
                }
            }
            .onAppear {
                guard !carregado else { return }
                carregado = true
                if let id, existe { nome = loja.nomeDaLista(id) } else { foco = true }
            }
        }
        .tint(.amarelo)
        .presentationDetents([.medium])
    }

    private var limpo: String { nome.split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    private func salvar() {
        let n = limpo
        guard !n.isEmpty else { return }
        if let id, existe {
            loja.commit("lists", id, ["name": .s(n)])
            fechar()
        } else {
            let novo = novoId()
            let ordem = (loja.listasDaCasa.map(\.order).max() ?? 0)
            loja.commit("lists", novo, ["name": .s(n), "order": .i(max(0, ordem) + 1)])
            fechar()
            aoCriar?(novo)
        }
    }

    private func excluir(_ id: String) {
        let afazeres: [String] = loja.ler("liveChores(state, \(js(id))).map(c => c.id)", [])
        loja.commit([Op("lists", id, ["deleted": true])] + afazeres.map { Op("chores", $0, ["deleted": true]) })
        fechar()
        aoExcluir?()
    }
}
