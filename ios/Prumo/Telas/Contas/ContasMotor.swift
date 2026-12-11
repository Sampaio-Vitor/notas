import Foundation

// A aba Contas lê e grava pelas funções do model.js (monthBills, billCatalog, editBillOps,
// deleteBillOps, payBillOps...). Os textos que o app.js monta em volta delas (billDate,
// billCalcLabel, cardLabel, accrualRows) ficam neste pequeno script, carregado uma vez no
// motor por cima do model.js, para a tela receber as linhas prontas.

enum ContasJS {
    static let codigo = #"""
    var prumoContas = (() => {
      const MESES = ['janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho', 'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro'];
      let H = dayKey();
      const atual = () => H.slice(0, 7);
      const mesDe = m => MESES[Number(m.slice(5, 7)) - 1];
      const cap = s => s.charAt(0).toUpperCase() + s.slice(1);
      const nomeMes = m => m.slice(0, 4) === H.slice(0, 4) ? cap(mesDe(m)) : `${cap(mesDe(m))} de ${m.slice(0, 4)}`;
      const dinheiro = c => { c = Math.round(c || 0); const neg = c < 0; c = Math.abs(c); return `${neg ? '-' : ''}R$ ${String(Math.floor(c / 100)).replace(/\B(?=(\d{3})+(?!\d))/g, '.')},${String(c % 100).padStart(2, '0')}`; };
      const plural = (n, um, muitos) => `${n} ${n === 1 ? um : muitos}`;
      const ritmoTexto = n => n === 1 ? 'todo mês' : n === 12 ? 'todo ano' : `a cada ${n} meses`;
      // app.js: billDate, billCalcLabel, cardLabel
      const dataConta = b => b.due ? `${Number(billDueDate(b).slice(8, 10))} de ${mesDe(b.month)} de ${b.month.slice(0, 4)}` : nomeMes(b.month);
      const vencida = b => !b.done && (b.month < atual() || (b.due > 0 && billDueDate(b) < H));
      const calculo = b => b.calcMode === 'occurrence' ? `${plural(billIncludedDates(b).length, 'sessão', 'sessões')}${b.lag === 1 ? ` de ${mesDe(billSessionMonth(b))}` : ''} × ${dinheiro(b.unitAmount)}` : '';
      const cartao = b => {
        const card = linkedCard(state, b);
        if (!card) return '';
        return b.done || !b.cardStatus ? card.name : `${card.name} · ${b.cardStatus === 'open' ? 'fatura aberta, valor parcial' : 'fatura fechada'}`;
      };
      const linha = b => {
        const ritmo = b.repeat !== false ? billEvery(b) : 1;
        return {...b, due: b.due ? Number(billDueDate(b).slice(-2)) : 0, atrasada: vencida(b), amount: b.amount || 0, ritmo, ritmoTexto: ritmoTexto(ritmo), dataTexto: dataConta(b), calculo: calculo(b), cartao: cartao(b), pagavel: !!b.done || billPayable(b, atual())};
      };
      const soma = l => l.reduce((n, b) => n + (b.amount || 0), 0);
      const porVencimento = l => [...l].sort((a, b) => (a.due || 99) - (b.due || 99) || a.text.localeCompare(b.text));
      // app.js: findBill. Uma conta gravada, ou num mês futuro uma que a virada ainda não criou.
      const achar = (id, catalogo) => {
        const b = catalogo ? billCatalog(state, atual()).find(b => b.id === id) : state.bills[id] || virtualBill(state, id);
        return b && !b.deleted && !b.skipped ? b : null;
      };
      return {
        dia(h) { H = h; return true; },
        achar,
        // app.js: viewContas
        mes(month) {
          const {real, projected} = monthBills(state, month, atual());
          let acumulando = [];
          // app.js: accrualRows
          if (month >= atual()) acumulando = accruingBills(state, month).map(b => {
            const dates = billIncludedDates(b), held = month === atual() ? dates.filter(d => d <= H).length : null;
            return {...linha(b), progresso: held === null ? plural(dates.length, 'sessão prevista', 'sessões previstas') : `${held} de ${plural(dates.length, 'sessão', 'sessões')} até hoje · ${dinheiro(held * b.unitAmount)}`, pagaEm: dataConta(b).replace(/ de \d{4}$/, '')};
          });
          const aPagar = porVencimento(real.filter(b => !b.done)), pagas = porVencimento(real.filter(b => b.done));
          return {aPagar: aPagar.map(linha), pagas: pagas.map(linha), previstas: projected.map(linha), acumulando, falta: soma(aPagar), previsto: soma(projected)};
        },
        // A faixa de meses da visão Mês: da primeira conta gravada até 12 meses à frente (ou até a
        // última conta gravada, se for depois) e os meses que ficaram com conta atrasada: num mês
        // que passou, qualquer uma não paga; neste, as que venceram antes de hoje.
        faixa() {
          const contas = live(state, 'bills').filter(b => /^\d{4}-\d{2}$/.test(b.month || ''));
          let ini = atual(), fim = shiftMonth(atual(), 12);
          const atrasados = new Set();
          for (const b of contas) {
            if (b.month < ini) ini = b.month;
            if (b.month > fim) fim = b.month;
            if (vencida(b)) atrasados.add(b.month);
          }
          return {ini, fim, atrasados: [...atrasados]};
        },
        // app.js: agendadasBody
        agendadas() {
          return {repete: repeatingBills(state).length > 0, meses: scheduledBills(state, shiftMonth(atual(), 1), 12).map(m => ({month: m.month, total: m.total, items: m.items.map(linha)}))};
        },
        // app.js: allBillRows
        todas(busca, filtro) {
          return billCatalog(state, atual())
            .filter(b => itemKey(b.text).includes(itemKey(busca)) && (filtro === 'all' || b.recurring === (filtro === 'recurring')))
            .map(b => ({...linha(b),
              regra: `${b.recurring ? ritmoTexto(billEvery(billRule(state, b))) : 'Não repete'}${b.calcMode === 'occurrence' ? ` · ${dinheiro(b.unitAmount)}/sessão${b.lag === 1 ? ' · paga no mês seguinte' : ''}` : ''}`,
              quando: `${vencida(b) ? (b.due ? 'Venceu em' : 'Pendente') : 'Próxima'}: ${dataConta(b)}`}));
        },
        // app.js: toggleBill. '' = pode pagar; senão, o aviso.
        podePagar(id) {
          const b = state.bills[id] || virtualBill(state, id);
          if (!b) return 'Esta conta não está mais disponível.';
          return billPayable(b, atual()) ? '' : `${b.text} é cobrada por sessão: dá para pagar quando ${mesDe(b.month)} chegar.`;
        },
        // app.js: deleteBillSheet (o que a confirmação diz)
        exclusao(id, catalogo) {
          const bill = achar(id, catalogo);
          if (!bill) return null;
          const rule = billRule(state, bill), recorrente = !!(rule && !rule.deleted && rule.repeat !== false);
          const after = recorrente && billCatalog(state, shiftMonth(bill.month, 1)).find(b => b.recurring && billChain(b.id) === billChain(bill.id));
          return {id: bill.id, texto: bill.text, resumo: `${dataConta(bill)} · ${dinheiro(bill.amount)}`, recorrente, depois: after ? `volta em ${nomeMes(after.month)} com ${dinheiro(after.amount)}` : '', bill: JSON.stringify(bill)};
        },
        // As ops da exclusão e o inverso, calculados antes de aplicar (deleteBillOps + undoBillOps).
        excluir(bill, scope) {
          const applied = deleteBillOps(state, bill, scope), inverse = undoBillOps(state, bill, applied);
          return {aplicar: JSON.stringify(applied), desfazer: JSON.stringify(inverse), n: applied.length};
        },
        // app.js: billSheet, o que o formulário precisa ao abrir.
        abrir(id, catalogo, mesPadrao) {
          const bill = id ? achar(id, catalogo) : null;
          if (id && !bill) return null;
          const month = bill?.month || mesPadrao;
          const activeRule = bill && billRule(state, bill);
          const recorrente = !!(activeRule && !activeRule.deleted && activeRule.repeat !== false);
          const every = billEvery(bill || {}), preset = [1, 2, 3, 6, 12].includes(every);
          const occ = bill?.calcMode === 'occurrence';
          const cards = Object.entries(state.cards || {}).map(([id, c]) => ({id, name: c.name || '', bills: c.bills || {}})).sort((a, b) => a.name.localeCompare(b.name, 'pt-BR'));
          const chain = billChain(bill?.id || uid());
          return {
            existe: !!bill, bill: JSON.stringify(bill || null), regra: JSON.stringify(activeRule || null), recorrente,
            mes: month, dataTexto: bill ? dataConta(bill) : '', paga: !!bill?.done,
            texto: bill?.text || '', calcMode: occ ? 'occurrence' : 'fixed',
            valor: bill ? ((occ ? bill.unitAmount : bill.amount) / 100).toFixed(2).replace('.', ',') : '',
            lag: bill?.lag === 1 ? 1 : 0, starts: bill?.starts || `${month}-01`, due: bill?.due || 0,
            regraSel: (bill ? !recorrente : false) ? 'none' : preset ? String(every) : 'custom', passos: preset ? 4 : every,
            weekdays: String(bill?.weekdays || '4'), excluded: String(bill?.excluded || '').split(',').filter(Boolean),
            cadeia: chain, cartao: state.cardLinks?.[chain]?.card || '', cartoes: cards,
          };
        },
        // app.js: preview (o total e as datas de uma cobrança por sessão)
        previa(draft) {
          return {total: billSnapshot(draft).amount, rotulo: calculo(draft), sessoes: billSessionMonth(draft), datas: billDates(draft)};
        },
      };
    })();
    """#

    /// Carrega o script no motor (uma vez).
    static func instalar(_ motor: Motor) {
        if !motor.booleano("typeof prumoContas === 'object'") { motor.rodar(codigo) }
    }

    /// app.js: parseMoney. "119,90", "1.234,50", "R$ 10" → centavos; vazio ou inválido → nil.
    static func dinheiroDeTexto(_ entrada: String) -> Int? {
        var s = String(entrada.filter { $0.isASCII && ($0.isNumber || ",.-".contains($0)) })
        if s.trimmingCharacters(in: .whitespaces).isEmpty { return nil }
        if s.contains(",") {
            s = s.replacingOccurrences(of: ".", with: "")
            if let r = s.range(of: ",") { s.replaceSubrange(r, with: ".") }
        }
        // Até 1 trilhão de reais: além disso é engano (uma linha digitável colada) e estouraria o Int.
        guard let n = Double(s), n.isFinite, n >= 0, n * 100 <= 1e14 else { return nil }
        return Int((n * 100).rounded())
    }

    /// As ops do formulário (app.js: billSheet → onsubmit), como expressão para `loja.commitJS`.
    /// `bill` e `regra` são o JSON capturado ao abrir; `calc`, os campos de cálculo.
    static func expressaoSalvar(bill: String, regra: String, cadeia: String, calc: CalculoConta, texto: String,
                                valor: Int, due: Int, regraSel: String, meses: Int, mes: String, escopo: String, cartao: String) -> String {
        """
        (() => {
          const bill = \(bill), expectedRule = \(regra), chain = \(js(cadeia)), card = \(js(cartao));
          const patch = {text: \(js(texto)), ...billSnapshot({...\(js(calc)), amount: \(valor), month: \(js(mes))}), due: \(due), repeat: \(js(regraSel != "none")), every: \(regraSel == "none" ? 1 : meses), month: \(js(mes))};
          const ops = bill ? editBillOps(state, bill, patch, \(js(escopo)), expectedRule) : [{collection: 'bills', id: chain, patch: {...patch, done: false}}];
          if (ops.length && card !== (state.cardLinks?.[chain]?.card || '')) ops.push({collection: 'cardLinks', id: chain, patch: {card}});
          return ops;
        })()
        """
    }
}

/// Os campos de cálculo do formulário (app.js: calculationFields).
struct CalculoConta: Encodable, Hashable {
    var calcMode: String
    var unitAmount: Int
    var weekdays: String
    var starts: String
    var excluded: String
    var lag: Int
}

// MARK: - Linhas

/// Uma conta como a tela mostra: o registro (ou a projeção) com os textos prontos.
struct LinhaConta: Decodable, Identifiable, Hashable {
    var id: String, text: String, amount: Int, due: Int, month: String, done: Bool
    var calcMode: String, unitAmount: Int, lag: Int, virtual: Bool, recurring: Bool?
    var ritmo: Int, ritmoTexto: String, dataTexto: String, calculo: String, cartao: String, pagavel: Bool, atrasada: Bool
    var progresso: String, pagaEm: String, regra: String, quando: String
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Chave.self)
        id = c.s("id"); text = c.s("text"); amount = c.i("amount"); due = c.i("due"); month = c.s("month")
        done = c.b("done"); calcMode = c.s("calcMode"); unitAmount = c.i("unitAmount"); lag = c.i("lag")
        virtual = c.b("virtual"); recurring = c.ob("recurring")
        ritmo = c.i("ritmo", 1); ritmoTexto = c.s("ritmoTexto"); dataTexto = c.s("dataTexto"); calculo = c.s("calculo")
        cartao = c.s("cartao"); pagavel = c.b("pagavel"); atrasada = c.b("atrasada"); progresso = c.s("progresso"); pagaEm = c.s("pagaEm")
        regra = c.s("regra"); quando = c.s("quando")
    }
}

struct MesContas: Decodable {
    var aPagar: [LinhaConta] = [], pagas: [LinhaConta] = [], previstas: [LinhaConta] = [], acumulando: [LinhaConta] = []
    var falta = 0, previsto = 0

    var tituloSaldo: String {
        if aPagar.isEmpty { return "Tudo pago" }
        return falta == 0 ? plural(aPagar.count, "pendente", "pendentes") : "Falta pagar"
    }
}

/// O alcance da faixa de meses e os meses com conta atrasada.
struct FaixaContas: Decodable {
    var ini = "", fim = ""
    var atrasados: [String] = []
}

struct MesAgendado: Decodable, Identifiable, Hashable {
    var month: String, total: Int, items: [LinhaConta]
    var id: String { month }
}
struct Agendadas: Decodable {
    var repete = false
    var meses: [MesAgendado] = []
}

/// O que a confirmação de exclusão mostra (app.js: deleteBillSheet).
struct ExclusaoConta: Decodable, Identifiable {
    var id: String, texto: String, resumo: String, recorrente: Bool, depois: String, bill: String
}

// MARK: - Leitura e escrita

extension Loja {
    /// Uma expressão sobre `prumoContas`, com o dia de hoje do aparelho.
    func contasLer<T: Decodable>(_ expr: String, _ padrao: T) -> T {
        ContasJS.instalar(motor)
        return ler("(prumoContas.dia(\(js(hoje))), prumoContas.\(expr))", padrao)
    }
    func contasTalvez<T: Decodable>(_ expr: String) -> T? {
        ContasJS.instalar(motor)
        return lerTalvez("(prumoContas.dia(\(js(hoje))), prumoContas.\(expr))")
    }

    /// Paga ou desmarca (app.js: toggleBill).
    func contasAlternar(_ id: String) {
        if lerBool("state.bills[\(js(id))]?.done") { commit("bills", id, ["done": false]); return }
        ContasJS.instalar(motor)
        let aviso = motor.texto("(prumoContas.dia(\(js(hoje))), prumoContas.podePagar(\(js(id))))")
        if !aviso.isEmpty { avisar(aviso); return }
        commitJS("(b => payBillOps(state, b, \(js(String(hoje.prefix(7))))))(state.bills[\(js(id))] || virtualBill(state, \(js(id))))")
    }

    /// Exclui com Desfazer por 10 segundos (app.js: deleteBillSheet → onsubmit).
    func contasExcluir(_ alvo: ExclusaoConta, futuro: Bool) {
        ContasJS.instalar(motor)
        let escopo = alvo.recorrente && futuro ? "future" : "one"
        struct Par: Decodable { var aplicar: String, desfazer: String, n: Int }
        // A conta como estava ao abrir a confirmação; deleteBillOps relê a gravada.
        guard let par: Par = motor.valor("prumoContas.excluir(\(alvo.bill), \(js(escopo)))"), par.n > 0 else {
            avisar("Esta conta mudou ou foi removida. Abra novamente.")
            return
        }
        let quem = eu?.id
        commitJS(par.aplicar)
        avisar(escopo == "future" ? "Conta excluída e recorrência encerrada." : "Vencimento excluído.") { [weak self] in
            guard let self else { return }
            let mudou = self.motor.booleano("(\(par.aplicar)).some(op => Object.entries(op.patch).some(([k, v]) => state[op.collection][op.id]?.[k] !== v))")
            if self.eu?.id != quem || mudou { Task { @MainActor in self.avisar("A conta mudou. Não foi possível desfazer.") }; return }
            self.commitJS(par.desfazer)
            // O botão Desfazer apaga o aviso logo depois desta chamada.
            Task { @MainActor in self.avisar("Exclusão desfeita.") }
        }
    }
}
