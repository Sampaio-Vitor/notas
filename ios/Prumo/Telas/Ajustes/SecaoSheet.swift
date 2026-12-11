import SwiftUI

/// Nova seção ou renomear (app.js: sectionSheet). Excluir leva à escolha de para onde vão as
/// tarefas e repetições dela (deleteSectionSheet).
struct SecaoSheet: View {
    var id: String?
    @Environment(Loja.self) private var loja
    @Environment(\.dismiss) private var fechar
    @State private var nome = ""
    @State private var inicial: String?
    @State private var excluir = false
    @FocusState private var foco: Bool

    var body: some View {
        let secoes = loja.secoes
        let podeExcluir = id != nil && secoes.count > 1 && secoes.contains { $0.id == id }
        NavigationStack {
            Form {
                FaixaStatus()
                Section {
                    TextField("Nome da seção", text: $nome)
                        .focused($foco)
                        .submitLabel(.done)
                        .onSubmit(salvar)
                        .onChange(of: nome) { _, n in if n.count > 100 { nome = String(n.prefix(100)) } }
                }
                .listRowBackground(Color.grupo)
                if podeExcluir {
                    Section {
                        Button("Excluir seção", role: .destructive) { tentarExcluir() }
                    }
                    .listRowBackground(Color.grupo)
                }
            }
            .fundoPrumo()
            .navigationTitle(id == nil ? "Nova seção" : "Editar seção")
            .navigationBarTitleDisplayMode(.inline)
            .acoesDeEdicao(alterado: inicial != nil && nome != inicial,
                           podeSalvar: !nome.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, salvar: salvar)
            .navigationDestination(isPresented: $excluir) {
                if let id { ExcluirSecaoView(id: id, aoTerminar: { fechar() }) }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            guard inicial == nil else { return }
            defer { inicial = nome }
            if let id { nome = secoes.first { $0.id == id }?.name ?? "" }
            foco = true
        }
    }

    private func salvar() {
        let n = nome.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        if let id {
            if n != loja.secoes.first(where: { $0.id == id })?.name { loja.commit("sections", id, ["name": .s(n)]) }
        } else {
            let ordem = (loja.secoes.map(\.order).max() ?? -1) + 1
            loja.commit("sections", novoId(), ["name": .s(n), "order": .i(max(0, ordem))])
        }
        fechar()
    }

    private func tentarExcluir() {
        guard let id else { return }
        let itens = loja.ajustesItensDaSecao(id)
        if itens.tarefas.isEmpty && itens.repeticoes.isEmpty && itens.notas.isEmpty {
            loja.ajustesExcluirSecao(id, para: nil)
            fechar()
        } else {
            foco = false
            excluir = true
        }
    }
}

/// "3 tarefas e 1 repetição desta seção vão para:" e a lista das outras seções.
struct ExcluirSecaoView: View {
    var id: String
    var aoTerminar: () -> Void
    @Environment(Loja.self) private var loja
    @State private var destino: String?

    var body: some View {
        let outras = loja.secoes.filter { $0.id != id }
        let itens = loja.ajustesItensDaSecao(id)
        let total = itens.tarefas.count + itens.repeticoes.count + itens.notas.count
        let oque = [itens.tarefas.isEmpty ? "" : plural(itens.tarefas.count, "tarefa", "tarefas"),
                    itens.repeticoes.isEmpty ? "" : plural(itens.repeticoes.count, "repetição", "repetições"),
                    itens.notas.isEmpty ? "" : plural(itens.notas.count, "nota", "notas")]
            .filter { !$0.isEmpty }.joined(separator: " e ")
        let escolhida = destino ?? outras.first?.id
        Form {
            Section {
                ForEach(outras) { s in
                    Button { destino = s.id } label: {
                        HStack(spacing: 12) {
                            Bolinha(cor: corDaSecao(s.id, em: loja.secoes), tamanho: 10)
                            Text(s.name).foregroundStyle(.white)
                            Spacer()
                            if s.id == escolhida { Image(systemName: "checkmark").foregroundStyle(Color.amarelo).fontWeight(.semibold) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("\(cap(oque)) desta seção \(total == 1 ? "vai" : "vão") para:").textCase(nil)
            }
            .listRowBackground(Color.grupo)
            Section {
                Button("Excluir e mover", role: .destructive) {
                    guard let escolhida else { return }
                    loja.ajustesExcluirSecao(id, para: escolhida)
                    aoTerminar()
                }
                .frame(maxWidth: .infinity)
                .disabled(escolhida == nil)
            }
            .listRowBackground(Color.grupo)
        }
        .fundoPrumo()
        .navigationTitle("Excluir \(loja.nomeDaSecao(id))")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancelar", action: aoTerminar) }
        }
    }
}

extension Loja {
    /// As tarefas, repetições e notas de uma seção (app.js: deleteSectionSheet).
    func ajustesItensDaSecao(_ id: String) -> (tarefas: [String], repeticoes: [String], notas: [String]) {
        (ler("live(state, 'tasks').filter(x => x.section === \(js(id))).map(x => x.id)", [String]()),
         ler("live(state, 'repeats').filter(x => x.section === \(js(id))).map(x => x.id)", [String]()),
         ler("live(state, 'memos').filter(x => x.section === \(js(id))).map(x => x.id)", [String]()))
    }

    /// Exclui a seção num lote só, levando o que há nela para `destino`. Sem Desfazer, como no
    /// app.js: excluída fica excluída (model.js: apply), e as tarefas voltariam para uma seção morta.
    func ajustesExcluirSecao(_ id: String, para destino: String?) {
        let itens = ajustesItensDaSecao(id)
        let nome = nomeDaSecao(id)
        var ops: [Op] = []
        if let destino {
            guard destino != id, secoes.contains(where: { $0.id == destino }) else { return }
            ops += itens.notas.map { Op("memos", $0, ["section": .s(destino)]) }
            ops += itens.tarefas.map { Op("tasks", $0, ["section": .s(destino)]) }
            ops += itens.repeticoes.map { Op("repeats", $0, ["section": .s(destino)]) }
        } else if !itens.tarefas.isEmpty || !itens.repeticoes.isEmpty || !itens.notas.isEmpty { return }
        ops.append(Op("sections", id, ["deleted": true]))
        commit(ops)
        avisar("Seção \(nome) excluída.")
    }

    /// Grava a nova ordem das seções, só nas que mudaram (app.js: saveSectionOrder).
    func ajustesOrdenarSecoes(_ ids: [String]) {
        let atual = Dictionary(uniqueKeysWithValues: secoes.map { ($0.id, $0.order) })
        let ops = ids.enumerated().compactMap { i, id in atual[id] == i ? nil : Op("sections", id, ["order": .i(i)]) }
        commit(ops)
    }
}
