# M0 — Medición base en un servidor real

**Fecha:** 2026-11-29 · **Plan:** `docs/planes/plan-02-rendimiento-ui-terminal-agentes.md`
**Servidor:** Ubuntu, kernel 6.8, 2 vCPU, Docker con 30 contenedores corriendo.
**Alcance:** solo lectura, autorizada por el usuario. Se tomaron tiempos con `time` y se leyó el CPU de `dockerd` en `/proc/<pid>/stat` antes y después de cada llamada.

## Resultado

- **`docker ps` es lo más caro, no `docker stats`.**
  - Con `--format '{{json .}}'` cuesta ~200 ms de CPU de `dockerd` y ~360 ms de latencia por llamada.
  - El motivo: `{{json .}}` incluye el campo `Size`, y eso obliga a Docker a calcular el tamaño de cada contenedor.
  - Con campos explícitos baja a ~135 ms de CPU y ~250 ms de latencia (−30 %).
- **Hoy, con el servidor abierto en el Detalle:** 30 `docker ps` por minuto ≈ **6 s de CPU de `dockerd` por minuto**, un 10 % de un core solo para listar contenedores.
- **`docker stats --no-stream`** cuesta poco CPU (~85 ms), pero tarda **2,26 s** en responder, porque espera dos muestras.
- **Leer los cgroups de los 30 contenedores** tarda 87 ms con un proceso por archivo. Con un solo `awk` sería menos.
- `docker inspect` de 30 contenedores: 74 ms y ~15 ms de CPU de `dockerd`. Es barato.
- `/proc`, `df`, `systemctl` y `ps`: menos de 30 ms cada uno. Despreciables.

## cgroups

- cgroup v2 (`cgroup2fs`) con el driver `systemd`.
- Rutas: `/sys/fs/cgroup/system.slice/docker-<id-largo>.scope/`.
- `cpu.stat`, `memory.current` y `memory.stat` tienen permisos `-r--r--r--`. Se leen sin root y sin pertenecer al grupo `docker`.
- `memory.stat` trae `inactive_file`, así que la RAM se puede calcular igual que Docker: `memory.current − inactive_file`.

## Ajustes al plan

1. **`docker ps` sin `Size`.** Template JSON armado campo por campo (`{"ID":{{json .ID}},"Names":{{json .Names}},…}`): el parser no cambia y `dockerd` hace un 30 % menos de trabajo. Va en M1.
2. **Stats por cgroup leyendo todo con un solo `awk`,** no con un `cat` por archivo. Va en M2.
3. Las cadencias acordadas quedan como están. Con el servidor abierto, `docker ps` pasa de 30 a 6 llamadas por minuto: de ~6 s a ~0,8 s de CPU de `dockerd` por minuto.
