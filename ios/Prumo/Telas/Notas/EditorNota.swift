import SwiftUI
import UIKit

/// Nova nota ou Editar: título e o Markdown cru, com atalhos de formatação acima do teclado.
/// OK grava; sair com algo alterado pergunta antes (app.js: memoSheet, mdFormat).
struct EditorNota: View {
    /// nil cria uma nota nova.
    let id: String?
    /// A seção de uma nota nova (o filtro aberto na lista).
    var secao: String = ""
    /// Recebe o id da nota criada.
    var aoCriar: (String) -> Void = { _ in }

    @Environment(Loja.self) private var loja
    @Environment(\.dismiss) private var dismiss
    @State private var titulo = ""
    @State private var texto = ""
    @State private var base = (titulo: "", texto: "")
    @State private var carregado = false
    @State private var descartar = false
    @State private var porCima: String?
    @FocusState private var focoTitulo: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TextField("Título", text: $titulo, axis: .vertical)
                    .font(.title2.weight(.bold))
                    .fontDesign(.rounded)
                    .lineLimit(1...3)
                    .focused($focoTitulo)
                    .submitLabel(.next)
                    .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 6)
                    .onChange(of: titulo) { _, novo in
                        // Return no título passa para o texto; o título é uma linha só.
                        if novo.contains("\n") { titulo = novo.replacingOccurrences(of: "\n", with: " "); focoTitulo = false }
                        if titulo.utf16.count > MEMO_TITLE_MAX { titulo = String(String.UnicodeScalarView(titulo.unicodeScalars.prefix(MEMO_TITLE_MAX))) }
                    }
                Divider().overlay(Color.linha).padding(.horizontal, 20)
                EditorMarkdown(texto: $texto, limite: MEMO_MAX)
                    .overlay(alignment: .topLeading) {
                        if texto.isEmpty {
                            Text("Texto em Markdown").foregroundStyle(Color.secundario.opacity(0.7))
                                .padding(.horizontal, 20).padding(.top, 10).allowsHitTesting(false)
                        }
                    }
                if let aviso = restante {
                    Text(aviso).font(.footnote).foregroundStyle(Color.secundario)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20).padding(.vertical, 6)
                }
            }
            .background(Color.grupo)
            .navigationTitle(id == nil ? "Nova nota" : "Editar nota")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar", systemImage: "xmark") { if alterado { descartar = true } else { dismiss() } }
                        .confirmationDialog("Descartar o que você escreveu?", isPresented: $descartar, titleVisibility: .visible) {
                            Button("Descartar", role: .destructive) { dismiss() }
                            Button("Continuar editando", role: .cancel) {}
                        }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK", systemImage: "checkmark") { gravar() }
                        .tint(.amarelo)
                        .confirmationDialog(porCima.map { "\($0) mudou o texto desta nota enquanto você editava. Gravar o seu por cima?" } ?? "",
                                            isPresented: Binding(get: { porCima != nil }, set: { if !$0 { porCima = nil } }),
                                            titleVisibility: .visible) {
                            Button("Gravar por cima", role: .destructive) { gravar(forcar: true) }
                            Button("Continuar editando", role: .cancel) {}
                        }
                }
            }
        }
        .interactiveDismissDisabled(alterado)
        .onAppear(perform: carregar)
        .presentationBackground(Color.grupo)
    }

    private func carregar() {
        guard !carregado else { return }
        carregado = true
        if let id, let m = loja.nota(id) {
            titulo = m.title; texto = m.body
            base = (m.title, m.body)
        } else {
            focoTitulo = true
        }
    }

    // MARK: Gravação (app.js: memoSheet, onsubmit)

    private var nome: String { titulo.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    private var corpo: String {
        var t = texto.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        while let u = t.unicodeScalars.last, CharacterSet.whitespacesAndNewlines.contains(u) { t.unicodeScalars.removeLast() }
        return t
    }
    private var alterado: Bool { nome != base.titulo || corpo != base.texto }

    private var restante: String? {
        let sobra = MEMO_MAX - texto.utf16.count
        guard sobra <= 2000 else { return nil }
        return sobra > 0 ? "Cabem mais \(sobra.formatted(.number.locale(Locale(identifier: "pt_BR")))) caracteres." : "A nota chegou ao limite de tamanho."
    }

    private func gravar(forcar: Bool = false) {
        let t = nome, b = corpo, agora = agoraMs()
        let atual = id.flatMap { loja.nota($0) }
        func criar() {
            let nova = novoId()
            loja.commit("memos", nova, ["title": .s(t), "body": .s(b), "section": .s(id != nil ? (atual?.section ?? secao) : secao),
                                         "pinned": false, "added": .i(agora), "edited": .i(agora), "trashed": 0])
            aoCriar(nova)
        }
        if id == nil {
            if !t.isEmpty || !b.isEmpty { criar() }
        } else if let atual, atual.trashed == 0 {
            // O texto mudou por baixo do editor (o agente, outro aparelho): gravar vai por cima.
            let mudouPorBaixo = atual.body != base.texto
            if mudouPorBaixo && b != base.texto && !forcar {
                porCima = atual.agent.isEmpty ? "Outro aparelho" : atual.agent
                return
            }
            var patch: [String: J] = [:]
            if t != base.titulo && t != atual.title { patch["title"] = .s(t) }
            if b != base.texto && b != atual.body { patch["body"] = .s(b) }
            if !patch.isEmpty {
                patch["edited"] = .i(agora)
                loja.commit("memos", id!, patch)
            }
        } else {
            // Apagada (ou apagada de vez) enquanto estava aberta aqui: o que foi escrito não se perde.
            criar()
            loja.avisar("A nota tinha sido apagada. O que você escreveu ficou numa nota nova.")
        }
        dismiss()
    }
}

// MARK: - Campo de texto

/// O texto cru num UITextView: guarda o desfazer do sistema, limita o tamanho e tem a barra de
/// formatação acima do teclado.
struct EditorMarkdown: UIViewRepresentable {
    @Binding var texto: String
    var limite: Int
    var focar = false

    func makeCoordinator() -> Coordenador { Coordenador(self) }

    func makeUIView(context: Context) -> UITextView {
        let v = UITextView()
        v.delegate = context.coordinator
        v.text = texto
        v.font = UIFont.preferredFont(forTextStyle: .body)
        v.adjustsFontForContentSizeCategory = true
        v.textColor = .white
        v.tintColor = UIColor(Color.amarelo)
        v.backgroundColor = .clear
        v.textContainerInset = UIEdgeInsets(top: 10, left: 15, bottom: 24, right: 15)
        v.alwaysBounceVertical = true
        v.keyboardDismissMode = .interactive
        v.smartDashesType = .no
        v.smartQuotesType = .no
        v.autocapitalizationType = .sentences
        v.dataDetectorTypes = []
        v.inputAccessoryView = context.coordinator.barra()
        context.coordinator.campo = v
        if focar { DispatchQueue.main.async { v.becomeFirstResponder() } }
        return v
    }

    func updateUIView(_ v: UITextView, context: Context) {
        context.coordinator.pai = self
        if v.text != texto { v.text = texto }
    }

    final class Coordenador: NSObject, UITextViewDelegate {
        var pai: EditorMarkdown
        weak var campo: UITextView?
        init(_ pai: EditorMarkdown) { self.pai = pai }

        func textViewDidChange(_ v: UITextView) { pai.texto = v.text }

        func textView(_ v: UITextView, shouldChangeTextIn range: NSRange, replacementText t: String) -> Bool {
            let novo = (v.text as NSString).length - range.length + (t as NSString).length
            return novo <= pai.limite || (t as NSString).length <= range.length
        }

        /// Os atalhos do app.js (MD_TOOLS), com ícones do sistema.
        static let ferramentas: [(tipo: String, icone: String, nome: String)] = [
            ("h", "number", "Título"), ("b", "bold", "Negrito"), ("i", "italic", "Itálico"),
            ("ul", "list.bullet", "Lista"), ("task", "checklist", "Caixa de marcar"), ("quote", "text.quote", "Citação"),
            ("code", "chevron.left.forwardslash.chevron.right", "Código"), ("link", "link", "Link"),
        ]

        func barra() -> UIView {
            let barra = UIToolbar(frame: CGRect(x: 0, y: 0, width: 400, height: 44))
            barra.tintColor = .white
            var itens: [UIBarButtonItem] = []
            for (k, f) in Self.ferramentas.enumerated() {
                let tipo = f.tipo
                let item = UIBarButtonItem(image: UIImage(systemName: f.icone), primaryAction: UIAction { [weak self] _ in self?.formatar(tipo) })
                item.accessibilityLabel = f.nome
                itens.append(item)
                if k < Self.ferramentas.count - 1 { itens.append(.flexibleSpace()) }
            }
            barra.items = itens
            barra.sizeToFit()
            return barra
        }

        /// mdFormat: uma marca no começo das linhas escolhidas (de novo, tira) ou em volta da seleção.
        func formatar(_ tipo: String) {
            guard let v = campo else { return }
            let valor = v.text as NSString
            let sel = v.selectedRange
            let a = sel.location, b = sel.location + sel.length
            let escolhido = valor.substring(with: sel)

            func pôr(_ de: Int, _ ate: Int, _ t: String, _ selDe: Int, _ selAte: Int? = nil) {
                let novoTamanho = valor.length - (ate - de) + (t as NSString).length
                guard novoTamanho <= pai.limite,
                      let ini = v.position(from: v.beginningOfDocument, offset: de),
                      let fim = v.position(from: v.beginningOfDocument, offset: ate),
                      let r = v.textRange(from: ini, to: fim) else { return }
                v.replace(r, withText: t)
                v.selectedRange = NSRange(location: selDe, length: (selAte ?? selDe) - selDe)
                pai.texto = v.text
                UISelectionFeedbackGenerator().selectionChanged()
            }

            let prefixos = ["h": "## ", "ul": "- ", "task": "- [ ] ", "quote": "> "]
            if let p = prefixos[tipo] {
                let antes = valor.range(of: "\n", options: .backwards, range: NSRange(location: 0, length: a))
                let de = antes.location == NSNotFound ? 0 : antes.location + 1
                let depois = valor.range(of: "\n", options: [], range: NSRange(location: b, length: valor.length - b))
                let ate = depois.location == NSNotFound ? valor.length : depois.location
                let linhas = valor.substring(with: NSRange(location: de, length: ate - de)).components(separatedBy: "\n")
                let marcadas = linhas.allSatisfy { $0.hasPrefix(p) }
                let t = linhas.map { marcadas ? String($0.dropFirst(p.count)) : p + $0 }.joined(separator: "\n")
                return pôr(de, ate, t, de + (t as NSString).length)
            }
            if tipo == "link" {
                let rotulo = escolhido.isEmpty ? "texto" : escolhido
                let n = (rotulo as NSString).length
                return pôr(a, b, "[\(rotulo)](https://)", a + n + 3, a + n + 11)
            }
            let n = (escolhido as NSString).length
            if tipo == "code" && escolhido.contains("\n") {
                return pôr(a, b, "```\n\(escolhido)\n```", a + 4, a + 4 + n)
            }
            let marca = ["b": "**", "i": "*", "code": "`"][tipo] ?? ""
            let m = (marca as NSString).length
            pôr(a, b, marca + escolhido + marca, a + m, a + m + n)
        }
    }
}
