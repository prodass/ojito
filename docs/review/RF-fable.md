# Revisión de Ojito 1.1.0 — historial persistente y grabador

**Rama revisada:** `feat/historial-persistente`, HEAD `1fff1a3` (diff `e395e82..HEAD`). **Fecha:** 2026-11-29. **Modo:** solo lectura.

Cómo se verificó: lectura completa del diff y del código que toca, más sondas ejecutadas únicamente sobre una copia temporal (§ 5):

- `swift build` y `swift test` con tests de sonda agregados solo en la copia.
- `recorder.sh`, `collector.sh` y el comando del instalador ejecutados en un contenedor local `debian:bookworm-slim` ya presente en la Mac, sin red (`--network none --pull never --rm`), con `mawk` y `dash`.

Límites: no se compiló ni se lanzó la app, no se usó Instruments, no hubo SSH ni servidores reales. El contenedor no tiene `journalctl`, `cron` ni `docker`: el journal se simuló con un programa falso que imprime líneas en formato `short-unix`. Los tiempos son de un núcleo Apple Silicon; en un VPS chico conviene multiplicarlos por 2 a 4.

## 1. Resumen

| Severidad | Cantidad |
|---|---|
| Crítico | 0 |
| Alto | 1 |
| Medio | 3 |
| Bajo | 11 |

Los tres que más importan:

1. **F1 (alto):** el grabador guarda solo las primeras 200 líneas del journal por corrida y descarta las más nuevas. Con 230 intentos inválidos previos, el login aceptado y el `sudo` posteriores no quedan registrados. Reproducido.
2. **F2 (medio):** las líneas de `sudo` se copian textuales, con los argumentos del comando. Una contraseña pasada por línea de comandos queda en claro 30 días en `~/.local/share/ojito/data`. Reproducido. El plan (§ 8) promete lo contrario.
3. **F3 (medio):** el tope de 50 MB es compartido por métricas y eventos, y los eventos no tienen límite de longitud. Al llenarse, el grabador deja de escribir métricas. Reproducido. Un servidor con unos 75 a 100 contenedores lo alcanza solo con las métricas.

No encontré fallos de memoria, inyección de comandos ni de SQL, ni regresiones de B0. Los seis bloqueantes de VH siguen corregidos en lo que revisé.

## 2. Hallazgos

Todos son causados por esta feature (H1 o H3), salvo donde se indica.

### F1 — Alto · seguridad · El tope de 200 eventos por corrida descarta los más nuevos

- **Evidencia:** `Sources/OjitoCore/Resources/recorder.sh:349-361`. El `awk` cuenta con `++n <= 200` sobre la salida cronológica de `journalctl` y `journalctl` avanza el cursor hasta el final, así que lo descartado no se relee.
- **Reproducción (ejecutada, sonda `p3.sh`):**
  - 230 líneas `Invalid user` seguidas de un `Accepted publickey` y un `sudo` en la misma ventana: quedan 200 líneas `j`, 0 `Accepted`, 0 `sudo` y un aviso `o journal 32`.
  - 210 errores de una aplicación (prioridad `err`) y después un `Accepted`: 200 líneas `j`, 0 `Accepted`.
  - Control con solo el login y el `sudo`: ambos quedan guardados.
- **Impacto:** se pierde justo el evento que importa, y en el peor momento.
  - Un atacante sin credenciales puede tapar un ingreso con ruido previo: 200 conexiones con usuario inválido en 2 min. Con fail2ban por defecto necesita unas 40 IP de origen; sin fail2ban alcanza una.
  - Sin atacante, una tormenta de errores de cualquier unidad desplaza a los eventos de `sshd`, `sudo` y cuentas, porque comparten el mismo tope.
  - Atenuantes: el journal conserva los originales mientras dure su retención, y la 1.1.0 todavía no baja ni alerta sobre eventos (H2). Pero H2 va a alertar sobre estos archivos, y el formato ya está en producción.
- **Arreglo sugerido:** dos consultas separadas, o dos contadores en el mismo `awk`: las líneas de autenticación y cuentas nunca se descartan por culpa de las de prioridad `err`. Si aun así hay que recortar, conservar siempre `Accepted`, `sudo`, `su` y los cambios de cuentas, y recortar los fallos repetidos.

### F2 — Medio · exposición de datos · Argumentos de `sudo` y errores de aplicaciones copiados textuales

- **Evidencia:** `recorder.sh:350-353` (filtro: `sudo`, `su` y toda prioridad 0 a 3 de cualquier unidad) y `:357-359` (copia el mensaje completo). Promesa contraria en `docs/planes/plan-03-historial-persistente.md:178-179` («nunca se guardan […] argumentos de procesos», enmascarado solo al pasar a la Mac) y `:120` («usuario y nombre del comando»).
- **Reproducción (ejecutada, `p3.sh`):** la línea `sudo … COMMAND=/usr/bin/mysql -uroot -pS3cr3tPassw0rd prod` queda textual en `e-AAAAMMDD`.
- **Impacto:**
  - Secretos pasados por línea de comandos y mensajes de error de aplicaciones que loguean al journal quedan 30 días en el home del usuario. El journal de smx_prod retiene 7.
  - Los lee cualquier proceso que corra como ese usuario o que monte su home, y entran en cualquier respaldo del home. Antes hacía falta pertenecer a `adm`.
  - En la 1.1.0 nadie consume esos archivos todavía: se acumula el dato sensible sin beneficio hasta H2.
- **Arreglo sugerido:** recortar en el servidor, en el mismo `awk`: de `sudo` guardar usuario y ejecutable (cortar en el primer espacio después de `COMMAND=`), truncar cada línea a 300 caracteres y limitar las de prioridad `err` a kernel y systemd. Alternativa más chica: no recolectar eventos hasta H2.

### F3 — Medio · consumo y diseño · El tope de 50 MB detiene las métricas y los eventos pueden agotarlo

- **Evidencia:** `recorder.sh:310` (el tope suma `m-*` y `e-*`), `:313-316` (lleno: no escribe métricas ni eventos), `:343` (lleno: no lee el journal), `:356-359` (hasta 200 líneas por corrida sin límite de longitud), `:379` (solo se libera por antigüedad, `-mtime +30`).
- **Reproducción (ejecutada, `p3.sh` y `p6.sh`):**
  - Con 200 líneas de 1 KB por corrida, la marca `full` aparece a las 280 corridas (9 h 20 min de un servicio con 100 errores por minuto). `e-AAAAMMDD` llega a 52 MB y `m-*` deja de crecer aunque el ruido termine.
  - Datos sintéticos de 30 días con 100 contenedores: línea de 8,6 KB y carpeta de 49,6 MB, pegada al tope, sin ningún evento.
- **Impacto:**
  - Un servicio ruidoso, o ruido de `sshd` sostenido, apaga el registro de métricas del servidor entero. Al cambiar el día el `gzip` libera espacio, pero con ruido persistente vuelve a llenarse cada día y, cuando lo comprimido solo ya supera el tope, queda detenido hasta que algo cumpla 30 días.
  - A escala: con la compresión de 2,9× del spike, unos 75 contenedores alcanzan el tope solo con métricas; con mis datos sintéticos (3,7×), unos 100. El plan dimensionó el tope para 15.
  - El estado «Lleno (50 MB)» se ve en Ajustes, pero no genera alerta.
- **Arreglo sugerido:** presupuestos separados (por ejemplo 40 MB de métricas y 10 MB de eventos), truncar cada línea de evento, y al llegar al tope borrar el archivo más viejo en vez de dejar de escribir.

### F4 — Medio · seguridad · La integridad compara solo `mtime`: se evade con `touch`

- **Evidencia:** `recorder.sh:96` (`stat -c '%Y %s %n'`: el tamaño solo se usa para los logs y el tope) y `:301-302` (compara `%Y`).
- **Reproducción (ejecutada, `p1.sh`):** se agrega una clave a `authorized_keys` y se restaura la fecha con `touch -d @<mtime anterior>`: 0 eventos `f`. Control sin restaurar: 1 evento. En ese momento `ctime` sí había cambiado (`mtime=1795981221 ctime=1795981223`).
- **Impacto:** restaurar fechas es práctica habitual de un intruso. El aviso «`authorized_keys` modificado: siempre» no se dispara.
- **Arreglo sugerido:** guardar `%Z` (ctime) y `%s` junto a `%Y` y avisar si cambia cualquiera. No cuesta procesos nuevos. De paso, sumar a la lista los archivos que un intruso sin root sí puede tocar: `~/.bashrc`, `~/.profile`, `~/.ssh/rc`, `~/.config/systemd/user`.
- **Límite que queda:** quien entra como el mismo usuario puede editar `state`. Es el límite ya declarado en el plan.

### F5 — Bajo · fallo · El instalador reemplaza el script y activa el cron antes de verificar el hash

- **Evidencia:** `Sources/OjitoCore/Recorder/RecorderInstaller.swift:73-79` (valida la forma de `check`, hace `mv` y programa el cron) y `:52-55` (el hash se compara después, en la Mac).
- **Reproducción (ejecutada, `p5.sh`):** actualización con el script cortado a 13 872 de 16 067 bytes. `check` pasa, porque `sh` nunca llega a leer el final. El script truncado reemplaza al bueno, el comando termina con 0 y el cron sigue activo. La corrida de cron da `Syntax error: end of file unexpected`, sale con 2 y deja `state.new` sin promover: no hay rotación, purga, journal ni deltas de procesos.
- **Impacto:** si la subida se corta a mitad, queda un grabador roto corriendo cada 2 min y Ojito muestra «Modificado por fuera de Ojito» con alerta de seguridad falsa. Es poco probable (16 KB viajan en uno o dos paquetes) y «Reinstalar» lo corrige.
- **Arreglo sugerido:** comparar el hash en el servidor antes del `mv`: `[ "$(sha256sum < "$dir/recorder.sh.new" | cut -c1-64)" = '<hash>' ] || { rm -f "$dir/recorder.sh.new"; exit 6; }`. El hash es un hexadecimal fijo, sin datos del usuario.

### F6 — Bajo · error · Hueco «Ojito cerrado o Mac dormida» dibujado sobre datos del grabador

- **Evidencia:** `Sources/OjitoCore/History/HistoryStore.swift:93-97` (los polls se persisten mientras el cursor del grabador tenga más de 10 min), `:258-263` (el cierre del tramo inserta el hueco) y `:119-160` (la importación del grabador no borra huecos).
- **Reproducción (ejecutada, test `probeA`):** cursor del grabador de hace 24 h, dos polls en tramos distintos y después la importación de las 720 líneas pendientes. Resultado: un hueco `notMonitored` de 24 h con 718 tramos `source = 1` adentro.
- **Impacto:** si ponerse al día cruza un cambio de tramo de 2 min, «Ampliar» muestra hasta un año una franja de «sin datos» sobre un período que sí los tiene, y la línea se corta ahí. Probable solo tras ausencias largas, de muchos días.
- **Arreglo sugerido:** no persistir polls mientras haya una bajada encadenada en curso para ese servidor; o que `recordRecorder` borre o recorte los huecos `notMonitored` y `unreachable` que quedan cubiertos por los tramos que escribe.

### F7 — Bajo · diseño y consumo · El catálogo `series` nunca se purga

- **Evidencia:** `HistoryStore.swift:413-417` (la purga borra filas de `step` y `tenMinute`, y recorre todas las series con dos `DELETE` cada una). El único `DELETE FROM series` está en `:243`, al quitar el servidor.
- **Reproducción (ejecutada, test `probeB`):** dos días con un contenedor efímero cada 4 min dejan 4 337 series. 400 días después, con 0 filas en `step` y `tenMinute`, siguen las 4 337. Con 600 000 series huérfanas: 45 MB de archivo y 1,2 s por mantenimiento (cada hora y en cada arranque).
- **Impacto:** contenedores con nombre aleatorio (`docker run --rm` desde cron, runners de CI) suman 6 series por nombre para siempre. Crece lento, pero sin techo. Cuando Docker no responde, el nombre provisorio de 12 caracteres también crea series propias (`recorder.sh:197`).
- **Arreglo sugerido:** en el mantenimiento, `DELETE FROM series WHERE id NOT IN (SELECT series FROM step) AND id NOT IN (SELECT series FROM tenMinute)`.

### F8 — Bajo · rendimiento · La precarga de arranque lee todas las series y usa una fracción

- **Evidencia:** `HistoryStore.swift:203-219` (`recent` devuelve todas las series del servidor), `Sources/OjitoCore/History/MetricsHistory.swift:98-107` (la precarga usa 7 métricas y los discos) y `Sources/OjitoCore/Monitoring/ServerMonitor.swift:321-328`.
- **Reproducción (ejecutada, test `probeC`, build Debug):** 15 contenedores: 106 series, 76 320 puntos, 51 ms, se usa el 9 %. 100 contenedores: 616 series, 443 520 puntos, 0,34 s, se usa el 1 %.
- **Impacto:** trabajo y memoria transitoria de más en cada arranque, por servidor y antes del primer poll.
- **Arreglo sugerido:** filtrar en SQL: `AND kind IN (…las 7 métricas…, 'disk')`.

### F9 — Bajo · rendimiento del servidor · Cada bajada vuelve a descomprimir todo el atraso

- **Evidencia:** `Sources/OjitoCore/Resources/collector.sh:288-301`. El `awk` imprime `max` líneas pero sigue leyendo hasta el final para contar `R`, y Swift solo usa `R` como «hay más» (`ServerMonitor.swift:359` y `:440`). Además `ServerMonitor.swift:446` vuelve a pedir la sección en cada reintento.
- **Reproducción (ejecutada, `p6.sh`, 1 CPU):** con 30 días pendientes, cada exec cuesta 166 ms (15 contenedores), 530 ms (60) y 839 ms (100), tanto en el primer poll (`max=30`) como en la bajada encadenada. Con el cursor al día: 3 a 10 ms.
- **Impacto:**
  - Ponerse al día de 30 días son unos 30 execs que releen los días restantes: del orden de 2,6 s, 8 s y 13 s de CPU en esta máquina.
  - El primer poll tras una ausencia larga corre con el tope normal de 5 s (4 s en el servidor). Por razonamiento, no reproducido: en un VPS lento con unos 100 contenedores el escaneo puede pasarse del tope; como el reintento vuelve a pedir la sección, el servidor aparecería caído y repetiría el escaneo en cada reintento.
- **Arreglo sugerido:** cortar el `awk` en `max + 1` coincidencias (`if (++n > max) { print "R", n; exit }`), con lo que el costo queda acotado por lo que se imprime; y no reactivar la sección `recorder` en los reintentos por fallo.

### F10 — Bajo · fallo · Con el disco del servidor lleno, el grabador pierde su línea base en silencio

- **Evidencia:** `recorder.sh:317` (escribe `state.new` sin revisar el error) y `:364` (lo promueve si existe, aunque esté vacío).
- **Reproducción (ejecutada, `p10.sh`, tmpfs de 600 KB):** con el disco al 100 %, `mawk: write failure`, el script sale con 0, `state` queda en 0 bytes y no aparece la marca `full`. En la corrida siguiente arranca como instalación nueva.
- **Impacto:** los cambios en archivos sensibles y los puertos nuevos ocurridos alrededor del episodio se toman como línea base y no generan evento. La falta de espacio no queda señalada en el estado.
- **Arreglo sugerido:** promover solo con `[ -s "$data/state.new" ]` y tratar la salida distinta de 0 del `awk` como corrida fallida.

### F11 — Bajo · consumo · La lectura de puertos crece con las conexiones abiertas

- **Evidencia:** `recorder.sh:248-260`: lee `/proc/net/tcp` y `tcp6` enteros, que listan todos los sockets y no solo los que escuchan.
- **Reproducción (ejecutada, `p9.sh`, modo `record`):** 3 ms sin conexiones, 15 ms con 5 000 conexiones locales (10 002 líneas) y 51 ms con 20 000 (40 002 líneas).
- **Impacto:** en un proxy o servidor con decenas de miles de conexiones, la corrida supera varias veces el objetivo de 30 ms, cada 2 min.
- **Arreglo sugerido:** aceptarlo y documentarlo, o usar `ss -ltnH` y `ss -lunH` (dos procesos, costo fijo) cuando `/proc/net/tcp` supere un tamaño dado.

### F12 — Bajo · error · Con Docker instalado por snap, el cron no resuelve los nombres

- **Evidencia:** `recorder.sh:3` (`PATH` fijo sin `/snap/bin`), `:62-63` (sin `docker` no se escribe `names`) y `:197` (usa los primeros 12 caracteres del id).
- **Reproducción:** no ejecutada, es razonamiento sobre el código. El collector corre con el `PATH` del shell de login y sí ve `docker`.
- **Impacto:** las series de contenedores quedan por id y no por nombre: cada despliegue crea series nuevas (agrava F7) y se pierde la continuidad entre recreaciones.
- **Arreglo sugerido:** agregar `/snap/bin` al `PATH`.

### F13 — Bajo · error · Contenedores con la red del host: el tráfico suma todas las interfaces del servidor

- **Evidencia:** `recorder.sh:185-194`: suma todas las interfaces menos `lo` del espacio de red del primer PID.
- **Reproducción:** no ejecutada (el contenedor de prueba no tiene Docker).
- **Impacto:** un contenedor con `network_mode: host` registra como propio el tráfico de `eth0`, `docker0`, los puentes y cada `veth`, contado varias veces.
- **Arreglo sugerido:** si la lista de interfaces del PID coincide con la del host (`/proc/net/dev`), registrar `-` en `rx` y `tx`.

### F14 — Bajo · consumo en el servidor · `crontab -l` en cada poll del grabador deja una línea en el syslog

- **Evidencia:** `collector.sh:284`, dentro de la sección que corre cada 120 s en todos los niveles de interés (`Sources/OjitoCore/Monitoring/PollPlanner.swift:92`).
- **Reproducción:** no ejecutada. El `cron` de Debian y Ubuntu registra cada listado como `crontab[PID]: (usuario) LIST (usuario)`.
- **Impacto:** hasta 720 líneas por día en el journal y en `/var/log/syslog` mientras Ojito está abierto. Poco volumen, pero ensucia el registro que el propio plan quiere cuidar.
- **Arreglo sugerido:** consultar el cron una vez por conexión, y de nuevo solo después de instalar o desinstalar.

### F15 — Bajo · fallo · El historial se apaga o falla sin avisar

- **Evidencia:** `HistoryStore.swift:352-366` (todo error que no es corrupción devuelve `nil` sin registro) y `:456-486` (un error al abrir, incluido un bloqueo o disco lleno pasajero, deja `disabled` hasta reiniciar la app). El archivo no usa `Logger`, y en `App/` el estado solo se consulta en `Store/MonitorStore.swift:464`.
- **Reproducción:** lectura de código, no ejecutada.
- **Impacto:** con la base corrupta, de versión futura, bloqueada al arrancar o con el disco de la Mac lleno, «Ampliar» dice «Todavía no hay historial guardado para este período» y nada indica que no se está guardando.
- **Arreglo sugerido:** un `Logger.error` al deshabilitar y un texto distinto en «Ampliar» cuando `status != .ready`.

## 3. Advertencias aceptadas con las que no coincido

- **L21, «el instalador solo valida la forma de la línea de `check`»:** no coincido con dejarla. Tiene la misma causa que F5: se activa antes de verificar. La comparación del hash en el servidor antes del `mv` (una línea) cierra las dos, y la sonda `p5.sh` muestra que el caso no es solo teórico.
- **L21, «un borrado con el candado tomado más de 5 s queda pendiente en memoria»:** coincido con aceptarla. Solo una nota: si la app se cierra antes del reintento, los datos del servidor quitado quedan en `history.sqlite` sin forma de borrarlos desde la UI. Un barrido de servidores que ya no están configurados al abrir lo cerraría.
- **L6, L7 y el resto de L21:** de acuerdo con la aceptación.

## 4. Revisado y sin problemas

- **B0:** todos los comandos remotos pasan por `SSHConnectionPool.run` (acciones, logs, operador, collector, instalador); la sonda de vida es la única sin tope, a propósito.
- **B0, shell:** el operador ya envolvía sus comandos en `sh -c`, así que correr bajo `/bin/sh` no cambia su comportamiento.
- **Comillas:** las tres variables de la sección `recorder` son enteros acotados y pasan por `ShellQuote`; los comandos del instalador son fijos.
- **SQL:** todos los valores van ligados; el único texto interpolado es el nombre de tabla, elegido entre dos constantes.
- **Permisos en la Mac:** carpeta 0700 y archivo 0600 con `O_NOFOLLOW` y verificación de dueño antes de abrir.
- **Hash vigente:** `recorder.sh` da `79413a0d…`, el instalado en smx_prod; el anterior (`9c47b7fa…`) está en `knownHashes`.
- **Parser:** `RecorderLine` rechaza versión desconocida, campos faltantes o sobrantes, negativos, saltos de línea y NUL. Los nombres llegan saneados desde el `awk`.
- **Series del grabador:** contadores que retroceden, cambio de `btime` e intervalos de más de 600 s no producen valores; unidades y escalas coinciden con las de H1.
- **Fuente única:** `source = 1` reemplaza a 0 y nunca al revés, también en la compactación.
- **Costo en la Mac (test `probeF`, 3 servidores × 106 series × 30 días, 6,9 M filas, 139 MB):** serie de 30 días 1,9 ms, de 1 año 0,4 ms, apertura tras 15 días cerrada 0,47 s.
- **Costo por poll:** `record()` con grabador reciente cuesta 8 µs (test `probeE`).
- **Demo:** no persiste, no pide la sección `recorder` y no ejecuta acciones del grabador.
- **Ajustes:** el comando mostrado es el que se ejecuta, «Cancelar» es la acción por defecto y sin estado conocido no se ofrece ninguna acción.
- **Bajada:** una sola a la vez por servidor; una línea que no parsea se saltea sin trabar el cursor.
- **Candado de `recorder.sh`:** se libera al salir y se recupera a los 5 min.
- **`recorder.sh` en modo `check`:** no escribe nada.

No cubierto: rendimiento de la UI (cantidad de franjas de huecos en Swift Charts con un año de datos), Instruments, comportamiento real de `journalctl` con cursor vencido o cortado por `timeout`, `cron` real y Docker real.
