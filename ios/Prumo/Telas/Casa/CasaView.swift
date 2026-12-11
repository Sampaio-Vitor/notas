import SwiftUI

/// Para onde a Casa navega: Compras ou uma lista de afazeres.
enum DestinoCasa: Hashable { case compras, lista(String) }

/// A aba Casa (app.js: viewCasa): Pra você, as listas como cartões, as notas fixas e, com mais
/// de uma pessoa, as novidades da semana. Compras e as listas abrem por cima.
struct CasaView: View {
    @Environment(Loja.self) private var loja
    @Environment(Rotas.self) private var rotas
    @State private var caminho: [DestinoCasa] = []
    @Environment(\.dynamicTypeSize) private var tamanho
    @State private var listaCriada: String?
    @State private var criandoParaAfazer = false
    @State private var editando: String?
    @State private var novoAfazer: IdTexto?
    @State private var novaLista = false
    @State private var nota: IdTexto?
    @State private var novaNota = false

    var body: some View {
        NavigationStack(path: $caminho) {
            visaoGeral
                .navigationDestination(for: DestinoCasa.self) { d in
                    switch d {
                    case .compras: ComprasView()
                    case .lista(let id): ListaView(id: id)
                    }
                }
        }
        .tint(.amarelo)
        .onAppear(perform: abrirDestino)
        .onChange(of: rotas.destino?.id) { abrirDestino() }
    }

    /// `prumo://casa/<lista>` (ou `compras`).
    private func abrirDestino() {
        guard let d = rotas.destino, d.tipo == "lista" else { return }
        rotas.destino = nil
        if d.id == "compras" { caminho = [.compras] }
        // O link pode chegar antes da sincronização. A própria lista acompanha a Loja.
        else if !d.id.isEmpty { caminho = [.lista(d.id)] }
    }

    private var visaoGeral: some View {
        let paraVoce: [Afazer] = loja.casaLer("casa_forYou(\(js(loja.euId)))", [])
        let cartoes: CasaCartoes? = { loja.casaPreparar(); return loja.lerTalvez("casa_tiles(\(js(loja.hoje)))") }()
        let notas: [CasaNota] = loja.casaLer("casa_notes()", [])
        let novidades: [CasaEvento] = loja.compartilhado ? loja.casaLer("casa_news(\(js(loja.euId)), \(agoraMs()), 7)", []) : []
        return List {
            FaixaStatus()
            Text(loja.nomesDaCasa)
                .font(.subheadline).foregroundStyle(Color.secundario)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            if !paraVoce.isEmpty {
                Section {
                    ForEach(paraVoce) { c in
                        AfazerLinha(afazer: c, mostrarLista: true, alternar: { loja.alternarAfazer(c.id) }, editar: { editando = c.id })
                            .listRowBackground(Color(hex: loja.eu?.color ?? "#ffd60a").opacity(0.12))
                    }
                } header: { Cabecalho(titulo: "Pra você", contagem: "\(paraVoce.count)") }
            }
            Section {
                if let cartoes { grade(cartoes) }
            } header: { Cabecalho(titulo: "Listas") }
            Section {
                ForEach(notas) { n in
                    Button { nota = IdTexto(id: n.id) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(n.label).foregroundStyle(.white).lineLimit(tamanho.isAccessibilitySize ? nil : 2)
                            if !n.snippet.isEmpty {
                                Text(n.snippet).font(.footnote).foregroundStyle(Color.secundario).lineLimit(2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.grupo)
                }
                Button("Nova nota da Casa") { novaNota = true }
                    .foregroundStyle(Color.amarelo)
                    .listRowBackground(Color.grupo)
            } header: { Cabecalho(titulo: "Notas fixas", contagem: notas.isEmpty ? "" : "\(notas.count)") }
            if loja.compartilhado {
                Section {
                    if novidades.isEmpty {
                        Text("Nada novo nos últimos 7 dias.").font(.subheadline).foregroundStyle(Color.secundario)
                            .listRowBackground(Color.grupo)
                    }
                    if loja.casaTemNovidade {
                        Button("Marcar novidades como vistas") { loja.marcarCasaVista() }
                    }
                    ForEach(Array(novidades.enumerated()), id: \.offset) { _, e in novidade(e) }
                } header: { Cabecalho(titulo: "Novidades") }
            }
        }
        .fundoPrumo()
        .refreshable { await loja.sync() }
        .navigationTitle("Casa")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Novo afazer", systemImage: "checkmark.circle") {
                        if let lista = loja.listasDaCasa.first {
                            novoAfazer = IdTexto(id: lista.id)
                        } else {
                            criandoParaAfazer = true
                            novaLista = true
                        }
                    }
                    Button("Nova lista", systemImage: "list.bullet") { novaLista = true }
                    Button("Nova nota da Casa", systemImage: "doc.text") { novaNota = true }
                } label: { Label("Adicionar à Casa", systemImage: "plus") }
            }
        }
        .sheet(item: Binding(get: { editando.map(IdTexto.init) }, set: { editando = $0?.id })) { e in AfazerSheet(id: e.id) }
        .sheet(item: $novoAfazer) { lista in AfazerSheet(lista: lista.id) }
        .sheet(isPresented: $novaLista, onDismiss: {
            defer { criandoParaAfazer = false; listaCriada = nil }
            guard let id = listaCriada else { return }
            if criandoParaAfazer { novoAfazer = IdTexto(id: id) }
            else { caminho = [.lista(id)] }
        }) {
            ListaSheet(paraAfazer: criandoParaAfazer, aoCriar: { listaCriada = $0 })
        }
        .sheet(item: $nota) { n in NotaFixaSheet(id: n.id) }
        .sheet(isPresented: $novaNota) { NotaFixaSheet() }
    }

    private func grade(_ c: CasaCartoes) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: tamanho.isAccessibilitySize ? 1 : 2), spacing: 10) {
            Cartao(icone: "cart.fill", cor: .amarelo, nome: "Compras", contagem: c.compras.count,
                   sub: Text(c.compras.count > 0 ? c.compras.preview : "Lista vazia")) { caminho = [.compras] }
            ForEach(Array(c.lists.enumerated()), id: \.element.id) { i, l in
                Cartao(icone: "checkmark", cor: Color(hex: CORES_LISTA[i % CORES_LISTA.count]), nome: l.name, contagem: l.count,
                       sub: l.late > 0 ? Text(plural(l.late, "atrasada", "atrasadas")).foregroundStyle(Color.atrasado)
                                       : Text(l.count > 0 ? l.preview : "Nada pendente")) { caminho = [.lista(l.id)] }
            }
            Button { novaLista = true } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "plus").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.amarelo)
                        .frame(width: 28, height: 28).background(Circle().fill(Color.grupo2))
                    Spacer(minLength: 0)
                    Text("Nova lista").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    Text("Viagem, presentes…").font(.caption).foregroundStyle(Color.secundario)
                }
                .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.linha, style: StrokeStyle(lineWidth: 1, dash: [4])))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
    }

    private func novidade(_ e: CasaEvento) -> some View {
        let p = loja.pessoa(e.who)
        return HStack(alignment: .top, spacing: 10) {
            if let p { Avatar(pessoa: p, tamanho: 24) }
            VStack(alignment: .leading, spacing: 2) {
                Text("\(p?.name ?? "") \(e.verb) \(Text(e.item).bold())\(e.tail.isEmpty ? "" : " \(e.tail)")")
                    .font(.subheadline)
                Text("\(haQuanto(e.at, hoje: loja.hoje)) · \(e.where)").font(.caption).foregroundStyle(Color.secundario)
            }
        }
        .listRowBackground(Color.grupo)
    }
}

/// Um cartão de lista na Casa (app.js: casaTiles).
private struct Cartao: View {
    var icone: String
    var cor: Color
    var nome: String
    var contagem: Int
    var sub: Text
    var acao: () -> Void
    var body: some View {
        Button(action: acao) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: icone).accessibilityHidden(true).font(.system(size: 13, weight: .bold)).foregroundStyle(.black)
                    .frame(width: 28, height: 28).background(Circle().fill(cor))
                Spacer(minLength: 0)
                HStack {
                    Text(nome).font(.subheadline.weight(.semibold)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if contagem > 0 { Text("\(contagem)").font(.subheadline).foregroundStyle(Color.secundario) }
                }
                sub.font(.caption).foregroundStyle(Color.secundario).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.grupo))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension Loja {
    /// Outra pessoa adicionou ou pediu algo desde a última vez que esta abriu a Casa (ponto na aba).
    var casaTemNovidade: Bool {
        guard compartilhado else { return false }
        casaPreparar()
        return lerBool("casa_unseen(\(js(euId)), \(agoraMs()))")
    }
}
