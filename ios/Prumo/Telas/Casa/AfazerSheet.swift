import SwiftUI

/// O formulário de afazer da Casa (app.js: choreSheet). `AfazerSheet(id:)` edita;
/// `AfazerSheet(lista:)` cria nessa lista (sem lista, na primeira).
struct AfazerSheet: View {
    var id: String? = nil
    var lista: String? = nil
    @Environment(Loja.self) private var loja
    @Environment(\.dismiss) private var fechar

    private enum Quando: String, CaseIterable { case none, today, tomorrow, day }

    private struct Rascunho: Equatable {
        var texto, lista, quem, data, ciclo: String
        var quando: Quando
    }
    private var rascunho: Rascunho {
        Rascunho(texto: texto, lista: listaId, quem: quem, data: quando == .day ? Datas.chave(data) : "",
                 ciclo: quando == .none ? "" : ciclo, quando: quando)
    }
    @State private var inicial: Rascunho?
    @State private var texto = ""
    @State private var listaId = ""
    @State private var quem = ""
    @State private var quando: Quando = .none
    @State private var data = Date()
    @State private var ciclo = ""
    @State private var confirmarExclusao = false
    @FocusState private var focoTexto: Bool

    private var original: Afazer? { id.flatMap { loja.afazer($0) } }
    private var ciclos: [[String]] { loja.ler("Object.entries(CYCLES)", []) }

    var body: some View {
        NavigationStack {
            Form {
                FaixaStatus()
                if loja.listasDaCasa.isEmpty {
                    Text("Crie uma lista primeiro.").foregroundStyle(Color.secundario)
                } else {
                    campos
                }
            }
            .fundoPrumo()
            .navigationTitle(id == nil ? "Novo afazer" : "Editar afazer")
            .navigationBarTitleDisplayMode(.inline)
            .acoesDeEdicao(alterado: inicial != nil && inicial != rascunho,
                           podeSalvar: !texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && loja.listaExiste(listaId),
                           salvar: salvar)
            .onAppear(perform: carregar)
        }
        .tint(.amarelo)
    }

    @ViewBuilder private var campos: some View {
        let listas = loja.listasDaCasa
        Section {
            TextField("O que fazer", text: $texto, axis: .vertical)
                .focused($focoTexto)
                .lineLimit(1...8)
        }
        if listas.count > 1 {
            Section("Lista") {
                Picker("Lista", selection: $listaId) {
                    ForEach(listas) { l in Text(l.name).tag(l.id) }
                }
                .pickerStyle(.inline).labelsHidden()
            }
        }
        if loja.compartilhado {
            Section("Quem faz") {
                Picker("Quem faz", selection: $quem) {
                    ForEach(loja.pessoas) { p in Text(p.id == loja.euId ? "Eu" : p.name).tag(p.id) }
                    Text("Qualquer um").tag("")
                }
                .pickerStyle(.segmented)
            }
        }
        Section("Quando") {
            Picker("Quando", selection: $quando.animation()) {
                Text("Sem dia").tag(Quando.none)
                Text("Hoje").tag(Quando.today)
                Text("Amanhã").tag(Quando.tomorrow)
                Text("Outro dia").tag(Quando.day)
            }
            .pickerStyle(.segmented)
            if quando == .day {
                DatePicker("Data", selection: $data, displayedComponents: .date)
                    .environment(\.locale, Locale(identifier: "pt_BR"))
            }
            if quando != .none {
                Picker("Repetir", selection: $ciclo) {
                    Text("Não repete").tag("")
                    ForEach(ciclos, id: \.self) { c in Text(c.count > 1 ? c[1] : "").tag(c.first ?? "") }
                }
            }
        }
        if let c = original {
            if let nota = rodape(c) {
                Section { } footer: { Text(nota) }
            }
            Section {
                Button("Excluir", role: .destructive) { confirmarExclusao = true }
                    .frame(maxWidth: .infinity)
                    .confirmationDialog("Excluir \(c.text)?", isPresented: $confirmarExclusao, titleVisibility: .visible) {
                        Button("Excluir", role: .destructive) {
                            loja.excluirAfazeres([c.id])
                            fechar()
                        }
                    }
            }
        }
    }

    /// "Mari adicionou há 2 h. Você fez ontem."
    private func rodape(_ c: Afazer) -> String? {
        guard !c.by.isEmpty else { return nil }
        var partes: [String] = []
        if loja.compartilhado {
            partes.append("\(c.by == loja.euId ? "Você adicionou" : "\(loja.nomeDaPessoa(c.by)) adicionou") \(haQuanto(c.added, hoje: loja.hoje)).")
        }
        if c.done && !c.doneBy.isEmpty {
            partes.append("\(c.doneBy == loja.euId ? "Você fez" : "\(loja.nomeDaPessoa(c.doneBy)) fez") \(haQuanto(c.doneAt, hoje: loja.hoje)).")
        }
        return partes.isEmpty ? nil : partes.joined(separator: " ")
    }

    private func carregar() {
        guard inicial == nil else { return }
        defer { inicial = rascunho }
        let listas = loja.listasDaCasa
        let hoje = loja.hoje
        if let c = original {
            texto = c.text; listaId = c.list; quem = c.who; ciclo = c.cycle
            quando = c.date.isEmpty ? .none : c.date == hoje ? .today : c.date == Datas.somar(hoje, dias: 1) ? .tomorrow : .day
            data = Datas.data(quando == .day ? c.date : Datas.somar(hoje, dias: 2))
        } else {
            listaId = lista.flatMap { l in listas.first { $0.id == l }?.id } ?? listas.first?.id ?? ""
            quem = ""
            data = Datas.data(Datas.somar(hoje, dias: 2))
            focoTexto = true
        }
    }

    private func salvar() {
        let valor = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !valor.isEmpty, !listaId.isEmpty else { return }
        let hoje = loja.hoje
        let dia: String = switch quando {
        case .none: ""
        case .today: hoje
        case .tomorrow: Datas.somar(hoje, dias: 1)
        case .day: Datas.chave(data)
        }
        let patch: [String: J] = ["text": .s(valor), "list": .s(listaId), "who": .s(quem), "date": .s(dia), "cycle": .s(dia.isEmpty ? "" : ciclo)]
        if let id, original != nil {
            loja.commit("chores", id, patch)
        } else {
            loja.commit("chores", novoId(), patch.merging(["done": false, "added": .i(agoraMs())]) { a, _ in a })
        }
        fechar()
    }
}

extension Loja {
    /// Marca ou desmarca um afazer (app.js: toggleChore), também a partir do Hoje: concluir um
    /// que se repete agenda o próximo, e desmarcar o desfaz.
    func alternarAfazer(_ id: String) {
        casaPreparar()
        commitJS("casa_toggleOps(\(js(id)), \(js(hoje)), \(agoraMs()))")
    }
    /// Os afazeres da Casa que aparecem no Hoje desta pessoa: dela ou de qualquer um, para hoje
    /// ou atrasados, e os concluídos hoje (model.js: choresForToday, app.js: hojeChores).
    var afazeresDeHoje: [Afazer] {
        casaLer("choresForToday(state, \(js(eu?.id ?? "")), \(js(hoje)), casa_doneToday(\(js(hoje))))", [])
    }
}
