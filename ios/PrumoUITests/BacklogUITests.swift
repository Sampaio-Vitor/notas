import XCTest

/// Com o servidor local de teste (porta 4330, vitor/teste): segurar uma tarefa no Backlog entra
/// direto no modo de seleção com ela marcada, sem abrir a ficha (app.js: pressionar 450 ms).
final class BacklogUITests: XCTestCase {
    func testSegurarSeleciona() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-servidor", "http://localhost:4330", "-entrar", "vitor:teste", "-abrir", "prumo://backlog"]
        app.launch()
        let linha = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Planejar férias'")).firstMatch
        guard linha.waitForExistence(timeout: 15) else { throw XCTSkip("Sem a tarefa de teste no servidor local") }
        linha.press(forDuration: 0.8)
        XCTAssertTrue(app.staticTexts["1 selecionada"].waitForExistence(timeout: 3), "Não entrou na seleção")
        XCTAssertTrue(app.buttons["Mover 1 para hoje"].exists)
        XCTAssertFalse(app.navigationBars["Editar tarefa"].exists, "Abriu a ficha")
        app.buttons["Cancelar"].tap()
        // Um toque comum continua abrindo a ficha.
        sleep(1)
        linha.tap()
        XCTAssertTrue(app.navigationBars["Editar tarefa"].waitForExistence(timeout: 5) || app.staticTexts["Editar tarefa"].waitForExistence(timeout: 2))
    }
}
