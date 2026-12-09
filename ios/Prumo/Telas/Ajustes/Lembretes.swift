import Foundation
import UserNotifications

/// Lembretes de reunião deste aparelho, como o `meetingReminders` do servidor (push.mjs):
/// 10 e 5 minutos antes de cada tarefa marcada como Reunião, inclusive as ocorrências previstas
/// das repetições (model.js: tasksForDay). O app nativo não recebe o Web Push do servidor, então
/// os avisos são notificações locais, agendadas para os próximos dias e refeitas a cada mudança
/// no estado (Raiz: `.task(id:)`).
enum Lembretes {
    /// O interruptor em Ajustes (por aparelho, como o Web Push do PWA).
    static let chave = "lembretes-reuniao"
    static let antecedencias = [10, 5]
    /// Quantos dias à frente; o iOS guarda no máximo 64 notificações pendentes por app.
    static let dias = 14
    static let limite = 60
    static let prefixo = "reuniao|"

    static var ligados: Bool { UserDefaults.standard.bool(forKey: chave) }

    /// Ao entrar pela primeira vez neste aparelho, o app pede para notificar e, se a pessoa
    /// permitir, já liga os lembretes de reunião e os avisos da Casa (os dois continuam nos
    /// Ajustes). Sem isso, nenhum dos dois chegava até alguém achar os interruptores.
    static func primeiraVez(_ loja: Loja) async {
        let d = UserDefaults.standard, perguntado = "notificacoes-perguntadas"
        guard !d.bool(forKey: perguntado) else { return }
        d.set(true, forKey: perguntado)
        // Quem já mexeu nos interruptores decidiu: não muda nada.
        guard d.object(forKey: chave) == nil, d.object(forKey: AvisosCasa.chave) == nil else { return }
        guard await pedirPermissao() else { return }
        d.set(true, forKey: chave)
        d.set(true, forKey: AvisosCasa.chave)
        AvisosCasa.pedirToken()
        await agendar(loja)
    }

    private struct Reuniao: Decodable { var date: String, id: String, time: String, end: String, text: String }
    private struct Pauta: Decodable { var aba: String, list: [Reuniao] }

    /// Pede permissão ao ligar. Devolve se ficou permitido.
    static func pedirPermissao() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func permitido() async -> Bool {
        let s = await UNUserNotificationCenter.current().notificationSettings()
        return [.authorized, .provisional, .ephemeral].contains(s.authorizationStatus)
    }
    static func bloqueado() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    /// Acerta as notificações pendentes com as reuniões dos próximos dias: tira as que não valem
    /// mais (reunião apagada, concluída, mudada de hora) e põe as que faltam.
    /// Só a chamada mais recente segue depois de cada espera: uma antiga, retomada depois de a
    /// pessoa desligar os lembretes ou sair, não agenda de novo o que a nova tirou.
    private static var geracao = 0

    static func agendar(_ loja: Loja) async {
        geracao += 1
        let minha = geracao
        let centro = UNUserNotificationCenter.current()
        var desejados: [String: UNNotificationRequest] = [:]
        if ligados, loja.eu != nil, await permitido() {
            guard minha == geracao else { return }
            for p in pedidos(loja) { desejados[p.identifier] = p }
        }
        let pendentes = await centro.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefixo) }
        guard minha == geracao else { return }
        let sobrando = pendentes.filter { desejados[$0] == nil }
        if !sobrando.isEmpty { centro.removePendingNotificationRequests(withIdentifiers: sobrando) }
        let ja = Set(pendentes)
        for (id, pedido) in desejados where !ja.contains(id) {
            guard minha == geracao else { return }
            try? await centro.add(pedido)
        }
    }

    /// Os avisos dos próximos dias, os mais próximos primeiro.
    static func pedidos(_ loja: Loja) -> [UNNotificationRequest] {
        let datas = (0..<dias).map { Datas.somar(loja.hoje, dias: $0) }
        let expr = """
        (() => { const list = []; for (const date of \(js(datas))) for (const t of tasksForDay(state, date)) \
        if (t.meeting && /^\\d\\d:\\d\\d$/.test(t.time || '') && !t.done) list.push({date, id: t.id, time: t.time, end: meetingEnd(t), text: t.text || ''}); \
        return {aba: tabPrefs(state).reunioes ? 'agenda' : 'hoje', list}; })()
        """
        guard let pauta: Pauta = loja.motor.valor(expr) else { return [] }
        let agora = Date()
        var saida: [(Date, UNNotificationRequest)] = []
        for r in pauta.list {
            let p = r.date.split(separator: "-").compactMap { Int($0) }
            guard p.count == 3,
                  let inicio = Datas.calendario.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: minutos(r.time) / 60, minute: minutos(r.time) % 60))
            else { continue }
            for lead in antecedencias {
                let quando = inicio.addingTimeInterval(Double(-lead * 60))
                guard quando > agora else { continue }
                let c = UNMutableNotificationContent()
                c.title = r.text.count > 120 ? String(r.text.prefix(119)) + "…" : r.text
                c.body = "Começa em \(lead) min · \(r.time)–\(r.end)"
                c.sound = .default
                c.threadIdentifier = "reunioes"
                c.userInfo = ["abrir": "prumo://\(pauta.aba)"]
                let comp = Datas.calendario.dateComponents([.year, .month, .day, .hour, .minute], from: quando)
                let id = [prefixo + r.date, r.id, r.time, r.end, String(lead), pauta.aba, r.text].joined(separator: "|")
                saida.append((quando, UNNotificationRequest(identifier: id, content: c, trigger: UNCalendarNotificationTrigger(dateMatching: comp, repeats: false))))
            }
        }
        return saida.sorted { $0.0 < $1.0 }.prefix(limite).map(\.1)
    }
}

/// Recebe os toques nas notificações e mostra os avisos com o app aberto. O PrumoApp o põe
/// como delegado no início (antes do app terminar de abrir, para pegar o toque que o abriu) e
/// liga `abrir` às rotas; o toque que chega antes disso espera.
final class AvisosDelegado: NSObject, UNUserNotificationCenterDelegate {
    static let shared = AvisosDelegado()

    var abrir: ((URL) -> Void)? {
        didSet { if let abrir, let url = pendente { pendente = nil; abrir(url) } }
    }
    private var pendente: URL?

    func receber(_ url: URL) {
        if let abrir { abrir(url) } else { pendente = url }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        // Local (lembrete de reunião): `abrir`, já uma rota do app. Do servidor (Casa): `url`, a do PWA.
        let abrir = info["abrir"] as? String, caminho = info["url"] as? String
        await MainActor.run {
            guard let url = abrir.flatMap(URL.init(string:)) ?? caminho.flatMap(AvisosCasa.rota) else { return }
            AvisosDelegado.shared.receber(url)
        }
    }
}
