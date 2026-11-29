# IA2 — MCP de Ojito y operador con aprobación por comando

**Worktree:** `ia2-operador` · **Depende de:** IA1, T1 (en `main`) · **Modelo:** opus · **Riesgo:** 2 seguridad (lleva verificador independiente)
**Carpetas propias:** `Sources/OjitoCore/Agents/`, sus tests, `App/Ojito/Views/Agent/`, `App/Ojito/Store/AgentStore.swift`, `App/Ojito/Views/Detail/Summary/`, `App/Ojito/Views/Settings/AgentSettings*`. Cambio mínimo permitido en `App/Ojito/Views/DashboardView.swift` para colgar la hoja de aprobación.

## Contexto
Plan 02 § 4 «Fase 2, operador» y «Por qué MCP», **`docs/review/IA0-spike.md` § 3** (forma exacta del pedido y la respuesta de `--permission-prompt-tool`) y el código de IA1 en `Core/Agents/` (`AgentCommand`, `AgentRunner`, falla cerrado del `init`, `AgentContext`). Reusá todo eso; no dupliques el lanzamiento ni el parser.

## Hacer
1. **Servidor MCP dentro de la app** (Core, `actor`, TDD): JSON-RPC de MCP mínimo (`initialize`, `tools/list`, `tools/call`) sobre un **socket Unix** creado por corrida en el directorio del agente (0700), archivo 0600, borrado al terminar la corrida. Aceptá solo conexiones del mismo uid (`getpeereid`) y una sola conexión por corrida.
2. **Puente stdio↔socket:** usá `/usr/bin/nc -U <socket>` como `command` del `--mcp-config` si un test local de ida y vuelta lo confirma (sin correr `claude`). Solo si `nc` no sirve, un helper `ojito-mcp` mínimo; en ese caso explicá por qué en el reporte.
3. **Herramientas**, todas atadas al servidor de la corrida (sin parámetro de servidor):
   - Lectura sin aprobación (`--allowedTools`): `get_snapshot`, `get_history` (resumen, mismo filtro de privacidad que `AgentContext`).
   - Con aprobación: `container_logs`, `service_logs` (logs solo si el usuario lo permite, líneas acotadas) y `run_command`.
   - `approve` es la `--permission-prompt-tool` (`mcp__ojito__approve`), no visible para el modelo.
4. **Aprobación:** cada pedido muestra una hoja con el servidor, la herramienta y el **comando o pedido exacto**, con «Permitir una vez» y «Denegar» (sin «permitir siempre»). Sin respuesta en 5 min se deniega. Defensa en profundidad: `run_command` solo ejecuta un comando idéntico a uno aprobado y no consumido; cualquier otro se rechaza.
5. **Ejecución:** por la conexión SSH de Ojito (`SSHConnectionPool.run`), timeout 30 s, salida acotada a 64 KB. Nombres de contenedor o servicio por `ShellQuote` (reusá `SSHActions`/helpers existentes para logs). El agente nunca ve credenciales ni tiene shell local.
6. **Lanzamiento del operador:** mismo comando aislado de IA1 más `--mcp-config` + `--strict-mcp-config` + `--permission-prompt-tool mcp__ojito__approve` + `--max-turns 12`. Falla cerrado si el `init` trae herramientas fuera de `mcp__ojito__*`, otro servidor MCP o `permissionMode != "default"`.
7. **UI:** en el Resumen, junto a «Analizar», «Investigar» (modo operador), con el mismo opt-in por servidor de IA1 y el mismo aviso de datos (actualizado para decir que puede pedir logs y comandos con aprobación). La respuesta lista los comandos ejecutados con su salida recortada. En demo (`--mock`), las herramientas responden con datos de demo y `run_command` devuelve un texto fijo sin ejecutar nada.

8. **Correcciones del verificador de IA1** (valen para analista y operador):
   - Escribir el contexto por stdin (`--input-format stream-json`) **recién después** de un `system/init` válido; si el CLI no emite el init antes de leer stdin, documentalo en el reporte y dejá el orden actual.
   - Ignorar SIGPIPE al escribir en el proceso, para que la app no se caiga si el CLI termina antes.
   - Si la ruta de `claude` elegida en Ajustes no es válida, avisarlo en la pestaña Agente en vez de caer en silencio a la detección automática.
   - Redacción de `AgentContext`: reemplazar el host solo como palabra completa (un host corto como `api` no debe romper `api-prod`), y ocultar también el usuario SSH e IPv6.

## Reglas
- No cambies `Models/` ni `Sources/`. Nada de contexto, comandos, salidas ni respuestas en logs. Sin dependencias nuevas.
- No ejecutes `claude` en tests. **Como máximo 1 corrida real** con datos de demo, cwd temporal fuera del repo y limpieza de lo que cree, como en IA0. No toques servidores reales.
- Código sin comentarios. Commits chicos en español.

## Criterios de aceptación
- [ ] Tests: socket 0600 y borrado, rechazo de otro uid o segunda conexión, protocolo MCP, aprobación (permitir, denegar, timeout), `run_command` sin aprobación previa rechazado, salida acotada, falla cerrado del `init` del operador
- [ ] `swift build`, `swift test` y `CONFIGURATION=Debug ./scripts/bundle.sh` en verde, sin warnings nuevos
- [ ] Regla «Cero basura en la Mac» de `CLAUDE.md`. No lances la app. Desregistrá de LaunchServices cualquier Ojito.app de tu worktree
