import CryptoKit
import Foundation

/// Prüfprogramm für Module: dasselbe in der Werkstatt von odAI Pro und im Prüf-Ablauf der
/// Galerie auf GitHub. Liest das Paket nur, führt nichts aus. Bestimmt die Rechte-Stufe aus dem Inhalt, nicht aus
/// dem, was das Manifest behauptet: Ein Paket mit Skripten ist Stufe 3, auch wenn es das verschweigt.
public enum ModuleCheck {
    public static let manifestName = "modul.json"
    public static let viewName = "ansicht.json"
    public static let maxFiles = 200
    public static let maxFileBytes = 5 * 1024 * 1024
    public static let maxTotalBytes = 20 * 1024 * 1024
    /// Endungen, die als Skript gelten (Stufe 3). Ausgeführt wird davon im Prüfprogramm nichts.
    static let scriptExtensions: Set<String> = ["sh", "zsh", "bash", "py", "js", "mjs", "ts", "rb", "pl", "swift", "applescript", "scpt", "command", "jxa"]
    /// Inhalte, die nie in ein Modul gehören.
    static let forbiddenExtensions: Set<String> = ["app", "dylib", "framework", "bundle", "pkg", "dmg", "exe", "so", "o", "a", "plugin", "kext"]

    public enum Finding: Codable, Sendable, Hashable {
        // Fehler: Das Paket wird nicht angenommen.
        case missingManifest, unreadableManifest(String), manifest(String), missingView, unreadableView, view(ModuleViewSpec.Problem)
        case symlink(String), forbiddenFile(String), tooManyFiles(Int), fileTooLarge(String), packageTooLarge
        case undeclaredFile(String), missingFile(String), checksumMismatch(String)
        case undeclaredScripts([String])
        // Hinweise: Das Paket geht, ein Mensch sieht genauer hin.
        case possiblePersonalData(String)
        case unknownOperation(String)

        public var isError: Bool {
            switch self {
            case .possiblePersonalData, .unknownOperation: false
            default: true
            }
        }
    }

    public struct Report: Codable, Sendable, Equatable {
        public var moduleID: String?
        public var version: String?
        /// Stufe aus dem Inhalt.
        public var level: ModulePermissionLevel
        public var findings: [Finding]
        public var errors: [Finding] { findings.filter(\.isError) }
        public var warnings: [Finding] { findings.filter { !$0.isError } }
        public var passed: Bool { errors.isEmpty }
    }

    /// Bekannte feste Operationen (Stufe 2). Wächst mit dem Operationen-Katalog.
    public static let knownOperations: Set<String> = ["paket.status", "web.lesen", "wetter.vorhersage"]

    /// Prüft den Paketordner. `isToday`: nur das Modul Heute darf andere Module lesen.
    public static func check(_ folder: URL, isToday: Bool = false) -> Report {
        var findings: [Finding] = []
        let files = listFiles(folder, findings: &findings)
        var manifest: ModuleManifest?
        if let data = files[manifestName].flatMap({ try? Data(contentsOf: $0) }) {
            do { manifest = try JSONDecoder().decode(ModuleManifest.self, from: data) }
            catch { findings.append(.unreadableManifest(String(describing: error).prefix(200).description)) }
        } else {
            findings.append(.missingManifest)
        }
        if let url = files[viewName] {
            let data = try? Data(contentsOf: url)
            if let data, (try? JSONSerialization.jsonObject(with: data)) is [String: Any] {
                // Ohne lesbares Manifest ist nicht bekannt, welche Listen und Felder es gibt.
                if let manifest { findings += manifest.view(data).problems.map(Finding.view) }
            } else {
                findings.append(.unreadableView)
            }
        } else {
            findings.append(.missingView)
        }
        let content = files.filter { $0.key != manifestName }
        let scripts = content.keys.filter(isScript).sorted()
        var level: ModulePermissionLevel = scripts.isEmpty ? .basic : .extended
        if let manifest {
            findings += manifest.problems(isToday: isToday).map { .manifest(describe($0)) }
            level = max(level, manifest.level)
            if !scripts.isEmpty, !manifest.needsExtended { findings.append(.undeclaredScripts(scripts)) }
            for operation in manifest.permissions.compactMap(\.operation).sorted() where !knownOperations.contains(operation) {
                findings.append(.unknownOperation(operation))
            }
            for path in content.keys.sorted() where manifest.files[path] == nil { findings.append(.undeclaredFile(path)) }
            for (path, sum) in manifest.files.sorted(by: { $0.key < $1.key }) {
                guard let url = content[path] else { findings.append(.missingFile(path)); continue }
                if let data = try? Data(contentsOf: url), sha256(data) != sum.lowercased() { findings.append(.checksumMismatch(path)) }
            }
        }
        for (path, url) in content.sorted(by: { $0.key < $1.key }) where isText(path) {
            if let text = try? String(contentsOf: url, encoding: .utf8), let hit = personalData(in: text) {
                findings.append(.possiblePersonalData("\(path): \(hit)"))
            }
        }
        return Report(moduleID: manifest?.id, version: manifest?.version, level: level, findings: findings)
    }

    /// Prüfsumme wie im Manifest: SHA-256, klein geschrieben.
    public static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Prüfsummen aller Dateien außer dem Manifest, für „Modul bauen“ und die Vorlage.
    public static func checksums(_ folder: URL) -> [String: String] {
        var ignored: [Finding] = []
        return listFiles(folder, findings: &ignored).filter { $0.key != manifestName }
            .compactMapValues { (try? Data(contentsOf: $0)).map(sha256) }
    }

    // MARK: - Dateien

    /// Alle Dateien relativ zum Paketordner; Verknüpfungen, verbotene Inhalte und Größen als Befund.
    static func listFiles(_ folder: URL, findings: inout [Finding]) -> [String: URL] {
        let root = folder.standardizedFileURL.resolvingSymlinksInPath()
        let keys: [URLResourceKey] = [.isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey, .fileSizeKey]
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: []) else { return [:] }
        var files: [String: URL] = [:]
        var total = 0
        let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        for case let url as URL in walker {
            let path = String(url.standardizedFileURL.path.dropFirst(prefix.count))
            let name = url.lastPathComponent
            if name == ".DS_Store" { continue }
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isSymbolicLink == true { findings.append(.symlink(path)); continue }
            if forbiddenExtensions.contains(url.pathExtension.lowercased()) {
                findings.append(.forbiddenFile(path))
                if values?.isDirectory == true { walker.skipDescendants() }
                continue
            }
            guard values?.isRegularFile == true else { continue }
            let size = values?.fileSize ?? 0
            if size > maxFileBytes { findings.append(.fileTooLarge(path)) }
            total += size
            if isMachO(url) { findings.append(.forbiddenFile(path)) }
            files[path] = url
        }
        if files.count > maxFiles { findings.append(.tooManyFiles(files.count)) }
        if total > maxTotalBytes { findings.append(.packageTooLarge) }
        return files
    }

    static func isScript(_ path: String) -> Bool {
        let ext = (path as NSString).pathExtension.lowercased()
        return scriptExtensions.contains(ext) || path.split(separator: "/").first == "skripte" || path.split(separator: "/").first == "scripts"
    }

    static func isText(_ path: String) -> Bool {
        ["json", "md", "txt", "csv", "html", "yaml", "yml"].contains((path as NSString).pathExtension.lowercased())
    }

    /// Programmdateien erkennt man am Anfang, nicht an der Endung.
    static func isMachO(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 4), head.count == 4 else { return false }
        let magic = head.withUnsafeBytes { $0.load(as: UInt32.self) }
        return [0xFEEDFACE, 0xFEEDFACF, 0xCEFAEDFE, 0xCFFAEDFE, 0xCAFEBABE, 0xBEBAFECA].contains(magic)
    }

    /// Mögliche echte Personendaten: Mail-Adressen und Telefonnummern, außer Beispiel-Adressen.
    static func personalData(in text: String) -> String? {
        let mail = /[A-Za-z0-9._%+\-]+@([A-Za-z0-9\-]+\.)+[A-Za-z]{2,}/
        for match in text.matches(of: mail) {
            let value = String(match.output.0)
            let domain = value.split(separator: "@").last?.lowercased() ?? ""
            let examples = ["example.com", "example.org", "example.net", "beispiel.de", "odai.de", "odai.app"]
            if !examples.contains(where: { domain == $0 || domain.hasSuffix("." + $0) }) { return value }
        }
        let phone = /(\+|00)[1-9][0-9 ()\/\-]{7,}[0-9]/
        if let match = text.firstMatch(of: phone) { return String(match.output.0) }
        return nil
    }

    static func describe(_ problem: ModuleManifest.Problem) -> String {
        switch problem {
        case .badID: "badID"
        case .missingName: "missingName"
        case .badEnglishName: "badEnglishName"
        case .unsupportedFormat(let version): "unsupportedFormat(\(version))"
        case .discreetNotLocal: "discreetNotLocal"
        case .discreetListShareable(let id): "discreetListShareable(\(id))"
        case .otherModulesNotAllowed: "otherModulesNotAllowed"
        case .writeNotAllowed(let source): "writeNotAllowed(\(source.rawValue))"
        case .duplicateList(let id): "duplicateList(\(id))"
        case .badListID(let id): "badListID(\(id))"
        case .badFilePath(let path): "badFilePath(\(path))"
        case .badChecksum(let path): "badChecksum(\(path))"
        }
    }
}

extension ModuleCheck.Finding {
    /// Für Menschen, auf Deutsch (Galerie-Bericht und Werkstatt). Englisch über `englishText`.
    public var text: String {
        switch self {
        case .missingManifest: "modul.json fehlt."
        case .unreadableManifest(let detail): "modul.json ist nicht lesbar: \(detail)"
        case .manifest(let problem): "Manifest: \(problem)"
        case .missingView: "ansicht.json fehlt."
        case .unreadableView: "ansicht.json ist kein JSON-Objekt."
        case .view(let problem): "Ansicht: \(problem.text(german: true))"
        case .symlink(let path): "Verknüpfung nicht erlaubt: \(path)"
        case .forbiddenFile(let path): "Programmdatei nicht erlaubt: \(path)"
        case .tooManyFiles(let count): "Zu viele Dateien: \(count) (höchstens \(ModuleCheck.maxFiles))"
        case .fileTooLarge(let path): "Datei zu groß: \(path) (höchstens 5 MB)"
        case .packageTooLarge: "Paket zu groß (höchstens 20 MB)"
        case .undeclaredFile(let path): "Datei steht nicht im Manifest: \(path)"
        case .missingFile(let path): "Datei aus dem Manifest fehlt: \(path)"
        case .checksumMismatch(let path): "Prüfsumme stimmt nicht: \(path)"
        case .undeclaredScripts(let paths): "Skripte ohne Stufe 3 im Manifest: \(paths.joined(separator: ", "))"
        case .possiblePersonalData(let hit): "Mögliche echte Personendaten: \(hit)"
        case .unknownOperation(let id): "Unbekannte Operation: \(id)"
        }
    }

    public var englishText: String {
        switch self {
        case .missingManifest: "modul.json is missing."
        case .unreadableManifest(let detail): "modul.json can't be read: \(detail)"
        case .manifest(let problem): "Manifest: \(problem)"
        case .missingView: "ansicht.json is missing."
        case .unreadableView: "ansicht.json is not a JSON object."
        case .view(let problem): "View: \(problem.text(german: false))"
        case .symlink(let path): "Links aren't allowed: \(path)"
        case .forbiddenFile(let path): "Program files aren't allowed: \(path)"
        case .tooManyFiles(let count): "Too many files: \(count) (at most \(ModuleCheck.maxFiles))"
        case .fileTooLarge(let path): "File too large: \(path) (at most 5 MB)"
        case .packageTooLarge: "Package too large (at most 20 MB)"
        case .undeclaredFile(let path): "File isn't listed in the manifest: \(path)"
        case .missingFile(let path): "File from the manifest is missing: \(path)"
        case .checksumMismatch(let path): "Checksum doesn't match: \(path)"
        case .undeclaredScripts(let paths): "Scripts without level 3 in the manifest: \(paths.joined(separator: ", "))"
        case .possiblePersonalData(let hit): "Possible real personal data: \(hit)"
        case .unknownOperation(let id): "Unknown operation: \(id)"
        }
    }
}

extension ModuleCheck.Report {
    /// Bericht als Markdown, zweisprachig für die Galerie.
    public var markdown: String {
        var lines = ["# Modulprüfung / Module check", ""]
        lines.append("- Modul / Module: \(moduleID ?? "–") \(version ?? "")")
        lines.append("- Stufe / Level: \(level.rawValue)")
        lines.append("- Ergebnis / Result: " + (passed ? "bestanden / passed" : "nicht bestanden / failed"))
        if !errors.isEmpty {
            lines += ["", "## Fehler / Errors"] + errors.map { "- \($0.text) / \($0.englishText)" }
        }
        if !warnings.isEmpty {
            lines += ["", "## Hinweise / Notes"] + warnings.map { "- \($0.text) / \($0.englishText)" }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

extension ModuleManifest {
    /// Liest die Ansicht dieses Moduls: nur mit den Feldern seiner Datenquellen und für seine Listen.
    public func view(_ data: Data) -> (spec: ModuleViewSpec?, problems: [ModuleViewSpec.Problem]) {
        ModuleViewSpec.read(data, sources: Set(permissions.compactMap(\.source)), lists: Set(effectiveLists.map(\.id)))
    }
}
