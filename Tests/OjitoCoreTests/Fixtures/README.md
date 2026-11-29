Salidas de `collector.sh` por distro. Sin IPs ni hostnames reales.

Se generaron con contenedores Docker locales (no hay servidores de prueba):

| Fixture | Cómo |
|---|---|
| `ubuntu2404-full.txt` | `ubuntu:24.04` con systemd como PID 1, CLI de Docker apuntando a un `docker:dind` aislado con 4 contenedores de ejemplo y una unidad `backup-job.service` fallida. Modo `full`. |
| `debian12-light.txt` | `debian:12` con systemd como PID 1, sin Docker. Modo `light`. |
| `alpine-nodocker.txt` | `alpine:3.20` sin systemd ni Docker (busybox `df`, sin `-B1` ni `-x`). |
| `ubuntu-docker-sin-permiso.txt` | El mismo Ubuntu, como usuario sin permiso sobre el socket de Docker. |
| `debian12-procesos-full.txt` | `debian:bookworm-slim` con `procps` instalado y un `yes` ocupando la CPU, sin Docker. Modo `full` (sección `PROCESSES`). |
| `alpine-busybox-full.txt` | `alpine:3.20` en modo `full`: el `ps` de busybox no admite `-o … --sort`, así que `PROCESSES` queda vacía. |

Se quitó la línea del bind mount de `collector.sh` en la sección `DF`. La sección `DOCKERRESTARTS` todavía no tiene fixture real (hace falta Docker dentro del contenedor); su formato (`<Id completo> <RestartCount>`) se verificó con `docker inspect` y se cubre con texto armado en los tests.

Limitación: dentro de un contenedor la raíz es `overlay` (se excluye) y aparecen bind mounts de archivos (`/etc/hosts`) e interfaces de túnel del kernel de Docker Desktop. Conviene reemplazarlos por salidas de un VPS real cuando haya uno.

### Tráfico y logs (W7b)

| Fixture | Cómo |
|---|---|
| `nginx-access-combined.log` | `access.log` armado a mano en formato `combined`, con IPs de documentación: rutas con query string, un pedido malformado (`"-"`), 5xx, un usuario autenticado y un user agent con comillas escapadas. |
| `ubuntu-nginx-full.txt` | `ubuntu2404-full.txt` más la sección `NGINX` que produce `collector.sh` sobre el log anterior. Se generó con el `sh` y el `awk` de busybox (`nginx:1.27-alpine`, `--rm`) y da la misma salida que el `awk` de macOS. |
| `spring-boot.log` | Líneas con el formato por defecto de Spring Boot 3, un Logback propio con colores ANSI y MDC (formato real del usuario, anonimizado), un stack trace con `Caused by` y una línea sin nivel. |

El caso `denied` se verificó en el mismo contenedor con un `access.log` `640` leído como `nobody`. `DOCKERRESTARTS` ahora es `<Id completo> <RestartCount> <State.StartedAt>`; el parser acepta también el formato viejo de dos campos.

### Secciones (M1)

| Fixture | Cómo |
|---|---|
| `ubuntu-secciones-core-docker.txt` | Salida de `OJITO_SECTIONS=core,docker,stats,restarts`: las secciones de `/proc` de `ubuntu2404-full.txt`, `docker ps` con el template campo por campo (sin `Size`), `docker stats` y `docker inspect` de reinicios. Armada a partir de las salidas reales anteriores. |

Los tests de cada sección sola recortan los fixtures completos dejando solo los marcadores de esa sección.

### cgroups (M2)

| Fixture | Cómo |
|---|---|
| `cgroups/systemd/` | Árbol de cgroup v2 con el driver `systemd` (`system.slice/docker-<id>.scope/`), recortado a `cpu.stat`, `memory.current`, `memory.stat` y `memory.max` de los dos contenedores que corren en `ubuntu-secciones-core-docker.txt`. Valores armados con el formato del kernel; `memory.max` vale `max` (sin límite) o bytes. |
| `cgroups/cgroupfs/` | Los mismos archivos con el driver `cgroupfs` (`docker/<id>/`). |
| `cgroups/v1/` | Un árbol de cgroup v1 (`memory/` y `cpuacct/` por controlador): el collector no lo lee y cae a `docker stats`. |
| `ubuntu-cgroups-docker.txt` | Salida de `OJITO_SECTIONS=docker,stats` con `OJITO_CGROUP_ROOT` apuntando a `cgroups/systemd/` y el `docker ps` de `ubuntu-secciones-core-docker.txt`. La línea `U` (uptime del servidor) se agregó a mano porque macOS no tiene `/proc/uptime`. |

`OJITO_CGROUP_ROOT` solo existe para los tests; en el servidor vale `/sys/fs/cgroup`.

### Procesos (M4)

| Fixture | Cómo |
|---|---|
| `proc/` | Raíz de `/proc` armada con el formato del kernel: `stat` (línea `cpu` con total 10000), `meminfo` (`MemTotal` 2048000 kB) y `<pid>/stat` de `systemd`, `node` y un proceso cuyo `comm` tiene espacios y paréntesis (`my (app) x`). `99/stat` está cortado y `self/stat` no es un PID: el collector descarta los dos. |

`OJITO_PROC_ROOT` solo existe para los tests; en el servidor vale `/proc`. Con esa raíz, el collector da la misma salida con el `awk` de macOS, `mawk` 1.3.4 (`debian:bookworm-slim`) y el de busybox (`nginx:1.27-alpine`).
