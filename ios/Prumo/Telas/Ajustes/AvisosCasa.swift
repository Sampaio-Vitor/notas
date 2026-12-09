import SwiftUI
import UIKit
import UserNotifications

/// Avisos da Casa pelo APNs (servidor: apns.mjs): o que outra pessoa põe nas Compras e os
/// afazeres para você. Diferente dos lembretes de reunião, que o próprio aparelho agenda, estes
/// vêm do servidor, que precisa do token deste aparelho. O interruptor fica em Ajustes, por
/// aparelho; o token é mandado de novo a cada abertura (o iOS pode trocá-lo) e ao entrar.
enum AvisosCasa {
    static let chave = "avisos-casa"
    private static let chaveToken = "apns-token"

    static var ligados: Bool { UserDefaults.standard.bool(forKey: chave) }

    /// Build do Xcode fala com o sandbox; TestFlight e App Store, com a produção.
    static var ambiente: String {
        #if DEBUG
        "sandbox"
        #else
        "production"
        #endif
    }

    /// Pede ao iOS o token (o AppDelegado recebe e chama `registrar`).
    static func pedirToken() {
        guard ligados else { return }
        UIApplication.shared.registerForRemoteNotifications()
    }

    static func registrar(_ token: Data, loja: Loja) async {
        let hex = token.map { String(format: "%02x", $0) }.joined()
        UserDefaults.standard.set(hex, forKey: chaveToken)
        guard ligados, !loja.precisaEntrar,
              let corpo = try? JSONEncoder().encode(["token": hex, "env": ambiente]) else { return }
        do { try await loja.pedir("/api/push/apns", corpo: corpo) } catch { loja.relatar("apns: \(error.localizedDescription)") }
    }

    /// Desliga: o servidor esquece este aparelho. Também ao sair da conta.
    static func esquecer(_ loja: Loja) async {
        guard let hex = UserDefaults.standard.string(forKey: chaveToken),
              let corpo = try? JSONEncoder().encode(["token": hex]) else { return }
        _ = try? await loja.pedir("/api/push/apns/remove", corpo: corpo)
    }

    /// O link que o servidor põe na notificação (`/?aba=compras&lista=x`, o do PWA) como rota do app.
    static func rota(_ caminho: String) -> URL? {
        guard let c = URLComponents(string: caminho) else { return nil }
        let q = Dictionary((c.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        let aba = q["aba"] ?? "hoje"
        // As reuniões ficam no Hoje do app, mesmo com a Agenda ligada no PWA.
        let alvo = aba == "reunioes" ? "hoje" : aba
        if let lista = q["lista"], !lista.isEmpty { return URL(string: "prumo://\(alvo)/\(lista)") }
        return URL(string: "prumo://\(alvo)")
    }
}

/// Recebe o token do APNs, que só chega por um UIApplicationDelegate.
final class AppDelegado: NSObject, UIApplicationDelegate {
    /// Ligada pelo PrumoApp quando a Loja existe.
    var loja: Loja? { didSet { if let loja, let t = pendente { pendente = nil; Task { await AvisosCasa.registrar(t, loja: loja) } } } }
    private var pendente: Data?

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        if let loja { Task { await AvisosCasa.registrar(deviceToken, loja: loja) } } else { pendente = deviceToken }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        loja?.relatar("apns: registro falhou: \(error.localizedDescription)")
    }
}
