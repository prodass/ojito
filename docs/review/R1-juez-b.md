# R1 — Reporte del juez b

Revisión de `main` en `09e1f6c` contra `docs/SPEC.md`, `docs/ARCHITECTURE.md`, `docs/DESIGN.md` y `CLAUDE.md`.
Solo lectura: no se modificó código. `swift test`: 271 tests en 36 suites, todos en verde (el `.build` generado se borró).

Cada hallazgo se verificó leyendo el código (y, donde se indica, ejecutándolo). Severidad: **bloqueante / importante / menor**.

## Resumen

| # | Severidad | Área | Hallazgo |
|---|---|---|---|
| 1 | importante | Resiliencia | Un timeout de cualquier exec cierra la conexión SSH compartida: mata la terminal integrada, los logs en vivo y las acciones en curso |
| 2 | importante | Resiliencia / spec | `collector.sh` no limita ningún comando: con Docker colgado (o un `df` trabado) un servidor que responde queda «Caído» y alerta |
| 3 | importante | Rendimiento / spec | El servidor en Detalle hace poll **full** en cada ciclo (`docker stats`, `ps`, nginx cada 2 s), y la cadencia real ya no es de 2 s |
| 4 | importante | Rendimiento (foco 7) | El estado por servidor vive en diccionarios de un solo `@Observable`: el poll de un servidor redibuja vistas de todos |
| 5 | importante | Seguridad / resiliencia | Host key TOFU: el cambio de llave queda oculto en el poll (solo «Caído») y no hay forma de volver a confiar |
| 6 | importante | Correctitud | `TerminalLauncher.url(for:)` crashea (`fatalError` de Foundation) con un host IPv6 con zona, que el formulario acepta |
| 7 | menor | Deltas | La tasa de red usa la hora local de fin del exec, no la del muestreo: se distorsiona al cambiar entre light y full |
| 8 | menor | Resiliencia | Los logs en vivo mueren con el primer error transitorio y, si ya hay líneas, la UI no ofrece reintentar |
| 9 | menor | Correctitud | Rotar o borrar el token del proveedor sin cambiar la config no llega al poller: sigue usando el token viejo hasta reiniciar |
| 10 | menor | Spec | «Probar la conexión al guardar» no se cumple: Guardar no prueba nada |
| 11 | menor | Rendimiento (foco 7) | Trabajo repetido por poll: se relee `collector.sh` de disco, Docker se consulta 3 veces, formatter y decoders nuevos en cada parseo |

No encontré bloqueantes. Lo que pidió el foco y quedó bien está al final, en «Verificado sin hallazgos».

---

## 1. Un timeout cierra la conexión compartida y arrastra terminal, logs y acciones — importante

**Dónde**
- `Sources/OjitoCore/Transport/SSHConnectionPool.swift:43`: `withDeadline(timeout, onTimeout: { await session.close() })`.
- `Sources/OjitoCore/Transport/SSHConnectionPool.swift:46-49` y `:52-55`: ante un timeout o cualquier error de canal, `discard(session…)` cierra el `SSHClient`.
- `Sources/OjitoCore/Transport/SSHConnectionPool+Terminal.swift:7` y `Sources/OjitoCore/Transport/CitadelPTY.swift:18`: la PTY se abre sobre **el mismo** `SSHClient` del pool.
- `Sources/OjitoCore/Live/LogStream.swift:54` y `Sources/OjitoCore/Live/SSHActions.swift:28,41`: los logs y las acciones también usan el cliente del pool.

**Escenario**
1. El usuario tiene abierta la terminal integrada de un servidor y está en `htop`, o corriendo una migración.
2. El poll full de ese servidor tarda más de 15 s (`SSHMetricsSource.swift:7`), por ejemplo porque `docker stats` se demora (ver #2), o un `docker logs` del panel de logs pasa los 10 s.
3. `onTimeout` cierra el `SSHClient`. Citadel cierra todos los canales y la terminal pasa a «Sesión terminada»: se pierde lo que estaba corriendo en el shell (sin `nohup`/`tmux`). Si había un `docker restart` o `systemctl restart` en curso (timeout de 30 s), la acción falla con «No hay conexión» aunque en el servidor puede haberse ejecutado.

Un problema puntual de un canal (el exec del collector) se trata como si se hubiera caído toda la conexión. Alcanzaría con cerrar el canal que venció: Citadel lo cierra solo cuando se cancela la tarea que corre `withExec`.

## 2. `collector.sh` sin límite por comando: Docker colgado ⇒ falso «Caído» — importante

**Dónde**
- `Sources/OjitoCore/Resources/collector.sh:35`: `docker ps -a`, `:42` `docker stats`, `:47` `docker ps -aq | xargs docker inspect`, `:23` `df`. Ninguno tiene `timeout`.
- `Sources/OjitoCore/Live/SSHMetricsSource.swift:4-8`: el exec entero tiene 5 s (light) o 15 s (full).
- `Sources/OjitoCore/Monitoring/ServerMonitor.swift:205-217`: cualquier error del fetch cuenta como fallo del servidor.

**Escenario**: `dockerd` se traba (pasa con un contenedor colgado o el disco lleno) y el CLI de Docker se queda esperando. Nada más cambia: SSH, CPU, RAM y disco andan bien.
- Cada poll light se queda en `docker ps -a` hasta el timeout de 5 s. Ese timeout cierra la conexión (#1), y al tercer poll el servidor queda en **Caído**, con una notificación de «servidor caído».
- La spec define Caído como «3 polls seguidos sin respuesta». El servidor sí responde, y justamente cuando falla Docker es cuando más hacen falta los datos de CPU/RAM/disco (y el contenedor que falla), que se pierden.
- Con un montaje NFS trabado pasa lo mismo, porque `df -P` (sin `-l`) se cuelga.

Como cada poll reconecta y vuelve a vencer, mientras Docker siga trabado la terminal integrada no aguanta abierta más de un ciclo.

## 3. El servidor en Detalle hace poll full en cada ciclo — importante

**Dónde**
- `Sources/OjitoCore/Monitoring/ServerMonitor.swift:202`: `let mode: PollMode = focusedServerID == id ? .full : .light`.
- `Sources/OjitoCore/Monitoring/ServerMonitor.swift:231-237`: la siesta de `intervals.fast` (2 s) arranca **después** de que termina el poll.
- `Sources/OjitoCore/Resources/collector.sh:41-43,50-93`: en full corren `docker stats --no-stream`, `ps … --sort` y `tail -n 5000 access.log | awk | sort | awk`.
- `docs/ARCHITECTURE.md`, decisión 2: «`docker stats` tarda alrededor de 1–2 s, así que solo corre en el poll **full** (cada 10 s o al abrir el Detalle). El poll **light** lo omite.»

**Escenario**: se abre el Detalle de un servidor con contenedores visibles.
- Cada ciclo es full: `docker stats --no-stream` (1–2 s según la propia arquitectura), el top de procesos y el resumen de 5000 líneas de nginx corren cada 2 s, sin parar, mientras el Detalle esté abierto. Eso es carga sostenida en el VPS para métricas que la spec no pide a esa frecuencia.
- Como la siesta empieza al terminar el poll, la cadencia real es de unos 2 s de exec + 2 s de siesta ≈ **4 s**, no los «2 s del servidor que estoy mirando» de la spec. Mientras tanto, `LiveIndicator` sigue diciendo «Actualizando cada 2 s» (`App/Ojito/Views/DetailView.swift:51`).
- Lo que dice la arquitectura es light cada 2 s y full cada 10 s (o al abrir el Detalle).

## 4. Observation no granular: un poll redibuja vistas de todos los servidores — importante

**Dónde**
- `Sources/OjitoCore/Monitoring/ServerMonitor.swift:30-33`: `snapshots`, `statuses`, `lastUpdate` y `cpuHistory` son `[UUID: …]` guardados en un solo `@Observable`. Observation registra el acceso por propiedad (`\.snapshots`), no por clave: escribir `snapshots[a]` invalida a cualquier vista que haya leído `snapshots[b]`.
- `:224-226`: cada poll exitoso escribe `snapshots[id]`, `lastUpdate[id]` y `cpuHistory[id]` (siempre con valores nuevos).

**Vistas afectadas (verificadas)**
- `App/Ojito/Views/Dashboard/ServerGrid.swift:44-50`: el `body` de la grilla vuelve a calcular `visibleItems` con **cada** poll de cualquier servidor. Eso incluye `cpuSeries(…)` (filtro y downsample de hasta ~1900 puntos) para todos los servidores, no solo el que cambió. `.equatable()` salva el `body` de las cards, pero no ese trabajo.
- `App/Ojito/Views/DetailView.swift:60`: `DetailBottomSections` lee `store.snapshots[server.id]`. Con el Detalle de A abierto, cada poll de B, C o D (cada 10 s) lo reevalúa, y como `ContainersSection` y `ServicesSection` reciben closures y `any ServerActions` (`:79-81,85`), SwiftUI no puede descartarlas por igualdad: contenedores, servicios, procesos y tráfico de A se redibujan con polls de otros servidores.
- `App/Ojito/Views/Detail/DetailCharts.swift:14-15` y `App/Ojito/Views/Detail/Containers/ContainerInsightsSheet.swift:14,33`: lo mismo (los gráficos de A se recalculan con polls de otros).
- `App/Ojito/MenuBar/MenuBarView.swift:205-206`: cada `ServerRow` del popover lee `snapshots`/`statuses`, así que con el popover abierto todas las filas se redibujan con cada poll.

Esto contradice la regla de `CLAUDE.md` («Un poll de un servidor redibuja solo lo de ese servidor (Observation granular, subvistas chicas)») y la de `docs/DESIGN.md` («cada card lee solo su snapshot»). Un objeto observable por servidor, o un diccionario de objetos `@Observable`, haría la invalidación por servidor.

## 5. Host key TOFU: el cambio de llave queda oculto en el poll y no hay forma de volver a confiar — importante

**Dónde**
- `Sources/OjitoCore/Monitoring/ServerMonitor.swift:205-209`: `catch { snapshot = nil }` descarta el error. Un `HostKeyMismatchError` no se distingue de un timeout.
- `Sources/OjitoCore/Transport/SSHConnectionPool.swift:86-88,122-130`: la discrepancia queda guardada en el backoff y se vuelve a intentar cada ≤ 30 s, para siempre.
- `Sources/OjitoCore/Transport/KnownHostsStore.swift:43`: `forget(host:port:)` no se usa en ningún lado (lo verifiqué con grep en `Sources/` y `App/`). Tampoco se llama al borrar o editar un servidor (`App/Ojito/Store/MonitorStore.swift:215-222`).
- El texto «La llave de … cambió» (`App/Ojito/Views/Components/ActionButtons.swift:187`) solo aparece cuando falla una acción manual. `DownBlock` y el popover muestran «Caído» sin motivo.

**Escenario**: el usuario reinstala el VPS (algo de rutina con Hetzner/DO/Vultr) y la llave de host cambia.
- Que falle cerrado está bien. Pero lo que ve el usuario es «Caído» y una notificación de servidor caído, sin indicio de que el problema es la llave. Así no puede distinguir una reinstalación legítima de un MITM, que es justamente lo que el TOFU debería contarle.
- Para recuperar el servidor no alcanza con borrarlo y volver a agregarlo, porque la entrada `[host]:puerto` sigue en `known_hosts.json`. La única salida es editar a mano un archivo en `~/Library/Application Support/Ojito/`.

## 6. Crash al abrir la terminal externa con un host IPv6 con zona — importante

**Dónde**
- `App/Ojito/Views/Detail/TerminalLauncher.swift:19-20`: si el host contiene `:`, se asigna `components.encodedHost = "[\(server.host)]"` sin validar.
- `App/Ojito/Views/Settings/ServerForm.swift:353`: la única validación del host es que no esté vacío.

**Escenario (ejecutado)**: host `fe80::1%en0` (IPv6 link-local con zona, válido para `ssh`) y botón «Abrir en la app de terminal». Foundation aborta el proceso:

```
Foundation/URLComponents.swift:998: Fatal error: Attempting to set encodedHost with invalid characters
```

Lo reproduje con un script mínimo (`URLComponents().encodedHost = "[fe80::1%en0]"`). Pasa lo mismo con cualquier host que tenga `:` y un carácter no permitido en un host codificado (por ejemplo un espacio interno). Con `203.0.113.10:22` no crashea, pero arma `ssh://root@[203.0.113.10:22]:22`, que no sirve.

## 7. La tasa de red usa la hora de fin del exec — menor

**Dónde**
- `Sources/OjitoCore/Live/SSHMetricsSource.swift:38`: `deltas.snapshot(…, at: now())` toma la hora de la Mac **después** de que vuelve el exec.
- `Sources/OjitoCore/Parsing/DeltaCalculator.swift:55-57`: bytes/s = Δbytes / Δ(hora de fin).
- `Sources/OjitoCore/Resources/collector.sh:25-29`: `/proc/net/dev` se lee al principio; `docker stats`, `ps` y nginx (1–2 s) corren después, solo en full.

**Escenario**: un poll light (lee la red en t≈0 y termina en 0,2 s). Al abrir el Detalle viene un full inmediato que lee la red en t≈1 y termina en ≈3,5. La tasa sale como bytes(0→1) / 3,3 s, unas 3 veces menos que la real. Al cerrar el Detalle pasa lo contrario (full → light): la tasa sale aproximadamente el doble. Esos picos y valles quedan en `MetricsHistory`. Cualquier variación de latencia de la red hace lo mismo, en menor medida. `/proc/uptime` se lee junto con `NETDEV`, así que su delta serviría como base de tiempo exacta.

## 8. Los logs en vivo mueren con el primer error y no siempre se puede reintentar — menor

**Dónde**
- `Sources/OjitoCore/Live/LogStream.swift:42-46`: cualquier error termina el stream (`finish(throwing:)`), sin reintentar.
- `App/Ojito/Views/Detail/Containers/LiveLogsView.swift:59-72`: «Reintentar» aparece solo si `buffer.entries.isEmpty`. Si ya hay líneas, se muestran las viejas con la insignia en «falló» y no hay ningún control para reanudar.

**Escenario**: con el sheet de logs de un contenedor abierto, un poll vence (#1) o la Mac pierde la red unos segundos. El siguiente `docker logs` falla con «No hay conexión» y los logs quedan congelados. Para reanudarlos hay que cerrar y volver a abrir el sheet.

## 9. El token del proveedor rotado o borrado no llega al poller — menor

**Dónde**
- `Sources/OjitoCore/Monitoring/ServerMonitor.swift:271-276`: el `client` (con el token adentro) se crea una sola vez, al lanzar el poller.
- `Sources/OjitoCore/Monitoring/ServerMonitor.swift:109`: solo se reinicia si cambia el `ServerConfig`. El token vive en Keychain, no en la config.
- `App/Ojito/Store/MonitorStore.swift:166-169,183`: guardar un token nuevo, o borrarlo, sin otro cambio deja la config igual.

**Escenario**: el usuario revoca el token en Hetzner y carga uno nuevo en Preferencias. El poller sigue usando el revocado: `machineState` falla, `providerStates[id]` queda en `nil`, «Encender» no aparece (`canPowerOn`) y desaparecen plan y región hasta reiniciar la app. Si en cambio borra el token, Ojito lo sigue usando en memoria cada 60 s.

## 10. «Probar la conexión al guardar» no se cumple — menor

`docs/SPEC.md` (Servidores): «Probar la conexión al guardar.» En `App/Ojito/Views/Settings/ServerForm.swift:161,216-219`, `save()` guarda directamente. La prueba es un botón aparte, opcional (`:156`), así que se puede guardar un servidor con host o llave incorrectos sin ninguna prueba.

## 11. Trabajo repetido en cada poll — menor

- `Sources/OjitoCore/Live/SSHMetricsSource.swift:26` → `CollectorInvocation.swift:17`: `collector.sh` se lee del bundle (I/O de disco y decodificación) en **cada** poll de cada servidor. Es constante: se puede leer una sola vez.
- `Sources/OjitoCore/Resources/collector.sh:35,46-47`: cada poll, también los light, corre `docker ps -a`, `docker ps -aq` y `docker inspect`: tres arranques del CLI de Docker por servidor cada 10 s, y cada 2 s en Detalle. Sin contenedores, GNU `xargs` igual corre `docker inspect` sin argumentos (falla en silencio).
- `Sources/OjitoCore/Parsing/CollectorParser.swift:145,177`: un `DateFormatter` nuevo por cada parseo con nginx (cada poll full), y `:273` un `JSONDecoder` nuevo por cada línea de Docker. `docs/DESIGN.md` pide formatters estáticos y reutilizados.
- `Sources/OjitoCore/Monitoring/ServerMonitor.swift:221,247-252`: en cada poll se arman dos series de historial (hasta 1440 + 450 puntos) para `cpuHistory`, aunque no haya ninguna ventana abierta.

---

## Verificado sin hallazgos

- **Parser y deltas de CPU y red**: el reboot (uptime o contadores que bajan) descarta el delta para todo el snapshot (`DeltaCalculator.swift:37-46`), sin underflow en `UInt64`. El primer poll da `nil`. Las interfaces nuevas se ignoran en el delta. `df` en bloques de 1 B y en KiB (busybox) se parsea según la cabecera. Los timestamps de `docker logs` tienen ancho fijo (RFC3339Nano), así que comparar el cursor como string es válido.
- **Polling después de borrar un servidor**: `retire(.everything)` cancela el poller y el de proveedor, espera a que terminen y recién ahí libera conexión, deltas e historial (`ServerMonitor.swift:175-188`). Hay como mucho un fetch en vuelo por servidor. El cambio de config libera la conexión antes del poller nuevo.
- **PTY y streams con la vista cerrada**: al cerrar el panel se cancela el `.task(id:)`, `AsyncStream` termina, `TerminalSession.close()` cierra el canal y cancela la tarea de `withPTY`, y Citadel cierra el canal. Si el PTY llega tarde, se cierra con `onLateSuccess`. `LiveLogsView` corta el stream con `onTermination` al desaparecer. `ContainersSection` limpia los objetivos de `docker stats` en `onDisappear`.
- **Inyección de comandos**: contenedores, servicios, cursores de `journalctl`/`docker logs`, servicios monitoreados e IDs de `docker stats` (validados como hex) pasan por `ShellQuote`. El `.command` de la terminal externa usa `ShellQuote.join` y pone el destino después de `--`. Los links de la terminal solo abren `http`/`https`, y OSC 52 (portapapeles) es un no-op.
- **Secretos**: Keychain con `kSecAttrAccessibleAfterFirstUnlock`. `servers.json` no tiene secretos. Los logs de `os.Logger` usan `privacy: .private`. No encontré secretos en los fixtures.
- **Un servidor lento no bloquea a otros**: un `Task` por servidor; el pool es un actor, pero no retiene el actor durante el exec ni durante la conexión.
- **Red cortada y recuperación**: los polls fallan rápido durante el backoff (1, 2, 4… 30 s) y la conexión se recupera sola. Al despertar, los fallos de los primeros 10 s no cuentan.
- **Reposo**: el fondo vivo se pausa si no se ve o la ventana no está activa, y los efectos repetitivos dependen de que la vista sea visible.
