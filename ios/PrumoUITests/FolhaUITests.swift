import XCTest

/// Abre o formulário de uma tarefa e o deixa aberto alguns segundos (para uma captura de tela).
final class FolhaUITests: XCTestCase {
    func testAbrirFormularioDeTarefa() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-servidor", "http://localhost:4330", "-entrar", "vitor:teste", "-abrir", "prumo://hoje"]
        app.launch()
        let linha = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Revisar PR do Botão")).firstMatch
        guard linha.waitForExistence(timeout: 15) else { throw XCTSkip("Sem a tarefa de teste") }
        linha.tap()
        XCTAssertTrue(app.navigationBars["Editar tarefa"].waitForExistence(timeout: 5) || app.staticTexts["Editar tarefa"].waitForExistence(timeout: 2))
        sleep(8)
    }
}
