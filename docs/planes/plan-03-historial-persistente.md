# Plan 03 — Historial persistente, incidentes y seguridad

**Estado:** aprobado (v4) · **Fecha:** 2026-11-29 · **Base:** `main` e395e82
**Plan anterior:** `docs/planes/plan-02-rendimiento-ui-terminal-agentes.md`. **Entrega:** ver «Decisiones abiertas» n.º 3.

Pedido del usuario:
- «la opción más simple, liviana y performante posible. No quiero llenar mi sistema de basura y datos ni el servidor. Tampoco quiero llenarlo a peticiones y que afecte la performance del mismo y al mismo tiempo quiero tener todos los datos posibles para tomar la mejor decisión». Y: «la menor dependencia posible de terceros».
- v2: «La idea es no perder nada de datos. […] Démosle más. […] la mayor cantidad de data necesaria para que, cuando haya un problema, saber cuándo fue, qué lo causó y tener ya la suficiente información para investigarlo luego más profundamente. […] pensalo como un sysadmin, experto en ciberseguridad».
- v3: «Me gustaría que almacene datos de contenedores y demás. También registros de seguridad para estar al tanto en caso de brechas o ingresos no permitidos».
- v4: «no me termina de cerrar el uso de sysstat, eso de que reúna cada 10 minutos. ¿Está muy mal pensar en implementar algo nosotros?» → grabador propio. «Aumentemos el tiempo de recolección a 2.5 min algo así, tampoco tiene que ser tanto en tiempo real».

## Resumen de decisiones

| Pregunta | Respuesta |
|---|---|
| ¿Quién registra? | Con el **grabador de Ojito** instalado (opt-in por servidor), el servidor registra solo **cada 2 min**, haya Mac o no: un script POSIX y una línea en el crontab del usuario, sin root, sin servicio y sin red. Sin grabador, Ojito persiste sus propios polls mientras está abierto. |
| ¿Qué registra? | Servidor (CPU, RAM, swap, red, carga, robo, espera, presión PSI, discos), cada contenedor (CPU, RAM, red, disco), top de procesos, eventos del sistema y registros de seguridad. |
| ¿Dónde queda? | En el servidor, 30 días comprimidos (~12 MB). En la Mac, `history.sqlite`: tramos de 2 min durante 30 días y de 10 min durante 1 año (~200 MB por servidor). |
| ¿Cuándo baja a la Mac? | Con Ojito abierto, en cada poll de eventos (2 min); al reconectar, todo lo que falte. |
| ¿Dependencias? | Ninguna nueva: `SQLite3` del sistema en la Mac; `sh`, `awk`, `ps`, `gzip`, `journalctl` y `cron` en el servidor, que ya están. |

---

## Diagnóstico

### En la Mac

| # | Hallazgo | Evidencia |
|---|---|---|
| D1 | El historial vive solo en memoria y se pierde al cerrar la app. | `History/MetricsHistory.swift:72-73, :144-183` |
| D2 | Hay un único punto de escritura por poll. | `Monitoring/ServerMonitor.swift:303` |
| D3 | Robo de CPU, espera de disco y swap se miden, pero no se guardan. | `Models/Metrics.swift:11, :24, :108` |
| D4 | Las stats de contenedores solo se pollean con el servidor enfocado, y los procesos solo con su pestaña o el Resumen a la vista. | `Monitoring/PollPlanner.swift:84-91` |
| D5 | `docker inspect` lee solo `RestartCount` y `StartedAt`. La base de restarts se pierde al relanzar. | `Resources/collector.sh:214`, `History/EventLog.swift:57-67` |
| D6 | Las secciones del collector se eligen con `OJITO_SECTIONS`, y los procesos se leen como `comm` (sin argumentos). | `collector.sh:2, :236` |
| D7 | `history.forget(id)` es el punto de borrado al quitar un servidor. La demo no debe llegar al disco. | `ServerMonitor.swift:227-232, :274` |

### En smx_prod (relevado en solo lectura el 2026-11-29)

| # | Hallazgo |
|---|---|
| S1 | Ubuntu 24.04.5 con kernel 6.8, cgroup v2, 2 núcleos y 15 contenedores. El crontab del usuario existe y no hay `cron.allow` ni `cron.deny`. |
| S2 | El collector actual con `core,disk,stats,processes,restarts` cuesta 0,05 s de CPU, 4,3 MB de RAM y ~215 ms totales (la mayor parte esperando a Docker). Devuelve 13,2 KB, 4,5 KB comprimido. |
| S3 | Contadores por contenedor legibles en `/sys/fs/cgroup/system.slice/docker-<id>.scope/`: `cpu.stat` (con `nr_throttled`), `memory.current`, `memory.peak`, `memory.events`, `io.stat`, `pids.current` y `*.pressure`. La red sale de `/proc/<pid>/net/dev` del primer PID de `cgroup.procs`. |
| S4 | **PSI** en `/proc/pressure/{cpu,memory,io}` y por contenedor: tiempo acumulado (`total`, en µs) de tareas esperando CPU, RAM o disco. Registra una saturación aunque ocurra entre dos muestras. |
| S5 | Journal legible sin root (usuario en `adm`), retención de 7 días: 105 MB, ~15 MB/día; consultas con `--since` de 12 a 32 ms. Legibles también: `wtmp` (`last -F -i`), `dpkg.log`, `ss -ltnH`, `stat` de archivos sensibles y `btime` en `/proc/stat`. No legible: `btmp`. Hay fail2ban, `PasswordAuthentication no` y `PermitRootLogin no`. |
| S6 | `sysstat` está activo de fábrica, pero guarda promedios cada 10 min, sin picos, contenedores, procesos ni uso de discos. Queda descartado por el grabador propio. |
| S7 | Grafana Alloy corre en Docker y manda las métricas a un backend externo; su WAL no se puede consultar. |

## Propuesta

### 1. Intervalo: 2 minutos

- **Intrusiones:** el intervalo casi no importa. Las pruebas (logins, `sudo`, cuentas, archivos modificados) son eventos con fecha al segundo, en el journal o por `mtime`. Lo que importa es en cuánto tiempo **te enterás**: con Ojito abierto, los eventos se leen cada **2 min**.
- **Recursos:** como se guardan contadores acumulados (CPU, red, disco, PSI), el promedio entre dos muestras es exacto y los volúmenes no se pierden, aunque una corrida se saltee. Con un intervalo más largo solo se pierde la *forma* fina de la curva y el top de procesos es una foto cada 2 min. Un proceso que dura más de 2 min aparece seguro.
- **PSI** registra la saturación que ocurre entre muestras: si la CPU estuvo ahogada 40 s entre dos fotos, queda en `total`.
- `cron` trabaja por minutos enteros: 2,5 min no se puede sin trucos frágiles. **2 min** es lo más cercano y mantiene una sola resolución en todo el almacén.

| Intervalo | CPU del servidor | Disco en el servidor (30 días) | Qué se pierde |
|---|---|---|---|
| 1 min | ~0,03 % de un núcleo | ~24 MB | — |
| **2 min (elegido)** | **~0,02 %** | **~12 MB** | Picos de menos de 2 min (PSI los delata igual) |
| 5 min | ~0,01 % | ~5 MB | La atribución: el culpable puede caer entre dos fotos |

Los porcentajes se estiman con el costo medido del collector completo (0,05 s), sin las llamadas a Docker. Se confirman en el spike de H3.

### 2. Cómo recolecta

| Situación | Quién mide | Cada cuánto | Qué se persiste |
|---|---|---|---|
| Servidor con grabador, cualquier estado de la Mac | El grabador en el servidor | 2 min | Todo lo del § 3 |
| Ojito abierto (cualquier servidor) | Los polls de siempre | 5 s, 30 s o 60 s según el interés | Nada aparte: la vista en vivo usa la memoria; lo persistido viene del grabador |
| Ojito abierto, servidor sin grabador | Los polls de Ojito | igual que arriba | Tramos de 2 min armados con esos polls |
| Ojito cerrado o Mac dormida, servidor sin grabador | Nadie | — | Hueco con su motivo; los eventos se recuperan del journal (7 días) al reconectar |

- **Una sola fuente por servidor:** si hay grabador, sus tramos mandan, y los polls de Ojito solo alimentan la vista en vivo. Sin mezclas ni reconciliación.
- **Bajada:** con Ojito abierto, cada 2 min dentro del poll de eventos (solo las líneas nuevas). Al reconectar, todo lo que falte, comprimido, en un solo exec.

### 3. Qué registra el grabador

Cada 2 min agrega **una línea compacta** al archivo del día. Lee `/proc`, cgroups, `ps`, `ss`, `stat` y `journalctl`.

| Bloque | Datos |
|---|---|
| Servidor | Contadores de CPU (con robo y espera), RAM disponible, swap, red de la interfaz por defecto, carga, PSI total de CPU, RAM y disco, uso de cada disco (`df`), `btime` |
| Contenedores | Por cgroup: CPU acumulada y `nr_throttled`, RAM actual y pico, `oom_kill`, bytes de disco, bytes de red y PIDs. Docker solo se consulta cuando aparece o desaparece un cgroup, para mapear el id al nombre y leer el código de salida y `OOMKilled` |
| Procesos | Top 5 por CPU y top 5 por RAM: nombre (`comm`), usuario, CPU y RAM |
| Eventos | Líneas nuevas del journal desde su propio cursor: OOM y errores de disco del kernel, `sshd`, `sudo`, `su`, cambios de cuentas, unidades caídas, prioridad `err`, fail2ban y UFW |
| Integridad | `mtime` de `authorized_keys`, `/etc/passwd`, `/etc/group`, `/etc/sudoers.d`, `/etc/crontab`, `/etc/cron.d` y `/etc/systemd/system`; hash de los puertos escuchando (`ss -ltnH`, `-lunH`); paquetes nuevos en `dpkg.log` |

Al guardar los eventos en sus propios archivos, el grabador conserva **30 días de seguridad sin subir la retención del journal**: no hacen falta los ~450 MB de journald a 30 días.

**Instalación y ciclo de vida** (`Core/Recorder/`):
- **Archivos:** `~/.local/share/ojito/recorder.sh` (0700), datos en `~/.local/share/ojito/data/` (0700, archivos 0600) y una línea en el crontab del usuario: `*/2 * * * * sh ~/.local/share/ojito/recorder.sh`.
- **Rotación:** al cambiar el día se comprime el archivo anterior con `gzip` y se borra lo de más de 30 días. Con un **tope duro de 50 MB**, el grabador deja de escribir y lo marca.
- **Instalar, actualizar y desinstalar** desde Ajustes → Servidores. Antes de cada acción, Ojito muestra los comandos exactos y espera la confirmación. Desinstalar saca la línea del crontab y borra la carpeta.
- **Integridad:** en cada conexión, Ojito compara el hash del script con el suyo. Si cambió sin pasar por Ojito, salta una **alerta de seguridad** y no se reemplaza solo. Con una versión nueva de Ojito, se ofrece actualizar.
- **Sin escalar privilegios:** corre como el usuario SSH, nunca como root, sin escuchar puertos ni abrir conexiones.

### 4. Lo que guarda la Mac

| Nivel | Resolución | Retención |
|---|---|---|
| `step` | 2 min, promedio y pico | 30 días |
| `tenMinute` | 10 min, promedio y pico | 1 año |
| `processSample` | Top 10 cada 2 min | 30 días |
| `event`, `incident` | — | 1 año |

Series por servidor en smx_prod:
- **Servidor (16):** CPU, RAM, swap, red rx y tx, load 1, robo, espera, PSI de CPU, RAM y disco, Docker CPU y RAM, y uso de cada disco (3).
- **Contenedores (90):** CPU, RAM, red rx y tx, disco lectura y escritura, por cada uno de los 15.
- **Eventos:** la limitación de CPU por contenedor (`nr_throttled` en aumento) queda como evento, no como serie.

### 5. Eventos y seguridad

| Señal | Avisa (notificación) |
|---|---|
| Login SSH (usuario, método, IP, duración vía `wtmp`) | IP nunca vista para ese usuario, o usuario nuevo |
| Intentos fallidos y usuarios inválidos | Ráfaga: ≥ 10 en 5 min |
| `sudo` y `su` (usuario y nombre del comando) | Usuario que nunca lo había usado |
| Cuentas: alta, baja, grupos, contraseña | Siempre |
| `authorized_keys`, `passwd`, `group`, `sudoers.d` modificados | Siempre |
| Persistencia: `crontab`, `cron.d`, `systemd/system` | Siempre |
| Puerto nuevo escuchando | Siempre |
| Contenedor con tráfico de salida > 3× su P95 de 7 días durante 10 min | Siempre |
| Script del grabador modificado por fuera de Ojito | Siempre |
| OOM, errores de disco, unidades caídas, contenedor caído (código de salida, OOM), reinicio del servidor, paquetes | Se registran; los críticos abren un incidente |
| Bans de fail2ban y bloqueos de UFW | Conteo |

Hay dos copias fuera del alcance de un borrado simple: los archivos del grabador y la Mac, que baja cada 2 min con Ojito abierto. Límite honesto: un usuario sin root ve lo que puede leer, y un atacante con root puede falsear lo que pasa después de entrar. Ojito es una alarma temprana, no un IDS.

### 6. Evidencia del incidente

Al abrirse una alerta de recursos o de seguridad, Ojito corre un poll inmediato y guarda:
- top 10 de procesos y de contenedores;
- servicios caídos y códigos de nginx;
- eventos de ±15 min;
- métricas de 1 h antes y después.

Para investigar:
- «Investigar» abre la terminal con `journalctl --since … --until …` escrito (sin ejecutar) o los logs del contenedor en esa ventana. Los logs se leen a pedido y no se copian.
- «Copiar informe» deja un resumen en Markdown en el portapapeles.
- «Preguntar al agente» aplica las reglas de privacidad de IA1.

### 7. Espacio en disco

**En la Mac**, por servidor, medido el 2026-11-29 con una base SQLite generada con el esquema real (enteros escalados, `WITHOUT ROWID`): ~21 B por fila, es decir 0,45 MB por serie para 30 días a 2 min y 1,16 MB por serie para 1 año a 10 min.

| Bloque | Cálculo | Tamaño |
|---|---|---|
| Tramos de 2 min, 30 días | 106 series × 21 600 filas | 48 MB |
| Tramos de 10 min, 1 año | 106 series × 52 560 filas | 123 MB |
| Top de procesos, 30 días | 10 filas × 21 600 muestras | 17 MB |
| Eventos y seguridad, 1 año | ~50 por día reales (cota: 500 por día = 16 MB) | 2–16 MB |
| Incidentes | ~2 por semana × ~10 KB | ~1 MB |
| **Total por servidor** | Estable desde el primer año | **~190–205 MB** |

- Crece así: ~70 MB el primer mes y +10 MB por mes hasta el año.
- Con 3 servidores: ~600 MB.
- Los contenedores son el 85 % de las series.

**En el servidor:**

| | Cálculo | Tamaño |
|---|---|---|
| Datos del grabador | 720 líneas/día × ~1,5 KB = ~1,1 MB/día; comprimido ~2,9× (medido) = ~0,37 MB/día × 30 días | **~12 MB** (tope duro 50 MB) |
| Script | — | < 20 KB |
| journal y `sysstat` | Sin cambios: no hace falta tocarlos | 0 MB extra |

El tamaño de la línea (~1,5 KB) es una estimación; se mide en el spike de H3 y el tope de 50 MB cubre el error.

**Carga en el servidor:** ~0,02 % de un núcleo por el grabador. Con Ojito abierto no hay execs nuevos: la bajada viaja en el poll de eventos.

### 8. Seguridad de lo guardado

- **Mac:** `history.sqlite` con permisos 0600 en una carpeta 0700, protegido por FileVault.
- **Servidor:** carpeta 0700 y archivos 0600 del usuario.
- **Nunca se guardan** credenciales, variables de entorno, argumentos de procesos ni logs de aplicaciones.
- **Mensajes del journal:** el grabador copia líneas que ya existen en el servidor. Al pasar a la Mac se cortan a 300 caracteres, con un tope de 100 por hora, y se enmascaran los secretos (`password=`, `token=`, `secret=`, `Authorization:`, llaves de más de 32 caracteres en hexadecimal o base64). Un test lo verifica.
- **Falla cerrada:**
  - Con un `user_version` desconocido o un archivo corrupto, la persistencia se apaga y la app sigue en memoria.
  - Una línea del grabador que no parsea se descarta y se cuenta, sin frenar el resto.
- **Comandos remotos:** todo argumento remoto pasa por `ShellQuote`.
- **La demo no persiste.** Borrar un servidor borra todo lo suyo en la Mac y ofrece desinstalar el grabador.

### 9. Almacén (Core)

| Tabla | Uso |
|---|---|
| `series` | Catálogo por servidor |
| `step` / `tenMinute` (`WITHOUT ROWID`, enteros escalados, con `source`: grabador u Ojito) | 30 días / 1 año |
| `processSample`, `event`, `incident` | Procesos, línea de tiempo, evidencia |
| `gap` | Huecos con motivo (sin grabador y Mac dormida, servidor caído, grabador detenido) |
| `cursor` | Último dato del grabador, cursor del journal (sin grabador) y estado de integridad |

- **Escritura:** una transacción por lote, desde un `actor HistoryStore` fuera del MainActor.
- **Mantenimiento** cada hora: compactar, purgar y `PRAGMA incremental_vacuum`. Diario por defecto, sin archivos `-wal` ni `-shm`.
- **Arranque:** carga 24 h, los eventos y los cursores.
- **Consultas** de como máximo 300 puntos agrupados en SQL.

### 10. Interfaz (App)

- «Ampliar» suma 7 días, 30 días y 1 año, con promedio, picos, PSI, eventos e incidentes. Los huecos aparecen con su motivo.
- Registro pasa a ser la línea de tiempo filtrable: recursos, contenedores, sistema, paquetes y seguridad.
- Nueva sección **Seguridad** en el Detalle: accesos, IPs conocidas, cambios sensibles y puertos.
- Ajustes → Servidores: estado del grabador (instalado, versión, último dato, espacio) con «Instalar», «Actualizar» y «Desinstalar».
- Ajustes → Historial: espacio por servidor y «Borrar historial».
- Ajustes → Alertas: activar o desactivar las alertas de seguridad.

## Descartado

| Opción | Por qué |
|---|---|
| `sysstat` | Promedios de 10 min, sin picos, contenedores, procesos ni discos, y con otro parser. El grabador lo reemplaza. |
| Intervalo de 2,5 min | `cron` trabaja por minutos enteros; 2 min es lo más cercano. |
| Servicio de systemd del usuario | Necesita `loginctl enable-linger`, que requiere root. |
| Backend de Alloy | Pide una credencial, depende de un tercero y solo cubre algunos servidores. |
| Copiar logs de aplicaciones a la Mac | Riesgo de secretos y mucho volumen; se leen a pedido. |
| SwiftData, Core Data, JSON o `REAL` | Más peso, o sin consultas por rango; `REAL` ocupa ~45 % más. |
| Que Ojito cambie la configuración del servidor (journald, `sysstat`) | Es decisión del dueño, y con el grabador ya no hace falta. |

## Tareas y orden

Cada tarea lleva su `docs/tasks/<ID>.md` y la feature su documento ODD (`odd/tasks/historial-persistente.md`) antes de la primera escritura.

| ID | Tarea | Depende de | Carpetas | Modelo | Riesgo |
|---|---|---|---|---|---|
| B0 | Bug: los comandos remotos no tienen tope en el servidor. `pool.run` corta la espera en la Mac a los 10 s, pero `docker logs` sigue vivo en el servidor y queda huérfano al cerrarse la sesión. Arreglo central en `SSHConnectionPool.run`: todo comando corre con `timeout -k 2 <tope − 1 s>` del lado del servidor (si no hay `timeout`, igual que hoy), así cubre logs, acciones, operador y collector | — | `Core/Transport/SSHConnectionPool.swift`, tests | opus | 3 código compartido por todos los comandos remotos |
| H1 | Almacén SQLite: esquema, enteros escalados, compactación, huecos, arranque, permisos, borrado, falla cerrada; persistencia de los polls sin grabador | — | `Core/History/`, `Core/Persistence/`, `Core/Monitoring/ServerMonitor.swift`, `App/Ojito/Store/MonitorStore.swift` | opus | 1 formato persistido, 4 orden de escrituras |
| H3 | Grabador: spike de formato y costo en smx_prod, script, instalación, actualización, desinstalación, integridad, bajada y parser | H1 | `Core/Recorder/` (nuevo), `Core/Resources/recorder.sh` (nuevo), fixtures | opus | 5 instala en producción, 2 integridad |
| H2 | Eventos y seguridad: parser de eventos (del grabador y del journal), enmascarado, reglas de alerta, collector sin grabador (`btime`, `docker inspect` ampliado, eventos con cursor) | H1 | `Core/Security/` (nuevo), `Core/Parsing/`, `Core/Resources/collector.sh`, `Core/Alerts/` | opus | 2 seguridad |
| H4 | Evidencia de incidentes e informe Markdown | H2 | `Core/Incidents/` (nuevo), `Core/Monitoring/` | sonnet | — |
| H5 | UI: períodos, línea de tiempo, Seguridad, incidentes, grabador en Ajustes, Historial | H1; el resto a medida que cierran | `App/Ojito/Views/` | sonnet | — |
| VH | Verificador independiente de la feature completa | todas | ninguna (reporte) | opus | — |
| C1 | Validación en vivo con la estable cerrada y publicación | VH | `App/project.yml` | — | 5 entrega |

```
B0 ──► H1 ──► H3 ─────────┐
          ├──► H2 ──► H4 ─┤     (H3 ║ H2: carpetas disjuntas)
          └──► H5 ────────┴──► VH ──► C1
```

**Regla para todo comando remoto nuevo (grabador, bajadas, eventos):** lleva tope del lado del servidor, menor que el del cliente. Nada puede quedar corriendo en el servidor después de que Ojito dejó de esperar.

**Contexto de B0 (relevado en solo lectura el 2026-11-29):** en smx_prod los 15 contenedores usan `json-file` sin rotación (`LogConfig` vacío, sin `log-opts` en `daemon.json`); en smx-v2, 13 de 30 tampoco rotan. Con logs grandes, `docker logs --since` recorre todo el archivo y cae justo en el tope de 10 s. En ese momento no había procesos huérfanos en ninguno de los dos. La rotación es configuración del servidor: se recomienda, no la aplica Ojito. Valores sugeridos (el usuario prefiere no perder logs rápido): `json-file` con `max-size: 100m`, `max-file: 5` y `compress: true`, es decir ~500 MB de texto por contenedor en ~150–180 MB de disco. Se mantiene `json-file` por si Alloy lee esos archivos. Aplica solo a contenedores recreados.

**Instalar el grabador en smx_prod es un cambio en producción:** necesita la autorización explícita del usuario para ese servidor, con los comandos a la vista, aunque la feature esté aprobada.

## Métricas de aceptación

| Métrica | Objetivo |
|---|---|
| CPU del grabador | ≤ 30 ms por corrida (~0,025 % de un núcleo) |
| Disco del grabador | ≤ 15 MB en 30 días; tope duro 50 MB |
| Execs nuevos desde Ojito | 0 en régimen normal; 1 por reconexión con hueco; 1 por alerta |
| Pérdida de datos con grabador | 0 mientras el servidor esté encendido y la Mac se conecte dentro de 30 días (test con cortes, saltos de corrida y reinicios) |
| Aviso de seguridad | ≤ 2 min con Ojito abierto; al reconectar si estaba cerrado |
| Tamaño en la Mac | ≤ 210 MB por servidor al año con 15 contenedores, medido |
| Archivos | Mac: solo `history.sqlite`. Servidor: solo `~/.local/share/ojito/` y una línea de crontab, que desaparecen al desinstalar |
| Consulta de 1 año | ≤ 100 ms y ≤ 300 puntos |
| Secretos en la base | 0 (test con secretos de ejemplo) |
| CPU de Ojito en reposo, Release, ventana cerrada | Igual que la 1.0.0 (±0,05 %) |

## Decisiones abiertas

| # | Decisión | Propuesta |
|---|---|---|
| 1 | Intervalo y retención | **Cerrada (2026-11-29):** grabador cada 2 min (el usuario pidió ~2,5). Mac: 2 min × 30 días y 10 min × 1 año. Servidor: 30 días |
| 2 | Grabador opt-in por servidor | Sí; sin grabador, Ojito persiste solo mientras está abierto |
| 3 | Alcance de versión | **Cerrada (2026-11-29):** 1.1.0 = tablero + B0, H1, H3 y la parte de H5 de períodos y grabador (~3,5–4,5 sesiones); 1.2.0 = H2, H4 y el resto de H5 (~3–3,5 sesiones). Todo junto serían ~7–8 sesiones con el tablero frenado |
| 4 | Builds de `build.noindex/` y la estable comparten `history.sqlite` hasta tener «Ojito Dev» | Validar con la estable cerrada |

## Fuera de alcance

Muestreo por debajo de 2 min, picos de pocos segundos (PSI los delata, pero no muestra su forma), auditoría de procesos efímeros (`auditd`), integración con Grafana o Prometheus, copiar logs de aplicaciones, sincronizar entre Macs y respuesta automática a incidentes.
