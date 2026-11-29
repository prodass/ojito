# Ojito — guía para agentes

App nativa de macOS (menu bar + ventana) para ver y gestionar VPS en tiempo real.
Leé `docs/ESTADO.md` (dónde estamos), `docs/SPEC.md` (qué), `docs/ARCHITECTURE.md` (cómo) y `docs/DESIGN.md` (cómo se ve) antes de tocar código.
Si te asignaron una tarea, tu fuente de verdad es `docs/tasks/<ID>.md`.

## Stack (no negociable)

- Swift 6, SwiftUI, **macOS 27+** (`@Observable`, `MenuBarExtra`, Liquid Glass). Sin ramas `#available`: usá la API más nueva directamente, pero verificala antes en el SDK de Xcode 27.2 o en la documentación de Apple (no la supongas de memoria).
- UI solo con frameworks nativos: SwiftUI, Swift Charts, SF Symbols (efectos de símbolo), Observation. Nada de librerías de UI o animación de terceros.
- **Xcode instalado, sin `.xcodeproj` versionado.** `OjitoCore` es un paquete SwiftPM (`Package.swift` en la raíz). La app es un target de Xcode descrito en `App/project.yml` y generado con **XcodeGen**; `App/Ojito.xcodeproj` no se commitea. Con solo Command Line Tools la app no compila (el SDK de macOS 27 implementa `@State` como macro y `SwiftUIMacros` solo viene con Xcode).
- El nombre de la app, el bundle id, el servicio de Keychain y la carpeta de Application Support salen de `AppIdentity` (Core). No los repitas como literales.
- Tests con **swift-testing** (`import Testing`, `@Test`, `#expect`). Nada de XCTest.
- SSH con **Citadel** (sobre swift-nio-ssh). Credenciales en **Keychain**, nunca en disco ni en UserDefaults.
- Sin dependencias nuevas fuera de las listadas en `docs/ARCHITECTURE.md` sin justificarlo en el PR.

## Comandos

```bash
swift build                                   # compila OjitoCore
swift test                                    # tests de OjitoCore
xcodegen generate --spec App/project.yml      # genera App/Ojito.xcodeproj
open App/Ojito.xcodeproj                      # Run en Xcode (previews, debugger, Instruments)
CONFIGURATION=Debug ./scripts/bundle.sh       # build de iteración (rápido)
./scripts/bundle.sh                           # build release: solo para medir CPU/RAM y para el cierre
open build.noindex/Ojito.app --args --mock            # corre el .app con datos de ejemplo
```

Antes de dar una tarea por terminada: `swift build`, `swift test` y, si tocaste `App/`, `CONFIGURATION=Debug ./scripts/bundle.sh` en verde (release solo si medís rendimiento), sin warnings nuevos. Si agregás archivos en `App/Ojito/`, no hace falta tocar `project.yml`: XcodeGen toma la carpeta entera.

## Estructura

```
Package.swift             paquete SwiftPM: solo OjitoCore y sus tests
Sources/OjitoCore/        lógica pura, sin SwiftUI. Testeable.
  Models/                 Server, Metrics, ServerStatus, Container, Service…
  Sources/                contratos: MetricsSource / ServerActions / ProviderClient, AppIdentity, ShellQuote
  Parsing/                parser de la salida del collector (W1)
  History/                historial en memoria (W1)
  Transport/              SSH con Citadel (W2)
  Credentials/            Keychain (W2)
  Providers/              APIs Hetzner / DigitalOcean / Vultr (W3)
  Alerts/                 motor de umbrales (W5)
  Mock/                   MockMetricsSource con datos de los mockups
  Resources/              collector.sh
Tests/OjitoCoreTests/
  Fixtures/               salidas reales de servidores para el parser
App/
  project.yml             spec de XcodeGen (target Ojito, depende de OjitoCore)
  Ojito/                  app SwiftUI
    Info.plist
    Theme/                tokens de diseño (colores, tipografía, spacing)
    Store/                MonitorStore
    Views/                Dashboard, Detalle, componentes (W4)
    MenuBar/              popover de la barra (W5)
```

## Diseño y rendimiento (prioridad del producto)

Ojito tiene que verse excelente y moverse fluido sin pesar. Muchas animaciones y mucha estética, pero cada una medida y barata. Las reglas concretas y los presupuestos están en `docs/DESIGN.md` § «Movimiento y rendimiento»; respetalos en todo PR que toque `App/`.

- Simple y limpio: la solución más chica que cumpla. Sin capas, protocolos ni genéricos «por si acaso».
- Animaciones con los tokens de `Theme.Motion` (springs del sistema), nunca valores sueltos. Siempre respetan «Reducir movimiento».
- Una animación que corre sin interacción solo vive mientras su vista está visible.
- Un poll de un servidor redibuja solo lo de ese servidor (Observation granular, subvistas chicas).
- Medí antes de afirmar: Instruments (plantilla SwiftUI) para hitches y conteo de `body`, Monitor de Actividad para CPU y RAM.

## Reglas

- **Cero basura en la Mac (regla principal).** El único build de la app es `./scripts/bundle.sh`, que deja todo en `build.noindex/` (Spotlight no lo indexa). No compiles la app en otras rutas (scratchpad, `/tmp`, DerivedData de Xcode) ni dejes copias de `Ojito.app`. No instales nada, no registres apps, no cierres instancias de Ojito que no lanzaste vos (medí por PID). Antes de terminar, borrá todo lo temporal que creaste.
- **Contratos primero.** Los protocolos y modelos de `Models/` y `Sources/` son el contrato entre tareas paralelas. No los cambies en una tarea de feature; si hace falta, proponelo en el PR y avisá.
- **Respetá tu carpeta.** Cada tarea en `docs/tasks/` dice qué carpetas le pertenecen. No edites archivos de otra tarea (evita conflictos entre worktrees).
- **TDD** en `OjitoCore`: test rojo → implementación → verde → refactor. La UI no lleva tests unitarios, se valida contra los mockups.
- Concurrencia: Swift 6 strict concurrency. Modelos `Sendable`, transporte como `actor`, estado de UI en `@MainActor @Observable`.
- Sin servidores configurados, la UI arranca con `MockMetricsSource` salvo que el usuario apague la demo en Ajustes (`--mock` la fuerza siempre).
- Nada de secretos en logs, tests ni fixtures (IPs de documentación: 203.0.113.0/24, 198.51.100.0/24).
- Textos de la UI en español rioplatense.
- Todo comando remoto que interpole un nombre (contenedor, servicio, unidad) pasa por `ShellQuote`. Nunca concatenes strings de shell a mano.
- Código sin comentarios: si algo necesita explicación, renombrá o extraé. La explicación va en el commit o el PR.
- Commits chicos, conventional commits en español e imperativo: `feat(parsing): agrega parser de /proc/meminfo`. Sin líneas de coautoría.
