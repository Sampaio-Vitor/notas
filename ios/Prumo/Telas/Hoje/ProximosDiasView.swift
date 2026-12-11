import SwiftUI

/// Os próximos dias, no Calendário (era a aba Agenda; app.js: viewReunioes): o que tem horário
/// hoje, marcável; os próximos 6 dias com as repetições e as avulsas; e "Mais adiante". Tocar
/// numa repetição edita a repetição.
struct ProximosDiasView: View {
    @Environment(Loja.self) private var loja
    @Environment(\.abrirFolhaListas) private var abrir

    /// Um item dos próximos dias: tarefa avulsa ou repetição (`repeats`).
    private struct Item: Decodable, Identifiable {
        var id: String, text: String, section: String, time: String, end: String, date: String
        var meeting: Bool, repeats: Bool
        var linha: LinhaDia?
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: Chave.self)
            id = c.s("id"); text = c.s("text"); section = c.s("section"); time = c.s("time"); end = c.s("end")
            linha = try? c.decode(LinhaDia.self, forKey: Chave("linha"))
            date = c.s("date"); meeting = c.b("meeting"); repeats = c.b("repeats")
        }
    }
    private struct Dia: Decodable { var date: String; var items: [Item] }
    private struct Visao: Decodable { var dias: [Dia]; var adiante: [Item] }

    var body: some View {
        let hoje = loja.hoje
        let agora = loja.listasLinhas("live(state, 'tasks').filter(t => t.date === \(js(hoje)) && onAgenda(t))")
        let visao = loja.ler(consulta(hoje), Visao(dias: [], adiante: []))
        let secoes = loja.secoes
        List {
            FaixaStatus()
            if agora.isEmpty {
                Vazio(texto: "Nada com horário hoje.")
            } else {
                Section {
                    ForEach(EstadoListas.shared.ordenar(agora)) { l in LinhasDaTarefa(linha: l) }
                } header: {
                    Cabecalho(titulo: "Hoje", contagem: deTotal(agora))
                }
            }
            ForEach(visao.dias, id: \.date) { dia in
                Section {
                    ForEach(dia.items) { item in linha(item, mostrarDia: false, secoes: secoes) }
                } header: {
                    Cabecalho(titulo: cap(proximoDia(dia.date, hoje: hoje)), contagem: contagem(dia.items))
                }
            }
            if !visao.adiante.isEmpty {
                Section {
                    ForEach(visao.adiante) { item in linha(item, mostrarDia: true, secoes: secoes) }
                } header: {
                    Cabecalho(titulo: "Mais adiante", contagem: contagem(visao.adiante))
                }
            }
        }
        .fundoPrumo()
        .refreshable { await loja.sync() }
    }

    private func contagem(_ itens: [Item]) -> String {
        let feitas = itens.filter { $0.linha?.t.done == true }.count
        return feitas > 0 ? "\(feitas) de \(itens.count)" : "\(itens.count)"
    }

    /// Os próximos 6 dias (repetições do dia e avulsas, por horário) e o que vem depois.
    private func consulta(_ hoje: String) -> String {
        """
        (() => {
          const today = \(js(hoje)), days = Array.from({length: 6}, (_, i) => { const d = new Date(today + 'T12:00:00'); d.setDate(d.getDate() + i + 1); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`; });
          const once = hjLinhas(scheduledTasks(state, today).filter(onAgenda)).map(linha => ({...linha.t, linha}));
          const horizon = days[days.length - 1];
          const dias = days.map(date => ({date, items: [
            ...live(state, 'repeats').filter(r => onAgenda(r) && repeatsOn(r, date) && !state.tasks[occurrenceId(r.id, date)]).map(r => ({...r, date, repeats: true})),
            ...once.filter(t => t.date === date)].sort((a, b) => (a.time || '99').localeCompare(b.time || '99'))})).filter(d => d.items.length);
          return {dias, adiante: once.filter(t => t.date > horizon)};
        })()
        """
    }

    @ViewBuilder private func linha(_ item: Item, mostrarDia: Bool, secoes: [Secao]) -> some View {
        if let linha = item.linha {
            let legenda = (mostrarDia ? diaCurto(item.date) + " · " : "") + loja.nomeDaSecao(item.section)
            LinhasDaTarefa(linha: linha, legenda: legenda)
        } else {
            linhaRepeticao(item, secoes: secoes)
        }
    }

    private func linhaRepeticao(_ item: Item, secoes: [Secao]) -> some View {
        Button {
            abrir(.repeticao(item.id))
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.text).foregroundStyle(.white)
                    HStack(spacing: 0) {
                        Text(secoes.first { $0.id == item.section }?.name ?? "Sem seção")
                    }
                    .font(.subheadline).foregroundStyle(Color.secundario)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !item.time.isEmpty || item.repeats {
                    HStack(spacing: 3) {
                        if item.repeats { Image(systemName: "repeat").font(.caption2) }
                        Text(rotuloHora(time: item.time, end: item.end, meeting: item.meeting)).monospacedDigit()
                    }
                    .font(.subheadline).foregroundStyle(Color.secundario)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
