import SwiftUI

/// O Backlog (app.js: viewBacklog): "Ficaram para trás" no topo, as agendadas e as tarefas sem
/// dia por seção. Deslizar uma para a esquerda a leva para hoje; Selecionar (ou segurar uma
/// tarefa, que já entra selecionada) escolhe várias para "Mover N para hoje".
struct BacklogView: View {
    @Environment(Loja.self) private var loja
    @State private var folha: FolhaListas?
    @State private var selecionando = false
    @State private var selecao = Set<String>()

    var body: some View {
        let hoje = loja.hoje
        let tarefas = loja.listasLinhas("live(state, 'tasks').filter(t => t.date === '')")
        let atrasadas = loja.listasLinhas("overdueTasks(state, \(js(hoje)))")
        let agendadas: [Tarefa] = selecionando ? [] : loja.ler("scheduledTasks(state, \(js(hoje))).filter(t => !(tabPrefs(state).reunioes && t.meeting))", [])
        let algo = !tarefas.isEmpty || !atrasadas.isEmpty
        NavigationStack {
            List(selection: $selecao) {
                FaixaStatus()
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
                        ForEach(agendadas) { t in LinhaAgendada(t: t) }
                    } header: {
                        Cabecalho(titulo: "Agendadas", contagem: "\(agendadas.count)")
                    }
                }
                if selecionando {
                    gruposSelecao(tarefas)
                } else {
                    GruposPorSecao(linhas: tarefas, contagem: { "\($0.count)" }, backlog: true)
                }
                if tarefas.isEmpty && agendadas.isEmpty && atrasadas.isEmpty {
                    VStack(spacing: 16) {
                        Text("Backlog vazio.").foregroundStyle(Color.secundario)
                        Button("Nova tarefa") { folha = .nova(quando: "backlog") }
                            .buttonStyle(.glassProminent).tint(.amarelo).foregroundStyle(.black)
                            .font(.body.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 40)
                    .listRowBackground(Color.clear)
                }
            }
            .environment(\.editMode, .constant(selecionando ? .active : .inactive))
            .fundoPrumo()
            .refreshable { await loja.sync() }
            .navigationTitle("Backlog")
            .navigationSubtitle(selecionando ? (selecao.isEmpty ? "Toque nas tarefas para selecionar" : plural(selecao.count, "selecionada", "selecionadas")) : "")
            .toolbar {
                if algo || selecionando {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(selecionando ? "Cancelar" : "Selecionar") {
                            withAnimation { selecionando.toggle(); selecao = [] }
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if selecionando {
                    BotaoLargo(titulo: selecao.isEmpty ? "Selecione tarefas" : "Mover \(selecao.count) para hoje", ativo: !selecao.isEmpty) {
                        AcoesListas(loja: loja).moverParaHoje(Array(selecao))
                        withAnimation { selecionando = false; selecao = [] }
                    }
                } else if algo || !agendadas.isEmpty {
                    BotaoNovo(titulo: "Nova tarefa") { folha = .nova(quando: "backlog") }
                }
            }
            .sensoryFeedback(.selection, trigger: selecao)
        }
        .environment(\.selecionarNoBacklog) { id in
            withAnimation { selecionando = true; selecao = [id] }
        }
        .folhasListas($folha)
        .onChange(of: loja.revisao) { _, _ in if selecionando && !algo { selecionando = false } }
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
    var body: some View {
        let t = linha.t, n = linha.p.count, k = linha.feitos
        HStack {
            Text(t.text).frame(maxWidth: .infinity, alignment: .leading)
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

/// Uma agendada: o dia em amarelo e a seção; tocar edita (app.js: agendadasGroup).
private struct LinhaAgendada: View {
    var t: Tarefa
    @Environment(Loja.self) private var loja
    @Environment(\.abrirFolhaListas) private var abrir

    var body: some View {
        Button { abrir(.editar(t.id)) } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.text).foregroundStyle(.white)
                    (Text(diaCurto(t.date)).foregroundStyle(Color.amarelo) + Text(" · \(loja.nomeDaSecao(t.section))"))
                        .font(.subheadline).foregroundStyle(Color.secundario)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !t.time.isEmpty {
                    Text(rotuloHora(t)).font(.subheadline.monospacedDigit()).foregroundStyle(Color.secundario)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .selectionDisabled()
        .contextMenu { MenuDaTarefa(t: t, prevista: false, temPassos: false) }
    }
}
