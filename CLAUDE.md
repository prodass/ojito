# VPS Monitor — guía para agentes

App nativa de macOS (menu bar + ventana) para ver y gestionar VPS en tiempo real.
Leé `docs/SPEC.md` (qué), `docs/ARCHITECTURE.md` (cómo) y `docs/DESIGN.md` (cómo se ve) antes de tocar código.
Si te asignaron una tarea, tu fuente de verdad es `docs/tasks/<ID>.md`.

## Stack (no negociable)

- Swift 6, SwiftUI, macOS 14+ (`@Observable`, `MenuBarExtra`).
- **Swift Package Manager, sin Xcode.** Se compila con Command Line Tools.
- Tests con **swift-testing** (`import Testing`, `@Test`, `#expect`). Nada de XCTest.
- SSH con **Citadel** (sobre swift-nio-ssh). Credenciales en **Keychain**, nunca en disco ni en UserDefaults.
- Sin dependencias nuevas fuera de las listadas en `docs/ARCHITECTURE.md` sin justificarlo en el PR.

## Comandos

```bash
swift build                 # compila
swift test                  # corre todos los tests
swift run VPSMonitor        # corre la app (sin bundle)
./scripts/bundle.sh         # arma build/VPSMonitor.app (release)
```

Antes de dar una tarea por terminada: `swift build` y `swift test` en verde, sin warnings nuevos.

## Estructura

```
Sources/VPSMonitorCore/   lógica pura, sin SwiftUI. Testeable.
  Models/                 Server, Metrics, ServerStatus, Container, Service…
  Sources/                protocolos MetricsSource / ServerActions / ProviderClient
  Parsing/                parser de la salida del collector (W1)
  Transport/              SSH con Citadel (W2)
  Credentials/            Keychain (W2)
  Providers/              APIs Hetzner / DigitalOcean / Vultr (W3)
  Alerts/                 motor de umbrales (W5)
  Mock/                   MockMetricsSource con datos de los mockups
Sources/VPSMonitor/       target ejecutable SwiftUI
  Theme/                  tokens de diseño (colores, tipografía, spacing)
  Views/                  Dashboard, Detalle, componentes (W4)
  MenuBar/                popover de la barra (W5)
Tests/VPSMonitorCoreTests/
  Fixtures/               salidas reales de servidores para el parser
```

## Reglas

- **Contratos primero.** Los protocolos y modelos de `Models/` y `Sources/` son el contrato entre tareas paralelas. No los cambies en una tarea de feature; si hace falta, proponelo en el PR y avisá.
- **Respetá tu carpeta.** Cada tarea en `docs/tasks/` dice qué carpetas le pertenecen. No edites archivos de otra tarea (evita conflictos entre worktrees).
- **TDD** en `VPSMonitorCore`: test rojo → implementación → verde → refactor. La UI no lleva tests unitarios, se valida contra los mockups.
- Concurrencia: Swift 6 strict concurrency. Modelos `Sendable`, transporte como `actor`, estado de UI en `@MainActor @Observable`.
- La UI siempre arranca con `MockMetricsSource` si no hay servidores configurados (`--mock` también lo fuerza).
- Nada de secretos en logs, tests ni fixtures (IPs de documentación: 203.0.113.0/24, 198.51.100.0/24).
- Textos de la UI en español rioplatense.
- Commits chicos, en español, en imperativo: `Agrega parser de /proc/meminfo`.
