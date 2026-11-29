# Plan 02 — Rendimiento, Detalle agrupado, terminal inmersiva y agentes de IA

**Estado:** Fase A, Fase B y R2 cerradas (2026-11-29), con I3, IA4 e IA5; falta validar en vivo y V2 · **Fecha:** 2026-11-29 · **Base:** `main` 59f92f2
**Plan anterior:** `docs/PLAN.md` (plan 01, cerrado hasta V1).

Cinco frentes en orden de valor y riesgo: dos pendientes chicos, menos carga sobre los servidores, un Detalle agrupado, una terminal protagonista y agentes de IA que usan la suscripción de Claude de esta Mac.

## Resumen de decisiones

| Frente | Decisión propuesta |
|---|---|
| Pendientes | Firma estable con una identidad local fuera del repo; error de Llavero separado del rechazo del servidor. |
| Datos | Cambiar `light`/`full` por **secciones con cadencia propia según quién las mira**. Stats de contenedores leídas de cgroups en vez de `docker stats`. |
| UI | Detalle con encabezado compacto y **pestañas**: Resumen, Contenedores, Servicios y discos, Procesos, Tráfico, Registro. Se valida con mockup antes de codear. |
| Terminal | La sesión vive en el store. Modo inmersivo: terminal a pantalla completa con panel lateral de stats y agente. |
| Agentes | Correr el `claude` instalado en modo headless. Fase 1 analista sin herramientas; fase 2 operador con herramientas de Ojito y aprobación por comando. |

---

## 0. Pendientes de la sesión anterior

### P1 — Firma estable (Llavero sin prompts en cada build)

**Problema:** `App/project.yml:39` firma ad-hoc (`CODE_SIGN_IDENTITY: "-"`). Cada build cambia el cdhash y el Llavero vuelve a pedir permiso. Mientras el diálogo está abierto, las lecturas fallan.
**Hoy:** `security find-identity -v -p codesigning` devuelve 0 identidades en esta Mac.

**Propuesta:**
1. El usuario crea una identidad una sola vez, con una de dos opciones:
   - «Apple Development» desde Xcode → Settings → Accounts, con un Apple ID gratis. Recomendada.
   - Un certificado autofirmado de firma de código desde Acceso a Llaveros, si no quiere usar el Apple ID.
2. `scripts/bundle.sh` lee `OJITO_SIGN_IDENTITY` (y `OJITO_TEAM_ID` si hace falta) de un `App/Signing.local.xcconfig` ignorado por git. Si no existe, sigue ad-hoc como hoy.
3. Nada del equipo ni de la identidad entra al repo público.

**Aceptación:** dos builds seguidos con `codesign -dr -` muestran el mismo designated requirement, y el Llavero no vuelve a preguntar.

### P2 — «El servidor rechazó las credenciales» cuando falla el Llavero

**Problema:** `SSHCredentialResolver.swift:18-41` lanza `ActionError.permissionDenied` para fallas locales (Llavero ilegible, secreto faltante, llave en disco ilegible). `RejectionBlock.swift:72` titula todo como rechazo del servidor.

**Propuesta:** un caso nuevo en el contrato, `ActionError.localCredentialUnavailable(String)` → `ConnectionRejection.localCredential(String)` (`Models/ServerStatus.swift`).
- Lo lanzan el resolver y `SSHKeyParser` (passphrase incorrecta, llave ilegible).
- `permissionDenied` queda solo para el rechazo real de `CitadelConnector.swift:38`.
- Textos: título «No se pudo usar la credencial guardada en esta Mac», con el detalle debajo y las acciones «Reintentar» y «Editar servidor».
- Sin comparar strings. Tests del mapeo error → rechazo.

Es un **cambio de contrato** (Models): la App es el único consumidor.

---

## 1. Rendimiento y carga de datos

### Diagnóstico

| # | Hallazgo | Evidencia |
|---|---|---|
| D1 | El servidor enfocado se pollea cada 2 s y el resto cada 10 s, **aunque no haya ventana ni popover abiertos**. | `ServerMonitor.swift:258`, `MonitorStore.swift:70` |
| D2 | Cada poll light corre `docker ps -a`, un `docker inspect` de **todos** los contenedores y un `systemctl is-active` **por servicio**. En el servidor enfocado eso pasa 30 veces por minuto. | `collector.sh:56-79`, `:127-133` |
| D3 | **Por qué no se ven las stats:** el primer poll full sale antes de que se dibujen las filas, así que va sin targets y `DOCKERSTATS` vuelve vacío. Las stats aparecen recién en el siguiente full, unos 10 s después. Cuando cambian los targets no se dispara ningún poll. | `ServerMonitor.swift:249-256`, `ContainersSection.swift:55-63`, `MonitorStore.swift:334-355` |
| D4 | `docker stats --no-stream` tarda 1–2 s por diseño (toma dos muestras) y carga a `dockerd`. | `collector.sh:70-73` |
| D5 | Entre fulls, `keepingFullDetail` muestra stats de hasta 10 s como si fueran actuales. | `ServerMonitor.swift:325-331` |
| D6 | Procesos y nginx (`tail -n 5000` + `awk` + `sort`) corren cada 10 s aunque esas secciones estén fuera de la vista. | `collector.sh:81-124` |
| D7 | La API del proveedor se consulta cada 60 s por servidor aunque nadie mire. | `ServerMonitor.swift:291-302` |
| D8 | `cpuSparkline` se recalcula en cada poll de cada servidor, aunque ninguna vista lo muestre. | `ServerMonitor.swift:238`, `MetricsHistory.swift:60-65` |

Llamadas a `dockerd` por minuto en el servidor enfocado, hoy: 30 `ps` + 30 `inspect` + 6 `stats` = **66**.

### Propuesta: secciones con cadencia según interés

El monitor deja de elegir entre `light` y `full`. En cada poll calcula qué **secciones** tocan, según quién las está mirando, y el collector corre solo esas (`OJITO_SECTIONS=core,docker,…`). Sigue siendo un exec por poll.

La UI declara su interés con una sola API del store: qué servidor está enfocado, qué pestaña está visible y si la app está visible. Esa API reemplaza a `focusedServerID` y a `setVisibleContainers`.

| Sección | Contenido | Enfocado | Visible, no enfocado | App oculta |
|---|---|---|---|---|
| `core` | `/proc` stat, mem, load, net, uptime | 5 s | 30 s | 60 s |
| `disk` | `df` | 60 s | 5 min | 10 min |
| `os` | `os-release` | una vez por conexión | ← | ← |
| `docker` | `docker ps` + stats por cgroup | 10 s | 60 s | 120 s |
| `restarts` | `docker inspect` de reinicios | 2 min, o al cambiar el estado de un contenedor | 5 min | 10 min |
| `services` | **un solo** `systemctl is-active a b c` + `--failed` | 30 s | 60 s | 120 s |
| `processes` | top de procesos | 10 s con la pestaña Procesos visible | — | — |
| `nginx` | tráfico | 60 s con la pestaña Tráfico visible | — | — |
| proveedor | API de Hetzner/DO/Vultr | 5 min | 15 min | 30 min |

Valores ajustados a pedido del usuario (2026-11-29: «no hace falta que sea casi al instante»). «App oculta» significa sin ventana visible ni popover abierto.

Efectos en las alertas, aceptados:
- CPU sostenido 2 min: con muestras cada 60 s son 2–3 muestras.
- «Caído tras 3 fallos»: con la app oculta tarda unos 3 min en detectarse.
- Reinicios en bucle: `RestartCount` es acumulado, así que 3 reinicios en 5 min se detectan aunque se muestree cada 5 min.

El historial de 15 min pasa de muestras de 2 s a muestras de 5 s. M0 confirma o ajusta estos valores.

### Stats de contenedores sin `docker stats`

Leer los contadores del kernel por contenedor dentro de la sección `docker`. Son lecturas de archivos, no llamadas a `dockerd`:

- cgroup v2 con driver systemd: `/sys/fs/cgroup/system.slice/docker-<id>.scope/{cpu.stat,memory.current,memory.stat,memory.max}`.
- Driver cgroupfs: `/sys/fs/cgroup/docker/<id>/…`.
- CPU % por delta de `usage_usec`, con el mismo patrón que `DeltaCalculator`.
- RAM = `memory.current − inactive_file`, igual que reporta Docker.
- Si no se puede leer (cgroup v1, rootless, permisos), se cae a `docker stats` solo para lo visible, cada 10 s.

**Resultado:** CPU y RAM para **todos** los contenedores en cada poll de `docker`. La RAM llega en el primer poll y la CPU en el segundo (≤ 10 s). Desaparece el problema de los targets visibles y las stats incorrectas.

Llamadas a `dockerd` por minuto en el servidor enfocado con esta propuesta: 6 `ps` + ~0,5 `inspect` = **~7** (−90 %).

### Otros ajustes

- **Botón «Actualizar ahora»** (pedido del usuario, 2026-11-29):
  - En la toolbar del Detalle, con ⌘R, pide en el momento todas las secciones visibles de ese servidor.
  - En el Dashboard actualiza todos los servidores.
  - Mientras hay un pedido en vuelo, el botón muestra un símbolo animado y no encola otro: dos clics no duplican la carga.
  - Usa el mismo `pollNow` del monitor; no es un camino nuevo. Va en M1 (Core) y M3 (App).
- Cuando cambia el interés, se pollean enseguida solo las secciones nuevas: sin esperas de 10 s.
- Cada valor lleva su marca de tiempo. Si tiene más del doble de su cadencia, la UI lo muestra atenuado con «hace 40 s», no como dato vivo.
- `cpuSparkline` se calcula solo cuando una vista lo observa, o se cachea de forma incremental.
- Se registra por sección la duración del exec en el `ConnectionJournal`, para medir antes y después.

### Descartado por ahora

- **Collector en bucle sobre un canal persistente**, para ahorrarse abrir un canal por poll. Gana poco una vez que el poll es barato, y suma riesgo de procesos huérfanos en el servidor. Se reevalúa con los números de M0.
- **nginx incremental por offset del log.** Primero alcanza con correrlo solo con la pestaña visible.

---

## 2. Detalle agrupado

### Diagnóstico

- El Detalle es un único `ScrollView` con 8 bloques iguales separados 28 pt, sin agrupar (`DetailView.swift:15-16`).
- El hero mezcla identidad, acciones, rechazo y anillos (`DetailHeader.swift`).
- El selector de rango flota en su propia fila, lejos de los gráficos que controla (`DetailView.swift:18-23`).
- Los anchos cambian en cada bloque: Contenedores mide 600 de mínimo y Procesos tiene 640 fijos.
- Los discos están escondidos dentro de Servicios (`DetailView.swift:85`).
- Los logs y el registro de conexión solo se ven desde sheets.
- Contenedores, Procesos y Tráfico repiten a mano el mismo esqueleto de card.
- La sidebar del Dashboard tiene «Contenedores» y «Llaves SSH» como «Próximamente».

### Propuesta

```
┌ Encabezado compacto ───────────────────────────────────────────┐
│ ● smx-v2  Online   Ubuntu 24.04 · 8 GB · up 12 d   [Terminal] … │
├ Banner de rechazo / alertas activas (solo si hay) ──────────────┤
│ Resumen │ Contenedores │ Servicios y discos │ Procesos │ Tráfico │ Registro │
├────────────────────────────────────────────────────────────────┤
│ Resumen: anillos · gráficos con su selector de rango adentro    │
│          contenedores con problemas · servicios caídos ·        │
│          tráfico en miniatura · «Ver todo →» abre la pestaña    │
└────────────────────────────────────────────────────────────────┘
```

- **Pestañas** con el selector de vidrio que ya existe (`SegmentedRange`, `glassEffectID`) y atajos ⌘1…⌘6.
- **Resumen** contesta «¿está todo bien?» en una pantalla, sin scroll en una ventana normal.
- **Las pestañas alimentan el plan de datos:** procesos y nginx solo se piden con su pestaña visible. Ordenar la UI también baja la carga.
- `DetailCard(title:symbol:accessory:)` como componente compartido, con una grilla de dos columnas y el mismo ritmo en todas las pestañas.
- Las acciones del servidor pasan a la toolbar. El rechazo se muestra como banner, no dentro del hero.
- La pestaña Registro junta el registro de conexión y los logs. Los sheets de logs por contenedor o servicio se quedan.
- Dashboard: la entrada «Contenedores» de la sidebar pasa a ser una vista global de contenedores de todos los servidores. Sale casi gratis con la sección `docker`. «Llaves SSH» se saca hasta que tenga contenido.

**Alternativa considerada:** scroll único con encabezados de grupo (Sistema, Cargas, Red, Actividad). Muestra todo junto, pero no permite pollear según lo visible y la vista sigue siendo larga. El mockup U0 decide entre las dos.

---

## 3. Terminal inmersiva

### Diagnóstico

- La terminal es un `VSplitView` debajo del Detalle (`TerminalSplit.swift:11-21`): stats y terminal se pelean la altura.
- La sesión vive en el `@State` de `TerminalPanel`. Al cerrar el panel o cambiar el layout se pierden el PTY y el scrollback (`TerminalPanel.swift:9,21`).
- Deuda conocida: el PTY comparte la conexión del pool de polling.

### Propuesta

```
┌ Terminal (protagonista) ─────────────────────────┬ Panel ─────────┐
│ root@smx-v2:~#                                    │ CPU ◔ RAM ◑ Disco ◔ │
│                                                   │ load · red ∿     │
│                                                   │ alertas activas  │
│                                                   │ contenedores ⚠   │
│                                                   ├ Stats │ Agente ─┤
└───────────────────────────────────────────────────┴─────────────────┘
```

1. **`TerminalSessions` en el store** (`@MainActor @Observable`, por servidor). La sesión sobrevive a cambios de layout y de ventana hasta que el usuario la cierra.
   - Guarda un buffer circular de bytes (~512 KB) para repetir el scrollback al volver a montar la vista.
   - Usa una conexión SSH propia, separada del polling: salda la deuda y evita que una salida pesada frene los polls.
2. **Modo inmersivo:** ⌘T cambia el Detalle a terminal a pantalla completa con un panel lateral de ~280 pt, plegable.
   - Los anillos viajan del encabezado al panel con `Motion.hero`. Con «Reducir movimiento» es un fundido.
   - Mientras está activo solo se pide `core` cada 2 s y `docker` cada 10 s.
3. **«Abrir en ventana»** (opcional): `WindowGroup(for: UUID.self)` con la misma sesión. El terminal externo (`TerminalLauncher`) se mantiene.
4. El panel tiene una segunda pestaña **Agente**, que conecta con el frente 4.

Fuera de alcance: varias pestañas de terminal por servidor.

---

## 4. Agentes de IA con la suscripción de esta Mac

### Lo verificado

- En esta Mac están instalados `claude` 2.1.332, `codex` y `gemini`.
- `claude -p` funciona headless con `--output-format stream-json`, `--input-format stream-json`, `--tools ""`, `--allowedTools`, `--permission-mode dontAsk`, `--mcp-config` + `--strict-mcp-config`, `--permission-prompt-tool`, `--append-system-prompt-file`, `--max-turns`, `--resume` y `--no-session-persistence`.
  Fuentes: code.claude.com/docs/en/cli-reference, …/headless.
- **Usa la suscripción** siempre que no se pase `--bare`, porque en modo bare no lee el Llavero ni OAuth.
- No hay SDK oficial para Swift. La vía documentada es correr el CLI como subproceso.

### Política (importante)

La página legal (code.claude.com/docs/en/legal-and-compliance) permite que un usuario use **el binario de Claude Code sin modificar con su propia suscripción**. Prohíbe que apps de terceros ofrezcan el login de Claude.ai o enruten credenciales de otros usuarios.

- **Uso personal:** Ojito nunca toca las credenciales y lanza el CLI del propio usuario. Encaja con el texto, aunque es una inferencia: ninguna página lo dice tal cual. Los límites asumen uso individual y normal, así que **nada automático en bucle**: el agente corre solo cuando el usuario lo pide.
- **Si algún día se distribuye:** cada usuario instala y loguea su propio Claude Code, o se usa una API key. Ojito no puede ofrecer «Iniciar sesión con Claude».

### Arquitectura

```
Ojito ──Process──► claude -p (stream-json, cwd neutro)
  ▲                    │ MCP (fase 2)
  │                    ▼
  └──── socket Unix ◄── ojito-mcp (helper en el bundle) ──► herramientas de Ojito
                                                          (snapshot, historial, logs,
                                                           run_command con aprobación)
```

- **`AgentRunner`** (Core, `actor`) lanza el CLI con `Process` y parsea el stream JSON. Resuelve la ruta de `claude` una vez, porque las apps de GUI no heredan el PATH de la shell; se puede corregir en Ajustes.
- **Directorio de trabajo neutro** en `Application Support/Ojito/agent` (no `/tmp`), para que el CLI no levante hooks ni `.mcp.json` de ningún proyecto. Con `--no-session-persistence` para no dejar transcripts.
- **Fase 1, analista:** sin herramientas (`--tools ""`). Ojito arma el contexto (snapshot, historial resumido, alertas, contenedores) y lo manda por stdin.
  - El agente devuelve diagnóstico y propuestas en un formato fijo: hallazgo, evidencia, acción sugerida, riesgo.
  - Botón «Analizar» en la pestaña Resumen y «Preguntar al agente» en cada alerta.
- **Fase 2, operador:** un MCP de Ojito con herramientas de lectura (`get_snapshot`, `get_history`, `container_logs`, `service_logs`) y una de escritura, `run_command`.
  - **Cada** `run_command` pasa por `--permission-prompt-tool`: Ojito muestra el comando exacto y el servidor, con «Permitir una vez» y «Denegar». En v1 no hay «permitir siempre».
  - Lo ejecuta Ojito por su conexión SSH, con timeout y salida acotada (64 KB). El agente nunca ve credenciales ni tiene shell local.
- **En la terminal:** el panel Agente conversa con el contexto de la sesión. Cada comando propuesto aparece como card con dos acciones:
  - «Insertar en la terminal», la opción por defecto: lo escribe en el PTY y el usuario aprieta Enter.
  - «Ejecutar con aprobación», por el camino de la fase 2.
- **Privacidad:**
  - Opt-in por servidor en Ajustes.
  - Los logs se mandan solo si el usuario los incluye.
  - Antes del primer envío se muestra qué datos salen hacia Anthropic.
  - Las credenciales nunca entran al contexto.
- **Un solo backend (Claude).** `codex exec` queda anotado sin verificar. Sin protocolo de backends hasta que haya un segundo caso real.

### Por qué MCP y no `ssh` desde Bash

Con Bash, el agente tendría una shell local completa y usaría `~/.ssh` por su cuenta. Con el MCP, cada comando pasa por la UI de aprobación y por la conexión ya verificada de Ojito (host keys TOFU incluidas).

---

## Tareas y orden

Las tareas grandes llevan su `docs/tasks/<ID>.md` antes de arrancar, como en el plan 01.

| ID | Tarea | Depende de | Carpetas | Modelo | Riesgo |
|---|---|---|---|---|---|
| P1 | Firma estable con identidad local | — | `App/project.yml`, `scripts/bundle.sh`, `.gitignore` | sonnet | 5 entrega |
| P2 | Error de Llavero separado del rechazo | — | `Core/Models/ServerStatus.swift`, `Core/Transport/`, `App/…/RejectionBlock.swift`, `Theme.swift` | sonnet | 3 contrato |
| M0 | ✅ Medición base y spike de cgroups: `docs/review/M0-medicion.md` | — | — | — | — |
| M1 | Collector por secciones y cadencias por interés | M0 | `Core/Resources/`, `Core/Monitoring/`, `Core/Live/`, `Core/Models/Metrics.swift`, tests | opus | 3 contrato, 4 concurrencia |
| M2 | Stats de contenedores por cgroup con fallback | M1 | `Core/Resources/`, `Core/Parsing/`, fixtures | sonnet | — |
| M3 | Visibilidad de la app (ventana y popover) → interés; frescura en la UI | M1 | `App/Store/`, `App/OjitoApp.swift`, `App/MenuBar/` | sonnet | — |
| U0 | Mockup del Detalle con pestañas y Resumen (validación visual) | — | `docs/design/mockups/` | opus | — |
| U1 | `DetailCard`, encabezado compacto, pestañas y Resumen | U0 aprobado, M1 | `App/Ojito/Views/` | opus | — |
| U2 | Vista global de Contenedores en la sidebar | U1, M2 | `App/Ojito/Views/Dashboard*` | sonnet | — |
| T1 | `TerminalSessions` en el store, replay y conexión propia | — | `App/Store/`, `App/…/Terminal/`, `Core/Transport/` | opus | 4 concurrencia |
| T2 | Modo inmersivo con panel lateral | T1, U1 | `App/…/Terminal/`, `App/…/DetailView.swift` | sonnet | — |
| T3 | Terminal en ventana propia (opcional) | T2 | `App/OjitoApp.swift`, `App/…/Terminal/` | sonnet | — |
| IA0 | Spike: CLI headless, ruta del binario, stream-json, transporte MCP (helper + socket o HTTP local) | — | ninguna (reporte) | sonnet | — |
| IA1 | Agente analista (sin herramientas) | IA0, U1 | `Core/Agents/`, `App/…/Agent/`, Ajustes | opus | 2 privacidad |
| IA2 | MCP de Ojito y operador con aprobación por comando | IA1, T1 | `Core/Agents/`, helper `ojito-mcp`, `App/…/Agent/` | opus | 2 seguridad |
| IA3 | Panel Agente en la terminal | IA2, T2 | `App/…/Terminal/`, `App/…/Agent/` | sonnet | — |
| R2 | Revisión ciega de M1, T1 e IA2 | M1, T1, IA2 | ninguna (reporte) | opus | — |
| V2 | Validación visual y medición final (Instruments y Monitor de Actividad) | todo | `App/` | sonnet | — |

```
Ya:        P1 ║ P2 ║ M0 ║ U0 ║ IA0 ║ T1          (en paralelo; carpetas disjuntas)
Después:   M1 ──► M2 ──► U2
              └─► M3
           U0 ✔ + M1 ──► U1 ──► T2 ──► T3
                          └──► IA1 ──► IA2 ──► IA3
Cierre:    R2 ──► V2
```

## Fases acordadas (2026-11-29)

- **Fase A — Features 0, 1 y 2:** P1, P2, M0, M1, M2, M3, U0, U1, U2. U0 se arma como prototipo SwiftUI en una rama, con capturas del arnés offscreen; U1 arranca recién con el OK del usuario a las capturas.
- **Fase B — Features 3 y 4:** T0 (propuesta de UI de la terminal con capturas; el panel lateral arranca **abierto**), T1, T2, T3 (opcional), IA0, IA1, IA2, IA3.
- Cada fase cierra con su revisión de lo sensible y su validación visual.

Decisiones del usuario:
- Feature 2: pestañas, sujeto a las capturas.
- Feature 3: panel lateral abierto por defecto; la UI se aprueba con capturas.
- Feature 4: como se propuso. Fase 1 y después fase 2, «Insertar en la terminal» por defecto, stats siempre y logs a pedido. **Ojito es siempre de uso personal.**

## Decisiones abiertas

| # | Decisión | Cómo se cierra |
|---|---|---|
| 1 | Detalle con pestañas | **Cerrada:** pestañas, con OK final sobre las capturas de U0 |
| 2 | Transporte del MCP: helper con socket Unix o HTTP local con token | Spike IA0 (seguridad primero: socket 0600) |
| 3 | Cadencias finales de la tabla de secciones | Ajustadas por el usuario; M0 en smx-v2 las confirma |
| 4 | Identidad de firma | **Cerrada (2026-11-29):** Apple Development. P2 aprobada tal como está. |

**M0 toca un servidor real.** Necesita autorización explícita para el servidor, los comandos (solo lectura: `time` del collector, `ls`/`cat` en `/sys/fs/cgroup`) y la sesión a usar.

## Métricas de aceptación

| Métrica | Hoy | Objetivo |
|---|---|---|
| Llamadas a `dockerd`/min, servidor enfocado | 66 | ≤ 8 |
| Procesos remotos/min, servidor visible no enfocado | ~6 × (4 + N servicios) | ≤ 15 |
| Polls/min con la app oculta, por servidor | 6 completos | 1 de `core` + 0,5 de `docker` |
| Tiempo hasta ver stats de contenedores al abrir el Detalle | ~10–12 s | RAM al instante, CPU ≤ 10 s |
| CPU de Ojito en reposo, Release, ventana cerrada | 0,03 % | igual o menos |
| Prompts del Llavero entre builds | uno por build | ninguno |

## Fuera de alcance

Agente instalado en el servidor, distribución pública con login de Claude, varias pestañas de terminal, nginx incremental y collector en bucle persistente.
