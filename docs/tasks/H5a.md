# H5a — «Ampliar» con 7 días, 30 días y 1 año

**Worktree:** `h5-periodos` (desde `feat/historial-persistente`) · **Depende de:** H1 · **En paralelo con:** H3 (toca `Views/Detail/DetailFacts.swift`, `EventList.swift`, `Summary/StatusCard.swift`, `MonitorStore.swift` en la inyección: no los edites salvo lo indicado abajo)
**Carpetas propias:** `App/Ojito/Views/Detail/History/`, `App/Ojito/Views/Detail/Summary/VitalSignsCard.swift`, `App/Ojito/Views/Detail/Summary/VitalHistory.swift`, `App/Ojito/Views/Support/MonitorStore+Views.swift`, y en `App/Ojito/Store/MonitorStore.swift` solo un método nuevo al final del tipo.
**Especificación de la feature:** `odd/tasks/historial-persistente.md` (S4). **Plan:** `docs/planes/plan-03-historial-persistente.md` § 4 y § 10. **Diseño:** `docs/DESIGN.md` (tokens, «Movimiento y rendimiento»). **Riesgo:** ninguno de la lista (UI de lectura).

## Contexto

H1 persiste el historial en `HistoryStore` (`Sources/OjitoCore/History/HistoryStore.swift`): `series(kind:server:subject:range:now:)` devuelve ≤ 300 puntos ya agrupados en SQL para `HistoryStore.Range` (`.days7`, `.days30`, `.year1`, en `HistorySeries.swift`), y `gaps(server:range:now:)` los huecos con motivo. Hoy «Ampliar» (`VitalSignsCard` → `HistoryExplorerSheet`) solo ofrece rangos de memoria (15 min a 24 h).

## Hacer

1. El explorador de «Ampliar» suma 7 días, 30 días y 1 año a los períodos que ya tiene, con el mismo control y estilo. Esos tres leen del almacén; los cortos siguen leyendo de la memoria como hoy.
2. `MonitorStore` expone un método `async` que consulta el `HistoryStore` del monitor vivo (series y huecos) y devuelve vacío con la demo o con el almacén deshabilitado. Sin otra cosa en ese archivo.
3. Gráfico de los períodos largos: promedio, el pico si el almacén lo devuelve, P95 y estadísticas como en los cortos, y **los huecos como franjas con su motivo** en el tooltip o la leyenda («Ojito cerrado o Mac dormida», «Servidor sin respuesta»; cualquier motivo que no conozcas: «Sin datos»). Fechas con día y hora según el período.
4. Sin datos persistidos todavía (o con la demo): estado vacío claro en español rioplatense («Todavía no hay historial guardado para este período»), sin gráfico vacío. Con el almacén deshabilitado en el monitor vivo (RF, F15): «El historial no se está guardando en esta Mac.»
5. Las consultas corren fuera del MainActor, solo al elegir el período o abrir la hoja, y se cancelan al cerrar; nada se consulta por poll.

## Reglas

- UI solo con SwiftUI y Swift Charts; animaciones con `Theme.Motion`, respetando «Reducir movimiento». Textos en español rioplatense. Cero comentarios en el código. Simple, sin capas nuevas.
- La UI no lleva tests unitarios. Si sumás lógica pura (por ejemplo, mapear huecos a franjas), que sea chica.
- Verificá antes de cerrar: `swift build`, `swift test` y `CONFIGURATION=Debug ./scripts/bundle.sh` en verde sin warnings nuevos (deja todo en `build.noindex/` del worktree). Después del bundle, revertí `Package.resolved` si cambió. **No abras la app** (comparte datos con la estable). No instales nada ni te conectes a servidores.
- Commits chicos en la rama del worktree, conventional commits en español e imperativo, sin coautoría. Sin push.

## Criterios de aceptación

- [ ] Los tres períodos nuevos aparecen en «Ampliar» y muestran datos del almacén con huecos marcados; los cortos no cambian.
- [ ] Estado vacío con la demo y sin datos.
- [ ] Ninguna consulta al almacén por poll ni en el MainActor.
- [ ] `swift build`, `swift test` y el bundle Debug en verde, sin warnings nuevos; `Package.resolved` sin cambios.
- [ ] Reporte: commits, archivos tocados, decisiones fuera de esta especificación, y rutas de cualquier temporal fuera del worktree.
