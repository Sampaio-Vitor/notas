import SwiftUI

// O visual do Prumo: fundo preto, grupos cinza como os do Notas da Apple e amarelo de destaque.
// As telas usam List/Form nativos com estas cores e peças.

extension Color {
    static let amarelo = Color(red: 1, green: 0xD6 / 255, blue: 0x0A / 255)
    static let grupo = Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255)
    static let grupo2 = Color(red: 0x2C / 255, green: 0x2C / 255, blue: 0x2E / 255)
    static let linha = Color(red: 0x38 / 255, green: 0x38 / 255, blue: 0x3A / 255)
    static let secundario = Color(red: 0x98 / 255, green: 0x98 / 255, blue: 0x9F / 255)
    static let atrasado = Color(red: 1, green: 0x69 / 255, blue: 0x61 / 255)

    /// "#64d2ff"
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let v = UInt32(s, radix: 16) ?? 0x8E8E93
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

/// Seções não têm cor própria: a ordem em Ajustes escolhe uma (app.js: sectionColor).
let CORES_SECAO = ["#64d2ff", "#bf5af2", "#ff9f0a", "#30d158", "#ff375f", "#5e5ce6", "#ffd60a", "#ac8e68"]
func corDaSecao(_ id: String, em secoes: [Secao]) -> Color {
    guard let i = secoes.firstIndex(where: { $0.id == id }) else { return Color(hex: "#8e8e93") }
    return Color(hex: CORES_SECAO[i % CORES_SECAO.count])
}

/// O círculo de concluir. Com passos, enche conforme eles são feitos (`progresso` de 0 a 1).
struct Marca: View {
    var feito: Bool
    var progresso: Double? = nil
    var cor: Color = .amarelo
    var quadrada = false

    var body: some View {
        ZStack {
            if quadrada {
                RoundedRectangle(cornerRadius: 6).strokeBorder(feito ? cor : Color.secundario.opacity(0.6), lineWidth: 1.6)
                    .background(RoundedRectangle(cornerRadius: 6).fill(feito ? cor : .clear))
            } else {
                Circle().strokeBorder(feito ? cor : Color.secundario.opacity(0.6), lineWidth: 1.6)
                    .background(Circle().fill(feito ? cor : .clear))
                if let progresso, !feito, progresso > 0 {
                    Circle().trim(from: 0, to: progresso)
                        .stroke(cor, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(1.2)
                }
            }
            if feito {
                Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.black)
            }
        }
        .frame(width: 24, height: 24)
        .contentShape(Rectangle())
        .animation(.spring(duration: 0.25), value: feito)
    }
}

/// Botão com a marca, com o toque leve do sistema.
struct BotaoMarca: View {
    var feito: Bool
    var progresso: Double? = nil
    var cor: Color = .amarelo
    var rotulo: String = ""
    var acao: () -> Void
    var body: some View {
        Button(action: acao) {
            Marca(feito: feito, progresso: progresso, cor: cor)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: feito) { _, novo in novo }
        .accessibilityLabel(feito ? "Desmarcar \(rotulo)" : "Concluir \(rotulo)")
    }
}

/// Bolinha de cor (seção, pessoa).
struct Bolinha: View {
    var cor: Color
    var tamanho: CGFloat = 8
    var body: some View { Circle().fill(cor).frame(width: tamanho, height: tamanho) }
}

/// Avatar com a inicial da pessoa.
struct Avatar: View {
    var pessoa: Pessoa
    var tamanho: CGFloat = 30
    var body: some View {
        Text(String(pessoa.name.prefix(1)))
            .font(.system(size: tamanho * 0.48, weight: .semibold, design: .rounded))
            .foregroundStyle(.black)
            .frame(width: tamanho, height: tamanho)
            .background(Circle().fill(Color(hex: pessoa.color)))
    }
}

/// Cabeçalho de grupo de uma List: título à esquerda, contagem à direita.
struct Cabecalho: View {
    var titulo: String
    var contagem: String = ""
    var cor: Color? = nil
    var body: some View {
        HStack(spacing: 8) {
            if let cor { Bolinha(cor: cor) }
            Text(titulo).font(.headline).foregroundStyle(.white).textCase(nil)
            Spacer()
            if !contagem.isEmpty { Text(contagem).font(.subheadline).foregroundStyle(Color.secundario).textCase(nil) }
        }
    }
}

/// Estado vazio de uma tela.
struct Vazio: View {
    var texto: String
    var body: some View {
        Text(texto).font(.body).foregroundStyle(Color.secundario)
            .frame(maxWidth: .infinity).padding(.vertical, 32)
            .listRowBackground(Color.clear)
    }
}

/// Mesma proteção contra descarte em todas as fichas de edição.
private struct AcoesDeEdicao: ViewModifier {
    let alterado: Bool
    let podeSalvar: Bool
    let salvar: () -> Void
    @Environment(\.dismiss) private var fechar
    @State private var confirmar = false

    func body(content: Content) -> some View {
        content
            .interactiveDismissDisabled(alterado)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar", systemImage: "xmark") {
                        if alterado { confirmar = true } else { fechar() }
                    }
                    .confirmationDialog("Descartar alterações?", isPresented: $confirmar, titleVisibility: .visible) {
                        Button("Descartar alterações", role: .destructive) { fechar() }
                        Button("Continuar editando", role: .cancel) {}
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar", systemImage: "checkmark", action: salvar)
                        .disabled(!podeSalvar)
                }
            }
    }
}

extension View {
    func acoesDeEdicao(alterado: Bool, podeSalvar: Bool, salvar: @escaping () -> Void) -> some View {
        modifier(AcoesDeEdicao(alterado: alterado, podeSalvar: podeSalvar, salvar: salvar))
    }
}

/// A ordem é a mesma do Calendário. O modelo numera domingo como zero.
struct DiasDaSemana: View {
    var dias: Set<Int>
    var alternar: (Int) -> Void
    @Environment(\.dynamicTypeSize) private var tamanho

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: tamanho.isAccessibilitySize ? 3 : 7), spacing: 6) {
            ForEach([1, 2, 3, 4, 5, 6, 0], id: \.self) { d in
                let on = dias.contains(d)
                Button { alternar(d) } label: {
                    Text(SEMANA_CURTA[d])
                        .font(.subheadline.weight(on ? .semibold : .regular))
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(on ? Color.black : .white)
                        .background(RoundedRectangle(cornerRadius: 9).fill(on ? Color.amarelo : Color.grupo2))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(SEMANA[d])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: dias)
    }
}

/// Faixa de "sem conexão" / "entre para sincronizar" no topo das telas.
struct FaixaStatus: View {
    @Environment(Loja.self) private var loja
    var body: some View {
        if let texto {
            Text(texto).font(.footnote).foregroundStyle(Color.secundario)
                .frame(maxWidth: .infinity, alignment: .leading)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
        }
    }
    var texto: String? {
        if loja.precisaEntrar { return "Entre para sincronizar." }
        if loja.online { return nil }
        let n = loja.pendentes
        if !loja.erroSync.isEmpty { return "Não foi possível salvar: \(loja.erroSync)\(n > 0 ? " \(plural(n, "alteração", "alterações")) aguardando envio." : "")" }
        return n > 0 ? "Sem conexão. \(n == 1 ? "1 alteração será enviada" : "\(n) alterações serão enviadas") quando voltar." : "Sem conexão."
    }
}

extension View {
    /// Fundo preto e listas sem o cinza padrão por trás.
    func fundoPrumo() -> some View {
        self.scrollContentBackground(.hidden).background(Color.black)
    }
}
