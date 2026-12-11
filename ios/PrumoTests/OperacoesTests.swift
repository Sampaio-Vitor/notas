import Testing
@testable import Prumo

/// O que o app grava, área por área, passa no mesmo validate() do servidor (validacao.mjs,
/// carregado no Motor em depuração) e muda o estado como o PWA mudaria. Sem rede: sem sessão,
/// a Loja não sincroniza.
@MainActor
struct OperacoesTests {
    let loja: Loja
    let hoje = "2026-12-08" // terça

    init() {
        loja = Loja()
        loja.motor.rodar("limpar(); recusadas.length = 0")
    }

    private var recusadas: String { loja.motor.texto("JSON.stringify(recusadas)") }
    private func tarefas(_ dia: String) -> [Tarefa] { loja.motor.valor("tasksForDay(state, \(js(dia)))", padrao: []) }

    @Test func motorCarregaRegrasEValidacao() {
        #expect(loja.motor.booleano("typeof validate === 'function'"))
        #expect(loja.motor.texto("sortedSections(state).map(s => s.name).join()") == "Pessoal,Trabalho")
        #expect(!loja.motor.booleano("validate({opId: 'x', collection: 'tasks', id: 't', patch: {inventado: 1}})"))
    }

    @Test func novaTarefaDeHoje() throws {
        let c = try #require(loja.contextoTarefa(quando: "today", hoje: hoje))
        var f = c.inicial
        f.texto = "Ligar para o banco"
        f.inicio = "15:00"; f.fim = "16:00"
        f.passos = [PassoForm(texto: "Achar o número")]
        f.detalhes = "Agência **123**"
        let r = loja.salvarTarefaOps(f, c)
        #expect(r.erro == nil)
        loja.commit(r.ops)
        #expect(recusadas == "[]")
        let t = try #require(tarefas(hoje).first { $0.text == "Ligar para o banco" })
        #expect(t.time == "15:00" && t.end == "16:00" && t.section == "s0")
        #expect(loja.motor.numero("taskSteps(state, \(js(["id": t.id])) ).length") == 1)
        #expect(loja.motor.texto("detailsAt(state, \(js(t.id)))?.body") == "Agência **123**")
    }

    @Test func repeticaoSemanalEOutroDia() throws {
        let c = try #require(loja.contextoTarefa(quando: "today", hoje: hoje))
        var f = c.inicial
        f.texto = "Academia"; f.regra = .escolhidos; f.dias = [2, 4]
        loja.commit(loja.salvarTarefaOps(f, c).ops)
        #expect(tarefas(hoje).contains { $0.text == "Academia" && !$0.repeat.isEmpty })
        #expect(tarefas("2026-12-10").contains { $0.text == "Academia" }) // quinta, prevista
        #expect(!tarefas("2026-12-09").contains { $0.text == "Academia" })

        // Mover a ocorrência de hoje para outro dia a solta da repetição.
        let occ = try #require(tarefas(hoje).first { $0.text == "Academia" })
        let c2 = try #require(loja.contextoTarefa(id: occ.id, hoje: hoje))
        var f2 = c2.inicial
        f2.quando = .outroDia; f2.data = "2026-12-12"
        loja.commit(loja.salvarTarefaOps(f2, c2).ops)
        let movida = try #require(tarefas("2026-12-12").first { $0.id == occ.id })
        #expect(movida.repeat.isEmpty)
        #expect(loja.motor.numero("live(state, 'repeats').length") == 1)
        #expect(recusadas == "[]")
    }

    @Test func moverEntreSecoesEDesfazer() throws {
        let acoes = AcoesListas(loja: loja)
        let hoje = loja.hoje, amanha = Datas.somar(hoje, dias: 1)
        loja.commit("repeats", "rp", ["text": .s("Academia"), "section": .s("s0"), "time": .s("09:00"),
                                     "days": .s("0123456"), "weeks": .i(1), "start": .s(hoje)])
        let atual = try #require(tarefas(hoje).first)
        acoes.moverParaSecao(atual.id, "s0")
        #expect(loja.aviso == nil)

        // Hoje a mudança acompanha a repetição, inclusive ao desfazer.
        acoes.moverParaSecao(atual.id, "s1")
        #expect(tarefas(hoje).first?.section == "s1")
        #expect(tarefas(amanha).first?.section == "s1")
        let desfazer = try #require(loja.aviso?.desfazer)
        desfazer()
        #expect(tarefas(hoje).first?.section == "s0")
        let prevista = try #require(tarefas(amanha).first)
        #expect(prevista.section == "s0")

        // Uma ocorrência futura muda sozinha e mantém o horário e o vínculo.
        acoes.moverParaSecao(prevista.id, "s1")
        let movida = try #require(tarefas(amanha).first)
        #expect(movida.id == prevista.id && movida.section == "s1")
        #expect(movida.time == "09:00" && movida.repeat == "rp")
        #expect(tarefas(Datas.somar(amanha, dias: 1)).first?.section == "s0")
        #expect(recusadas == "[]")
    }

    @Test func excluirEDesfazerTarefa() throws {
        let c = try #require(loja.contextoTarefa(quando: "today", hoje: hoje))
        var f = c.inicial; f.texto = "Apagar isto"
        loja.commit(loja.salvarTarefaOps(f, c).ops)
        let t = try #require(tarefas(hoje).first { $0.text == "Apagar isto" })
        let ctx = try #require(loja.contextoTarefa(id: t.id, hoje: hoje))
        let ex = loja.excluirTarefaOps(ctx)
        loja.commit(ex.ops)
        #expect(!tarefas(hoje).contains { $0.text == "Apagar isto" })
        loja.commit(ex.desfazer)
        #expect(tarefas(hoje).contains { $0.text == "Apagar isto" })
        #expect(recusadas == "[]")
    }

    /// Ocorrência prevista: excluir só o dia e desfazer traz uma cópia (o registro excluído fica
    /// excluído); mover para o Backlog solta da repetição, que continua existindo.
    @Test func ocorrenciaExcluidaDesfeitaEMovidaParaBacklog() throws {
        let c = try #require(loja.contextoTarefa(quando: "today", hoje: hoje))
        var f = c.inicial
        f.texto = "Remédio"; f.regra = .escolhidos; f.dias = [0, 1, 2, 3, 4, 5, 6]
        loja.commit(loja.salvarTarefaOps(f, c).ops)
        let amanha = "2026-12-09"
        let prevista = try #require(tarefas(amanha).first { $0.text == "Remédio" })
        #expect(!loja.motor.booleano("!!state.tasks[\(js(prevista.id))]"))

        let acoes = AcoesListas(loja: loja)
        acoes.excluir([prevista.id])
        #expect(!tarefas(amanha).contains { $0.text == "Remédio" })
        let desfazer = try #require(loja.aviso?.desfazer)
        desfazer()
        #expect(tarefas(amanha).filter { $0.text == "Remédio" }.count == 1)

        let depois = "2026-12-10"
        let outra = try #require(tarefas(depois).first { $0.text == "Remédio" })
        acoes.moverParaBacklog(outra.id)
        let noBacklog = try #require(loja.motor.valor("state.tasks[\(js(outra.id))]") as Tarefa?)
        #expect(noBacklog.date.isEmpty && noBacklog.repeat.isEmpty)
        #expect(loja.motor.numero("live(state, 'repeats').length") == 1)
        #expect(recusadas == "[]")
    }

    /// Texto colado longo demais é cortado no limite do servidor, sem partir um emoji, em vez de
    /// o lote inteiro ser recusado.
    @Test func textoLongoCabeNoLimite() {
        let longo = String(repeating: "a", count: 9999) + "😀😀"
        loja.commit("shopping", "x", ["text": .s(longo), "listed": .b(true), "done": .b(false)])
        #expect(loja.motor.numero("state.shopping.x.text.length") == 9999)
        loja.commit("memos", "m", ["title": .s(String(repeating: "t", count: 500)), "body": .s("oi")])
        #expect(loja.motor.numero("state.memos.m.title.length") == 200)
        #expect(recusadas == "[]")
    }

    @Test func detalhesCabemSemPartirEmoji() {
        let longo = String(repeating: "a", count: DETAILS_MAX - 1) + "😀"
        #expect(caber(longo, DETAILS_MAX) == String(repeating: "a", count: DETAILS_MAX - 1))
        #expect(caber("oi", DETAILS_MAX) == "oi")
        #expect(caber("ab😀cd", 4) == "ab😀")
    }

    /// Lembretes de reunião: 10 e 5 minutos antes de cada reunião dos próximos dias, também das
    /// que se repetem; tarefa comum com horário não avisa.
    @Test func lembretesDeReuniao() throws {
        let amanha = Datas.somar(loja.hoje, dias: 1)
        loja.commit("tasks", "r1", ["text": .s("Daily"), "section": .s("s0"), "date": .s(amanha), "time": .s("10:00"), "end": .s("10:15"), "meeting": .b(true), "done": .b(false)])
        loja.commit("tasks", "t1", ["text": .s("Dentista"), "section": .s("s0"), "date": .s(amanha), "time": .s("11:00"), "done": .b(false)])
        loja.commit("repeats", "rp", ["text": .s("1:1"), "section": .s("s0"), "time": .s("15:00"), "end": .s("15:30"), "days": .s("0123456"), "weeks": .i(1), "start": .s(loja.hoje), "meeting": .b(true)])
        let pedidos = Lembretes.pedidos(loja)
        let daily = pedidos.filter { $0.content.title == "Daily" }
        #expect(daily.count == 2)
        #expect(daily.map(\.content.body).sorted() == ["Começa em 10 min · 10:00–10:15", "Começa em 5 min · 10:00–10:15"])
        #expect(!pedidos.contains { $0.content.title == "Dentista" })
        #expect(pedidos.filter { $0.content.title == "1:1" }.count >= 20) // todo dia por duas semanas
        #expect(pedidos.count <= Lembretes.limite)
        #expect(recusadas == "[]")
    }

    @Test func valorAbsurdoNaoEstoura() {
        #expect(ContasJS.dinheiroDeTexto("34191790010104351004791020150008291070026000") == nil)
        #expect(ContasJS.dinheiroDeTexto("1.234,50") == 123450)
    }

    @Test func contaRecorrentePagaEExcluida() {
        let calc = CalculoConta(calcMode: "fixed", unitAmount: 0, weekdays: "", starts: "", excluded: "", lag: 0)
        let expr = ContasJS.expressaoSalvar(bill: "null", regra: "null", cadeia: "luz", calc: calc, texto: "Luz",
                                              valor: 18990, due: 10, regraSel: "m1", meses: 1, mes: "2026-12", escopo: "one", cartao: "")
        #expect(loja.commitJS(expr) == 1)
        #expect(loja.motor.numero("state.bills.luz.amount") == 18990)
        // Janeiro ainda é previsão; pagar adiantado grava a ocorrência.
        #expect(loja.motor.booleano("virtualBill(state, 'luz-2027-01')"))
        loja.contasAlternar("luz-2027-01")
        #expect(loja.motor.booleano("state.bills['luz-2027-01']?.done"))
        loja.contasAlternar("luz")
        #expect(loja.motor.booleano("state.bills.luz.done"))
        #expect(recusadas == "[]")
    }

    /// A faixa de meses da aba Contas: da primeira conta até 12 meses à frente (ou até a última
    /// gravada) e os meses que ficaram com conta atrasada.
    @Test func faixaDeMesesDasContas() {
        let atual = String(loja.hoje.prefix(7)), antes = Datas.somarMeses(atual, -3), longe = Datas.somarMeses(atual, 20)
        var f: FaixaContas = loja.contasLer("faixa()", FaixaContas())
        #expect(f.ini == atual && f.fim == Datas.somarMeses(atual, 12) && f.atrasados.isEmpty)
        loja.commit("bills", "velha", ["text": "Luz", "amount": .i(100), "due": .i(10), "month": .s(antes), "done": .b(false), "repeat": .b(false)])
        loja.commit("bills", "paga", ["text": "Água", "amount": .i(100), "due": .i(10), "month": .s(Datas.somarMeses(atual, -1)), "done": .b(true), "repeat": .b(false)])
        loja.commit("bills", "longe", ["text": "Domínio", "amount": .i(100), "due": .i(1), "month": .s(longe), "done": .b(false), "repeat": .b(false)])
        // Neste mês, só a que venceu antes de hoje.
        loja.commit("bills", "hoje", ["text": "Gás", "amount": .i(100), "due": .i(Datas.dia(loja.hoje)), "month": .s(atual), "done": .b(false), "repeat": .b(false)])
        f = loja.contasLer("faixa()", FaixaContas())
        #expect(f.ini == antes && f.fim == longe)
        #expect(f.atrasados == [antes])
        #expect(recusadas == "[]")
    }

    @Test func casaComprasEAfazeres() {
        loja.adicionarItem("Pão")
        loja.adicionarItem("pao") // mesmo item, não duplica
        #expect(loja.motor.numero("listed(state).length") == 1)
        loja.alternarCarrinho("i-pao")
        #expect(loja.motor.booleano("state.shopping['i-pao'].done"))
        loja.commit("chores", "a1", ["text": "Trocar filtro", "list": "afazeres", "who": "", "date": .s(hoje), "cycle": "w1", "done": false])
        loja.motor.rodar("state.lists.afazeres = {id: 'afazeres', name: 'Afazeres'}")
        loja.alternarAfazer("a1")
        #expect(loja.motor.booleano("state.chores.a1.done"))
        #expect(recusadas == "[]")
    }

    @Test func notasApagarRecuperar() {
        loja.commit("memos", "m1", ["title": "Lista", "body": "- [ ] leite\n- [x] pão", "added": .i(agoraMs())])
        loja.marcarCaixaDaNota("m1", linha: 0)
        #expect(loja.motor.texto("state.memos.m1.body") == "- [x] leite\n- [x] pão")
        loja.fixarNota("m1", true)
        loja.apagarNota("m1")
        #expect(loja.motor.booleano("state.memos.m1.trashed > 0"))
        loja.recuperarNota("m1")
        #expect(!loja.motor.booleano("state.memos.m1.trashed"))
        #expect(recusadas == "[]")
    }

    @Test func vencimentoEfetivoSemAlterarRegra() throws {
        ContasJS.instalar(loja.motor)
        loja.motor.rodar("prumoContas.dia('2027-01-10')")
        loja.commit("bills", "plano", ["text": "Plano", "month": "2027-01", "due": .i(31), "amount": .i(100), "repeat": true, "done": false])
        for (mes, dia) in [("2027-02", 28), ("2028-02", 29), ("2027-04", 30), ("2027-05", 31)] {
            let dados = loja.ler("prumoContas.mes(\(js(mes)))", MesContas())
            let conta = try #require(dados.previstas.first)
            #expect(conta.due == dia)
            #expect(conta.dataTexto.hasPrefix("\(dia) de "))
            #expect(loja.motor.numero("prumoContas.abrir(\(js(conta.id)), false, '\(mes)').due") == 31)
            #expect(loja.motor.texto("prumoContas.exclusao(\(js(conta.id)), false).resumo").hasPrefix(conta.dataTexto))
        }
        #expect(recusadas == "[]")
    }

    @Test func pendenteSemValorEVencidaNoCatalogo() throws {
        ContasJS.instalar(loja.motor)
        loja.motor.rodar("prumoContas.dia('2027-02-11')")
        loja.commit("bills", "luz", ["text": "Luz", "month": "2027-02", "amount": .i(0), "due": .i(5), "done": false, "repeat": true])
        let dados = loja.ler("prumoContas.mes('2027-02')", MesContas())
        #expect(dados.tituloSaldo == "1 pendente")
        #expect(dados.aPagar.first?.atrasada == true)
        let todas: [LinhaConta] = loja.ler("prumoContas.todas('', 'all')", [])
        #expect(todas.first?.quando == "Venceu em: 5 de fevereiro de 2027")
        loja.commit("bills", "luz", ["done": true])
        #expect(loja.ler("prumoContas.mes('2027-02')", MesContas()).tituloSaldo == "Tudo pago")
        #expect(recusadas == "[]")
    }

    @Test func previsaoPorSessaoNaoPodeSerPaga() throws {
        ContasJS.instalar(loja.motor)
        loja.motor.rodar("prumoContas.dia('2027-02-11')")
        loja.commit("bills", "pilates", ["text": "Pilates", "month": "2027-02", "amount": .i(400), "due": .i(5),
                                        "calcMode": "occurrence", "unitAmount": .i(100), "weekdays": "2", "repeat": true, "done": false])
        let dados = loja.ler("prumoContas.mes('2027-03')", MesContas())
        let conta = try #require(dados.previstas.first)
        #expect(!conta.pagavel)
        #expect(!loja.motor.texto("prumoContas.podePagar(\(js(conta.id)))").isEmpty)
        #expect(recusadas == "[]")
    }

    @Test func limparAfazeresRespeitaFiltroEConfirmacao() throws {
        loja.commit("lists", "casa", ["name": "Casa"])
        for i in 0..<26 {
            loja.commit("chores", "c\(i)", ["list": "casa", "text": .s("Item \(i)"), "who": .s(i == 25 ? "outra" : ""), "done": true])
        }
        let ids: [String] = loja.casaLer("casa_groups('casa', 'mine', \(js(loja.euId)), \(js(hoje)), []).done.map(c => c.id)", [])
        #expect(ids.count == 25)
        loja.commit("chores", "c0", ["done": false])
        loja.commit("chores", "c1", ["who": "outra"])
        loja.commit("chores", "nova", ["list": "casa", "text": "Nova", "who": "", "done": true])
        loja.limparConcluidos(ids, lista: "casa", filtro: .mine)
        let restantes: [String] = loja.ler("liveChores(state).map(c => c.id).sort()", [])
        #expect(restantes == ["c0", "c1", "c25", "nova"])
        let desfazer = try #require(loja.aviso?.desfazer)
        desfazer()
        #expect(loja.motor.numero("liveChores(state).length") == 27)
        #expect(recusadas == "[]")
    }

    @Test func excluirSecaoSoComNotasExigeDestino() {
        loja.commit("memos", "nota", ["title": "Nota", "section": "s0"])
        loja.ajustesExcluirSecao("s0", para: nil)
        #expect(loja.secoes.contains { $0.id == "s0" })
        loja.ajustesExcluirSecao("s0", para: "s1")
        #expect(!loja.secoes.contains { $0.id == "s0" })
        #expect(loja.nota("nota")?.section == "s1")
        #expect(recusadas == "[]")
    }

    @Test func desfazerMovimentosRestauraDatasEConclusao() throws {
        let acoes = AcoesListas(loja: loja)
        let amanha = Datas.somar(loja.hoje, dias: 1)
        loja.commit("tasks", "a", ["text": "Agendada", "date": .s(amanha), "section": "s0", "done": true])
        loja.commit("tasks", "b", ["text": "Backlog", "date": "", "section": "s1", "done": false])
        acoes.moverParaHoje(["a", "b"])
        #expect(tarefas(loja.hoje).count == 2)
        let desfazer = try #require(loja.aviso?.desfazer)
        desfazer()
        #expect(tarefas(amanha).first?.done == true)
        #expect(loja.listasTarefa("b")?.date == "")
        acoes.moverParaBacklog("a")
        #expect(loja.listasTarefa("a")?.date == "")
        let restaurar = try #require(loja.aviso?.desfazer)
        restaurar()
        #expect(tarefas(amanha).first?.done == true)
        #expect(recusadas == "[]")
    }

    @Test func detalhesMarcadosFicamNoRascunhoAteSalvar() throws {
        loja.commit("tasks", "t", ["text": "Viagem", "section": "s0", "date": .s(hoje), "done": false])
        loja.commit("details", "t", ["body": "- [ ] Reservar hotel"])
        let c = try #require(loja.contextoTarefa(id: "t", hoje: hoje))
        var rascunho = c.inicial
        rascunho.detalhes = try #require(loja.marcarCaixaDetalhes(rascunho.detalhes, linha: 0))
        #expect(rascunho != c.inicial)
        #expect(loja.contextoTarefa(id: "t", hoje: hoje)?.inicial.detalhes == "- [ ] Reservar hotel")
        loja.commit(loja.salvarTarefaOps(rascunho, c).ops)
        #expect(loja.contextoTarefa(id: "t", hoje: hoje)?.inicial.detalhes == "- [x] Reservar hotel")
        #expect(recusadas == "[]")
    }

    @Test func novidadesEPontoUsamAMesmaSemana() {
        let agora = 1_800_000_000_000
        loja.commit("notes", "antiga", ["title": "Antiga", "edited": .i(agora - 8 * 86_400_000), "editedBy": "ana"])
        #expect(!loja.casaLer("casa_unseen('eu', \(agora))", true))
        for i in 0..<10 {
            loja.commit("notes", "nota\(i)", ["title": "Nova", "edited": .i(agora - i), "editedBy": "ana"])
        }
        #expect(loja.casaLer("casa_unseen('eu', \(agora))", false))
        #expect(loja.casaLer("casa_news('eu', \(agora), 7).length", 0) == 10)
        loja.commit("prefs", "casa", ["seen": .i(agora)])
        #expect(!loja.casaLer("casa_unseen('eu', \(agora))", true))
        #expect(recusadas == "[]")
    }
}
