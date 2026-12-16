//
//  KeyboardMapper.swift
//  FirebirdNative
//
//  Maps physical Mac keyboard keys → Firebird keypad matrix.
//  Faithful port of the original qtkeypadbridge.cpp mapping.
//

import AppKit
import Carbon.HIToolbox   // for kVK_* constants

struct KeypadCoord: Hashable {
    let row: Int
    let col: Int

    init(_ keymapId: Int) {
        self.row = keymapId / 11
        self.col = keymapId % 11
    }

    init(row: Int, col: Int) {
        self.row = row
        self.col = col
    }
}

enum Keymap {
    // Same order as keymap.h
    static let ret     = 0
    static let enter   = 1
    static let neg     = 3
    static let space   = 4
    static let az      = 5
    static let ay      = 6
    static let n0      = 7
    static let punct   = 8
    static let on      = 9

    static let ax      = 11
    static let aw      = 12
    static let av      = 13
    static let n3      = 14
    static let au      = 15
    static let at      = 16
    static let as_     = 17   // "as" is keyword
    static let n1      = 18
    static let pi      = 19
    static let trig    = 20
    static let pow10   = 21

    static let ar      = 22
    static let aq      = 23
    static let ap      = 24
    static let n6      = 25
    static let ao      = 26
    static let an      = 27
    static let am      = 28
    static let n4      = 29
    static let ee      = 30
    static let squ     = 31

    static let al      = 33
    static let ak      = 34
    static let aj      = 35
    static let n9      = 36
    static let ai      = 37
    static let ah      = 38
    static let ag      = 39
    static let n7      = 40
    static let div     = 41
    static let exp     = 42

    static let af      = 44
    static let ae      = 45
    static let ad      = 46
    static let ac      = 48
    static let ab      = 49
    static let aa      = 50
    static let equ     = 51
    static let mult    = 52
    static let pow     = 53

    static let var_    = 56   // "var" is keyword
    static let minus   = 57
    static let pright  = 58
    static let dot     = 59
    static let pleft   = 60
    static let n5      = 61
    static let cat     = 62
    static let metrix  = 63
    static let del     = 64
    static let pad     = 65

    static let flag    = 66
    static let plus    = 68
    static let doc     = 69
    static let n2      = 70
    static let menu    = 71
    static let n8      = 72
    static let esc     = 73
    static let tab     = 75

    static let shift   = 85
    static let ctrl    = 86
    static let comma   = 87
}

final class KeyboardMapper {

    /// Currently held keys (to support key-up and focus-loss release)
    private var pressed = Set<KeypadCoord>()

    // MARK: - Public API

    /// Call from keyDown. Returns true if the key was handled.
    @MainActor @discardableResult
    func keyDown(event: NSEvent, engine: EmulatorEngine) -> Bool {
        // Ignore auto-repeat – the calculator OS handles it
        if event.isARepeat { return true }

        if let coord = map(event: event) {
            if !pressed.contains(coord) {
                pressed.insert(coord)
                engine.keyDown(row: coord.row, col: coord.col)
            }
            return true
        }

        // Arrow keys → touchpad (same as original)
        if handleArrow(event: event, down: true, engine: engine) {
            return true
        }

        return false
    }

    /// Call from keyUp.
    @MainActor @discardableResult
    func keyUp(event: NSEvent, engine: EmulatorEngine) -> Bool {
        if event.isARepeat { return true }

        if let coord = map(event: event) {
            if pressed.contains(coord) {
                pressed.remove(coord)
                engine.keyUp(row: coord.row, col: coord.col)
            }
            return true
        }

        if handleArrow(event: event, down: false, engine: engine) {
            return true
        }

        return false
    }

    /// Release every key (call on window resign key / focus loss)
    @MainActor func releaseAll(engine: EmulatorEngine) {
        for coord in pressed {
            engine.keyUp(row: coord.row, col: coord.col)
        }
        pressed.removeAll()
        if !arrowsHeld.isEmpty {
            arrowsHeld.removeAll()
            engine.keyboardPadZone = nil
            engine.touchpad(x: 0.5, y: 0.5, contact: false, down: false)
        }
    }

    // MARK: - Mapping (faithful to qtkeypadbridge.cpp)

    private func map(event: NSEvent) -> KeypadCoord? {
        let keyCode = Int(event.keyCode)
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let option = mods.contains(.option)   // Alt
        _  = mods.contains(.shift)

        // ---- Special / control keys first (by keyCode) ----
        switch keyCode {
        case kVK_Escape:     return KeypadCoord(Keymap.esc)
        case kVK_Tab:        return KeypadCoord(Keymap.tab)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            return option ? KeypadCoord(Keymap.ret) : KeypadCoord(Keymap.enter)
        case kVK_Delete:     return KeypadCoord(Keymap.del)          // Backspace
        case kVK_ForwardDelete: return KeypadCoord(Keymap.del)
        case kVK_Space:      return KeypadCoord(Keymap.space)
        case kVK_Control, kVK_RightControl: return KeypadCoord(Keymap.ctrl)
        case kVK_Shift, kVK_RightShift:     return KeypadCoord(Keymap.shift)
        case kVK_Home:       return KeypadCoord(Keymap.on)
        case kVK_End:        return KeypadCoord(Keymap.pad)
        case kVK_PageUp:     return KeypadCoord(Keymap.doc)
        case kVK_PageDown:   return KeypadCoord(Keymap.menu)
        case kVK_Help, kVK_F13: // Insert on some keyboards
            return KeypadCoord(Keymap.var_)
        default: break
        }

        // ---- Letters (A-Z) ----
        if let ch = chars.first, ch.isLetter {
            let letterMap: [Character: Int] = [
                "a": Keymap.aa, "b": Keymap.ab, "c": Keymap.ac, "d": Keymap.ad,
                "e": Keymap.ae, "f": Keymap.af, "g": Keymap.ag, "h": Keymap.ah,
                "i": Keymap.ai, "j": Keymap.aj, "k": Keymap.ak, "l": Keymap.al,
                "m": Keymap.am, "n": Keymap.an, "o": Keymap.ao, "p": Keymap.ap,
                "q": Keymap.aq, "r": Keymap.ar, "s": Keymap.as_, "t": Keymap.at,
                "u": Keymap.au, "v": Keymap.av, "w": Keymap.aw, "x": Keymap.ax,
                "y": Keymap.ay, "z": Keymap.az
            ]
            if let id = letterMap[ch] {
                // Option + letter → special functions (same as original ALT)
                if option {
                    switch ch {
                    case "d": return KeypadCoord(Keymap.doc)
                    case "m": return KeypadCoord(Keymap.menu)
                    case "v": return KeypadCoord(Keymap.var_)
                    case "f": return KeypadCoord(Keymap.flag)
                    case "e": return KeypadCoord(Keymap.ee)
                    case "c": return KeypadCoord(Keymap.cat)
                    case "a": return KeypadCoord(Keymap.mult)
                    case "o": return KeypadCoord(Keymap.metrix)
                    case "t": return KeypadCoord(Keymap.trig)
                    case "p": return KeypadCoord(Keymap.pow)
                    case "q": return KeypadCoord(Keymap.equ)
                    case "x": return KeypadCoord(Keymap.exp)
                    case "1": return KeypadCoord(Keymap.pow10)
                    case "2": return KeypadCoord(Keymap.squ)
                    default: break
                    }
                }
                return KeypadCoord(id)
            }
        }

        // ---- Digits & symbols ----
        switch chars {
        case "0": return KeypadCoord(Keymap.n0)
        case "1": return option ? KeypadCoord(Keymap.pow10) : KeypadCoord(Keymap.n1)
        case "2": return option ? KeypadCoord(Keymap.squ)    : KeypadCoord(Keymap.n2)
        case "3": return KeypadCoord(Keymap.n3)
        case "4": return KeypadCoord(Keymap.n4)
        case "5": return KeypadCoord(Keymap.n5)
        case "6": return KeypadCoord(Keymap.n6)
        case "7": return KeypadCoord(Keymap.n7)
        case "8": return KeypadCoord(Keymap.n8)
        case "9": return KeypadCoord(Keymap.n9)
        case ".": return KeypadCoord(Keymap.dot)
        case ",": return KeypadCoord(Keymap.comma)
        case "=": return KeypadCoord(Keymap.equ)
        case "+": return KeypadCoord(Keymap.plus)
        case "-": return option ? KeypadCoord(Keymap.neg) : KeypadCoord(Keymap.minus)
        case "*": return KeypadCoord(Keymap.mult)
        case "/": return KeypadCoord(Keymap.div)
        case "^": return KeypadCoord(Keymap.pow)
        case "(": return KeypadCoord(Keymap.pleft)
        case ")": return KeypadCoord(Keymap.pright)
        case "[": return KeypadCoord(Keymap.exp)
        case "]": return KeypadCoord(Keymap.pow10)
        case "\\": return KeypadCoord(Keymap.trig)
        case "'": return KeypadCoord(Keymap.cat)
        case ";": return KeypadCoord(Keymap.metrix)
        case "`": return KeypadCoord(Keymap.neg)          // grave → (-)
        case "|": return KeypadCoord(Keymap.pi)
        case "<": return KeypadCoord(Keymap.ee)
        case "@": return KeypadCoord(Keymap.squ)
        default: break
        }

        // F-keys used in original
        switch keyCode {
        case kVK_F1: return KeypadCoord(Keymap.pleft)
        case kVK_F2: return KeypadCoord(Keymap.pright)
        case kVK_F3: return KeypadCoord(Keymap.div)
        default: break
        }

        return nil
    }

    // MARK: - Arrow keys → clic en el borde del touchpad (como el hardware real)

    private var arrowsHeld: [Int] = []   // orden de pulsacion

    /// Posicion normalizada (y = 0 arriba) de cada zona de flecha del pad.
    private func arrowPoint(_ keyCode: Int) -> (CGFloat, CGFloat)? {
        switch keyCode {
        case kVK_UpArrow:    return (0.5, 0.10)
        case kVK_DownArrow:  return (0.5, 0.90)
        case kVK_LeftArrow:  return (0.10, 0.5)
        case kVK_RightArrow: return (0.90, 0.5)
        default: return nil
        }
    }

    @MainActor private func handleArrow(event: NSEvent, down: Bool, engine: EmulatorEngine) -> Bool {
        let keyCode = Int(event.keyCode)
        guard arrowPoint(keyCode) != nil else { return false }

        if down {
            if !arrowsHeld.contains(keyCode) { arrowsHeld.append(keyCode) }
        } else {
            arrowsHeld.removeAll { $0 == keyCode }
        }

        engine.keyboardPadZone = arrowsHeld.last.flatMap { code -> PadZone? in
            switch code {
            case kVK_UpArrow: return .up
            case kVK_DownArrow: return .down
            case kVK_LeftArrow: return .left
            case kVK_RightArrow: return .right
            default: return nil
            }
        }

        if let last = arrowsHeld.last, let (x, y) = arrowPoint(last) {
            // contacto + clic en el borde = flecha
            engine.touchpad(x: x, y: y, contact: true, down: true)
        } else if let (x, y) = arrowPoint(keyCode) {
            engine.touchpad(x: x, y: y, contact: false, down: false)
        }
        return true
    }

    /// Modificadores (shift / ctrl): flagsChanged llega tanto al pulsar como al soltar.
    @MainActor func modifierChanged(event: NSEvent, engine: EmulatorEngine) {
        let flags = event.modifierFlags
        let code = Int(event.keyCode)
        let isDown: Bool
        switch code {
        case kVK_Shift, kVK_RightShift: isDown = flags.contains(.shift)
        case kVK_Control, kVK_RightControl: isDown = flags.contains(.control)
        default: return
        }
        let coord = (code == kVK_Shift || code == kVK_RightShift)
            ? KeypadCoord(Keymap.shift) : KeypadCoord(Keymap.ctrl)
        if isDown, !pressed.contains(coord) {
            pressed.insert(coord)
            engine.keyDown(row: coord.row, col: coord.col)
        } else if !isDown, pressed.contains(coord) {
            pressed.remove(coord)
            engine.keyUp(row: coord.row, col: coord.col)
        }
    }
}

// Simple holder so we can keep a single mapper instance in SwiftUI
final class KeyboardMapperHolder: ObservableObject {
    let mapper = KeyboardMapper()
}
