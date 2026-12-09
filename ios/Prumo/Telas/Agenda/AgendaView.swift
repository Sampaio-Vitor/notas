import SwiftUI

/// A Agenda (app.js: viewReunioes): o que tem horário hoje, marcável; os próximos 6 dias com
/// as repetições e as avulsas; e "Mais adiante". Tocar numa repetição edita a repetição.
struct AgendaView: View {
    @Environment(Loja.self) private var loja
    @State private var folha: FolhaListas?

    /// Um item dos próximos dias: tarefa avulsa ou repetição (`repeats`).
    private struct Item: Decodable, Identifiable {
        var id: String, text: String, section: String, time: String, end: String, date: String
        var meeting: Bool, repeats: Bool
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: Chave.self)
            id = c.s("id"); text = c.s("text"); section = c.s("section"); time = c.s("time"); end = c.s("end")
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
        NavigationStack {
            List {
                FaixaStatus()
                if agora.isEmpty {
                    Vazio(texto: "Nada na agenda hoje.")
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
                        Cabecalho(titulo: cap(proximoDia(dia.date, hoje: hoje)), contagem: "\(dia.items.count)")
                    }
                }
                if !visao.adiante.isEmpty {
                    Section {
                        ForEach(visao.adiante) { item in linha(item, mostrarDia: true, secoes: secoes) }
                    } header: {
                        Cabecalho(titulo: "Mais adiante", contagem: "\(visao.adiante.count)")
                    }
                }
            }
            .fundoPrumo()
            .refreshable { await loja.sync() }
            .navigationTitle("Agenda")
            .navigationSubtitle(dataLonga(hoje))
            .safeAreaInset(edge: .bottom) {
                BotaoNovo(titulo: "Nova reunião") { folha = .nova(quando: "today", reuniao: true) }
            }
        }
        .folhasListas($folha)
    }

    /// Os próximos 6 dias (repetições do dia e avulsas, por horário) e o que vem depois.
    private func consulta(_ hoje: String) -> String {
        """
        (() => {
          const today = \(js(hoje)), days = Array.from({length: 6}, (_, i) => { const d = new Date(today + 'T12:00:00'); d.setDate(d.getDate() + i + 1); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`; });
          const once = scheduledTasks(state, today).filter(onAgenda), horizon = days[days.length - 1];
          const dias = days.map(date => ({date, items: [
            ...live(state, 'repeats').filter(r => onAgenda(r) && repeatsOn(r, date) && !state.tasks[occurrenceId(r.id, date)]).map(r => ({...r, date, repeats: true})),
            ...once.filter(t => t.date === date)].sort((a, b) => (a.time || '99').localeCompare(b.time || '99'))})).filter(d => d.items.length);
          return {dias, adiante: once.filter(t => t.date > horizon)};
        })()
        """
    }

    private func linha(_ item: Item, mostrarDia: Bool, secoes: [Secao]) -> some View {
        Button {
            folha = item.repeats ? .repeticao(item.id) : .editar(item.id)
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.text).foregroundStyle(.white)
                    HStack(spacing: 0) {
                        if mostrarDia { Text(diaCurto(item.date)).foregroundStyle(Color.amarelo); Text(" · ") }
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
        .contextMenu {
            if !item.repeats, let t = loja.listasTarefa(item.id) {
                MenuDaTarefa(t: t, prevista: false, temPassos: false)
            }
        }
    }
}
