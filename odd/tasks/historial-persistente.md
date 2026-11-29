# Historial persistente (1.1.0)

Objetivo: B0, H1, H3 y H5 (períodos y grabador) del plan 03 v4. Rama `feat/historial-persistente` desde `main` e395e82, sin push ni merge hasta que el usuario lo diga.
Entrega: `ask-on-risk`; la 1.1.0 sale junto con el tablero de `main`. Tests: `swift test` (swift-testing); app: `CONFIGURATION=Debug ./scripts/bundle.sh`.

## Specs

- S1 (B0): «tope del lado del servidor para todo comando remoto, centralizado en SSHConnectionPool.run (timeout -k 2 <tope − 1 s>; si no hay timeout, igual que hoy). TDD y verificador independiente (riesgo 3).»
- S2 (H1): «almacén SQLite según el § 9 del plan (riesgo 1 y 4, verificador al cierre de la feature).» Especificación de trabajo: `docs/tasks/H1.md`.
- S3 (H3): grabador según el § 3 del plan. Instalarlo o cambiar cualquier servidor necesita autorización explícita del usuario, con los comandos a la vista.
- S4 (H5): «Ampliar» con 7 días, 30 días y 1 año; estado del grabador en Ajustes → Servidores.
- S5: «No hagas push, no publiques y no mergees a main hasta que lo diga.» Servidores: solo lectura en smx_prod y smx-v2.

## Tasks

| ID | Specs | Ruta | Estado | Evidencia |
|---|---|---|---|---|
| B0 | S1 | inline (Claude) + verificador independiente (Codex GPT-6.2 Sol high, solo lectura) | verificando | `d9b674b`; RED por compilación, GREEN 731 tests; smx_prod: 124 a los 2 s sin huérfanos |
| H1 | S2 | delegada: worker de Codex GPT-6.2 Sol high, sin sandbox (pedido del usuario), en Orca (worktree `h1-almacen`), revisión y ajustes de Claude; carpetas disjuntas con B0 | en curso | — |
| H3 | S3 | a decidir al cerrar H1 | pendiente | — |
| H5 | S4 | a decidir al cerrar H1 | pendiente | — |
| VH | S2–S4 | verificador independiente al cierre | pendiente | — |

## Log

- L1 (2026-11-29, pedido del usuario): «Objetivo de esta sesión: implementar la 1.1.0 empezando por B0 y siguiendo con H1, según el plan. B0: tope del lado del servidor para todo comando remoto, centralizado en SSHConnectionPool.run (timeout -k 2 <tope − 1 s>; si no hay timeout, igual que hoy). TDD y verificador independiente (riesgo 3). H1: almacén SQLite según el § 9 del plan (riesgo 1 y 4, verificador al cierre de la feature).» Y: «Ya que utilizamos orca, que te parece delegar la implementacion a codex o lo que consideres encesario para sacarle el peso a claude y que este se encargue de revisar y hacer los ajustes que sean necesario».
- L2: decisión de ruta. B0 es chico y central: lo escribe Claude en línea; Codex lo verifica (modelo distinto, sin anclaje). H1 es el bloque grande y bien especificado: lo escribe Codex en un worktree propio en paralelo con B0; Claude fija el esquema y el contrato en `docs/tasks/H1.md`, revisa el diff, ajusta y mergea a la rama.
- L3: decisiones de H1 dentro del plan. Tablas de 1.1.0: `series`, `step`, `tenMinute`, `gap`; `cursor`, `processSample`, `event` e `incident` entran con H3/H2 como migración aditiva (`user_version` 2). Contenedores por nombre (sobreviven a la recreación). Compactación y purga oportunistas dentro de `record` (sin timers).
- L4 (2026-11-29, usuario): «utiliza el modelo ideal con el effort ideal para realizar las tareas» y «Mandalo en skip permissions». Codex pasa a GPT-6.2 Sol en high con `--dangerously-bypass-approvals-and-sandbox`; el primer intento corría en low y se descartó sin cambios.
- L5: B0 hecho. El tope viaja como parámetro `remoteLimit` de `SSHSession.run` y lo arma `RemoteCommand.line` (`if timeout -k 2 1 true …; then set -- timeout -k 2 N; fi; exec "$@" sh -c <línea>`), así los tests existentes siguen viendo el comando original. Código 124 → `ActionError.timeout` sin descartar la conexión. Risk: item 3 (código compartido por todos los comandos remotos).
