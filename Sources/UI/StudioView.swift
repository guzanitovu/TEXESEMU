//
//  StudioView.swift
//  TexasEmu
//
//  Estudio TNS: ventana aparte para escribir programas Lua (o Python en CX II), empaquetarlos
//  como documento .tns con Luna y probarlos en el emulador.
//

import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension Notification.Name {
    static let studioOpen = Notification.Name("studioOpen")
    static let studioSave = Notification.Name("studioSave")
    static let studioSaveAs = Notification.Name("studioSaveAs")
}

// MARK: - Modelo

@MainActor
final class StudioModel: ObservableObject {
    @Published var text = StudioModel.luaTemplate
    @Published var kind: CodeLanguage = .lua
    @Published var fileURL: URL?
    @Published var isDirty = false
    @Published var log = "Escribe o pega tu programa y pulsa «Compilar → .tns» (⌘B)."
    @Published var isBuilding = false
    @Published var lastTNS: URL?

    private static let lastFileKey = "studioLastFile"
    private var compiledSummary = ""

    static let luaTemplate = """
    -- Mi primer programa para TI-Nspire (Lua)
    local texto = "Hola desde TexasEmu"

    function on.paint(gc)
        gc:setFont("sansserif", "b", 14)
        gc:drawString(texto, 10, 20, "top")
    end

    function on.charIn(ch)
        texto = "Pulsaste: " .. ch
        platform.window:invalidate()
    end

    """

    static let pythonTemplate = """
    # Programa Python para TI-Nspire CX II (sistema operativo 5.2 o superior)
    print("Hola desde TexasEmu")

    """

    init() {
        // Reabrir el ultimo archivo si sigue existiendo
        if let path = UserDefaults.standard.string(forKey: Self.lastFileKey),
           FileManager.default.fileExists(atPath: path) {
            load(URL(fileURLWithPath: path))
        }
    }

    var title: String {
        let name = fileURL?.lastPathComponent ?? "Sin título.\(kind.fileExtension)"
        return "Estudio TNS — \(name)\(isDirty ? " •" : "")"
    }

    var textBinding: Binding<String> {
        Binding(get: { self.text }, set: { newValue in
            if newValue != self.text {
                self.text = newValue
                self.isDirty = true
            }
        })
    }

    // MARK: Archivo

    func newDocument(_ kind: CodeLanguage) {
        guard confirmDiscard() else { return }
        self.kind = kind
        text = kind == .lua ? Self.luaTemplate : Self.pythonTemplate
        fileURL = nil
        lastTNS = nil
        isDirty = false
        log = "Documento nuevo (\(kind.label))."
    }

    func openDocument() {
        guard confirmDiscard() else { return }
        let panel = NSOpenPanel()
        panel.title = "Abrir programa"
        panel.allowedContentTypes = ["lua", "py"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { load(url) }
    }

    private func load(_ url: URL) {
        do {
            let s = try String(contentsOf: url, encoding: .utf8)
            text = s
            fileURL = url
            kind = url.pathExtension.lowercased() == "py" ? .python : .lua
            isDirty = false
            lastTNS = nil
            UserDefaults.standard.set(url.path, forKey: Self.lastFileKey)
            log = "Abierto: \(url.path)"
        } catch {
            log = "No se pudo abrir el archivo (¿está en UTF-8?): \(error.localizedDescription)"
        }
    }

    @discardableResult
    func save() -> Bool {
        guard let url = fileURL else { return saveAs() }
        return write(to: url)
    }

    @discardableResult
    func saveAs() -> Bool {
        let panel = NSSavePanel()
        panel.title = "Guardar programa"
        panel.nameFieldStringValue = fileURL?.lastPathComponent ?? "programa.\(kind.fileExtension)"
        panel.allowedContentTypes = [UTType(filenameExtension: kind.fileExtension)].compactMap { $0 }
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        if write(to: url) {
            fileURL = url
            return true
        }
        return false
    }

    private func write(to url: URL) -> Bool {
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            isDirty = false
            UserDefaults.standard.set(url.path, forKey: Self.lastFileKey)
            return true
        } catch {
            log = "No se pudo guardar: \(error.localizedDescription)"
            return false
        }
    }

    private func confirmDiscard() -> Bool {
        guard isDirty else { return true }
        let alert = NSAlert()
        alert.messageText = "Hay cambios sin guardar"
        alert.informativeText = "¿Quieres guardarlos antes de continuar?"
        alert.addButton(withTitle: "Guardar")
        alert.addButton(withTitle: "No guardar")
        alert.addButton(withTitle: "Cancelar")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return save()
        case .alertSecondButtonReturn: return true
        default: return false
        }
    }

    // MARK: Construir y probar

    func build(thenTestIn docs: DocumentManager?) {
        guard !isBuilding else { return }
        guard save(), let src = fileURL else { return }

        let out = src.deletingPathExtension().appendingPathExtension("tns")
        isBuilding = true
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).count
        let bytes = text.lengthOfBytes(using: .utf8)
        let firstLine = text.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? ""
        compiledSummary = "Código compilado: \(lines) líneas · primera línea: \(firstLine.prefix(70))"
        log = "Compilando \(src.lastPathComponent): \(lines) líneas, \(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))…"

        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                LunaBuilder.build(inputs: [src], output: out)
            }.value
            self?.finishBuild(result, output: out, docs: docs)
        }
    }

    private func finishBuild(_ result: LunaBuilder.Result, output: URL, docs: DocumentManager?) {
        isBuilding = false
        let details = result.log.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.ok {
            lastTNS = output
            let size = (try? FileManager.default.attributesOfItem(atPath: output.path)[.size] as? Int) ?? 0
            var text = "✓ Compilado: \(output.path) (\(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)))"
            if kind == .python { text += "\nRequiere TI-Nspire CX II con sistema operativo 5.2 o superior." }
            text += "\n" + compiledSummary
            log = text
            if let docs = docs {
                docs.upload(url: output)
                log += "\nEnviando al emulador… (si ese documento está abierto en la calculadora, ciérralo antes)"
            }
        } else {
            lastTNS = nil
            log = "✗ No se pudo compilar.\n" + details
        }
    }

    func revealInFinder() {
        if let url = lastTNS ?? fileURL {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }
}

// MARK: - Vista

struct StudioView: View {
    @ObservedObject var docs: DocumentManager
    @StateObject private var model = StudioModel()
    @AppStorage("studioShowColors") private var showColors = true
    @AppStorage("studioShowLineNumbers") private var showLineNumbers = true

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()

            CodeEditor(text: model.textBinding, language: model.kind,
                       showColors: showColors, showLineNumbers: showLineNumbers)

            Divider()
            logPanel
        }
        .frame(minWidth: 680, minHeight: 480)
        .navigationTitle(model.title)
        .onReceive(NotificationCenter.default.publisher(for: .studioOpen)) { _ in
            Task { @MainActor in model.openDocument() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .studioSave)) { _ in
            Task { @MainActor in model.save() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .studioSaveAs)) { _ in
            Task { @MainActor in model.saveAs() }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Menu {
                Button("Programa Lua") { model.newDocument(.lua) }
                Button("Programa Python (CX II · SO ≥ 5.2)") { model.newDocument(.python) }
            } label: {
                Label("Nuevo", systemImage: "doc.badge.plus")
            }
            .fixedSize()

            Button { model.openDocument() } label: { Label("Abrir…", systemImage: "folder") }
            Button { model.save() } label: { Label("Guardar", systemImage: "square.and.arrow.down") }
                .keyboardShortcut("s", modifiers: [.command, .option])
                .help("Guardar (también ⌘S con esta ventana activa)")

            Divider().frame(height: 18)

            Button { model.build(thenTestIn: nil) } label: {
                Label("Compilar → .tns", systemImage: "hammer.fill")
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut("b", modifiers: [.command])
            .disabled(model.isBuilding)
            .help("Guarda el código y crea el documento .tns junto al archivo (⌘B)")

            Button { model.build(thenTestIn: docs) } label: {
                Label("Compilar y probar", systemImage: "play.rectangle.fill")
            }
            .keyboardShortcut("b", modifiers: [.command, .shift])
            .disabled(model.isBuilding)
            .help("Compila el .tns y lo envía al emulador (el emulador debe estar iniciado). Ábrelo en Documentos ▸ Mis documentos")

            Button { model.revealInFinder() } label: { Label("Mostrar", systemImage: "magnifyingglass") }
                .help("Mostrar en Finder")

            Spacer()

            if model.isBuilding { ProgressView().controlSize(.small) }

            Toggle("Colores", isOn: $showColors)
                .toggleStyle(.checkbox)
                .help("Resaltado de sintaxis (solo cambia el color del texto)")
            Toggle("Líneas", isOn: $showLineNumbers)
                .toggleStyle(.checkbox)
                .help("Numeración de líneas")

            Text(model.kind.label)
                .font(.caption)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.accentColor.opacity(0.15)))
        }
        .controlSize(.small)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var logPanel: some View {
        VStack(alignment: .leading, spacing: 4) {
            ScrollView {
                Text(model.log)
                    .font(.system(.caption, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(height: 78)

            if !docs.message.isEmpty {
                Text("Emulador: \(docs.message)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
