import SwiftUI

/// O Backlog (app.js: viewBacklog): "Ficaram para trás" no topo, as agendadas e as tarefas sem
/// dia por seção. Deslizar uma para a esquerda a leva para hoje; Selecionar (ou segurar uma
/// tarefa, que já entra selecionada) escolhe várias para "Mover N para hoje". Abre por cima do
/// Hoje, pelo botão do topo.
struct BacklogView: View {
    @Environment(Loja.self) private var loja
    @Environment(\.abrirFolhaListas) private var abrir
    @State private var busca = ""
    @State private var buscando = false
    @State private var selecionando = false
    @State private var selecao = Set<String>()

    private var resumoSelecao: String {
        selecao.isEmpty ? "Toque nas tarefas para selecionar" : plural(selecao.count, "selecionada", "selecionadas")
    }

    private var botaoSelecao: some View {
        Button(selecionando ? "Cancelar" : "Selecionar") {
            withAnimation { selecionando.toggle(); selecao = [] }
        }
    }

    var body: some View {
        let hoje = loja.hoje
        let termo = busca.trimmingCharacters(in: .whitespacesAndNewlines)
        let inclui: (LinhaDia) -> Bool = { termo.isEmpty || $0.t.text.localizedStandardContains(termo) }
        let tarefas = loja.listasLinhas("live(state, 'tasks').filter(t => t.date === '')").filter(inclui)
        let atrasadas = loja.listasLinhas("overdueTasks(state, \(js(hoje)))").filter(inclui)
        let agendadas = loja.listasLinhas("scheduledTasks(state, \(js(hoje)))").filter(inclui)
        let visiveis = Set((tarefas + atrasadas + agendadas).map(\.id))
        let algo = !visiveis.isEmpty
        List(selection: $selecao) {
            FaixaStatus()
            // Durante a busca, o iOS recolhe a barra com o contador e Cancelar.
            if buscando && (algo || selecionando) {
                HStack {
                    if selecionando { Text(resumoSelecao).font(.subheadline).foregroundStyle(Color.secundario) }
                    Spacer()
                    botaoSelecao.buttonStyle(.borderless)
                }
                .listRowBackground(Color.clear)
            }
            if !atrasadas.isEmpty {
                Section {
                    ForEach(atrasadas) { l in
                        if selecionando { LinhaSelecao(linha: l, atraso: diaCurto(l.t.date)) }
                        else { LinhasDaTarefa(linha: l, atraso: diaCurto(l.t.date), backlog: true) }
                    }
                } header: {
                    Cabecalho(titulo: "Ficaram para trás", contagem: "\(atrasadas.count)", cor: .atrasado)
                }
            }
            if !agendadas.isEmpty {
                Section {
                    ForEach(agendadas) { l in
                        let detalhe = "\(diaCurto(l.t.date)) · \(loja.nomeDaSecao(l.t.section))"
                        if selecionando { LinhaSelecao(linha: l, legenda: detalhe) }
                        else { LinhasDaTarefa(linha: l, legenda: detalhe) }
                    }
                } header: {
                    Cabecalho(titulo: "Agendadas", contagem: agendadas.contains(where: \.t.done) ? deTotal(agendadas) : "\(agendadas.count)")
                }
            }
            if selecionando {
                gruposSelecao(tarefas)
            } else {
                GruposPorSecao(linhas: tarefas, contagem: { "\($0.count)" }, backlog: true)
            }
            if !algo {
                Vazio(texto: termo.isEmpty ? "Backlog vazio." : "Nenhuma tarefa encontrada.")
            }
        }
        .searchable(text: $busca, isPresented: $buscando, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar tarefa")
        .environment(\.editMode, .constant(selecionando ? .active : .inactive))
        .fundoPrumo()
        .refreshable { await loja.sync() }
        .navigationTitle("Backlog")
        .navigationSubtitle(selecionando && !buscando ? resumoSelecao : "")
        .toolbar {
            if !selecionando {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Nova tarefa", systemImage: "plus") { abrir(.nova(quando: "backlog")) }
                }
            }
            if !buscando && (algo || selecionando) {
                ToolbarItem(placement: .topBarTrailing) { botaoSelecao }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if selecionando {
                BotaoLargo(titulo: selecao.isEmpty ? "Selecione tarefas" : "Mover \(selecao.count) para hoje", ativo: !selecao.isEmpty) {
                    AcoesListas(loja: loja).moverParaHoje(Array(selecao.intersection(visiveis)))
                    withAnimation { selecionando = false; selecao = [] }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selecao)
        .environment(\.selecionarNoBacklog) { id in
            withAnimation { selecionando = true; selecao = [id] }
        }
        .onChange(of: visiveis) { _, ids in
            selecao.formIntersection(ids)
            if ids.isEmpty { selecionando = false }
        }
    }

    /// Em seleção, as tarefas por seção sem passos nem menus.
    @ViewBuilder private func gruposSelecao(_ tarefas: [LinhaDia]) -> some View {
        let secoes = loja.secoes, ids = Set(secoes.map(\.id))
        ForEach(secoes) { s in
            let lista = tarefas.filter { $0.t.section == s.id }
            if !lista.isEmpty {
                Section {
                    ForEach(lista) { l in LinhaSelecao(linha: l) }
                } header: {
                    Cabecalho(titulo: s.name, contagem: "\(lista.count)", cor: corDaSecao(s.id, em: secoes))
                }
            }
        }
        let orfas = tarefas.filter { !ids.contains($0.t.section) }
        if !orfas.isEmpty {
            Section {
                ForEach(orfas) { l in LinhaSelecao(linha: l) }
            } header: { Cabecalho(titulo: "Sem seção", contagem: "\(orfas.count)") }
        }
    }
}

/// Uma tarefa no modo de seleção.
private struct LinhaSelecao: View {
    var linha: LinhaDia
    var atraso = ""
    var legenda = ""
    @Environment(\.dynamicTypeSize) private var tamanho

    var body: some View {
        let t = linha.t, n = linha.p.count, k = linha.feitos
        let layout = tamanho.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(t.text).strikethrough(t.done)
                if !legenda.isEmpty { Text(legenda).font(.subheadline).foregroundStyle(Color.secundario) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !atraso.isEmpty { Text(atraso).font(.subheadline).foregroundStyle(Color.atrasado) }
            // Os passos, como fora da seleção (app.js: taskRow mostra k/n também selecionando).
            if n > 0 {
                Text("\(k)/\(n)").font(.subheadline).monospacedDigit()
                    .foregroundStyle(k == n ? Color.amarelo : Color.secundario)
            }
        }
        .tag(t.id)
    }
}
