import CryptoKit
import Foundation
import ModuleFormat

// Werkzeug für die Galerie. Private Schlüssel werden nie ausgegeben.
//   odai-gallery keygen <datei>                       neues Schlüsselpaar; privat in <datei> (nur lesbar für dich), öffentlich auf die Ausgabe
//   odai-gallery certify <hauptschlüssel-datei> <katalog-öffentlich-base64> <tage> <ausgabe.json>
//                                                     Hauptschlüssel bestätigt den Katalogschlüssel (nur auf dem Mac des Betreibers)
//   odai-gallery build <repo>                         Katalog bauen und signieren; Katalogschlüssel aus ODAI_GALLERY_CATALOG_KEY (base64),
//                                                     Zertifikat aus <repo>/katalog/katalogschluessel.json
//   odai-gallery packages <repo> <ordner>             Pakete aus dem gebauten Katalog zum Veröffentlichen ablegen
func fail(_ text: String, code: Int32 = 2) -> Never {
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(code)
}

func privateKey(_ base64: String) -> Curve25519.Signing.PrivateKey {
    guard let raw = Data(base64Encoded: base64.trimmingCharacters(in: .whitespacesAndNewlines)),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else { fail("Schlüssel ist nicht lesbar.") }
    return key
}

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case "keygen":
    guard arguments.count == 2 else { fail("Aufruf: odai-gallery keygen <datei>") }
    let path = arguments[1]
    guard !FileManager.default.fileExists(atPath: path) else { fail("Datei gibt es schon, nichts überschrieben: \(path)") }
    let key = Curve25519.Signing.PrivateKey()
    guard FileManager.default.createFile(atPath: path, contents: Data(key.rawRepresentation.base64EncodedString().utf8),
                                         attributes: [.posixPermissions: 0o600]) else { fail("Konnte nicht schreiben: \(path)") }
    print(key.publicKey.rawRepresentation.base64EncodedString())
case "certify":
    guard arguments.count == 5, let days = Double(arguments[3]), days > 0,
          let catalogRaw = Data(base64Encoded: arguments[2]),
          let catalogKey = try? Curve25519.Signing.PublicKey(rawRepresentation: catalogRaw) else {
        fail("Aufruf: odai-gallery certify <hauptschlüssel-datei> <katalog-öffentlich-base64> <tage> <ausgabe.json>")
    }
    guard let mainText = try? String(contentsOfFile: arguments[1], encoding: .utf8) else { fail("Hauptschlüssel nicht lesbar.") }
    let certificate = try GallerySigner.certify(catalogKey: catalogKey, validUntil: Date().addingTimeInterval(days * 86400),
                                                with: privateKey(mainText))
    try GalleryTrust.encoder().encode(certificate).write(to: URL(filePath: arguments[4]))
    print("Zertifikat geschrieben: \(arguments[4])")
case "build":
    guard arguments.count == 2 else { fail("Aufruf: odai-gallery build <repo>") }
    guard let keyText = ProcessInfo.processInfo.environment["ODAI_GALLERY_CATALOG_KEY"] else { fail("ODAI_GALLERY_CATALOG_KEY fehlt.") }
    let repo = URL(filePath: arguments[1])
    let folder = repo.appending(path: "katalog")
    guard let certData = try? Data(contentsOf: folder.appending(path: "katalogschluessel.json")),
          let certificate = try? GalleryTrust.decoder().decode(GalleryKeyCertificate.self, from: certData) else {
        fail("katalog/katalogschluessel.json fehlt.")
    }
    let key = privateKey(keyText)
    guard key.publicKey.rawRepresentation == certificate.catalogKey else { fail("Katalogschlüssel passt nicht zum Zertifikat.") }
    let previous = (try? Data(contentsOf: folder.appending(path: "katalog.json")))
        .flatMap { try? GalleryTrust.decoder().decode(SignedGalleryCatalog.self, from: $0) }
        .flatMap { try? GalleryTrust.decoder().decode(GalleryCatalog.self, from: $0.payload) }
    do {
        let catalog = try GalleryBuild.catalog(repo: repo, issued: Date(), previousSequence: previous?.sequence)
        let signed = try GallerySigner.sign(catalog, with: key, certificate: certificate)
        try GalleryTrust.encoder().encode(signed).write(to: folder.appending(path: "katalog.json"))
        print("Katalog \(catalog.sequence): \(catalog.modules.count) Module, \(catalog.blocked.count) gesperrt")
    } catch {
        fail(String(describing: error), code: 1)
    }
case "packages":
    guard arguments.count == 3 else { fail("Aufruf: odai-gallery packages <repo> <ordner>") }
    let repo = URL(filePath: arguments[1])
    do {
        let signed = try GalleryTrust.decoder().decode(SignedGalleryCatalog.self, from: Data(contentsOf: repo.appending(path: "katalog/katalog.json")))
        let catalog = try GalleryTrust.decoder().decode(GalleryCatalog.self, from: signed.payload)
        try GalleryBuild.copyPackages(of: catalog, repo: repo, to: URL(filePath: arguments[2]))
        print("Pakete: \(catalog.modules.count)")
    } catch {
        fail(String(describing: error), code: 1)
    }
default:
    fail("Aufruf: odai-gallery keygen | certify | build | packages")
}
