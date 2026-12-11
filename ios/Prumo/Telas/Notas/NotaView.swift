import SwiftUI
import UIKit

/// Uma nota aberta, renderizada do Markdown; marcar uma caixa regrava a linha dela. ••• tem
/// Fixar, Seção, Copiar Markdown e Apagar (app.js: pageMemo, memoMenuSheet).
struct NotaView: View {
    let id: String
    /// Abre outra nota (a nova que guarda o texto de uma apagada enquanto era editada).
    var abrir: (String) -> Void = { _ in }

    @Environment(Loja.self) private var loja
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var fase
    @State private var editando = false

    var body: some View {
        let m = loja.nota(id)
        Group {
            if let m {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        FaixaStatus()
                        if !m.title.isEmpty {
                            Text(m.title)
                                .font(.title.bold()).fontDesign(.rounded)
                                .foregroundStyle(.white)
                                .textSelection(.enabled)
                                .padding(.bottom, 8)
                        }
                        meta(m)
                            .font(.subheadline)
                            .foregroundStyle(Color.secundario)
                            .padding(.bottom, 18)
                        if m.body.isEmpty {
                            Text("Nota sem texto.").foregroundStyle(Color.secundario)
                        } else {
                            MarkdownView(texto: m.body, aoMarcar: m.trashed == 0 ? { linha in
                                loja.marcarCaixaDaNota(id, linha: linha)
                            } : nil)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 48)
                }
                .toolbar { if m.trashed == 0 { barra(m) } }
                .safeAreaInset(edge: .bottom) {
                    if m.trashed > 0 {
                        Button { loja.recuperarNota(id) } label: {
                            Text("Recuperar nota").font(.body.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 6)
                        }
                        .buttonStyle(.glassProminent).tint(.amarelo).foregroundStyle(.black)
                        .padding(.horizontal, 20).padding(.bottom, 8)
                    }
                }
            } else {
                ContentUnavailableView("Esta nota foi apagada.", systemImage: "doc.text")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(m?.edited ?? 0)|\(fase == .active)") {
            if fase == .active { loja.marcarNotaVista(id) }
        }
        .sheet(isPresented: $editando) {
            EditorNota(id: id, secao: m?.section ?? "") { abrir($0) }
        }
    }

    // MARK: Peças

    /// "● Pessoal · ✦ Claude escreveu hoje às 10:42" ou "Editada ontem às 18:05".
    private func meta(_ m: Memo) -> some View {
        let secoes = loja.secoes
        let secao = secoes.first { $0.id == m.section }
        let quando = quandoNotaLongo(m.edited > 0 ? m.edited : m.added, hoje: loja.hoje)
        let frase: Text
        if m.trashed > 0 {
            frase = m.trashedAgent.isEmpty
                ? Text("Você apagou esta nota. Ela fica \(TRASH_DAYS) dias em Apagadas.")
                : Text("\(Text("\(Image(systemName: "sparkle")) \(m.trashedAgent)").foregroundStyle(Color.amarelo)) apagou esta nota. Ela fica \(TRASH_DAYS) dias em Apagadas.")
        } else if !m.agent.isEmpty {
            frase = Text("\(Text("\(Image(systemName: "sparkle")) \(m.agent)").foregroundStyle(Color.amarelo)) escreveu \(quando)")
        } else {
            frase = Text("Editada \(quando)")
        }
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let secao, m.trashed == 0 {
                Bolinha(cor: corDaSecao(secao.id, em: secoes)).alignmentGuide(.firstTextBaseline) { d in d[.bottom] - 1 }
                Text("\(secao.name) · \(frase)")
            } else {
                frase
            }
        }
    }

    @ToolbarContentBuilder private func barra(_ m: Memo) -> some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button(m.pinned ? "Desafixar" : "Fixar", systemImage: m.pinned ? "pin.slash" : "pin") {
                    loja.fixarNota(id, !m.pinned)
                }
                Picker(selection: Binding(get: { loja.secoes.contains { $0.id == m.section } ? m.section : "" },
                                          set: { loja.secaoDaNota(id, $0) })) {
                    Text("Nenhuma").tag("")
                    ForEach(loja.secoes) { s in Text(s.name).tag(s.id) }
                } label: {
                    Label("Seção", systemImage: "folder")
                }
                .pickerStyle(.menu)
                Button("Copiar Markdown", systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = m.body
                    loja.avisar("Markdown copiado.")
                }
                Divider()
                Button("Apagar nota", systemImage: "trash", role: .destructive) {
                    dismiss()
                    loja.apagarNota(id)
                }
            } label: {
                Label("Fixar, seção, copiar e apagar", systemImage: "ellipsis")
            }
        }
        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        ToolbarItem(placement: .topBarTrailing) {
            Button("Editar") { editando = true }
                .fontWeight(.semibold)
        }
    }
}
