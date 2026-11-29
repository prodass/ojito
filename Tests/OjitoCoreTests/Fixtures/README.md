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
