# RFa — Correcciones de la revisión de Fable: grabador e instalador

Origen: `docs/review/RF-fable.md` (hallazgos F1–F5, F10–F13 y la advertencia de L21 sobre `check`). Contexto: `docs/tasks/H3.md`, `docs/grabador.md`, `odd/tasks/historial-persistente.md` (S6). Rama base: `feat/historial-persistente`.

## Carpetas propias

- `Sources/OjitoCore/Resources/recorder.sh`
- `Sources/OjitoCore/Recorder/`
- `Tests/OjitoCoreTests/Recorder*.swift` (existentes y nuevos)
- `docs/tasks/H3.md`, `docs/grabador.md`

No tocar `collector.sh`, `History/`, `Monitoring/` ni `App/`: son de RFb, que corre en paralelo.

## Qué hacer

1. **F1, eventos que no se pierden.** Contadores separados en el `awk` del journal. Las líneas de ingreso y cuentas (`Accepted`, `sudo`, `su`, `useradd`, `userdel`, `usermod`, `groupadd`, `groupdel`, `gpasswd`, `passwd`, `chpasswd`) se guardan siempre. Los fallos de `sshd` (`Failed`, `Invalid user`, etc.) y las líneas de prioridad `err` tienen topes propios, cada uno con su aviso `o` de desborde. El total por corrida queda acotado (≤ 300 líneas).
2. **F2, sin secretos.** De `sudo`, solo el usuario y el ejecutable (cortar en el primer espacio después de `COMMAND=`). Cada línea de evento se trunca a 300 caracteres. Las líneas de prioridad 0 a 3 se limitan al kernel y a systemd (`_PID=1`).
3. **F3, presupuestos separados.** 40 MB para `m-*` y 10 MB para `e-*`. Cuando una clase se pasa, se borran sus archivos más viejos (nunca el del día) hasta volver al presupuesto. Solo si el archivo del día excede su presupuesto, esa clase deja de escribir y se marca `full`. Un evento ruidoso nunca detiene las métricas.
4. **F4, integridad.** Guardar `%Y %Z %s` (mtime, ctime, tamaño) y avisar si cambia cualquiera. Sumar `~/.bashrc`, `~/.profile`, `~/.ssh/rc` y `~/.config/systemd/user`. Un `state` con el formato anterior se toma como línea base, sin eventos falsos al actualizar.
5. **F5 y L21, hash antes de activar.** El comando de instalar y actualizar compara el `sha256sum` de `recorder.sh.new` con el hash esperado **en el servidor y antes del `mv`**. Si no coincide, borra el `.new` y sale con un código propio, sin tocar el cron. El hash es un literal hexadecimal de 64 caracteres que Swift valida antes de interpolarlo. El comando mostrado en la confirmación sigue siendo exactamente el que se ejecuta.
6. **F10.** `state.new` se promueve solo si no está vacío y el `awk` terminó con 0; si no, la corrida cuenta como fallida.
7. **F11.** Se acepta y se documenta en `docs/grabador.md`, con los números de Fable.
8. **F12.** Sumar `/snap/bin` al `PATH`.
9. **F13.** Si las interfaces de `/proc/<pid>/net/dev` son las mismas que las de `/proc/net/dev`, registrar `-` en `rx` y `tx`. Verificar que el parser acepte `-`; si no, ajustarlo sin cambiar la versión del formato.
10. **Hash.** Actualizar el hash vigente en `RecorderScript` y sumar `79413a0d…` (el instalado en smx_prod) a `knownHashes`, para que Ajustes ofrezca «Actualizar».

El formato v1 de la línea de métricas no cambia. Actualizá `docs/tasks/H3.md` y `docs/grabador.md` donde cambie el comportamiento.

## Cómo

- TDD: test rojo observado → verde → refactor. Las pruebas de shell real siguen el estilo de `RecorderInstallerShellTests.swift`. Hay sondas de referencia de Fable en `/private/tmp/claude-501/-Users-prodas-Documents-Simix-ojito/37330ae8-e6d2-43de-9370-e927959bb17d/scratchpad/fable-sondas/` (solo lectura).
- Al cerrar: `swift build` y `swift test` en verde, sin warnings nuevos.
- Sin servidores: no hay SSH ni instalación. Sin comentarios en el código. swift-testing. `ShellQuote` para todo lo interpolado.
- Commits chicos en la rama del worktree, conventional commits en español e imperativo, sin líneas de coautoría. Sin push ni merge.
- Los temporales van en `mktemp -d` fuera del repo. Reportá sus rutas y no las borres.

## Evidencia de cierre

Por hallazgo: el test que lo fija (rojo observado y verde), los commits, la salida resumida de `swift test` y el hash nuevo.
