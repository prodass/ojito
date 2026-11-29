# IA3 — Panel Agente en la terminal

**Worktree:** `ia3-panel` · **Depende de:** IA2, T2 (en `main`) · **Modelo:** sonnet
**Carpetas propias:** `App/Ojito/Views/Terminal/` (panel lateral y conexión), `App/Ojito/Views/Agent/`, `App/Ojito/Store/AgentStore.swift`, `Sources/OjitoCore/Agents/` y sus tests (solo si hace falta).

## Contexto
Plan 02 § 4 «En la terminal». T2 dejó el panel lateral del modo inmersivo con `SidePanelTab` listo para una segunda pestaña. IA1/IA2 dejaron `AgentStore`, `AgentRunner`, el modo operador con aprobación y las cards de respuesta. Reusá todo eso: no dupliques el lanzamiento, la aprobación ni el filtro de privacidad.

## Hacer
1. Pestaña **«Agente»** en el panel lateral, junto a «Estadísticas». Campo para preguntar y la respuesta del agente sobre ese servidor, con el mismo opt-in por servidor y el mismo aviso de datos que el Resumen (si no está habilitado, lleva a Ajustes).
2. **Conversación corta:** las preguntas siguientes de la misma sesión de panel mandan el contexto más las preguntas y respuestas anteriores (acotado, por ejemplo a las últimas 6). Corre solo cuando el usuario manda; nada automático.
3. **Salida de la terminal, opt-in:** un interruptor «Incluir la salida reciente de la terminal», apagado por defecto y sin recordarse entre sesiones, que agrega las últimas ~200 líneas del scrollback pasadas por el mismo filtro de privacidad. El aviso de datos muestra ese texto antes de enviarlo.
4. **Comandos propuestos como cards** con dos acciones:
   - «Insertar en la terminal», la acción por defecto: escribe el comando en el PTY **sin Enter**. Antes de escribir, sacá saltos de línea, retornos y cualquier carácter de control o invisible/bidi, para que nunca se ejecute solo; si el comando tenía alguno, avisalo en la card.
   - «Ejecutar con aprobación», por el camino de IA2 (hoja de aprobación, salida en la card).
   Pedile al agente los comandos en el JSON de respuesta (un campo opcional por hallazgo); si no vienen, no hay cards de comando.
5. UI con `Theme`, `Theme.Motion` y «Reducir movimiento». Textos en español rioplatense. Un poll no redibuja la conversación ni la terminal. En demo (`--mock`) funciona con los datos de demo e «Insertar» no tiene terminal: deshabilitado con explicación.

## Reglas
- No cambies `Models/` ni `Sources/`. Nada de contexto, scrollback, comandos ni respuestas en logs. Sin dependencias nuevas.
- Tests en Core para lo que sea lógica (saneo del comando a insertar, armado del historial acotado, filtro del scrollback), sin correr `claude`. **Sin corridas reales de `claude`** en esta tarea.
- Código sin comentarios. Commits chicos en español.

## Criterios de aceptación
- [ ] Tests de saneo (saltos de línea, control, bidi), historial acotado y scrollback filtrado
- [ ] `swift build`, `swift test` y `CONFIGURATION=Debug ./scripts/bundle.sh` en verde, sin warnings nuevos
- [ ] Regla «Cero basura en la Mac» de `CLAUDE.md`. No lances la app. Desregistrá de LaunchServices cualquier Ojito.app de tu worktree. Para borrar, solo rutas absolutas literales (nada de `rm` con variables)
