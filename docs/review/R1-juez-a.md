# R1 — Juez A

Revisión de `main` en `09e1f6c` contra `docs/SPEC.md`, `docs/ARCHITECTURE.md`, `docs/DESIGN.md` y `CLAUDE.md`. Solo hallazgos verificados por lectura del código; el #1 además se reprodujo compilando los archivos reales de Core con `swiftc -O` en un directorio temporal (ya borrado). Los hallazgos de rendimiento salen de leer el código, no de mediciones con Instruments.

Resumen: 0 bloqueantes, 7 importantes, 9 menores.

---

## Importantes

### 1. Crash por desbordamiento de `UInt64` en el delta de CPU tras un reboot que no detecta la heurística de uptime
- **Dónde:** `Sources/OjitoCore/Parsing/DeltaCalculator.swift:38-44` (guard) y `:51` (`let busy = total - (new.idleTotal - old.idleTotal)`).
- **Escenario:** `countersAdvanced` solo exige que `uptime`, `cpu.total`, `cpu.idleTotal` y los contadores de red no bajen. La muestra anterior sobrevive a la pausa por sueño (`ServerMonitor.pause` → `retire(.nothing)` no llama a `forget`). La Mac duerme 8 h, el servidor reinicia a mitad de ese tiempo y vuelve con un uptime de 6 h, mayor que la hora de uptime de la muestra vieja. `total` e `idle` crecieron (6 h de jiffies contra 1 h), pero el tiempo ocupado desde el boot nuevo es menor que el de la muestra vieja (servidor que corría trabajos pesados y ahora está ocioso). Entonces `total < idleDelta` y la resta de `UInt64` atrapa: **se cae la app entera**.
- **Reproducción:** muestra A `busy=1_000_000, idle=80_000, uptime=3600, rx=1000`; muestra B, 8 h después: `busy=5_000, idle=8_600_000, uptime=21600, rx=9000`. El binario sale con SIGTRAP (exit 133) en la segunda llamada a `snapshot(from:serverID:at:)`.
- **Severidad:** importante (crash, poco frecuente).

### 2. Un timeout o error de cualquier comando cierra la conexión SSH compartida y corta la terminal y los logs en vivo
- **Dónde:** `Sources/OjitoCore/Transport/SSHConnectionPool.swift:43` (`onTimeout: { await session.close() }`), `:48` y `:54` (`discard` cierra el `SSHClient`). La terminal usa la misma sesión: `SSHConnectionPool+Terminal.swift:7` y `CitadelPTY.swift:18-21` (`self.client.withPTY`).
- **Escenario:** con el Detalle abierto y la terminal integrada en uso, un poll `full` que pasa de 15 s (por ejemplo, `docker stats` con el daemon lento o un `tail | awk` de nginx en un disco cargado), o un `docker logs` del visor de logs que pasa de 10 s, cierra todo el `SSHClient`. La sesión interactiva del usuario muere («Sesión terminada») y el stream de logs termina con error, aunque el servidor siga respondiendo. Pasa lo mismo con cualquier error de canal que no sea timeout.
- **Severidad:** importante (resiliencia: un comando lento tumba sesiones que no tienen nada que ver).

### 3. El servidor enfocado corre el poll `full` cada 2 s, en contra de ARCHITECTURE §2
- **Dónde:** `Sources/OjitoCore/Monitoring/ServerMonitor.swift:202` (`let mode: PollMode = focusedServerID == id ? .full : .light`) y `:231-233`.
- **Escenario:** ARCHITECTURE dice que `docker stats` (1–2 s) corre solo en el poll full, «cada 10 s o al abrir el Detalle». Hoy, mientras el Detalle está abierto, **todos** los polls son full: `docker stats` de los contenedores visibles, `docker inspect`, `ps` y `tail -n 5000 | awk` de nginx, cada 2 s más lo que dure el comando. Esto sigue aunque la ventana esté minimizada o tapada, porque el foco solo se limpia en `onDisappear` (`DetailView.swift:42`).
- **Severidad:** importante (desvío de arquitectura; carga continua en el servidor y en la Mac).

### 4. Los errores del poll se descartan: un cambio de llave de host (posible MITM), un error de auth o el agente SSH no soportado se ven como «Caído / No responde»
- **Dónde:** `Sources/OjitoCore/Monitoring/ServerMonitor.swift:205-209` (`catch { snapshot = nil }`). Además, `KnownHostsStore.forget(host:port:)` (`Transport/KnownHostsStore.swift:43`) no se llama desde ningún lugar de la app.
- **Escenario:** reinstalan el VPS (o alguien intercepta la conexión). El pool lanza `HostKeyMismatchError`, el monitor lo traga y, después de 3 polls, el servidor aparece como caído con «No responde» en la card, el popover y la notificación. El usuario no se entera de que es un problema de seguridad. El mensaje correcto (`ActionButtons.swift:187`) solo aparece si dispara una acción a mano. Y si verifica el servidor y quiere volver a confiar en él, la app no ofrece cómo hacerlo: tiene que editar `known_hosts.json` a mano. Lo mismo pasa con `permissionDenied` (llave rechazada) y `unsupported` (agente SSH): se presentan como «Caído».
- **Severidad:** importante (seguridad y diagnóstico).

### 5. Cambiar solo el token del proveedor no se aplica hasta reiniciar la app
- **Dónde:** `Sources/OjitoCore/Monitoring/ServerMonitor.swift:109-111` (solo hace `retire` si `incoming[id] != config`) y `:271-281` (el poller del proveedor captura `client`, que se creó con el token de ese momento). `MonitorStore.save` (`App/Ojito/Store/MonitorStore.swift:163-184`) guarda el token en Keychain, pero el `ServerConfig` queda igual.
- **Escenario:** el usuario carga un token equivocado. `machineState` falla, `providerStates[id]` queda en `nil` y «Encender» nunca se habilita (`canPowerOn`). Corrige el token en Preferencias y guarda: el config no cambió, así que el poller sigue con el cliente viejo para siempre. Nada se arregla hasta que reinicia la app o cambia otro campo.
- **Severidad:** importante.

### 6. Los servicios systemd monitoreados no se pueden configurar por servidor (desvío de la spec)
- **Dónde:** `Sources/OjitoCore/Models/Server.swift:14,24`. `ServerForm.config(basedOn:)` (`App/Ojito/Views/Settings/ServerForm.swift:370-385`) nunca toca `monitoredServices`, y no hay ninguna referencia a ese campo en `App/`.
- **Escenario:** la spec dice «Servicios systemd: lista configurable por servidor (por defecto `docker ssh fail2ban ufw` …)». Un servidor con `nginx` o `postgresql` no los puede vigilar salvo que fallen (y solo aparecen vía `systemctl --failed`). Tampoco se puede sacar `ufw` en un servidor que no lo tiene.
- **Severidad:** importante (desvío de spec).

### 7. Cada poll de cualquier servidor reevalúa la grilla entera y recalcula las sparklines de todos
- **Dónde:** `App/Ojito/Views/Dashboard/ServerGrid.swift:44-50` lee `store.snapshots[...]` y `store.cpuSeries(...)` de todos los servidores. `snapshots`, `cpuHistory` y `lastUpdate` son diccionarios dentro de una sola propiedad `@Observable` (`ServerMonitor.swift:30-33`), así que escribir una clave invalida a todos los que leen el diccionario. `MonitorStore+Views.swift:13-21` filtra y hace downsample de hasta ~1890 puntos por servidor en cada `body`.
- **Escenario:** con 15 servidores y el Dashboard abierto, cada poll (uno cada 10 s por servidor, más el enfocado cada 2 s) recorre los 15 historiales y vuelve a armar la grilla. `.equatable()` evita redibujar las cards iguales, pero el cálculo lo paga el hilo principal cada vez. Esto rompe la regla de DESIGN «un poll de un servidor redibuja solo lo de ese servidor / cada card lee solo su snapshot». El mismo patrón aparece en `MenuBarView.swift:205-206` (filas del popover) y en `OverviewHeader` (`DashboardView.swift:139`, `latestUpdate` recorre `lastUpdate`).
- **Severidad:** importante (presupuesto de rendimiento de DESIGN; no medido con Instruments).

---

## Menores

### 8. Trabajo innecesario en cada poll, incluso con todas las ventanas cerradas
- `Sources/OjitoCore/Live/SSHMetricsSource.swift:26`: `CollectorInvocation.script()` vuelve a leer `collector.sh` del bundle en cada poll.
- `Sources/OjitoCore/Monitoring/ServerMonitor.swift:220-226`: después de cada poll exitoso calcula `cpuSeries` (dos saltos al actor `MetricsHistory`, copia de hasta 450 + 1440 puntos) y lo publica en `cpuHistory`, aunque no haya ninguna vista que lo use.
- `Sources/OjitoCore/History/MetricsHistory.swift:45-51` guarda memoria, rx y tx en cada poll, pero nadie los lee: `MonitorStore.series` (`MonitorStore.swift:151`) no tiene llamadores y las tarjetas de Memoria y Red del Detalle dibujan una línea plana con el valor actual (`DetailCharts.swift:49,65-68`). Eso también es un desvío visual: la tarjeta tiene forma de gráfico histórico pero no muestra historial.
- `Sources/OjitoCore/Resources/collector.sh:45-48`: `DOCKERRESTARTS` corre `docker ps -aq | xargs docker inspect` también en el poll light, cada 10 s por servidor. Sin contenedores, `xargs` igual ejecuta `docker inspect` sin argumentos (GNU xargs sin `-r`).

### 9. El visor de logs no se reconecta y, si ya mostró líneas, no ofrece «Reintentar»
- **Dónde:** `Sources/OjitoCore/Live/LogStream.swift:44-45` (cualquier error termina el stream) y `App/Ojito/Views/Detail/Containers/LiveLogsView.swift:60` (el botón «Reintentar» solo aparece con `buffer.entries.isEmpty`).
- **Escenario:** después de un timeout de 10 s o de una caída de la conexión (ver #2), el badge pasa a «Cortado» y las líneas se congelan. La única salida es cerrar y volver a abrir el sheet.

### 10. Un contenedor o servicio sin logs queda en «Conectando…» para siempre
- **Dónde:** `LogStream.swift:39` (solo hace `yield` si hay líneas) y `LiveLogsView.swift:82` (`phase = .live` solo cuando llega un lote).
- **Escenario:** un contenedor recién creado o que no escribe nada: `docker logs --tail 200` devuelve vacío en cada vuelta, así que el spinner «Conectando…» no se va aunque la conexión ande.

### 11. El tráfico de nginx muestra datos viejos como si fueran actuales
- **Dónde:** `collector.sh:60` y `:81-85` (las líneas `S`/`B`/`P`/`I` cuentan las últimas 5000 líneas sin importar su fecha, y las `M` son los últimos 60 minutos *con tráfico*, no los últimos 60 minutos de reloj). En la UI: `TrafficSection.swift:79` («Pedidos/min» = `minutes.last`) y `:101-105` (el 5xx se calcula sobre los 5 min que terminan en el último minuto del log, no en `now`).
- **Escenario:** en un servidor con poco tráfico, cuyo último pedido fue hace 3 h, la UI muestra «Pedidos/min: 12» y un 5xx de los últimos «5 min» que en realidad son de hace 3 h. Además, «Servido», los códigos, las rutas y las IPs pueden abarcar días. El motor de alertas sí usa `now` (`ServerHealth.swift:99`), así que la UI y la alerta pueden no coincidir.

### 12. «Encender» no pide confirmación
- **Dónde:** `App/Ojito/Views/Dashboard/DownBlock.swift:35-44` (`confirmation: nil`).
- **Escenario:** la spec dice «Acciones (todas piden confirmación)» e incluye «Encender el servidor». Un clic enciende la máquina sin preguntar.

### 13. Guardar no prueba la conexión
- **Dónde:** `App/Ojito/Views/Settings/ServerForm.swift:161,214-221`.
- **Escenario:** la spec dice «Probar la conexión al guardar». Hoy la prueba es un botón aparte y «Guardar» persiste aunque las credenciales estén mal.

### 14. `powerOn` levanta el poller del proveedor aunque el monitor esté detenido
- **Dónde:** `ServerMonitor.swift:153-154`. `spawnProviderPoller` no revisa `isRunning` (a diferencia de `spawn`, `:163`).
- **Escenario:** si el usuario enciende la máquina y la Mac se duerme durante la llamada, el poller nuevo queda corriendo cada 60 s durante la pausa, cuando `stop()` ya había cancelado los demás.

### 15. Editar un servidor con el Detalle abierto deja de pedir `docker stats`
- **Dónde:** `SSHMetricsSource.swift:47` (`forget` borra `statsTargets`), que se invoca vía `retire(.connection)`. `MonitorStore.setVisibleContainers` (`MonitorStore.swift:297`) no vuelve a enviarlos porque el conjunto visible no cambió.
- **Escenario:** con el Detalle de A abierto, el usuario cambia el nombre de A en Preferencias. Desde ese momento la CPU y la RAM por contenedor aparecen como «—» hasta que se cierra y se vuelve a abrir el Detalle.

### 16. La terminal no conecta durante el backoff del pool, aunque el usuario pida reconectar
- **Dónde:** `SSHConnectionPool.swift:86-88`, al que llama `openTerminal` (`SSHConnectionPool+Terminal.swift:7`).
- **Escenario:** después de unos polls fallidos (por ejemplo, tras volver la red), el botón «Reconectar» de la terminal devuelve «Sin conexión» al instante durante hasta 30 s, sin intentar conectar.

---

## Revisado sin hallazgos

- Inyección de comandos: los contenedores, servicios, unidades, cursores e IDs de `docker stats` pasan por `ShellQuote` o se validan (`isContainerID`). El parser no admite inyección de marcadores de sección desde `ps`, `df` ni nginx (las líneas nunca empiezan con `===`).
- Secretos: no hay secretos en logs (`Logger` con `privacy: .private`), credenciales en Keychain, `servers.json` sin secretos y `DraftCredentialStore` no escribe.
- TOFU: verificación por SHA256 por `[host]:puerto`, fail-closed ante un mismatch, y el backoff conserva el error de llave de host.
- Ciclo de vida: borrar un servidor cancela su poller y su poller de proveedor, y después hace `forget` en la fuente, el pool y el historial en orden. Los streams de logs y el PTY se cierran al cerrar el sheet o el panel (cancelación de `.task` → `onTermination` / `TerminalSession.close` → cancelación de `withPTY`, que cierra el canal en Citadel 0.12.1).
- Un servidor lento no bloquea a los demás: los actores son reentrantes en cada `await` y cada servidor tiene su propio Task.
- El fondo vivo se pausa con la ventana oculta o inactiva y con «Reducir movimiento».
