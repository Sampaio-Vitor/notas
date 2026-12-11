import SwiftUI

/// A aba Notas: as fixadas em cartões e o resto pela última edição (Hoje, Últimos 7 dias, depois
/// mês a mês), com busca no título e no texto e filtro pelas seções das tarefas. O que um agente
/// escreveu leva o nome dele e um ponto amarelo até a nota ser aberta (app.js: viewNotas, memoRows).
struct NotasView: View {
    @Environment(Loja.self) private var loja
    @Environment(Rotas.self) private var rotas
    @State private var caminho: [DestinoNotas] = []
    @Environment(\.dynamicTypeSize) private var tamanho
    @State private var busca = ""
    @State private var secao = ""
    @State private var novaNota = false

    var body: some View {
        NavigationStack(path: $caminho) {
            lista
                .navigationTitle("Notas")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Nova nota", systemImage: "plus") { novaNota = true }
                    }
                }
                .navigationDestination(for: DestinoNotas.self) { d in
                    switch d {
                    case .nota(let id): NotaView(id: id) { abrirNova($0) }
                    case .apagadas: ApagadasView()
                    }
                }
        }
        .sheet(isPresented: $novaNota) {
            EditorNota(id: nil, secao: secaoAtiva) { abrirNova($0) }
        }
        .onAppear(perform: abrirDestino)
        .onChange(of: rotas.destino.map { "\($0.tipo):\($0.id)" }) { abrirDestino() }
    }

    // MARK: Lista

    private var secaoAtiva: String { loja.secoesDeNotas.contains { $0.id == secao } ? secao : "" }
    private var procurando: Bool { !loja.buscaVazia(busca) }

    private var filtrando: Bool { procurando || !secaoAtiva.isEmpty }

    private func subtitulo(_ achadas: [LinhaNota]) -> Text {
        let total = loja.notasTotal
        if filtrando {
            let novas = achadas.filter(\.nova).count
            let sufixo = novas > 0 ? " · \(plural(novas, "nova", "novas"))" : ""
            return Text("\(achadas.count) de \(plural(total, "nota", "notas"))\(sufixo)")
        }
        let novas = loja.notasNaoVistas
        guard total > 0 else { return Text("") }
        if novas == 0 { return Text(plural(total, "nota", "notas")) }
        return Text("\(plural(total, "nota", "notas")) · \(Text(plural(novas, "nova", "novas")).foregroundStyle(Color.amarelo))")
    }

    private var lista: some View {
        let total = loja.notasTotal
        let apagadas = loja.notasApagadas.count
        let achadas = loja.notasLinhas(secao: secaoAtiva, busca: busca)
        let secoes = loja.secoes
        return List {
            FaixaStatus()
            if total == 0 && apagadas == 0 {
                vazio
            } else {
                if !loja.secoesDeNotas.isEmpty { chips }
                if filtrando {
                    HStack {
                        if procurando { subtitulo(achadas).font(.subheadline).foregroundStyle(Color.secundario) }
                        Spacer()
                        Button("Limpar filtros") { busca = ""; secao = "" }.buttonStyle(.borderless)
                    }
                    .listRowBackground(Color.clear)
                }
                if achadas.isEmpty {
                    Vazio(texto: filtrando ? "Nenhuma nota encontrada." : "Nenhuma nota.")
                } else if procurando {
                    Section {
                        ForEach(achadas) { m in linha(m, secoes: secoes, achado: m.linha) }
                    }
                } else {
                    let fixadas = achadas.filter(\.pinned)
                    if !fixadas.isEmpty {
                        Section { cartoes(fixadas, secoes: secoes) } header: { Cabecalho(titulo: "Fixadas") }
                    }
                    ForEach(gruposDeNotas(achadas.filter { !$0.pinned }, hoje: loja.hoje), id: \.nome) { g in
                        Section {
                            ForEach(g.itens) { m in linha(m, secoes: secoes) }
                        } header: { Cabecalho(titulo: g.nome) }
                    }
                }
                if apagadas > 0 {
                    Section {
                        NavigationLink(value: DestinoNotas.apagadas) {
                            HStack {
                                Label("Apagadas", systemImage: "trash").foregroundStyle(.white)
                                Spacer()
                                Text("\(apagadas)").foregroundStyle(Color.secundario)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .fundoPrumo()
        .refreshable { await loja.sync() }
        .searchable(text: $busca, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar")
        .animation(.default, value: achadas.map(\.id))
        .navigationSubtitle(subtitulo(achadas))
    }

    private var vazio: some View {
        VStack(spacing: 10) {
            Text("Nenhuma nota ainda.").font(.title3.weight(.semibold)).foregroundStyle(.white)
            Text("Texto livre em Markdown, para o que não é tarefa, conta nem lista.")
                .font(.subheadline).foregroundStyle(Color.secundario).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .listRowBackground(Color.clear)
    }

    /// Só as seções que têm notas, com as cores das tarefas.
    private var chips: some View {
        let lista = loja.secoesDeNotas, todas = loja.secoes
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("Todas", cor: nil, ligado: secaoAtiva.isEmpty) { secao = "" }
                ForEach(lista) { s in
                    chip(s.name, cor: corDaSecao(s.id, em: todas), ligado: secaoAtiva == s.id) { secao = s.id }
                }
            }
            .padding(.horizontal, 16)
        }
        .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
        .listRowBackground(Color.clear)
        .accessibilityLabel("Filtrar por seção")
    }

    private func chip(_ nome: String, cor: Color?, ligado: Bool, acao: @escaping () -> Void) -> some View {
        Button(action: acao) {
            HStack(spacing: 6) {
                if let cor { Bolinha(cor: cor) }
                Text(nome)
            }
            .font(.subheadline.weight(ligado ? .semibold : .regular))
            .foregroundStyle(ligado ? Color.amarelo : Color(white: 0.82))
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(Capsule().fill(ligado ? Color.amarelo.opacity(0.16) : Color.grupo))
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: ligado)
        .accessibilityAddTraits(ligado ? .isSelected : [])
    }

    // MARK: Linhas e cartões

    private func contexto(_ m: LinhaNota, _ secoes: [Secao], achado: String = "") -> String {
        [m.pinned ? "Fixada" : "", secoes.first { $0.id == m.section }?.name ?? "",
         m.agent, m.progresso, achado.isEmpty ? m.resumoCurto : achado, quandoNota(m.quando, hoje: loja.hoje)]
            .filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private func linha(_ m: LinhaNota, secoes: [Secao], achado: String = "") -> some View {
        Button { caminho.append(.nota(m.id)) } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(m.titulo).font(.body.weight(.semibold)).foregroundStyle(.white).lineLimit(tamanho.isAccessibilitySize ? nil : 2)
                    detalhe(m, achado: achado).font(.subheadline).foregroundStyle(Color.secundario).lineLimit(tamanho.isAccessibilitySize ? 3 : 1)
                }
                Spacer(minLength: 0)
                if secoes.contains(where: { $0.id == m.section }) { Bolinha(cor: corDaSecao(m.section, em: secoes)) }
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
            .overlay(alignment: .topLeading) {
                if m.nova { Bolinha(cor: .amarelo, tamanho: 7).offset(x: -13, y: 8) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(m.nova ? "Nova: \(m.titulo)" : m.titulo)
        .accessibilityValue(contexto(m, secoes, achado: achado))
        .swipeActions(edge: .leading) {
            Button { loja.fixarNota(m.id, !m.pinned) } label: {
                Label(m.pinned ? "Desafixar" : "Fixar", systemImage: m.pinned ? "pin.slash.fill" : "pin.fill")
            }
            .tint(.amarelo)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { loja.apagarNota(m.id) } label: { Label("Apagar", systemImage: "trash") }
                .tint(.red)
        }
        .contextMenu { menuDaLinha(m) }
    }

    /// "10:42 · ✦ Claude · 2 de 5 · começo do texto" (na busca, a linha encontrada).
    private func detalhe(_ m: LinhaNota, achado: String) -> Text {
        var partes: [Text] = [Text(quandoNota(m.quando, hoje: loja.hoje)).monospacedDigit()]
        if !m.agent.isEmpty { partes.append(Text("\(Image(systemName: "sparkle")) \(m.agent)").foregroundStyle(Color.amarelo)) }
        if !m.progresso.isEmpty { partes.append(Text(m.progresso).monospacedDigit()) }
        let texto = achado.isEmpty ? m.resumo : achado
        if !texto.isEmpty { partes.append(Text(texto)) }
        return partes.dropFirst().reduce(partes[0]) { Text("\($0) · \($1)") }
    }

    private func cartoes(_ lista: [LinhaNota], secoes: [Secao]) -> some View {
        let colunas = tamanho.isAccessibilitySize || lista.count == 1 ? 1 : 2
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: colunas), spacing: 10) {
            ForEach(lista) { m in
                Button { caminho.append(.nota(m.id)) } label: { cartao(m, secoes: secoes) }
                    .buttonStyle(.plain)
                    .contextMenu { menuDaLinha(m) }
                    .accessibilityValue(contexto(m, secoes))
                    .accessibilityLabel(m.nova ? "Nova: \(m.titulo)" : m.titulo)
            }
        }
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
    }

    private func cartao(_ m: LinhaNota, secoes: [Secao]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(m.titulo).font(.body.weight(.semibold)).foregroundStyle(.white).lineLimit(tamanho.isAccessibilitySize ? nil : 3)
                .padding(.trailing, m.nova ? 12 : 0)
            if !m.resumoCurto.isEmpty {
                Text(m.resumoCurto).font(.footnote).foregroundStyle(Color.secundario).lineLimit(2)
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                if secoes.contains(where: { $0.id == m.section }) { Bolinha(cor: corDaSecao(m.section, em: secoes)) }
                Text([m.progresso, quandoNota(m.quando, hoje: loja.hoje)].filter { !$0.isEmpty }.joined(separator: " · "))
                    .monospacedDigit()
            }
            .font(.caption).foregroundStyle(Color.secundario)
        }
        .frame(maxWidth: .infinity, minHeight: 116, alignment: .topLeading)
        .padding(.horizontal, 13).padding(.vertical, 12)
        .background(Color.grupo, in: .rect(cornerRadius: 14))
        .overlay(alignment: .topTrailing) {
            if m.nova { Bolinha(cor: .amarelo).padding(.top, 16).padding(.trailing, 11) }
        }
        .contentShape(.rect(cornerRadius: 14))
    }

    @ViewBuilder private func menuDaLinha(_ m: LinhaNota) -> some View {
        Button(m.pinned ? "Desafixar" : "Fixar", systemImage: m.pinned ? "pin.slash" : "pin") { loja.fixarNota(m.id, !m.pinned) }
        Button("Apagar", systemImage: "trash", role: .destructive) { loja.apagarNota(m.id) }
    }

    // MARK: Navegação

    /// Depois de criar uma nota, ela abre.
    private func abrirNova(_ id: String) {
        caminho = [.nota(id)]
    }

    /// `prumo://notas/<id>` e toques em notificações.
    private func abrirDestino() {
        guard let d = rotas.destino, d.tipo == "nota" else { return }
        rotas.destino = nil
        busca = ""
        caminho = [.nota(d.id)]
    }
}
