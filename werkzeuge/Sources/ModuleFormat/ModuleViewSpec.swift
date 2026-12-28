import Foundation

/// Was `ansicht.json` beschreibt: je Seite die Zeilenfelder und Bausteine (Monatswahl, Summe, Gruppe, Detail, Hinweis), in einer Übersicht
/// Kennzahlen und Diagramme. Eine Liste darf auf mehreren Seiten vorkommen; dann braucht jede Seite einen eigenen Titel.
/// Die Ansicht beschreibt nur, gerechnet und gezeichnet wird in odAI. Unbekanntes wird abgelehnt statt übergangen: Sonst sähe ein Modul
/// auf einer älteren Version anders aus, als es geprüft wurde. Neue Bausteine bekommen einen neuen Wert für `art`.
public struct ModuleViewSpec: Sendable, Equatable {
    public static let currentFormat = 1
    static let maxLists = 8, maxFields = 8, maxBlocks = 12, maxText = 300

    /// Text aus dem Paket: eine Zeichenkette oder `{"de": …, "en": …}`.
    public struct Label: Sendable, Equatable {
        public var de: String
        public var en: String?
        public init(_ de: String, en: String? = nil) { (self.de, self.en) = (de, en) }
        public func text(german: Bool) -> String { german ? de : en ?? de }
    }

    /// Felder, die eine Ansicht zeigen darf. Alle Module haben die ersten drei, die übrigen liefert eine Datenquelle.
    public enum Field: String, Sendable, CaseIterable {
        case titel, faellig, erledigt
        case datum, wertstellung, betrag, waehrung, empfaenger, zweck, buchungstext, konto, kategorie, regelmaessig, bisher

        public enum Kind: Sendable { case text, date, amount, flag }
        public var kind: Kind {
            switch self {
            case .faellig, .datum, .wertstellung: .date
            case .betrag: .amount
            case .erledigt, .regelmaessig: .flag
            default: .text
            }
        }

        /// Felder, die es mit diesen Datenquellen gibt.
        public static func available(_ sources: Set<ModuleDataSource>) -> Set<Field> {
            let common: Set<Field> = [.titel, .faellig, .erledigt]
            return sources.contains(.bankStatement) ? Set(allCases) : common
        }
    }

    /// Welche Beträge zählen.
    public enum Sign: String, Sendable, CaseIterable { case alle, plus, minus }

    public enum Block: Sendable, Equatable {
        /// Zeigt einen Monat und lässt ihn wählen.
        case month(Field)
        case sum(Label, field: Field, sign: Sign)
        /// Fasst nach einem Textfeld zusammen, mit Summe und auf Wunsch Anzahl.
        case group(Field, sum: Field?, count: Bool)
        case detail([Field])
        case note(Label)
        case metric(Label, Metric)
        /// Balken je Monat, höchstens zwei Reihen: mit und ohne `split`. Ohne `value` zählt die Anzahl.
        case timeBars(Label, date: Field, value: Field?, sign: Sign, split: Field?, average: Bool)
        /// Waagerechte Balken je Gruppe, für den gewählten Monat.
        case groupBars(Label, by: Field, value: Field?, sign: Sign)
        /// Regelmäßige Beträge, die gestiegen sind, je mit Stufenlinie.
        case steps(Label, by: Field, value: Field)

        /// Gehört nur in eine Übersicht.
        var isChart: Bool {
            switch self {
            case .metric, .timeBars, .groupBars, .steps: true
            default: false
            }
        }
    }

    public struct Metric: Sendable, Equatable {
        public enum Kind: String, Sendable, CaseIterable {
            case summe, anzahl
            /// Schnitt der vollen Monate des Jahres.
            case schnitt
            /// Wie viel regelmäßige Beträge im Monat gestiegen sind.
            case anstieg
        }
        public var kind: Kind
        /// `nil` nur bei `anzahl`.
        public var value: Field?
        public var sign: Sign
        /// Nur Zeilen mit dieser Angabe.
        public var only: Field?
    }

    public enum Style: String, Sendable, CaseIterable { case liste, uebersicht }

    public struct List: Sendable, Equatable {
        public var id: String
        public var title: Label?
        public var style = Style.liste
        /// Nur Zeilen mit dieser Angabe, etwa `regelmaessig`.
        public var only: Field?
        public var fields: [Field]
        public var blocks: [Block]
    }

    public var title: Label
    public var lists: [List]

    /// Was an einer Ansicht nicht stimmt, mit der Stelle: „listen[0].felder“.
    public struct Problem: Error, Hashable, Sendable, Codable {
        public enum Reason: String, Sendable, Codable { case missing, wrongType, unknownKey, unknownValue, tooMany, tooLong, duplicate, unsupportedFormat, unavailableField, unknownList, wrongPlace }
        public var path: String
        public var reason: Reason
        public init(_ path: String, _ reason: Reason) { (self.path, self.reason) = (path, reason) }
    }

    /// Liest eine Ansicht. `sources` und `lists` kommen aus dem Manifest; ohne `lists` wird nicht geprüft, ob es die Liste gibt.
    public static func read(_ data: Data, sources: Set<ModuleDataSource>, lists: Set<String>? = nil) -> (spec: ModuleViewSpec?, problems: [Problem]) {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return (nil, [Problem("", .wrongType)]) }
        var reader = Reader(fields: Field.available(sources), lists: lists)
        let spec = reader.view(root)
        return reader.problems.isEmpty ? (spec, []) : (nil, reader.problems)
    }

    private struct Reader {
        let fields: Set<Field>
        let lists: Set<String>?
        var problems: [Problem] = []

        mutating func note(_ path: String, _ reason: Problem.Reason) { problems.append(Problem(path, reason)) }

        mutating func keys(_ object: [String: Any], _ allowed: Set<String>, _ path: String) {
            for key in object.keys.sorted() where !allowed.contains(key) { note(path.isEmpty ? String(key.prefix(40)) : "\(path).\(key.prefix(40))", .unknownKey) }
        }

        mutating func view(_ root: [String: Any]) -> ModuleViewSpec? {
            guard let format = root["format"] else { note("format", .missing); return nil }
            guard let number = format as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue == Double(currentFormat) else {
                note("format", .unsupportedFormat)
                return nil
            }
            keys(root, ["format", "titel", "listen"], "")
            let title = label(root["titel"], "titel")
            guard let raw = root["listen"] else { note("listen", .missing); return nil }
            guard let items = raw as? [Any], !items.isEmpty else { note("listen", .wrongType); return nil }
            if items.count > maxLists { note("listen", .tooMany); return nil }
            var result: [List] = []
            for (index, item) in items.enumerated() {
                let path = "listen[\(index)]"
                guard let object = item as? [String: Any] else { note(path, .wrongType); continue }
                guard let list = list(object, path) else { continue }
                // Zweimal dieselbe Liste: zwei Seiten, die nur ihr Titel unterscheidet.
                for other in result where other.id == list.id {
                    guard let title = list.title, let known = other.title else { note("\(path).liste", .duplicate); break }
                    if title.de == known.de { note("\(path).titel", .duplicate); break }
                }
                result.append(list)
            }
            return title.map { ModuleViewSpec(title: $0, lists: result) }
        }

        mutating func list(_ object: [String: Any], _ path: String) -> List? {
            keys(object, ["liste", "titel", "darstellung", "nur", "felder", "bausteine"], path)
            guard let id = string(object["liste"], "\(path).liste") else { return nil }
            if let lists, !lists.contains(id) { note("\(path).liste", .unknownList) }
            var style = Style.liste
            if let shape = string(object["darstellung"], "\(path).darstellung") {
                if let known = Style(rawValue: shape) { style = known } else { note("\(path).darstellung", .unknownValue) }
            }
            let only = object["nur"] == nil ? nil : field(object["nur"], "\(path).nur", kind: .flag)
            // Eine Übersicht hat keine Zeilen.
            if style == .uebersicht, object["felder"] != nil { note("\(path).felder", .unknownKey) }
            let fields = style == .uebersicht ? [] : fieldList(object["felder"], "\(path).felder")
            var blocks: [Block] = []
            if let raw = object["bausteine"] {
                guard let items = raw as? [Any] else { note("\(path).bausteine", .wrongType); return nil }
                if items.count > maxBlocks { note("\(path).bausteine", .tooMany); return nil }
                var once: Set<String> = []
                for (index, item) in items.enumerated() {
                    let place = "\(path).bausteine[\(index)]"
                    guard let object = item as? [String: Any] else { note(place, .wrongType); continue }
                    guard let kind = string(object["art"], "\(place).art") else { continue }
                    if ["monatswahl", "gruppe", "detail"].contains(kind), !once.insert(kind).inserted { note(place, .duplicate) }
                    guard let block = block(kind, object, place) else { continue }
                    let fits = switch block {
                    case .note, .month: true
                    default: block.isChart == (style == .uebersicht)
                    }
                    if fits { blocks.append(block) } else { note("\(place).art", .wrongPlace) }
                }
            }
            return List(id: id, title: object["titel"] == nil ? nil : label(object["titel"], "\(path).titel"), style: style, only: only, fields: fields, blocks: blocks)
        }

        mutating func block(_ kind: String, _ object: [String: Any], _ path: String) -> Block? {
            switch kind {
            case "monatswahl":
                keys(object, ["art", "feld"], path)
                return field(object["feld"], "\(path).feld", kind: .date).map(Block.month)
            case "summe":
                keys(object, ["art", "titel", "feld", "vorzeichen"], path)
                guard let sign = sign(object, path), let title = label(object["titel"], "\(path).titel"), let field = field(object["feld"], "\(path).feld", kind: .amount) else { return nil }
                return .sum(title, field: field, sign: sign)
            case "gruppe":
                keys(object, ["art", "feld", "summe", "anzahl"], path)
                let sum = object["summe"] == nil ? nil : field(object["summe"], "\(path).summe", kind: .amount)
                guard let count = flag(object["anzahl"], "\(path).anzahl") else { return nil }
                return field(object["feld"], "\(path).feld", kind: .text).map { .group($0, sum: sum, count: count) }
            case "detail":
                keys(object, ["art", "felder"], path)
                return .detail(fieldList(object["felder"], "\(path).felder"))
            case "hinweis":
                keys(object, ["art", "text"], path)
                return label(object["text"], "\(path).text").map(Block.note)
            case "kennzahl":
                keys(object, ["art", "titel", "rechnung", "feld", "vorzeichen", "nur"], path)
                guard let title = label(object["titel"], "\(path).titel"), let raw = string(object["rechnung"], "\(path).rechnung"), let sign = sign(object, path) else { return nil }
                guard let kind = Metric.Kind(rawValue: raw) else { note("\(path).rechnung", .unknownValue); return nil }
                if kind == .anzahl, object["feld"] != nil { note("\(path).feld", .unknownKey) }
                let value = kind == .anzahl ? nil : field(object["feld"], "\(path).feld", kind: .amount)
                if kind != .anzahl, value == nil { return nil }
                return .metric(title, Metric(kind: kind, value: value, sign: sign, only: object["nur"] == nil ? nil : field(object["nur"], "\(path).nur", kind: .flag)))
            case "balkenzeit":
                keys(object, ["art", "titel", "zeit", "feld", "vorzeichen", "teilen", "schnitt"], path)
                guard let title = label(object["titel"], "\(path).titel"), let date = field(object["zeit"], "\(path).zeit", kind: .date), let sign = sign(object, path),
                      let average = flag(object["schnitt"], "\(path).schnitt") else { return nil }
                return .timeBars(title, date: date, value: optional(object["feld"], "\(path).feld", .amount), sign: sign, split: optional(object["teilen"], "\(path).teilen", .flag), average: average)
            case "balkengruppe":
                keys(object, ["art", "titel", "gruppe", "feld", "vorzeichen"], path)
                guard let title = label(object["titel"], "\(path).titel"), let by = field(object["gruppe"], "\(path).gruppe", kind: .text), let sign = sign(object, path) else { return nil }
                return .groupBars(title, by: by, value: optional(object["feld"], "\(path).feld", .amount), sign: sign)
            case "stufenlinie":
                keys(object, ["art", "titel", "gruppe", "feld"], path)
                guard let title = label(object["titel"], "\(path).titel"), let by = field(object["gruppe"], "\(path).gruppe", kind: .text),
                      let value = field(object["feld"], "\(path).feld", kind: .amount) else { return nil }
                return .steps(title, by: by, value: value)
            default:
                note("\(path).art", .unknownValue)
                return nil
            }
        }

        mutating func sign(_ object: [String: Any], _ path: String) -> Sign? {
            guard let raw = object["vorzeichen"] else { return .alle }
            guard let known = (raw as? String).flatMap(Sign.init) else { note("\(path).vorzeichen", .unknownValue); return nil }
            return known
        }

        /// Fehlt die Angabe, gilt `false`.
        mutating func flag(_ value: Any?, _ path: String) -> Bool? {
            guard let value else { return false }
            guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { note(path, .wrongType); return nil }
            return number.boolValue
        }

        mutating func optional(_ value: Any?, _ path: String, _ kind: Field.Kind) -> Field? { value == nil ? nil : field(value, path, kind: kind) }

        mutating func string(_ value: Any?, _ path: String) -> String? {
            guard let value else { note(path, .missing); return nil }
            guard let text = value as? String else { note(path, .wrongType); return nil }
            if text.count > maxText { note(path, .tooLong); return nil }
            return text
        }

        mutating func label(_ value: Any?, _ path: String) -> Label? {
            guard let object = value as? [String: Any] else {
                guard let text = string(value, path) else { return nil }
                return filled(text, path).map { Label($0) }
            }
            keys(object, ["de", "en"], path)
            guard let de = string(object["de"], "\(path).de"), let german = filled(de, "\(path).de") else { return nil }
            guard object["en"] != nil else { return Label(german) }
            return string(object["en"], "\(path).en").map { Label(german, en: $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0) }
        }

        private mutating func filled(_ text: String, _ path: String) -> String? {
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { note(path, .missing); return nil }
            return text
        }

        mutating func field(_ value: Any?, _ path: String, kind: Field.Kind? = nil) -> Field? {
            guard let name = string(value, path) else { return nil }
            guard let field = Field(rawValue: name) else { note(path, .unknownValue); return nil }
            guard fields.contains(field) else { note(path, .unavailableField); return nil }
            if let kind, field.kind != kind { note(path, .wrongType); return nil }
            return field
        }

        mutating func fieldList(_ value: Any?, _ path: String) -> [Field] {
            guard let value else { note(path, .missing); return [] }
            guard let items = value as? [Any], !items.isEmpty else { note(path, .wrongType); return [] }
            if items.count > maxFields { note(path, .tooMany); return [] }
            var result: [Field] = []
            for (index, item) in items.enumerated() {
                guard let field = field(item, "\(path)[\(index)]") else { continue }
                if result.contains(field) { note("\(path)[\(index)]", .duplicate) } else { result.append(field) }
            }
            return result
        }
    }
}

extension ModuleViewSpec.Problem {
    public func text(german: Bool) -> String {
        let what = switch reason {
        case .missing: german ? "fehlt" : "is missing"
        case .wrongType: german ? "hat die falsche Art" : "has the wrong type"
        case .unknownKey: german ? "kennt odAI nicht" : "isn't known to odAI"
        case .unknownValue: german ? "hat einen unbekannten Wert" : "has an unknown value"
        case .tooMany: german ? "hat zu viele Einträge" : "has too many entries"
        case .tooLong: german ? "ist zu lang" : "is too long"
        case .duplicate: german ? "kommt doppelt vor" : "appears twice"
        case .unsupportedFormat: german ? "wird nicht unterstützt" : "isn't supported"
        case .unavailableField: german ? "gibt es ohne passende Datenquelle nicht" : "isn't available without the matching data source"
        case .wrongPlace: german ? "gehört nicht in diese Darstellung" : "doesn't belong in this layout"
        case .unknownList: german ? "steht nicht im Manifest" : "isn't listed in the manifest"
        }
        return "\(path.isEmpty ? ModuleCheck.viewName : path) \(what)"
    }
}
