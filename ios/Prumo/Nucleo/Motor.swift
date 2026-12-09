import Foundation
import JavaScriptCore

/// As regras do app são as do servidor: o `public/model.js` roda aqui no JavaScriptCore,
/// com o `ponte.js` por cima (estado e fila). A interface pergunta ao motor por expressões
/// JavaScript e recebe JSON, que vira os tipos de `Modelos.swift`.
///
/// Uso: `motor.valor("tasksForDay(state, \(js(data)))") as [Tarefa]`.
/// Os argumentos entram sempre por `js(_:)`, que os escreve como JSON.
final class Motor {
    let ctx: JSContext
    private(set) var erro: String?

    init() {
        ctx = JSContext()!
        ctx.name = "Prumo"
        ctx.exceptionHandler = { [weak self] _, e in
            let msg = e?.toString() ?? "erro"
            self?.erro = msg
            print("JS:", msg)
        }
        let uid: @convention(block) () -> String = { UUID().uuidString.lowercased() }
        ctx.setObject(uid, forKeyedSubscript: "uid" as NSString)
        for (nome, ext) in [("model", "js"), ("ponte", "js")] {
            guard let url = Bundle.main.url(forResource: nome, withExtension: ext),
                  var codigo = try? String(contentsOf: url, encoding: .utf8) else {
                fatalError("Falta \(nome).\(ext) no pacote do app")
            }
            // model.js é um módulo ES; aqui é um script comum, com tudo global.
            codigo = codigo.replacingOccurrences(of: "(?m)^export ", with: "", options: .regularExpression)
            ctx.evaluateScript(codigo, withSourceURL: url)
        }
        #if DEBUG
        // O validate() do servidor, para acusar na hora uma operação que ele recusaria.
        if let url = Bundle.main.url(forResource: "validacao", withExtension: "mjs"),
           var codigo = try? String(contentsOf: url, encoding: .utf8) {
            codigo = codigo.replacingOccurrences(of: "(?m)^import .*$", with: "", options: .regularExpression)
                .replacingOccurrences(of: "(?m)^export ", with: "", options: .regularExpression)
            ctx.evaluateScript("(() => { \(codigo); globalThis.validate = validate; })()", withSourceURL: url)
        }
        #endif
    }

    /// Roda o código e devolve o JSON do resultado (`null` quando não há).
    func json(_ expr: String) -> Data {
        erro = nil
        let v = ctx.evaluateScript("JSON.stringify((() => (\(expr)))()) ?? 'null'")
        return (v?.toString() ?? "null").data(using: .utf8)!
    }

    /// O resultado decodificado; em caso de erro, o padrão.
    func valor<T: Decodable>(_ expr: String, padrao: T) -> T {
        let dados = json(expr)
        do { return try JSONDecoder().decode(T.self, from: dados) } catch {
            print("Motor: não decodificou \(T.self) de \(expr.prefix(120)): \(error)")
            return padrao
        }
    }
    func valor<T: Decodable>(_ expr: String) -> T? {
        let dados = json(expr)
        return try? JSONDecoder().decode(T.self, from: dados)
    }

    /// Roda sem esperar resultado.
    @discardableResult
    func rodar(_ codigo: String) -> JSValue? { erro = nil; return ctx.evaluateScript(codigo) }

    func texto(_ expr: String) -> String { ctx.evaluateScript("String(\(expr))")?.toString() ?? "" }
    func numero(_ expr: String) -> Int { Int(ctx.evaluateScript("Number(\(expr))")?.toInt32() ?? 0) }
    func booleano(_ expr: String) -> Bool { ctx.evaluateScript("!!(\(expr))")?.toBool() ?? false }
}

/// Um valor como literal JavaScript (JSON), para montar expressões com segurança.
func js<T: Encodable>(_ v: T) -> String {
    let enc = JSONEncoder()
    enc.outputFormatting = [.withoutEscapingSlashes]
    guard let d = try? enc.encode(v), let s = String(data: d, encoding: .utf8) else { return "null" }
    return s
}
