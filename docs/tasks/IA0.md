# IA0 — Spike mínimo: CLI headless y transporte MCP

**Worktree:** `ia0-spike` · **Depende de:** — · **Modelo:** sonnet · **Entregable:** `docs/review/IA0-spike.md` (≤ 80 líneas)
**Carpetas propias:** `docs/review/IA0-spike.md`. No toques código.

## Contexto
Plan 02 § 4 (`docs/planes/plan-02-rendimiento-ui-terminal-agentes.md`). IA1 e IA2 necesitan tres datos verificados, nada más. Lo justo y necesario: no explores alternativas fuera de estas preguntas.

## Responder
1. **Binario:** dónde está `claude` en esta Mac (ruta real, resuelta de symlinks) y qué rutas candidatas debería probar una app de GUI que no hereda el PATH de la shell.
2. **Analista (fase 1):** con `claude -p --tools "" --output-format stream-json --verbose --no-session-persistence` y un prompt sintético por stdin, en un cwd vacío: forma de los eventos (`system/init`, `assistant`, `result`), qué campos lee Ojito para el texto final, el error y el costo/uso, y si el evento `init` confirma que usa la suscripción y no una API key (nombrá el campo, sin copiar valores sensibles). Probá también `--input-format stream-json` si cambia algo.
3. **Operador (fase 2):** con un servidor MCP stdio descartable (un script de ~30 líneas en un `mktemp -d`, con una herramienta `run_command` que solo devuelve un texto fijo), `--mcp-config` + `--strict-mcp-config` + `--permission-prompt-tool`: confirmá cómo llega el pedido de permiso a esa herramienta (forma del input) y qué tiene que devolver para permitir y denegar. Con eso recomendá el transporte del helper `ojito-mcp` hacia la app: socket Unix 0600 (preferido por seguridad) u otra cosa, con una línea de por qué.

## Límites (obligatorios)
- **Como máximo 4 corridas de `claude`**, prompts cortos e inventados. Nada de datos de servidores, `~/.ssh`, Llavero ni credenciales; no leas `~/.claude`.
- Cwd y scripts en un `mktemp -d` fuera del repo; borralo al terminar. No instales nada.
- Si una variable de entorno de la sesión padre interfiere (por ejemplo `CLAUDECODE`), anotalo y limpiala solo para la corrida.
- El reporte va en español, conciso, con los comandos exactos usados y las formas JSON recortadas a lo esencial.
