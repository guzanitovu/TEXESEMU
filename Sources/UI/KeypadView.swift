//
//  KeypadView.swift
//  TexasEmu
//
//  Faithful TI-Nspire CX II-T CAS visual keypad with responsive scaling.
//

import SwiftUI

struct KeypadView: View {
    @ObservedObject var engine: EmulatorEngine

    // Visual proportions matching physical TI-Nspire CX II-T CAS
    static let aspectRatio: CGFloat = 0.49

    private enum KeyStyle {
        case white          // standard scientific / alpha keys
        case darkGray       // numpad 0-9, ., (-), X, Y, Z
        case ctrlRed        // coral/red ctrl key
    }

    private struct KeySpec {
        let title: String
        let id: Int
        let secondary: String?
        let style: KeyStyle
        let systemIcon: String?

        init(_ title: String, id: Int, secondary: String? = nil, style: KeyStyle = .white, systemIcon: String? = nil) {
            self.title = title
            self.id = id
            self.secondary = secondary
            self.style = style
            self.systemIcon = systemIcon
        }
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let padH = max(6, w * 0.045)
            let padV = max(6, h * 0.022)
            let gap = max(2, w * 0.016)
            let rowGap = max(2, h * 0.008)

            VStack(spacing: rowGap) {
                // Header
                headerView(width: w, height: h)
                    .frame(height: max(16, h * 0.045))

                // Top Navigation + Touchpad
                topNavigationSection(width: w, height: h, gap: gap)
                    .frame(height: h * 0.215)

                // Modifier row (ctrl, shift, var, del)
                modifierRow(width: w, height: h, gap: gap)
                    .frame(height: h * 0.068)

                // Scientific + Numpad + Operators (4 rows)
                mainKeypadSection(width: w, height: h, gap: gap, rowGap: rowGap)
                    .frame(height: h * 0.305)

                // Alpha QWERTY-style grid (4 rows)
                alphaSection(width: w, height: h, gap: gap, rowGap: rowGap)
                    .frame(maxHeight: .infinity)
            }
            .padding(.horizontal, padH)
            .padding(.vertical, padV)
            .frame(width: w, height: h)
            .background(
                RoundedRectangle(cornerRadius: max(12, w * 0.06), style: .continuous)
                    .fill(Color(red: 0.07, green: 0.075, blue: 0.085))
            )
            .overlay(
                RoundedRectangle(cornerRadius: max(12, w * 0.06), style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.35), radius: 10, x: 0, y: 4)
        }
        .aspectRatio(Self.aspectRatio, contentMode: .fit)
    }

    // MARK: - Header

    private func headerView(width w: CGFloat, height h: CGFloat) -> some View {
        HStack(spacing: 4) {
            Text("TEXAS INSTRUMENTS")
                .font(.system(size: max(7, w * 0.036), weight: .bold))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(1)
                .minimumScaleFactor(0.6)

            Spacer(minLength: 4)

            HStack(spacing: 2) {
                Text("TI-")
                    .font(.system(size: max(8, w * 0.044), weight: .semibold))
                    .foregroundStyle(.white)
                Text("nspire")
                    .font(.system(size: max(8, w * 0.048), weight: .bold, design: .serif))
                    .italic()
                    .foregroundStyle(Color(red: 0.92, green: 0.25, blue: 0.25))
                Text("CX II-T")
                    .font(.system(size: max(8, w * 0.042), weight: .semibold))
                    .foregroundStyle(.white)
                Text("CAS")
                    .font(.system(size: max(8, w * 0.042), weight: .bold))
                    .foregroundStyle(.white)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 2)
    }

    // MARK: - Top Navigation + Touchpad

    private func topNavigationSection(width w: CGFloat, height h: CGFloat, gap: CGFloat) -> some View {
        HStack(spacing: gap * 1.4) {
            // Left column: esc, scratchpad, tab
            VStack(spacing: gap) {
                keyButton(KeySpec("esc", id: Keymap.esc, secondary: "↩"), unitWidth: w)
                keyButton(KeySpec("", id: Keymap.pad, secondary: "save", systemIcon: "square.grid.2x2"), unitWidth: w)
                keyButton(KeySpec("tab", id: Keymap.tab), unitWidth: w)
            }
            .frame(maxWidth: w * 0.23)

            // Center Touchpad
            TouchpadView(engine: engine)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.vertical, 2)

            // Right column: on, doc, menu
            VStack(spacing: gap) {
                keyButton(KeySpec("on", id: Keymap.on, secondary: "off", systemIcon: "house"), unitWidth: w)
                keyButton(KeySpec("doc ▾", id: Keymap.doc, secondary: "+ page"), unitWidth: w)
                keyButton(KeySpec("menu", id: Keymap.menu, secondary: "☰"), unitWidth: w)
            }
            .frame(maxWidth: w * 0.23)
        }
    }

    // MARK: - Modifier Row

    private func modifierRow(width w: CGFloat, height h: CGFloat, gap: CGFloat) -> some View {
        HStack(spacing: gap) {
            keyButton(KeySpec("ctrl", id: Keymap.ctrl, style: .ctrlRed), unitWidth: w)
                .frame(maxWidth: .infinity)
            keyButton(KeySpec("⇧ shift", id: Keymap.shift, secondary: "CAPS"), unitWidth: w)
                .frame(maxWidth: .infinity)
            Spacer(minLength: w * 0.06)
                .frame(maxWidth: w * 0.14)
            keyButton(KeySpec("var", id: Keymap.var_, secondary: "sto →"), unitWidth: w)
                .frame(maxWidth: .infinity)
            keyButton(KeySpec("del", id: Keymap.del, secondary: "clear"), unitWidth: w)
                .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Main Scientific + Numpad + Operators (4 rows x 7 logical columns)

    private func mainKeypadSection(width w: CGFloat, height h: CGFloat, gap: CGFloat, rowGap: CGFloat) -> some View {
        let rows: [[(KeySpec, CGFloat)]] = [
            [
                (KeySpec("=", id: Keymap.equ, secondary: "| ≠ ≥"), 1),
                (KeySpec("trig", id: Keymap.trig, secondary: "?"), 1),
                (KeySpec("7", id: Keymap.n7, style: .darkGray), 1.35),
                (KeySpec("8", id: Keymap.n8, style: .darkGray), 1.35),
                (KeySpec("9", id: Keymap.n9, style: .darkGray), 1.35),
                (KeySpec("|▯|", id: Keymap.metrix, secondary: ":="), 1),
                (KeySpec("", id: Keymap.cat, secondary: "∞ β °", systemIcon: "book"), 1)
            ],
            [
                (KeySpec("^", id: Keymap.pow, secondary: "ⁿ√x"), 1),
                (KeySpec("x²", id: Keymap.squ, secondary: "√"), 1),
                (KeySpec("4", id: Keymap.n4, style: .darkGray), 1.35),
                (KeySpec("5", id: Keymap.n5, style: .darkGray), 1.35),
                (KeySpec("6", id: Keymap.n6, style: .darkGray), 1.35),
                (KeySpec("×", id: Keymap.mult, secondary: "\"▯\""), 1),
                (KeySpec("÷", id: Keymap.div, secondary: "▯/▯"), 1)
            ],
            [
                (KeySpec("eˣ", id: Keymap.exp, secondary: "ln"), 1),
                (KeySpec("10ˣ", id: Keymap.pow10, secondary: "log"), 1),
                (KeySpec("1", id: Keymap.n1, style: .darkGray), 1.35),
                (KeySpec("2", id: Keymap.n2, style: .darkGray), 1.35),
                (KeySpec("3", id: Keymap.n3, style: .darkGray), 1.35),
                (KeySpec("+", id: Keymap.plus, secondary: "☀+"), 1),
                (KeySpec("−", id: Keymap.minus, secondary: "☀−"), 1)
            ],
            [
                (KeySpec("(", id: Keymap.pleft, secondary: "[ ]"), 1),
                (KeySpec(")", id: Keymap.pright, secondary: "{ }"), 1),
                (KeySpec("0", id: Keymap.n0, style: .darkGray), 1.35),
                (KeySpec(".", id: Keymap.dot, secondary: "capture", style: .darkGray), 1.35),
                (KeySpec("(-)", id: Keymap.neg, secondary: "ans", style: .darkGray), 1.35),
                (KeySpec("enter", id: Keymap.enter, secondary: "≈"), 2.0 + 0.08)
            ]
        ]

        return GeometryReader { secGeo in
            let totalW = secGeo.size.width
            VStack(spacing: rowGap) {
                ForEach(0..<rows.count, id: \.self) { r in
                    let items = rows[r]
                    let totalUnits = items.reduce(CGFloat(0)) { $0 + $1.1 }
                    let availW = max(10, totalW - gap * CGFloat(items.count - 1))
                    HStack(spacing: gap) {
                        ForEach(0..<items.count, id: \.self) { c in
                            let item = items[c]
                            keyButton(item.0, unitWidth: w)
                                .frame(width: availW * (item.1 / totalUnits))
                        }
                    }
                }
            }
        }
    }

    // MARK: - Alpha Section (4 rows)

    private func alphaSection(width w: CGFloat, height h: CGFloat, gap: CGFloat, rowGap: CGFloat) -> some View {
        let row1: [KeySpec] = [
            KeySpec("EE", id: Keymap.ee),
            KeySpec("A", id: Keymap.aa), KeySpec("B", id: Keymap.ab), KeySpec("C", id: Keymap.ac),
            KeySpec("D", id: Keymap.ad), KeySpec("E", id: Keymap.ae), KeySpec("F", id: Keymap.af),
            KeySpec("G", id: Keymap.ag),
            KeySpec("?!", id: Keymap.punct)
        ]
        let row2: [KeySpec] = [
            KeySpec("π", id: Keymap.pi),
            KeySpec("H", id: Keymap.ah), KeySpec("I", id: Keymap.ai), KeySpec("J", id: Keymap.aj),
            KeySpec("K", id: Keymap.ak), KeySpec("L", id: Keymap.al), KeySpec("M", id: Keymap.am),
            KeySpec("N", id: Keymap.an),
            KeySpec("", id: Keymap.flag, systemIcon: "flag")
        ]
        let row3: [KeySpec] = [
            KeySpec(",", id: Keymap.comma),
            KeySpec("O", id: Keymap.ao), KeySpec("P", id: Keymap.ap), KeySpec("Q", id: Keymap.aq),
            KeySpec("R", id: Keymap.ar), KeySpec("S", id: Keymap.as_), KeySpec("T", id: Keymap.at),
            KeySpec("U", id: Keymap.au),
            KeySpec("↵", id: Keymap.ret)
        ]
        let row4: [(KeySpec, CGFloat)] = [
            (KeySpec("V", id: Keymap.av), 1),
            (KeySpec("W", id: Keymap.aw), 1),
            (KeySpec("X", id: Keymap.ax, style: .darkGray), 1),
            (KeySpec("Y", id: Keymap.ay, style: .darkGray), 1),
            (KeySpec("Z", id: Keymap.az, style: .darkGray), 1),
            (KeySpec("␣", id: Keymap.space), 2.15)
        ]

        return GeometryReader { secGeo in
            let totalW = secGeo.size.width
            let colW = max(8, (totalW - gap * 8) / 9.0)

            VStack(spacing: rowGap) {
                HStack(spacing: gap) {
                    ForEach(0..<row1.count, id: \.self) { i in
                        keyButton(row1[i], unitWidth: w, compact: true)
                    }
                }
                HStack(spacing: gap) {
                    ForEach(0..<row2.count, id: \.self) { i in
                        keyButton(row2[i], unitWidth: w, compact: true)
                    }
                }
                HStack(spacing: gap) {
                    ForEach(0..<row3.count, id: \.self) { i in
                        keyButton(row3[i], unitWidth: w, compact: true)
                    }
                }
                HStack(spacing: gap) {
                    Spacer(minLength: 0)
                    ForEach(0..<row4.count, id: \.self) { i in
                        let item = row4[i]
                        keyButton(item.0, unitWidth: w, compact: true)
                            .frame(width: colW * item.1 + (item.1 > 1 ? gap : 0))
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    // MARK: - Key Builder

    private func keyButton(_ spec: KeySpec, unitWidth: CGFloat, compact: Bool = false) -> some View {
        let row = spec.id / 11
        let col = spec.id % 11
        let fontSize = compact ? max(7.5, unitWidth * 0.044) : max(8, unitWidth * 0.048)
        let secSize = max(5.5, unitWidth * 0.029)

        let bg: Color
        let fg: Color
        switch spec.style {
        case .white:
            bg = .white
            fg = .black
        case .darkGray:
            bg = Color(red: 0.36, green: 0.38, blue: 0.42)
            fg = .white
        case .ctrlRed:
            bg = Color(red: 0.90, green: 0.32, blue: 0.34)
            fg = .white
        }

        return CalcKeyButton(
            title: spec.title,
            secondary: spec.secondary,
            systemIcon: spec.systemIcon,
            background: bg,
            foreground: fg,
            fontSize: fontSize,
            secondarySize: secSize,
            onPress: { engine.keyDown(row: row, col: col) },
            onRelease: { engine.keyUp(row: row, col: col) }
        )
    }
}

// MARK: - Tactile Calculator Key

private struct CalcKeyButton: View {
    let title: String
    let secondary: String?
    let systemIcon: String?
    let background: Color
    let foreground: Color
    let fontSize: CGFloat
    let secondarySize: CGFloat
    let onPress: () -> Void
    let onRelease: () -> Void

    @State private var isPressed = false

    var body: some View {
        VStack(spacing: 1) {
            if let secondary = secondary, !secondary.isEmpty {
                Text(secondary)
                    .font(.system(size: secondarySize, weight: .semibold))
                    .foregroundStyle(Color(red: 0.96, green: 0.46, blue: 0.25))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(height: secondarySize + 2)
            }

            ZStack {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(isPressed ? background.opacity(0.65) : background)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .stroke(Color.black.opacity(0.35), lineWidth: 0.6)
                    )

                HStack(spacing: 2) {
                    if let icon = systemIcon {
                        Image(systemName: icon)
                            .font(.system(size: fontSize * 0.92, weight: .semibold))
                            .foregroundStyle(foreground)
                    }
                    if !title.isEmpty {
                        Text(title)
                            .font(.system(size: fontSize, weight: .semibold))
                            .foregroundStyle(foreground)
                            .lineLimit(1)
                            .minimumScaleFactor(0.55)
                    }
                }
                .padding(.horizontal, 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .scaleEffect(isPressed ? 0.95 : 1.0)
        .animation(.easeOut(duration: 0.06), value: isPressed)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !isPressed {
                        isPressed = true
                        onPress()
                    }
                }
                .onEnded { _ in
                    if isPressed {
                        isPressed = false
                        onRelease()
                    }
                }
        )
    }
}
