import SwiftUI

/// A lista de compras da Casa (app.js: viewCompras, addItem, itemSheet, itemMenu).
struct ComprasView: View {
    @Environment(Loja.self) private var loja
    @State private var entrada = ""
    @FocusState private var focoEntrada: Bool
    @State private var editando: String?

    private struct Partes: Decodable { var toBuy: [ItemCompra] = []; var inCart: [ItemCompra] = [] }

    var body: some View {
        let p: Partes = loja.casaLer("casa_shopping()", Partes())
        List {
            FaixaStatus()
            if loja.compartilhado {
                LegendaPessoas()
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 4, trailing: 4))
            }
            Section { campo }
            if !p.toBuy.isEmpty {
                Section { ForEach(p.toBuy) { linha($0) } }
            } else if p.inCart.isEmpty {
                Vazio(texto: "Lista vazia.")
            }
            if !p.inCart.isEmpty {
                Section {
                    ForEach(p.inCart) { linha($0) }
                } header: {
                    HStack {
                        Text("No carrinho").font(.headline).foregroundStyle(.white).textCase(nil)
                        Spacer()
                        Button("Limpar") { limparCarrinho(p.inCart) }
                            .font(.subheadline).foregroundStyle(Color.amarelo).textCase(nil)
                    }
                }
            }
        }
        .fundoPrumo()
        .refreshable { await loja.sync() }
        .animation(.default, value: p.toBuy)
        .animation(.default, value: p.inCart)
        .navigationTitle("Compras")
        .sheet(item: Binding(get: { editando.map(IdTexto.init) }, set: { editando = $0?.id })) { e in
            ItemSheet(id: e.id).presentationDetents([.medium, .large])
        }
    }

    private var campo: some View {
        HStack {
            TextField("Adicionar item", text: $entrada)
                .focused($focoEntrada)
                .submitLabel(.return)
                .textInputAutocapitalization(.sentences)
                .onSubmit(adicionar)
                .onChange(of: entrada) { _, v in if v.count > 200 { entrada = String(v.prefix(200)) } }
            if !entrada.isEmpty {
                Button(action: adicionar) { Image(systemName: "plus.circle.fill").font(.title3) }
                    .buttonStyle(.plain).foregroundStyle(Color.amarelo)
                    .accessibilityLabel("Adicionar")
            }
        }
    }

    /// Return adiciona e mantém o teclado aberto para o próximo.
    private func adicionar() {
        let texto = entrada
        entrada = ""
        focoEntrada = true
        DispatchQueue.main.async { focoEntrada = true }
        loja.adicionarItem(texto)
    }

    private func limparCarrinho(_ itens: [ItemCompra]) {
        loja.commit(itens.map { Op("shopping", $0.id, ["listed": false, "done": false]) })
        loja.avisar(itens.count == 1 ? "1 item tirado da lista." : "\(itens.count) itens tirados da lista.")
    }

    private func linha(_ i: ItemCompra) -> some View {
        HStack(spacing: 6) {
            MarcaQuem(feito: i.done, cor: loja.corDaPessoa(i.by), rotulo: "\(i.done ? "Tirar do carrinho" : "Pôr no carrinho"): \(i.text)") {
                loja.alternarCarrinho(i.id)
            }
            Button { editando = i.id } label: {
                Text(i.text)
                    .foregroundStyle(i.done ? Color.secundario : .white)
                    .strikethrough(i.done, color: .secundario)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 14))
        .listRowBackground(Color.grupo)
        .swipeActions(edge: .leading) {
            Button(i.done ? "Tirar" : "Pegar", systemImage: i.done ? "cart.badge.minus" : "cart") { loja.alternarCarrinho(i.id) }
                .tint(.amarelo)
        }
        .swipeActions(edge: .trailing) {
            Button("Remover", systemImage: "trash", role: .destructive) { loja.removerItem(i.id) }.tint(.red)
        }
        .contextMenu {
            Button(i.done ? "Tirar do carrinho" : "Pôr no carrinho", systemImage: "cart") { loja.alternarCarrinho(i.id) }
            Button("Editar…", systemImage: "pencil") { editando = i.id }
            Divider()
            Button("Remover da lista", systemImage: "trash", role: .destructive) { loja.removerItem(i.id) }.tint(.red)
        }
    }
}

/// Editar ou remover um item (app.js: itemSheet).
struct ItemSheet: View {
    var id: String
    @Environment(Loja.self) private var loja
    @Environment(\.dismiss) private var fechar
    @State private var texto = ""
    @State private var inicial: String?

    var body: some View {
        NavigationStack {
            Form {
                FaixaStatus()
                TextField("Item", text: $texto).onSubmit(salvar)
                Section {
                    Button("Remover da lista", role: .destructive) { loja.removerItem(id); fechar() }
                        .frame(maxWidth: .infinity)
                }
            }
            .fundoPrumo()
            .navigationTitle("Editar item")
            .navigationBarTitleDisplayMode(.inline)
            .acoesDeEdicao(alterado: inicial != nil && texto != inicial,
                           podeSalvar: !texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, salvar: salvar)
            .onAppear {
                guard inicial == nil else { return }
                defer { inicial = texto }
                texto = loja.lerTexto("state.shopping[\(js(id))]?.text || ''")
            }
        }
        .tint(.amarelo)
    }

    private func salvar() {
        let t = texto.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !t.isEmpty else { return }
        loja.commit("shopping", id, ["text": .s(String(t.prefix(200)))])
        fechar()
    }
}
