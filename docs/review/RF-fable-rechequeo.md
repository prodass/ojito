# Rechequeo (VRF) de los hallazgos de Fable — Ojito 1.1.0

**Commit revisado:** `3b8de43` de `feat/historial-persistente` (RFa + RFb), en HEAD separado en el worktree `revision-fable`. **Fecha:** 2026-11-29. **Modo:** solo lectura; no edité ni commiteé nada.

Cómo se verificó: las mismas sondas de la revisión, corridas otra vez sobre una copia temporal nueva (§ 4), más sondas nuevas para los puntos que pidió el encargo.

- Shell: `recorder.sh`, `collector.sh` y el comando del instalador en `debian:bookworm-slim` local, con `--rm --network none --pull never` (`mawk` y `dash`; el journal y `crontab` son programas falsos).
- Swift: `swift test` en la copia, con mis tests de sonda agregados solo ahí. La suite completa pasa: 825 tests en 100 suites, 6 de ellos son mis sondas.

Límites, como antes: sin app, sin SSH, sin `journalctl`, `cron` ni Docker reales. F12, F13, F15 y R2 se evaluaron por lectura del código.

## 1. Resumen

| Veredicto | Cantidad | Cuáles |
|---|---|---|
| Corregido | 11 | F3, F4, F5, F6, F7, F8, F10, F12, F13, F14, F15 |
| Corregido en parte | 4 | F1, F2, F9, advertencia de L21 |
| Aceptado, texto fiel con un matiz | 1 | F11 |
| Sin corregir | 0 | — |

Regresiones causadas por las correcciones: 0 críticas, 0 altas, **1 media (R1)** y 1 baja (R2).

Lo que conviene resolver antes de publicar:

1. **R1 (media):** después de un día en que los eventos llegan a su presupuesto, la primera corrida del día siguiente borra todo el historial de eventos, incluido ese día.
2. **Resto de F1 (medio):** la clasificación busca `Accepted ` en cualquier parte de la línea de `sshd`. Un nombre de usuario inválido que contenga ese texto entra en la clase protegida, la llena y desplaza al ingreso real.

## 2. Veredictos

| ID | Veredicto | Evidencia |
|---|---|---|
| F1 | Corregido en parte | `p3.sh`: con 230 `Invalid user`, quedan 52 líneas `j`, 1 `Accepted`, 1 `sudo` y el aviso `o journal sshd 180`. Con 210 errores de una aplicación: 1 línea `j`, 1 `Accepted`. **Resto:** `n1.sh`, ver § 2.1. |
| F2 | Corregido en parte | `p3.sh`: la línea queda en `COMMAND=/usr/bin/mysql`, sin argumentos; `recorder.sh:423`. Truncado a 300 en `:408`. Las líneas `err` se limitan a kernel y systemd en `:402-403`. **Resto:** `n2.sh`, ver § 2.2. |
| F3 | Corregido | `p3.sh`: 400 corridas con 200 líneas de 1 KB de una aplicación, sin marca `full`, y las métricas pasan de 401 a 404 líneas. `n3.sh`: con ruido de `sshd` y kernel al máximo de los topes, `full` dice `e` y las métricas siguen (380 → 382). `recorder.sh:8-9`, `:148-160`, `:435-442`. La corrección introduce R1. |
| F4 | Corregido | `p1.sh`: cambiar `authorized_keys` y restaurar la fecha con `touch` da 1 evento `f` (antes 0); el control da 2. `recorder.sh:103`, `:333-337`. |
| F5 | Corregido | `n6.sh`: actualización con el script cortado a 17 262 de 19 662 bytes sale con 6, el script instalado queda intacto, no queda `.new` y el cron no cambia. Instalación nueva cortada: sale con 6 y no crea crontab. `RecorderInstaller.swift:79-80`. |
| L21 (`check`) | Corregido en parte | El caso que objeté (script alterado o cortado que pasa `check`) quedó cerrado por el hash previo. El caso literal de la advertencia sigue: un script íntegro cuya muestra tenga la forma `1 … c …` pero no parsee en la Mac igual programa el cron (`RecorderInstaller.swift:81-82`). Me parece aceptable. |
| F6 | Corregido | Test `probeA`: 0 huecos (antes, 1 hueco de 24 h con 718 tramos del grabador adentro). `HistoryStore.swift:166-168`, `:353-369`. |
| F7 | Corregido | Test `probeB`: tras la purga quedan 0 series (antes 4 337). Con 600 000 series huérfanas, el mantenimiento las borra en 1,8 s, una sola vez. `HistoryStore.swift:468-473`. |
| F8 | Corregido | Test `probeC`: `recent()` devuelve 10 series y 7 200 puntos en 5 ms, con 15 y con 100 contenedores (antes 616 series, 443 520 puntos, 0,34 s). `HistoryStore.swift:220-225`. |
| F9 | Corregido en parte | `p6.sh`: con 30 días pendientes, el primer poll baja de 166, 530 y 839 ms a 1, 2 y 2 ms; la bajada encadenada, de 856 a 22 ms con 100 contenedores. `collector.sh:304-307`. `R` vale `max + 1` y Swift solo lo compara. **Resto:** ver § 2.3. |
| F10 | Corregido | `p10.sh`: con el disco al 100 %, el script sale con 1 y `state` queda igual (8 391 B, 400 puertos; antes quedaba en 0 B). `recorder.sh:363-367`, `:431-432`, `:453`. |
| F11 | Aceptado; texto fiel con un matiz | `docs/grabador.md:31`. Las tres mediciones y la conclusión son las mías. La frase «en los servidores actuales el costo es del orden de 3 ms» no sale de mis datos: 3 ms fue la corrida completa en un contenedor casi vacío, no el costo de leer los puertos en un servidor real. |
| F12 | Corregido | Lectura: `recorder.sh:3` suma `/snap/bin`. Hay test (`elPathIncluyeSnapParaElDockerDeSnap`). |
| F13 | Corregido | Lectura: `recorder.sh:178` y `:205-216` registran `-` cuando las interfaces del PID son las del host; el parser ya aceptaba `-`. No tiene test ni pude sondearlo (sin cgroups de Docker en el contenedor). |
| F14 | Corregido | `n6.sh`: sin la variable, la cabecera trae `-` y `crontab` se llama 0 veces; con `OJITO_RECORDER_CRON=1` trae `0` o `1`. `collector.sh:284-287`, `ServerMonitor.swift:395` y `:418-419`. La corrección introduce R2. |
| F15 | Corregido | Lectura: `Logger.error` en `HistoryStore.swift:65`, `:86`, `:392`, `:400` y `:542`, sin datos sensibles; «El historial no se está guardando en esta Mac.» en `HistoryExplorerSheet.swift:55`. La UI no se ejecutó. |

### 2.1 Resto de F1 — Medio · seguridad · `Accepted` en un nombre de usuario entra en la clase protegida

- **Evidencia:** `recorder.sh:418`. La condición `/Accepted /` se evalúa sobre toda la línea, y el nombre de usuario lo elige quien se conecta.
- **Reproducción (ejecutada, `n1.sh`):** 230 líneas `Invalid user Accepted publickey for root from 203.0.113.N port P` y después un ingreso real. Quedan 200 líneas `j`, las 200 son falsas, el ingreso real no queda y aparece `o journal auth 31`.
- **Impacto:** la evasión de F1 sigue abierta con el mismo esfuerzo (200 conexiones en 2 min), y además permite escribir ingresos «aceptados» falsos en el registro que H2 va a usar para alertar.
- **Arreglo sugerido:** clasificar por la primera palabra del mensaje, no por toda la línea: `$4 == "Accepted"` para la clase protegida, y lo mismo para `Failed` e `Invalid`.

### 2.2 Resto de F2 — Bajo · exposición de datos · Líneas de continuación de `sudo`

- **Evidencia:** `recorder.sh:422-425`. El corte solo actúa si la línea contiene `COMMAND=`.
- **Reproducción (ejecutada, `n2.sh`):** una línea `sudo[…]: deploy : (command continued) -e DB_PASSWORD=S3cr3tPassw0rd …` queda guardada textual.
- **Impacto:** `sudo` parte en varias líneas de syslog los comandos de más de unos 960 caracteres; las siguientes llevan `(command continued)` y los argumentos. Solo afecta a comandos muy largos.
- **Arreglo sugerido:** descartar las líneas de `sudo` que contengan `(command continued)`.

### 2.3 Resto de F9 — Bajo · rendimiento · El reintento todavía pide la bajada si el poll que falló la incluía

- **Evidencia:** `ServerMonitor.swift:459`. Ya no se fuerza la sección, pero un poll programado que falla no la marca como hecha, así que sigue vencida.
- **Reproducción (ejecutada, test `probeG` sobre `PollPlanner`):** el poll programado a los 120 s incluye `recorder`; tras `resetConnection()`, los reintentos a los 122 s y 124 s también.
- **Impacto:** casi nulo ahora: con el corte en `max + 1` la bajada ya no puede ser la causa del tope. El test `unReintentoPorFalloNoVuelveAPedirLaBajada` cubre solo el caso en que la bajada no estaba vencida.
- **Arreglo sugerido:** opcional; si se quiere cumplir el punto 4 de RFb al pie de la letra, marcar `recorder` como hecha cuando el poll que la incluía falla.

## 3. Regresiones

### R1 — Medio · fallo · Tras un día de eventos al tope, el cambio de día borra todo el historial de eventos

- **Evidencia:** `recorder.sh:148-160` y `:321-322`. El presupuesto se aplica antes de la rotación (`:445-451`), así que el archivo de ayer se cuenta sin comprimir y es candidato a borrarse como cualquier otro.
- **Reproducción (ejecutada, `n3.sh`):**
  - Seis archivos `e-*.gz` viejos de 150 KB y ruido al máximo de los topes (50 fallos de `sshd` y 40 errores del kernel por corrida, líneas de 300 caracteres). A las 379 corridas `full` dice `e` y `e-AAAAMMDD` mide 10 240 020 B. Para entonces ya no queda ningún archivo viejo.
  - Se simula el cambio de día renombrando los archivos de hoy como de ayer, y se corre una vez: queda solo un `e-` de hoy con 0 bytes. El día del ruido se borró entero.
- **Impacto:** se pierde el registro de eventos del servidor justo después del día que más interesa, y en la 1.1.0 es la única copia (H2 todavía no los baja).
  - Además, mientras `full` dice `e`, los eventos de integridad y de puertos de esas corridas se descartan y la línea base avanza.
  - Alcance honesto: la sonda usa el peor caso. Con tamaños de línea reales (unos 175 B para `sshd`, 150 a 200 B para el kernel) hacen falta unas 20 h de ruido sostenido en ambas clases dentro del mismo día UTC, o mucha actividad legítima de `sudo` e ingresos.
  - En métricas el mismo orden solo adelanta el borrado de unos días viejos en servidores cerca de los 40 MB; no borra el día anterior.
- **Arreglo sugerido:** rotar antes de medir (mover el bucle de `gzip` antes del `stat`), o no ofrecer para borrar el archivo más nuevo de cada clase.

### R2 — Bajo · diseño · Con el cron en caché, una línea borrada a mano no ofrece «Reinstalar»

- **Evidencia:** `ServerMonitor.swift:395` y `:418-419` (el valor solo se vuelve a pedir tras una falla, al reanudar o después de gestionar el grabador) y `App/Ojito/Views/Settings/RecorderSettings.swift:40` (`.stale` solo ofrece «Desinstalar»).
- **Reproducción:** lectura de código, no ejecutada.
- **Impacto:** si alguien quita la línea de cron con la conexión abierta, Ojito muestra «Sin datos nuevos hace más de 10 min» en vez de «Falta la línea de cron», y no ofrece «Reinstalar» hasta que la conexión se reinicie. Antes lo detectaba en el poll siguiente.
- **Arreglo sugerido:** al evaluar `.stale`, olvidar el valor en caché para que el poll siguiente vuelva a consultar el cron.

### Puntos pedidos, sin defecto

- **Migración de `state`:** `n1.sh`, caso N4. Con un `state` de líneas `F`, la primera corrida da 0 eventos y reescribe 9 líneas `I` y 0 `F`; la segunda da 0; un cambio en `.bashrc` con la fecha restaurada da 1 evento. Los archivos nuevos de la lista entran como línea base.
- **Presupuestos y marca `full`:** `full` lleva la clase y se borra sola al cambiar el día; el collector solo mira si existe (`collector.sh`), y una marca vacía de la versión anterior se lee bien. El único defecto es R1.
- **Hash antes de `check`:** el hash es un hexadecimal de 64 caracteres validado en Swift y pasado por `ShellQuote`; el comando mostrado es el que se ejecuta.
- **`OJITO_RECORDER_CRON` y `cronEntries: Int?`:** la cabecera acepta `-`; sin dato, el estado no inventa «falta el cron». El único efecto es R2.
- **Corte del `awk` con SIGPIPE:** `n6.sh`. Con `max=4` y 25 pendientes imprime 4 y `R 5`; con `max=30` o `max=25`, 25 y `R 25`; con `max=0`, `R 1`; al día, `R 0`. Con SIGPIPE ignorado en el shell que lanza el collector, mismo resultado.
- **Purga de series con `DELETE … RETURNING`:** una serie con filas en `step` o `tenMinute` no se borra; los ids borrados se quitan de la caché en memoria (`HistoryStore.swift:433-438`), y una serie nueva siempre nace con su primer tramo en la misma transacción.

Observaciones menores, fuera de las regresiones:

- El código 6 del instalador no tiene mensaje propio en `RecorderSettings.swift:56-61`: se ve «El comando falló (código 6).».
- Con solo los eventos llenos, Ajustes muestra «Lleno» aunque las métricas sigan entrando.
