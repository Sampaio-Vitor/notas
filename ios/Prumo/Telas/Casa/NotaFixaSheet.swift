import SwiftUI

/// Uma nota fixa da Casa (app.js: noteSheet): a que existe abre para ler, com o Markdown
/// renderizado; Editar traz o formulário. Sem id, cria.
struct NotaFixaSheet: View {
    var id: String? = nil
    @Environment(Loja.self) private var loja
    @Environment(\.dismiss) private var fechar
    @State private var editando = false
    @State private var base = (titulo: "", texto: "")
    @State private var titulo = ""
    @State private var texto = ""
    @State private var carregado = false
    @FocusState private var focoTitulo: Bool

    private var nota: NotaFixa? {
        guard let id else { return nil }
        return loja.lerTalvez("(n => n && !n.deleted ? n : null)(state.notes[\(js(id))])")
    }

    var body: some View {
        NavigationStack {
            Group {
                if let n = nota, !editando { leitura(n) } else { formulario }
            }
            .fundoPrumo()
            .navigationBarTitleDisplayMode(.inline)
        }
        .tint(.amarelo)
        .onAppear {
            guard !carregado else { return }
            carregado = true
            if nota == nil { editando = true; focoTitulo = true }
        }
    }

    private func leitura(_ n: NotaFixa) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                FaixaStatus()
                if !n.title.isEmpty { Text(n.title).font(.title2.weight(.bold)) }
                if !n.body.isEmpty {
                    MarkdownView(texto: n.body) { linha in
                        let corpo = loja.lerTalvez("toggleMemoTask(state.notes[\(js(n.id))].body, \(linha))") as String?
                        if let corpo { loja.commit("notes", n.id, ["body": .s(corpo)]) }
                    }
                }
                if let ed = editadoPor(n) { Text(ed).font(.footnote).foregroundStyle(Color.secundario) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .navigationTitle("Nota da Casa")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Fechar") { fechar() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Editar") {
                    base = (n.title, n.body)
                    titulo = n.title; texto = n.body; editando = true
                }
            }
        }
    }

    private var formulario: some View {
        let n = nota
        return Form {
            FaixaStatus()
            Section {
                Text(loja.compartilhado ? "Compartilhada com \(loja.outrasPessoas.map(\.name).joined(separator: ", "))." : "Nota da Casa.")
                Text("Ao excluir, a nota não vai para Apagadas. Você pode desfazer por 10 segundos.")
                    .font(.footnote).foregroundStyle(Color.secundario)
            }
            .listRowBackground(Color.clear)
            Section {
                TextField("Título (ex.: Wi-Fi)", text: $titulo)
                    .focused($focoTitulo)
                    .onChange(of: titulo) { _, v in if v.count > 200 { titulo = String(v.prefix(200)) } }
                CampoMarkdown(texto: $texto, limite: 10_000)
                    .frame(minHeight: 190)
                    .listRowInsets(EdgeInsets())
            } footer: {
                if let n, let ed = editadoPor(n) { Text(ed) }
            }
            if let n {
                Section {
                    Button("Excluir nota", role: .destructive) { excluir(n) }.frame(maxWidth: .infinity)
                }
            }
        }
        .navigationTitle(n == nil ? "Nova nota da Casa" : "Editar nota da Casa")
        .acoesDeEdicao(alterado: titulo != base.titulo || texto != base.texto,
                       podeSalvar: !(titulo + texto).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       salvar: salvar)
    }

    private func editadoPor(_ n: NotaFixa) -> String? {
        guard !n.editedBy.isEmpty, loja.compartilhado else { return nil }
        return "\(n.editedBy == loja.euId ? "Você editou" : "\(loja.nomeDaPessoa(n.editedBy)) editou") \(haQuanto(n.edited, hoje: loja.hoje))."
    }

    private func salvar() {
        let t = titulo.trimmingCharacters(in: .whitespacesAndNewlines)
        var corpo = texto
        while let u = corpo.last, u.isWhitespace { corpo.removeLast() }
        if t.isEmpty && corpo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { fechar(); return }
        if let n = nota {
            if t != n.title || corpo != n.body { loja.commit("notes", n.id, ["title": .s(t), "body": .s(corpo)]) }
        } else {
            let agora = agoraMs()
            loja.commit("notes", novoId(), ["title": .s(t), "body": .s(corpo), "order": .i(agora % 1_000_000_000), "added": .i(agora)])
        }
        fechar()
    }

    /// Registros excluídos não voltam: Desfazer traz uma cópia.
    private func excluir(_ n: NotaFixa) {
        loja.commit("notes", n.id, ["deleted": true])
        fechar()
        let (t, b, o) = (n.title, n.body, n.order)
        loja.avisar("Nota excluída.") { [loja] in
            loja.commit("notes", novoId(), ["title": .s(t), "body": .s(b), "order": .i(o), "added": .i(agoraMs())])
            loja.avisar("Exclusão desfeita.")
        }
    }
}
