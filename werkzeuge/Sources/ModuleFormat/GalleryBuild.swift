import CryptoKit
import Foundation

/// Baut den Galerie-Katalog aus dem Repo-Ordner. Prüft jedes Modul erneut mit dem Prüfprogramm;
/// ein Modul, das nicht besteht, kommt nicht in den Katalog.
///
/// Aufbau des Repos:
/// - `modules/<herausgeber>/herausgeber.json`: `{"account": <feste GitHub-Kontonummer>}`
/// - `modules/<herausgeber>/<modul>/`: das Paket mit `modul.json`
/// - `katalog/sperrliste.json`: `{"blocked": [...], "withdrawn": [...], "reviewed": ["id@version", ...]}`
/// - `katalog/katalog.json`: der zuletzt signierte Katalog (für die fortlaufende Nummer)
public enum GalleryBuild {
    public struct Lists: Codable, Sendable, Equatable {
        public var blocked: [GalleryCatalog.Block]
        public var withdrawn: [String]
        /// „Geprüft von odAI“, je Version: `id@version`.
        public var reviewed: [String]
        public init(blocked: [GalleryCatalog.Block] = [], withdrawn: [String] = [], reviewed: [String] = []) {
            self.blocked = blocked
            self.withdrawn = withdrawn
            self.reviewed = reviewed
        }
    }

    struct Publisher: Codable { var account: Int }

    public enum Problem: Error, Equatable, CustomStringConvertible {
        case missingPublisher(String), failedCheck(String, [String]), wrongFolder(String), duplicate(String)
        public var description: String {
            switch self {
            case .missingPublisher(let folder): "herausgeber.json fehlt oder ist falsch: \(folder)"
            case .failedCheck(let folder, let errors): "Prüfung nicht bestanden: \(folder): \(errors.joined(separator: "; "))"
            case .wrongFolder(let folder): "Ordner passt nicht zur Kennung: \(folder)"
            case .duplicate(let id): "Kennung doppelt: \(id)"
            }
        }
    }

    /// Alle Module unter `modules/`, geprüft. Fehler brechen ab: Lieber kein neuer Katalog als ein falscher.
    public static func catalog(repo: URL, issued: Date, previousSequence: Int?) throws -> GalleryCatalog {
        let fm = FileManager.default
        let modules = repo.appending(path: "modules")
        let listsURL = repo.appending(path: "katalog/sperrliste.json")
        let lists = (try? JSONDecoder().decode(Lists.self, from: Data(contentsOf: listsURL))) ?? Lists()
        var entries: [GalleryCatalog.Entry] = []
        let publishers = ((try? fm.contentsOfDirectory(atPath: modules.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
        for publisher in publishers {
            let folder = modules.appending(path: publisher)
            guard let data = try? Data(contentsOf: folder.appending(path: "herausgeber.json")),
                  let account = try? JSONDecoder().decode(Publisher.self, from: data).account, account > 0 else {
                throw Problem.missingPublisher(publisher)
            }
            let names = ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !$0.hasPrefix(".") && $0 != "herausgeber.json" }.sorted()
            for name in names {
                let package = folder.appending(path: name)
                let report = ModuleCheck.check(package)
                guard report.passed, let id = report.moduleID, let version = report.version else {
                    throw Problem.failedCheck("\(publisher)/\(name)", report.errors.map(\.text))
                }
                // Kennung genau herausgeber.modul, passend zum Ordner, und Herausgeber im Manifest gleich dem Ordner.
                guard id == "\(publisher).\(name)" else { throw Problem.wrongFolder("\(publisher)/\(name)") }
                guard !entries.contains(where: { $0.id == id }) else { throw Problem.duplicate(id) }
                let manifestData = try Data(contentsOf: package.appending(path: ModuleCheck.manifestName))
                let manifest = try JSONDecoder().decode(ModuleManifest.self, from: manifestData)
                guard manifest.publisherID == publisher else { throw Problem.wrongFolder("\(publisher)/\(name)") }
                entries.append(GalleryCatalog.Entry(id: id, name: manifest.name, version: version, publisherAccount: account,
                                                    manifestSHA256: ModuleCheck.sha256(manifestData), level: report.level,
                                                    reviewed: lists.reviewed.contains("\(id)@\(version)")))
            }
        }
        return GalleryCatalog(sequence: (previousSequence ?? 0) + 1, issued: issued, modules: entries,
                              blocked: lists.blocked, withdrawn: lists.withdrawn)
    }
}
