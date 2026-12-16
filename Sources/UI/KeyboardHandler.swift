//
//  KeyboardHandler.swift
//  FirebirdNative
//
//  Captures physical keyboard events and forwards them to the emulator
//  using the same mapping as the original Firebird Qt bridge.
//

import SwiftUI
import AppKit

/// Invisible view that becomes first-responder and receives key events.
struct KeyboardHandler: NSViewRepresentable {
    @ObservedObject var engine: EmulatorEngine
    let mapper: KeyboardMapper

    func makeNSView(context: Context) -> KeyCatcherView {
        let view = KeyCatcherView()
        view.engine = engine
        view.mapper = mapper
        return view
    }

    func updateNSView(_ nsView: KeyCatcherView, context: Context) {
        nsView.engine = engine
        nsView.mapper = mapper
    }

    // MARK: - NSView subclass

    final class KeyCatcherView: NSView {
        weak var engine: EmulatorEngine?
        var mapper: KeyboardMapper?

        override var acceptsFirstResponder: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // Become first responder so we receive keys
            window?.makeFirstResponder(self)
        }

        override func keyDown(with event: NSEvent) {
            guard let engine = engine, let mapper = mapper else {
                super.keyDown(with: event)
                return
            }
            if !mapper.keyDown(event: event, engine: engine) {
                super.keyDown(with: event)
            }
        }

        override func keyUp(with event: NSEvent) {
            guard let engine = engine, let mapper = mapper else {
                super.keyUp(with: event)
                return
            }
            if !mapper.keyUp(event: event, engine: engine) {
                super.keyUp(with: event)
            }
        }

        override func flagsChanged(with event: NSEvent) {
            guard let engine = engine, let mapper = mapper else {
                super.flagsChanged(with: event)
                return
            }
            mapper.modifierChanged(event: event, engine: engine)
        }

        override func resignFirstResponder() -> Bool {
            if let engine = engine, let mapper = mapper {
                mapper.releaseAll(engine: engine)
            }
            return super.resignFirstResponder()
        }
    }
}
