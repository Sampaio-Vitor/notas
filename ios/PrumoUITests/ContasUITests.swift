import XCTest

/// Com o servidor local de teste (porta 4330, vitor/teste) e alguma conta que se repete: a faixa
/// de meses troca o mês, "Este mês" volta, Agendadas abre o mês tocado e Ajustes → Todas as
/// contas lista o cadastro com busca. Roda à mão: `xcodebuild test -scheme PrumoUI`.
@MainActor
final class ContasUITests: XCTestCase {
    private let calendario = Calendar(identifier: .gregorian)
    private let meses = ["Janeiro", "Fevereiro", "Março", "Abril", "Maio", "Junho", "Julho", "Agosto", "Setembro", "Outubro", "Novembro", "Dezembro"]

    /// Como o app escreve o mês daqui a `n` meses: "Dezembro", ou "Janeiro de 2027" fora deste ano.
    private func nomeMes(_ n: Int) -> String {
        let hoje = Date(), d = calendario.date(byAdding: .month, value: n, to: hoje)!
        let c = calendario.dateComponents([.year, .month], from: d)
        let nome = meses[c.month! - 1]
        return c.year == calendario.component(.year, from: hoje) ? nome : "\(nome) de \(c.year!)"
    }

    private func foto(_ nome: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = nome
        a.lifetime = .keepAlways
        add(a)
    }

    func testFaixaDeMesesAgendadasETodasAsContas() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-servidor", "http://localhost:4330", "-entrar", "vitor:teste", "-abrir", "prumo://contas"]
        app.launch()

        // A faixa abre no mês de hoje.
        let atual = app.buttons[nomeMes(0)]
        guard atual.waitForExistence(timeout: 15) else { throw XCTSkip("Sem o servidor local de teste") }
        XCTAssertTrue(atual.isSelected)
        XCTAssertFalse(app.buttons["Este mês"].exists)
        foto("1-mes-atual")

        // Um toque no mês seguinte troca o mês; "Este mês" volta.
        app.buttons[nomeMes(1)].tap()
        XCTAssertTrue(app.navigationBars[nomeMes(1)].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons[nomeMes(1)].isSelected)
        foto("2-proximo-mes")
        app.buttons["Este mês"].tap()
        XCTAssertTrue(app.navigationBars[nomeMes(0)].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons[nomeMes(0)].isSelected)
        XCTAssertFalse(app.buttons["Este mês"].exists)

        // Agendadas: tocar num mês abre ele na visão Mês, com o mês marcado na faixa.
        app.buttons["Agendadas"].tap()
        let linha = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", nomeMes(3))).firstMatch
        if linha.waitForExistence(timeout: 5) {
            foto("3-agendadas")
            linha.tap()
            XCTAssertTrue(app.navigationBars[nomeMes(3)].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons[nomeMes(3)].isSelected)
            foto("4-mes-pela-agendadas")
        }

        // Ajustes → Todas as contas, com busca.
        app.tabBars.buttons["Hoje"].tap()
        app.buttons.matching(NSPredicate(format: "label == 'Ajustes' OR label ENDSWITH 'Abrir Ajustes'")).firstMatch.tap()
        let todas = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Todas as contas'")).firstMatch
        XCTAssertTrue(todas.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Contas recorrentes'")).firstMatch.exists)
        foto("5-ajustes")
        todas.tap()
        XCTAssertTrue(app.navigationBars["Todas as contas"].waitForExistence(timeout: 5))
        foto("6-todas-as-contas")
        let busca = app.searchFields["Buscar conta"]
        XCTAssertTrue(busca.waitForExistence(timeout: 5))
        busca.tap()
        busca.typeText("nenhuma conta tem este nome")
        XCTAssertTrue(app.staticTexts["Nenhuma conta encontrada."].waitForExistence(timeout: 5))
    }

    func testValorObrigatorioECancelamentoDaEdicao() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-servidor", "http://localhost:4330", "-entrar", "vitor:teste",
                               "-notificacoes-perguntadas", "YES", "-abrir", "prumo://contas"]
        app.launch()
        guard app.buttons["Agendadas"].waitForExistence(timeout: 15) else { throw XCTSkip("Sem servidor de teste local") }
        app.buttons["Agendadas"].tap()
        app.buttons["Adicionar conta"].tap()
        let nome = app.textFields["Nome da conta"]
        XCTAssertTrue(nome.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Salvar"].isEnabled)
        nome.tap()
        nome.typeText("Energia")
        app.buttons["Salvar"].tap()
        let erro = app.staticTexts["Informe o valor em reais, por exemplo 119,90."]
        XCTAssertTrue(erro.waitForExistence(timeout: 5))
        XCTAssertTrue(erro.isHittable)
        app.buttons["Cancelar"].tap()
        app.buttons["Descartar alterações"].tap()
        XCTAssertTrue(app.buttons["Adicionar conta"].waitForExistence(timeout: 5))
        app.buttons["Todas as contas"].tap()
        XCTAssertTrue(app.searchFields["Buscar conta"].waitForExistence(timeout: 5))
    }
}
