//
//  ContentView.swift
//  TexasEmu
//
//  Layout de 2 columnas (igual que el software oficial TI-Nspire CX CAS Student):
//    · Izquierda : teclado + touchpad
//    · Derecha   : barra horizontal de controles (Model / Files / Control / Status)
//                  encima de la pantalla principal de la calculadora.
//  No hay barra lateral (sidebar): todo el ancho se aprovecha para teclado y pantalla.
//

import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var engine = EmulatorEngine()
    @State private var showFileImporter = false
    @State private var importTarget: ImportTarget = .boot1
    @State private var showDebug = false
    @StateObject private var keyboardMapper = KeyboardMapperHolder()
    @StateObject private var docs = DocumentManager.shared
    @Environment(\.openWindow) private var openWindow
    @AppStorage("touchpadSpeed") private var touchpadSpeed = 2.0

    enum ImportTarget {
        case boot1, flash
    }

    var body: some View {
        ZStack {
            KeyboardHandler(engine: engine, mapper: keyboardMapper.mapper)
                .frame(width: 0, height: 0)

            GeometryReader { geo in
                let keypadW = min(max(240, geo.size.width * 0.34), geo.size.height * KeypadView.aspectRatio)

                HStack(alignment: .top, spacing: 14) {
                    // Columna 1: teclado completo + touchpad
                    KeypadView(engine: engine)
                        .frame(width: keypadW)
                        .frame(maxHeight: .infinity)

                    // Columna 2: controles apilados horizontalmente arriba + pantalla
                    VStack(spacing: 10) {
                        controlStrip

                        documentStatusLine

                        LCDView(engine: engine)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        if showDebug && !engine.debugLog.isEmpty {
                            GroupBox("Debug output") {
                                ScrollView {
                                    Text(engine.debugLog)
                                        .font(.system(.caption2, design: .monospaced))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .textSelection(.enabled)
                                }
                                .frame(maxHeight: 110)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .navigationTitle(windowTitle)
        .onAppear {
            Task { @MainActor in
                docs.attach(engine)
                engine.setTouchpadSpeed(1.0)   // la velocidad se aplica en el pad (ajuste "Cursor")
            }
        }

        .sheet(isPresented: $docs.showBrowser) {
            DocumentBrowserView(docs: docs)
        }
        // Arrastrar archivos .tns desde Finder a la ventana
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            handleDrop(providers)
        }
        .onReceive(NotificationCenter.default.publisher(for: .texasOpenTNS)) { _ in
            Task { @MainActor in
                if NSApp.keyWindow?.title.hasPrefix("Estudio") == true {
                    NotificationCenter.default.post(name: .studioOpen, object: nil)
                } else {
                    docs.openWithPanel()
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .texasSaveTNS)) { _ in
            if NSApp.keyWindow?.title.hasPrefix("Estudio") == true {
                NotificationCenter.default.post(name: .studioSave, object: nil)
            } else {
                docs.saveCurrent()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .texasShowDocuments)) { _ in
            if NSApp.keyWindow?.title.hasPrefix("Estudio") == true {
                NotificationCenter.default.post(name: .studioSaveAs, object: nil)
            } else {
                docs.openBrowser()
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.data, .item],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }

                let path = url.path
                switch importTarget {
                case .boot1:
                    engine.boot1Path = path
                    engine.statusMessage = "Boot1 selected"
                case .flash:
                    engine.flashPath = path
                    engine.statusMessage = "Flash selected"
                }
            case .failure(let error):
                engine.statusMessage = "File error: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Barra horizontal de controles

    private var controlStrip: some View {
        ViewThatFits(in: .horizontal) {
            stripContent
            ScrollView(.horizontal, showsIndicators: false) {
                stripContent
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var stripContent: some View {
        HStack(alignment: .top, spacing: 8) {
            card("TNS") { tnsBlock }
            card("Estudio") { studioBlock }
            card("Files") { filesBlock }
            card("Control") { controlBlock }
            card("Cursor") { cursorBlock }
            card("Status") { statusBlock }
                .frame(maxWidth: .infinity, alignment: .leading)
            card("Model") { modelPicker }
        }
    }

    private var cursorBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "hand.point.up.left")
                    .foregroundStyle(.secondary)
                Slider(value: $touchpadSpeed, in: 0.5...5.0)
                    .frame(width: 100)
                Text(String(format: "%.1fx", touchpadSpeed))
                    .font(.caption2.monospacedDigit())
                    .frame(width: 30, alignment: .trailing)
            }
            Text("Mueve la burbuja sobre el pad")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .controlSize(.small)
        .fixedSize()
        .help("Velocidad del cursor de la calculadora. Mueve el mouse sobre el pad (la burbuja azul es el dedo); clic en el centro = seleccionar, clic en los bordes = flechas.")
    }

    private var studioBlock: some View {
        Button {
            if let w = NSApp.windows.first(where: { $0.title.hasPrefix("Estudio") }) {
                w.makeKeyAndOrderFront(nil)
            } else {
                openWindow(id: "studio")
            }
        } label: {
            Label("Estudio TNS", systemImage: "chevron.left.forwardslash.chevron.right")
        }
        .controlSize(.small)
        .fixedSize()
        .help("Escribe programas Lua/Python, compílalos como .tns y pruébalos en el emulador")
    }

    private var windowTitle: String {
        if let doc = docs.openDocument {
            return "TexasEmu — \(doc.macURL.lastPathComponent)"
        }
        return "TexasEmu"
    }

    private var tnsBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Button {
                    docs.openWithPanel()
                } label: {
                    Label("Abrir .tns…", systemImage: "folder")
                }
                .help("Copia un .tns de tu Mac a la calculadora emulada (⌘O)")

                Button {
                    docs.saveCurrent()
                } label: {
                    Label("Guardar", systemImage: "square.and.arrow.down")
                }
                .help("Baja el documento de la calculadora y sobrescribe el .tns del Mac (⌘S)")
            }
            Button {
                docs.openBrowser()
            } label: {
                Label("Documentos…", systemImage: "list.bullet")
            }
            .help("Ver y guardar los documentos de la calculadora (⇧⌘S)")
        }
        .controlSize(.small)
        .fixedSize()
        .disabled(!engine.isRunning)
    }

    @ViewBuilder
    private var documentStatusLine: some View {
        if !docs.message.isEmpty || docs.pending > 0 {
            HStack(spacing: 8) {
                if docs.pending > 0 {
                    if let p = docs.progress {
                        ProgressView(value: p).frame(width: 80)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                Text(docs.message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer(minLength: 0)
                if !docs.message.isEmpty && docs.pending == 0 {
                    Button {
                        docs.message = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier("public.file-url") {
            handled = true
            provider.loadItem(forTypeIdentifier: "public.file-url", options: nil) { item, _ in
                var url: URL?
                if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else if let u = item as? URL {
                    url = u
                }
                guard let url = url else { return }
                DispatchQueue.main.async { docs.upload(urls: [url]) }
            }
        }
        return handled
    }

    private var modelPicker: some View {
        Picker("", selection: $engine.selectedModel) {
            ForEach(EmulatorEngine.CalcModel.allCases) { model in
                Text(model.rawValue).tag(model)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .controlSize(.small)
        .frame(width: 150)
        .disabled(engine.isRunning)
    }

    private var filesBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            fileRow(title: "Boot1", path: engine.boot1Path) {
                importTarget = .boot1
                showFileImporter = true
            }
            fileRow(title: "Flash", path: engine.flashPath) {
                importTarget = .flash
                showFileImporter = true
            }
        }
    }

    private var controlBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Button {
                    engine.start()
                } label: {
                    Label("Start", systemImage: "play.fill")
                }
                .disabled(engine.isRunning || engine.boot1Path.isEmpty || engine.flashPath.isEmpty)
                .keyboardShortcut("r", modifiers: [.command])

                Button {
                    engine.stop()
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                }
                .disabled(!engine.isRunning)

                Button {
                    engine.reset()
                } label: {
                    Label("Reset", systemImage: "arrow.counterclockwise")
                }
                .disabled(!engine.isRunning)
            }

            HStack(spacing: 6) {
                Toggle("Pause", isOn: Binding(
                    get: { engine.isPaused },
                    set: { _ in engine.togglePause() }
                ))
                .disabled(!engine.isRunning)

                Toggle("Turbo", isOn: Binding(
                    get: { engine.turboMode },
                    set: { _ in engine.toggleTurbo() }
                ))
                .disabled(!engine.isRunning)

                Button {
                    engine.saveSnapshot()
                } label: {
                    Label("Save…", systemImage: "square.and.arrow.down")
                }
                .disabled(!engine.isRunning)

                Button {
                    engine.loadSnapshot()
                } label: {
                    Label("Load…", systemImage: "square.and.arrow.up")
                }
            }
        }
        .controlSize(.small)
        .fixedSize()
    }

    private var statusBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(engine.statusMessage)
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .textSelection(.enabled)
                if engine.isBusy {
                    ProgressView().controlSize(.small)
                }
            }

            if engine.isRunning {
                Text(String(format: "Speed: %.0f %%", engine.speed * 100))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Toggle("Show debug log", isOn: $showDebug)
                .toggleStyle(.checkbox)
                .controlSize(.small)
        }
        .frame(minWidth: 110, maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Helpers

    @ViewBuilder
    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
            content()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.primary.opacity(0.10), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func fileRow(title: String, path: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .leading)
            Text(path.isEmpty ? "None selected" : URL(fileURLWithPath: path).lastPathComponent)
                .lineLimit(1)
                .truncationMode(.middle)
                .font(.caption)
                .frame(width: 100, alignment: .leading)
            Button("Choose…", action: action)
                .controlSize(.small)
        }
    }
}

#Preview {
    ContentView()
        .frame(width: 1100, height: 720)
}
