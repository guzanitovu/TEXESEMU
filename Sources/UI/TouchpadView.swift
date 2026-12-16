//
//  TouchpadView.swift
//  TexasEmu
//
//  Touchpad de la TI-Nspire CX II-T, con el mismo comportamiento que el software oficial:
//
//   · MODO NORMAL (pad blanco)
//       - clic en una flecha        → pulsa esa flecha (la zona se ilumina en rojo)
//       - clic en el centro         → seleccionar / clic (el boton central parpadea)
//       - mover el mouse sin clic   → no hace nada (evita pulsaciones accidentales)
//   · MODO CURSOR (pad azul)  — se activa con clic secundario (dos dedos en el trackpad)
//       (el area activa es EXACTAMENTE el area del pad: la deteccion usa el propio layout de SwiftUI)
//       - mover el mouse sobre el area azul mueve el cursor de la calculadora
//         (al salir del area el cursor se detiene; al volver a entrar continua desde donde estaba)
//       - clic izquierdo            → hace clic donde esta el cursor y sale del modo azul
//       - clic secundario otra vez  → sale del modo azul sin hacer clic
//

import SwiftUI
import AppKit

// MARK: - Modelo compartido entre la vista y la superficie AppKit

final class TouchpadModel: ObservableObject {
    @Published var mouseMode = false          // pad azul
    @Published var pressedZone: PadZone? = nil
    @Published var hover: CGPoint? = nil      // posicion normalizada (0…1, y = 0 arriba)
}

// MARK: - Vista

struct TouchpadView: View {
    @ObservedObject var engine: EmulatorEngine
    @StateObject private var model = TouchpadModel()
    @StateObject private var driver = TouchpadDriver()
    @State private var pressing = false
    @State private var monitor: Any?

    private let highlight = Color(red: 1.0, green: 0.05, blue: 0.05)
    private let blueFill = Color(red: 0.0, green: 0.0, blue: 0.85)

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let corner = max(6, min(w, h) * 0.14)
            let arrowSize = max(5, min(w, h) * 0.085)
            let zone = model.pressedZone ?? engine.keyboardPadZone
            let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)

            ZStack {
                shape
                    .fill(Color.white)
                    .overlay(shape.stroke(Color.black.opacity(0.25), lineWidth: 1))

                // Zona de flecha iluminada en rojo (igual que el software oficial)
                if let z = zone, z != .center {
                    zoneShape(z, w: w, h: h)
                        .fill(highlight)
                        .clipShape(shape)
                        .allowsHitTesting(false)
                }

                // Indicadores direccionales
                VStack {
                    Image(systemName: "arrowtriangle.up.fill")
                        .font(.system(size: arrowSize))
                        .foregroundStyle(Color.black.opacity(0.75))
                        .padding(.top, max(3, h * 0.06))
                    Spacer()
                    Image(systemName: "arrowtriangle.down.fill")
                        .font(.system(size: arrowSize))
                        .foregroundStyle(Color.black.opacity(0.75))
                        .padding(.bottom, max(3, h * 0.06))
                }
                HStack {
                    Image(systemName: "arrowtriangle.left.fill")
                        .font(.system(size: arrowSize))
                        .foregroundStyle(Color.black.opacity(0.75))
                        .padding(.leading, max(3, w * 0.06))
                    Spacer()
                    Image(systemName: "arrowtriangle.right.fill")
                        .font(.system(size: arrowSize))
                        .foregroundStyle(Color.black.opacity(0.75))
                        .padding(.trailing, max(3, w * 0.06))
                }

                // Boton central
                RoundedRectangle(cornerRadius: max(4, corner * 0.55), style: .continuous)
                    .fill(zone == .center ? Color.gray.opacity(0.45) : Color.white)
                    .overlay(
                        RoundedRectangle(cornerRadius: max(4, corner * 0.55), style: .continuous)
                            .stroke(Color.black.opacity(0.75), lineWidth: 1.2)
                    )
                    .overlay(
                        VStack(spacing: 1) {
                            Image(systemName: "hand.point.up.left")
                                .font(.system(size: max(7, min(w, h) * 0.14), weight: .medium))
                                .foregroundStyle(Color.red.opacity(0.85))
                            Image(systemName: "cursorarrow.click")
                                .font(.system(size: max(7, min(w, h) * 0.14), weight: .medium))
                                .foregroundStyle(Color.black.opacity(0.85))
                        }
                    )
                    .frame(width: w * 0.36, height: h * 0.38)

                // MODO CURSOR: pad azul
                if model.mouseMode {
                    shape
                        .fill(blueFill.opacity(0.93))
                        .overlay(shape.stroke(Color.white.opacity(0.9), lineWidth: 2))
                        .overlay(guideLines(w: w, h: h).clipShape(shape))
                        .allowsHitTesting(false)

                    Text("Modo cursor\nclic = seleccionar\nclic derecho = salir")
                        .font(.system(size: max(6, min(w, h) * 0.075), weight: .medium))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Color.white.opacity(0.75))
                        .position(x: w / 2, y: h * 0.88)
                        .allowsHitTesting(false)
                }

                // Dedo virtual
                if let p = model.hover {
                    Circle()
                        .fill(model.mouseMode ? Color.white.opacity(0.65) : Color.accentColor.opacity(0.5))
                        .frame(width: max(8, min(w, h) * 0.14), height: max(8, min(w, h) * 0.14))
                        .position(x: p.x * w, y: p.y * h)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(shape)
            // Mouse sobre el pad: el area es exactamente la del pad dibujado
            .onContinuousHover { phase in
                switch phase {
                case .active(let loc):
                    driver.hover(at: norm(loc, w: w, h: h))
                case .ended:
                    driver.hoverEnded()
                }
            }
            // Clic izquierdo: pulsar (modo normal) o clic y salir (modo cursor)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if !pressing {
                            pressing = true
                            driver.leftDown(at: norm(v.startLocation, w: w, h: h))
                        } else {
                            driver.leftDrag(at: norm(v.location, w: w, h: h))
                        }
                    }
                    .onEnded { _ in
                        pressing = false
                        driver.leftUp()
                    }
            )
            .onAppear {
                driver.configure(engine: engine, model: model)
                installMonitor()
            }
            .onDisappear { removeMonitor() }
        }
        .help("Touchpad: clic en una flecha o en el centro. Clic secundario (dos dedos) = modo cursor azul: mueve el mouse sobre el pad para mover el cursor y haz clic para seleccionar.")
    }

    private func norm(_ p: CGPoint, w: CGFloat, h: CGFloat) -> CGPoint {
        CGPoint(x: min(max(p.x / max(w, 1), 0), 1), y: min(max(p.y / max(h, 1), 0), 1))
    }

    /// Clic secundario (dos dedos / ctrl+clic) y scroll: solo cuando el mouse esta sobre el pad
    private func installMonitor() {
        guard monitor == nil else { return }
        let driver = self.driver
        let flag = driver.flag
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .scrollWheel]) { event in
            guard flag.inside else { return event }
            switch event.type {
            case .rightMouseDown:
                Task { @MainActor in driver.rightDown() }
                return nil
            case .scrollWheel:
                let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
                let inverted = event.isDirectionInvertedFromDevice
                // Solo se consume el scroll en modo cursor; en modo normal pasa de largo
                if flag.mouseMode {
                    Task { @MainActor in driver.scroll(dx: dx, dy: dy, inverted: inverted) }
                    return nil
                }
                return event
            default:
                return event
            }
        }
    }

    private func removeMonitor() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
    }

    // Trapecios de cada zona (como en el pad real)
    private func zoneShape(_ z: PadZone, w: CGFloat, h: CGFloat) -> Path {
        var p = Path()
        switch z {
        case .up:
            p.addLines([CGPoint(x: 0, y: 0), CGPoint(x: w, y: 0),
                        CGPoint(x: 0.78 * w, y: 0.30 * h), CGPoint(x: 0.22 * w, y: 0.30 * h)])
        case .down:
            p.addLines([CGPoint(x: 0, y: h), CGPoint(x: w, y: h),
                        CGPoint(x: 0.78 * w, y: 0.70 * h), CGPoint(x: 0.22 * w, y: 0.70 * h)])
        case .left:
            p.addLines([CGPoint(x: 0, y: 0), CGPoint(x: 0, y: h),
                        CGPoint(x: 0.30 * w, y: 0.78 * h), CGPoint(x: 0.30 * w, y: 0.22 * h)])
        case .right:
            p.addLines([CGPoint(x: w, y: 0), CGPoint(x: w, y: h),
                        CGPoint(x: 0.70 * w, y: 0.78 * h), CGPoint(x: 0.70 * w, y: 0.22 * h)])
        case .center:
            break
        }
        p.closeSubpath()
        return p
    }

    // Lineas tenues del modo cursor (diagonales y cuadro central)
    private func guideLines(w: CGFloat, h: CGFloat) -> some View {
        Path { p in
            p.move(to: CGPoint(x: 0, y: 0)); p.addLine(to: CGPoint(x: 0.22 * w, y: 0.22 * h))
            p.move(to: CGPoint(x: w, y: 0)); p.addLine(to: CGPoint(x: 0.78 * w, y: 0.22 * h))
            p.move(to: CGPoint(x: 0, y: h)); p.addLine(to: CGPoint(x: 0.22 * w, y: 0.78 * h))
            p.move(to: CGPoint(x: w, y: h)); p.addLine(to: CGPoint(x: 0.78 * w, y: 0.78 * h))
            p.addRect(CGRect(x: 0.22 * w, y: 0.22 * h, width: 0.56 * w, height: 0.56 * h))
        }
        .stroke(Color.white.opacity(0.25), lineWidth: 1)
    }
}

// MARK: - Logica del touchpad (recibe puntos normalizados 0…1, y = 0 arriba)

/// Datos leidos desde el monitor de eventos (hilo principal, sin aislamiento de actor)
final class TouchpadFlag: @unchecked Sendable {
    var inside = false
    var mouseMode = false
}

@MainActor
final class TouchpadDriver: ObservableObject {
    let flag = TouchpadFlag()

    private weak var engine: EmulatorEngine?
    private var model: TouchpadModel?

    private var pressedZone: PadZone?
    private var pressStart = Date()
    private var downPoint = CGPoint(x: 0.5, y: 0.5)
    private var busy = false
    private var lastHover = CGPoint(x: 0.5, y: 0.5)
    private var scrollEnd: DispatchWorkItem?

    // --- Dedo virtual del modo cursor ---------------------------------------------------
    // El dedo virtual se mantiene dentro de una zona de trabajo y el movimiento del mouse se
    // aplica como desplazamiento relativo (como en un trackpad real). Al llegar al borde de
    // la zona se levanta y se vuelve a apoyar en su centro conservando el movimiento pendiente.
    // La zona de trabajo es ahora casi todo el pad (la limitacion anterior venia de la deteccion
    // del mouse, no del sistema de la calculadora), asi hay muchos menos "levantar y recolocar".
    private let workMin = CGPoint(x: 0.05, y: 0.05)
    private let workMax = CGPoint(x: 0.95, y: 0.95)
    private var workCenter: CGPoint {
        CGPoint(x: (workMin.x + workMax.x) / 2, y: (workMin.y + workMax.y) / 2)
    }
    private var finger = CGPoint(x: 0.16, y: 0.5)
    private var lastMouse: CGPoint?
    private var carry = CGVector(dx: 0, dy: 0)

    // Bomba de movimiento: el desplazamiento pendiente se envia en pasos pequenos y frecuentes
    // (como un dedo real). Asi el movimiento rapido no se pierde ni se trunca.
    private enum Phase { case idle, touching, lifted }
    private var phase: Phase = .idle
    private var liftWait = 0
    private var endRequested = false
    private var timer: Timer?
    private let maxStep: CGFloat = 0.08        // maximo recorrido del dedo por paso (fraccion del pad)
    private let tickInterval = 0.008           // 8 ms

    /// Multiplicador de velocidad (control "Cursor" de la barra superior)
    private var gain: CGFloat {
        let v = UserDefaults.standard.double(forKey: "touchpadSpeed")
        return CGFloat(v > 0 ? v : 2.0)
    }

    func configure(engine: EmulatorEngine, model: TouchpadModel) {
        self.engine = engine
        self.model = model
    }

    private var running: Bool { engine?.isRunning ?? false }
    private var mouseMode: Bool { model?.mouseMode ?? false }

    private func setMouseMode(_ on: Bool) {
        model?.mouseMode = on
        flag.mouseMode = on
    }

    // MARK: Zonas

    private func zone(for p: CGPoint) -> PadZone {
        let dx = (p.x - 0.5) / 0.5
        let dy = (p.y - 0.5) / 0.5
        if abs(dx) < 0.36 && abs(dy) < 0.38 { return .center }
        if abs(dy) > abs(dx) { return dy < 0 ? .up : .down }
        return dx < 0 ? .left : .right
    }

    private func canonical(_ z: PadZone) -> CGPoint {
        switch z {
        case .up: return CGPoint(x: 0.5, y: 0.10)
        case .down: return CGPoint(x: 0.5, y: 0.90)
        case .left: return CGPoint(x: 0.10, y: 0.5)
        case .right: return CGPoint(x: 0.90, y: 0.5)
        case .center: return CGPoint(x: 0.5, y: 0.5)
        }
    }

    private func send(_ p: CGPoint, contact: Bool, down: Bool) {
        engine?.touchpad(x: p.x, y: p.y, contact: contact, down: down)
    }

    // MARK: Mouse sobre el pad

    func hover(at p: CGPoint) {
        lastHover = p
        let entering = !flag.inside
        flag.inside = true
        guard running, mouseMode, !busy else { return }
        if entering { beginTracking(at: p) } else { track(to: p) }
    }

    func hoverEnded() {
        flag.inside = false
        guard mouseMode, !busy else { return }
        endTracking(flush: true)   // termina de enviar el movimiento pendiente y levanta el dedo
    }

    // MARK: Clic izquierdo

    func leftDown(at p: CGPoint) {
        guard running, !busy else { return }
        if mouseMode {
            centerClickAndExit()     // clic donde esta el cursor y salir del modo azul
            return
        }
        let z = zone(for: p)
        pressedZone = z
        pressStart = Date()
        downPoint = canonical(z)
        model?.pressedZone = z
        send(downPoint, contact: true, down: true)
    }

    func leftDrag(at p: CGPoint) {
        guard running, !busy, mouseMode else { return }
        track(to: p)
    }

    func leftUp() {
        guard pressedZone != nil else { return }
        pressedZone = nil
        send(downPoint, contact: true, down: false)

        let elapsed = Date().timeIntervalSince(pressStart)
        let hold = max(0, 0.14 - elapsed)       // resalte visible aunque el clic sea muy breve
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
            guard let self = self, !self.mouseMode else { return }
            self.send(self.downPoint, contact: false, down: false)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + hold) { [weak self] in
            self?.model?.pressedZone = nil
        }
    }

    // MARK: Clic secundario = alternar modo cursor (azul)

    func rightDown() {
        guard running, !busy else { return }
        if mouseMode {
            setMouseMode(false)
            endTracking(flush: false)
        } else {
            setMouseMode(true)
            beginTracking(at: lastHover)
        }
    }

    private func centerClickAndExit() {
        busy = true
        lastMouse = nil
        stopPump()
        phase = .idle
        endRequested = false
        carry = CGVector(dx: 0, dy: 0)
        let c = CGPoint(x: 0.5, y: 0.5)
        setMouseMode(false)
        model?.hover = nil
        model?.pressedZone = .center

        send(c, contact: false, down: false)                                  // levantar
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
            self?.send(c, contact: true, down: false)                         // apoyar en el centro
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.07) { [weak self] in
            self?.send(c, contact: true, down: true)                          // clic
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.17) { [weak self] in
            self?.send(c, contact: true, down: false)                         // soltar
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.21) { [weak self] in
            self?.send(c, contact: false, down: false)                        // levantar
            self?.model?.pressedZone = nil
            self?.busy = false
        }
    }

    // MARK: Scroll de dos dedos (solo modo cursor)

    func scroll(dx: CGFloat, dy: CGFloat, inverted: Bool) {
        guard running, mouseMode, !busy else { return }
        let sign: CGFloat = inverted ? 1 : -1
        if lastMouse == nil { beginTracking(at: model?.hover ?? lastHover) }
        applyDelta(CGVector(dx: sign * dx * 1.5 / 160 * gain, dy: sign * dy * 1.5 / 160 * gain))

        scrollEnd?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self, self.mouseMode, !self.flag.inside else { return }
            self.endTracking(flush: true)
        }
        scrollEnd = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: item)
    }

    // MARK: Dedo virtual

    private func beginTracking(at p: CGPoint) {
        lastMouse = p
        endRequested = false
        model?.hover = p
        if phase == .idle {
            carry = CGVector(dx: 0, dy: 0)
            finger = workCenter
            send(finger, contact: true, down: false)       // contacto nuevo: sin saltos
            phase = .touching
        }
        // Si aun se estaba terminando el movimiento anterior, se continua sin levantar el dedo
    }

    private func endTracking(flush: Bool) {
        lastMouse = nil
        model?.hover = nil
        let pending = abs(carry.dx) > 0.0005 || abs(carry.dy) > 0.0005
        if flush && pending && phase != .idle {
            endRequested = true          // vaciar lo pendiente y despues levantar el dedo
            startPump()
        } else {
            stopPump()
            carry = CGVector(dx: 0, dy: 0)
            if phase != .idle { send(finger, contact: false, down: false) }
            phase = .idle
            endRequested = false
        }
    }

    private func track(to p: CGPoint) {
        guard let last = lastMouse else { beginTracking(at: p); return }
        let d = CGVector(dx: (p.x - last.x) * gain, dy: (p.y - last.y) * gain)
        lastMouse = p
        model?.hover = p
        applyDelta(d)
    }

    private func applyDelta(_ d: CGVector) {
        guard phase != .idle else { return }
        carry.dx = min(max(carry.dx + d.dx, -4), 4)
        carry.dy = min(max(carry.dy + d.dy, -4), 4)
        startPump()
    }

    private func startPump() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: tickInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pumpTick() }
        }
    }

    private func stopPump() {
        timer?.invalidate()
        timer = nil
    }

    private func clampToWork(_ q: CGPoint) -> CGPoint {
        CGPoint(x: min(max(q.x, workMin.x), workMax.x),
                y: min(max(q.y, workMin.y), workMax.y))
    }

    private func pumpTick() {
        guard phase != .idle else { stopPump(); return }

        // Dedo levantado para recolocarlo: esperar un instante y apoyarlo en el centro
        if phase == .lifted {
            if liftWait > 0 { liftWait -= 1; return }
            finger = workCenter
            send(finger, contact: true, down: false)
            phase = .touching
            return
        }

        let pending = abs(carry.dx) > 0.0005 || abs(carry.dy) > 0.0005
        if !pending {
            if endRequested {
                send(finger, contact: false, down: false)
                phase = .idle
                endRequested = false
            }
            stopPump()
            return
        }

        // Un paso de como maximo maxStep por eje, siempre dentro de la zona de trabajo
        let step = CGVector(dx: min(max(carry.dx, -maxStep), maxStep),
                            dy: min(max(carry.dy, -maxStep), maxStep))
        let clamped = clampToWork(CGPoint(x: finger.x + step.dx, y: finger.y + step.dy))
        carry.dx -= clamped.x - finger.x
        carry.dy -= clamped.y - finger.y
        finger = clamped
        send(finger, contact: true, down: false)

        // Si el dedo llego al borde con movimiento pendiente hacia ese lado: levantar y recolocar
        let eps: CGFloat = 0.0005
        let blockedX = (carry.dx > eps && finger.x >= workMax.x - eps) || (carry.dx < -eps && finger.x <= workMin.x + eps)
        let blockedY = (carry.dy > eps && finger.y >= workMax.y - eps) || (carry.dy < -eps && finger.y <= workMin.y + eps)
        if blockedX || blockedY {
            send(finger, contact: false, down: false)
            phase = .lifted
            liftWait = 2     // ~16 ms
        }
    }
}
