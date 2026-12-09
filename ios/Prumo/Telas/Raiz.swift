import SwiftUI

/// A barra de abas, com as que a pessoa ligou em Ajustes. Ajustes abre por cima, pelo
/// avatar (ou engrenagem) no topo de Hoje.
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
        .overlay(alignment: .bottom) { AvisoView() }
        // Na primeira vez com a conta aberta, pede para notificar e liga os lembretes e os avisos.
        .task(id: loja.eu?.id) { if loja.eu != nil { await Lembretes.primeiraVez(loja) } }
        .task(id: "\(loja.revisao)|\(loja.hoje)|\(loja.eu?.id ?? "")") { await Lembretes.agendar(loja) } // lembretes de reunião (Ajustes)
    }

    private var abas: some View {
        @Bindable var rotas = rotas
        let ligadas = loja.abasLigadas
        return TabView(selection: $rotas.aba) {
            ForEach(ligadas, id: \.self) { aba in
                Tab(aba.titulo, systemImage: aba.icone, value: aba) { tela(aba) }
                    .badge(marcador(aba))
            }
        }
        // Uma aba desligada (aqui ou em outro aparelho) não pode ficar aberta.
        .onChange(of: ligadas) { _, novas in if !novas.contains(rotas.aba) { rotas.aba = .hoje } }
    }

    @ViewBuilder private func tela(_ aba: Aba) -> some View {
        switch aba {
        case .hoje: HojeView()
        case .reunioes: AgendaView()
        case .backlog: BacklogView()
        case .notas: NotasView()
        case .compras: CasaView()
        case .contas: ContasView()
        }
    }

    /// Ponto vermelho no Backlog com atrasadas; na Casa e em Notas, quando há novidade.
    private func marcador(_ aba: Aba) -> Text? {
        switch aba {
        case .backlog: loja.temAtrasadas ? Text("•") : nil
        case .compras: loja.casaTemNovidade ? Text("•") : nil
        case .notas: loja.notasNaoVistas > 0 ? Text("\(loja.notasNaoVistas)") : nil
        default: nil
        }
    }
}

/// O aviso rápido no pé da tela; com Desfazer, fica 10 segundos.
struct AvisoView: View {
    @Environment(Loja.self) private var loja

    var body: some View {
        if let aviso = loja.aviso {
            HStack(spacing: 12) {
                Text(aviso.texto).font(.subheadline).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
                if let desfazer = aviso.desfazer {
                    // Limpa antes: o desfazer costuma pôr o seu próprio aviso ("Exclusão desfeita.").
                    Button("Desfazer") { loja.aviso = nil; desfazer() }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.amarelo)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .glassEffect(.regular, in: .rect(cornerRadius: 18))
            .padding(.horizontal, 16).padding(.bottom, 96)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .id(aviso.id)
            .task(id: aviso.id) {
                try? await Task.sleep(for: .seconds(aviso.desfazer == nil ? 3.5 : 10))
                if loja.aviso?.id == aviso.id { withAnimation { loja.aviso = nil } }
            }
        }
    }
}
