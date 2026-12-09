import Foundation
import Observation
import Security

/// O estado do app e a conversa com o servidor, como o app.js do PWA: tudo o que a pessoa
/// faz vira operação na fila, aplicada na hora aqui e enviada em lotes ao
/// `POST /api/operations`. O servidor avisa mudanças pelo `/api/events` (SSE); a cada aviso,
/// e a cada 15 segundos com o app aberto, o app busca o estado e põe a fila por cima.
@Observable
final class Loja {
    @ObservationIgnored let motor = Motor()

    /// Sobe a cada mudança no estado; quem lê pelo `ler` redesenha junto.
    private(set) var revisao = 0
    /// O dia de hoje no aparelho ("AAAA-MM-DD"); muda à meia-noite.
    private(set) var hoje = Datas.hoje()

    private(set) var eu: Pessoa?
    private(set) var pessoas: [Pessoa] = []
    private(set) var online = true
    private(set) var erroSync = ""
    private(set) var precisaEntrar = false
    private(set) var pendentes = 0
    /// Aviso rápido no pé da tela, com Desfazer opcional.
    var aviso: Aviso?

    var servidor: URL {
        didSet { UserDefaults.standard.set(servidor.absoluteString, forKey: "servidor") }
    }
    static let servidorPadrao = URL(string: "https://homeserver.tail19def0.ts.net:8443")!

    @ObservationIgnored private var token: String? { didSet { Chaveiro.gravar(token, conta: "sessao") } }
    /// De quem é o cache local: outra pessoa entrando neste aparelho começa do zero.
    @ObservationIgnored private var dono: String?
    @ObservationIgnored private var sessaoCarregada = false
    @ObservationIgnored private var ocupado = false
    @ObservationIgnored private var deNovo = false
    @ObservationIgnored private var eventos: Task<Void, Never>?
    @ObservationIgnored private var relogio: Timer?
    /// O último `/api/state` aplicado: igual e sem nada enviado, não há o que refazer.
    @ObservationIgnored private var ultimoRemoto: Data?
    @ObservationIgnored private let rede: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        c.timeoutIntervalForRequest = 15
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    init() {
        servidor = UserDefaults.standard.string(forKey: "servidor").flatMap(URL.init(string:)) ?? Loja.servidorPadrao
        token = Chaveiro.ler(conta: "sessao")
        if let dados = try? Data(contentsOf: Loja.arquivo), let texto = String(data: dados, encoding: .utf8) {
            dono = motor.valor("carregar(\(js(texto)))")
        }
        if let cache = UserDefaults.standard.data(forKey: "sessao-cache"),
           let s = try? JSONDecoder().decode(SessaoCache.self, from: cache), s.eu.id == dono {
            eu = s.eu; pessoas = s.pessoas
        }
        precisaEntrar = token == nil
        pendentes = motor.numero("queue.length")
    }

    // MARK: - Leitura

    /// Lê do estado; a view que chama redesenha quando ele muda.
    func ler<T: Decodable>(_ expr: String, _ padrao: T) -> T {
        _ = revisao
        return motor.valor(expr, padrao: padrao)
    }
    func lerTalvez<T: Decodable>(_ expr: String) -> T? {
        _ = revisao
        return motor.valor(expr)
    }
    func lerNumero(_ expr: String) -> Int { _ = revisao; return motor.numero(expr) }
    func lerBool(_ expr: String) -> Bool { _ = revisao; return motor.booleano(expr) }
    func lerTexto(_ expr: String) -> String { _ = revisao; return motor.texto(expr) }

    // MARK: - Escrita

    /// Grava um gesto (um lote só) e manda ao servidor.
    func commit(_ ops: [Op]) {
        guard !ops.isEmpty else { return }
        motor.rodar("registrar(\(js(ops)))")
        mudou()
    }
    func commit(_ collection: String, _ id: String, _ patch: [String: J]) { commit([Op(collection, id, patch)]) }
    /// Grava as operações que uma expressão do model.js devolve, por exemplo
    /// `taskDoneOps(state, state.tasks["x"], true)`. Devolve quantas foram.
    @discardableResult
    func commitJS(_ expr: String) -> Int {
        let n = motor.numero("registrar(\(expr))")
        if n > 0 { mudou() }
        return n
    }

    private func mudou() {
        #if DEBUG
        if motor.booleano("recusadas.length") {
            print("Prumo: operação que o servidor recusaria:", motor.texto("JSON.stringify(recusadas.splice(0))"))
        }
        #endif
        revisao += 1
        pendentes = motor.numero("queue.length")
        salvar()
        Task { await sync() }
    }

    func avisar(_ texto: String, desfazer: (() -> Void)? = nil) {
        aviso = Aviso(texto: texto, desfazer: desfazer)
    }

    // MARK: - Sincronização

    func sync() async {
        if ocupado { deNovo = true; return }
        ocupado = true
        defer { ocupado = false }
        repeat {
            deNovo = false
            await sincronizarUmaVez()
        } while deNovo
    }

    private func sincronizarUmaVez() async {
        guard token != nil else { precisaEntrar = true; return }
        do {
            if !sessaoCarregada {
                let s: SessaoServidor = try await pedirJSON("/api/session")
                // Nunca enviar as alterações pendentes de outra pessoa nesta sessão.
                if let dono, dono != s.me.id { motor.rodar("limpar()") }
                dono = s.me.id; eu = s.me; pessoas = s.users; sessaoCarregada = true
                if let d = try? JSONEncoder().encode(SessaoCache(eu: s.me, pessoas: s.users)) { UserDefaults.standard.set(d, forKey: "sessao-cache") }
                salvar()
            }
            // Busca antes de enviar: um aparelho novo e vazio nunca sobe o estado inicial.
            var remoto = try await pedir("/api/state")
            let enviar = motor.booleano("queue.length")
            while motor.booleano("queue.length") {
                let n = motor.numero("proximoLote().length")
                let corpo = motor.json("(b => b.length > 1 ? b : b[0])(proximoLote())")
                do {
                    _ = try await pedir("/api/operations", corpo: corpo)
                    motor.rodar("tirarLote(\(n))")
                    salvar()
                } catch let e as ErroServidor where e.status == 409 || (e.status == 400 && e.invalido) {
                    // Conflito nas contas, ou alteração que o servidor nunca vai aceitar: sai da fila.
                    if e.invalido {
                        let fora = motor.texto("descartarLote(\(n))")
                        relatar("sync: alteração recusada pelo servidor e descartada: \(fora)")
                    } else {
                        motor.rodar("tirarLote(\(n))")
                    }
                    // Grava e avisa já: se a rede cair antes do estado chegar, o lote não volta.
                    salvar()
                    avisar(e.invalido ? "O servidor recusou uma alteração deste aparelho; ela foi descartada."
                                      : "As contas mudaram em outro aparelho. Esta alteração não foi aplicada; confira e tente novamente.")
                    motor.rodar("rebase(\(js(String(decoding: try await pedir("/api/state"), as: UTF8.self))))")
                    revisao += 1; salvar()
                }
            }
            online = true; erroSync = ""; precisaEntrar = false
            if enviar { remoto = try await pedir("/api/state") }
            else if remoto == ultimoRemoto {
                // Nada mudou dos dois lados (o caso comum a cada 15 s): sem redesenhar nem gravar.
                pendentes = motor.numero("queue.length")
                if eventos == nil { ouvir() }
                return
            }
            // Preserva o que entrou na fila enquanto o pedido estava no ar.
            motor.rodar("rebase(\(js(String(decoding: remoto, as: UTF8.self))))")
            ultimoRemoto = remoto
            revisao += 1
            pendentes = motor.numero("queue.length")
            salvar()
            if eventos == nil { ouvir() }
        } catch let e as ErroServidor {
            if e.status == 401 { precisaEntrar = true; token = nil; parar() }
            online = false; erroSync = e.status == 401 ? "" : e.mensagem
        } catch {
            online = false; erroSync = ""
        }
        pendentes = motor.numero("queue.length")
    }

    /// Avisos do servidor (SSE): cada "changed" é uma mudança neste espaço ou na Casa.
    private func ouvir() {
        eventos?.cancel()
        eventos = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, var req = self.requisicao("/api/events") else { return }
                req.timeoutInterval = 90 // o servidor manda batimento a cada 20 s
                do {
                    let (bytes, resp) = try await self.rede.bytes(for: req)
                    let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
                    // Sessão vencida: o sync descobre, pede o login e para de ouvir.
                    if status == 401 { await self.sync(); return }
                    guard status == 200 else { throw URLError(.badServerResponse) }
                    // "connected" também: ao reconectar, pega o que mudou durante a queda (app.js).
                    for try await linha in bytes.lines where linha.hasPrefix("data:") {
                        await self.sync()
                    }
                } catch {}
                if Task.isCancelled { return }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    /// App aberto: vira o dia se mudou, sincroniza agora e a cada 15 segundos.
    func ativar() {
        guard !precisaEntrar else { return }
        // Vira o dia depois do estado do servidor, como o app.js: com o cache velho, o dia novo
        // sairia sem a repetição ou conta criada ontem em outro aparelho.
        Task { await sync(); conferirDia() }
        if eventos == nil && sessaoCarregada { ouvir() }
        relogio?.invalidate()
        relogio = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.conferirDia()
                Task { await self?.sync() }
            }
        }
    }
    /// App em segundo plano: para de ouvir.
    func parar() {
        eventos?.cancel(); eventos = nil
        relogio?.invalidate(); relogio = nil
    }

    func conferirDia() {
        let agora = Datas.hoje()
        if agora != hoje { hoje = agora }
        // Sem estado desta conta (aparelho novo, ou reinstalado com a sessão no Chaveiro), nada
        // a virar: o servidor já fez o dia.
        guard !precisaEntrar, dono != nil else { return }
        if motor.numero("virarDia(\(js(agora)))") > 0 { mudou() }
    }

    // MARK: - Conta

    func metodosDeEntrada() async throws -> MetodosEntrada {
        try await pedirJSON("/api/login-methods", autenticado: false)
    }

    func entrar(pessoa: String?, senha: String) async throws {
        var corpo: [String: String] = ["password": senha]
        if let pessoa { corpo["user"] = pessoa }
        guard var req = requisicao("/api/login", autenticado: false) else { throw ErroServidor(status: 0, mensagem: "Endereço inválido") }
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(corpo)
        let (dados, resp) = try await rede.data(for: req)
        let http = resp as? HTTPURLResponse
        guard http?.statusCode == 200 else { throw ErroServidor(dados: dados, status: http?.statusCode ?? 0) }
        let cookie = http?.value(forHTTPHeaderField: "Set-Cookie") ?? ""
        guard let r = cookie.range(of: "session=([^;]+)", options: .regularExpression) else {
            throw ErroServidor(status: 0, mensagem: "O servidor não devolveu a sessão.")
        }
        token = String(cookie[r].dropFirst("session=".count))
        if let pessoa { UserDefaults.standard.set(pessoa, forKey: "ultima-pessoa") }
        sessaoCarregada = false
        precisaEntrar = false
        await sync()
        conferirDia()
        ativar()
        AvisosCasa.pedirToken()
    }

    /// Sai: avisa o servidor e limpa o aparelho. Quem chama sincroniza e confirma antes se há
    /// pendências; sem conexão, não espera pelo servidor.
    func sair() async {
        if online {
            await AvisosCasa.esquecer(self)
            if var req = requisicao("/api/logout") { req.httpMethod = "POST"; req.timeoutInterval = 5; _ = try? await rede.data(for: req) }
        }
        parar()
        token = nil; dono = nil; eu = nil; pessoas = []; sessaoCarregada = false
        motor.rodar("limpar()")
        ultimoRemoto = nil
        // Na mesma fila das gravações: uma ainda pendente não recria o arquivo depois.
        Loja.disco.sync { try? FileManager.default.removeItem(at: Loja.arquivo) }
        UserDefaults.standard.removeObject(forKey: "sessao-cache")
        precisaEntrar = true
        revisao += 1
        pendentes = 0
    }

    /// O backup JSON do servidor, num arquivo temporário para compartilhar.
    func exportar() async throws -> URL {
        await sync()
        if pendentes > 0 { throw ErroServidor(status: 0, mensagem: "Ainda há alterações sem enviar. Conecte-se e tente de novo.") }
        let dados = try await pedir("/api/export")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("notas-\(hoje).json")
        try dados.write(to: url)
        return url
    }

    /// Erros do aparelho no log do servidor, como o PWA faz.
    func relatar(_ mensagem: String) {
        guard var req = requisicao("/api/client-log", autenticado: false) else { return }
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONEncoder().encode(["message": "ios: " + mensagem])
        Task { _ = try? await rede.data(for: req) }
    }

    // MARK: - Rede

    private func requisicao(_ caminho: String, autenticado: Bool = true) -> URLRequest? {
        guard let url = URL(string: caminho, relativeTo: servidor) else { return nil }
        var req = URLRequest(url: url)
        req.setValue("Prumo-iOS", forHTTPHeaderField: "User-Agent")
        if autenticado, let token { req.setValue("session=\(token)", forHTTPHeaderField: "Cookie") }
        return req
    }

    /// GET (ou POST com corpo JSON); erro com a mensagem do servidor.
    @discardableResult
    func pedir(_ caminho: String, corpo: Data? = nil, autenticado: Bool = true) async throws -> Data {
        guard var req = requisicao(caminho, autenticado: autenticado) else { throw ErroServidor(status: 0, mensagem: "Endereço inválido") }
        if let corpo {
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = corpo
        }
        let (dados, resp) = try await rede.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw ErroServidor(dados: dados, status: status) }
        return dados
    }
    func pedirJSON<T: Decodable>(_ caminho: String, autenticado: Bool = true) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await pedir(caminho, autenticado: autenticado))
    }

    // MARK: - Disco

    nonisolated static let arquivo: URL = {
        let pasta = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        return pasta.appendingPathComponent("estado.json")
    }()

    /// Gravações em ordem, fora da tela: uma mais velha nunca cobre uma mais nova.
    nonisolated static let disco = DispatchQueue(label: "com.vitorsampaio.prumo.disco", qos: .userInitiated)

    private func salvar() {
        let texto = motor.texto("salvo(\(js(dono)))")
        let dados = Data(texto.utf8)
        Loja.disco.async {
            try? dados.write(to: Loja.arquivo, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }
}

// MARK: - Tipos de apoio

struct Aviso: Identifiable {
    let id = UUID()
    var texto: String
    var desfazer: (() -> Void)?
}

struct ErroServidor: Error, LocalizedError {
    var status: Int
    var mensagem: String
    var invalido = false
    init(status: Int, mensagem: String) { self.status = status; self.mensagem = mensagem }
    init(dados: Data, status: Int) {
        self.status = status
        let corpo = try? JSONSerialization.jsonObject(with: dados) as? [String: Any]
        mensagem = corpo?["error"] as? String ?? "Falha de conexão"
        invalido = corpo?["invalid"] as? Bool ?? false
    }
    var errorDescription: String? { mensagem }
}

struct SessaoServidor: Decodable {
    var `protected`: Bool
    var me: Pessoa
    var users: [Pessoa]
}
private struct SessaoCache: Codable { var eu: Pessoa; var pessoas: [Pessoa] }

struct MetodosEntrada: Decodable {
    var passkey: Bool?
    var users: [Pessoa]?
}

/// O cookie de sessão fica no Chaveiro do aparelho.
enum Chaveiro {
    static let servico = "com.vitorsampaio.prumo"
    static func gravar(_ valor: String?, conta: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: servico, kSecAttrAccount as String: conta]
        SecItemDelete(base as CFDictionary)
        guard let valor else { return }
        var item = base
        item[kSecValueData as String] = Data(valor.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary, nil)
    }
    static func ler(conta: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: servico, kSecAttrAccount as String: conta, kSecReturnData as String: true]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
}
