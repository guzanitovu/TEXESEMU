# TexasEmu – Emulador nativo TI-Nspire para macOS

SwiftUI + motor original Firebird (C/C++). Sin Qt.

## Problemas que se corrigieron respecto a la versión anterior

1. **Dos puntos de entrada `@main`** → solo queda `TexasEmuApp.swift`
2. **ContentView antiguo** (“Hello, world!”) eliminado
3. **Bridging Header** configurado: `Bridging/TexasEmu-Bridging-Header.h`
4. **Linker**: `-lz` (zlib)
5. **Header Search Paths**: Core + Bridging
6. **Sandbox desactivado** (necesario para abrir Boot1/Flash y para JIT)
7. **Hardened Runtime** activado
8. **Archivos OS conflictivos excluidos**: solo se usa `os-linux.c` (ya tiene código Apple Silicon)
9. **gif** stubbeado (el submódulo original no venía completo)
10. Nombre del producto: **TexasEmu**

## Cómo abrir y compilar

1. Abre `TexasEmu.xcodeproj` en Xcode.
2. Selecciona el target **TexasEmu**.
3. **Signing & Capabilities**:
   - Elige tu Team
   - Si aparece Hardened Runtime, añade el entitlement:
     **Allow Execution of JIT-compiled Code** (`com.apple.security.cs.allow-jit`)
4. Verifica en Build Settings:
   - Objective-C Bridging Header = `Bridging/TexasEmu-Bridging-Header.h`
   - Other Linker Flags = `-lz`
   - Header Search Paths contiene `$(SRCROOT)/Core` y `$(SRCROOT)/Bridging`
5. Build & Run (⌘R). Debe ser **macOS** (no iOS).

### Si aún falla la compilación

- Asegúrate de que **no** se compilan: `os-win32.c`, `os-android.cpp`, `os-emscripten.c`, (`os-macos.c`).
- Si un `.S` da error, quítalo del target temporalmente (JIT se desactiva con `NO_TRANSLATION`).
- Si falta un símbolo, copia el mensaje de error completo.

## Uso

1. descarga el dmg y el zip recursos. instala el programa.
2. Selecciona archivos **Boot1** y **Flash** (solo si es necesario)
3. Pulsa **Start**
4. Usa el teclado del Mac, el keypad en pantalla o el touchpad (el pad de la calculadora funciona con click derecho y se pone en azul)
5. tiene un modulo de carga de archivos tus y un modulo de compilación de codigo LUA que compila un .tns para la creación de programas personalizados.

## Archivos necesarios

Necesitas dumps de calculadora real:
- `boot1.img` (o similar)
- imagen Flash compartido en el zip recursos.

Sin ellos el emulador no puede arrancar (es normal).
