//
//  TexasEmuApp.swift
//  TexasEmu – Native TI-Nspire emulator for macOS
//

import SwiftUI

@main
struct TexasEmuApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 900, minHeight: 600)
        }
        .windowStyle(.automatic)
        .defaultSize(width: 1220, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Abrir .tns…") { NotificationCenter.default.post(name: .texasOpenTNS, object: nil) }
                    .keyboardShortcut("o", modifiers: [.command])
                Button("Guardar en el Mac") { NotificationCenter.default.post(name: .texasSaveTNS, object: nil) }
                    .keyboardShortcut("s", modifiers: [.command])
                Button("Documentos de la calculadora…") { NotificationCenter.default.post(name: .texasShowDocuments, object: nil) }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
            }
            CommandMenu("Emulator") {
                Button("Start") { NotificationCenter.default.post(name: .texasStart, object: nil) }
                    .keyboardShortcut("r", modifiers: [.command])
                Button("Stop") { NotificationCenter.default.post(name: .texasStop, object: nil) }
                Divider()
                Button("Save Snapshot…") { NotificationCenter.default.post(name: .texasSaveSnap, object: nil) }
                Button("Load Snapshot…") { NotificationCenter.default.post(name: .texasLoadSnap, object: nil) }
            }
        }

        // Ventana aparte (secundaria: no se abre al iniciar) para escribir y compilar programas .tns
        WindowGroup("Estudio TNS", id: "studio") {
            StudioView(docs: DocumentManager.shared)
        }
        .defaultSize(width: 900, height: 680)
    }
}

extension Notification.Name {
    static let texasOpenTNS = Notification.Name("texasOpenTNS")
    static let texasSaveTNS = Notification.Name("texasSaveTNS")
    static let texasShowDocuments = Notification.Name("texasShowDocuments")
    static let texasStart = Notification.Name("texasStart")
    static let texasStop = Notification.Name("texasStop")
    static let texasSaveSnap = Notification.Name("texasSaveSnap")
    static let texasLoadSnap = Notification.Name("texasLoadSnap")
}
