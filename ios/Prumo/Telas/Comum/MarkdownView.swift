import SwiftUI
import JavaScriptCore

/// Markdown renderizado nativamente (notas, detalhes de tarefa e notas fixas da Casa), com as
/// regras do public/markdown.js. `aoMarcar(linha)` recebe a linha (0-based) de um `- [ ]` tocado;
/// quem chama regrava com `toggleMemoTask`. Sem `aoMarcar`, as caixas só mostram o estado.
///
/// O texto vem da pessoa e de agentes (que podem repetir algo lido na web), então nada nele vira
/// marcação própria: HTML aparece como texto, link só vai para http(s) ou mailto e abre fora do
/// app, e imagem vira link. `fundo` é o cinza de código e tabelas (`.grupo2` dentro de sheets).
struct MarkdownView: View {
    var texto: String
    var aoMarcar: ((Int) -> Void)? = nil
    var fundo: Color = .grupo

    var body: some View {
        BlocosMD(blocos: MarkdownMotor.blocos(texto), contexto: ContextoMD(aoMarcar: aoMarcar, fundo: fundo, nivel: 0))
            .frame(maxWidth: .infinity, alignment: .leading)
            .tint(.amarelo)
    }
}

// MARK: - Árvore

/// Um trecho de texto com estilo: negrito, itálico, código, riscado e link.
struct TrechoMD: Decodable, Hashable {
    var s: String
    var b: Bool?, i: Bool?, c: Bool?, x: Bool?
    var l: String?
}

struct ItemMD: Decodable, Hashable {
    var blocos: [BlocoMD]
}

/// Um bloco: `h` (título, `n` = nível), `p` (parágrafo; `tarefa` e `linha` numa caixa de marcar),
/// `ul`/`ol` (`n` = início), `q` (citação), `code`, `table` (`cab`, `linhas`, `alin`) e `hr`.
struct BlocoMD: Decodable, Hashable {
    var t: String
    var n: Int?
    var inl: [TrechoMD]?
    var tarefa: Bool?
    var linha: Int?
    var itens: [ItemMD]?
    var filhos: [BlocoMD]?
    var texto: String?
    var cab: [[TrechoMD]]?
    var linhas: [[[TrechoMD]]]?
    var alin: [String]?
}

/// O markdown-it do PWA num JavaScriptCore próprio: devolve a árvore de blocos já com as regras
/// do public/markdown.js. Guarda as últimas, porque a tela redesenha a cada sincronização.
@MainActor
enum MarkdownMotor {
    private static var cache: [String: [BlocoMD]] = [:]
    private static var ordem: [String] = []

    static func blocos(_ texto: String) -> [BlocoMD] {
        if let b = cache[texto] { return b }
        let b = analisar(texto)
        if ordem.count >= 24 { cache[ordem.removeFirst()] = nil }
        cache[texto] = b
        ordem.append(texto)
        return b
    }

    private static func analisar(_ texto: String) -> [BlocoMD] {
        guard !texto.isEmpty, let f = contexto?.objectForKeyedSubscript("mdBlocos"),
              let json = f.call(withArguments: [texto])?.toString(),
              let b = try? JSONDecoder().decode([BlocoMD].self, from: Data(json.utf8)) else {
            return texto.isEmpty ? [] : [BlocoMD(t: "p", inl: [TrechoMD(s: texto)])]
        }
        return b
    }

    private static let contexto: JSContext? = {
        guard let ctx = JSContext(),
              let url = Bundle.main.url(forResource: "markdown-it", withExtension: "js"),
              var codigo = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        ctx.exceptionHandler = { _, e in print("Markdown JS:", e?.toString() ?? "erro") }
        // É um módulo ES (`export { vr as default }`): aqui vira uma global, dentro de uma
        // função para as variáveis de topo dele não virarem globais.
        codigo = codigo.replacingOccurrences(of: "(?m)^export \\{ (\\w+) as default \\};", with: "globalThis.markdownit = $1;", options: .regularExpression)
        ctx.evaluateScript("(function(){\n\(codigo)\n})();", withSourceURL: url)
        ctx.evaluateScript(conversor)
        return ctx
    }()

    /// Tokens do markdown-it (`md.parse`) para a árvore de `BlocoMD`.
    private static let conversor = #"""
    const md = markdownit({html: false, linkify: true, breaks: true});
    md.validateLink = url => /^(https?:\/\/|mailto:)/i.test(String(url).trim());
    const TASK = /^\[([ xX])\](?:\s+|$)/;
    function trechos(tok, tarefa) {
      const out = [], st = {b: 0, i: 0, x: 0}, links = [];
      const push = (s, extra) => {
        if (!s) return;
        const r = {s};
        if (st.b) r.b = true; if (st.i) r.i = true; if (st.x) r.x = true;
        if (links.length && links[links.length - 1]) r.l = links[links.length - 1];
        if (extra) Object.assign(r, extra);
        out.push(r);
      };
      const filhos = tok && tok.children || [];
      filhos.forEach((c, k) => {
        switch (c.type) {
          case 'text': push(k === 0 && tarefa ? c.content.replace(TASK, '') : c.content); break;
          case 'code_inline': push(c.content, {c: true}); break;
          case 'softbreak': case 'hardbreak': push('\n'); break;
          case 'strong_open': st.b++; break; case 'strong_close': st.b--; break;
          case 'em_open': st.i++; break; case 'em_close': st.i--; break;
          case 's_open': st.x++; break; case 's_close': st.x--; break;
          case 'link_open': links.push(c.attrGet('href') || ''); break;
          case 'link_close': links.pop(); break;
          case 'image': {
            const src = c.attrGet('src') || '', alt = (c.children || []).map(x => x.content).join('');
            links.push(src); push(alt || src); links.pop(); break;
          }
          default: if (c.content) push(c.content);
        }
      });
      return out;
    }
    function mdBlocos(texto) {
      const toks = md.parse(String(texto || ''), {});
      let i = 0;
      function blocos(fim) {
        const out = [];
        while (i < toks.length) {
          const t = toks[i];
          if (t.type === fim) { i++; return out; }
          switch (t.type) {
            case 'heading_open': out.push({t: 'h', n: Number(t.tag.slice(1)) || 1, inl: trechos(toks[i + 1])}); i += 3; break;
            case 'paragraph_open': {
              // "- [ ] comprar": a caixa do app no lugar do marcador, com a linha de origem.
              const item = toks[i - 1], inline = toks[i + 1], first = inline && inline.children && inline.children[0];
              const mark = item && item.type === 'list_item_open' && item.map && first && first.type === 'text' ? TASK.exec(first.content) : null;
              const p = {t: 'p', inl: trechos(inline, !!mark)};
              if (mark) { p.tarefa = mark[1] !== ' '; p.linha = item.map[0]; }
              out.push(p); i += 3; break;
            }
            case 'bullet_list_open': case 'ordered_list_open': {
              const ord = t.type === 'ordered_list_open', fecha = ord ? 'ordered_list_close' : 'bullet_list_close';
              const start = Number(t.attrGet('start') || 1);
              i++;
              const itens = [];
              while (i < toks.length && toks[i].type !== fecha) {
                if (toks[i].type === 'list_item_open') { i++; itens.push({blocos: blocos('list_item_close')}); }
                else i++;
              }
              i++;
              out.push({t: ord ? 'ol' : 'ul', n: start, itens});
              break;
            }
            case 'blockquote_open': i++; out.push({t: 'q', filhos: blocos('blockquote_close')}); break;
            case 'fence': case 'code_block': out.push({t: 'code', texto: t.content.replace(/\n$/, '')}); i++; break;
            case 'hr': out.push({t: 'hr'}); i++; break;
            case 'table_open': {
              i++;
              const cab = [], linhas = [], alin = [];
              let naCab = false, linha = null;
              while (i < toks.length && toks[i].type !== 'table_close') {
                const x = toks[i];
                if (x.type === 'thead_open') naCab = true;
                else if (x.type === 'thead_close') naCab = false;
                else if (x.type === 'tr_open') linha = [];
                else if (x.type === 'tr_close') { if (naCab) cab.push(...linha); else linhas.push(linha); linha = null; }
                else if (x.type === 'th_open' || x.type === 'td_open') {
                  const estilo = x.attrGet('style') || '', a = /text-align:(\w+)/.exec(estilo);
                  if (naCab) alin.push(a ? a[1] : '');
                  linha.push(trechos(toks[i + 1]));
                  i += 2;
                }
                i++;
              }
              i++;
              out.push({t: 'table', cab, linhas, alin});
              break;
            }
            case 'html_block': out.push({t: 'p', inl: [{s: t.content.replace(/\n$/, '')}]}); i++; break;
            default: i++;
          }
        }
        return out;
      }
      return JSON.stringify(blocos(null));
    }
    """#
}

// MARK: - Desenho

struct ContextoMD {
    var aoMarcar: ((Int) -> Void)?
    var fundo: Color
    var nivel: Int
}

struct BlocosMD: View {
    var blocos: [BlocoMD]
    var contexto: ContextoMD
    var compacto = false

    var body: some View {
        VStack(alignment: .leading, spacing: compacto ? 6 : 12) {
            ForEach(Array(blocos.enumerated()), id: \.offset) { _, b in
                BlocoMDView(bloco: b, contexto: contexto)
            }
        }
    }
}

struct BlocoMDView: View {
    var bloco: BlocoMD
    var contexto: ContextoMD

    var body: some View {
        switch bloco.t {
        case "h":
            Text(atribuido(bloco.inl ?? []))
                .font(fonteTitulo(bloco.n ?? 1))
                .fontDesign(.rounded)
                .foregroundStyle(.white)
                .padding(.top, 6)
                .textSelection(.enabled)
                .accessibilityAddTraits(.isHeader)
        case "p":
            Text(atribuido(bloco.inl ?? []))
                .font(.body)
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        case "ul", "ol":
            ListaMD(bloco: bloco, contexto: contexto)
        case "q":
            HStack(alignment: .top, spacing: 12) {
                RoundedRectangle(cornerRadius: 1.5).fill(Color.amarelo).frame(width: 3)
                BlocosMD(blocos: bloco.filhos ?? [], contexto: contexto)
                    .foregroundStyle(Color(white: 0.82))
            }
            .fixedSize(horizontal: false, vertical: true)
        case "code":
            ScrollView(.horizontal, showsIndicators: false) {
                Text(bloco.texto ?? "")
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(Color(white: 0.82))
                    .lineSpacing(3)
                    .fixedSize()
                    .textSelection(.enabled)
                    .padding(.horizontal, 14).padding(.vertical, 12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(contexto.fundo, in: .rect(cornerRadius: 10))
        case "table":
            TabelaMD(bloco: bloco, fundo: contexto.fundo)
        case "hr":
            Rectangle().fill(Color.linha).frame(height: 0.5).padding(.vertical, 6)
        default:
            EmptyView()
        }
    }

    private func fonteTitulo(_ n: Int) -> Font {
        switch n {
        case 1: .title2.bold()
        case 2: .title3.bold()
        case 3: .headline
        default: .body.bold()
        }
    }
}

/// Os trechos como um texto só, com o estilo de cada um.
func atribuido(_ trechos: [TrechoMD], riscado: Bool = false) -> AttributedString {
    var out = AttributedString()
    for t in trechos {
        var a = AttributedString(t.s)
        var intent: InlinePresentationIntent = []
        if t.b == true { intent.insert(.stronglyEmphasized) }
        if t.i == true { intent.insert(.emphasized) }
        if t.c == true {
            intent.insert(.code)
            a.backgroundColor = Color.white.opacity(0.1)
        }
        if !intent.isEmpty { a.inlinePresentationIntent = intent }
        if t.x == true || riscado { a.strikethroughStyle = .single }
        if let l = t.l, let url = URL(string: l.trimmingCharacters(in: .whitespaces)) {
            a.link = url
            a.foregroundColor = .amarelo
        }
        out += a
    }
    return out
}

struct ListaMD: View {
    var bloco: BlocoMD
    var contexto: ContextoMD

    var body: some View {
        let itens = bloco.itens ?? []
        let ordenada = bloco.t == "ol"
        let inicio = bloco.n ?? 1
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(itens.enumerated()), id: \.offset) { k, item in
                if let p = item.blocos.first, p.t == "p", let feito = p.tarefa, let linha = p.linha {
                    tarefa(p, feito: feito, linha: linha, resto: Array(item.blocos.dropFirst()))
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(ordenada ? "\(inicio + k)." : (contexto.nivel % 2 == 0 ? "•" : "◦"))
                            .font(.body.monospacedDigit())
                            .foregroundStyle(Color.secundario)
                            .frame(minWidth: ordenada ? 22 : 14, alignment: .trailing)
                        BlocosMD(blocos: item.blocos, contexto: dentro, compacto: true)
                    }
                }
            }
        }
    }

    private var dentro: ContextoMD {
        var c = contexto
        c.nivel += 1
        return c
    }

    private func tarefa(_ p: BlocoMD, feito: Bool, linha: Int, resto: [BlocoMD]) -> some View {
        HStack(alignment: .top, spacing: 4) {
            Button { contexto.aoMarcar?(linha) } label: {
                Marca(feito: feito).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(contexto.aoMarcar == nil)
            .sensoryFeedback(.success, trigger: feito) { _, novo in novo }
            .accessibilityLabel("\(feito ? "Desmarcar" : "Marcar como feito") \((p.inl ?? []).map(\.s).joined())")
            VStack(alignment: .leading, spacing: 6) {
                Text(atribuido(p.inl ?? [], riscado: feito))
                    .font(.body)
                    .foregroundStyle(feito ? Color.secundario : .white)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(.top, 10)
                if !resto.isEmpty { BlocosMD(blocos: resto, contexto: dentro, compacto: true) }
            }
        }
    }
}

struct TabelaMD: View {
    var bloco: BlocoMD
    var fundo: Color

    var body: some View {
        let cab = bloco.cab ?? []
        let linhas = bloco.linhas ?? []
        let colunas = max(cab.count, linhas.map(\.count).max() ?? 0)
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
                if !cab.isEmpty {
                    GridRow {
                        ForEach(0..<colunas, id: \.self) { j in
                            celula(j < cab.count ? cab[j] : [], coluna: j)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Color.secundario)
                                .lineLimit(1)
                        }
                    }
                }
                ForEach(Array(linhas.enumerated()), id: \.offset) { i, linha in
                    if i > 0 || !cab.isEmpty {
                        Rectangle().fill(Color.linha).frame(height: 0.5).gridCellUnsizedAxes(.horizontal)
                    }
                    GridRow {
                        ForEach(0..<colunas, id: \.self) { j in
                            celula(j < linha.count ? linha[j] : [], coluna: j)
                                .font(.subheadline)
                                .foregroundStyle(.white)
                        }
                    }
                }
            }
            .padding(.vertical, 2)
        }
        .background(fundo, in: .rect(cornerRadius: 10))
    }

    private func celula(_ t: [TrechoMD], coluna j: Int) -> some View {
        let a = (bloco.alin ?? []).indices.contains(j) ? bloco.alin![j] : ""
        let alinhamento: Alignment = a == "right" ? .trailing : a == "center" ? .center : .leading
        return Text(atribuido(t))
            .multilineTextAlignment(a == "right" ? .trailing : a == "center" ? .center : .leading)
            .frame(maxWidth: 260, alignment: alinhamento)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .gridColumnAlignment(alinhamento == .trailing ? .trailing : alinhamento == .center ? .center : .leading)
            .textSelection(.enabled)
    }
}
