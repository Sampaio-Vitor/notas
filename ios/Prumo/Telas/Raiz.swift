import SwiftUI

/// A barra com as quatro abas (Hoje, Notas, Casa e Contas). Ajustes abre por cima, pelo
/// avatar (ou engrenagem) no topo de Hoje; Backlog e Calendário são empilhados no Hoje.
struct Raiz: View {
    @Environment(Loja.self) private var loja
    @Environment(Rotas.self) private var rotas

    var body: some View {
        @Bindable var rotas = rotas
        Group {
            if loja.precisaEntrar && loja.eu == nil {
                EntrarView()
            } else {
                abas
                    .sheet(isPresented: Binding(get: { loja.precisaEntrar }, set: { _ in })) {
                        EntrarView().interactiveDismissDisabled()
                    }
                    .sheet(isPresented: $rotas.ajustesAberto) { AjustesView() }
            }
        }
        // Na primeira vez com a conta aberta, pede para notificar e liga os lembretes e os avisos.
        .task(id: loja.eu?.id) { if loja.eu != nil { await Lembretes.primeiraVez(loja) } }
        .task(id: "\(loja.revisao)|\(loja.hoje)|\(loja.eu?.id ?? "")") { await Lembretes.agendar(loja) } // lembretes de reunião (Ajustes)
    }

    private var abas: some View {
        @Bindable var rotas = rotas
        return TabView(selection: $rotas.aba) {
            ForEach(Aba.allCases, id: \.self) { aba in
                Tab(aba.titulo, systemImage: aba.icone, value: aba) {
                    tela(aba)
                        .safeAreaInset(edge: .bottom, spacing: 0) {
                            if rotas.aba == aba && !rotas.ajustesAberto { AvisoView() }
                        }
                }
                .badge(marcador(aba))
            }
        }
    }

    @ViewBuilder private func tela(_ aba: Aba) -> some View {
        switch aba {
        case .hoje: HojeView()
        case .notas: NotasView()
        case .compras: CasaView()
        case .contas: ContasView()
        }
    }

    /// Na Casa e em Notas, quando há novidade. As atrasadas marcam o botão do Backlog no Hoje.
    private func marcador(_ aba: Aba) -> Text? {
        switch aba {
        case .compras: loja.casaTemNovidade ? Text("•") : nil
        case .notas: loja.notasNaoVistas > 0 ? Text("\(loja.notasNaoVistas)") : nil
        default: nil
        }
    }
}

/// O aviso rápido no pé da tela; com Desfazer, fica 10 segundos.
struct AvisoView: View {
    @Environment(Loja.self) private var loja

    @Environment(\.dynamicTypeSize) private var tamanho
    var body: some View {
        if let aviso = loja.aviso {
            let layout = tamanho.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Text(aviso.texto).font(.subheadline).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
                if let desfazer = aviso.desfazer {
                    // Limpa antes: o desfazer costuma pôr o seu próprio aviso ("Exclusão desfeita.").
                    Button { loja.aviso = nil; desfazer() } label: {
                        Text("Desfazer").font(.subheadline.weight(.semibold)).foregroundStyle(Color.amarelo)
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, aviso.desfazer == nil || tamanho.isAccessibilitySize ? 12 : 4)
            .glassEffect(.regular, in: .rect(cornerRadius: 18))
            .padding(.horizontal, 16).padding(.vertical, 6)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .id(aviso.id)
            .task(id: aviso.id) {
                try? await Task.sleep(for: .seconds(aviso.desfazer == nil ? 3.5 : 10))
                if !Task.isCancelled, loja.aviso?.id == aviso.id { withAnimation { loja.aviso = nil } }
            }
        }
    }
}
