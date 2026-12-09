import SwiftUI

/// O Calendário (app.js: pageHistory): a semana com um indicador por dia, qualquer dia passado
/// ou futuro, e as tarefas do dia escolhido. Dias passados trazem as pendentes para hoje.
/// Uma tarefa arrastada até um dia da semana vai para ele.
struct CalendarioView: View {
    var inicio: String
    @Environment(Loja.self) private var loja
    @Environment(\.abrirFolhaListas) private var abrir
    @Environment(\.dismiss) private var voltar
    @State private var data: String?
    @State private var escolhendo = false

    var body: some View {
        let d = data ?? inicio, hoje = loja.hoje
        ListaDoDia(data: d, calendario: true)
            .safeAreaInset(edge: .top, spacing: 0) {
                FaixaSemana(selecionado: d) { novo in withAnimation(.snappy) { data = novo } }
                    .padding(.horizontal, 8).padding(.bottom, 6)
                    .background(Color.black)
            }
            .navigationTitle(titulo(d))
            .navigationSubtitle(subtitulo(d))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { escolhendo = true } label: { Image(systemName: "calendar") }
                        .accessibilityLabel("Escolher dia")
                        .popover(isPresented: $escolhendo) {
                            DatePicker("Dia", selection: Binding(get: { Datas.data(d) }, set: { data = Datas.chave($0); escolhendo = false }), displayedComponents: .date)
                                .datePickerStyle(.graphical)
                                .environment(\.locale, Locale(identifier: "pt_BR"))
                                .padding()
                                .frame(minWidth: 320)
                                .presentationCompactAdaptation(.popover)
                        }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if d >= hoje {
                    // Hoje e os dias adiante recebem tarefas; os passados só devolvem o que ficou.
                    BotaoNovo(titulo: "Nova tarefa") { abrir(d > hoje ? .nova(quando: "later", data: d) : .nova(quando: "today")) }
                } else {
                    let n = loja.lerNumero("pendingOn(state, \(js(d))).length")
                    if n > 0 {
                        BotaoLargo(titulo: n == 1 ? "Trazer 1 pendente para hoje" : "Trazer \(n) pendentes para hoje") {
                            AcoesListas(loja: loja).trazer(de: d)
                            voltar()
                        }
                    }
                }
            }
    }

    private func titulo(_ d: String) -> String {
        let mesmo = d.prefix(7) == loja.hoje.prefix(7)
        return "\(SEMANA[Datas.diaDaSemana(d)]), \(Datas.dia(d))\(mesmo ? "" : " de \(MESES[Datas.mes(d) - 1])")"
    }
    private func subtitulo(_ d: String) -> String {
        let l = loja.listasLinhas("tasksForDay(state, \(js(d)))")
        if l.isEmpty { return "Nenhuma tarefa neste dia" }
        if d > loja.hoje { return plural(l.count, "tarefa prevista", "tarefas previstas") }
        return "\(l.filter(\.t.done).count) de \(l.count) feitas"
    }
}

/// A semana do dia escolhido: inicial, número e um ponto (amarelo com pendentes, cinza com
/// tudo feito, nenhum sem tarefas). ‹ › trocam de semana. Cada dia recebe tarefas arrastadas.
struct FaixaSemana: View {
    var selecionado: String
    /// O dia marcado em amarelo, se não for o `selecionado` (em Hoje, durante um arraste, a faixa
    /// pode mostrar outra semana e o marcado continua sendo o dia aberto).
    var marcado: String? = nil
    var escolher: (String) -> Void
    @Environment(Loja.self) private var loja

    var body: some View {
        let segunda = Datas.segunda(selecionado)
        let dias = (0..<7).map { Datas.somar(segunda, dias: $0) }
        let marcas: [Int] = loja.ler("\(js(dias)).map(d => { const l = tasksForDay(state, d); return !l.length ? 0 : l.every(t => t.done) ? 2 : 1; })", [])
        HStack(spacing: 2) {
            SetaSemana(icone: "chevron.left", rotulo: "Semana anterior") { escolher(Datas.somar(selecionado, dias: -7)) }
            ForEach(Array(dias.enumerated()), id: \.element) { i, d in
                DiaDaFaixa(dia: d, selecionado: d == (marcado ?? selecionado), hoje: d == loja.hoje, marca: i < marcas.count ? marcas[i] : 0) { escolher(d) }
            }
            SetaSemana(icone: "chevron.right", rotulo: "Próxima semana") { escolher(Datas.somar(selecionado, dias: 7)) }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.amarelo)
        .padding(.vertical, 6)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }
}

/// ‹ ou ›: toque troca de semana; uma tarefa arrastada parada em cima também, a cada
/// instante, como no PWA.
private struct SetaSemana: View {
    var icone: String
    var rotulo: String
    var acao: () -> Void
    @State private var espera: Task<Void, Never>?
    @State private var alvo = false

    var body: some View {
        Button(action: acao) {
            Image(systemName: icone).frame(width: 28, height: 52)
                .background(alvo ? Color.amarelo.opacity(0.3) : .clear, in: .rect(cornerRadius: 8))
        }
        .accessibilityLabel(rotulo)
        .dropDestination(for: String.self) { _, _ in false } isTargeted: { dentro in
            alvo = dentro
            espera?.cancel()
            guard dentro else { return }
            espera = Task {
                try? await Task.sleep(for: .milliseconds(600))
                while !Task.isCancelled {
                    acao()
                    try? await Task.sleep(for: .milliseconds(900))
                }
            }
        }
    }
}

private struct DiaDaFaixa: View {
    var dia: String
    var selecionado: Bool
    var hoje: Bool
    var marca: Int
    var acao: () -> Void
    @Environment(Loja.self) private var loja
    @State private var alvo = false

    var body: some View {
        Button(action: acao) {
            VStack(spacing: 3) {
                Text(SEMANA_INICIAL[Datas.diaDaSemana(dia)]).font(.caption2).foregroundStyle(Color.secundario)
                Text("\(Datas.dia(dia))")
                    .font(.body.weight(selecionado || hoje ? .bold : .regular).monospacedDigit())
                    .foregroundStyle(selecionado ? .black : hoje ? Color.amarelo : .white)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(selecionado ? Color.amarelo : alvo ? Color.amarelo.opacity(0.3) : .clear))
                Circle().fill(marca == 1 ? Color.amarelo : Color.secundario).frame(width: 5, height: 5)
                    .opacity(marca == 0 ? 0 : 1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(dataLonga(dia))
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first else { return false }
            AcoesListas(loja: loja).moverParaDia(id, dia)
            return true
        } isTargeted: { alvo = $0 }
    }
}
