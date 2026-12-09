import SwiftUI

/// A aba Contas (app.js: viewContas, viewAgendadas, viewAllBills): o mês com o que falta pagar,
/// os próximos 12 meses e todas as contas cadastradas.
struct ContasView: View {
    @Environment(Loja.self) private var loja
    @State private var segmento: Segmento = .mes
    @State private var mes = String(Datas.hoje().prefix(7))
    @State private var busca = ""
    @State private var filtro = "all"
    @State private var abertos: Set<String> = []
    @State private var folha: FolhaConta?
    @State private var excluir: ExclusaoConta?

    enum Segmento: String, CaseIterable { case mes, agendadas, todas }

    private var atual: String { String(loja.hoje.prefix(7)) }

    var body: some View {
        NavigationStack {
            lista
                .fundoPrumo()
                .refreshable { await loja.sync() }
                .navigationTitle(segmento == .mes ? nomeMes(mes, hoje: loja.hoje) : "Contas")
                .toolbar { barra }
                .toolbarTitleMenu {
                    if segmento == .mes && mes != atual {
                        Button("Este mês", systemImage: "calendar") { withAnimation { mes = atual } }
                    }
                }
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

    @ViewBuilder private var lista: some View {
        let base = List {
            FaixaStatus()
            Picker("Visão", selection: $segmento.animation()) {
                Text("Neste mês").tag(Segmento.mes)
                Text("Agendadas").tag(Segmento.agendadas)
                Text("Todas").tag(Segmento.todas)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            switch segmento {
            case .mes: neste
            case .agendadas: agendadas
            case .todas: todas
            }
        }
        .listSectionSpacing(.compact)
        if segmento == .todas {
            base.searchable(text: $busca, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar conta")
        } else {
            base
        }
    }

    @ToolbarContentBuilder private var barra: some ToolbarContent {
        if segmento == .mes {
            ToolbarItem(placement: .topBarLeading) {
                Button { withAnimation { mes = Datas.somarMeses(mes, -1) } } label: {
                    Label(nomeMes(Datas.somarMeses(mes, -1), hoje: loja.hoje), systemImage: "chevron.left").labelStyle(.titleAndIcon)
                }
                .accessibilityLabel("Mês anterior: \(nomeMes(Datas.somarMeses(mes, -1), hoje: loja.hoje))")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { withAnimation { mes = Datas.somarMeses(mes, 1) } } label: {
                    HStack(spacing: 4) {
                        Text(nomeMes(Datas.somarMeses(mes, 1), hoje: loja.hoje))
                        Image(systemName: "chevron.right")
                    }
                }
                .accessibilityLabel("Próximo mês: \(nomeMes(Datas.somarMeses(mes, 1), hoje: loja.hoje))")
            }
        }
        if segmento != .agendadas {
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Button("Adicionar conta", systemImage: "plus") { nova() }
            }
        }
    }

    private func nova() { folha = .nova(segmento == .mes ? mes : atual) }
    private func editar(_ b: LinhaConta, catalogo: Bool = false) { folha = .editar(b.id, catalogo) }
    private func pedirExclusao(_ b: LinhaConta, catalogo: Bool = false) {
        excluir = loja.contasTalvez("exclusao(\(js(b.id)), \(js(catalogo)))")
    }

    // MARK: - Neste mês

    @ViewBuilder private var neste: some View {
        let d: MesContas = loja.contasLer("mes(\(js(mes)))", MesContas())
        let futuro = mes > atual
        let reais = d.aPagar.count + d.pagas.count
        if reais == 0 && d.previstas.isEmpty && d.acumulando.isEmpty {
            Section {
                VStack(spacing: 14) {
                    Text("Nenhuma conta em \(MESES[Datas.mes(mes) - 1]).").foregroundStyle(Color.secundario)
                    Button("Adicionar conta") { nova() }
                        .buttonStyle(.glassProminent).tint(.amarelo).foregroundStyle(.black)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 28)
            }
            .listRowBackground(Color.clear)
        } else {
            if futuro {
                Section { Total(rotulo: "Previsto", valor: d.falta + d.previsto) }.listRowBackground(Color.clear)
            } else if reais > 0 {
                Section {
                    Total(rotulo: d.falta > 0 ? "Falta pagar" : "Tudo pago", valor: d.falta)
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: Double(d.pagas.count), total: Double(reais)).tint(.amarelo)
                        Text("\(d.pagas.count) de \(reais) pagas").font(.footnote).foregroundStyle(Color.secundario)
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
                    Text("Contas que se repetem entram aqui quando \(MESES[Datas.mes(mes) - 1]) chegar. Já dá para marcar como paga\(porSessao ? ", menos as cobradas por sessão" : ""). Toque numa para ajustar ou excluir.")
                }
            }
            if !d.acumulando.isEmpty {
                Section {
                    ForEach(d.acumulando) { b in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(b.text)
                                Text(b.progresso).font(.footnote).foregroundStyle(Color.secundario)
                                Text("Vence em \(b.pagaEm)").font(.footnote).foregroundStyle(Color.amarelo)
                            }
                            Spacer()
                            Text(dinheiro(b.amount)).font(.subheadline).monospacedDigit()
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
                Button(b.done ? "Desmarcar" : "Paga", systemImage: b.done ? "arrow.uturn.backward" : "checkmark") { loja.contasAlternar(b.id) }
                    .tint(b.done ? .gray : .amarelo)
            }
            .swipeActions(edge: .trailing) {
                Button("Excluir", systemImage: "trash") { pedirExclusao(b) }.tint(.red)
                Button("Editar", systemImage: "pencil") { editar(b) }.tint(.gray)
            }
            .contextMenu {
                Button(b.done ? "Desmarcar como paga" : "Marcar como paga", systemImage: b.done ? "circle" : "checkmark.circle") { loja.contasAlternar(b.id) }
                Button("Editar…", systemImage: "pencil") { editar(b) }
                Divider()
                Button("Excluir…", systemImage: "trash", role: .destructive) { pedirExclusao(b) }
            }
    }

    /// Vencimento (vermelho quando passou) e, se não for mensal, o ritmo em amarelo (app.js: dueMeta).
    private func metaMes(_ b: LinhaConta) -> [Text] {
        let dia = Datas.dia(loja.hoje)
        let atrasada = b.due > 0 && !b.done && (mes < atual || (mes == atual && b.due < dia))
        var linhas: [Text] = []
        let venc = b.due > 0 && !b.done ? "\(atrasada ? "Venceu" : "Vence") dia \(b.due)" : ""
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
        let resto = [b.calculo, b.cartao].filter { !$0.isEmpty }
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
                    Text("Ao criar uma conta, escolha Repetir.").font(.footnote).foregroundStyle(Color.secundario)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 28)
            }
            .listRowBackground(Color.clear)
        } else {
            Section {
                ForEach(d.meses) { m in
                    DisclosureGroup(isExpanded: Binding(get: { abertos.contains(m.month) }, set: { v in
                        if v { abertos.insert(m.month) } else { abertos.remove(m.month) }
                    })) {
                        ForEach(m.items) { i in
                            HStack(alignment: .firstTextBaseline) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(i.text)
                                    metaAgendada(i).font(.footnote)
                                }
                                Spacer()
                                Text(dinheiro(i.amount)).font(.subheadline).monospacedDigit()
                            }
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(nomeMes(m.month, hoje: loja.hoje)).font(.body.weight(.semibold))
                                Spacer()
                                if !m.items.isEmpty { Text(dinheiro(m.total)).monospacedDigit() }
                            }
                            resumo(m).font(.footnote).lineLimit(2)
                        }
                    }
                    .tint(.amarelo)
                }
            } header: {
                Text("Projeção a partir das contas que se repetem.").textCase(nil)
            } footer: {
                Text("Toque num mês para ver as contas e os valores.")
            }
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

    private func metaAgendada(_ i: LinhaConta) -> Text {
        var t = Text(i.due > 0 ? "Dia \(i.due)" : "Sem dia").foregroundStyle(Color.secundario)
        if i.ritmo > 1 { t = Text("\(t)\(Text(" · ").foregroundStyle(Color.secundario))\(Text(i.ritmoTexto).italic().foregroundStyle(Color.amarelo))") }
        if !i.calculo.isEmpty { t = Text("\(t)\(Text(" · \(i.calculo)").foregroundStyle(Color.secundario))") }
        return t
    }

    // MARK: - Todas

    @ViewBuilder private var todas: some View {
        let l: [LinhaConta] = loja.contasLer("todas(\(js(busca)), \(js(filtro)))", [])
        Picker("Filtrar contas", selection: $filtro) {
            Text("Todas").tag("all")
            Text("Recorrentes").tag("recurring")
            Text("Avulsas").tag("single")
        }
        .pickerStyle(.segmented)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0))
        if l.isEmpty {
            let filtrando = !busca.isEmpty || filtro != "all"
            Section {
                VStack(spacing: 14) {
                    Text(filtrando ? "Nenhuma conta encontrada." : "Nenhuma conta cadastrada.").foregroundStyle(Color.secundario)
                    if !filtrando {
                        Button("Adicionar conta") { nova() }
                            .buttonStyle(.glassProminent).tint(.amarelo).foregroundStyle(.black)
                    }
                }
                .frame(maxWidth: .infinity).padding(.vertical, 28)
            }
            .listRowBackground(Color.clear)
        } else {
            Section {
                ForEach(l) { b in
                    Button { editar(b, catalogo: true) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(b.text).foregroundStyle(.white)
                                Text(b.regra).font(.footnote).foregroundStyle(Color.secundario)
                                Text(b.quando).font(.footnote).foregroundStyle(Color.amarelo)
                                if !b.cartao.isEmpty { Text(b.cartao).font(.footnote).foregroundStyle(Color.secundario) }
                            }
                            Spacer()
                            Text(dinheiro(b.amount)).font(.subheadline).monospacedDigit().foregroundStyle(.white)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing) {
                        Button("Excluir", systemImage: "trash") { pedirExclusao(b, catalogo: true) }.tint(.red)
                        Button("Editar", systemImage: "pencil") { editar(b, catalogo: true) }.tint(.gray)
                    }
                    .contextMenu {
                        Button("Editar…", systemImage: "pencil") { editar(b, catalogo: true) }
                        Divider()
                        Button("Excluir…", systemImage: "trash", role: .destructive) { pedirExclusao(b, catalogo: true) }
                    }
                }
            } header: {
                Text("\(plural(l.count, "conta", "contas")) · sem limite de data").textCase(nil)
            }
        }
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

/// O total grande do topo do mês.
private struct Total: View {
    var rotulo: String
    var valor: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(rotulo).font(.subheadline).foregroundStyle(Color.secundario)
            Text(dinheiro(valor)).font(.system(size: 38, weight: .bold)).monospacedDigit()
                .contentTransition(.numericText()).animation(.default, value: valor)
        }
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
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
                Color.clear.frame(width: 36, height: 36)
            }
            Button(action: editar) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(conta.text).foregroundStyle(conta.done ? Color.secundario : .white)
                        ForEach(Array(meta.enumerated()), id: \.offset) { $0.element.font(.footnote) }
                    }
                    Spacer(minLength: 8)
                    Text(dinheiro(conta.amount)).font(.subheadline).monospacedDigit()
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
