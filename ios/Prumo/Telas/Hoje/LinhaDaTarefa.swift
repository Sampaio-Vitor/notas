import SwiftUI
import UIKit

/// Uma tarefa na lista, com os passos logo abaixo quando estão abertos (app.js: taskRow).
/// Num `List`, cada passo e o campo "Passo" viram linhas próprias.
struct LinhasDaTarefa: View {
    var linha: LinhaDia
    /// O dia planejado de uma tarefa que ficou para trás (no lugar do horário, em vermelho).
    var atraso: String = ""
    /// No Backlog: deslizar para a esquerda leva para hoje.
    var backlog = false
    var estado = EstadoListas.shared

    var body: some View {
        LinhaDaTarefa(linha: linha, atraso: atraso, backlog: backlog)
        if estado.aberto(linha.id) {
            ForEach(passosOrdenados) { p in
                LinhaPasso(tarefa: linha.id, passo: p)
            }
            NovoPasso(tarefa: linha.id, titulo: linha.t.text, semPassos: linha.p.isEmpty)
        }
    }

    /// Passos feitos descem abaixo dos abertos, como as tarefas.
    private var passosOrdenados: [Passo] {
        linha.p.enumerated().sorted { a, b in
            let x = estado.afundada(a.element.id, feito: a.element.done), y = estado.afundada(b.element.id, feito: b.element.done)
            return x != y ? !x : a.offset < b.offset
        }.map(\.element)
    }
}

struct LinhaDaTarefa: View {
    var linha: LinhaDia
    var atraso: String = ""
    var backlog = false
    @Environment(Loja.self) private var loja
    @Environment(\.abrirFolhaListas) private var abrir
    @Environment(\.selecionarNoBacklog) private var selecionar
    /// No Backlog: o toque que termina um segurar não abre a ficha.
    @State private var segurou = false
    private var estado: EstadoListas { .shared }

    var body: some View {
        let t = linha.t, n = linha.p.count, k = linha.feitos
        let aberto = n > 0 && estado.aberto(t.id)
        let proximo = !t.done && !aberto ? linha.p.first { !$0.done } : nil
        let acoes = AcoesListas(loja: loja)
        HStack(spacing: 10) {
            BotaoMarca(feito: t.done, progresso: n > 0 ? Double(k) / Double(n) : nil, rotulo: t.text) {
                acoes.alternar(t.id)
            }
            .padding(.leading, -6)
            Button {
                if segurou { segurou = false; return }
                acoes.gravarSePrevista(t.id)
                abrir(.editar(t.id))
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.text)
                        .foregroundStyle(t.done ? Color.secundario : .white)
                        .strikethrough(t.done, color: .secundario)
                    if let proximo {
                        Text(proximo.text).font(.subheadline).foregroundStyle(Color.secundario).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            meta(t)
            if n > 0 {
                Button {
                    withAnimation(.snappy) { estado.mostrarPassos(t.id) }
                } label: {
                    HStack(spacing: 3) {
                        Text("\(k)/\(n)").monospacedDigit()
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                            .rotationEffect(.degrees(aberto ? 90 : 0))
                    }
                    .font(.subheadline)
                    .foregroundStyle(k == n ? Color.amarelo : Color.secundario)
                    .padding(.vertical, 6).padding(.leading, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(aberto ? "Ocultar" : "Mostrar") passos, \(k) de \(n) feitos")
            }
        }
        .padding(.vertical, -2)
        .modifier(SegurarTarefa(t: t, prevista: linha.v, temPassos: n > 0, selecionar: backlog ? selecionar.map { s in { segurou = true; s(t.id); Task { try? await Task.sleep(for: .seconds(1)); segurou = false } } } : nil))
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if backlog {
                Button { acoes.moverParaHoje([t.id]) } label: { Label("Hoje", systemImage: "sun.max") }
                    .tint(.amarelo)
                Button(role: .destructive) { acoes.excluir([t.id]) } label: { Label("Excluir", systemImage: "trash") }
            }
        }
    }

    @ViewBuilder private func meta(_ t: Tarefa) -> some View {
        HStack(spacing: 6) {
            if !atraso.isEmpty {
                Text(atraso).foregroundStyle(Color.atrasado)
            } else if !t.time.isEmpty || !t.repeat.isEmpty {
                HStack(spacing: 3) {
                    if !t.repeat.isEmpty { Image(systemName: "repeat").font(.caption2) }
                    Text(rotuloHora(t)).monospacedDigit()
                }
                .foregroundStyle(Color.secundario)
            }
            if linha.d {
                Image(systemName: "doc.text").font(.caption).foregroundStyle(Color.secundario)
                    .accessibilityLabel("Tem detalhes")
            }
        }
        .font(.subheadline)
    }
}

/// Um passo aberto sob a tarefa.
struct LinhaPasso: View {
    var tarefa: String
    var passo: Passo
    @Environment(Loja.self) private var loja

    var body: some View {
        HStack(spacing: 10) {
            BotaoMarca(feito: passo.done, rotulo: passo.text) {
                AcoesListas(loja: loja).alternarPasso(tarefa: tarefa, passo: passo.id)
            }
            .scaleEffect(0.85)
            Text(passo.text)
                .font(.subheadline)
                .foregroundStyle(passo.done ? Color.secundario : .white)
                .strikethrough(passo.done, color: .secundario)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 30)
        .padding(.vertical, -6)
    }
}

/// O campo "Passo": Return adiciona e mantém o teclado aberto para o próximo.
struct NovoPasso: View {
    var tarefa: String
    var titulo: String
    var semPassos = false
    @Environment(Loja.self) private var loja
    @State private var texto = ""
    @FocusState private var focado: Bool
    private var estado: EstadoListas { .shared }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus").font(.subheadline.weight(.semibold)).foregroundStyle(Color.secundario)
                .frame(width: 30)
            TextField("Passo", text: $texto)
                .font(.subheadline)
                .focused($focado)
                .submitLabel(.next)
                .textInputAutocapitalization(.sentences)
                .accessibilityLabel("Novo passo de \(titulo)")
                .onSubmit {
                    let t = texto
                    texto = ""
                    AcoesListas(loja: loja).adicionarPasso(tarefa, t)
                    focado = true
                }
        }
        .padding(.leading, 30)
        .padding(.vertical, -4)
        .onAppear { if estado.focarPasso == tarefa { focado = true; estado.focarPasso = nil } }
        .onChange(of: estado.focarPasso) { _, novo in if novo == tarefa { focado = true; estado.focarPasso = nil } }
        // Aberto só para o primeiro passo e nada digitado: fecha ao sair do campo.
        .onChange(of: focado) { _, f in if !f && semPassos && texto.isEmpty { withAnimation { estado.mostrarPassos(tarefa, false) } } }
    }
}

/// O menu ao segurar uma tarefa (app.js: taskMenu e occurrenceMenu).
/// Segurar uma tarefa: no Backlog entra direto na seleção com ela, como no PWA (app.js:
/// pointerdown de 450 ms); nas outras listas abre o menu e permite arrastar.
private struct SegurarTarefa: ViewModifier {
    var t: Tarefa
    var prevista: Bool
    var temPassos: Bool
    var selecionar: (() -> Void)?

    func body(content: Content) -> some View {
        if let selecionar {
            // Simultâneo: os botões da linha não deixam um gesto comum chegar ao fim.
            content
                .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in selecionar() })
        } else {
            content
                .contextMenu { MenuDaTarefa(t: t, prevista: prevista, temPassos: temPassos) }
                .background { SondaArraste() }
                .onDrag { EstadoListas.shared.arrastar(t.id) } preview: {
                    Text(t.text).padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Color.grupo2, in: .capsule)
                }
        }
    }
}

struct MenuDaTarefa: View {
    var t: Tarefa
    var prevista: Bool
    var temPassos: Bool
    @Environment(Loja.self) private var loja
    @Environment(\.abrirFolhaListas) private var abrir
    @Environment(\.selecionarNoBacklog) private var selecionar
    private var estado: EstadoListas { .shared }

    var body: some View {
        let acoes = AcoesListas(loja: loja), hoje = loja.hoje
        let outras = loja.secoes.filter { $0.id != t.section }
        Button(t.done ? "Reabrir" : "Concluir", systemImage: t.done ? "circle" : "checkmark.circle") { acoes.alternar(t.id) }
        Button("Editar…", systemImage: "pencil") { acoes.gravarSePrevista(t.id); abrir(.editar(t.id)) }
        if let selecionar {
            Button("Selecionar", systemImage: "checkmark.circle.badge.plus") { selecionar(t.id) }
        }
        Button("Adicionar passo", systemImage: "text.badge.plus") {
            withAnimation { estado.mostrarPassos(t.id, true) }
            estado.focarPasso = t.id
        }
        if temPassos || estado.aberto(t.id) {
            Button(estado.aberto(t.id) ? "Ocultar passos" : "Mostrar passos", systemImage: "list.bullet") {
                withAnimation(.snappy) { estado.mostrarPassos(t.id) }
            }
        }
        if t.date != hoje && !prevista {
            Button("Mover para hoje", systemImage: "sun.max") { acoes.moverParaHoje([t.id]) }
        }
        Menu {
            let rapidos = [("Hoje", hoje), ("Amanhã", Datas.somar(hoje, dias: 1)), ("Segunda", Datas.somar(Datas.segunda(hoje), dias: 7))]
            ForEach(rapidos, id: \.0) { rotulo, dia in
                Button("\(rotulo) · \(Datas.dia(dia))/\(String(format: "%02d", Datas.mes(dia)))") { acoes.moverParaDia(t.id, dia) }
                    .disabled(dia == t.date)
            }
            Button("Escolher data…", systemImage: "calendar") { abrir(.escolherData(t.id)) }
        } label: {
            Label("Mover para data", systemImage: "calendar")
        }
        if !t.date.isEmpty {
            Button("Mover para o Backlog", systemImage: "tray") { acoes.moverParaBacklog(t.id) }
        }
        if !outras.isEmpty {
            Menu {
                ForEach(outras) { s in
                    Button(s.name) { acoes.moverParaSecao(t.id, s.id) }
                }
            } label: {
                Label("Mover para seção", systemImage: "folder")
            }
        }
        Divider()
        Button("Copiar id", systemImage: "doc.on.doc") { acoes.copiarId(t.id) }
        Divider()
        Button(prevista ? "Excluir só este dia" : "Excluir", systemImage: "trash", role: .destructive) { acoes.excluir([t.id]) }
    }
}

/// Escolher a data no "Mover para data" (app.js: datePicker).
struct EscolherDataSheet: View {
    var id: String
    @Environment(Loja.self) private var loja
    @Environment(\.dismiss) private var fechar
    @State private var data = Date()

    var body: some View {
        let t = loja.listasTarefa(id), hoje = loja.hoje
        NavigationStack {
            Form {
                Section {
                    DatePicker("Dia", selection: $data, in: Datas.data(hoje)..., displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .environment(\.locale, Locale(identifier: "pt_BR"))
                } footer: {
                    if let t {
                        Text("\(t.date.isEmpty ? "Está no Backlog" : "Marcada para \(AcoesListas(loja: loja).rotuloDestino(t.date))")\(t.repeat.isEmpty ? "" : " · sai da repetição")")
                    }
                }
            }
            .fundoPrumo()
            .navigationTitle("Mover para data")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { fechar() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Mover") {
                        AcoesListas(loja: loja).moverParaDia(id, Datas.chave(data))
                        fechar()
                    }
                    .disabled(Datas.chave(data) == t?.date)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            let d = t?.date ?? ""
            data = Datas.data(d > hoje ? d : Datas.somar(hoje, dias: 1))
        }
    }
}

/// Um afazer da Casa na seção Casa do Hoje (app.js: choreRow com showList).
struct LinhaAfazerHoje: View {
    var afazer: Afazer
    var nomeDaLista: String
    @Environment(Loja.self) private var loja
    @Environment(\.abrirFolhaListas) private var abrir

    var body: some View {
        let a = afazer, eu = loja.eu?.id ?? ""
        let cor = loja.pessoa(a.by).map { Color(hex: $0.color) } ?? .amarelo
        let pediu = loja.compartilhado && a.who == eu && !a.by.isEmpty && a.by != eu && !a.done ? "\(loja.pessoa(a.by)?.name ?? "Alguém") pediu" : ""
        let fez = a.done && !a.doneBy.isEmpty ? (a.doneBy == eu ? "Você fez" : "\(loja.pessoa(a.doneBy)?.name ?? "Alguém") fez") : ""
        let sub = [nomeDaLista, fez.isEmpty ? pediu : fez].filter { !$0.isEmpty }.joined(separator: " · ")
        let atrasado = !a.date.isEmpty && a.date < loja.hoje && !a.done
        HStack(spacing: 10) {
            BotaoMarca(feito: a.done, cor: cor, rotulo: a.text) {
                EstadoListas.shared.assentar(a.id)
                loja.alternarAfazer(a.id)
            }
            .padding(.leading, -6)
            Button { abrir(.afazer(a.id)) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.text).foregroundStyle(a.done ? Color.secundario : .white).strikethrough(a.done, color: .secundario)
                    if !sub.isEmpty { Text(sub).font(.subheadline).foregroundStyle(Color.secundario).lineLimit(1) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !a.date.isEmpty && !a.done && a.date != loja.hoje {
                HStack(spacing: 3) {
                    if !a.cycle.isEmpty { Image(systemName: "repeat").font(.caption2) }
                    Text(diaCurto(a.date))
                }
                .font(.subheadline)
                .foregroundStyle(atrasado ? Color.atrasado : Color.secundario)
            }
            // Quem faz: a pessoa, ou meio a meio para qualquer um (app.js: whoDisc).
            DiscoQuem(quem: a.who)
        }
        .padding(.vertical, -2)
    }
}

/// Grupos por seção, com a bolinha de cor e a contagem; as tarefas
/// cuja seção não existe mais ficam em "Sem seção" (app.js: sectionGroups, orphanGroup).
/// As seções vazias só aparecem durante o arraste de uma tarefa do dia.
struct GruposPorSecao: View {
    var linhas: [LinhaDia]
    var contagem: ([LinhaDia]) -> String
    var atraso: (Tarefa) -> String = { _ in "" }
    var backlog = false
    @Environment(Loja.self) private var loja
    private var estado: EstadoListas { .shared }

    var body: some View {
        let secoes = loja.secoes
        let ids = Set(secoes.map(\.id))
        let arrastando = backlog ? nil : estado.arrastando
        ForEach(secoes) { s in
            let lista = estado.ordenar(linhas.filter { $0.t.section == s.id })
            if !lista.isEmpty || arrastando != nil {
                GrupoDaSecao(secao: s, cor: corDaSecao(s.id, em: secoes), lista: lista,
                             contagem: lista.isEmpty ? "" : contagem(lista), atraso: atraso, backlog: backlog,
                             recebe: arrastando != nil && !lista.contains { $0.id == arrastando })
            }
        }
        let orfas = estado.ordenar(linhas.filter { !ids.contains($0.t.section) })
        if !orfas.isEmpty {
            Section {
                ForEach(orfas) { l in LinhasDaTarefa(linha: l, atraso: atraso(l.t), backlog: backlog) }
            } header: {
                Cabecalho(titulo: "Sem seção", contagem: contagem(orfas))
            }
        }
    }
}

/// O cabeçalho, as linhas (inclusive passos) e o espaço vazio recebem o mesmo arraste.
private struct GrupoDaSecao: View {
    var secao: Secao
    var cor: Color
    var lista: [LinhaDia]
    var contagem: String
    var atraso: (Tarefa) -> String
    var backlog: Bool
    var recebe: Bool
    @Environment(Loja.self) private var loja
    @State private var alvo = false

    var body: some View {
        let destaque = recebe && alvo
        Section {
            if lista.isEmpty {
                Text("Solte aqui")
                    .font(.subheadline).foregroundStyle(destaque ? Color.amarelo : .secundario)
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .overlay { destino }
            }
            ForEach(lista) { l in
                LinhasDaTarefa(linha: l, atraso: atraso(l.t), backlog: backlog)
                    .overlay { destino }
            }
        } header: {
            Cabecalho(titulo: secao.name, contagem: contagem, cor: cor)
                .padding(.vertical, 4).padding(.horizontal, 6)
                .background(destaque ? Color.amarelo.opacity(0.18) : .clear, in: .rect(cornerRadius: 8))
                .padding(.horizontal, -6)
                .overlay { destino }
        }
        .listRowBackground(destaque ? Color.amarelo.opacity(0.18) : nil)
    }

    @ViewBuilder private var destino: some View {
        if recebe {
            DestinoSecao(alvo: $alvo) { id in
                AcoesListas(loja: loja).moverParaSecao(id, secao.id)
            }
            .padding(.vertical, -12).padding(.horizontal, -16)
        }
    }
}

/// A List intercepta o onDrop do SwiftUI. Durante o arraste, a superfície da linha
/// recebe a soltura diretamente pelo UIKit, sem interferir nos toques fora do arraste.
private struct DestinoSecao: UIViewRepresentable {
    @Binding var alvo: Bool
    var mover: (String) -> Void

    func makeUIView(context: Context) -> UIView {
        let vista = UIView()
        vista.addInteraction(UIDropInteraction(delegate: context.coordinator))
        return vista
    }
    func updateUIView(_ uiView: UIView, context: Context) { context.coordinator.destino = self }
    func makeCoordinator() -> Coordenador { Coordenador(self) }

    final class Coordenador: NSObject, UIDropInteractionDelegate {
        var destino: DestinoSecao
        init(_ destino: DestinoSecao) { self.destino = destino }

        func dropInteraction(_ interaction: UIDropInteraction, canHandle session: any UIDropSession) -> Bool {
            session.localDragSession != nil && EstadoListas.shared.arrastando != nil
        }
        func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnter session: any UIDropSession) {
            destino.alvo = true
        }
        func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: any UIDropSession) -> UIDropProposal {
            UIDropProposal(operation: .move)
        }
        func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: any UIDropSession) {
            destino.alvo = false
        }
        func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: any UIDropSession) {
            // O sistema também pode cancelar sem o dedo sair da seção.
            destino.alvo = false
        }
        func dropInteraction(_ interaction: UIDropInteraction, performDrop session: any UIDropSession) {
            guard let id = EstadoListas.shared.arrastando else { return }
            destino.mover(id)
            EstadoListas.shared.soltou()
        }
    }
}

/// Contagem "x de y".
func deTotal(_ l: [LinhaDia]) -> String { "\(l.filter(\.t.done).count) de \(l.count)" }
