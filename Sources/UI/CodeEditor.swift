//
//  CodeEditor.swift
//  TexasEmu
//
//  Editor de codigo del Estudio TNS.
//  La base es el editor nativo de SwiftUI (TextEditor), que siempre muestra y edita el texto.
//  Encima se anaden, de forma opcional y desactivable, dos ayudas visuales:
//    · colores de sintaxis (Lua / Python), que solo cambian el color del texto
//    · numeracion de lineas (regla lateral)
//  Si alguna ayuda diera problemas, se apaga desde la barra del Estudio y el editor sigue igual.
//

import SwiftUI
import AppKit

enum CodeLanguage {
    case lua, python

    var label: String {
        switch self {
        case .lua: return "Lua"
        case .python: return "Python (CX II · SO 5.2 o superior)"
        }
    }
    var fileExtension: String { self == .lua ? "lua" : "py" }
}

struct CodeEditor: View {
    @Binding var text: String
    var language: CodeLanguage
    var showColors: Bool = true
    var showLineNumbers: Bool = true

    init(text: Binding<String>, language: CodeLanguage, showColors: Bool = true, showLineNumbers: Bool = true) {
        self._text = text
        self.language = language
        self.showColors = showColors
        self.showLineNumbers = showLineNumbers
        Self.disableTextSubstitutions()
    }

    /// El codigo no debe sufrir "correcciones" del sistema (comillas tipograficas, guiones largos…).
    private static func disableTextSubstitutions() {
        let d = UserDefaults.standard
        for key in ["NSAutomaticQuoteSubstitutionEnabled",
                    "NSAutomaticDashSubstitutionEnabled",
                    "NSAutomaticTextReplacementEnabled",
                    "NSAutomaticSpellingCorrectionEnabled",
                    "NSAutomaticTextCompletionEnabled"] {
            d.set(false, forKey: key)
        }
    }

    var body: some View {
        TextEditor(text: $text)
            .font(.system(size: 13, design: .monospaced))
            .foregroundStyle(Color(nsColor: .textColor))
            .scrollContentBackground(.hidden)
            .background(Color(nsColor: .textBackgroundColor))
            .autocorrectionDisabled(true)
            .background(
                EditorEnhancer(text: text, language: language,
                               colors: showColors, lineNumbers: showLineNumbers)
            )
    }
}

// MARK: - Ayudas visuales sobre el editor nativo

private struct EditorEnhancer: NSViewRepresentable {
    let text: String
    let language: CodeLanguage
    let colors: Bool
    let lineNumbers: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        NSView(frame: .zero)
    }

    func updateNSView(_ view: NSView, context: Context) {
        let c = context.coordinator
        c.language = language
        c.colors = colors
        c.lineNumbers = lineNumbers
        // Se aplica despues de que termine la actualizacion actual (no durante ella)
        DispatchQueue.main.async { [weak view] in
            guard let view = view else { return }
            c.apply(from: view, attempt: 0)
        }
    }

    final class Coordinator {
        var language: CodeLanguage = .lua
        var colors = true
        var lineNumbers = true

        private weak var textView: NSTextView?
        private var ruler: GutterRuler?
        private var lastSignature = ""

        func apply(from view: NSView, attempt: Int) {
            // El editor puede tardar un instante en existir dentro de la ventana
            if textView == nil {
                textView = Self.findTextView(in: view.window?.contentView)
            }
            guard let tv = textView else {
                if attempt < 15 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self, weak view] in
                        guard let self = self, let view = view else { return }
                        self.apply(from: view, attempt: attempt + 1)
                    }
                }
                return
            }
            applyColors(tv)
            applyLineNumbers(tv)
        }

        private static func findTextView(in root: NSView?) -> NSTextView? {
            guard let root = root else { return nil }
            if let tv = root as? NSTextView, tv.isEditable { return tv }
            for sub in root.subviews {
                if let found = findTextView(in: sub) { return found }
            }
            return nil
        }

        // MARK: Colores

        private func applyColors(_ tv: NSTextView) {
            guard let storage = tv.textStorage else { return }
            let signature = "\(colors)|\(language)|\(storage.length)|\(storage.string.hashValue)"
            if signature == lastSignature { return }
            lastSignature = signature

            let full = NSRange(location: 0, length: storage.length)
            guard full.length > 0 else { return }
            let content = storage.string

            storage.beginEditing()
            // Solo se toca el COLOR del texto (nunca el texto ni la fuente)
            storage.addAttribute(.foregroundColor, value: NSColor.textColor, range: full)
            if colors {
                Highlighter.paint(storage: storage, text: content, language: language, full: full)
            }
            storage.endEditing()
        }

        // MARK: Numeracion de lineas

        private func applyLineNumbers(_ tv: NSTextView) {
            guard let scroll = tv.enclosingScrollView else { return }
            if lineNumbers {
                if ruler == nil { ruler = GutterRuler(scrollView: scroll, textView: tv) }
                if scroll.verticalRulerView !== ruler { scroll.verticalRulerView = ruler }
                scroll.hasVerticalRuler = true
                scroll.rulersVisible = true
                ruler?.updateThickness()
                ruler?.needsDisplay = true
            } else if scroll.rulersVisible {
                scroll.rulersVisible = false
            }
        }
    }
}

// MARK: - Colores de sintaxis

private enum Highlighter {
    static let luaKeywords = ["and", "break", "do", "else", "elseif", "end", "false", "for", "function", "if", "in",
                              "local", "nil", "not", "or", "repeat", "return", "then", "true", "until", "while"]
    static let luaBuiltins = ["platform", "gc", "on", "document", "toolpalette", "timer", "var", "math", "string",
                              "table", "cas", "image", "screen", "color", "print", "pairs", "ipairs", "type",
                              "tostring", "tonumber", "require", "setmetatable", "getmetatable"]
    static let pyKeywords = ["and", "as", "break", "class", "continue", "def", "elif", "else", "except", "False",
                             "finally", "for", "from", "if", "import", "in", "is", "lambda", "None", "not", "or",
                             "pass", "return", "True", "try", "while", "with", "yield"]

    static func paint(storage: NSTextStorage, text: String, language: CodeLanguage, full: NSRange) {
        func paint(_ pattern: String, _ color: NSColor) {
            guard let re = try? NSRegularExpression(pattern: pattern, options: []) else { return }
            re.enumerateMatches(in: text, options: [], range: full) { m, _, _ in
                if let r = m?.range, NSMaxRange(r) <= full.length {
                    storage.addAttribute(.foregroundColor, value: color, range: r)
                }
            }
        }

        let keywords = language == .lua ? luaKeywords : pyKeywords
        paint("\\b(" + keywords.joined(separator: "|") + ")\\b", NSColor.systemPink)
        if language == .lua {
            paint("\\b(" + luaBuiltins.joined(separator: "|") + ")\\b", NSColor.systemTeal)
        }
        paint("\\b\\d+(\\.\\d+)?\\b", NSColor.systemBlue)
        if language == .python {
            paint("\"\"\"[\\s\\S]*?\"\"\"|'''[\\s\\S]*?'''", NSColor.systemGreen)
        }
        paint("\"(?:\\\\.|[^\"\\\\\\n])*\"|'(?:\\\\.|[^'\\\\\\n])*'", NSColor.systemGreen)
        // Los comentarios pisan todo lo anterior
        if language == .lua {
            paint("--\\[\\[[\\s\\S]*?\\]\\]|--[^\\n]*", NSColor.systemGray)
        } else {
            paint("#[^\\n]*", NSColor.systemGray)
        }
    }
}

// MARK: - Regla con numeros de linea

private final class GutterRuler: NSRulerView {
    weak var textView: NSTextView?

    init(scrollView: NSScrollView, textView: NSTextView) {
        self.textView = textView
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 40
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(refresh),
                                               name: NSView.boundsDidChangeNotification,
                                               object: scrollView.contentView)
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func refresh() { needsDisplay = true }

    /// Ancho segun la cantidad de digitos
    func updateThickness() {
        guard let tv = textView else { return }
        let lines = max(1, tv.string.reduce(1) { $1 == "\n" ? $0 + 1 : $0 })
        let digits = String(lines).count
        let wanted = CGFloat(max(3, digits)) * 8 + 14
        if abs(ruleThickness - wanted) > 0.5 { ruleThickness = wanted }
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let tv = textView else { return }

        NSColor.controlBackgroundColor.setFill()
        bounds.fill()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        let origin = convert(NSPoint.zero, from: tv)
        let textOrigin = tv.textContainerOrigin
        let visible = tv.visibleRect

        func drawNumber(_ number: Int, top: CGFloat, height: CGFloat) {
            let label = "\(number)" as NSString
            let size = label.size(withAttributes: attrs)
            let y = origin.y + top + (height - size.height) / 2
            label.draw(at: NSPoint(x: ruleThickness - size.width - 6, y: y), withAttributes: attrs)
        }

        // TextKit 2: un fragmento de layout por parrafo (aunque se parta en varias lineas visuales)
        if let tlm = tv.textLayoutManager {
            var number = 0
            tlm.enumerateTextLayoutFragments(from: tlm.documentRange.location, options: [.ensuresLayout]) { fragment in
                number += 1
                let frame = fragment.layoutFragmentFrame
                let top = frame.minY + textOrigin.y
                if top > visible.maxY { return false }
                if top + frame.height >= visible.minY {
                    let h = fragment.textLineFragments.first?.typographicBounds.height ?? frame.height
                    drawNumber(number, top: top, height: h)
                }
                return true
            }
            return
        }

        // TextKit 1
        guard let lm = tv.layoutManager else { return }
        let text = tv.string as NSString
        if text.length == 0 {
            drawNumber(1, top: lm.extraLineFragmentRect.minY + textOrigin.y, height: lm.extraLineFragmentRect.height)
            return
        }
        var number = 1
        var index = 0
        while index < text.length {
            let lineRange = text.lineRange(for: NSRange(location: index, length: 0))
            let glyphIndex = lm.glyphIndexForCharacter(at: lineRange.location)
            let lineRect = lm.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
            let top = lineRect.minY + textOrigin.y
            if top > visible.maxY { break }
            if top + lineRect.height >= visible.minY {
                drawNumber(number, top: top, height: lineRect.height)
            }
            number += 1
            index = NSMaxRange(lineRange)
            if lineRange.length == 0 { break }
        }
        if text.hasSuffix("\n") {
            let extra = lm.extraLineFragmentRect
            if extra.height > 0 { drawNumber(number, top: extra.minY + textOrigin.y, height: extra.height) }
        }
    }
}
