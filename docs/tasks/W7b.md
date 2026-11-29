# W7b — Tráfico de nginx, análisis de contenedores y logs

**Worktree:** `w7b-insights` · **Depende de:** W6 (tocan el mismo collector y parser) · **En paralelo con:** W7a
**Carpetas propias:** `Sources/OjitoCore/Resources/`, `Sources/OjitoCore/Parsing/`, `Sources/OjitoCore/Alerts/`, `Sources/OjitoCore/Monitoring/`, `Sources/OjitoCore/Live/` (logs), `Tests/OjitoCoreTests/` (Parsing*, Alerts*, Store*, Live*, Fixtures/), `App/Ojito/Views/Detail/Traffic/` y `App/Ojito/Views/Detail/Containers/` (nuevos)

## Contexto
Pedido del usuario: todo **ligero y performante**. Nada de esto corre con el Detalle cerrado; lo pesado se resume en el servidor y viajan pocos bytes. Los servicios del usuario son Spring Boot y similares: los logs le importan especialmente.

## Hacer
1. **Tráfico de nginx** (solo modo `full`): el collector lee las últimas líneas de `access.log` y las resume en el servidor con `awk` (sin mandar el log entero): pedidos por minuto, reparto 2xx/3xx/4xx/5xx, las 5 rutas y las 5 IPs más activas, bytes servidos. Sin nginx → sección vacía; sin permiso de lectura (suele requerir el grupo `adm`) → estado `sin permiso` que la UI explica. Alerta nueva: 5xx ≥ 5 % en 5 min. Sección «Tráfico» en el Detalle con gráfico de pedidos/min.
2. **Análisis de contenedores:** vista por contenedor con CPU y RAM (historial en memoria, solo mientras se ve), salud (`healthy`/`unhealthy`; `unhealthy` genera motivo de atención), reinicios (de W6), uptime, imagen y puertos.
3. **Logs** de contenedores (`docker logs`) y servicios (`journalctl -u`): seguimiento en vivo solo con la vista abierta (stream que se corta al cerrarla), filtro por nivel (ERROR/WARN/INFO), búsqueda, y stack traces de Java plegados en un bloque. Detectá el nivel con el formato por defecto de Spring Boot/Logback y caé a texto plano si no coincide. Búfer acotado (por ejemplo 2.000 líneas). Todo nombre interpolado pasa por `ShellQuote`.

## Contratos
Cambios aditivos en `Core/Models/` (sección de tráfico, salud y puertos de contenedor). Documentalos en el PR.

## No tocar
`DetailView.swift`: dejá las secciones como vistas independientes y anotá en el reporte la integración exacta; la hace el orquestador al mergear. W7a está tocando `Views/Terminal/` y `Transport/`.

## Criterios de aceptación
- [ ] Fixtures de `access.log` (formato `combined`) y de logs de Spring Boot sin datos reales (IPs de documentación)
- [ ] Tests del resumen de nginx, de la alerta de 5xx, de salud y del parseo de niveles y stack traces
- [ ] El stream de logs se cancela al cerrar la vista (test con fake)
- [ ] Con el Detalle cerrado, la CPU en reposo no cambia respecto de `main`
- [ ] Regla «Cero basura en la Mac» de `CLAUDE.md`
