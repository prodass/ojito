# Plan de implementación

> **Estado:** todas las tareas del plan están cerradas (hasta V1). Ver `docs/ESTADO.md` para lo hecho, lo pendiente y cómo seguir.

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
| D1 | Rediseño visual: Liquid Glass, fondo vivo, transiciones (pedido del usuario) | W5 | `App/Ojito/Theme/`, `App/Ojito/Views/`, vistas de `MenuBar/`, `docs/DESIGN.md` |
| W6 | Alertas sin rebote, contenedores en bucle, top de procesos (ideas de davish, reimplementadas) | I1b | ver `docs/tasks/W6.md` |
| W7a | Terminal integrada por servidor (SwiftTerm) y app de terminal por defecto | I1c | ver `docs/tasks/W7a.md` |
| W7b | Tráfico de nginx, análisis de contenedores y logs | W6 | ver `docs/tasks/W7b.md` |
| R1 | Revisión ciega (jueces) de I1a–I1c, W6 y W7 contra SPEC/ARCHITECTURE | I1c, W6, W7a, W7b | ninguno (solo reporta) |
| V1 | Validación visual contra los mockups e iteración | R1 | `App/` |
| B1 | Marca: ícono Liquid Glass, glifo de la barra con expresiones, personaje y wordmark | V1 | ver `docs/tasks/B1.md` |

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

## Ejecución en Orca
Para arrancar en una sesión nueva: «Arrancá la ola 1 de Ojito según `docs/PLAN.md` § Ejecución en Orca».

1. La sesión principal orquesta desde `main`: carga la skill `orchestration` y lanza un worker de Orca por tarea, cada uno en su worktree desde `main`, con el prompt «Ejecutá la tarea `docs/tasks/<ID>.md`» y el modelo de la tabla.
2. Olas: W1–W4 en paralelo → W5 (cuando W4 esté mergeada) e I1a (cuando estén W1–W3) → I1b → I1c → R1 → V1.
3. Al terminar un worker, el orquestador revisa que el diff no salga de las carpetas de la tarea y que build, tests y `bundle.sh` estén en verde, y le pide al usuario el OK para mergear a `main`.
4. Sin remoto de GitHub, cada worker commitea en su rama y el merge es local. Con remoto, se trabaja con PRs.

| Tarea | Modelo | Por qué |
|---|---|---|
| W1, W3, W5, I1c, W6, W7b | sonnet | implementación acotada con contratos ya decididos |
| W2, I1a, W7a | opus | SSH, credenciales, host keys e inyección de comandos |
| I1b | opus | concurrencia: polling, cancelación, sueño/despertar |
| W4, B1 | opus | define la identidad visual y el sistema de animación que reusan W5 y V1 |
| R1 | opus | jueces |
| V1 | sonnet | comparación contra mockups y medición con Instruments |

## Hitos
- **M1 (después de las olas 1 y 2):** la app corre con datos mock, la UI completa y el Core lee servidores reales.
- **M2 (después de I1c):** monitorea servidores reales por SSH con alertas y se configura desde la app.
- **M3 (después de V1):** se ve como los mockups y queda empaquetada como `.app`.
