import SwiftUI
import UIKit

/// O que o Hoje empilha pelos botões do topo: o Backlog e o Calendário (no dia mostrado ou nos
/// próximos dias, que era a Agenda).
enum PaginaHoje: Hashable {
    case backlog
    case calendario(String)
}

/// Hoje (app.js: viewHoje e viewOtherDay): as tarefas do dia por seção, o aviso das pendências
/// do último dia e a seção Casa. Deslizar para os lados passa para os dias em volta; "Hoje"
/// volta. No topo, o Backlog (com um ponto quando há atrasadas) e o Calendário.
struct HojeView: View {
    @Environment(Loja.self) private var loja
    @Environment(Rotas.self) private var rotas
    @Environment(\.dynamicTypeSize) private var tamanho
    /// O dia mostrado; nil é hoje.
    @State private var dia: String?
    @State private var folha: FolhaListas?
    @State private var pilha: [PaginaHoje] = []
    /// O Calendário em "Próximos dias"; fica aqui para `prumo://agenda` mudar o modo mesmo com ele aberto.
    @State private var proximosDias = false
    @State private var arrasto: CGFloat = 0
    @State private var largura: CGFloat = 400
    @State private var rolada = false
    @State private var vindoDe: Edge = .trailing
    private var estado: EstadoListas { .shared }

    private var mostrado: String {
        guard let dia, dia != loja.hoje else { return loja.hoje }
        return dia
    }

    var body: some View {
        let data = mostrado, hoje = loja.hoje, ehHoje = data == hoje
        NavigationStack(path: $pilha) {
            ListaDoDia(data: data, resumo: tamanho.isAccessibilitySize ? subtitulo(data) : nil)
                .offset(x: arrasto)
                .opacity(1 - min(0.5, abs(arrasto) / 700))
                .id(data)
                .transition(.asymmetric(insertion: .move(edge: vindoDe).combined(with: .opacity),
                                        removal: .move(edge: vindoDe == .trailing ? .leading : .trailing).combined(with: .opacity)))
                .gesture(DeslizarDia(mudou: { arrasto = $0 }, terminou: soltar))
                // Sem as setas no topo: com VoiceOver, o dia muda pelas ações.
                .accessibilityAction(named: "Dia anterior") { mudar(-1) }
                .accessibilityAction(named: "Próximo dia") { mudar(1) }
                .accessibilityScrollAction { borda in
                    if borda == .leading { mudar(-1) } else if borda == .trailing { mudar(1) }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { largura = $0 }
                // A faixa altera a margem da lista. Se a barra já recolheu, não deixar o
                // título grande voltar e deslocar os alvos enquanto o dedo está sobre eles.
                .onScrollGeometryChange(for: Bool.self) { g in
                    g.contentOffset.y + g.contentInsets.top > 1
                } action: { _, foraDoTopo in
                    if estado.arrastando == nil { rolada = foraDoTopo }
                }
                .navigationBarTitleDisplayMode(rolada && estado.arrastando != nil ? .inline : .automatic)
                .navigationTitle(ehHoje ? "Hoje" : tituloDia(data, hoje: hoje))
                .navigationSubtitle(tamanho.isAccessibilitySize ? "" : subtitulo(data))
                .toolbar { barra(ehHoje) }
                .navigationDestination(for: PaginaHoje.self) { p in
                    switch p {
                    case .backlog: BacklogView()
                    case .calendario(let inicio): CalendarioView(inicio: inicio, proximos: $proximosDias)
                    }
                }
                .safeAreaInset(edge: .bottom) { rodape(data) }
                .safeAreaInset(edge: .top, spacing: 0) {
                    // Arrastando uma tarefa: hoje e os próximos 6 dias aparecem para soltar noutro dia.
                    if estado.arrastando != nil {
                        FaixaArraste()
                            .padding(.horizontal, 8).padding(.bottom, 6)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
        }
        .folhasListas($folha)
        .onChange(of: rotas.aba) { _, aba in
            // A aba Hoje volta para hoje; com o Backlog ou o Calendário aberto, fica como estava.
            if aba == .hoje && pilha.isEmpty && rotas.destino?.tipo != "dia" { dia = nil }
        }
        .task(id: rotas.destino.map { "\($0.tipo):\($0.id)" }) { abrirDestino() }
        .sensoryFeedback(.selection, trigger: data)
    }

    // MARK: - Partes

    private func subtitulo(_ data: String) -> String {
        let linhas = loja.listasDoDia(data)
        let casa = data == loja.hoje ? loja.afazeresDeHoje : []
        let total = linhas.count + casa.count
        let feitas = linhas.filter(\.t.done).count + casa.filter(\.done).count
        let base = dataLonga(data)
        guard total > 0 else { return base }
        if data > loja.hoje && feitas == 0 { return "\(base) · \(plural(total, "prevista", "previstas"))" }
        return "\(base) · \(feitas) de \(total) feitas"
    }

    @ToolbarContentBuilder private func barra(_ ehHoje: Bool) -> some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            if ehHoje {
                // Ajustes não fica na barra: o avatar (ou, com uma pessoa só, a engrenagem) é a entrada.
                Button { rotas.ajustesAberto = true } label: {
                    if let eu = loja.eu, loja.pessoas.count > 1 {
                        Avatar(pessoa: eu, tamanho: 30)
                    } else {
                        Image(systemName: "gearshape")
                    }
                }
                .accessibilityLabel(loja.eu.map { "Conta de \($0.name). Abrir Ajustes" } ?? "Ajustes")
            } else {
                Button("Hoje") { mudar(0) }
            }
        }
        // Sem ‹ ›: deslizar já muda o dia. O Backlog e a Agenda deixaram de ser abas e vêm para cá.
        ToolbarItemGroup(placement: .topBarTrailing) {
            let atrasadas = loja.temAtrasadas
            Button { pilha = [.backlog] } label: {
                Image(systemName: "list.bullet")
                    .overlay(alignment: .topTrailing) {
                        if atrasadas {
                            Circle().fill(Color.atrasado).frame(width: 8, height: 8).offset(x: 5, y: -4)
                        }
                    }
            }
            .accessibilityLabel(atrasadas ? "Backlog, com tarefas atrasadas" : "Backlog")
            Button { proximosDias = false; pilha = [.calendario(mostrado)] } label: { Image(systemName: "calendar") }
                .accessibilityLabel("Calendário")
            if mostrado >= loja.hoje {
                Button("Nova tarefa", systemImage: "plus") {
                    folha = ehHoje ? .nova(quando: "today") : .nova(quando: "later", data: mostrado)
                }
            }
        }
    }

    @ViewBuilder private func rodape(_ data: String) -> some View {
        if data < loja.hoje {
            let n = loja.lerNumero("pendingOn(state, \(js(data))).length")
            if n > 0 {
                BotaoLargo(titulo: n == 1 ? "Trazer 1 pendente para hoje" : "Trazer \(n) pendentes para hoje") {
                    AcoesListas(loja: loja).trazer(de: data)
                    mudar(0)
                }
            }
        }
    }

    // MARK: - Dias

    /// Passa um dia para trás ou para a frente; 0 volta para hoje.
    private func mudar(_ passo: Int) {
        let atual = mostrado
        let novo = passo == 0 ? loja.hoje : Datas.somar(atual, dias: passo)
        guard novo != atual else { return }
        vindoDe = novo > atual ? .trailing : .leading
        withAnimation(.easeOut(duration: 0.22)) {
            dia = novo == loja.hoje ? nil : novo
            arrasto = 0
        }
    }

    private func soltar(_ dx: CGFloat, _ velocidade: CGFloat) {
        let rapido = abs(dx) > 40 && abs(velocidade) > 500
        if abs(dx) > largura * 0.25 || rapido {
            mudar(dx < 0 ? 1 : -1)
        } else {
            withAnimation(.easeOut(duration: 0.18)) { arrasto = 0 }
        }
    }

    /// `prumo://hoje/AAAA-MM-DD` abre Hoje naquele dia; `prumo://backlog` e `prumo://agenda`
    /// abrem o Backlog e os próximos dias por cima do Hoje.
    private func abrirDestino() {
        guard let d = rotas.destino, ["dia", "backlog", "agenda"].contains(d.tipo) else { return }
        rotas.destino = nil
        rotas.aba = .hoje
        switch d.tipo {
        case "backlog": dia = nil; pilha = [.backlog]; return
        case "agenda": dia = nil; proximosDias = true; pilha = [.calendario(loja.hoje)]; return
        default: pilha = []
        }
        let alvo = d.id == "amanha" || d.id == "amanhã" ? Datas.somar(loja.hoje, dias: 1) : d.id
        guard alvo.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else { dia = nil; return }
        dia = alvo == loja.hoje ? nil : alvo
    }
}

/// A lista de um dia: grupos por seção e, hoje, o aviso de pendências e a Casa.
struct ListaDoDia: View {
    var data: String
    /// No Calendário: as tarefas do dia, sem aviso nem Casa.
    var calendario = false
    var resumo: String? = nil
    @Environment(Loja.self) private var loja
    @Environment(Rotas.self) private var rotas
    private var estado: EstadoListas { .shared }

    var body: some View {
        let hoje = loja.hoje, ehHoje = data == hoje && !calendario, adiante = data > hoje
        let linhas = loja.listasDoDia(data)
        let afazeres = ehHoje ? loja.afazeresDeHoje : []
        List {
            FaixaStatus()
            if let resumo {
                Text(resumo).font(.subheadline).foregroundStyle(Color.secundario).listRowBackground(Color.clear)
            }
            if ehHoje { AvisoPendentes() }
            GruposPorSecao(linhas: linhas, contagem: { adiante && !$0.contains(where: \.t.done) ? "\($0.count)" : deTotal($0) })
            if !afazeres.isEmpty { secaoCasa(afazeres) }
            if linhas.isEmpty && afazeres.isEmpty { vazio(ehHoje: ehHoje, adiante: adiante) }
        }
        .fundoPrumo()
        .refreshable { await loja.sync() }
    }

    private func secaoCasa(_ lista: [Afazer]) -> some View {
        let ordem = lista.enumerated().sorted { a, b in
            let x = estado.afundada(a.element.id, feito: a.element.done), y = estado.afundada(b.element.id, feito: b.element.done)
            if x != y { return !x }
            if a.element.date != b.element.date { return a.element.date < b.element.date }
            return a.offset < b.offset
        }.map(\.element)
        return Section {
            ForEach(ordem) { a in LinhaAfazerHoje(afazer: a) }
        } header: {
            HStack(spacing: 8) {
                Image(systemName: "house.fill").font(.caption).foregroundStyle(Color.amarelo)
                Text("Casa").font(.headline).foregroundStyle(.white).textCase(nil)
                Spacer()
                Text("\(lista.filter(\.done).count) de \(lista.count)").font(.subheadline).foregroundStyle(Color.secundario).textCase(nil)
            }
        }
    }

    @ViewBuilder private func vazio(ehHoje: Bool, adiante: Bool) -> some View {
        if ehHoje {
            let espera = loja.lerNumero("live(state, 'tasks').filter(t => t.date === '').length")
            VStack(spacing: 16) {
                Text("Nada para hoje.").foregroundStyle(Color.secundario)
                if espera > 0 {
                    Button("Ver backlog (\(espera))") { rotas.destino = ("backlog", "") }
                        .buttonStyle(.glass).font(.body.weight(.semibold))
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
            .listRowBackground(Color.clear)
        } else {
            Vazio(texto: calendario ? "Nenhuma tarefa neste dia." : adiante ? "Nada previsto para este dia." : "Nada neste dia.")
        }
    }
}

/// "2 tarefas de ontem não foram feitas." com Trazer para hoje e Ignorar (app.js: hojeBanner).
struct AvisoPendentes: View {
    @Environment(Loja.self) private var loja

    @Environment(\.dynamicTypeSize) private var tamanho
    private struct Pendencia: Decodable { var date: String; var tasks: [Tarefa] }

    var body: some View {
        if let p: Pendencia = loja.lerTalvez("lastPending(state, \(js(loja.hoje)))") {
            let n = p.tasks.count, de = deDia(p.date, hoje: loja.hoje)
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Text(n == 1 ? "1 tarefa \(de) não foi feita." : "\(n) tarefas \(de) não foram feitas.")
                    let layout = tamanho.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                        : AnyLayout(HStackLayout(spacing: 10))
                    layout {
                        Button("Trazer para hoje") {
                            withAnimation { AcoesListas(loja: loja).trazer(de: p.date) }
                        }
                        .buttonStyle(.glassProminent).tint(.amarelo).foregroundStyle(.black)
                        Button("Ignorar") {
                            withAnimation { AcoesListas(loja: loja).ignorar(p.date) }
                        }
                        .buttonStyle(.glass)
                    }
                    .controlSize(.large).font(.subheadline.weight(.semibold))
                }
                .padding(.vertical, 6)
            }
        }
    }
}

/// O botão amarelo largo do pé ("Trazer 3 pendentes para hoje", "Mover 2 para hoje").
struct BotaoLargo: View {
    var titulo: String
    var ativo = true
    var acao: () -> Void
    var body: some View {
        Button(action: acao) {
            Text(titulo).font(.body.weight(.semibold))
                .frame(maxWidth: .infinity).padding(.vertical, 12)
        }
        .buttonStyle(.glassProminent)
        .tint(.amarelo)
        .foregroundStyle(.black)
        .disabled(!ativo)
        .padding(.horizontal, 16).padding(.bottom, 8)
    }
}

/// Deslizar para os lados em Hoje: só começa num movimento bem horizontal, então a lista
/// continua rolando e o toque nas linhas continua funcionando.
struct DeslizarDia: UIGestureRecognizerRepresentable {
    var mudou: (CGFloat) -> Void
    var terminou: (CGFloat, CGFloat) -> Void

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let g = UIPanGestureRecognizer()
        g.delegate = context.coordinator
        return g
    }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordenador { Coordenador() }

    func handleUIGestureRecognizerAction(_ g: UIPanGestureRecognizer, context: Context) {
        let dx = g.translation(in: g.view).x
        switch g.state {
        case .changed: mudou(dx)
        case .ended: terminou(dx, g.velocity(in: g.view).x)
        case .cancelled, .failed: terminou(0, 0)
        default: break
        }
    }

    final class Coordenador: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let p = g as? UIPanGestureRecognizer else { return false }
            let v = p.velocity(in: p.view)
            return abs(v.x) > abs(v.y) * 1.5
        }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith outro: UIGestureRecognizer) -> Bool { true }
    }
}
