//
//  LunaBuilder.swift
//  TexasEmu
//
//  Convierte un programa Lua o Python (o XML de TI-Nspire) en un documento .tns usando Luna,
//  integrado como biblioteca C (Core/luna, licencia MPL 1.1). Funciona de forma nativa en ARM.
//

import Foundation

enum LunaBuilder {
    struct Result {
        let ok: Bool
        let log: String
    }

    // Luna guarda estado interno (archivo zip abierto): una conversion a la vez
    private static let lock = NSLock()

    /// inputs: .lua / .py / .xml / .bmp   ·   output: ruta del .tns
    static func build(inputs: [URL], output: URL) -> Result {
        lock.lock()
        defer { lock.unlock() }

        luna_clear_log()
        let args = ["luna"] + inputs.map { $0.path } + [output.path]
        var cArgs: [UnsafeMutablePointer<CChar>?] = args.map { strdup($0) }
        cArgs.append(nil)
        defer { for p in cArgs { free(p) } }

        let code = cArgs.withUnsafeMutableBufferPointer { buf in
            luna_main(Int32(args.count), buf.baseAddress)
        }
        let log = String(cString: luna_get_log())
        let exists = FileManager.default.fileExists(atPath: output.path)
        return Result(ok: code == 0 && exists, log: log)
    }
}
