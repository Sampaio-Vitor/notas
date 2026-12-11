import SwiftUI

/// Filtro das listas da Casa (app.js: casaFilter).
enum FiltroCasa: String { case all, mine, others }

/// Uma lista de afazeres da Casa (app.js: pageCasa, choreListBody).
struct ListaView: View {
    var id: String
    @State private var filtro: FiltroCasa = .all
    @State private var paraLimpar: [String] = []
    @Environment(Loja.self) private var loja
    @Environment(\.dismiss) private var voltar
    @State private var entrada = ""
    @FocusState private var focoEntrada: Bool
    @State private var assentando = Assentando()
    @State private var editando: String?
    @State private var novo = false
    @State private var listaAberta = false

    private struct Grupo: Decodable, Hashable { var title: String; var rows: [Afazer] }
    private struct Corpo: Decodable {
        var groups: [Grupo] = [], done: [Afazer] = [], empty = true, count = 0, total = 0
    }

    var body: some View {
        let existe = loja.listaExiste(id)
        let corpo: Corpo = loja.casaLer("casa_groups(\(js(id)), \(js(filtro.rawValue)), \(js(loja.euId)), \(js(loja.hoje)), \(js(Array(assentando.ids))))", Corpo())
        List {
            FaixaStatus()
            if !existe {
                Vazio(texto: "Esta lista foi excluída.")
            } else {
                Section {
                    Text(corpo.count > 0 ? plural(corpo.count, "pendente", "pendentes") : "Nada pendente")
                        .font(.subheadline).foregroundStyle(Color.secundario)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 4, trailing: 4))
                    if loja.compartilhado {
                        Picker("Filtro", selection: $filtro.animation()) {
                            Text("Todos").tag(FiltroCasa.all)
                            Text("Meus").tag(FiltroCasa.mine)
                            Text(loja.outrasPessoas.count == 1 ? loja.outrasPessoas[0].name : "Outros").tag(FiltroCasa.others)
                        }
                        .pickerStyle(.segmented)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    }
                }
                Section {
                    campo
                } footer: {
                    Text(dica)
                }
                ForEach(corpo.groups, id: \.title) { g in
                    Section {
                        ForEach(g.rows) { c in linha(c, mostrarHoje: g.title != "Hoje") }
                    } header: {
                        Cabecalho(titulo: g.title, contagem: "\(g.rows.count)", cor: g.title == "Atrasadas" ? .atrasado : nil)
                    }
                }
                if !corpo.done.isEmpty {
                    Section {
                        ForEach(corpo.done) { c in linha(c, mostrarHoje: true) }
                    } header: {
                        HStack {
                            Text("Feitas").font(.headline).foregroundStyle(.white).textCase(nil)
                            Spacer()
                            Button("Limpar \(corpo.done.count)", role: .destructive) {
                                paraLimpar = corpo.done.map(\.id)
                            }
                            .font(.subheadline).foregroundStyle(Color.atrasado).textCase(nil)
                            .confirmationDialog("Excluir \(plural(paraLimpar.count, "afazer concluído", "afazeres concluídos")) para todos?",
                                isPresented: Binding(get: { !paraLimpar.isEmpty }, set: { if !$0 { paraLimpar = [] } }),
                                titleVisibility: .visible, presenting: paraLimpar) { ids in
                                Button("Excluir \(ids.count)", role: .destructive) {
                                    loja.limparConcluidos(ids, lista: id, filtro: filtro)
                                }
                            }
                        }
                    }
                }
                if corpo.empty {
                    if filtro == .all || corpo.total == 0 {
                        Vazio(texto: "Nada nesta lista.")
                    } else {
                        Button("Mostrar \(plural(corpo.total, "afazer", "afazeres")) da lista") { filtro = .all }
                    }
                }
            }
        }
        .fundoPrumo()
        .refreshable { await loja.sync() }
        .animation(.default, value: corpo.groups)
        .animation(.default, value: corpo.done)
        .navigationTitle(existe ? loja.nomeDaLista(id) : "")
        .toolbar {
            if existe {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { listaAberta = true } label: { Image(systemName: "ellipsis") }
                        .accessibilityLabel("Renomear ou excluir a lista")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { novo = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Novo afazer")
                }
            }
        }
        .sheet(item: Binding(get: { editando.map(IdTexto.init) }, set: { editando = $0?.id })) { e in AfazerSheet(id: e.id) }
        .sheet(isPresented: $novo) { AfazerSheet(lista: id) }
        .sheet(isPresented: $listaAberta) { ListaSheet(id: id, aoExcluir: { voltar() }) }
    }

    private var dica: String {
        let exemplo = loja.compartilhado
            ? " Ex.: Trocar o filtro @\((loja.outrasPessoas.first?.name ?? "").lowercased().split(separator: " ").first ?? "") sáb"
            : " Ex.: Trocar o filtro sáb"
        return "\(loja.compartilhado ? "@nome diz quem faz; " : "")dia no fim: hoje, amanhã, sáb, 20/12.\(exemplo)"
    }

    private var campo: some View {
        HStack {
            TextField("Adicionar", text: $entrada)
                .focused($focoEntrada)
                .submitLabel(.return)
                .textInputAutocapitalization(.sentences)
                .onSubmit(adicionar)
                .accessibilityLabel("Adicionar em \(loja.nomeDaLista(id))")
            if !entrada.isEmpty {
                Button(action: adicionar) { Image(systemName: "plus.circle.fill").font(.title3) }
                    .buttonStyle(.plain).foregroundStyle(Color.amarelo)
                    .accessibilityLabel("Adicionar")
            }
        }
    }

    /// Return adiciona (com @quem e o dia) e mantém o teclado aberto (app.js: addChore).
    private func adicionar() {
        let raw = entrada
        entrada = ""
        focoEntrada = true
        DispatchQueue.main.async { focoEntrada = true }
        let p: ParseAfazer = loja.ler("parseChore(\(js(raw)), \(js(loja.pessoas)), \(js(loja.euId)), \(js(loja.hoje)))", ParseAfazer())
        guard !p.text.isEmpty else { return }
        loja.commit("chores", novoId(), ["text": .s(p.text), "list": .s(id), "who": .s(p.who ?? ""), "date": .s(p.date ?? ""), "cycle": "", "done": false, "added": .i(agoraMs())])
        var partes: [String] = []
        if let w = p.who, loja.compartilhado {
            partes.append(w.isEmpty ? "pra qualquer um" : w == loja.euId ? "pra você" : "pra \(loja.nomeDaPessoa(w))")
        }
        if let d = p.date, !d.isEmpty { partes.append(diaDoAfazer(d, hoje: loja.hoje).lowercased()) }
        if !partes.isEmpty { loja.avisar("Adicionado \(partes.joined(separator: ", ")).") }
    }

    private func linha(_ c: Afazer, mostrarHoje: Bool) -> some View {
        AfazerLinha(afazer: c, mostrarHoje: mostrarHoje) {
            alternar(c.id)
        } editar: { editando = c.id }
    }

    /// O que acabou de ser marcado fica no lugar um instante antes de descer (app.js: settling).
    private func alternar(_ cid: String) {
        assentando.ids.insert(cid)
        loja.alternarAfazer(cid)
        assentando.geracao += 1
        let g = assentando.geracao
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            if assentando.geracao == g { withAnimation { assentando.ids.removeAll() } }
        }
    }
}

struct Assentando { var ids: Set<String> = []; var geracao = 0 }

struct IdTexto: Identifiable { var id: String }

struct ParseAfazer: Decodable {
    var text = ""
    var who: String?
    var date: String?
}

/// Uma linha de afazer (app.js: choreRow): círculo com a cor de quem adicionou, quem pediu ou
/// quem fez, o dia e o disco de quem faz.
struct AfazerLinha: View {
    var afazer: Afazer
    var mostrarLista = false
    var mostrarHoje = true
    var permiteDeslizar = true
    @Environment(\.dynamicTypeSize) private var tamanho
    var alternar: () -> Void
    var editar: () -> Void
    @Environment(Loja.self) private var loja

    var body: some View {
        let c = afazer
        let feito = c.done
        let mostraDia = !c.date.isEmpty && !feito && (mostrarHoje || c.date != loja.hoje || !c.cycle.isEmpty)
        HStack(alignment: tamanho.isAccessibilitySize ? .top : .center, spacing: 6) {
            MarcaQuem(feito: c.done, cor: loja.corDaPessoa(c.by), rotulo: "\(c.done ? "Desmarcar" : "Concluir") \(c.text)", acao: alternar)
            Button(action: editar) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.text)
                        .foregroundStyle(feito ? Color.secundario : .white)
                        .strikethrough(feito, color: .secundario)
                    if !sub.isEmpty {
                        Text(sub).font(.footnote).foregroundStyle(Color.secundario)
                    }
                    if tamanho.isAccessibilitySize && mostraDia { chipDia }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !tamanho.isAccessibilitySize && mostraDia { chipDia }
            DiscoQuem(quem: c.who)
        }
        .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 14))
        .listRowBackground(Color.grupo)
        .swipeActions(edge: .leading) {
            if permiteDeslizar {
                Button(c.done ? "Desmarcar" : "Concluir", systemImage: c.done ? "arrow.uturn.backward" : "checkmark", action: alternar)
                    .tint(.amarelo)
            }
        }
        .swipeActions(edge: .trailing) {
            if permiteDeslizar {
                Button("Excluir", systemImage: "trash", role: .destructive) { loja.excluirAfazeres([c.id]) }.tint(.red)
            }
        }
        .contextMenu {
            Button(c.done ? "Desmarcar" : "Concluir", systemImage: c.done ? "circle" : "checkmark.circle", action: alternar)
            Button("Editar…", systemImage: "pencil", action: editar)
            Divider()
            Button("Excluir", systemImage: "trash", role: .destructive) { loja.excluirAfazeres([c.id]) }
        }
    }

    private var sub: String {
        let c = afazer
        let eu = loja.euId
        let pediu = loja.compartilhado && c.who == eu && !c.by.isEmpty && c.by != eu && !c.done ? "\(loja.nomeDaPessoa(c.by)) pediu" : ""
        let fez = c.done && !c.doneBy.isEmpty ? "\(c.doneBy == eu ? "Você fez" : "\(loja.nomeDaPessoa(c.doneBy)) fez") \(haQuanto(c.doneAt, hoje: loja.hoje))" : ""
        return [mostrarLista ? loja.nomeDaLista(c.list) : "", fez.isEmpty ? pediu : fez].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var chipDia: some View {
        let c = afazer
        let atrasado = c.date < loja.hoje
        let hoje = c.date == loja.hoje
        let cor: Color = atrasado ? .atrasado : hoje ? .amarelo : Color(white: 0.82)
        return HStack(spacing: 3) {
            if !c.cycle.isEmpty { Image(systemName: "repeat").font(.caption2) }
            Text(diaDoAfazer(c.date, hoje: loja.hoje))
        }
        .font(.caption)
        .foregroundStyle(cor)
        .padding(.horizontal, 7).padding(.vertical, 2)
        .background(Capsule().fill(atrasado || hoje ? cor.opacity(0.16) : Color.grupo2))
    }
}
