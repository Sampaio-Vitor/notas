import SwiftUI

/// O formulário de conta (app.js: billSheet). `ContaSheet()` cria; `ContaSheet(id:, doCatalogo:)` edita
/// (o id pode ser de uma ocorrência virtual, `<cadeia>-AAAA-MM`). `mes` é o mês de uma conta nova.
struct ContaSheet: View {
    var id: String? = nil
    var doCatalogo = false
    var mes: String? = nil
    @Environment(Loja.self) private var loja
    @Environment(\.dismiss) private var fechar
    @State private var base: BaseConta?
    @State private var carregou = false

    var body: some View {
        NavigationStack {
            if let base {
                FormularioConta(base: base, doCatalogo: doCatalogo)
            } else {
                Color.black.ignoresSafeArea()
            }
        }
        .onAppear {
            guard !carregou else { return }
            carregou = true
            let padrao = mes ?? String(loja.hoje.prefix(7))
            if let b: BaseConta = loja.contasTalvez("abrir(\(js(id)), \(js(doCatalogo)), \(js(padrao)))") {
                base = b
            } else {
                fechar()
                loja.avisar("Esta conta não está mais disponível.")
            }
        }
    }
}

/// O que o formulário precisa ao abrir (prumoContas.abrir).
struct BaseConta: Decodable {
    var existe: Bool, bill: String, regra: String, recorrente: Bool, mes: String, dataTexto: String, paga: Bool
    var texto: String, calcMode: String, valor: String, lag: Int, starts: String, due: Int
    var regraSel: String, passos: Int, weekdays: String, excluded: [String]
    var cadeia: String, cartao: String, cartoes: [Cartao]
    /// A conta como foi lida ao abrir (lag antigo, para o aviso de troca).
    var lagOriginal: Int { lag }

    struct Cartao: Decodable, Identifiable, Hashable {
        var id: String, name: String, bills: [String: Fatura]
    }
    struct Fatura: Decodable, Hashable {
        var amount: Int, due: String, status: String
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: Chave.self)
            amount = c.i("amount"); due = c.s("due"); status = c.s("status")
        }
    }
}

private struct PreviaConta: Decodable {
    var total = 0, rotulo = "", sessoes = "", datas: [String] = []
}

private let REPETIR: [(String, String)] = [("none", "Não repete"), ("1", "Todo mês"), ("2", "A cada 2 meses"), ("3", "A cada 3 meses"), ("6", "A cada 6 meses"), ("12", "Todo ano"), ("custom", "Outro…")]
private struct FormularioConta: View {
    let base: BaseConta
    let doCatalogo: Bool
    @Environment(Loja.self) private var loja
    @Environment(\.dismiss) private var fechar

    @State private var texto: String
    @State private var calcMode: String
    @State private var cartao: String
    @State private var valor: String
    @State private var lag: Int
    @State private var starts: Date
    @State private var due: Int
    @State private var regraSel: String
    @State private var passos: Int
    @State private var weekdays: Set<Int>
    @State private var exclusoes: Set<String>
    @State private var escopo: String
    @State private var tentouSalvar = false
    @State private var excluir: ExclusaoConta?
    @FocusState private var foco: Campo?
    enum Campo { case texto, valor }

    init(base: BaseConta, doCatalogo: Bool) {
        self.base = base
        self.doCatalogo = doCatalogo
        _texto = State(initialValue: base.texto)
        _calcMode = State(initialValue: base.calcMode)
        _cartao = State(initialValue: base.cartao)
        _valor = State(initialValue: base.valor)
        _lag = State(initialValue: base.lag)
        _starts = State(initialValue: Datas.data(base.starts))
        _due = State(initialValue: base.due)
        _regraSel = State(initialValue: base.regraSel)
        _passos = State(initialValue: base.passos)
        _weekdays = State(initialValue: Set(base.weekdays.compactMap { Int(String($0)) }))
        _exclusoes = State(initialValue: Set(base.excluded))
        _escopo = State(initialValue: doCatalogo ? "future" : "one")
    }

    // MARK: Derivados (app.js: payMonth, calculationFields, pickedCard, pickedBill)

    private var ocorrencia: Bool { calcMode == "occurrence" }
    private var lagEfetivo: Int { ocorrencia ? lag : 0 }
    /// Uma conta nova que paga as sessões do mês anterior começa um mês depois.
    private var mesPagamento: String { base.existe ? base.mes : Datas.somarMeses(base.mes, lagEfetivo) }
    private var mesSessoes: String { Datas.somarMeses(mesPagamento, -lagEfetivo) }
    private var calculo: CalculoConta {
        CalculoConta(calcMode: calcMode, unitAmount: ContasJS.dinheiroDeTexto(valor) ?? 0,
                     weekdays: weekdays.sorted().map(String.init).joined(), starts: Datas.chave(starts),
                     excluded: exclusoes.filter { $0.hasPrefix("\(mesSessoes)-") }.sorted().joined(separator: ","), lag: lagEfetivo)
    }
    private var cartaoEscolhido: BaseConta.Cartao? {
        guard !base.cartoes.isEmpty, !ocorrencia else { return nil }
        return base.cartoes.first { $0.id == cartao }
    }
    private var faturaAgora: BaseConta.Fatura? { cartaoEscolhido?.bills[mesPagamento] }
    private var umSo: Bool { base.recorrente && escopo == "one" }
    private var meses: Int { regraSel == "custom" ? passos : Int(regraSel) ?? 1 }
    private var previa: PreviaConta {
        guard ocorrencia else { return PreviaConta() }
        let obj = "({...\(js(calculo)), month: \(js(mesPagamento))})"
        return loja.contasLer("previa(\(obj))", PreviaConta())
    }

    private var alterado: Bool {
        texto != base.texto || valor != base.valor || calcMode != base.calcMode || cartao != base.cartao
            || lag != base.lag || Datas.chave(starts) != base.starts || due != base.due
            || regraSel != base.regraSel || passos != base.passos || exclusoes != Set(base.excluded)
            || weekdays != Set(base.weekdays.compactMap { Int(String($0)) })
            || escopo != (doCatalogo ? "future" : "one")
    }

    private var erroValor: String? {
        guard faturaAgora == nil else { return nil }
        guard let centavos = ContasJS.dinheiroDeTexto(valor) else {
            return "Informe o valor em reais, por exemplo 119,90."
        }
        if ocorrencia && centavos > 100_000_000 { return "O valor máximo por sessão é R$ 1.000.000,00." }
        return nil
    }

    var body: some View {
        ScrollViewReader { leitor in
            formulario
                .acoesDeEdicao(alterado: alterado, podeSalvar: !texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                    tentouSalvar = true
                    if erroValor != nil || (ocorrencia && weekdays.isEmpty) {
                        foco = nil
                        let campo = erroValor != nil ? "valor" : "dias"
                        withAnimation { leitor.scrollTo(campo, anchor: .center) }
                    } else {
                        salvar()
                    }
                }
        }
    }

    private var formulario: some View {
        Form {
            FaixaStatus()
            if base.existe {
                Section {} footer: { Text("Vencimento: \(base.dataTexto)\(base.paga ? " · paga" : "")") }
            }
            Section {
                TextField("Nome da conta", text: $texto)
                    .focused($foco, equals: .texto)
                    .submitLabel(.next)
                    .onSubmit { foco = .valor }
            }
            Section {
                Picker("Cálculo", selection: $calcMode) {
                    Text("Fixo").tag("fixed")
                    Text("Por ocorrência").tag("occurrence")
                }
                if !base.cartoes.isEmpty && !ocorrencia {
                    Picker("Fatura do cartão", selection: $cartao) {
                        Text("Nenhum").tag("")
                        ForEach(base.cartoes) { Text($0.name).tag($0.id) }
                    }
                }
                if faturaAgora == nil {
                    LabeledContent(ocorrencia ? "Por sessão" : "Valor") {
                        TextField("R$ 0,00", text: $valor)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .focused($foco, equals: .valor)
                    }
                    .id("valor")
                    if tentouSalvar, let erroValor {
                        Text(erroValor).font(.footnote).foregroundStyle(Color.atrasado)
                    }
                }
                if ocorrencia {
                    Picker("Cobrar", selection: $lag) {
                        Text("Mês atual").tag(0)
                        Text("Mês anterior").tag(1)
                    }
                    DatePicker("Contar desde", selection: $starts, displayedComponents: .date)
                        .environment(\.locale, Locale(identifier: "pt_BR"))
                }
                if faturaAgora == nil {
                    Picker("Vence dia", selection: $due) {
                        Text("Sem dia").tag(0)
                        ForEach(1...31, id: \.self) { Text("\($0)").tag($0) }
                    }
                }
            } footer: {
                if let c = cartaoEscolhido { Text(notaCartao(c)) }
            }
            if ocorrencia { secaoSessoes }
            Section {
                Picker("Repetir", selection: $regraSel) {
                    ForEach(REPETIR, id: \.0) { Text($0.1).tag($0.0) }
                }
                .disabled(umSo)
                if regraSel == "custom" {
                    Stepper(value: $passos, in: 1...24) {
                        LabeledContent("A cada", value: passos == 1 ? "1 mês" : "\(passos) meses")
                    }
                    .disabled(umSo)
                }
            } footer: {
                if let nota = notaRepetir { Text(nota) }
            }
            if base.recorrente {
                Section("Aplicar alterações a") {
                    Picker("Aplicar alterações a", selection: $escopo) {
                        opcao("Só este vencimento", "Os próximos mantêm os dados atuais.").tag("one")
                        opcao("Este e os próximos", "Preserva os vencimentos anteriores e os outros já pagos.").tag("future")
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
            }
            if base.existe {
                Section {
                    Button("Excluir conta", role: .destructive) {
                        excluir = loja.contasTalvez("exclusao(\(js(idDaConta)), \(js(doCatalogo)))")
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .fundoPrumo()
        .navigationTitle(base.existe ? "Editar conta" : "Nova conta")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if !base.existe { foco = .texto } }
        .confirmarExclusaoConta($excluir) { fechar() }
    }

    private func opcao(_ titulo: String, _ detalhe: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(titulo)
            Text(detalhe).font(.footnote).foregroundStyle(Color.secundario)
        }
    }

    /// O id da conta aberta, lido do JSON capturado.
    private var idDaConta: String {
        struct S: Decodable { var id: String }
        return (try? JSONDecoder().decode(S.self, from: Data(base.bill.utf8)))?.id ?? ""
    }

    // MARK: Sessões (valor por ocorrência)

    @ViewBuilder private var secaoSessoes: some View {
        let p = previa
        Section("Dias da semana") {
            DiasDaSemana(dias: weekdays) { d in
                if weekdays.contains(d) { weekdays.remove(d) } else { weekdays.insert(d) }
            }
            .id("dias")
            if tentouSalvar && weekdays.isEmpty {
                Text("Escolha ao menos um dia da semana.").font(.footnote).foregroundStyle(Color.atrasado)
            }
        }
        Section {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(nomeMes(mesPagamento, hoje: loja.hoje)) · total previsto").font(.footnote).foregroundStyle(Color.secundario)
                ValorConta(centavos: p.total).font(.title.weight(.bold))
                Text(p.rotulo).font(.footnote).foregroundStyle(Color.secundario)
            }
            .padding(.vertical, 2)
        }
        Section {
            if p.datas.isEmpty {
                Text("Nenhuma sessão neste mês.").foregroundStyle(Color.secundario)
            }
            ForEach(p.datas, id: \.self) { data in
                let incluida = !exclusoes.contains(data)
                Button {
                    if incluida { exclusoes.insert(data) } else { exclusoes.remove(data) }
                } label: {
                    HStack(spacing: 12) {
                        Marca(feito: incluida, quadrada: true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(Datas.dia(data)) de \(MESES[Datas.mes(data) - 1])").foregroundStyle(.white)
                            Text(SEMANA[Datas.diaDaSemana(data)]).font(.footnote).foregroundStyle(Color.secundario)
                        }
                        Spacer()
                        Text(incluida ? dinheiro(calculo.unitAmount) : "Não cobrar")
                            .font(.subheadline).monospacedDigit()
                            .foregroundStyle(incluida ? .white : Color.secundario)
                    }
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.selection, trigger: incluida)
            }
        } header: {
            Text(lagEfetivo == 1 ? "Sessões de \(MESES[Datas.mes(p.sessoes.isEmpty ? mesSessoes : p.sessoes) - 1]) · pagas em \(MESES[Datas.mes(mesPagamento) - 1])" : "Incluir na cobrança deste mês")
        } footer: {
            Text("Desmarcar tira a sessão só desta cobrança. Feriados e faltas não são descontados automaticamente.")
        }
    }

    // MARK: Notas (app.js: preview e note)

    private func notaCartao(_ c: BaseConta.Cartao) -> String {
        let m = MESES[Datas.mes(mesPagamento) - 1]
        let meio = faturaAgora.map { ": \(dinheiro($0.amount)) em \(m), \($0.status == "open" ? "ainda aberta" : "fechada")" }
            ?? ". A de \(m) ainda não saiu: até lá vale o valor acima"
        return "O valor e o vencimento vêm da fatura do \(c.name)\(meio). Marcar como paga continua com você."
    }

    private var notaRepetir: String? {
        if umSo { return "Para mudar a repetição, escolha “Este e os próximos”." }
        if regraSel == "none" { return nil }
        // Trocar uma conta para as sessões do mês anterior contaria um mês já cobrado.
        let mudou = base.existe && lagEfetivo != base.lagOriginal
            ? " Esta cobrança passa a contar as sessões de \(MESES[Datas.mes(Datas.somarMeses(base.mes, -lagEfetivo)) - 1]); confira se elas já foram pagas." : ""
        if ocorrencia {
            return (lagEfetivo == 1 ? "Cada cobrança soma as sessões do mês anterior pelo preço por sessão." : "Cada cobrança será calculada pelas datas daquele mês e pelo preço por sessão.")
                + " As exceções valem só para o mês ajustado." + mudou
        }
        if meses == 1 {
            return "Em \(rotuloMes(Datas.somarMeses(mesPagamento, 1), hoje: loja.hoje)) ela volta como não paga, com \(cartaoEscolhido != nil ? "o valor da fatura" : "o mesmo valor")."
        }
        return "Próximas: \([1, 2, 3].map { rotuloMes(Datas.somarMeses(mesPagamento, $0 * meses), hoje: loja.hoje) }.joined(separator: ", "))."
    }

    // MARK: Gravar (app.js: billSheet → onsubmit)

    private func salvar() {
        let card = cartaoEscolhido != nil ? cartao : ""
        let agora = faturaAgora
        guard let amount = agora?.amount ?? ContasJS.dinheiroDeTexto(valor) else { return }
        let nome = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !nome.isEmpty else { foco = .texto; return }
        let calc = calculo
        let dia = !card.isEmpty && agora != nil ? (Int(agora!.due.suffix(2)) ?? 0) : due
        let expr = ContasJS.expressaoSalvar(bill: base.bill, regra: base.regra, cadeia: base.cadeia, calc: calc, texto: nome,
                                            valor: amount, due: dia, regraSel: regraSel, meses: meses, mes: mesPagamento,
                                            escopo: base.recorrente ? escopo : "one", cartao: card)
        let n = loja.commitJS(expr)
        fechar()
        loja.avisar(n == 0 ? "Esta conta mudou ou foi removida. Abra novamente." : base.existe ? "Conta atualizada." : "Conta adicionada.")
    }
}
