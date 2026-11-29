Salidas de `collector.sh` por distro. Sin IPs ni hostnames reales.

Se generaron con contenedores Docker locales (no hay servidores de prueba):

| Fixture | Cómo |
|---|---|
| `ubuntu2404-full.txt` | `ubuntu:24.04` con systemd como PID 1, CLI de Docker apuntando a un `docker:dind` aislado con 4 contenedores de ejemplo y una unidad `backup-job.service` fallida. Modo `full`. |
| `debian12-light.txt` | `debian:12` con systemd como PID 1, sin Docker. Modo `light`. |
| `alpine-nodocker.txt` | `alpine:3.20` sin systemd ni Docker (busybox `df`, sin `-B1` ni `-x`). |
| `ubuntu-docker-sin-permiso.txt` | El mismo Ubuntu, como usuario sin permiso sobre el socket de Docker. |

Limitación: dentro de un contenedor la raíz es `overlay` (se excluye) y aparecen bind mounts de archivos (`/etc/hosts`) e interfaces de túnel del kernel de Docker Desktop. Conviene reemplazarlos por salidas de un VPS real cuando haya uno.
