import XCTest

/// Com o servidor local de teste (porta 4330, vitor/teste, token MCP de teste): arrastar uma
/// tarefa em Hoje mostra a semana no topo, e soltar no dia seguinte a leva para lá.
/// Roda à mão no iPhone 17 Pro (a faixa só existe durante o arraste, então o ponto de soltar
/// é uma posição fixa da tela): `xcodebuild test -scheme PrumoUI`.
final class ArrastarUITests: XCTestCase {
    func testArrastarParaOutroDia() throws {
        // No domingo, amanhã já é a semana seguinte, fora da faixa.
        if Calendar.current.component(.weekday, from: Date()) == 1 { throw XCTSkip("Domingo") }
        let nome = "Arrastar \(Int(Date().timeIntervalSince1970) % 100000)"
        guard mcp("tarefa_criar", #"{"texto":"\#(nome)","quando":"hoje","secao":"Pessoal"}"#) != nil else {
            throw XCTSkip("Sem o servidor local de teste")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-servidor", "http://localhost:4330", "-entrar", "vitor:teste", "-abrir", "prumo://hoje"]
        app.launch()
        let linha = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", nome)).firstMatch
        XCTAssertTrue(linha.waitForExistence(timeout: 15))

        // O dia seguinte na faixa da semana, que aparece no topo ao começar o arraste.
        let amanha = Calendar.current.component(.weekday, from: Date().addingTimeInterval(86400)) // 1 = domingo
        let coluna = Double((amanha + 5) % 7) // segunda = 0
        let alvo = app.coordinate(withNormalizedOffset: CGVector(dx: 0.15 + coluna * 0.117, dy: 0.26))
        linha.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 1.2, thenDragTo: alvo, withVelocity: .slow, thenHoldForDuration: 1)

        let saiu = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: linha)
        XCTAssertEqual(XCTWaiter.wait(for: [saiu], timeout: 5), .completed, "A tarefa continua em hoje")
        XCTAssertTrue(app.staticTexts["Movida para amanhã."].waitForExistence(timeout: 3))
        sleep(3) // o envio ao servidor
        let dia = mcp("tarefas_dia", #"{"data":"\#(chave(Date().addingTimeInterval(86400)))"}"#) ?? ""
        XCTAssertTrue(dia.contains(nome), "O servidor não tem a tarefa amanhã")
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
