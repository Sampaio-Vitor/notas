import XCTest

/// Com o servidor local de teste (porta 4330, vitor/teste, token MCP de teste): arrastar uma
/// tarefa entre seções ou para outro dia. Soltar fora dos destinos só tira a faixa.
/// Roda à mão no iPhone 17 Pro (a faixa só existe durante o arraste, então o ponto de soltar
/// é uma posição fixa da tela): `xcodebuild test -scheme PrumoUI`.
@MainActor
final class ArrastarUITests: XCTestCase {
    /// Usa um dia livre para as seções terem as mesmas posições a cada execução.
    private func abrirDiaComDuasSecoes(passos: Bool = false) throws -> (XCUIApplication, String) {
        continueAfterFailure = false
        var dia = ""
        for i in 7...60 {
            let data = chave(Date().addingTimeInterval(86400 * Double(i)))
            guard let resposta = mcp("tarefas_dia", #"{"data":"\#(data)"}"#) else {
                throw XCTSkip("Sem o servidor local de teste")
            }
            if resposta.contains(#""secoes":[]"#) { dia = data; break }
        }
        XCTAssertFalse(dia.isEmpty)
        _ = mcp("tarefa_criar", #"{"texto":"Trocar de seção","quando":"\#(dia)","secao":"Pessoal"}"#)
        let lista = passos ? #"["Primeiro passo","Segundo passo","Terceiro passo"]"# : "[]"
        _ = mcp("tarefa_criar", #"{"texto":"Outra tarefa","quando":"\#(dia)","secao":"Trabalho","horario":"09:00","passos":\#(lista)}"#)
        let app = XCUIApplication()
        app.launchArguments = ["-servidor", "http://localhost:4330", "-entrar", "vitor:teste",
                               "-notificacoes-perguntadas", "YES", "-abrir", "prumo://hoje/\(dia)"]
        app.launch()
        XCTAssertTrue(app.buttons["Trocar de seção"].waitForExistence(timeout: 15))
        return (app, dia)
    }

    func testArrastarParaOutraSecaoEmHoje() throws {
        let (app, dia) = try abrirDiaComDuasSecoes(passos: true)
        app.buttons["Mostrar passos, 0 de 3 feitos"].tap()
        let centro = CGVector(dx: 0.5, dy: 0.5)
        let alvo = app.staticTexts["Terceiro passo"].coordinate(withNormalizedOffset: centro)
        app.buttons["Trocar de seção"].coordinate(withNormalizedOffset: centro)
            .press(forDuration: 0.6, thenDragTo: alvo, withVelocity: .default, thenHoldForDuration: 1)
        XCTAssertTrue(app.staticTexts["Movida para Trabalho."].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["Pessoal"].exists)
        let gravada = mcp("tarefas_dia", #"{"data":"\#(dia)"}"#)
        XCTAssertTrue(gravada?.contains(#""texto":"Trocar de seção","secao":"Trabalho""#) == true)
    }

    func testArrastarEntreSecoesNoCalendario() throws {
        let (app, _) = try abrirDiaComDuasSecoes()
        let tarefa = app.buttons["Trocar de seção"]
        app.buttons["Calendário"].tap()
        XCTAssertTrue(app.buttons["Próximos dias"].waitForExistence(timeout: 5))
        let outra = app.buttons["Outra tarefa"]
        let centro = CGVector(dx: 0.5, dy: 0.5)
        let origem = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: tarefa.frame.midX, dy: tarefa.frame.midY))
        // A própria linha recebe a tarefa, longe do cabeçalho.
        tarefa.coordinate(withNormalizedOffset: centro)
            .press(forDuration: 0.6, thenDragTo: outra.coordinate(withNormalizedOffset: centro), withVelocity: .default, thenHoldForDuration: 1)
        XCTAssertTrue(app.staticTexts["Movida para Trabalho."].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["Pessoal"].exists)
        // Pessoal só reaparece durante o arraste, no lugar em que estava antes.
        tarefa.coordinate(withNormalizedOffset: centro)
            .press(forDuration: 0.6, thenDragTo: origem, withVelocity: .default, thenHoldForDuration: 1)
        XCTAssertTrue(app.staticTexts["Movida para Pessoal."].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["Pessoal"].exists)
        app.buttons["Desfazer"].tap()
        XCTAssertTrue(app.staticTexts["Pessoal"].waitForNonExistence(timeout: 3))
    }

    func testArrastarParaOutroDia() throws {
        let nome = "Arrastar \(Int(Date().timeIntervalSince1970) % 100000)"
        guard mcp("tarefa_criar", #"{"texto":"\#(nome)","quando":"hoje","secao":"Pessoal"}"#) != nil else {
            throw XCTSkip("Sem o servidor local de teste")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-servidor", "http://localhost:4330", "-entrar", "vitor:teste", "-abrir", "prumo://hoje"]
        app.launch()
        let linha = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", nome)).firstMatch
        XCTAssertTrue(app.staticTexts["Pessoal"].waitForExistence(timeout: 15))
        Self.trazerAoMeio(linha, app)
        XCTAssertTrue(linha.exists)

        // Amanhã é sempre a segunda coluna da faixa, que aparece no topo ao começar o arraste.
        let alvo = Self.naFaixa(1, app)
        linha.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.6, thenDragTo: alvo, withVelocity: .default, thenHoldForDuration: 1)

        let saiu = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: linha)
        XCTAssertEqual(XCTWaiter.wait(for: [saiu], timeout: 5), .completed, "A tarefa continua em hoje")
        XCTAssertTrue(app.staticTexts["Movida para amanhã."].waitForExistence(timeout: 3))
        sleep(3) // o envio ao servidor
        let dia = mcp("tarefas_dia", #"{"data":"\#(chave(Date().addingTimeInterval(86400)))"}"#) ?? ""
        XCTAssertTrue(dia.contains(nome), "O servidor não tem a tarefa amanhã")
    }

    /// Soltar no meio da lista, fora de um dia ou seção: nada muda e a faixa some.
    func testSoltarForaTiraAFaixa() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-servidor", "http://localhost:4330", "-entrar", "vitor:teste", "-abrir", "prumo://hoje"]
        app.launch()
        let linha = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Comprar presente'")).firstMatch
        guard linha.waitForExistence(timeout: 15) else { throw XCTSkip("Sem a tarefa de teste no servidor local") }
        Self.trazerAoMeio(linha, app)
        let amanha = app.buttons[Self.dataLonga(Date().addingTimeInterval(86400))]
        XCTAssertFalse(amanha.exists, "A faixa já estava na tela")
        linha.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.6, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62)), withVelocity: .default, thenHoldForDuration: 0.5)
        let sumiu = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: amanha)
        XCTAssertEqual(XCTWaiter.wait(for: [sumiu], timeout: 3), .completed, "A faixa ficou na tela")
        XCTAssertTrue(linha.exists, "A tarefa saiu de hoje")
    }

    /// Segurar sem mover abre o menu de contexto: a faixa não aparece (antes ela ficava presa).
    func testSegurarNaoMostraAFaixa() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-servidor", "http://localhost:4330", "-entrar", "vitor:teste", "-abrir", "prumo://hoje"]
        app.launch()
        let linha = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Comprar presente'")).firstMatch
        guard linha.waitForExistence(timeout: 15) else { throw XCTSkip("Sem a tarefa de teste no servidor local") }
        Self.trazerAoMeio(linha, app)
        linha.press(forDuration: 1.5)
        XCTAssertTrue(app.buttons["Mover para data"].waitForExistence(timeout: 3), "O menu não abriu")
        XCTAssertFalse(app.buttons[Self.dataLonga(Date().addingTimeInterval(86400))].exists, "A faixa apareceu com o menu")
    }

    /// Rola a lista até a linha ficar no meio da tela, longe do botão "Nova tarefa" e da barra de abas.
    static func trazerAoMeio(_ linha: XCUIElement, _ app: XCUIApplication) {
        for _ in 0..<12 where !linha.exists || linha.frame.midY > app.frame.height * 0.6 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
        }
    }

    /// O meio da coluna `i` da faixa (0 = hoje): ela entra logo abaixo da barra de navegação,
    /// com 7 colunas iguais na largura e 12 pt de margem de cada lado.
    static func naFaixa(_ i: Int, _ app: XCUIApplication) -> XCUICoordinate {
        let largura = app.frame.width
        let x = 12 + (Double(i) + 0.5) * (largura - 24) / 7
        let y = app.navigationBars.firstMatch.frame.maxY + 30
        return app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }

    /// Como `dataLonga` do app ("Quinta, 10 de dezembro"), o rótulo de acessibilidade de cada dia.
    static func dataLonga(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "pt_BR"); f.dateFormat = "EEEE, d 'de' MMMM"
        let s = f.string(from: d).replacingOccurrences(of: "-feira", with: "")
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    private func chave(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: d)
    }

    private func mcp(_ ferramenta: String, _ argumentos: String) -> String? {
        var req = URLRequest(url: URL(string: "http://localhost:4330/mcp")!)
        req.httpMethod = "POST"
        req.setValue("Bearer tokendeteste-tokendeteste-123", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"\#(ferramenta)","arguments":\#(argumentos)}}"#.utf8)
        let pronto = DispatchSemaphore(value: 0)
        var resposta: String?
        URLSession.shared.dataTask(with: req) { d, r, _ in
            if (r as? HTTPURLResponse)?.statusCode == 200, let d { resposta = String(decoding: d, as: UTF8.self) }
            pronto.signal()
        }.resume()
        _ = pronto.wait(timeout: .now() + 5)
        return resposta
    }
}
