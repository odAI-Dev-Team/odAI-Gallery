import Foundation
import ModuleFormat

// Prüfprogramm für Module, auch für den Prüf-Ablauf der Galerie: liest nur, führt nichts aus.
// odai-module-check <Paketordner> [--json] [--markdown <Datei>]
// odai-module-check <Paketordner> --checksums   Prüfsummen für "files" in modul.json ausgeben
// Rückgabe 0: bestanden, 1: nicht bestanden, 2: Aufruf falsch.
let arguments = Array(CommandLine.arguments.dropFirst())
guard let path = arguments.first, !path.hasPrefix("-") else {
    FileHandle.standardError.write(Data("Aufruf: odai-module-check <Paketordner> [--json] [--markdown <Datei>]\n".utf8))
    exit(2)
}
var isFolder: ObjCBool = false
guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue else {
    FileHandle.standardError.write(Data("Kein Ordner: \(path)\n".utf8))
    exit(2)
}
if arguments.contains("--checksums") {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    print(String(decoding: (try? encoder.encode(ModuleCheck.checksums(URL(filePath: path)))) ?? Data(), as: UTF8.self))
    exit(0)
}
let report = ModuleCheck.check(URL(filePath: path))
if arguments.contains("--json") {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    print(String(decoding: (try? encoder.encode(report)) ?? Data(), as: UTF8.self))
} else {
    print(report.markdown, terminator: "")
}
if let index = arguments.firstIndex(of: "--markdown"), arguments.indices.contains(index + 1) {
    try? report.markdown.write(toFile: arguments[index + 1], atomically: true, encoding: .utf8)
}
exit(report.passed ? 0 : 1)
