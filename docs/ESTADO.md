# Estado de Ojito

**Última actualización:** 2026-11-29 (noche) · **Versión estable:** `1.1.1` (build 3), instalada en `/Applications/Ojito.app`, etiqueta `v1.1.1` · **Tests:** 831 en verde (`main`)

## Hecho

### Plan 01 (`docs/PLAN.md`)

| Tarea | Qué | PR |
|---|---|---|
| F0 | Fundación: Xcode + XcodeGen, contratos | — |
| W1–W4 | Collector y parser, SSH + Keychain, APIs de proveedores, Dashboard y Detalle | — |
| W5 | Menu bar, AlertEngine, notificaciones | #1 |
| I1a | `SSHMetricsSource`, `SSHActions`, `ActionError.hostKeyChanged` | #2 |
| I1b | Store real: polling en Core, persistencia, sueño/despertar | #3 |
| D1 | Rediseño visual: Liquid Glass, fondo vivo, transiciones | #4 |
| I1c | Preferencias, alta y edición de servidores, navegación, acciones | #5 |
| W6 | Alertas con histéresis, contenedores en bucle, top de procesos | #6 |
| W7b | Tráfico de nginx, análisis de contenedores, logs en vivo | #7 |
| W7a | Terminal integrada por servidor (SwiftTerm 1.11.2) | #8 |
| R1 | Revisión ciega, 2 jueces: `docs/review/R1-juez-*.md` | — |
| I2 | Correcciones de R1 (Core #10, App #9 y #11) | #9–#11 |
| V1 | Validación visual, Docker colgado, datos entre polls: `docs/review/V1-ui-diff.md` | #12 |

### Plan 02, Fase A (`docs/planes/plan-02-rendimiento-ui-terminal-agentes.md`)

Mergeado a `main` local, sin push. Cada tarea tiene su `docs/tasks/<ID>.md`.

| Tarea | Qué |
|---|---|
| P1 | Firma estable con `App/Signing.local.xcconfig` (ignorado por git): el Llavero no vuelve a preguntar en cada build |
| P2 | `ActionError.localCredentialUnavailable`: una credencial ilegible en la Mac ya no se muestra como rechazo del servidor |
| M0 | Medición base en un servidor real: `docs/review/M0-medicion.md` |
| M1 | Collector por secciones con cadencias según quién mira (`PollPlanner`, `MonitorInterest`), `pollNow` que saltea el backoff, snapshot por secciones con marca de tiempo. Verificador independiente aprobado |
| M2 | CPU y RAM de contenedores leídas de cgroups con un solo `awk` (fallback a `docker stats`), límite de RAM y núcleos. `dockerd`: de 66 a 6,5 llamadas por minuto con el servidor enfocado |
| M3 | Visibilidad de la app (ventana y popover) → cadencias de app oculta; «Actualizar ahora» con ⌘R; datos vencidos atenuados |
| M4 | CPU actual de los procesos por delta de `/proc/<pid>/stat` (antes era el promedio de vida) |
| U0 | Prototipo del Detalle con pestañas, iterado con el usuario en vivo |
| U1 | Detalle con pestañas y datos reales: Estado, signos vitales, eventos, cargas con Docker; registro de eventos, historial por contenedor, de disco y de load, «se llena en ~N días». Verificador independiente aprobado |
| U2 | Vista global de Contenedores en la sidebar; sale «Llaves SSH» |
| B1 | Marca: ícono Liquid Glass, personaje en la barra según el estado, `OjitoMascot`, wordmark |
| N1 | Aviso en Ajustes → Alertas cuando macOS bloquea las notificaciones; el permiso se vuelve a consultar en cada envío |

Medido en Release con `--mock` y la ventana cerrada: CPU en reposo igual que antes de la Fase A.

### Plan 02, Fase B

Mergeado a `main` local. Cada tarea tiene su `docs/tasks/<ID>.md`. La UI se implementó según el boceto del plan sin validación previa (decisión del usuario): queda validarla en vivo.

| Tarea | Qué |
|---|---|
| IA0 | Spike del CLI: `docs/review/IA0-spike.md`. `--tools ""` no aísla: hacen falta `--setting-sources ""`, `--strict-mcp-config`, `--disable-slash-commands` y `--permission-mode default` |
| T1 | Sesión de terminal en el store (`TerminalSessions`), replay de 512 KB y conexión SSH propia (`TerminalDialer`) separada del polling. Verificador independiente aprobado |
| T2 | Modo inmersivo con ⌘T: terminal a pantalla completa y panel lateral de 280 pt abierto por defecto; core cada 2 s y docker cada 10 s mientras dura |
| IA1 | Agente analista: `claude -p` aislado, entorno mínimo, falla cerrado si el `init` no viene aislado o usa API key; opt-in por servidor, aviso con el texto real antes del primer envío; sin host, IP, usuario ni llaves en el contexto. Verificador aprobado |
| IA2 | Operador por MCP: socket Unix 0600 por corrida con puente `/usr/bin/nc -U`, `getpeereid`, aprobación por comando con «Permitir una vez»/«Denegar», ledger de pedidos aprobados, 30 s y 64 KB. Verificador: un bloqueante (respuestas > 8 KB) corregido |
| IA3 | Pestaña Agente en el panel de la terminal: conversación corta, salida de la terminal solo si se activa, cards con «Insertar en la terminal» (sin Enter, saneado) y «Ejecutar con aprobación» |
| T3 | Terminal en ventana propia con la misma sesión; la ventana declara visibilidad y muestra sus aprobaciones |

### Plan 03, historial persistente (`docs/planes/plan-03-historial-persistente.md`)

Mergeado a `main` y publicado en la 1.1.0. Detalle y log en `odd/tasks/historial-persistente.md`.

| Tarea | Qué |
|---|---|
| B0 | Tope del lado del servidor para todo comando remoto (`timeout -k 2`, centralizado en `SSHConnectionPool.run`) |
| H1 | `history.sqlite` (tramos de 2 min por 30 días y de 10 min por 1 año, huecos con motivo, falla cerrada) |
| H3 | Grabador del servidor: `recorder.sh` (cron cada 2 min, sin root, 30 días comprimidos, tope 50 MB), formato v1, bajada en la sección `recorder` del collector, integridad por hash, instalador con los comandos a la vista, base v2 |
| H5a | «Ampliar» con 7 días, 30 días y 1 año, huecos como franjas |
| H5b | Grabador en Ajustes → Servidores: estado e Instalar/Actualizar/Desinstalar con confirmación del comando exacto |
| VH | Verificador independiente: 6 bloqueantes, corregidos y rechequeados |
| RF | Revisión de Fable (`docs/review/RF-fable.md`, 15 hallazgos) y rechequeo (`RF-fable-rechequeo.md`); correcciones RFa, RFb y RFc: eventos que no se pierden ni guardan secretos, presupuestos de 40 + 10 MB, integridad por mtime, ctime y tamaño, hash verificado en el servidor antes de activar, purga de series, bajada acotada, cron consultado una vez por conexión |

Grabador instalado en smx_prod (hash `79413a0d…`); actualizado a `84f17c6b…` (el vigente en la rama). Diagnóstico: `docs/grabador.md`.

### Después de la Fase B

| Tarea | Qué |
|---|---|
| — | Ojito aparece en el Dock y en ⌘Tab mientras haya una ventana abierta (`DockPresence`); Ajustes → Servidores avisa cuando `--mock` fuerza la demo |
| — | Ajustes → Alertas: «Enviar prueba»; las notificaciones se muestran también con la app al frente |
| R2 | Revisión ciega de M1, T1 e IA2: `docs/review/R2-juez-*.md`. 0 bloqueantes |
| I3 | Correcciones de R2: pasos de corridas fallidas, tope de salida del operador, aprobaciones por ventana, logs acotados en el servidor, `df` sin doble espera |
| IA4 | El chat de la terminal ejecuta comandos (operador) con pasos en vivo y «Detener»; tilde «Ejecutar comandos sin preguntar» por servidor; límites 2 min, 128 KB, 40 turnos, 30 min |
| Tablero | Resumen como reporte para un gerente de IT: signos vitales arriba (nivel Holgado/Exigido/Al límite, «normal» = mediana con ≥ 30 min, chips de robo de CPU y espera de disco), atención a todo el ancho solo si hay problemas (si no, «Todo en orden» en el encabezado), «Qué está consumiendo ahora» y botón «Ampliar» con historial (15 min a 24 h, eventos, P95). Discos con el «Disponible» de `df`; detener/iniciar contenedores; barra compacta con búsqueda solo en la lista; terminal rápida en cada servidor del menú. Detalle en `odd/tasks/tablero-servidor.md` |
| IA5 | Reglas de seguridad en los prompts y clasificador de comandos sensibles que pregunta aunque esté el tilde. Verificador independiente: dos bloqueantes (expansiones en argumentos, `watch`) corregidos junto con red, `docker exec`, bases de datos y secretos del host |
| — | Barra: vuelve el círculo verde, naranja o rojo del estado general junto al personaje |
| — | Historial: los 15 min se completan con lo guardado cuando la app recién arranca (antes mostraban solo lo medido desde que se abrió) |
| — | Grabador: un primer poll fallido ya no lo deja en «Consultando…» para siempre (la falla reagendaba con la hora del sistema en un planificador que cuenta desde el lanzamiento) |
| — | Monitor: gracia de 30 s al arrancar; ya no avisa «No responde» de todos los servidores al iniciar la Mac |
| — | Historial: los cortes guardados se marcan como franjas también en 1 h, 6 h y 24 h, estiradas hasta los puntos vecinos (la primera línea del grabador es solo base) y más visibles; la línea se corta en vez de unir los extremos |
| — | Menú: el punto «En vivo» queda fijo y toma el color del peor estado, igual que el anillo; su animación seguía corriendo con el menú cerrado y subía la CPU con las horas (10–47 %) |
| — | Notificaciones sin ícono: era la caché de íconos del sistema, sin cambio de código. Si vuelve a pasar: `sudo rm -rf /Library/Caches/com.apple.iconservices.store && sudo killall iconservicesd iconservicesagent NotificationCenter Dock Finder` |

## Próximo

La 1.0.0 (Release firmado) es la app de uso diario en `/Applications`; es la única copia registrada en LaunchServices. Pendiente: V2 (medición final) e identidad separada «Ojito Dev» (bundle id, Llavero, Application Support e ícono desde `AppIdentity`) para que los builds de `build.noindex/` corran al lado de la estable sin tocar sus datos. Hasta entonces, no abrir un build de `build.noindex/` con la estable abierta: comparten bundle id, Llavero y datos.

**1.1.0 publicada (2026-11-29):** tablero del servidor + historial persistente y grabador, mergeados a `main`, etiqueta `v1.1.0`, instalada en `/Applications`.

Para actualizar la estable: `./scripts/bundle.sh`, cerrar Ojito, `ditto build.noindex/Ojito.app /Applications/Ojito.app`, `lsregister -u` del build de `build.noindex/` y una etiqueta nueva. `bundle.sh` reescribe el `originHash` de `Package.resolved`: revertilo si no cambiaron las dependencias.

Historial persistente: la parte de la 1.1.0 (B0, H1, H3, H5a, H5b) está hecha, validada y publicada en la 1.1.0 (L30, L31). H2, H4 y el resto de H5 van en la 1.2.0. Decidido: el grabador lee el journal cada 2 min (~33 ms por corrida).

Idea anotada para un plan posterior: iPhone y Apple Watch con la Mac como central (CloudKit + push), Live Activity y complicación con el personaje.

## Pendiente

- Probar con un servidor real el `awk` de cgroups y procesos (validado con `mawk` y busybox en contenedores locales).
- Necesitan GUI: CPU con el Dashboard abierto, hitches con interacción (Instruments) y VoiceOver.
- Capturas reales para `docs/design/screenshots`.
- Agente: errores reales del CLI (sin red, sesión vencida) sin probar; el CLI no emite el `init` antes de leer stdin, así que el contexto se escribe antes de validar el aislamiento (los flags lo aíslan igual). `MonitorInterest` enfoca un solo servidor: con el Dashboard en otro servidor, la ventana de terminal baja a cadencia visible. Dos servidores con el mismo nombre pueden mostrar una aprobación en la ventana del otro (se ejecuta igual en el correcto).
- Agente operador: «Detener» corta el proceso local, pero un comando remoto en curso puede seguir hasta su límite de 2 min. El clasificador es una red contra accidentes, no un candado (límites aceptados: `awk` con `print >`, `*` solo, comandos dentro de `ssh`); el resguardo real es un usuario SSH con permisos limitados. En `--mock` el chat corre como operador con salidas de demo.
- Test inestable por tiempos: `elJournalSoloRecibeLosPollsQueFallanSiSonRapidos` falla seguido en la suite completa y pasa solo; usa el reloj falso compartido `reloj` del archivo de tests (deuda de tests, no de la app).
- Deuda conocida: Citadel no cierra el canal si el pedido de PTY falla (T1 cierra la conexión entera, así que no queda abierto); los eventos viven solo en memoria y se pierden al cerrar la app (el historial ya persiste; los eventos llegan con H2).
- La rama local `prodass/u0-detalle` (prototipo, con PNG en su historia) no se mergea; su contenido ya está en `main` vía U1.

## Cómo funciona (resumen)

`Servidor ──SSH──► collector.sh ──► Parser ──► Deltas ──► Historial ──► Estado ──► Alertas ──► UI`

- Una conexión SSH persistente por servidor (backoff 1–30 s) y un solo exec por poll: `collector.sh` por stdin, sin nada instalado en el servidor.
- Secciones con cadencia propia según el interés: enfocado, visible o app oculta (core 5/30/60 s, docker 10/60/120 s, services 30/60/120 s…). Procesos con su pestaña o el Resumen visibles; nginx con Resumen o Tráfico.
- Historial en memoria: servidor (15 min fino y 24 h por minuto), por contenedor (15 min), disco (24 h) y registro de eventos (200 por servidor).
- Alertas: CPU ≥ 90 % sostenido 2 min, RAM ≥ 85 %, disco ≥ 90 % (con histéresis de 5 puntos), caído tras 3 fallos, contenedor `unhealthy` o 3 reinicios en 5 min, 5xx de nginx ≥ 5 % en 5 min.
- Seguridad: credenciales en el Keychain, host keys TOFU con «Volver a confiar…» confirmado, nombres remotos escapados con `ShellQuote`, terminal sobre la conexión ya verificada.
- Observation granular: un estado observable por servidor y un modelo por Detalle, así un poll redibuja solo ese servidor.

## Cómo seguir en una sesión nueva

1. Leé `CLAUDE.md` (regla principal: cero basura en la Mac), este archivo y el plan 02.
2. Para trabajo nuevo: crear `docs/tasks/<ID>.md`, lanzar workers de Orca con worktrees desde `main` y mergear a `main`. Al cerrar cada worktree: borrar builds y temporales, `lsregister -u` y `-gc`, y verificar que `mdfind "kMDItemFSName == 'Ojito*.app'"` dé 0.
3. Builds: `CONFIGURATION=Debug ./scripts/bundle.sh` para iterar; `./scripts/bundle.sh` (Release) solo para medir y cerrar. La firma estable necesita `App/Signing.local.xcconfig` (ver `App/Signing.example.xcconfig`).
