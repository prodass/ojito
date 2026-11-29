# RFc — Única tanda de correcciones del rechequeo de Fable

Origen: `docs/review/RF-fable-rechequeo.md` (VRF sobre `3b8de43`). Contexto: `docs/tasks/RFa.md`, `docs/tasks/RFb.md`, `docs/tasks/H3.md`, `docs/grabador.md`, `odd/tasks/historial-persistente.md` (S6, L23–L26). Rama base: `feat/historial-persistente`.

Es la única tanda de correcciones permitida. Después viene un rechequeo limitado a estos puntos.

## Carpetas propias

- `Sources/OjitoCore/Resources/recorder.sh`
- `Sources/OjitoCore/Recorder/`, `Sources/OjitoCore/Monitoring/`
- `App/Ojito/Views/Settings/RecorderSettings.swift`
- Sus tests en `Tests/OjitoCoreTests/` (existentes y nuevos)
- `docs/tasks/H3.md`, `docs/grabador.md`

## Qué corregir

1. **R1, medio.** Tras un día de eventos al tope, el cambio de día borra todo el historial de eventos (`recorder.sh:148-160`, `:321-322`, `:445-451`). Rotar (comprimir los días anteriores) antes de medir los presupuestos, y que el archivo más nuevo de cada clase anterior a hoy nunca se borre por presupuesto. Fijalo con el escenario de `n3.sh`: un día de ruido al máximo de los topes y después el cambio de día, y el día del ruido tiene que sobrevivir comprimido.
2. **Resto de F1, medio.** `recorder.sh:418` clasifica buscando `Accepted ` en toda la línea, y un nombre de usuario inválido con ese texto entra en la clase protegida. Clasificar por la primera palabra del mensaje (`Accepted`, `Failed`, `Invalid`…), no por la línea entera. Escenario de `n1.sh`: 230 `Invalid user Accepted publickey for root from 203.0.113.N port P` y después un ingreso real, que tiene que quedar guardado, sin ninguna línea falsa en la clase `auth`.
3. **Resto de F2, bajo.** Descartar las líneas de `sudo` que contengan `(command continued)`.
4. **Resto de F9, bajo.** Cuando un poll que incluía `recorder` falla, la sección se marca como hecha para que los reintentos no la vuelvan a pedir (`ServerMonitor.swift:459`, `PollPlanner`). Escenario `probeG`: poll a los 120 s con `recorder`, `resetConnection()`, reintentos a los 122 s y 124 s sin `recorder`.
5. **R2, bajo.** Cuando el estado es `.stale`, olvidar el valor del cron en caché para que el poll siguiente lo vuelva a consultar, y así aparezca «Falta la línea de cron» con «Reinstalar» si alguien la borró a mano.
6. **Menores.**
   - `RecorderSettings.swift:56-61`: un mensaje propio para el código 6 del instalador, por ejemplo «El script llegó incompleto o alterado; no se activó.».
   - `docs/grabador.md:31`: quitar o corregir la frase «en los servidores actuales el costo es del orden de 3 ms», que no sale de las mediciones.

Si cambia `recorder.sh`, actualizá su hash en `RecorderScript` y sumá a `knownHashes` el hash vigente hoy (`382f4920…`) además de `79413a0d…`.

## Cómo

- TDD con el rojo observado. Shell real en el estilo de `RecorderScriptShellTests.swift`. Hay sondas de referencia en `/private/tmp/claude-501/-Users-prodas-Documents-Simix-ojito/37330ae8-e6d2-43de-9370-e927959bb17d/scratchpad/fable-sondas/`. `n1.sh`, `n3.sh` y `probeG` se describen en el reporte del rechequeo; reconstruílos como tests.
- Al cerrar: `swift build`, `swift test` y `CONFIGURATION=Debug ./scripts/bundle.sh` en verde, sin warnings nuevos. Después, `lsregister -u` del `.app` del worktree y revertir `Package.resolved` si el bundle lo cambió. No abras la app.
- Sin SSH ni servidores. Sin comentarios en el código. swift-testing. `ShellQuote`.
- Commits chicos, conventional commits en español e imperativo, sin líneas de coautoría. Sin push ni merge.
- Los temporales van en `mktemp -d` fuera del repo. Reportá sus rutas y no las borres.

## Evidencia de cierre

Por punto: el test (rojo y verde) y los commits; la salida resumida de `swift test` y del bundle; el hash nuevo.
