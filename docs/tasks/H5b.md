# H5b — Grabador en Ajustes → Servidores

**Worktree:** `h5-grabador` (desde `feat/historial-persistente`) · **Depende de:** H3 (integrado)
**Carpetas propias:** `App/Ojito/Views/Settings/`, `App/Ojito/Store/MonitorStore.swift` (solo lo que pide el paso 2), archivos nuevos en `App/Ojito/Views/Settings/` o `App/Ojito/Views/Components/`.
**Especificación de la feature:** `odd/tasks/historial-persistente.md` (S3, S4). **Plan:** `docs/planes/plan-03-historial-persistente.md` § 3 («Instalación y ciclo de vida») y § 10. **API:** `docs/tasks/H3.md` pasos 7 y 8. **Diseño:** `docs/DESIGN.md`. **Riesgo:** 5 indirecto: la UI dispara una instalación en un servidor real; nunca sin confirmación explícita.

## Contexto

H3 dejó en Core `RecorderStatus` por servidor (`ServerMonitor.recorderStatuses`: `absent`, `installed`, `outdated`, `modified`, `cronMissing`, `full`, `stale`) y `RecorderInstaller` (`plan(for:)` → `Plan` con `command`, `stdin`, `summary`, `rollback`, `timeout`; `execute(_:on:)` valida hash y `check`). Falta la UI.

## Hacer

1. En cada servidor de Ajustes → Servidores, una fila «Grabador» con su estado en español rioplatense: «No instalado», «Instalado · último dato hace N min · X MB», «Hay una versión nueva», «Modificado por fuera de Ojito» (en rojo, con ícono de alerta), «Falta la línea de cron», «Lleno (50 MB)», «Sin datos nuevos hace más de 10 min». Sin servidor conectado o con la demo: «Sin conexión» y botones deshabilitados.
2. `MonitorStore` expone el estado por servidor y una acción `async` que arma el plan y lo ejecuta con el pool del monitor vivo. Con la demo, nunca ejecuta nada.
3. Botones según el estado: «Instalar» (`absent`), «Actualizar» (`outdated`), «Reinstalar» (`modified`, `cronMissing`), «Desinstalar» (cualquier estado instalado). **Cada acción abre una confirmación** que muestra, sin truncar y en fuente monoespaciada con scroll y «Copiar», el `command` exacto, una línea sobre el `stdin` («y el script del grabador, N KB, por la entrada estándar»), el `summary` y el `rollback`; botones «Cancelar» (por defecto) y el verbo de la acción. Desinstalar avisa que borra los datos del servidor.
4. Mientras corre: progreso en la fila y botones deshabilitados. Al terminar: el estado se refresca (pedí el poll de la sección `recorder` si hace falta). Errores con texto claro (código de salida 3: «la carpeta es un enlace simbólico», 4: «no se pudo leer el crontab, no se tocó nada», hash distinto o `check` inválido: «el script no quedó bien instalado»).
5. Al quitar un servidor con grabador instalado, la confirmación de borrado ofrece también desinstalar el grabador, que pasa por la misma confirmación del paso 3.

## Reglas

- Ninguna acción remota sin la confirmación del paso 3. Nada automático: un `modified` nunca se reinstala solo.
- UI solo con SwiftUI; `Theme` y `Theme.Motion`, respetando «Reducir movimiento». Textos en español rioplatense. Cero comentarios. Simple, sin capas nuevas. La UI no lleva tests unitarios.
- Verificá antes de cerrar: `swift build`, `swift test` y `CONFIGURATION=Debug ./scripts/bundle.sh` en verde, sin warnings nuevos; después revertí `Package.resolved` si cambió. **No abras la app** (comparte datos y Llavero con la estable). No te conectes a servidores ni instales nada.
- Commits chicos en la rama del worktree, conventional commits en español e imperativo, sin coautoría. Sin push.

## Criterios de aceptación

- [ ] Cada `RecorderStatus` tiene su texto y sus botones.
- [ ] Toda acción muestra el comando exacto de `Plan.command` antes de ejecutar, con «Cancelar» por defecto.
- [ ] Borrar un servidor ofrece desinstalar el grabador.
- [ ] La demo nunca ejecuta nada remoto.
- [ ] `swift build`, `swift test` y el bundle Debug en verde, sin warnings nuevos; `Package.resolved` sin cambios.
- [ ] Reporte: commits, archivos, decisiones fuera de esta especificación y rutas de temporales fuera del worktree.
