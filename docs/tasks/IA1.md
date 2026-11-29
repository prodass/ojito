# IA1 — Agente analista (sin herramientas)

**Worktree:** `ia1-analista` · **Depende de:** IA0, U1 (en `main`) · **Modelo:** opus · **Riesgo:** 2 privacidad (lleva verificador independiente)
**Carpetas propias:** `Sources/OjitoCore/Agents/` (nuevo), sus tests, `App/Ojito/Views/Agent/` (nuevo), `App/Ojito/Views/Settings/` (pestaña nueva), `App/Ojito/Views/Detail/Summary/`, archivos **nuevos** en `App/Ojito/Store/`. Cambio mínimo permitido en `App/Ojito/OjitoApp.swift` para inyectar el entorno.

## Contexto
Plan 02 § 4 y **`docs/review/IA0-spike.md` (obligatorio, es la fuente de los flags y eventos)**. En paralelo corre T1 (`App/Ojito/Store/MonitorStore.swift`, `App/Ojito/Views/Terminal/`, `Core/Transport/`): no edites esos archivos; leé el store solo por su API pública.

## Hacer
1. **Core `Agents/`** (TDD, swift-testing):
   - `ClaudeLocator`: candidatas de IA0 en orden más una ruta elegida en Ajustes; resuelve el symlink en cada arranque.
   - `AgentRunner` (`actor`): lanza el CLI con `Process` y **exactamente** el comando aislado de IA0 (`--setting-sources ""`, `--strict-mcp-config`, `--disable-slash-commands`, `--permission-mode default`, `--tools ""`, `--no-session-persistence`, `--model sonnet`, `--system-prompt …`). Entorno mínimo explícito (`HOME`, `USER`, `LOGNAME`, `LANG`, `PATH=/usr/bin:/bin:/usr/sbin:/sbin`), nunca el de la app. Cwd fijo `Application Support/<AppIdentity>/agent` creado con 0700. Timeout (120 s), cancelar termina el proceso, salida acotada.
   - **Falla cerrado** al leer `system/init`: si `tools` o `mcp_servers` no están vacíos, `permissionMode != "default"` o `apiKeySource != "none"`, termina el proceso y devuelve un error claro (por ejemplo «Detecté una API key; Ojito solo usa tu suscripción de Claude Code»).
   - Parser de eventos stream-json (ignora tipos desconocidos), con fixtures armados con las formas de IA0: texto final, error (`is_error`, `subtype`, `api_error_status`, exit code), límite de la suscripción.
   - `AgentContext`: arma el texto que se manda a partir del snapshot, el historial resumido, las alertas activas y los contenedores. **Nunca** host, IP, puerto, usuario, ruta de llave ni nada del Keychain; el servidor va por su nombre. Logs no se mandan en IA1.
   - Respuesta en formato fijo (hallazgo, evidencia, acción sugerida, riesgo) pedida como JSON en el system prompt; si no parsea, se muestra el texto tal cual.
2. **App:**
   - Ajustes → pestaña «Agente»: ruta de `claude` detectada (o «No encontrado» con cómo instalarlo) y selector para cambiarla; opt-in **por servidor** (apagado por defecto), guardado aparte de `ServerConfig` (no cambies modelos).
   - Antes del primer envío, una hoja muestra exactamente qué datos salen hacia Anthropic, con el texto real del contexto; se acepta una vez.
   - Resumen del Detalle: botón «Analizar»; cada fila del Estado con problema: «Preguntar al agente». Solo con el servidor habilitado (si no, el botón lleva a Ajustes). Mientras corre: estado «Analizando…», cancelar; el resultado como cards. Nada automático ni en bucle: corre solo cuando el usuario toca.
   - Funciona igual con `--mock` (datos de demo).
3. UI con `Theme` (tokens, `Theme.Motion`, «Reducir movimiento»), textos en español rioplatense, mismo estilo que el Detalle.

## Reglas
- No cambies `Models/` ni `Sources/`. Nada de contexto, prompts ni respuestas del agente en logs. Sin dependencias nuevas.
- No ejecutes `claude` en tests (inyectá el lanzador). **Como máximo 1 corrida real** de punta a punta, con datos de demo y desde un cwd temporal fuera del repo que borres después (igual que IA0, incluida la carpeta que el CLI crea en `~/.claude/projects/` para ese cwd).
- Código sin comentarios. Commits chicos en español.

## Criterios de aceptación
- [ ] Tests de locator, comando exacto, entorno mínimo, falla cerrado del `init`, parser y contexto sin datos sensibles
- [ ] Con el servidor sin habilitar no se lanza nada
- [ ] `swift build`, `swift test` y `CONFIGURATION=Debug ./scripts/bundle.sh` en verde, sin warnings nuevos
- [ ] Regla «Cero basura en la Mac» de `CLAUDE.md`. No lances la app. Desregistrá de LaunchServices cualquier Ojito.app de tu worktree
