# IA4 — Agente como en la terminal: chat que ejecuta y modo sin preguntar

**Depende de:** IA3, I3 (en `main`) · **Modelo:** opus
**Carpetas propias:** `Sources/OjitoCore/Agents/` y sus tests, `App/Ojito/Store/AgentStore.swift`, `App/Ojito/Views/Agent/`, `App/Ojito/Views/Terminal/` (solo el panel del agente), `App/Ojito/Views/Settings/AgentSettings.swift`.

## Contexto
Pedido del usuario: «Podemos sacar las preguntas? Aumentar el limite, y manda directo. Estaria bueno que pregunte pero haya un tilde que lo saque. La idea es poder usar claude al igual que en la terminal.»
Hoy el chat de la pestaña Agente usa el analista (`runner.analyze`): solo lee y propone cards. Ejecutar comandos solo pasa por «Investigar» (operador), con una hoja de aprobación por pedido.

## Hacer
1. **El chat ejecuta.** Las preguntas del chat corren en modo operador (las mismas herramientas MCP, el mismo socket, el mismo filtro de privacidad), manteniendo la conversación corta de IA3. La respuesta final se muestra igual que hoy; los comandos que el agente ejecutó aparecen como pasos en la conversación.
2. **Tilde «Ejecutar comandos sin preguntar»**, por servidor, apagado por defecto, persistido en `AgentPreferences` (decodificación tolerante para preferencias viejas). Está en Ajustes → Agente y como interruptor en el panel. Al activarlo, una confirmación explica que los comandos corren sin revisión y que la limpieza tapa host, IP y usuario pero no otros secretos (por ejemplo, el contenido de un `.env`). Con el tilde activo, los pedidos de `run_command` y de logs se aprueban solos: se siguen anotando en el registro de aprobados y en los pasos, con el mismo pedido exacto y una sola ejecución. Sin el tilde, todo sigue como hoy.
3. **Pasos en vivo.** Cada comando ejecutado (aprobado a mano o solo) aparece en la conversación apenas termina, con su salida recortada, no recién al final de la corrida.
4. **Detener.** Un botón «Detener» visible mientras corre corta la corrida al instante y conserva los pasos ya ejecutados (camino de I3).
5. **Límites del operador:** 2 min por comando, 128 KB de salida por comando, 40 turnos y 30 min por corrida. Actualizá la descripción de `run_command` que ve el agente y el aviso de recorte.
6. **El analista no cambia:** el Resumen del Detalle sigue con `analyze`, solo lectura, con sus límites actuales.

## Reglas
- No cambies `Models/`. Nada de contexto, comandos ni salidas en logs. Sin dependencias nuevas.
- TDD en Core: auto-aprobación (con el tilde se aprueba sin preguntar y queda en el registro y en los pasos; sin el tilde pregunta; un pedido no aprobado nunca se ejecuta; `mcp__ojito__approve` sigue denegado siempre), nuevos límites, pasos en vivo y preferencias viejas sin el campo nuevo. **Sin corridas reales de `claude`** ni conexiones a servidores.
- UI con `Theme`, `Theme.Motion` y «Reducir movimiento». Textos en español rioplatense. Código sin comentarios. Commits chicos en español, sin líneas de coautoría.

## Criterios de aceptación
- [ ] Tests de los puntos 1 a 5
- [ ] `swift build`, `swift test` y `CONFIGURATION=Debug ./scripts/bundle.sh` en verde, sin warnings nuevos
- [ ] Regla «Cero basura en la Mac» de `CLAUDE.md`. No lances la app. Desregistrá de LaunchServices cualquier Ojito.app de tu worktree. Para borrar, solo rutas absolutas literales
