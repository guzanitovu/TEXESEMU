//
//  EmulatorEngine.swift
//  FirebirdNative
//
//  ObservableObject that owns the C++ bridge and exposes state to SwiftUI.
//

import Foundation
import SwiftUI
import Combine
import AppKit

/// Zonas del touchpad (para resaltar la flecha pulsada, con mouse o con el teclado)
enum PadZone {
    case up, down, left, right, center
}

@MainActor
final class EmulatorEngine: ObservableObject {

    // MARK: - Published state

    @Published var isRunning = false
    @Published var keyboardPadZone: PadZone? = nil   // flecha pulsada con el teclado
    @Published var isPaused = false
    @Published var isBusy = false
    @Published var turboMode = false
    @Published var speed: Double = 0
    @Published var statusMessage: String = "Ready – select Boot1 + Flash"
    @Published var debugLog: String = ""
    @Published var lcdImage: CGImage? = nil

    private enum PrefKeys {
        static let boot1Path = "TexasEmu.boot1Path"
        static let flashPath = "TexasEmu.flashPath"
        static let selectedModel = "TexasEmu.selectedModel"
    }

    // Paths
    @Published var boot1Path: String = "" {
        didSet {
            UserDefaults.standard.set(boot1Path, forKey: PrefKeys.boot1Path)
        }
    }
    @Published var flashPath: String = "" {
        didSet {
            UserDefaults.standard.set(flashPath, forKey: PrefKeys.flashPath)
        }
    }
    @Published var lastSnapshotPath: String = ""

    // Model
    enum CalcModel: String, CaseIterable, Identifiable {
        case clickpad     = "Clickpad / Touchpad"
        case casPlus      = "CAS+"
        case cx           = "CX"
        case cxCAS        = "CX CAS"
        case cxII         = "CX II"
        case cxIICAS      = "CX II CAS"
        case cxIIT        = "CX II-T"

        var id: String { rawValue }

        var productId: UInt32 {
            switch self {
            case .clickpad:  return 0x0E0
            case .casPlus:   return 0x0C0
            case .cx:        return 0x0F0
            case .cxCAS:     return 0x100
            case .cxII:      return 0x1C0
            case .cxIICAS:   return 0x1D0
            case .cxIIT:     return 0x1E0
            }
        }
    }

    @Published var selectedModel: CalcModel = .cxIICAS {
        didSet {
            fb_set_product(selectedModel.productId)
            UserDefaults.standard.set(selectedModel.rawValue, forKey: PrefKeys.selectedModel)
        }
    }

    // Internal
    private let lcdWidth = Int(FB_LCD_WIDTH)
    private let lcdHeight = Int(FB_LCD_HEIGHT)
    private var selfPtr: UnsafeMutableRawPointer?

    // MARK: - Init / Deinit

    init() {
        selfPtr = Unmanaged.passUnretained(self).toOpaque()

        var callbacks = FBCallbacks()
        callbacks.onFrame = { pixels, width, height, context in
            guard let context = context else { return }
            let engine = Unmanaged<EmulatorEngine>.fromOpaque(context).takeUnretainedValue()
            engine.handleFrame(pixels: pixels, width: Int(width), height: Int(height))
        }
        callbacks.onStatus = { message, context in
            guard let context = context, let message = message else { return }
            let engine = Unmanaged<EmulatorEngine>.fromOpaque(context).takeUnretainedValue()
            let str = String(cString: message)
            Task { @MainActor in
                engine.statusMessage = str
            }
        }
        callbacks.onSpeed = { speed, context in
            guard let context = context else { return }
            let engine = Unmanaged<EmulatorEngine>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor in
                engine.speed = speed
            }
        }
        callbacks.onBusy = { busy, context in
            guard let context = context else { return }
            let engine = Unmanaged<EmulatorEngine>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor in
                engine.isBusy = busy
            }
        }
        callbacks.onDebug = { text, context in
            guard let context = context, let text = text else { return }
            let engine = Unmanaged<EmulatorEngine>.fromOpaque(context).takeUnretainedValue()
            let str = String(cString: text)
            Task { @MainActor in
                engine.debugLog += str
                if engine.debugLog.count > 12000 {
                    engine.debugLog = String(engine.debugLog.suffix(8000))
                }
            }
        }
        callbacks.context = selfPtr

        fb_init(&callbacks)

        let defaults = UserDefaults.standard
        if let savedModel = defaults.string(forKey: PrefKeys.selectedModel),
           let model = CalcModel(rawValue: savedModel) {
            selectedModel = model
        }
        if let savedBoot1 = defaults.string(forKey: PrefKeys.boot1Path),
           FileManager.default.fileExists(atPath: savedBoot1) {
            boot1Path = savedBoot1
        }
        if let savedFlash = defaults.string(forKey: PrefKeys.flashPath),
           FileManager.default.fileExists(atPath: savedFlash) {
            flashPath = savedFlash
        }
        if !boot1Path.isEmpty && !flashPath.isEmpty {
            statusMessage = "Ready – press Start (⌘R)"
        }

        fb_set_product(selectedModel.productId)
    }

    deinit {
        fb_shutdown()
    }

    // MARK: - Control

    func start() {
        guard !boot1Path.isEmpty, !flashPath.isEmpty else {
            statusMessage = "Select Boot1 and Flash files first"
            return
        }

        // Make sure product is set before starting
        fb_set_product(selectedModel.productId)

        let ok = boot1Path.withCString { b1 in
            flashPath.withCString { fl in
                fb_start(b1, fl, nil)
            }
        }

        if ok {
            isRunning = true
            isPaused = false
            statusMessage = "Starting \(selectedModel.rawValue)…"
        } else {
            statusMessage = "Failed to start emulation"
        }
    }

    func stop() {
        fb_stop()
        isRunning = false
        isPaused = false
        statusMessage = "Stopped"
    }

    func reset() {
        fb_reset()
        statusMessage = "Reset sent"
    }

    func togglePause() {
        isPaused.toggle()
        fb_set_paused(isPaused)
        statusMessage = isPaused ? "Paused" : "Running"
    }

    func toggleTurbo() {
        turboMode.toggle()
        fb_set_turbo(turboMode)
    }

    // MARK: - Snapshots

    func saveSnapshot() {
        guard isRunning else {
            statusMessage = "Emulator is not running"
            return
        }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.data]
        panel.nameFieldStringValue = "snapshot.fb"
        panel.title = "Save Snapshot"
        panel.message = "Choose where to save the current state"

        if panel.runModal() == .OK, let url = panel.url {
            let path = url.path
            let ok = path.withCString { fb_suspend($0) }
            if ok {
                lastSnapshotPath = path
                statusMessage = "Snapshot saved"
            } else {
                statusMessage = "Failed to save snapshot"
            }
        }
    }

    func loadSnapshot() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.title = "Load Snapshot"
        panel.message = "Select a previously saved Firebird snapshot"

        if panel.runModal() == .OK, let url = panel.url {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }

            let path = url.path
            statusMessage = "Loading snapshot…"

            // Resume will stop any running session and start with the snapshot
            let ok = path.withCString { fb_resume($0) }
            if ok {
                lastSnapshotPath = path
                isRunning = true
                isPaused = false
                // Boot1/Flash paths are restored by the core from the snapshot header
                statusMessage = "Resuming snapshot…"
            } else {
                statusMessage = "Failed to load snapshot"
                isRunning = false
            }
        }
    }

    // MARK: - Input

    func keyDown(row: Int, col: Int) {
        fb_key_down(Int32(row), Int32(col))
    }

    func keyUp(row: Int, col: Int) {
        fb_key_up(Int32(row), Int32(col))
    }

    /// Velocidad del cursor de la calculadora al mover el "dedo" (burbuja azul). 1.0 = original.
    func setTouchpadSpeed(_ speed: Double) {
        fb_set_touchpad_speed(Float(speed))
    }

    /// Si las flechas arriba/abajo salen invertidas en la calculadora, cambia este valor.
    /// true  → y = 0 es el borde SUPERIOR del pad (coordenadas de pantalla).
    static let touchpadYTopIsZero = true

    /// x, y normalizados 0…1 con y = 0 ARRIBA (coordenadas de pantalla / vista).
    func touchpad(x: CGFloat, y: CGFloat, contact: Bool, down: Bool) {
        let nx = max(0, min(1, x))
        var ny = max(0, min(1, y))
        if !Self.touchpadYTopIsZero { ny = 1 - ny }
        fb_touchpad(Float(nx), Float(ny), contact, down)
    }

    // MARK: - Frame handling

    nonisolated private func handleFrame(pixels: UnsafePointer<UInt16>?, width: Int, height: Int) {
        guard let pixels = pixels, width > 0, height > 0 else { return }

        let count = width * height
        var buffer = [UInt16](repeating: 0, count: count)
        buffer.withUnsafeMutableBufferPointer { dest in
            dest.baseAddress!.update(from: pixels, count: count)
        }

        // RGB565 → RGBA8888
        var rgba = [UInt8](repeating: 0, count: count * 4)
        for i in 0..<count {
            let p = buffer[i]
            let r = UInt8(((p >> 11) & 0x1F) << 3)
            let g = UInt8(((p >> 5)  & 0x3F) << 2)
            let b = UInt8((p & 0x1F) << 3)
            rgba[i*4 + 0] = r
            rgba[i*4 + 1] = g
            rgba[i*4 + 2] = b
            rgba[i*4 + 3] = 255
        }

        guard let provider = CGDataProvider(data: Data(rgba) as CFData) else { return }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)

        if let image = CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        ) {
            Task { @MainActor in
                self.lcdImage = image
                self.isRunning = fb_is_running()
            }
        }
    }
}
