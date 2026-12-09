import SwiftUI
import UserNotifications

@main
struct PrumoApp: App {
    @State private var loja = Loja()
    @State private var rotas = Rotas()
    @Environment(\.scenePhase) private var fase
    @UIApplicationDelegateAdaptor(AppDelegado.self) private var appDelegado

    // Toques nas notificações (lembretes de reunião) abrem a aba certa; o delegado entra antes
    // do app terminar de abrir para pegar o toque que o abriu.
    init() { UNUserNotificationCenter.current().delegate = AvisosDelegado.shared }

    var body: some Scene {
        WindowGroup {
            Raiz()
                .environment(loja)
                .environment(rotas)
                .tint(.amarelo)
                .preferredColorScheme(.dark)
                .onOpenURL { rotas.abrir($0) }
                .task { AvisosDelegado.shared.abrir = { [rotas] url in rotas.ajustesAberto = false; rotas.abrir(url) } }
                .task { appDelegado.loja = loja; AvisosCasa.pedirToken() }
                #if DEBUG
                .task { await depurar() }
                #endif
        }
        .onChange(of: fase) { _, nova in
            if nova == .active { loja.ativar() } else if nova == .background { loja.parar() }
        }
    }
}

#if DEBUG
extension PrumoApp {
    /// Só em depuração, no simulador:
    /// `-servidor http://localhost:4330 -entrar vitor:teste -abrir prumo://notas`.
    func depurar() async {
        let d = UserDefaults.standard
        if let e = d.string(forKey: "entrar"), loja.precisaEntrar {
            let p = e.split(separator: ":", maxSplits: 1).map(String.init)
            try? await loja.entrar(pessoa: p.first, senha: p.count > 1 ? p[1] : "")
        }
        if let a = d.string(forKey: "abrir"), let url = URL(string: a) { rotas.abrir(url) }
    }
}
#endif
