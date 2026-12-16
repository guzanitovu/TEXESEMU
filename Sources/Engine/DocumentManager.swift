//
//  DocumentManager.swift
//  TexasEmu
//
//  Abrir / guardar archivos .tns entre el Mac y la calculadora emulada.
//
//  Igual que el software oficial, los .tns NO se "abren" directamente: se copian por el
//  enlace USB emulado a la memoria de la calculadora (/documents) y viceversa.
//   · Abrir  = Mac → calculadora   (fb_put_file)
//   · Guardar = calculadora → Mac  (fb_get_file), sobrescribiendo el original con copia de seguridad
//

import SwiftUI
import AppKit
import Combine
import UniformTypeIdentifiers

// MARK: - Modelo de una entrada del explorador de la calculadora

struct RemoteEntry: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let size: UInt32
    let isDir: Bool
}

// MARK: - Registro de operaciones (los callbacks de C no pueden capturar contexto)

private final class OpRegistry: @unchecked Sendable {
    static let shared = OpRegistry()

    private let lock = NSLock()
    private var nextID = 1
    private var progress: [Int: (Int) -> Void] = [:]
    private var dirs: [Int: (String?, UInt32, Bool, Bool, Bool) -> Void] = [:]

    func addProgress(_ h: @escaping (Int) -> Void) -> Int {
        lock.lock(); defer { lock.unlock() }
        let id = nextID; nextID += 1
        progress[id] = h
        return id
    }
    func addDir(_ h: @escaping (String?, UInt32, Bool, Bool, Bool) -> Void) -> Int {
        lock.lock(); defer { lock.unlock() }
        let id = nextID; nextID += 1
        dirs[id] = h
        return id
    }
    func progressHandler(_ id: Int) -> ((Int) -> Void)? {
        lock.lock(); defer { lock.unlock() }
        return progress[id]
    }
    func dirHandler(_ id: Int) -> ((String?, UInt32, Bool, Bool, Bool) -> Void)? {
        lock.lock(); defer { lock.unlock() }
        return dirs[id]
    }
    func removeProgress(_ id: Int) {
        lock.lock(); defer { lock.unlock() }
        progress[id] = nil
    }
    func removeDir(_ id: Int) {
        lock.lock(); defer { lock.unlock() }
        dirs[id] = nil
    }
}

private func opPointer(_ id: Int) -> UnsafeMutableRawPointer? {
    UnsafeMutableRawPointer(bitPattern: id)
}

// Se llaman desde el hilo del emulador.
private let progressTrampoline: FBProgressCallback = { p, user in
    guard let user = user else { return }
    let id = Int(bitPattern: user)
    let reg = OpRegistry.shared
    let handler = reg.progressHandler(id)
    if p < 0 || p >= 100 { reg.removeProgress(id) }
    handler?(Int(p))
}

private let dirTrampoline: FBDirCallback = { name, size, isDir, isEnd, isError, user in
    guard let user = user else { return }
    let id = Int(bitPattern: user)
    let reg = OpRegistry.shared
    let handler = reg.dirHandler(id)
    let str = name.map { String(cString: $0) }
    if isEnd { reg.removeDir(id) }
    handler?(str, size, isDir, isEnd, isError)
}

// MARK: - Gestor

// Nota de hilos: todo el estado se modifica en el hilo principal (los callbacks del emulador
// saltan con DispatchQueue.main.async). Solo los metodos que usan AppKit llevan @MainActor.
final class DocumentManager: ObservableObject {
    /// Instancia compartida con la ventana del Estudio TNS
    static let shared = DocumentManager()


    struct OpenDocument: Equatable {
        var macURL: URL
        var remotePath: String
    }

    /// La raiz del enlace USB ya ES la carpeta "documents" de la calculadora: la propia
    /// calculadora antepone "/documents" a la ruta recibida. Si enviaramos "/documents/x.tns"
    /// acabaria en "/documents/documents/x.tns" (carpeta inexistente) y la transferencia fallaria.
    static let defaultFolder = "/"

    @Published var message: String = ""
    @Published var pending: Int = 0                 // operaciones en curso
    @Published var progress: Double? = nil          // 0…1 de la operacion actual
    @Published var openDocument: OpenDocument? = nil
    @Published var showBrowser = false
    @Published var currentFolder: String = DocumentManager.defaultFolder
    @Published var entries: [RemoteEntry] = []
    @Published var isListing = false

    private var runningObserver: AnyCancellable?
    private var statusObserver: AnyCancellable?
    private var debugObserver: AnyCancellable?
    private var runningFlag = false
    private var lastStatus = ""
    private var lastDebug = ""
    private var scopedURL: URL?

    @MainActor
    func attach(_ engine: EmulatorEngine) {
        runningFlag = engine.isRunning
        runningObserver = engine.$isRunning.sink { [weak self] value in
            self?.runningFlag = value
        }
        // Para poder explicar POR QUE falla una transferencia
        statusObserver = engine.$statusMessage.sink { [weak self] value in
            self?.lastStatus = value
        }
        debugObserver = engine.$debugLog.sink { [weak self] value in
            self?.lastDebug = value
        }
    }

    var isEmulatorRunning: Bool { runningFlag }

    // MARK: Abrir (Mac → calculadora)

    @MainActor
    func openWithPanel() {
        guard requireRunning() else { return }
        let panel = NSOpenPanel()
        panel.title = "Abrir documento TI-Nspire"
        panel.message = "Elige uno o más archivos .tns. Se copiarán a la calculadora emulada."
        panel.allowedContentTypes = [UTType(filenameExtension: "tns")].compactMap { $0 }
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        if panel.runModal() == .OK {
            upload(urls: panel.urls)
        }
    }

    func upload(urls: [URL]) {
        let tns = urls.filter { $0.pathExtension.lowercased() == "tns" }
        guard !tns.isEmpty else {
            message = "Solo se pueden abrir archivos .tns"
            return
        }
        for url in tns { upload(url: url) }
    }

    func upload(url: URL) {
        guard requireRunning() else { return }

        let name = url.lastPathComponent
        let remote = remotePath(forName: name)
        let access = url.startAccessingSecurityScopedResource()

        // 1) Copia de trabajo en la carpeta temporal de la app. Leer el archivo aqui (hilo
        //    principal) evita problemas de permisos de macOS (Documentos, Escritorio,
        //    Descargas…) que si no ocurririan dentro del hilo del emulador, y fija el
        //    contenido a enviar aunque modifiques el original durante la transferencia.
        let staged: URL
        do {
            let data = try Data(contentsOf: url)
            guard !data.isEmpty else {
                if access { url.stopAccessingSecurityScopedResource() }
                message = "«\(name)» está vacío."
                return
            }
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("TexasEmuStage", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            staged = dir.appendingPathComponent("\(UUID().uuidString).tns")
            try data.write(to: staged)
        } catch {
            if access { url.stopAccessingSecurityScopedResource() }
            message = "No se pudo leer «\(name)» en el Mac: \(error.localizedDescription). Si macOS pidió permiso para acceder a la carpeta, acéptalo y vuelve a intentar."
            return
        }

        pending += 1
        progress = 0
        message = "Enviando «\(name)» a la calculadora… (la primera operación puede tardar mientras se conecta)"
        sendStaged(staged, original: url, remote: remote, access: access, attempt: 1)
    }

    private func sendStaged(_ staged: URL, original url: URL, remote: String, access: Bool, attempt: Int) {
        let id = OpRegistry.shared.addProgress { [weak self] p in
            DispatchQueue.main.async {
                self?.uploadProgress(p, staged: staged, original: url, remote: remote,
                                     access: access, attempt: attempt)
            }
        }
        staged.path.withCString { l in
            remote.withCString { r in
                fb_put_file(l, r, progressTrampoline, opPointer(id))
            }
        }
    }

    private func uploadProgress(_ p: Int, staged: URL, original url: URL, remote: String,
                                access: Bool, attempt: Int) {
        if p >= 0 && p < 100 {
            progress = Double(p) / 100
            return
        }

        if p >= 100 {
            pending = max(0, pending - 1)
            progress = nil
            try? FileManager.default.removeItem(at: staged)
            // Mantener acceso al archivo del Mac mientras sea el documento activo
            if let old = scopedURL { old.stopAccessingSecurityScopedResource() }
            scopedURL = access ? url : nil
            openDocument = OpenDocument(macURL: url, remotePath: remote)
            message = "«\(url.lastPathComponent)» está en la calculadora. Ábrelo desde Documentos ▸ Mis documentos."
            if showBrowser { refreshListing() }
            return
        }

        // Error. El primer fallo suele deberse a que el enlace USB se estaba (re)conectando:
        // se reintenta una vez automaticamente.
        if attempt < 2 {
            message = "Reintentando el envío de «\(url.lastPathComponent)»…"
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self = self else { return }
                if self.runningFlag {
                    self.sendStaged(staged, original: url, remote: remote, access: access, attempt: attempt + 1)
                } else {
                    self.failUpload(staged: staged, url: url, access: access, code: p)
                }
            }
            return
        }
        failUpload(staged: staged, url: url, access: access, code: p)
    }

    private func failUpload(staged: URL, url: URL, access: Bool, code: Int) {
        pending = max(0, pending - 1)
        progress = nil
        try? FileManager.default.removeItem(at: staged)
        if access { url.stopAccessingSecurityScopedResource() }

        // Dar un instante para que lleguen los mensajes del nucleo antes de leerlos
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self = self else { return }
            let name = url.lastPathComponent
            var text: String
            if !self.runningFlag {
                text = "El emulador se detuvo durante el envío de «\(name)»."
            } else {
                text = "No se pudo enviar «\(name)» (código \(code)). Espera a ver la pantalla principal, pulsa Reset si hace falta y vuelve a intentarlo."
            }
            let detail = self.diagnosticTail()
            if !detail.isEmpty { text += " Detalle: \(detail)" }
            self.message = text
        }
    }

    /// Ultimas lineas relevantes del nucleo (errores de usblink / envio).
    private func diagnosticTail() -> String {
        let keys = ["usblink", "send", "error", "fail", "File", "Could not", "Ignoring"]
        let lines = lastDebug.split(separator: "\n").map(String.init)
            .filter { line in keys.contains { line.localizedCaseInsensitiveContains($0) } }
        var parts = Array(lines.suffix(2))
        let status = lastStatus.trimmingCharacters(in: .whitespacesAndNewlines)
        if !status.isEmpty, !status.hasPrefix("Emulation") { parts.append(status) }
        return parts.joined(separator: " · ")
    }

    // MARK: Guardar (calculadora → Mac)

    /// ⌘S: baja el documento activo y sobrescribe el .tns original en el Mac.
    func saveCurrent() {
        guard requireRunning() else { return }
        guard let doc = openDocument else {
            message = "Elige en la lista el documento que quieres guardar en el Mac."
            openBrowser()
            return
        }
        download(remote: doc.remotePath, to: doc.macURL, makeActive: true)
    }

    @MainActor
    func saveToMacWithPanel(_ entry: RemoteEntry) {
        let panel = NSSavePanel()
        panel.title = "Guardar documento TI-Nspire"
        panel.nameFieldStringValue = entry.name
        panel.allowedContentTypes = [UTType(filenameExtension: "tns")].compactMap { $0 }
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            download(remote: remotePath(entry), to: url, makeActive: true)
        }
    }

    private func download(remote: String, to dest: URL, makeActive: Bool) {
        guard requireRunning() else { return }

        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("texasemu-\(UUID().uuidString).tns")
        let name = dest.lastPathComponent

        pending += 1
        progress = 0
        message = "Guardando «\(name)» en el Mac…"

        let id = OpRegistry.shared.addProgress { [weak self] p in
            DispatchQueue.main.async {
                self?.downloadProgress(p, tmp: tmp, dest: dest, remote: remote, makeActive: makeActive)
            }
        }
        remote.withCString { r in
            tmp.path.withCString { l in
                fb_get_file(r, l, progressTrampoline, opPointer(id))
            }
        }
    }

    private func downloadProgress(_ p: Int, tmp: URL, dest: URL, remote: String, makeActive: Bool) {
        if p >= 0 && p < 100 {
            progress = Double(p) / 100
            return
        }
        pending = max(0, pending - 1)
        progress = nil

        guard p >= 100 else {
            try? FileManager.default.removeItem(at: tmp)
            message = "No se pudo bajar «\(remote)». ¿Guardaste el documento en la calculadora (ctrl+S)?"
            return
        }

        do {
            let backup = try finalizeDownload(tmp: tmp, dest: dest)
            if makeActive {
                openDocument = OpenDocument(macURL: dest, remotePath: remote)
            }
            var text = "Guardado en el Mac: \(dest.lastPathComponent)"
            if backup { text += " (copia de seguridad de la versión anterior creada)" }
            message = text
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            message = "No se pudo escribir el archivo en el Mac: \(error.localizedDescription)"
        }
    }

    /// Reemplaza el destino con lo descargado. Devuelve true si hizo copia de seguridad.
    private func finalizeDownload(tmp: URL, dest: URL) throws -> Bool {
        let fm = FileManager.default
        let attrs = try fm.attributesOfItem(atPath: tmp.path)
        let size = (attrs[.size] as? NSNumber)?.intValue ?? 0
        guard size > 0 else {
            throw NSError(domain: "TexasEmu", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "El archivo descargado está vacío."])
        }

        var madeBackup = false
        if fm.fileExists(atPath: dest.path) {
            madeBackup = backupExisting(dest)
            _ = try fm.replaceItemAt(dest, withItemAt: tmp)
        } else {
            try fm.moveItem(at: tmp, to: dest)
        }
        return madeBackup
    }

    private func backupExisting(_ url: URL) -> Bool {
        let fm = FileManager.default
        guard let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return false }
        let dir = support.appendingPathComponent("TexasEmu/Backups", isDirectory: true)
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let f = DateFormatter()
            f.dateFormat = "yyyyMMdd-HHmmss"
            let base = url.deletingPathExtension().lastPathComponent
            let target = dir.appendingPathComponent("\(base)-\(f.string(from: Date())).tns")
            try fm.copyItem(at: url, to: target)
            return true
        } catch {
            return false
        }
    }

    // MARK: Explorador de la calculadora

    func openBrowser() {
        showBrowser = true
        refreshListing()
    }

    func remotePath(_ entry: RemoteEntry) -> String {
        remotePath(forName: entry.name)
    }

    func remotePath(forName name: String) -> String {
        currentFolder == "/" ? "/\(name)" : "\(currentFolder)/\(name)"
    }

    func refreshListing() {
        guard requireRunning() else { return }
        isListing = true
        pending += 1
        let folder = currentFolder
        var collected: [RemoteEntry] = []

        let id = OpRegistry.shared.addDir { [weak self] name, size, isDir, isEnd, isError in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if !isEnd {
                    if let name = name, name != ".", name != ".." {
                        collected.append(RemoteEntry(name: name, size: size, isDir: isDir))
                    }
                    return
                }
                self.pending = max(0, self.pending - 1)
                self.isListing = false
                if isError {
                    self.message = "No se pudo leer «\(folder)» en la calculadora."
                } else if folder == self.currentFolder {
                    self.entries = collected.sorted {
                        if $0.isDir != $1.isDir { return $0.isDir }
                        return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                    }
                }
            }
        }
        folder.withCString { fb_list_dir($0, dirTrampoline, opPointer(id)) }
    }

    func enter(_ entry: RemoteEntry) {
        guard entry.isDir else { return }
        currentFolder = remotePath(entry)
        entries = []
        refreshListing()
    }

    func goUp() {
        guard currentFolder != "/" else { return }
        var parts = currentFolder.split(separator: "/").map(String.init)
        parts.removeLast()
        currentFolder = parts.isEmpty ? "/" : "/" + parts.joined(separator: "/")
        entries = []
        refreshListing()
    }

    @MainActor
    func delete(_ entry: RemoteEntry) {
        guard requireRunning() else { return }
        let alert = NSAlert()
        alert.messageText = "¿Eliminar «\(entry.name)» de la calculadora?"
        alert.informativeText = "Esto borra el archivo de la memoria de la calculadora emulada. No afecta a archivos en tu Mac."
        alert.addButton(withTitle: "Eliminar")
        alert.addButton(withTitle: "Cancelar")
        alert.alertStyle = .warning
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let remote = remotePath(entry)
        pending += 1
        let id = OpRegistry.shared.addProgress { [weak self] p in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if p >= 0 && p < 100 { return }
                self.pending = max(0, self.pending - 1)
                if p >= 100 {
                    if self.openDocument?.remotePath == remote { self.openDocument = nil }
                    self.message = "«\(entry.name)» eliminado de la calculadora."
                    self.refreshListing()
                } else {
                    self.message = "No se pudo eliminar «\(entry.name)»."
                }
            }
        }
        remote.withCString { fb_delete_path($0, entry.isDir, progressTrampoline, opPointer(id)) }
    }

    // MARK: Utilidades

    private func requireRunning() -> Bool {
        guard isEmulatorRunning else {
            message = "Inicia el emulador (Start) antes de abrir o guardar archivos."
            return false
        }
        return true
    }
}

// MARK: - Vista: documentos de la calculadora

struct DocumentBrowserView: View {
    @ObservedObject var docs: DocumentManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            // Cabecera
            HStack(spacing: 8) {
                Button {
                    docs.goUp()
                } label: {
                    Image(systemName: "chevron.up")
                }
                .disabled(docs.currentFolder == "/")
                .help("Carpeta superior")

                Text(docs.currentFolder)
                    .font(.system(.body, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.head)

                Spacer()

                if docs.isListing { ProgressView().controlSize(.small) }

                Button {
                    docs.refreshListing()
                } label: {
                    Label("Actualizar", systemImage: "arrow.clockwise")
                }

                Button {
                    docs.openWithPanel()
                } label: {
                    Label("Subir .tns…", systemImage: "square.and.arrow.up")
                }
            }
            .padding(12)

            Divider()

            if docs.entries.isEmpty {
                VStack(spacing: 6) {
                    Spacer()
                    Text(docs.isListing ? "Leyendo la calculadora…" : "Carpeta vacía")
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                List(docs.entries) { entry in
                    HStack(spacing: 10) {
                        Image(systemName: entry.isDir ? "folder.fill" : "doc.text")
                            .foregroundStyle(entry.isDir ? Color.accentColor : Color.secondary)
                            .frame(width: 18)

                        Text(entry.name)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        if docs.openDocument?.remotePath == docs.remotePath(entry) {
                            Text("activo")
                                .font(.caption2)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.accentColor.opacity(0.2)))
                        }

                        Spacer()

                        if !entry.isDir {
                            Text(ByteCountFormatter.string(fromByteCount: Int64(entry.size), countStyle: .file))
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            Button("Guardar en el Mac…") { docs.saveToMacWithPanel(entry) }
                                .controlSize(.small)
                        }

                        Button(role: .destructive) {
                            docs.delete(entry)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .controlSize(.small)
                        .help("Eliminar de la calculadora")
                    }
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { docs.enter(entry) }
                }
            }

            Divider()

            HStack {
                Text(docs.message.isEmpty
                     ? "Recuerda guardar primero en la calculadora (ctrl+S) para que el archivo se actualice."
                     : docs.message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer()
                Button("Cerrar") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(12)
        }
        .frame(minWidth: 620, minHeight: 420)
    }
}
