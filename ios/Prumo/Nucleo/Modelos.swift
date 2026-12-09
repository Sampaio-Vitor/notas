import Foundation

// Os registros do estado, como o servidor os guarda (ver validacao.mjs). Todo campo pode
// faltar em registros antigos, então cada um tem um padrão. Para gravar, use `Op` com o
// patch em `J`; estes tipos são só para ler.

/// Um valor JSON de patch: `["done": true, "text": "Pão", "order": 3]`.
enum J: Codable, Hashable, Sendable, ExpressibleByStringLiteral, ExpressibleByBooleanLiteral, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral {
    case s(String), i(Int), d(Double), b(Bool), null

    init(stringLiteral v: String) { self = .s(v) }
    init(booleanLiteral v: Bool) { self = .b(v) }
    init(integerLiteral v: Int) { self = .i(v) }
    init(floatLiteral v: Double) { self = .d(v) }

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .b(b) }
        else if let i = try? c.decode(Int.self) { self = .i(i) }
        else if let d = try? c.decode(Double.self) { self = .d(d) }
        else { self = .s(try c.decode(String.self)) }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .s(let v): try c.encode(v)
        case .i(let v): try c.encode(v)
        case .d(let v): try c.encode(v)
        case .b(let v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }
}

/// Uma alteração: `Op("tasks", id, ["done": true])`.
struct Op: Encodable, Sendable {
    var collection: String
    var id: String
    var patch: [String: J]
    init(_ collection: String, _ id: String, _ patch: [String: J]) {
        self.collection = collection; self.id = id; self.patch = patch
    }
}

func novoId() -> String { UUID().uuidString.lowercased() }

// MARK: - Leitura tolerante

struct Chave: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
    init(_ s: String) { stringValue = s }
}

extension KeyedDecodingContainer where K == Chave {
    func s(_ k: String, _ p: String = "") -> String { (try? decodeIfPresent(String.self, forKey: Chave(k))) ?? p }
    func b(_ k: String) -> Bool { (try? decodeIfPresent(Bool.self, forKey: Chave(k))) ?? false }
    func i(_ k: String, _ p: Int = 0) -> Int {
        if let v = try? decodeIfPresent(Int.self, forKey: Chave(k)) { return v }
        if let v = try? decodeIfPresent(Double.self, forKey: Chave(k)) { return Int(v) }
        return p
    }
    func oi(_ k: String) -> Int? {
        if let v = try? decodeIfPresent(Int.self, forKey: Chave(k)) { return v }
        if let v = try? decodeIfPresent(Double.self, forKey: Chave(k)) { return Int(v) }
        return nil
    }
    func ob(_ k: String) -> Bool? { try? decodeIfPresent(Bool.self, forKey: Chave(k)) }
}

// MARK: - Pessoas

struct Pessoa: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var color: String
}

// MARK: - Tarefas

struct Secao: Decodable, Identifiable, Hashable {
    var id: String, name: String, order: Int
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Chave.self)
        id = c.s("id"); name = c.s("name"); order = c.i("order")
    }
}

struct Tarefa: Decodable, Identifiable, Hashable {
    var id: String, text: String, section: String, date: String, time: String, end: String
    var done: Bool, `repeat`: String, from: String, meeting: Bool
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Chave.self)
        id = c.s("id"); text = c.s("text"); section = c.s("section"); date = c.s("date")
        time = c.s("time"); end = c.s("end"); done = c.b("done"); `repeat` = c.s("repeat")
        from = c.s("from"); meeting = c.b("meeting")
    }
    /// A tarefa original de uma cópia trazida de outro dia (model.js: origin).
    var origem: String { from.isEmpty ? id : from }
}

struct Passo: Decodable, Identifiable, Hashable {
    var id: String, task: String, text: String, done: Bool, order: Int
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Chave.self)
        id = c.s("id"); task = c.s("task"); text = c.s("text"); done = c.b("done"); order = c.i("order")
    }
}

/// Repetição de tarefa: `days` ("12345") ou `monthDay` > 0; `weeks` > 1 a cada N semanas desde `start`.
struct Repeticao: Decodable, Identifiable, Hashable {
    var id: String, text: String, section: String, time: String, end: String
    var days: String, monthDay: Int, weeks: Int, start: String, meeting: Bool
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Chave.self)
        id = c.s("id"); text = c.s("text"); section = c.s("section"); time = c.s("time"); end = c.s("end")
        days = c.s("days"); monthDay = c.i("monthDay"); weeks = c.i("weeks", 1); start = c.s("start"); meeting = c.b("meeting")
    }
}

/// Detalhes de uma tarefa (Markdown), por dono (model.js: detailsKey).
struct Detalhes: Decodable, Hashable {
    var id: String, body: String, edited: Int, agent: String
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Chave.self)
        id = c.s("id"); body = c.s("body"); edited = c.i("edited"); agent = c.s("agent")
    }
}

// MARK: - Contas

struct Conta: Decodable, Identifiable, Hashable {
    var id: String, text: String, amount: Int, due: Int, `repeat`: Bool, every: Int, month: String
    var done: Bool, skipped: Bool, skipReason: String
    var calcMode: String, unitAmount: Int, weekdays: String, starts: String, excluded: String, lag: Int
    var cardStatus: String
    /// Projeções (ainda não gravadas) e linhas do catálogo.
    var virtual: Bool, recurring: Bool?
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Chave.self)
        id = c.s("id"); text = c.s("text"); amount = c.i("amount"); due = c.i("due")
        `repeat` = c.ob("repeat") ?? true; every = c.i("every", 1); month = c.s("month")
        done = c.b("done"); skipped = c.b("skipped"); skipReason = c.s("skipReason")
        calcMode = c.s("calcMode"); unitAmount = c.i("unitAmount"); weekdays = c.s("weekdays")
        starts = c.s("starts"); excluded = c.s("excluded"); lag = c.i("lag"); cardStatus = c.s("cardStatus")
        virtual = c.b("virtual"); recurring = c.ob("recurring")
    }
}

// MARK: - Casa (compartilhada)

struct ItemCompra: Decodable, Identifiable, Hashable {
    var id: String, text: String, done: Bool, listed: Bool, added: Int, by: String, bought: Int, boughtBy: String
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Chave.self)
        id = c.s("id"); text = c.s("text"); done = c.b("done"); listed = c.ob("listed") ?? true
        added = c.i("added"); by = c.s("by"); bought = c.i("bought"); boughtBy = c.s("boughtBy")
    }
}

struct Lista: Decodable, Identifiable, Hashable {
    var id: String, name: String, order: Int
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Chave.self)
        id = c.s("id"); name = c.s("name"); order = c.i("order")
    }
}

/// Afazer da Casa: `who` ("" = qualquer um), `date` opcional e `cycle` ("", w1, w2, m1, m3, m6, y1).
struct Afazer: Decodable, Identifiable, Hashable {
    var id: String, text: String, list: String, who: String, date: String, cycle: String, next: String
    var done: Bool, added: Int, by: String, doneAt: Int, doneBy: String
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Chave.self)
        id = c.s("id"); text = c.s("text"); list = c.s("list"); who = c.s("who"); date = c.s("date")
        cycle = c.s("cycle"); next = c.s("next"); done = c.b("done"); added = c.i("added"); by = c.s("by")
        doneAt = c.i("doneAt"); doneBy = c.s("doneBy")
    }
}

/// Nota fixa da Casa.
struct NotaFixa: Decodable, Identifiable, Hashable {
    var id: String, title: String, body: String, order: Int, added: Int, by: String, edited: Int, editedBy: String
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Chave.self)
        id = c.s("id"); title = c.s("title"); body = c.s("body"); order = c.i("order"); added = c.i("added")
        by = c.s("by"); edited = c.i("edited"); editedBy = c.s("editedBy")
    }
}

// MARK: - Notas (memos, de cada pessoa)

struct Memo: Decodable, Identifiable, Hashable {
    var id: String, title: String, body: String, section: String, pinned: Bool
    var added: Int, edited: Int, agent: String, seen: Int, trashed: Int, trashedAgent: String
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Chave.self)
        id = c.s("id"); title = c.s("title"); body = c.s("body"); section = c.s("section"); pinned = c.b("pinned")
        added = c.i("added"); edited = c.i("edited"); agent = c.s("agent"); seen = c.i("seen")
        trashed = c.i("trashed"); trashedAgent = c.s("trashedAgent")
    }
}
