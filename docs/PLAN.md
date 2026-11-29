# Plan de implementación

Pensado para Orca: **una tarea = un worktree = un agente**. Cada tarea tiene su prompt autocontenido en `docs/tasks/<ID>.md`.

```
F0 Fundación ──► Ola 1 (en paralelo) ──► Ola 2 (en paralelo) ──► I1b Store ──► I1c UI de config ──► R1 Jueces ──► V1 Validación UI ──► merge
                 W1 Collector + parser    W5 Menu bar + alertas (después de W4)
                 W2 SSH + Keychain        I1a Core real por SSH (después de W1–W3)
                 W3 APIs de proveedores
                 W4 UI Dashboard + Detalle
```

W5 va después de W4 para reusar `App/Views/Components/` (`StatusDot`, `UsageBar`…) en lugar de duplicarlos. I1 se partió en tres tareas para que cada PR se pueda revisar solo.

| ID | Tarea | Depende de | Carpetas propias (solo estas se tocan) |
|---|---|---|---|
| F0 | Fundación: Ojito compilando con Xcode + SwiftPM, contratos ajustados | — | todo el repo |
| W1 | `collector.sh`, parser, cálculo de deltas, historial | F0 | `Core/Parsing/`, `Core/History/`, `Core/Resources/`, `Tests/…/Parsing*`, `Tests/…/History*`, `Tests/…/Fixtures/` |
| W2 | Pool de conexiones SSH (Citadel), exec con timeout, Keychain | F0 | `Core/Transport/`, `Core/Credentials/`, `Tests/…/Transport*`, `Tests/…/Credentials*` |
| W3 | Clientes de Hetzner, DigitalOcean y Vultr | F0 | `Core/Providers/`, `Tests/…/Providers*` |
| W4 | Dashboard y Detalle en SwiftUI, con `MockMetricsSource` | F0 | `App/Views/` |
| W5 | Popover y label de la barra, `AlertEngine`, notificaciones | W4 | `App/MenuBar/`, `App/Services/`, `Core/Alerts/`, `Tests/…/Alerts*` |
| I1a | `SSHMetricsSource` + `SSHActions` | W1, W2, W3 | `Core/Live/`, `Tests/…/Live*` |
| I1b | Store real: historial, alertas, persistencia, bootstrap, proveedor, sueño/despertar | I1a, W5 | `App/Store/`, `App/OjitoApp.swift`, `Core/Persistence/`, `Tests/…/Persistence*`, `Tests/…/Store*` |
| I1c | Alta y edición de servidores, Preferencias, navegación menu bar → Detalle, acciones con confirmación | I1b | `App/` |
| R1 | Revisión ciega (jueces) de I1a–I1c contra SPEC/ARCHITECTURE | I1c | ninguno (solo reporta) |
| V1 | Validación visual contra los mockups e iteración | R1 | `App/` |

`Core/` = `Sources/OjitoCore/`, `App/` = `App/Ojito/`, `Tests/…/` = `Tests/OjitoCoreTests/`.

## Reglas de las olas paralelas
1. Los contratos (`Core/Models/` y `Core/Sources/`: protocolos, `AppIdentity`, `ShellQuote`) quedan **congelados** desde F0. Si una tarea necesita cambiarlos, lo anota en su PR en «Cambios de contrato propuestos» y no los toca. I1a e I1b los consolidan.
2. `Package.swift` y `App/project.yml` los toca solo F0. Los archivos nuevos dentro de `App/Ojito/` no requieren tocar `project.yml`.
3. `App/OjitoApp.swift` y `App/Store/MonitorStore.swift` no se tocan en las olas 1 y 2. W4 y W5 consumen el store tal como está; lo que les falte lo simulan dentro de su carpeta (por ejemplo, un `extension MonitorStore` en su propia carpeta) y lo documentan para I1b.
4. Cada PR incluye: qué hizo, cómo se prueba, cambios de contrato propuestos y deuda técnica.

## Definición de terminado (todas las tareas)
- `swift build` y `swift test` en verde, sin warnings nuevos (strict concurrency).
- Si tocó `App/`: `./scripts/bundle.sh` en verde y la app abre con `--mock`.
- En `Core/`, cada comportamiento nuevo tiene un test escrito antes (TDD).
- No se tocaron carpetas ajenas.
- PR contra `main` con la plantilla de arriba.

## Hitos
- **M1 (después de las olas 1 y 2):** la app corre con datos mock, la UI completa y el Core lee servidores reales.
- **M2 (después de I1c):** monitorea servidores reales por SSH con alertas y se configura desde la app.
- **M3 (después de V1):** se ve como los mockups y queda empaquetada como `.app`.
