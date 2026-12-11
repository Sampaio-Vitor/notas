import SwiftUI

/// O que a pessoa ou um agente apagou fica aqui por 30 dias, e pode ser recuperado
/// (app.js: pageTrash, trashRows, emptyTrash).
struct ApagadasView: View {
    @Environment(Loja.self) private var loja
    @Environment(\.dismiss) private var dismiss
    @State private var esvaziar = false
    @State private var deVez: LinhaNota?

    var body: some View {
        let lista = loja.notasApagadas
        List {
            FaixaStatus()
            Text("Depois de \(TRASH_DAYS) dias somem de vez.")
                .font(.subheadline).foregroundStyle(Color.secundario)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            if lista.isEmpty {
                Vazio(texto: "Nada em Apagadas.")
            } else {
                Section {
                    ForEach(lista) { m in linha(m) }
                } footer: {
                    Text("Recuperar devolve a nota para a lista, com o mesmo texto.")
                }
                Section {
                    Button(role: .destructive) { esvaziar = true } label: {
                        Text(lista.count == 1 ? "Apagar esta nota de vez" : "Apagar estas \(lista.count) notas de vez")
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .fundoPrumo()
        .navigationTitle("Apagadas")
        .confirmationDialog(lista.count == 1 ? "Apagar esta nota de vez? Não dá para desfazer." : "Apagar estas \(lista.count) notas de vez? Não dá para desfazer.",
                            isPresented: $esvaziar, titleVisibility: .visible) {
            Button("Apagar de vez", role: .destructive) {
                loja.apagarDeVez(loja.notasApagadas.map(\.id))
                dismiss()
            }
        }
        .confirmationDialog("Apagar esta nota de vez? Não dá para desfazer.",
                            isPresented: Binding(get: { deVez != nil }, set: { if !$0 { deVez = nil } }),
                            titleVisibility: .visible, presenting: deVez) { m in
            Button("Apagar de vez", role: .destructive) { loja.apagarDeVez([m.id]) }
        }
    }

    private func linha(_ m: LinhaNota) -> some View {
        NavigationLink(value: DestinoNotas.nota(m.id)) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(m.titulo).font(.body.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                    quem(m).font(.subheadline).foregroundStyle(Color.secundario).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button("Recuperar") { loja.recuperarNota(m.id) }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Color.amarelo)
            }
        }
        .swipeActions(edge: .leading) {
            Button { loja.recuperarNota(m.id) } label: { Label("Recuperar", systemImage: "arrow.uturn.backward") }
                .tint(.amarelo)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { deVez = m } label: { Label("Apagar de vez", systemImage: "trash") }
                .tint(.red)
        }
    }

    /// "Você apagou ontem · 29 dias" ou "✦ Claude apagou hoje · 30 dias".
    private func quem(_ m: LinhaNota) -> Text {
        let resto = "apagou \(quandoApagou(m.trashed, hoje: loja.hoje)) · \(diasRestantes(m.trashed))"
        if m.trashedAgent.isEmpty { return Text("Você \(resto)") }
        return Text("\(Text("\(Image(systemName: "sparkle")) \(m.trashedAgent)").foregroundStyle(Color.amarelo)) \(resto)")
    }
}
