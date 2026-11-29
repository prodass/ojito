# Plan de implementación

Pensado para Orca: **una tarea = un worktree = un agente**. Cada tarea tiene su prompt autocontenido en `docs/tasks/<ID>.md`.

```
F0 Fundación ──► Ola 1 (en paralelo) ─────────────────────► I1 Integración ──► R1 Jueces ──► V1 Validación UI ──► merge
                 W1 Collector + parser
                 W2 SSH + Keychain
                 W3 APIs de proveedores
                 W4 UI Dashboard + Detalle (con mock)
                 W5 Menu bar + alertas + notificaciones
```

| ID | Tarea | Depende de | Carpetas propias (solo estas se tocan) |
|---|---|---|---|
| F0 | Fundación: que el esqueleto compile y los tests pasen en la Mac | — | todo el repo |
| W1 | `collector.sh`, parser, cálculo de deltas, historial | F0 | `Core/Parsing/`, `Core/History/`, `Core/Resources/`, `Tests/…/Parsing*`, `Tests/…/History*`, `Tests/…/Fixtures/` |
| W2 | Pool de conexiones SSH (Citadel), exec con timeout, Keychain | F0 | `Core/Transport/`, `Core/Credentials/`, `Tests/…/Transport*`, `Tests/…/Credentials*` |
| W3 | Clientes de Hetzner, DigitalOcean y Vultr | F0 | `Core/Providers/`, `Tests/…/Providers*` |
| W4 | Dashboard y Detalle en SwiftUI, con `MockMetricsSource` | F0 | `App/Views/` |
| W5 | Popover y label de la barra, `AlertEngine`, notificaciones | F0 | `App/MenuBar/`, `App/Services/`, `Core/Alerts/`, `Tests/…/Alerts*` |
| I1 | `SSHMetricsSource` + `SSHActions`, store real, persistencia, preferencias, alta de servidores, acciones | W1–W5 mergeadas | todo |
| R1 | Revisión ciega (jueces) de I1 contra SPEC/ARCHITECTURE | I1 | ninguno (solo reporta) |
| V1 | Validación visual contra los mockups e iteración | R1 | `App/` |

`Core/` = `Sources/VPSMonitorCore/`, `App/` = `Sources/VPSMonitor/`, `Tests/…/` = `Tests/VPSMonitorCoreTests/`.

## Reglas de la ola paralela
1. Los contratos (`Core/Models/`, `Core/Sources/Contracts.swift`) quedan **congelados** desde F0. Si una tarea necesita cambiarlos, lo anota en su PR en «Cambios de contrato propuestos» y no los toca. I1 los consolida.
2. `Package.swift` lo toca solo F0 (Citadel ya queda declarado ahí).
3. `App/VPSMonitorApp.swift` y `App/Store/MonitorStore.swift` no se tocan en la ola 1. W4 y W5 consumen el store tal como está; lo que les falte lo simulan dentro de su carpeta (por ejemplo, un `extension MonitorStore` en su propia carpeta) y lo documentan para I1.
4. Cada PR incluye: qué hizo, cómo se prueba, cambios de contrato propuestos y deuda técnica.

## Definición de terminado (todas las tareas)
- `swift build` y `swift test` en verde, sin warnings nuevos (strict concurrency).
- En `Core/`, cada comportamiento nuevo tiene un test escrito antes (TDD).
- No se tocaron carpetas ajenas.
- PR contra `main` con la plantilla de arriba.

## Hitos
- **M1 (después de la ola 1):** la app corre con datos mock y la UI completa.
- **M2 (después de I1):** monitorea servidores reales por SSH con alertas.
- **M3 (después de V1):** se ve como los mockups y queda empaquetada como `.app`.
