import SwiftUI

/// A lista do backlog dentro da folha de nova tarefa (app.js: pickPane/pickBacklog). As marcas
/// são rascunho até "Trazer"; voltar sem trazer as descarta. As escolhidas vão para o dia ao Salvar.
struct TrazerDoBacklog: View {
    @Binding var escolhidas: [String]
    /// "hoje", "qui, 5 de nov" ou vazio.
    var destino: String

    @Environment(Loja.self) private var loja
    @Environment(\.dismiss) private var voltar
    @State private var marcando: [String] = []
    @State private var busca = ""

    var body: some View {
        let tarefas: [Tarefa] = loja.ler("live(state, 'tasks').filter(t => t.date === '')", [])
        let secoes = loja.secoes
        let chave = { (s: String) in s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR")) }
        let q = chave(busca.trimmingCharacters(in: .whitespaces))
        let filtradas = q.isEmpty ? tarefas : tarefas.filter { chave($0.text).contains(q) }
        let conhecidas = Set(secoes.map(\.id))
        let grupos: [(String, Color?, [Tarefa])] = (secoes.map { s in (s.name, corDaSecao(s.id, em: secoes) as Color?, filtradas.filter { $0.section == s.id }) }
            + [("Sem seção", nil, filtradas.filter { !conhecidas.contains($0.section) })]).filter { !$0.2.isEmpty }

        List {
            if grupos.isEmpty {
                Vazio(texto: q.isEmpty ? "Backlog vazio." : "Nenhuma tarefa encontrada.")
            }
            ForEach(grupos, id: \.0) { nome, cor, lista in
                Section {
                    ForEach(lista) { t in
                        let on = marcando.contains(t.id)
                        Button {
                            if on { marcando.removeAll { $0 == t.id } } else { marcando.append(t.id) }
                        } label: {
                            HStack(spacing: 12) {
                                Marca(feito: on)
                                Text(t.text).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .sensoryFeedback(.selection, trigger: on)
                    }
                } header: {
                    Cabecalho(titulo: nome, cor: cor)
                }
            }
        }
        .fundoPrumo()
        .searchable(text: $busca, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar")
        .navigationTitle("Backlog")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button {
                escolhidas = marcando
                voltar()
            } label: {
                Text(marcando.isEmpty ? "Selecione tarefas" : destino.isEmpty ? "Trazer" : "Trazer para \(destino)")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .tint(.amarelo)
            .foregroundStyle(.black)
            .disabled(marcando.isEmpty)
            .padding(.horizontal, 16).padding(.bottom, 8)
        }
        .onAppear { marcando = escolhidas }
    }
}
