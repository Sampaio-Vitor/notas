import SwiftUI
import UIKit

/// O formulário de tarefa (app.js: taskSheet), numa folha. Quem abre:
/// - `TarefaSheet(id: t.id)` edita uma tarefa gravada (ou ocorrência prevista, pelo id `r-<rep>-<data>`);
/// - `TarefaSheet(repeticao: r.id)` edita uma repetição (Ajustes → Repetições, Agenda);
/// - `TarefaSheet(quando: "today" | "later" | "backlog", data: "AAAA-MM-DD", reuniao: true, horario: "14:00")` cria.
/// A gravação fica em TarefaLogica.swift; aqui só os campos.
struct TarefaSheet: View {
    var id: String? = nil
    var repeticao: String? = nil
    var quando: String? = nil
    var data: String? = nil
    var reuniao: Bool = false
    var horario: String? = nil

    @Environment(Loja.self) private var loja
    @Environment(\.dismiss) private var fechar

    @State private var ctx: ContextoTarefa?
    @State private var f = FormTarefa()
    @State private var naoExiste = false
    @State private var escrevendoDetalhes = false
    @State private var perguntarDescartar = false
    @State private var erro: String?
    @State private var idCopiado = false
    @State private var afundar: Task<Void, Never>?
    @FocusState private var foco: Campo?

    private enum Campo: Hashable { case texto, detalhes, novoPasso, passo(UUID) }

    var body: some View {
        NavigationStack {
            Group {
                if let ctx { formulario(ctx) }
                else if naoExiste { Vazio(texto: "Esta tarefa não existe mais.") }
                else { Color.clear }
            }
            .fundoPrumo()
            .navigationTitle(ctx?.titulo ?? (id == nil && repeticao == nil ? (reuniao ? "Nova reunião" : "Nova tarefa") : "Editar tarefa"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { cancelar() }
                        .confirmationDialog("Descartar o que você escreveu?", isPresented: $perguntarDescartar, titleVisibility: .visible) {
                            Button("Descartar alterações", role: .destructive) { fechar() }
                            Button("Continuar editando", role: .cancel) {}
                        }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") { salvar() }
                        .fontWeight(.semibold)
                        .disabled(ctx == nil || !podeSalvar)
                }
            }
            .alert(erro ?? "", isPresented: Binding(get: { erro != nil }, set: { if !$0 { erro = nil } })) {
                Button("OK", role: .cancel) {}
            }
        }
        .tint(.amarelo)
        .interactiveDismissDisabled(sujo)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onAppear(perform: carregar)
    }

    // MARK: - Estado

    private func carregar() {
        guard ctx == nil, !naoExiste else { return }
        guard let c = loja.contextoTarefa(id: id, repeticao: repeticao, quando: quando, data: data, reuniao: reuniao, horario: horario) else {
            naoExiste = true
            return
        }
        ctx = c
        f = c.inicial
        if c.nova { foco = .texto }
    }

    private var sujo: Bool { ctx.map { f != $0.inicial } ?? false }

    private var podeSalvar: Bool {
        guard let ctx else { return false }
        let quando: QuandoTarefa = ctx.editandoRepeticao ? .hoje : f.quando
        let trazendo = quando != .backlog && !f.trazer.isEmpty && ctx.podeTrazer
        return !f.texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || trazendo
    }

    private func cancelar() {
        if sujo { perguntarDescartar = true } else { fechar() }
    }

    private func salvar() {
        guard let ctx else { return }
        let r = loja.salvarTarefaOps(f, ctx)
        if let e = r.erro { erro = e; return }
        if !f.secao.isEmpty { UserDefaults.standard.set(f.secao, forKey: CHAVE_ULTIMA_SECAO) }
        loja.commit(r.ops)
        fechar()
        if !r.mensagem.isEmpty { loja.avisar(r.mensagem) }
    }

    private func excluir() {
        guard let ctx else { return }
        let r = loja.excluirTarefaOps(ctx)
        loja.commit(r.ops)
        fechar()
        let loja = loja
        loja.avisar(r.mensagem, desfazer: { loja.commit(r.desfazer) })
    }

    private func pararDeRepetir() {
        guard let ctx else { return }
        loja.commit(loja.pararDeRepetirOps(ctx))
        fechar()
        loja.avisar("A tarefa não vai mais se repetir.")
    }

    // MARK: - Formulário

    @ViewBuilder private func formulario(_ c: ContextoTarefa) -> some View {
        let quando: QuandoTarefa = c.editandoRepeticao ? .hoje : f.quando
        Form {
            Section {
                TextField("Tarefa", text: $f.texto, axis: .vertical)
                    .font(.body)
                    .focused($foco, equals: .texto)
                    .textInputAutocapitalization(.sentences)
                    .lineLimit(1...6)
            }
            detalhes(c)
            if c.tarefa != nil && !c.editandoRepeticao {
                Section {
                    Toggle("Concluída", isOn: Binding(get: { f.concluida }, set: { marcarConcluida($0) }))
                }
            }
            if !c.editandoRepeticao { passos }
            secao
            if !c.editandoRepeticao { quandoSecao(c) }
            if quando != .backlog {
                horarioSecao(quando: quando, c)
                if tarefaPodeRepetir(quando, c) { repetirSecao(quando: quando, c) }
                if c.podeTrazer { trazerSecao(quando: quando) }
            }
            acoes(c)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: Detalhes

    @ViewBuilder private func detalhes(_ c: ContextoTarefa) -> some View {
        let tem = !f.detalhes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if escrevendoDetalhes {
            Section {
                TextEditor(text: $f.detalhes)
                    .focused($foco, equals: .detalhes)
                    .frame(minHeight: 150)
                    .font(.body)
                    // O limite do servidor (app.js: maxlength), contado como lá: não deixa passar.
                    .onChange(of: f.detalhes) { _, novo in
                        if novo.utf16.count > DETAILS_MAX { f.detalhes = caber(novo, DETAILS_MAX) }
                    }
                    .overlay(alignment: .topLeading) {
                        if f.detalhes.isEmpty {
                            Text("Contexto, links, anotações. Markdown: **negrito**, - lista, - [ ] caixa, [link](https://…)")
                                .foregroundStyle(Color.secundario.opacity(0.7))
                                .padding(.top, 8).padding(.leading, 5)
                                .allowsHitTesting(false)
                        }
                    }
            } header: {
                cabecalhoDetalhes(botao: tem ? "Ver" : nil) { escrevendoDetalhes = false; foco = nil }
            } footer: {
                let sobra = DETAILS_MAX - f.detalhes.utf16.count
                if sobra <= 2000 {
                    Text(sobra > 0 ? "Cabem mais \(sobra.formatted(.number.locale(Locale(identifier: "pt_BR")))) caracteres." : "Os detalhes chegaram ao limite de tamanho.")
                        .foregroundStyle(sobra > 0 ? Color.secundario : Color.atrasado)
                }
            }
        } else if tem {
            Section {
                MarkdownView(texto: f.detalhes, aoMarcar: marcarCaixa, fundo: .grupo2)
                if let d = c.detalhes, !d.agent.isEmpty, f.detalhes == c.inicial.detalhes {
                    Label("\(d.agent) escreveu \(quandoEscrito(d.edited))", systemImage: "sparkles")
                        .font(.footnote).foregroundStyle(Color.secundario)
                }
            } header: {
                cabecalhoDetalhes(botao: "Editar") { escrevendoDetalhes = true; foco = .detalhes }
            }
        } else {
            Section {
                Button { escrevendoDetalhes = true; foco = .detalhes } label: {
                    Label("Adicionar detalhes", systemImage: "plus")
                }
            }
        }
    }

    private func cabecalhoDetalhes(botao: String?, acao: @escaping () -> Void) -> some View {
        HStack {
            Text("Detalhes")
            Spacer()
            if let botao {
                Button(botao, action: acao).font(.subheadline.weight(.semibold)).textCase(nil)
            }
        }
    }

    /// Uma caixa marcada nos detalhes: os gravados mudam na hora, como numa nota; os que ainda
    /// estão sendo escritos guardam a marca até o Salvar (app.js: toggleDetailsBox).
    private func marcarCaixa(_ linha: Int) {
        guard let c = ctx, let novo = loja.marcarCaixaDetalhes(f.detalhes, linha: linha) else { return }
        let gravado: Detalhes? = c.chaveDetalhes.isEmpty ? nil : loja.lerTalvez("detailsAt(state, \(js(c.chaveDetalhes)))")
        if let gravado, gravado.body == f.detalhes, c.inicial.detalhes == f.detalhes {
            loja.commit("details", c.chaveDetalhes, ["body": .s(novo)])
            ctx?.inicial.detalhes = novo
        }
        f.detalhes = novo
    }

    private func quandoEscrito(_ ms: Int) -> String {
        let d = dataDeMs(ms), dia = Datas.chave(d)
        let c = Datas.calendario.dateComponents([.hour, .minute], from: d)
        let relogio = "\(c.hour ?? 0):\(String(format: "%02d", c.minute ?? 0))"
        if dia >= loja.hoje { return "hoje às \(relogio)" }
        if dia == Datas.somar(loja.hoje, dias: -1) { return "ontem às \(relogio)" }
        return "em \(Datas.dia(dia)) de \(MESES[Datas.mes(dia) - 1])\(dia.prefix(4) == loja.hoje.prefix(4) ? "" : " de \(dia.prefix(4))")"
    }

    // MARK: Passos

    private var passos: some View {
        Section("Passos") {
            ForEach($f.passos) { $p in
                HStack(spacing: 10) {
                    Button { marcarPasso(p.id) } label: { Marca(feito: p.feito) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(p.feito ? "Desmarcar passo" : "Concluir passo")
                    TextField("Passo", text: $p.texto, axis: .vertical)
                        .focused($foco, equals: .passo(p.id))
                        .foregroundStyle(p.feito ? Color.secundario : .primary)
                        .strikethrough(p.feito, color: .secundario)
                        .submitLabel(.next)
                        .onSubmit { foco = .novoPasso }
                    if foco == .passo(p.id) {
                        Button { removerPasso(p.id) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.secundario) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remover passo")
                    }
                }
                .swipeActions {
                    Button("Remover", systemImage: "trash", role: .destructive) { removerPasso(p.id) }
                }
            }
            .onMove { f.passos.move(fromOffsets: $0, toOffset: $1) }
            HStack(spacing: 10) {
                Image(systemName: "plus").foregroundStyle(Color.amarelo).frame(width: 24)
                TextField("Adicionar passo", text: $f.novoPasso)
                    .focused($foco, equals: .novoPasso)
                    .textInputAutocapitalization(.sentences)
                    .submitLabel(.return)
                    .onSubmit(adicionarPasso)
            }
        }
    }

    /// Return no "Adicionar passo" põe o passo na lista e deixa o campo pronto para o próximo.
    private func adicionarPasso() {
        let t = f.novoPasso.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        // Um passo novo entra depois do último em aberto: os feitos ficam embaixo.
        let i = f.passos.firstIndex(where: \.feito) ?? f.passos.count
        withAnimation { f.passos.insert(PassoForm(texto: t), at: i) }
        f.novoPasso = ""
        sincronizarConcluida()
        Task { foco = .novoPasso }
    }

    private func removerPasso(_ id: UUID) {
        withAnimation { f.passos.removeAll { $0.id == id } }
        sincronizarConcluida()
    }

    private func marcarPasso(_ id: UUID) {
        guard let i = f.passos.firstIndex(where: { $0.id == id }) else { return }
        f.passos[i].feito.toggle()
        sincronizarConcluida()
        // Um instante para a marca aparecer, e ele desce (ou volta a subir).
        afundar?.cancel()
        afundar = Task {
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            withAnimation(.snappy) { afundarFeitos() }
        }
    }

    private func afundarFeitos() {
        f.passos = f.passos.filter { !$0.feito } + f.passos.filter(\.feito)
    }

    /// Como na lista: a tarefa está concluída quando todos os passos estão.
    private func sincronizarConcluida() {
        guard ctx?.tarefa != nil, !f.passos.isEmpty else { return }
        f.concluida = f.passos.allSatisfy(\.feito)
    }

    /// Ligar "Concluída" marca os passos que faltam, como concluir a tarefa faz.
    private func marcarConcluida(_ v: Bool) {
        f.concluida = v
        if v {
            for i in f.passos.indices { f.passos[i].feito = true }
            withAnimation { afundarFeitos() }
        }
    }

    // MARK: Seção e quando

    private var secao: some View {
        Section {
            Picker(selection: $f.secao) {
                ForEach(loja.secoes) { s in
                    Text(s.name).tag(s.id)
                }
            } label: {
                HStack(spacing: 8) {
                    Bolinha(cor: corDaSecao(f.secao, em: loja.secoes), tamanho: 10)
                    Text("Seção")
                }
            }
            .pickerStyle(.menu)
        }
    }

    @ViewBuilder private func quandoSecao(_ c: ContextoTarefa) -> some View {
        let opcoes: [(QuandoTarefa, String)] = (c.diaPassado.isEmpty ? [] : [(.dia, rotuloDiaPassado(c.diaPassado))])
            + [(.hoje, "Hoje"), (.outroDia, "Outro dia")]
            + (c.backlogLigado || c.inicial.quando == .backlog ? [(.backlog, "Backlog")] : [])
        Section {
            Picker("Quando", selection: $f.quando) {
                ForEach(opcoes, id: \.0) { Text($0.1).tag($0.0) }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            if f.quando == .outroDia {
                DatePicker("Data", selection: dataBinding(\.data), in: Datas.data(Datas.somar(loja.hoje, dias: 1))..., displayedComponents: .date)
            }
        }
    }

    /// "Qui, 5"
    private func rotuloDiaPassado(_ d: String) -> String {
        cap(diaCurto(d).replacingOccurrences(of: #" de \S+$"#, with: "", options: .regularExpression))
    }

    // MARK: Horário

    @ViewBuilder private func horarioSecao(quando: QuandoTarefa, _ c: ContextoTarefa) -> some View {
        Section {
            Toggle("Reunião", isOn: $f.reuniao)
            Toggle("Horário", isOn: Binding(get: { !f.inicio.isEmpty }, set: { ligarHorario($0) }))
            if !f.inicio.isEmpty {
                DatePicker("Início", selection: horaBinding(get: { f.inicio }, set: { mudarInicio($0) }), displayedComponents: .hourAndMinute)
                DatePicker("Fim", selection: horaBinding(get: { f.fim.isEmpty ? fimDe(time: f.inicio, end: "") : f.fim }, set: { f.fim = $0 }), displayedComponents: .hourAndMinute)
            }
        }
    }

    private func ligarHorario(_ v: Bool) {
        if v {
            // A próxima hora cheia.
            let h = min(Datas.calendario.component(.hour, from: Date()) + 1, 23)
            mudarInicio(horario ?? hora(h * 60))
        } else {
            f.inicio = ""; f.fim = ""
        }
    }

    /// Mudar o início mantém a duração; o primeiro início ganha 30 minutos.
    private func mudarInicio(_ novo: String) {
        let antes = f.inicio
        let duracao = !antes.isEmpty && f.fim > antes ? minutos(f.fim) - minutos(antes) : 30
        f.fim = hora(min(minutos(novo) + duracao, 23 * 60 + 59))
        f.inicio = novo
    }

    // MARK: Repetir

    @ViewBuilder private func repetirSecao(quando: QuandoTarefa, _ c: ContextoTarefa) -> some View {
        let frase = loja.fraseProxima(f, c)
        Section {
            Picker("Repetir", selection: Binding(get: { f.regra }, set: { mudarRegra($0) })) {
                ForEach(RegraRepeticao.allCases.filter { !c.editandoRepeticao || $0 != .nao }, id: \.self) {
                    Text($0.titulo).tag($0)
                }
            }
            .pickerStyle(.menu)
            if f.regra.usaDias {
                diasDaSemana
            }
            // Em Outro dia, a data escolhida é onde a repetição começa.
            if f.regra == .quinzenal && quando != .outroDia {
                DatePicker("A partir de", selection: dataBinding(\.aPartirDe), displayedComponents: .date)
            }
            if f.regra == .mensal {
                Picker("Dia do mês", selection: $f.diaDoMes) {
                    ForEach(1...31, id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(.menu)
            }
        } footer: {
            if !frase.isEmpty { Text(frase) }
        }
    }

    private var diasDaSemana: some View {
        HStack(spacing: 6) {
            ForEach(0..<7, id: \.self) { d in
                let on = f.dias.contains(d)
                Button { alternarDia(d) } label: {
                    Text(SEMANA_INICIAL[d])
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(on ? Color.black : .white)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(Circle().fill(on ? Color.amarelo : Color.grupo2))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(SEMANA[d])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.vertical, 2)
        .sensoryFeedback(.selection, trigger: f.dias)
    }

    private func mudarRegra(_ nova: RegraRepeticao) {
        var preset: String? = [.todoDia: "0123456", .diasUteis: "12345"][nova]
        // A cada 2 semanas costuma ser um dia só: o dia da semana do primeiro dia.
        if nova == .quinzenal && f.dias.count != 1 {
            let base = f.quando == .outroDia ? f.data : f.aPartirDe.isEmpty ? loja.hoje : f.aPartirDe
            preset = String(Datas.diaDaSemana(base))
        }
        if let preset { f.dias = Set(preset.compactMap { Int(String($0)) }) }
        f.regra = nova
    }

    private func alternarDia(_ d: Int) {
        if f.dias.contains(d) { f.dias.remove(d) } else { f.dias.insert(d) }
        guard f.regra != .quinzenal else { return }
        let s = f.diasTexto
        f.regra = s == "0123456" ? .todoDia : s == "12345" ? .diasUteis : .escolhidos
    }

    // MARK: Trazer do backlog

    @ViewBuilder private func trazerSecao(quando: QuandoTarefa) -> some View {
        let destino = quando == .hoje ? "hoje" : f.data > loja.hoje ? diaCurto(f.data) : ""
        let tarefas: [Tarefa] = loja.ler("live(state, 'tasks').filter(t => t.date === '')", [])
        let escolhidas = f.trazer.compactMap { id in tarefas.first { $0.id == id } }
        Section {
            ForEach(escolhidas) { t in
                HStack(spacing: 10) {
                    Bolinha(cor: corDaSecao(t.section, em: loja.secoes))
                    Text(t.text).lineLimit(2)
                    Spacer()
                    Button { withAnimation { f.trazer.removeAll { $0 == t.id } } } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Color.secundario)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Tirar \(t.text)")
                }
            }
            NavigationLink {
                TrazerDoBacklog(escolhidas: $f.trazer, destino: destino)
            } label: {
                Text(escolhidas.isEmpty ? "ou trazer do backlog" : "Trazer mais do backlog")
                    .foregroundStyle(Color.secundario)
            }
        }
    }

    // MARK: Ações

    @ViewBuilder private func acoes(_ c: ContextoTarefa) -> some View {
        if c.tarefa != nil || c.editandoRepeticao {
            Section {
                if let t = c.tarefa, !c.editandoRepeticao, !c.prevista {
                    Button {
                        UIPasteboard.general.string = t.id
                        idCopiado = true
                    } label: {
                        Label(idCopiado ? "Id copiado" : "Copiar id", systemImage: idCopiado ? "checkmark" : "doc.on.doc")
                    }
                    .sensoryFeedback(.success, trigger: idCopiado)
                }
                if c.repeticao != nil {
                    Button("Parar de repetir", systemImage: "repeat", role: c.editandoRepeticao ? .destructive : nil, action: pararDeRepetir)
                        .foregroundStyle(c.editandoRepeticao ? Color.atrasado : .amarelo)
                }
                if let t = c.tarefa, !c.editandoRepeticao {
                    Button(c.repeticao != nil ? "Excluir só este dia" : t.meeting ? "Excluir reunião" : "Excluir tarefa",
                           systemImage: "trash", role: .destructive, action: excluir)
                        .foregroundStyle(Color.atrasado)
                }
            }
        }
    }

    // MARK: - Datas nos campos

    private func dataBinding(_ k: WritableKeyPath<FormTarefa, String>) -> Binding<Date> {
        Binding(get: { Datas.data(f[keyPath: k].isEmpty ? loja.hoje : f[keyPath: k]) },
                set: { f[keyPath: k] = Datas.chave($0) })
    }

    private func horaBinding(get: @escaping () -> String, set: @escaping (String) -> Void) -> Binding<Date> {
        Binding(get: {
            let t = get()
            return Datas.calendario.date(bySettingHour: minutos(t) / 60, minute: minutos(t) % 60, second: 0, of: Date()) ?? Date()
        }, set: { d in
            let c = Datas.calendario.dateComponents([.hour, .minute], from: d)
            set(hora((c.hour ?? 0) * 60 + (c.minute ?? 0)))
        })
    }
}
