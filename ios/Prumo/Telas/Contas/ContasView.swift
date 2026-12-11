import SwiftUI

/// A aba Contas (app.js: viewContas, viewAgendadas): um mês com o que falta pagar, escolhido
/// na faixa de meses, e a projeção dos próximos 12 meses. O catálogo também abre em Ajustes.
struct ContasView: View {
    @Environment(Loja.self) private var loja
    @State private var segmento: Segmento = .mes
    @State private var mes = String(Datas.hoje().prefix(7))
    @State private var folha: FolhaConta?
    @State private var excluir: ExclusaoConta?

    enum Segmento: String, CaseIterable { case mes, agendadas }

    private var atual: String { String(loja.hoje.prefix(7)) }

    var body: some View {
        NavigationStack {
            lista
                .fundoPrumo()
                .refreshable { await loja.sync() }
                .navigationTitle(segmento == .mes ? nomeMes(mes, hoje: loja.hoje) : "Contas")
                .toolbar { barra }
                .sheet(item: $folha) { f in
                    switch f {
                    case .nova(let m): ContaSheet(mes: m)
                    case .editar(let id, let catalogo): ContaSheet(id: id, doCatalogo: catalogo)
                    }
                }
                .confirmarExclusaoConta($excluir)
        }
        // Virou o mês: volta para o mês de hoje, como o PWA.
        .onChange(of: atual) { _, novo in mes = novo }
    }

    private var lista: some View {
        List {
            FaixaStatus()
            Picker("Visão", selection: $segmento.animation()) {
                Text("Mês").tag(Segmento.mes)
                Text("Agendadas").tag(Segmento.agendadas)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            switch segmento {
            case .mes:
                faixa
                neste
            case .agendadas: agendadas
            }
        }
        .listSectionSpacing(.compact)
    }

    @ToolbarContentBuilder private var barra: some ToolbarContent {
        if segmento == .mes && mes != atual {
            ToolbarItem(placement: .topBarLeading) {
                Button("Este mês") { withAnimation { mes = atual } }
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            NavigationLink { TodasContasView() } label: {
                Label("Todas as contas", systemImage: "list.bullet")
            }
            Button("Adicionar conta", systemImage: "plus") { nova() }
        }
    }

    private func nova() { folha = .nova(segmento == .mes ? mes : atual) }
    private func editar(_ b: LinhaConta) { folha = .editar(b.id, false) }
    private func pedirExclusao(_ b: LinhaConta) {
        excluir = loja.contasTalvez("exclusao(\(js(b.id)), false)")
    }

    // MARK: - Faixa de meses

    /// Da primeira conta até 12 meses à frente, sempre com o mês aberto e o de hoje.
    private var faixa: some View {
        let f: FaixaContas = loja.contasLer("faixa()", FaixaContas())
        let fim = max(f.fim.isEmpty ? Datas.somarMeses(atual, 12) : f.fim, mes, atual)
        var meses: [String] = []
        var m = min(f.ini.isEmpty ? atual : f.ini, mes, atual)
        while m <= fim && meses.count < 600 {
            meses.append(m)
            m = Datas.somarMeses(m, 1)
        }
        return FaixaMeses(meses: meses, atual: atual, atrasados: Set(f.atrasados), hoje: loja.hoje, selecionado: $mes.animation())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 2, trailing: 0))
    }

    // MARK: - Mês

    @ViewBuilder private var neste: some View {
        let d: MesContas = loja.contasLer("mes(\(js(mes)))", MesContas())
        let futuro = mes > atual
        let reais = d.aPagar.count + d.pagas.count
        if reais == 0 && d.previstas.isEmpty && d.acumulando.isEmpty {
            Section {
                Vazio(texto: "Nenhuma conta em \(MESES[Datas.mes(mes) - 1]).")
            }
            .listRowBackground(Color.clear)
        } else {
            if futuro {
                Section { Total(rotulo: "Previsto", valor: d.falta + d.previsto) }.listRowBackground(Color.clear)
            } else if reais > 0 {
                Section {
                    Total(rotulo: d.tituloSaldo, valor: d.falta)
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: Double(d.pagas.count), total: Double(reais)).tint(.amarelo)
                        Text("\(d.pagas.count) de \(reais) \(reais == 1 ? "paga" : "pagas")").font(.footnote).foregroundStyle(Color.secundario)
                    }
                    .accessibilityElement(children: .combine)
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            if !d.aPagar.isEmpty {
                Section { ForEach(d.aPagar) { linhaMes($0) } } header: { Cabecalho(titulo: "A pagar") }
            }
            if futuro && !d.previstas.isEmpty {
                let porSessao = (d.aPagar + d.previstas).contains { !$0.pagavel }
                Section {
                    ForEach(d.previstas) { linhaMes($0, prevista: true) }
                } header: { Cabecalho(titulo: "Previstas") } footer: {
                    Text(porSessao
                         ? "Contas por sessão podem ser marcadas como pagas em \(MESES[Datas.mes(mes) - 1]). As de valor fixo já podem ser pagas."
                         : "Estas contas já podem ser marcadas como pagas. Toque numa para ajustar ou excluir.")
                }
            }
            if !d.acumulando.isEmpty {
                Section {
                    ForEach(d.acumulando) { b in
                        LinhaComValor {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(b.text)
                                Text(b.progresso).font(.footnote).foregroundStyle(Color.secundario)
                                Text("Vence em \(b.pagaEm)").font(.footnote).foregroundStyle(Color.amarelo)
                            }
                        } valor: {
                            ValorConta(centavos: b.amount).font(.subheadline)
                        }
                        .padding(.leading, 36)
                    }
                } header: { Cabecalho(titulo: "Acumulando") } footer: {
                    Text("Sessões de \(MESES[Datas.mes(mes) - 1]) pagas no mês seguinte. Não entram no total deste mês.")
                }
            }
            if !d.pagas.isEmpty {
                Section { ForEach(d.pagas) { linhaMes($0) } } header: { Cabecalho(titulo: "Pagas") }
            }
        }
    }

    private func linhaMes(_ b: LinhaConta, prevista: Bool = false) -> some View {
        LinhaContaView(conta: b, meta: prevista ? metaPrevista(b) : metaMes(b), alternar: { loja.contasAlternar(b.id) }, editar: { editar(b) })
            .swipeActions(edge: .leading) {
                if b.pagavel {
                    Button(b.done ? "Desmarcar" : "Paga", systemImage: b.done ? "arrow.uturn.backward" : "checkmark") { loja.contasAlternar(b.id) }
                        .tint(b.done ? .gray : .amarelo)
                }
            }
            .swipeActions(edge: .trailing) {
                Button("Excluir", systemImage: "trash") { pedirExclusao(b) }.tint(.red)
                Button("Editar", systemImage: "pencil") { editar(b) }.tint(.gray)
            }
            .contextMenu {
                if b.pagavel {
                    Button(b.done ? "Desmarcar como paga" : "Marcar como paga", systemImage: b.done ? "circle" : "checkmark.circle") { loja.contasAlternar(b.id) }
                }
                Button("Editar…", systemImage: "pencil") { editar(b) }
                Divider()
                Button("Excluir…", systemImage: "trash", role: .destructive) { pedirExclusao(b) }
            }
    }

    /// Vencimento (vermelho quando passou) e, se não for mensal, o ritmo em amarelo (app.js: dueMeta).
    private func metaMes(_ b: LinhaConta) -> [Text] {
        let atrasada = b.atrasada
        var linhas: [Text] = []
        let venc = b.done ? "" : b.due > 0
            ? "\(atrasada ? "Venceu" : "Vence") dia \(b.due)"
            : (atrasada ? "Pendente · sem dia definido" : "Sem dia definido")
        if !venc.isEmpty || b.ritmo > 1 {
            let v = Text(venc).foregroundStyle(atrasada ? Color.atrasado : Color.secundario)
            let r = Text(b.ritmo > 1 ? b.ritmoTexto : "").italic().foregroundStyle(Color.amarelo)
            linhas.append(Text("\(v)\(Text(!venc.isEmpty && b.ritmo > 1 ? " · " : "").foregroundStyle(Color.secundario))\(r)"))
        }
        if !b.calculo.isEmpty { linhas.append(Text(b.calculo).foregroundStyle(Color.secundario)) }
        if !b.cartao.isEmpty { linhas.append(Text(b.cartao).foregroundStyle(Color.secundario)) }
        return linhas
    }

    /// app.js: plannedMeta
    private func metaPrevista(_ b: LinhaConta) -> [Text] {
        var t = Text(b.due > 0 ? "Dia \(b.due)" : "Sem dia").foregroundStyle(Color.secundario)
        if b.ritmo > 1 { t = Text("\(t)\(Text(" · ").foregroundStyle(Color.secundario))\(Text(b.ritmoTexto).italic().foregroundStyle(Color.amarelo))") }
        let resto = [b.calculo, b.cartao, b.pagavel ? "" : "Pagamento no mês da cobrança"].filter { !$0.isEmpty }
        if !resto.isEmpty { t = Text("\(t)\(Text(" · " + resto.joined(separator: " · ")).foregroundStyle(Color.secundario))") }
        return [t]
    }

    // MARK: - Agendadas

    @ViewBuilder private var agendadas: some View {
        let d: Agendadas = loja.contasLer("agendadas()", Agendadas())
        if !d.repete {
            Section {
                VStack(spacing: 6) {
                    Text("Nenhuma conta se repete.").foregroundStyle(Color.secundario)
                    Text("Toque em + e escolha Repetir.").font(.footnote).foregroundStyle(Color.secundario)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 28)
            }
            .listRowBackground(Color.clear)
        } else {
            Section {
                ForEach(d.meses) { m in
                    Button { abrir(m.month) } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                ViewThatFits(in: .horizontal) {
                                    HStack {
                                        Text(nomeMes(m.month, hoje: loja.hoje)).font(.body.weight(.semibold)).fixedSize()
                                        Spacer(minLength: 8)
                                        if !m.items.isEmpty { Text(dinheiro(m.total)).monospacedDigit().fixedSize() }
                                    }
                                    VStack(alignment: .leading) {
                                        Text(nomeMes(m.month, hoje: loja.hoje)).font(.body.weight(.semibold))
                                        if !m.items.isEmpty { ValorConta(centavos: m.total) }
                                    }
                                }
                                resumo(m).font(.footnote).lineLimit(2)
                            }
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Color.secundario.opacity(0.6))
                                .accessibilityHidden(true)
                        }
                        .foregroundStyle(.white)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Abre as contas do mês")
                }
            } header: {
                Text("Projeção a partir das contas que se repetem.").textCase(nil)
            } footer: {
                Text("Toque num mês para abrir as contas dele.")
            }
        }
    }

    private func abrir(_ m: String) {
        withAnimation {
            mes = m
            segmento = .mes
        }
    }

    private func resumo(_ m: MesAgendado) -> Text {
        guard !m.items.isEmpty else { return Text("Nada agendado").foregroundStyle(Color.secundario) }
        let base = m.items.filter { $0.ritmo == 1 }.map(\.text).joined(separator: ", ")
        var t = Text(base).foregroundStyle(Color.secundario)
        for e in m.items where e.ritmo != 1 {
            t = Text("\(t)\(Text(" + \(e.text)").italic().foregroundStyle(Color.amarelo))")
        }
        return t
    }
}

/// Qual folha está aberta.
enum FolhaConta: Identifiable, Hashable {
    case nova(String)
    case editar(String, Bool)
    var id: String {
        switch self {
        case .nova(let m): "nova-\(m)"
        case .editar(let i, let c): "\(c ? "c" : "m")-\(i)"
        }
    }
}

/// A faixa de meses: rola de lado, um toque abre o mês. O aberto fica amarelo, o de hoje tem
/// contorno amarelo e um ponto vermelho marca o mês que ficou com conta atrasada. O ano aparece
/// no começo e antes de cada janeiro.
struct FaixaMeses: View {
    var meses: [String]
    var atual: String
    var atrasados: Set<String>
    var hoje: String
    @Binding var selecionado: String

    var body: some View {
        ScrollViewReader { rolagem in
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(Array(meses.enumerated()), id: \.element) { i, m in
                        if i == 0 || Datas.mes(m) == 1 {
                            Text(Datas.ano(m))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.secundario)
                                .padding(.leading, i == 0 ? 0 : 6)
                                .accessibilityHidden(true)
                        }
                        Button { selecionado = m } label: {
                            ChipMes(mes: m, aberto: m == selecionado, atual: m == atual, atrasado: atrasados.contains(m))
                        }
                        .buttonStyle(.plain)
                        .id(m)
                        .accessibilityLabel(nomeMes(m, hoje: hoje))
                        .accessibilityValue([m == atual ? "mês atual" : "", atrasados.contains(m) ? "conta atrasada" : ""].filter { !$0.isEmpty }.joined(separator: ", "))
                        .accessibilityAddTraits(m == selecionado ? .isSelected : [])
                    }
                }
                .padding(.vertical, 2)
            }
            // A linha da lista corta na borda do cartão: as pontas esmaecem para o corte não
            // parecer erro, e a margem deixa o primeiro e o último mês inteiros no fim da rolagem.
            .contentMargins(.horizontal, 12, for: .scrollContent)
            .mask {
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.05),
                                       .init(color: .black, location: 0.95), .init(color: .clear, location: 1)],
                               startPoint: .leading, endPoint: .trailing)
            }
            .scrollIndicators(.hidden)
            .sensoryFeedback(.selection, trigger: selecionado)
            .onAppear { rolagem.scrollTo(selecionado, anchor: .center) }
            .onChange(of: selecionado) { _, novo in
                withAnimation { rolagem.scrollTo(novo, anchor: .center) }
            }
        }
    }
}

private struct ChipMes: View {
    var mes: String
    var aberto: Bool
    var atual: Bool
    var atrasado: Bool

    var body: some View {
        Text(cap(String(MESES[Datas.mes(mes) - 1].prefix(3))))
            .font(.subheadline.weight(aberto ? .semibold : .regular))
            .foregroundStyle(aberto ? Color.black : atual ? Color.amarelo : Color.white)
            .frame(minWidth: 26, minHeight: 44)
            .padding(.horizontal, 14)
            .background(Capsule().fill(aberto ? Color.amarelo : Color.grupo))
            .overlay(Capsule().strokeBorder(Color.amarelo.opacity(atual && !aberto ? 0.6 : 0), lineWidth: 1.5))
            .overlay(alignment: .topTrailing) {
                if atrasado {
                    Circle().fill(Color.atrasado)
                        .frame(width: 7, height: 7)
                        .padding(.top, 4).padding(.trailing, 6)
                }
            }
            .contentShape(Capsule())
    }
}

/// Mantém reais e centavos juntos mesmo quando a fonte está ampliada.
struct ValorConta: View {
    var centavos: Int
    var body: some View {
        Text(dinheiro(centavos)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
    }
}

/// O total grande do topo do mês.
private struct Total: View {
    var rotulo: String
    var valor: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(rotulo).font(.subheadline).foregroundStyle(Color.secundario)
            ValorConta(centavos: valor).font(.largeTitle.bold())
                .contentTransition(.numericText()).animation(.default, value: valor)
        }
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
    }
}

struct LinhaComValor<Descricao: View, Valor: View>: View {
    @Environment(\.dynamicTypeSize) private var tamanho
    @ViewBuilder var descricao: () -> Descricao
    @ViewBuilder var valor: () -> Valor

    var body: some View {
        if tamanho.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) { descricao(); valor() }
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                descricao()
                Spacer(minLength: 0)
                valor().layoutPriority(1)
            }
        }
    }
}

/// Uma conta do mês: marca de paga (se pagável), nome que abre a edição, detalhes e valor.
struct LinhaContaView: View {
    var conta: LinhaConta
    var meta: [Text]
    var alternar: () -> Void
    var editar: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            if conta.pagavel {
                BotaoMarca(feito: conta.done, rotulo: conta.text, acao: alternar)
                    .accessibilityLabel("\(conta.done ? "Desmarcar" : "Marcar como paga") \(conta.text)")
            } else {
                Color.clear.frame(width: 44, height: 44)
            }
            Button(action: editar) {
                LinhaComValor {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(conta.text).foregroundStyle(conta.done ? Color.secundario : .white)
                        ForEach(Array(meta.enumerated()), id: \.offset) { $0.element.font(.footnote) }
                    }
                } valor: {
                    ValorConta(centavos: conta.amount).font(.subheadline)
                        .foregroundStyle(conta.done ? Color.secundario : .white)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 16))
    }
}

extension View {
    /// A confirmação de exclusão de conta (app.js: deleteBillSheet): nas recorrentes, escolhe
    /// entre só este vencimento e este e os próximos. Exclui com Desfazer.
    func confirmarExclusaoConta(_ alvo: Binding<ExclusaoConta?>, depois: @escaping () -> Void = {}) -> some View {
        modifier(ConfirmarExclusaoConta(alvo: alvo, depois: depois))
    }
}

private struct ConfirmarExclusaoConta: ViewModifier {
    @Binding var alvo: ExclusaoConta?
    var depois: () -> Void
    @Environment(Loja.self) private var loja

    func body(content: Content) -> some View {
        content.confirmationDialog(
            alvo.map { "Excluir \($0.texto)?" } ?? "",
            isPresented: Binding(get: { alvo != nil }, set: { if !$0 { alvo = nil } }),
            titleVisibility: .visible,
            presenting: alvo
        ) { a in
            if a.recorrente {
                Button("Excluir este vencimento", role: .destructive) { feito(a, futuro: false) }
                Button("Excluir este e os próximos", role: .destructive) { feito(a, futuro: true) }
            } else {
                Button("Excluir conta", role: .destructive) { feito(a, futuro: false) }
            }
            Button("Cancelar", role: .cancel) {}
        } message: { a in
            if a.recorrente {
                Text("\(a.resumo)\n\nSomente este vencimento: a recorrência continua\(a.depois.isEmpty ? " no próximo vencimento" : ": \(a.depois)").\n\nEste e os próximos: encerra a recorrência. Preserva o histórico anterior e os outros já pagos.")
            } else {
                Text("\(a.resumo)\n\nEsta conta será removida.")
            }
        }
    }

    private func feito(_ a: ExclusaoConta, futuro: Bool) {
        loja.contasExcluir(a, futuro: futuro)
        depois()
    }
}
