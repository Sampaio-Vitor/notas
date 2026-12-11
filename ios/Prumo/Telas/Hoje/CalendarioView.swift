import SwiftUI

/// O Calendário (app.js: pageHistory): a semana com um indicador por dia, qualquer dia passado
/// ou futuro, e as tarefas do dia escolhido. Dias passados trazem as pendentes para hoje.
/// Uma tarefa arrastada até um dia da semana vai para ele. "Próximos dias" mostra a antiga Agenda.
struct CalendarioView: View {
    var inicio: String
    @Environment(Loja.self) private var loja
    @Environment(\.abrirFolhaListas) private var abrir
    @Environment(\.dismiss) private var voltar
    @State private var data: String?
    @State private var escolhendo = false
    @Binding var proximos: Bool

    var body: some View {
        let d = data ?? inicio, hoje = loja.hoje
        Group {
            if proximos { ProximosDiasView() } else { ListaDoDia(data: d, calendario: true) }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 8) {
                Picker("Mostrar", selection: $proximos.animation(.snappy)) {
                    Text("Dia").tag(false)
                    Text("Próximos dias").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                if !proximos {
                    FaixaSemana(selecionado: d) { novo in withAnimation(.snappy) { data = novo } }
                        .padding(.horizontal, 8)
                }
            }
            .padding(.bottom, 6)
            .background(Color.black)
        }
        .navigationTitle(proximos ? "Calendário" : titulo(d))
        .navigationSubtitle(proximos ? dataLonga(hoje) : subtitulo(d))
        // Compacto: o título grande ficaria escondido atrás do seletor e da semana.
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !proximos {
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
            ToolbarItem(placement: .topBarTrailing) {
                if proximos {
                    Button("Nova reunião", systemImage: "plus") { abrir(.nova(quando: "today", reuniao: true)) }
                } else if d >= hoje {
                    Button("Nova tarefa", systemImage: "plus") {
                        abrir(d > hoje ? .nova(quando: "later", data: d) : .nova(quando: "today"))
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !proximos && d < hoje {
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
        if d > loja.hoje && !l.contains(where: \.t.done) { return plural(l.count, "tarefa prevista", "tarefas previstas") }
        return "\(l.filter(\.t.done).count) de \(l.count) feitas"
    }
}

/// A semana do dia escolhido: abreviação, número e um ponto (amarelo com pendentes, cinza com
/// tudo feito, nenhum sem tarefas). ‹ › trocam de semana. Cada dia recebe tarefas arrastadas.
/// Hoje, durante um arraste, usa a `FaixaArraste`.
struct FaixaSemana: View {
    var selecionado: String
    var escolher: (String) -> Void
    @Environment(Loja.self) private var loja

    var body: some View {
        let segunda = Datas.segunda(selecionado)
        let dias = (0..<7).map { Datas.somar(segunda, dias: $0) }
        let marcas: [Int] = loja.ler("\(js(dias)).map(d => { const l = tasksForDay(state, d); return !l.length ? 0 : l.every(t => t.done) ? 2 : 1; })", [])
        let anterior = SetaSemana(icone: "chevron.left", rotulo: "Semana anterior") { escolher(Datas.somar(selecionado, dias: -7)) }
        let proxima = SetaSemana(icone: "chevron.right", rotulo: "Próxima semana") { escolher(Datas.somar(selecionado, dias: 7)) }
        let semana = HStack(spacing: 0) {
            ForEach(Array(dias.enumerated()), id: \.element) { i, d in
                DiaDaFaixa(dia: d, selecionado: d == selecionado, hoje: d == loja.hoje, marca: i < marcas.count ? marcas[i] : 0) { escolher(d) }
            }
        }
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) { anterior; semana; proxima }.frame(minWidth: 9 * 44)
            VStack(spacing: 0) {
                HStack {
                    anterior
                    Spacer()
                    Text("\(MESES[Datas.mes(selecionado) - 1].capitalized) \(String(selecionado.prefix(4)))")
                        .foregroundStyle(.white).font(.subheadline.weight(.medium))
                    Spacer()
                    proxima
                }
                semana
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.amarelo)
        .padding(.vertical, 6)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }
}

/// ‹ ou ›: troca de semana.
private struct SetaSemana: View {
    var icone: String
    var rotulo: String
    var acao: () -> Void

    var body: some View {
        Button(action: acao) { Image(systemName: icone).frame(width: 44, height: 44).contentShape(Rectangle()) }
            .accessibilityLabel(rotulo)
    }
}

/// Em Hoje, durante um arraste: hoje e os próximos 6 dias, sem setas; soltar num dia move a
/// tarefa para ele. Para mais longe, "Mover para data…" no menu da tarefa.
struct FaixaArraste: View {
    @Environment(Loja.self) private var loja

    var body: some View {
        let dias = (0..<7).map { Datas.somar(loja.hoje, dias: $0) }
        let marcas: [Int] = loja.ler("\(js(dias)).map(d => { const l = tasksForDay(state, d); return !l.length ? 0 : l.every(t => t.done) ? 2 : 1; })", [])
        HStack(spacing: 2) {
            ForEach(Array(dias.enumerated()), id: \.element) { i, d in
                DiaDaFaixa(dia: d, selecionado: false, hoje: i == 0, marca: i < marcas.count ? marcas[i] : 0, rotulo: i == 0 ? "Hoje" : nil) {}
            }
        }
        .buttonStyle(.plain)
        .padding(.vertical, 6).padding(.horizontal, 4)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }
}

private struct DiaDaFaixa: View {
    var dia: String
    var selecionado: Bool
    var hoje: Bool
    var marca: Int
    /// No lugar da abreviação do dia da semana ("Hoje" na faixa do arraste).
    var rotulo: String? = nil
    var acao: () -> Void
    @Environment(Loja.self) private var loja
    @State private var alvo = false

    var body: some View {
        Button(action: acao) {
            VStack(spacing: 3) {
                Text(rotulo ?? SEMANA_CURTA[Datas.diaDaSemana(dia)]).font(.caption2).foregroundStyle(Color.secundario)
                Text("\(Datas.dia(dia))")
                    .font(.body.weight(selecionado || hoje ? .bold : .regular).monospacedDigit())
                    .foregroundStyle(selecionado ? .black : hoje ? Color.amarelo : .white)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(selecionado ? Color.amarelo : alvo ? Color.amarelo.opacity(0.3) : .clear))
                Circle().fill(marca == 1 ? Color.amarelo : Color.secundario).frame(width: 5, height: 5)
                    .opacity(marca == 0 ? 0 : 1)
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .lineLimit(1).minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(dataLonga(dia))
        .accessibilityAddTraits(selecionado ? .isSelected : [])
        .accessibilityValue([hoje ? "Hoje" : "", marca == 1 ? "Tarefas pendentes" : marca == 2 ? "Tudo feito" : "Sem tarefas"]
            .filter { !$0.isEmpty }.joined(separator: ", "))
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first else { return false }
            AcoesListas(loja: loja).moverParaDia(id, dia)
            return true
        } isTargeted: { alvo = $0 }
    }
}
