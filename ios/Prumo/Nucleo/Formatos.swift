import Foundation

// Datas como o app guarda: dia "AAAA-MM-DD" e mês "AAAA-MM", no fuso do aparelho.
// Os textos seguem os do PWA (app.js), para o app dizer as coisas do mesmo jeito.

let SEMANA = ["Domingo", "Segunda", "Terça", "Quarta", "Quinta", "Sexta", "Sábado"]
let SEMANA_INICIAL = ["D", "S", "T", "Q", "Q", "S", "S"]
let MESES = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho", "agosto", "setembro", "outubro", "novembro", "dezembro"]

enum Datas {
    static let calendario: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        c.locale = Locale(identifier: "pt_BR")
        return c
    }()

    static func hoje() -> String { chave(Date()) }

    static func chave(_ d: Date) -> String {
        let c = calendario.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    /// Meio-dia do dia, no fuso do aparelho (como o `T12:00:00` do JS).
    static func data(_ k: String) -> Date {
        let p = k.split(separator: "-").compactMap { Int($0) }
        guard p.count >= 2 else { return Date() }
        return calendario.date(from: DateComponents(year: p[0], month: p[1], day: p.count > 2 ? p[2] : 1, hour: 12)) ?? Date()
    }
    static func somar(_ k: String, dias n: Int) -> String {
        chave(calendario.date(byAdding: .day, value: n, to: data(k))!)
    }
    /// "AAAA-MM" mais n meses.
    static func somarMeses(_ m: String, _ n: Int) -> String {
        String(chave(calendario.date(byAdding: .month, value: n, to: data(m + "-01"))!).prefix(7))
    }
    /// 0 = domingo, como o `getDay()` do JS.
    static func diaDaSemana(_ k: String) -> Int { calendario.component(.weekday, from: data(k)) - 1 }
    static func dia(_ k: String) -> Int { Int(k.suffix(2)) ?? 1 }
    static func mes(_ k: String) -> Int { Int(k.dropFirst(5).prefix(2)) ?? 1 }
    static func ano(_ k: String) -> String { String(k.prefix(4)) }
    /// A segunda-feira da semana do dia.
    static func segunda(_ k: String) -> String { somar(k, dias: -((diaDaSemana(k) + 6) % 7)) }
    static func diasNoMes(_ m: String) -> Int { calendario.range(of: .day, in: .month, for: data(m + "-01"))?.count ?? 30 }
}

func cap(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
func plural(_ n: Int, _ um: String, _ muitos: String) -> String { "\(n) \(n == 1 ? um : muitos)" }

/// "Segunda, 8 de dezembro"
func dataLonga(_ k: String) -> String {
    "\(SEMANA[Datas.diaDaSemana(k)]), \(Datas.dia(k)) de \(MESES[Datas.mes(k) - 1])"
}
/// "qui, 5 de nov"
func diaCurto(_ k: String) -> String {
    "\(SEMANA[Datas.diaDaSemana(k)].prefix(3).lowercased()), \(Datas.dia(k)) de \(MESES[Datas.mes(k) - 1].prefix(3))"
}
/// "Ontem", "Amanhã", "Quinta, 30" (com o mês quando é outro)
func tituloDia(_ k: String, hoje: String = Datas.hoje()) -> String {
    if k == Datas.somar(hoje, dias: -1) { return "Ontem" }
    if k == Datas.somar(hoje, dias: 1) { return "Amanhã" }
    let mesmo = k.prefix(7) == hoje.prefix(7)
    return "\(SEMANA[Datas.diaDaSemana(k)]), \(Datas.dia(k))\(mesmo ? "" : " de \(MESES[Datas.mes(k) - 1])")"
}
/// "de ontem", "de sexta", "de 3 de outubro"
func deDia(_ k: String, hoje: String = Datas.hoje()) -> String {
    if k == Datas.somar(hoje, dias: -1) { return "de ontem" }
    if k >= Datas.somar(hoje, dias: -6) { return "de \(SEMANA[Datas.diaDaSemana(k)].lowercased())" }
    return "de \(Datas.dia(k)) de \(MESES[Datas.mes(k) - 1])"
}
/// "amanhã", "segunda", "5 de novembro"
func proximoDia(_ k: String, hoje: String = Datas.hoje()) -> String {
    if k == Datas.somar(hoje, dias: 1) { return "amanhã" }
    if k <= Datas.somar(hoje, dias: 6) { return SEMANA[Datas.diaDaSemana(k)].lowercased() }
    return "\(Datas.dia(k)) de \(MESES[Datas.mes(k) - 1])"
}
/// "Dezembro", ou "Janeiro de 2027" fora deste ano.
func nomeMes(_ m: String, hoje: String = Datas.hoje()) -> String {
    let nome = cap(MESES[Datas.mes(m) - 1])
    return m.prefix(4) == hoje.prefix(4) ? nome : "\(nome) de \(m.prefix(4))"
}
/// "dezembro", ou "janeiro de 2027"
func rotuloMes(_ m: String, hoje: String = Datas.hoje()) -> String {
    let nome = MESES[Datas.mes(m) - 1]
    return m.prefix(4) == hoje.prefix(4) ? nome : "\(nome) de \(m.prefix(4))"
}

/// Centavos em reais: "R$ 1.234,50"
func dinheiro(_ centavos: Int) -> String {
    let f = NumberFormatter()
    f.numberStyle = .currency
    f.locale = Locale(identifier: "pt_BR")
    return f.string(from: NSNumber(value: Double(centavos) / 100)) ?? "R$ 0,00"
}

/// "09:30" → "9:30"
func horaCurta(_ t: String) -> String { t.hasPrefix("0") ? String(t.dropFirst()) : t }
func minutos(_ t: String) -> Int { (Int(t.prefix(2)) ?? 0) * 60 + (Int(t.dropFirst(3).prefix(2)) ?? 0) }
func hora(_ m: Int) -> String { String(format: "%02d:%02d", m / 60, m % 60) }
/// O fim de algo com horário; sem fim (ou fim antes do início), 30 minutos (model.js: meetingEnd).
func fimDe(time: String, end: String) -> String {
    !end.isEmpty && end > time ? end : hora(min(minutos(time) + 30, 23 * 60 + 59))
}
/// "14:00–15:30" para o que tem fim (e reuniões); só o início para o resto.
func rotuloHora(time: String, end: String, meeting: Bool) -> String {
    guard !time.isEmpty else { return "" }
    return meeting || !end.isEmpty ? "\(horaCurta(time))–\(horaCurta(fimDe(time: time, end: end)))" : horaCurta(time)
}
func rotuloHora(_ t: Tarefa) -> String { rotuloHora(time: t.time, end: t.end, meeting: t.meeting) }

/// Milissegundos desde 1970 (como o `Date.now()` do JS).
func agoraMs() -> Int { Int(Date().timeIntervalSince1970 * 1000) }
func dataDeMs(_ ms: Int) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000) }
