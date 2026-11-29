# IA0 — Spike: CLI headless y transporte MCP

Claude Code 2.1.332, 2026-11-29. 3 corridas de `claude` (límite 4), cwd vacío en `mktemp -d`, entorno limpio con `env -i HOME USER LOGNAME PATH=/usr/bin:/bin:/usr/sbin:/sbin LANG` (simula una app de GUI y descarta `CLAUDECODE`/`CLAUDE_CODE_*` de la sesión padre). Temporales borrados.

## 1. Binario
- `which claude` → `~/.local/bin/claude`, symlink a `~/.local/share/claude/versions/2.1.332` (instalador nativo; el destino cambia con cada versión, resolver el symlink en cada arranque, no cachear la ruta real).
- No existen `/opt/homebrew/bin/claude`, `/usr/local/bin/claude` ni `~/.claude/local/claude`.
- Candidatas en orden para la app: `~/.local/bin/claude`, `/opt/homebrew/bin/claude`, `/usr/local/bin/claude`, `~/.claude/local/claude`; primera ejecutable gana. Con `PATH=/usr/bin:/bin` la ruta absoluta funciona: la autenticación por suscripción no depende del PATH.

## 2. Analista (fase 1)
**Hallazgo crítico:** `--tools ""` solo quita las herramientas *built-in*. La corrida 1 con los flags de la tarea heredó todo lo del usuario: conectores de claude.ai y MCP de plugins (≈200 herramientas), hooks `SessionStart`/`UserPromptSubmit`/`Stop`, skills, `permissionMode: "bypassPermissions"` de los ajustes del usuario, modelo opus y 251 k tokens de contexto (`total_cost_usd` 2,01 para un «hola»). Inaceptable para privacidad y costo.

Comando recomendado (corrida 2, aislada: `tools: []`, `mcp_servers: []`, 0 skills, sin hooks, 616 tokens, 0,0025 USD):
```
claude -p --tools "" --output-format stream-json --input-format stream-json --verbose \
  --no-session-persistence --setting-sources "" --strict-mcp-config --disable-slash-commands \
  --permission-mode default --model sonnet --system-prompt "<prompt del analista>"
```
`--bare` no sirve: fuerza `ANTHROPIC_API_KEY` y no lee OAuth/Llavero (sin suscripción).

Eventos (una línea JSON cada uno; ignorar tipos desconocidos: aparecen `system/hook_*`, `system/informational`, `system/notification`, `rate_limit_event`):
```
{"type":"system","subtype":"init","apiKeySource":"none","model":"claude-sonnet-5-5","permissionMode":"default","tools":[],"mcp_servers":[],"session_id":"…"}
{"type":"assistant","message":{"content":[{"type":"text","text":"hola dos"}],"usage":{…}}}
{"type":"rate_limit_event","rate_limit_info":{"status":"allowed","rateLimitType":"five_hour","resetsAt":…}}
{"type":"result","subtype":"success","is_error":false,"result":"hola dos","api_error_status":null,
 "stop_reason":"end_turn","terminal_reason":"completed","num_turns":1,"total_cost_usd":0.0025,
 "usage":{"input_tokens":2,"output_tokens":6,"cache_creation_input_tokens":616,"cache_read_input_tokens":0},
 "permission_denials":[]}
```
- **Texto final:** `result.result`. **Error:** `result.is_error`, `result.subtype` (≠ `success`), `result.api_error_status`; más el exit code y stderr del proceso.
- **Costo/uso:** `result.total_cost_usd` (precio de lista; con suscripción es referencia, no cobro), `result.usage` y `result.modelUsage[modelo]`. Límite de la suscripción: `rate_limit_event.rate_limit_info.status`.
- **Suscripción:** `init.apiKeySource == "none"` confirma que no usa API key (OAuth de la suscripción). Si fuera API key diría la fuente (p. ej. `ANTHROPIC_API_KEY`). `init.permissionMode` y `init.tools` sirven para verificar el aislamiento en cada arranque.
- `--input-format stream-json`: misma salida. Entrada por stdin, una línea por turno: `{"type":"user","message":{"role":"user","content":"…"}}`. Útil para mantener el proceso vivo entre turnos; para una sola pregunta alcanza texto plano.

## 3. Operador (fase 2)
Servidor MCP stdio descartable (Python, ~30 líneas) con `run_command` (texto fijo) y `approve`. Corrida 3, con los flags aislados de arriba más:
```
--mcp-config mcp.json --strict-mcp-config --permission-prompt-tool mcp__ojito__approve --max-turns 6
mcp.json: {"mcpServers":{"ojito":{"command":"/usr/bin/python3","args":["…/mcp.py","…/mcp.log"]}}}
```
- `init.tools` = `["mcp__ojito__run_command"]`: la herramienta de permiso no queda visible para el modelo.
- **Pedido** (`tools/call` a `approve`, antes de cada `run_command`):
  `{"tool_name":"mcp__ojito__run_command","input":{"command":"uptime"},"tool_use_id":"toolu_…"}`
- **Respuesta:** un bloque de texto cuyo contenido es JSON serializado:
  - Permitir: `{"behavior":"allow","updatedInput":{"command":"uptime"}}` (devolver el `input` recibido; `updatedInput` es lo que se ejecuta).
  - Denegar: `{"behavior":"deny","message":"Denegado por el usuario en Ojito"}`.
- Efecto observado: allow → se llamó `run_command`. Deny → no se llamó; el modelo recibió `tool_result` con `is_error:true` y el `message`, y `result.permission_denials` listó `{tool_name, tool_use_id, tool_input}`.

**Transporte recomendado:** socket Unix 0600 en un directorio 0700 del contenedor de la app, con `ojito-mcp` como puente stdio↔socket. Por qué: solo el mismo usuario puede conectarse (permisos del sistema de archivos), sin puerto ni token que filtrar ni otros procesos locales escuchando, como lo haría un HTTP local.

## Riesgos y notas para IA1/IA2
- Sin `--setting-sources ""` el agente hereda `bypassPermissions` del usuario: `--permission-prompt-tool` quedaría salteado. IA2 debe verificar `init.permissionMode == "default"` y abortar si no.
- Con `--setting-sources ""` siguen cargando 4 plugins built-in (`cc-plugin-*`) y 6 agentes, sin herramientas ni contexto apreciable.
- `--no-session-persistence` igual crea `~/.claude/projects/<cwd codificado>/memory/` (vacío). Usar un cwd fijo de Ojito (no `mktemp` por corrida) para no sembrar carpetas; lo creado en el spike se borró.
- No probado: errores reales (sin red, sesión vencida, `error_max_turns`); los campos de error se tomaron de la forma del evento `result`.
