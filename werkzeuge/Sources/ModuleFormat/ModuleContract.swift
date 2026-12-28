import Foundation

// Modul-Vertrag. Ein Modul ist ein Paket mit Manifest,
// Ansicht (ansicht.json) und Anweisungen. Hier steht nur, was alle Teile gemeinsam brauchen: Manifest mit Rechten,
// Speicherklasse und Prüfsummen, die festen Datenquellen und die Anordnung (angeheftet, Reihenfolge, zuletzt
// geöffnet). Einträge selbst liegen als `ModuleItem` in der Datenbank.

/// Wo die Einträge eines Moduls liegen. Diskret und Finanzen sind immer lokal.
public enum ModuleStorageClass: String, Codable, Sendable, CaseIterable {
    /// Nur auf diesem Gerät, eigene Datenbank, nie in iCloud.
    case local
    /// In der eigenen iCloud (privat), auf allen Geräten der Person.
    case personal
    /// Über den Node der Firma oder Schule, nie über private iCloud.
    case company
}

/// Rechte-Stufen. Stufe 1 ist offen für alle, Stufe 3 nur „Geprüft von odAI“ oder Firmenmodul per MDM.
public enum ModulePermissionLevel: Int, Codable, Sendable, Comparable, CaseIterable {
    /// Ansicht, eigener Speicher, Anweisungen und feste odAI-Datenquellen. Kein Netz, keine Skripte.
    case basic = 1
    /// Feste odAI-Netz-Operationen mit geprüften Parametern.
    case operations = 2
    /// Skripte, Node-Werkzeuge, Mail-Automatik.
    case extended = 3

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    /// Höchste Stufe, die auf einer Plattform laufen darf. Stufe 3 (Skripte) nur auf dem Mac: iPhone, iPad, Vision
    /// und TV laden nur Stufe 1 und 2, weil Apple dort keine nachgeladenen Skripte erlaubt (Lückenliste Nr. 6).
    public static func highest(isMac: Bool) -> Self { isMac ? .extended : .operations }

    /// Höchste Stufe auf diesem Gerät.
    public static var highestOnThisPlatform: Self {
        #if os(macOS)
        highest(isMac: true)
        #else
        highest(isMac: false)
        #endif
    }
}

/// Feste Datenquellen, die ein Modul lesen darf (dazu Projekte, Scan/Foto, Teilen-Menü; keine Kontakte).
public enum ModuleDataSource: String, Codable, Sendable, CaseIterable {
    case mail, calendar, reminders, files, projects, scan, shareSheet
    /// Kontoauszüge, die die Person selbst auswählt (CSV, CAMT.052/053, ZIP davon). Nur lesen, keine Bankverbindung.
    case bankStatement
    /// Andere Module lesen darf nur Heute.
    case otherModules
}

/// Ein Recht im Manifest: eine Datenquelle (Stufe 1) oder eine feste Operation (Stufe 2).
public struct ModulePermission: Codable, Sendable, Hashable {
    public var source: ModuleDataSource?
    /// Kennung einer festen odAI-Operation (Stufe 2), etwa „paket.status“.
    public var operation: String?
    /// Nur lesen oder auch schreiben (Schreiben braucht immer eine Freigabe der Person).
    public var write: Bool

    public init(source: ModuleDataSource? = nil, operation: String? = nil, write: Bool = false) {
        self.source = source
        self.operation = operation
        self.write = write
    }

    public var level: ModulePermissionLevel { operation == nil ? .basic : .operations }
}

/// Eine Liste innerhalb eines Moduls (geteilt wird immer eine einzelne Liste, nie das ganze Modul).
public struct ModuleList: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var title: String
    /// Darf diese Liste geteilt werden? „Diskret“-Listen nie.
    public var shareable: Bool

    public init(id: String, title: String, shareable: Bool = true) {
        self.id = id
        self.title = title
        self.shareable = shareable
    }
}

/// Manifest eines Moduls (modul.json).
public struct ModuleManifest: Codable, Sendable, Hashable, Identifiable {
    /// Höchste Formatversion, die diese odAI-Version versteht.
    public static let currentFormatVersion = 1

    /// Feste Kennung in umgekehrter Domain-Schreibweise, etwa „de.odai.bestellungen“. Nie der Anzeigename.
    public var id: String
    public var publisherID: String
    public var name: String
    /// Name für alle Sprachen außer Deutsch. Fehlt er, gilt überall `name`.
    public var nameEN: String?
    public var version: String
    public var formatVersion: Int
    public var storageClass: ModuleStorageClass
    public var permissions: [ModulePermission]
    public var lists: [ModuleList]
    /// Dateien des Pakets mit SHA-256 (hex), relativ zum Paketordner.
    public var files: [String: String]
    /// Diskrete Module (etwa Gesundheit) und Finanzen: immer lokal, nie geteilt.
    public var discreet: Bool
    /// Stufe 3 erklärt das Paket selbst; gilt nur mit Prüfung durch odAI oder als Firmenmodul.
    public var needsExtended: Bool

    public init(id: String, publisherID: String, name: String, nameEN: String? = nil, version: String, formatVersion: Int = currentFormatVersion,
                storageClass: ModuleStorageClass, permissions: [ModulePermission] = [], lists: [ModuleList] = [],
                files: [String: String] = [:], discreet: Bool = false, needsExtended: Bool = false) {
        self.id = id
        self.publisherID = publisherID
        self.name = name
        self.nameEN = nameEN
        self.version = version
        self.formatVersion = formatVersion
        self.storageClass = storageClass
        self.permissions = permissions
        self.lists = lists
        self.files = files
        self.discreet = discreet
        self.needsExtended = needsExtended
    }

    /// Name zum Anzeigen.
    public func name(german: Bool) -> String { german ? name : nameEN ?? name }

    /// Die höchste Stufe, die das Modul braucht.
    public var level: ModulePermissionLevel {
        if needsExtended { return .extended }
        return permissions.map(\.level).max() ?? .basic
    }

    /// Listen, die es mindestens gibt: ohne Angabe eine Liste „default“.
    public var effectiveLists: [ModuleList] {
        lists.isEmpty ? [ModuleList(id: "default", title: name, shareable: !discreet)] : lists
    }

    public enum Problem: Equatable, Sendable {
        case badID, missingName, badEnglishName, unsupportedFormat(Int), discreetNotLocal, discreetListShareable(String),
             otherModulesNotAllowed, writeNotAllowed(ModuleDataSource), duplicateList(String), badListID(String), badFilePath(String), badChecksum(String)
    }

    /// Prüft das Manifest vor dem Import. Leer heißt: in Ordnung.
    /// `isToday`: nur das Modul Heute darf andere Module lesen.
    public func problems(isToday: Bool = false) -> [Problem] {
        var found: [Problem] = []
        if !Self.isValidID(id) || !Self.isValidID(publisherID) { found.append(.badID) }
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { found.append(.missingName) }
        if let nameEN, nameEN.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || nameEN.count > 60 || nameEN.contains(where: \.isNewline) { found.append(.badEnglishName) }
        if formatVersion < 1 || formatVersion > Self.currentFormatVersion { found.append(.unsupportedFormat(formatVersion)) }
        if discreet, storageClass != .local { found.append(.discreetNotLocal) }
        if !isToday, permissions.contains(where: { $0.source == .otherModules }) { found.append(.otherModulesNotAllowed) }
        if permissions.contains(where: { $0.source == .bankStatement && $0.write }) { found.append(.writeNotAllowed(.bankStatement)) }
        var seen = Set<String>()
        for list in lists {
            if !seen.insert(list.id).inserted { found.append(.duplicateList(list.id)) }
            if list.id.isEmpty || list.id.count > 64 || list.id.contains(where: { !($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) {
                found.append(.badListID(list.id))
            }
            if discreet, list.shareable { found.append(.discreetListShareable(list.id)) }
        }
        for (path, sum) in files.sorted(by: { $0.key < $1.key }) {
            if path.isEmpty || path.hasPrefix("/") || path.split(separator: "/").contains("..") { found.append(.badFilePath(path)) }
            if sum.count != 64 || !sum.allSatisfy(\.isHexDigit) { found.append(.badChecksum(path)) }
        }
        return found
    }

    /// Umgekehrte Domain-Schreibweise: mindestens zwei Teile aus Kleinbuchstaben, Ziffern und Bindestrichen.
    public static func isValidID(_ value: String) -> Bool {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2, value.count <= 128 else { return false }
        return parts.allSatisfy { part in
            !part.isEmpty && part.allSatisfy { ($0.isLowercase && $0.isASCII) || $0.isNumber || $0 == "-" }
        }
    }
}

/// Anordnung der Module: angeheftet, Reihenfolge, zuletzt geöffnet. Bleibt auf dem Gerät oder in der
/// eigenen iCloud und geht nie an Admins oder den Node.
public struct ModuleLayout: Codable, Sendable, Equatable {
    /// So viele Module werden beim Installieren von selbst angeheftet, weitere nur über den Schalter.
    public static let autoPinLimit = 5
    /// Ab so vielen Tagen ohne Öffnen steht ein Modul unter „Lange nicht genutzt“.
    public static let unusedDays = 90

    /// Angeheftete Module in ihrer Reihenfolge.
    public private(set) var pinned: [String] = []
    /// Alle installierten Module in Installationsreihenfolge.
    public private(set) var installed: [String] = []
    public private(set) var lastOpened: [String: Date] = [:]
    /// Wie viele Module bisher von selbst angeheftet wurden (zählt nicht zurück, wenn man eins löst).
    public private(set) var autoPinned: Int = 0
    /// Wann ein Modul zuletzt ein- oder ausgeschaltet wurde, auch für ausgeschaltete. `nil`: Stand einer Version, die das nicht kennt.
    private var switched: [String: Date]?

    public init() {}

    /// Ein neues Modul. `pin`: der Schalter im Installieren-Blatt; ohne Angabe gilt die Regel der ersten fünf.
    /// `byPerson`: nur dann zählt es beim Abgleich als Einschalten, nicht bei Vorgaben der Firma.
    public mutating func install(_ id: String, pin: Bool? = nil, now: Date = Date(), byPerson: Bool = true) {
        guard !installed.contains(id) else { return }
        installed.append(id)
        if byPerson { switched = (switched ?? [:]).merging([id: now]) { $1 } }
        lastOpened[id] = now
        let shouldPin = pin ?? (autoPinned < Self.autoPinLimit)
        if pin == nil, shouldPin { autoPinned += 1 }
        if shouldPin { pinned.append(id) }
    }

    /// Entfernt das Modul aus der Anordnung. Seine Einträge bleiben, das entscheidet die Person getrennt.
    public mutating func uninstall(_ id: String, now: Date = Date()) {
        forget(id)
        switched = (switched ?? [:]).merging([id: now]) { $1 }
    }

    private mutating func forget(_ id: String) {
        installed.removeAll { $0 == id }
        pinned.removeAll { $0 == id }
        lastOpened[id] = nil
        switched?[id] = nil
    }

    /// Nimmt Module heraus, ohne eine Spur zu hinterlassen, auch schon ausgeschaltete: für lokale Module, deren Kennung nicht in iCloud gehört.
    public mutating func forget(where matches: (String) -> Bool) {
        for id in Set(installed).union((switched ?? [:]).keys) where matches(id) { forget(id) }
    }

    /// Ab jetzt zählt je Modul das spätere Ein- oder Ausschalten.
    public mutating func tracksSwitching() { switched = switched ?? [:] }

    public mutating func setPinned(_ id: String, _ value: Bool) {
        guard installed.contains(id) else { return }
        if value, !pinned.contains(id) { pinned.append(id) }
        if !value { pinned.removeAll { $0 == id } }
    }

    /// Reihenfolge der angehefteten ändern, wie `onMove` in SwiftUI.
    public mutating func movePinned(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.sorted().map { pinned[$0] }
        var rest = pinned.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        let before = source.filter { $0 < destination }.count
        rest.insert(contentsOf: moving, at: min(max(destination - before, 0), rest.count))
        pinned = rest
    }

    /// Neue Reihenfolge der angehefteten; unbekannte Kennungen fallen weg, fehlende bleiben dahinter.
    public mutating func setPinnedOrder(_ ids: [String]) {
        let ordered = ids.filter { pinned.contains($0) }
        pinned = ordered + pinned.filter { !ordered.contains($0) }
    }

    public mutating func opened(_ id: String, at date: Date = Date()) {
        guard installed.contains(id) else { return }
        lastOpened[id] = date
    }

    /// iPhone, Tab Chats: die ersten drei angehefteten.
    public var phoneShortcuts: [String] { Array(pinned.prefix(3)) }

    /// „Alle Module“, Abschnitt Weitere: installiert, nicht angeheftet, kürzlich genutzt.
    public func others(now: Date = Date()) -> [String] {
        installed.filter { !pinned.contains($0) && !isUnused($0, now: now) }
    }

    /// „Lange nicht genutzt“: nicht angeheftet und 90 Tage nicht geöffnet. Ausschalten wird nur vorgeschlagen.
    public func unused(now: Date = Date()) -> [String] {
        installed.filter { !pinned.contains($0) && isUnused($0, now: now) }
    }

    func isUnused(_ id: String, now: Date) -> Bool {
        guard let last = lastOpened[id] else { return true }
        return now.timeIntervalSince(last) >= Double(Self.unusedDays) * 86_400
    }

    /// Legt zwei Stände zusammen (iCloud-Abgleich): Reihenfolge vom zuletzt geänderten Stand, zuletzt geöffnet je Modul das
    /// spätere Datum. Ob ein Modul an ist, entscheidet je Modul das spätere Ein- oder Ausschalten: Sonst gingen Module wieder aus,
    /// wenn man auf zwei Geräten welche einschaltet, bevor sie sich abgleichen. Kennt der neuere Stand das nicht, gilt seine Liste.
    public func merged(with other: ModuleLayout, otherIsNewer: Bool) -> ModuleLayout {
        var result = otherIsNewer ? other : self
        let older = otherIsNewer ? self : other
        if var switched = result.switched {
            for (id, date) in older.switched ?? [:] where switched[id].map({ $0 < date }) ?? true {
                switched[id] = date
                if !older.installed.contains(id) {
                    result.installed.removeAll { $0 == id }
                    result.pinned.removeAll { $0 == id }
                    result.lastOpened[id] = nil
                } else if !result.installed.contains(id) {
                    result.installed.append(id)
                    if older.pinned.contains(id) { result.pinned.append(id) }
                }
            }
            result.switched = switched
        }
        for (id, date) in older.lastOpened where result.installed.contains(id) {
            result.lastOpened[id] = max(result.lastOpened[id] ?? date, date)
        }
        result.autoPinned = max(autoPinned, other.autoPinned)
        return result
    }
}
