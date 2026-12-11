import SwiftUI

/// Ajustes → Repetições (app.js: pageRepeats): as tarefas que se repetem, por seção, com a regra
/// e a próxima data. Tocar abre a repetição no formulário de tarefa.
struct RepeticoesView: View {
    @Environment(Loja.self) private var loja
    @State private var aberta: RepeticaoAberta?

    private struct Linha: Decodable { var r: Repeticao; var next: String? }
    private struct RepeticaoAberta: Identifiable { var id: String }

    var body: some View {
        let linhas: [Linha] = loja.ler("""
        (() => { const base = new Date(\(js(loja.hoje)) + 'T12:00:00').getTime(); \
        return live(state, 'repeats').map(r => { let next = null; \
        for (let i = 1; i <= 400; i++) { const d = dayKey(new Date(base + i * 864e5)); if (repeatsOn(r, d)) { next = d; break; } } \
        return {r, next}; }); })()
        """, [Linha]())
        let secoes = loja.secoes
        let ids = Set(secoes.map(\.id))
        let grupos = secoes.map { s in (titulo: s.name, cor: corDaSecao(s.id, em: secoes), itens: ordenar(linhas.filter { $0.r.section == s.id })) }
            + [(titulo: "Sem seção", cor: Color(hex: "#8e8e93"), itens: ordenar(linhas.filter { !ids.contains($0.r.section) }))]
        List {
            FaixaStatus()
            if linhas.isEmpty {
                VStack(spacing: 6) {
                    Text("Nenhuma tarefa se repete.").foregroundStyle(Color.secundario)
                    Text("Ao criar uma tarefa, escolha Repetir.").font(.footnote).foregroundStyle(Color.secundario)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 32)
                .listRowBackground(Color.clear)
            }
            ForEach(grupos.filter { !$0.itens.isEmpty }, id: \.titulo) { g in
                Section {
                    ForEach(g.itens, id: \.r.id) { l in
                        Button { aberta = RepeticaoAberta(id: l.r.id) } label: { linha(l) }
                            .buttonStyle(.plain)
                    }
                } header: {
                    Cabecalho(titulo: g.titulo, contagem: "\(g.itens.count)", cor: g.cor)
                }
                .listRowBackground(Color.grupo)
            }
        }
        .fundoPrumo()
        .navigationTitle("Repetições")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $aberta) { TarefaSheet(repeticao: $0.id) }
    }

    private func ordenar(_ l: [Linha]) -> [Linha] {
        l.sorted { ($0.r.time.isEmpty ? "99" : $0.r.time) < ($1.r.time.isEmpty ? "99" : $1.r.time) }
    }

    private func linha(_ l: Linha) -> some View {
        let r = l.r
        let hora = rotuloHora(time: r.time, end: r.end, meeting: r.meeting)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if r.meeting { Image(systemName: "person.2.fill").font(.caption).foregroundStyle(Color.secundario) }
                    Text(r.text).foregroundStyle(.white)
                }
                Text(rotuloRepeticaoAjustes(r) + (hora.isEmpty ? "" : ", \(hora)"))
                    .font(.subheadline).foregroundStyle(Color.secundario)
                if let next = l.next {
                    Text("Próxima: \(proximoDia(next, hoje: loja.hoje))")
                        .font(.footnote).foregroundStyle(Color.amarelo.opacity(0.85))
                }
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.linha)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

/// A regra de uma repetição em texto (app.js: repeatLabel).
func rotuloRepeticaoAjustes(_ r: Repeticao) -> String {
    let dias = r.days.compactMap { Int(String($0)) }.filter { (0...6).contains($0) }
    if r.monthDay > 0 { return "Todo mês, dia \(r.monthDay)" }
    if r.weeks > 1 && !r.days.isEmpty {
        return "A cada \(r.weeks) semanas: " + dias.map { SEMANA[$0].prefix(3).lowercased() }.joined(separator: ", ")
    }
    if r.days == "0123456" { return "Todo dia" }
    if r.days == "12345" { return "Dias úteis" }
    if dias.count == 1 { return "\([0, 6].contains(dias[0]) ? "Todo" : "Toda") \(SEMANA[dias[0]].lowercased())" }
    return dias.map { String(SEMANA[$0].prefix(3)) }.joined(separator: ", ")
}
