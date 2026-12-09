import XCTest

/// Com o servidor local de teste rodando (porta 4330, vitor/teste): marcar uma tarefa no Hoje
/// chega ao servidor. Roda à mão: `xcodebuild test -scheme PrumoUI`.
final class HojeUITests: XCTestCase {
    func testMarcarTarefaChegaAoServidor() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-servidor", "http://localhost:4330", "-entrar", "vitor:teste", "-abrir", "prumo://hoje"]
        app.launch()
        let marca = app.buttons["Concluir Ligar para o banco"]
        guard marca.waitForExistence(timeout: 15) else { throw XCTSkip("Sem a tarefa de teste no servidor local") }
        marca.tap()
        XCTAssertTrue(app.buttons["Desmarcar Ligar para o banco"].waitForExistence(timeout: 5))
        // Espera o envio e confere pelo MCP do servidor.
        let pedido = expectation(description: "servidor")
        var feita = false
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
            var req = URLRequest(url: URL(string: "http://localhost:4330/mcp")!)
            req.httpMethod = "POST"
            req.setValue("Bearer tokendeteste-tokendeteste-123", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"tarefas_dia","arguments":{}}}"#.data(using: .utf8)
            URLSession.shared.dataTask(with: req) { d, _, _ in
                let s = String(decoding: d ?? Data(), as: UTF8.self)
                feita = s.range(of: #"Ligar para o banco\\",\\"secao\\":\\"Pessoal\\"[^}]*\\"feita\\":true"#, options: .regularExpression) != nil
                    || s.range(of: #"Ligar para o banco[^}]*feita[^,}]*true"#, options: .regularExpression) != nil
                print("MCP:", s.prefix(600))
                pedido.fulfill()
            }.resume()
        }
        wait(for: [pedido], timeout: 15)
        XCTAssertTrue(feita, "a tarefa não chegou feita ao servidor")
    }
}
