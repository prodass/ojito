# RFb — Correcciones de la revisión de Fable: historial, bajada y aviso en la app

Origen: `docs/review/RF-fable.md` (hallazgos F6–F9, F14 y F15). Contexto: `docs/tasks/H1.md`, `docs/tasks/H3.md` (bajada en el collector), `docs/tasks/H5a.md`, `odd/tasks/historial-persistente.md` (S6). Rama base: `feat/historial-persistente`.

## Carpetas propias

- `Sources/OjitoCore/History/`
- `Sources/OjitoCore/Monitoring/`
- `Sources/OjitoCore/Resources/collector.sh`
- Tests de esas piezas: `Tests/OjitoCoreTests/History*.swift`, `Monitoring*.swift`, `RecorderMonitorTests.swift`, `TransportCollectorScriptTests.swift`, `ParsingCollectorParserTests.swift` (existentes y nuevos)
- `App/Ojito/Views/Detail/History/`, `App/Ojito/Store/MonitorStore.swift`
- `docs/tasks/H1.md`, `docs/tasks/H5a.md`

No tocar `recorder.sh`, `Sources/OjitoCore/Recorder/` ni sus tests: son de RFa, que corre en paralelo.

## Qué hacer

1. **F6.** `recordRecorder` borra o recorta los huecos `notMonitored` y `unreachable` que quedan cubiertos por los tramos que escribe. Con el escenario de Fable (cursor 24 h atrás, dos polls en tramos distintos, importación de 720 líneas) no queda ningún hueco sobre los tramos del grabador.
2. **F7.** El mantenimiento borra las series sin filas en `step` ni en `tenMinute`. Una serie con datos nunca se borra.
3. **F8.** La precarga de arranque filtra en SQL las métricas que usa (`MetricsHistory`) y `disk`, en lugar de leer todas las series del servidor.
4. **F9.** En `collector.sh`, el `awk` de la sección `recorder` corta al encontrar `max + 1` coincidencias. `R` pasa a significar «hay más» y Swift no usa su número (verificalo). Los reintentos por fallo no vuelven a pedir la sección `recorder`.
5. **F14.** `crontab -l` deja de correr en cada poll. El collector lo consulta solo cuando Swift lo pide (una variable nueva de la sección, entera y pasada por `ShellQuote`). Swift lo pide en la primera bajada de cada conexión y después de instalar, actualizar o desinstalar el grabador, y mientras tanto conserva el último valor conocido.
6. **F15.** Un `Logger.error` (sin datos sensibles) cuando el historial se deshabilita o falla una operación. «Ampliar» muestra un texto distinto cuando el almacén no está listo, por ejemplo «El historial no se está guardando en esta Mac», y no el de «Todavía no hay historial». Textos en español rioplatense.

Contratos: `MetricsSource` y los modelos de `Models/` no cambian. Si hace falta tocar alguno, frená y avisá en el reporte.

## Cómo

- TDD en Core: test rojo observado → verde → refactor. La UI no lleva tests unitarios. Hay sondas de referencia de Fable en `/private/tmp/claude-501/-Users-prodas-Documents-Simix-ojito/37330ae8-e6d2-43de-9370-e927959bb17d/scratchpad/fable-sondas/` (`FableProbeTests.swift` tiene los escenarios A, B y C).
- Rendimiento: un poll de un servidor redibuja solo lo de ese servidor. Nada de trabajo nuevo por poll.
- Al cerrar: `swift build`, `swift test` y `CONFIGURATION=Debug ./scripts/bundle.sh` en verde, sin warnings nuevos. No abras la app. Después del bundle, `lsregister -u build.noindex/Ojito.app` del worktree.
- Sin servidores ni SSH. Sin comentarios en el código. swift-testing.
- Commits chicos en la rama del worktree, conventional commits en español e imperativo, sin líneas de coautoría. Sin push ni merge.
- Los temporales van en `mktemp -d` fuera del repo. Reportá sus rutas y no las borres.

## Evidencia de cierre

Por hallazgo: el test que lo fija (rojo observado y verde), los commits y la salida resumida de `swift test` y del bundle.
