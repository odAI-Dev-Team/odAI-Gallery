import CryptoKit
import Foundation

/// Katalog und Sperrliste der Galerie. Zwei Schlüssel: Der Hauptschlüssel liegt nur auf dem
/// Mac des Betreibers und bestätigt den Katalogschlüssel; der Katalogschlüssel signiert den Katalog. So lässt sich der
/// Katalogschlüssel tauschen, ohne dass eine neue App-Version nötig ist.
public struct GalleryCatalog: Codable, Sendable, Equatable {
    /// So lange gilt ein Katalog. Danach laufen installierte Module weiter, nur Neuinstallation und Update pausieren.
    public static let validity: TimeInterval = 60 * 24 * 3600

    public struct Entry: Codable, Sendable, Equatable {
        public var id: String
        public var name: String
        /// Aus dem Manifest, für alle Sprachen außer Deutsch.
        public var nameEN: String?
        public var version: String
        /// Feste GitHub-Kontonummer des Herausgebers (nicht der Name, der sich ändern kann).
        public var publisherAccount: Int
        /// SHA-256 des Manifests (modul.json) dieser Version.
        public var manifestSHA256: String
        public var level: ModulePermissionLevel
        /// „Geprüft von odAI“: Voraussetzung für Stufe 3 aus der Galerie.
        public var reviewed: Bool
        /// Beschreibung für die Liste „Aus der Galerie“ und SF-Symbol. Fehlt in Katalogen vor der ersten Aufnahme.
        public var summary: GallerySummary?
        public init(id: String, name: String, nameEN: String? = nil, version: String, publisherAccount: Int, manifestSHA256: String,
                    level: ModulePermissionLevel, reviewed: Bool = false, summary: GallerySummary? = nil) {
            self.id = id
            self.name = name
            self.nameEN = nameEN
            self.version = version
            self.publisherAccount = publisherAccount
            self.manifestSHA256 = manifestSHA256
            self.level = level
            self.reviewed = reviewed
            self.summary = summary
        }

        public func name(german: Bool) -> String { german ? name : nameEN ?? name }
    }

    public struct Block: Codable, Sendable, Equatable {
        public var id: String
        /// Leer: alle Versionen.
        public var versions: [String]
        public var reason: String
        public init(id: String, versions: [String] = [], reason: String) {
            self.id = id
            self.versions = versions
            self.reason = reason
        }
    }

    /// Fortlaufende Nummer: Ein älterer Katalog wird nie angenommen.
    public var sequence: Int
    public var issued: Date
    public var modules: [Entry]
    public var blocked: [Block]
    /// Vom Herausgeber zurückgezogen: läuft mit Hinweis weiter.
    public var withdrawn: [String]

    public init(sequence: Int, issued: Date, modules: [Entry] = [], blocked: [Block] = [], withdrawn: [String] = []) {
        self.sequence = sequence
        self.issued = issued
        self.modules = modules
        self.blocked = blocked
        self.withdrawn = withdrawn
    }

    public var expires: Date { issued.addingTimeInterval(Self.validity) }

    public func entry(_ id: String) -> Entry? { modules.first { $0.id == id } }

    public func isBlocked(_ id: String, version: String) -> Bool {
        blocked.contains { $0.id == id && ($0.versions.isEmpty || $0.versions.contains(version)) }
    }

    public func isWithdrawn(_ id: String) -> Bool { withdrawn.contains(id) }
}

/// Was die Galerie über ein Modul sagt. Steht in `herausgeber.json`, nicht im Paket, und wird mit dem Katalog signiert.
public struct GallerySummary: Codable, Sendable, Equatable {
    public var de: String
    public var en: String
    public var symbol: String
    public init(de: String, en: String, symbol: String) { (self.de, self.en, self.symbol) = (de, en, symbol) }

    /// Kurz, einzeilig und ein Symbolname aus Kleinbuchstaben, Ziffern und Punkten.
    public var isValid: Bool {
        [de, en].allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty && $0.count <= 200 && !$0.contains(where: \.isNewline) }
            && !symbol.isEmpty && symbol.count <= 64 && symbol.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == ".") }
    }
}

/// Wo die Pakete neben dem Katalog liegen: `pakete/<kennung>/<version>/<datei>`.
public enum GalleryPackages {
    public static let folder = "pakete"

    /// `nil`, wenn Kennung oder Version nicht in eine Adresse gehören.
    public static func path(id: String, version: String) -> String? {
        guard ModuleManifest.isValidID(id), isValidVersion(version) else { return nil }
        return "\(folder)/\(id)/\(version)"
    }

    /// Buchstaben, Ziffern und Bindestriche, mit einzelnen Punkten dazwischen.
    public static func isValidVersion(_ version: String) -> Bool {
        version.count <= 32 && version.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { part in
            !part.isEmpty && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
    }
}

/// Vom Hauptschlüssel bestätigter Katalogschlüssel.
public struct GalleryKeyCertificate: Codable, Sendable, Equatable {
    public var catalogKey: Data
    public var validUntil: Date
    public var signature: Data

    public init(catalogKey: Data, validUntil: Date, signature: Data) {
        self.catalogKey = catalogKey
        self.validUntil = validUntil
        self.signature = signature
    }

    /// Was der Hauptschlüssel signiert: Schlüssel und Ablauf, fest angeordnet.
    public static func signedBytes(catalogKey: Data, validUntil: Date) -> Data {
        var data = Data("odai-gallery-key-v1".utf8)
        data.append(catalogKey)
        data.append(Data(String(Int(validUntil.timeIntervalSince1970)).utf8))
        return data
    }
}

/// Signierter Katalog, wie er aus der Galerie geladen wird.
public struct SignedGalleryCatalog: Codable, Sendable, Equatable {
    /// Der Katalog als JSON, genau die signierten Bytes.
    public var payload: Data
    public var signature: Data
    public var certificate: GalleryKeyCertificate

    public init(payload: Data, signature: Data, certificate: GalleryKeyCertificate) {
        self.payload = payload
        self.signature = signature
        self.certificate = certificate
    }
}

public enum GalleryTrust {
    public enum Problem: Error, Equatable, Sendable {
        case unknownCertificate, certificateExpired, badSignature, unreadable, olderSequence(have: Int, got: Int)
    }

    public struct Accepted: Sendable, Equatable {
        public var catalog: GalleryCatalog
        /// Abgelaufen: Sperrliste gilt weiter, Neuinstallation und Update pausieren.
        public var isExpired: Bool
    }

    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// Prüft Zertifikat, Signatur und Nummer. `mainKeys`: die in der App eingebauten Hauptschlüssel (roh, 32 Bytes).
    public static func verify(_ signed: SignedGalleryCatalog, mainKeys: [Data], lastSequence: Int?, now: Date = Date()) -> Result<Accepted, Problem> {
        let certificate = signed.certificate
        let certified = GalleryKeyCertificate.signedBytes(catalogKey: certificate.catalogKey, validUntil: certificate.validUntil)
        let trusted = mainKeys.contains { raw in
            (try? Curve25519.Signing.PublicKey(rawRepresentation: raw))?.isValidSignature(certificate.signature, for: certified) == true
        }
        guard trusted else { return .failure(.unknownCertificate) }
        guard certificate.validUntil > now else { return .failure(.certificateExpired) }
        guard let catalogKey = try? Curve25519.Signing.PublicKey(rawRepresentation: certificate.catalogKey),
              catalogKey.isValidSignature(signed.signature, for: signed.payload) else { return .failure(.badSignature) }
        guard let catalog = try? decoder().decode(GalleryCatalog.self, from: signed.payload) else { return .failure(.unreadable) }
        if let lastSequence, catalog.sequence < lastSequence { return .failure(.olderSequence(have: lastSequence, got: catalog.sequence)) }
        return .success(Accepted(catalog: catalog, isExpired: catalog.expires <= now))
    }

    /// Was mit einem installierten Modul geschieht, wenn ein neuer Katalog gilt.
    public enum Status: Equatable, Sendable {
        case ok
        case blocked(reason: String)
        case withdrawn
        /// Herausgeber hat gewechselt oder die neue Version will mehr Rechte: neu fragen.
        case needsConsent
        case notListed
    }

    public static func status(of id: String, version: String, publisherAccount: Int, level: ModulePermissionLevel,
                              in catalog: GalleryCatalog) -> Status {
        if let block = catalog.blocked.first(where: { $0.id == id && ($0.versions.isEmpty || $0.versions.contains(version)) }) {
            return .blocked(reason: block.reason)
        }
        if catalog.isWithdrawn(id) { return .withdrawn }
        guard let entry = catalog.entry(id) else { return .notListed }
        if entry.publisherAccount != publisherAccount || entry.level > level { return .needsConsent }
        return .ok
    }

    /// Darf diese Version jetzt installiert oder aktualisiert werden?
    public static func mayInstall(_ entry: GalleryCatalog.Entry, accepted: Accepted,
                                  highestLevel: ModulePermissionLevel = .highestOnThisPlatform) -> Bool {
        // Stufe 3 nur auf dem Mac, auch wenn geprüft.
        guard entry.level <= highestLevel else { return false }
        guard !accepted.isExpired, !accepted.catalog.isBlocked(entry.id, version: entry.version),
              !accepted.catalog.isWithdrawn(entry.id) else { return false }
        // Stufe 3 aus der Galerie nur „Geprüft von odAI“.
        return entry.level < .extended || entry.reviewed
    }
}

/// Signieren: nur für das Signier-Werkzeug und für Tests. In der App wird nie signiert.
public enum GallerySigner {
    public static func certify(catalogKey: Curve25519.Signing.PublicKey, validUntil: Date,
                               with mainKey: Curve25519.Signing.PrivateKey) throws -> GalleryKeyCertificate {
        let raw = catalogKey.rawRepresentation
        let signature = try mainKey.signature(for: GalleryKeyCertificate.signedBytes(catalogKey: raw, validUntil: validUntil))
        return GalleryKeyCertificate(catalogKey: raw, validUntil: validUntil, signature: signature)
    }

    public static func sign(_ catalog: GalleryCatalog, with catalogKey: Curve25519.Signing.PrivateKey,
                            certificate: GalleryKeyCertificate) throws -> SignedGalleryCatalog {
        let payload = try GalleryTrust.encoder().encode(catalog)
        return SignedGalleryCatalog(payload: payload, signature: try catalogKey.signature(for: payload), certificate: certificate)
    }
}
