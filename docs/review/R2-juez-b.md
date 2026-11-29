# R2 — Juez B

Revisión ciega de M1, T1 e IA2 sobre el commit c1651eb. Solo leí el código, contrastándolo con `docs/tasks/{M1,T1,IA2}.md`, `CLAUDE.md`, `docs/ESTADO.md` y los tests de `Tests/OjitoCoreTests/`. No compilé ni ejecuté nada.

Resumen: 0 bloqueantes, 1 importante, 2 menores.

---

## Bloqueantes

No encontré ninguno.

## Importantes

### 1. Si la corrida del operador falla, se pierde la lista de comandos que ya se ejecutaron en el servidor
- **Dónde:** `Sources/OjitoCore/Agents/AgentRunner.swift:67-70` (`toolbox.executedSteps()` solo se lee cuando `run` devuelve texto), `Sources/OjitoCore/Agents/AgentRunner.swift:166-171` (un `result` fallido lanza `cliError` o `subscriptionLimit`), `Sources/OjitoCore/Agents/AgentRunner.swift:118-121` (vencimiento de 15 min), `App/Ojito/Store/AgentStore.swift:374-387` (`Run.Phase.failed(String)` no lleva pasos) y `Sources/OjitoCore/Agents/AgentCommand.swift:25,33` (`--max-turns 12`).
- **Escenario:**
  1. El usuario toca «Investigar».
  2. El agente pide `get_snapshot`, `get_history`, dos `container_logs` y varios `run_command`. El usuario aprueba cada uno y Ojito los ejecuta por SSH.
  3. Al llegar al turno 12, el CLI emite `result` con `subtype: "error_max_turns"`. `StreamState.handle` lo toma como fallo y lanza `AgentFailure.cliError`.
  4. `investigate` propaga el error antes de construir el `AgentReport`, así que nunca lee `toolbox.executedSteps()`. `AgentStore` guarda `.failed(error.localizedDescription)`.

  La UI muestra solo el error. No aparecen los comandos que corrieron ni su salida recortada, aunque se ejecutaron en el servidor. Pasa lo mismo cuando vence el plazo de 15 minutos (alcanza con varias aprobaciones lentas, de hasta 5 minutos cada una), con `outputTooLarge`, con un límite de la suscripción y al cancelar con `cancel(_:)`. El doc de IA2 (punto 7) pide que «la respuesta lista los comandos ejecutados con su salida recortada». Justo cuando la corrida termina mal, el usuario se queda sin el registro de lo que se hizo. Ningún test cubre que los pasos sobrevivan a una corrida fallida.
- **Severidad:** importante.

## Menores

### 2. Una aprobación de otra ventana bloquea las demás (bloqueo de cabeza de cola)
- **Dónde:** `App/Ojito/Views/Agent/AgentApprovalSheet.swift:91-99` (`agent?.approvals.first.flatMap { belongsHere($0) ? $0 : nil }`) y `App/Ojito/Store/AgentStore.swift:341`.
- **Escenario:**
  1. Hay dos corridas de operador al mismo tiempo, en los servidores X e Y. X tiene su terminal en una ventana propia (`isWindowed(X) == true`).
  2. X pide aprobación primero, así que `approvals == [X, Y]`.
  3. El Dashboard filtra `first` (la de X) y, como no le corresponde, no muestra nada. Nunca mira a Y.
  4. Si la ventana de X está minimizada, en otro Space o tapada, el usuario no ve ninguna hoja.

  A los 5 minutos se deniega X, y el plazo de Y también estuvo corriendo todo ese tiempo, así que puede vencerse sin haberse mostrado nunca. Lo mismo pasa entre dos ventanas de terminal. Esto es distinto de la limitación de nombres repetidos que ya figura en `ESTADO.md`: acá los nombres son distintos.
- **Severidad:** menor.

### 3. Los logs del operador no respetan el plazo de 30 s y no acotan los bytes en el servidor
- **Dónde:** `Sources/OjitoCore/Agents/OperatorExecutor.swift:19-27`, `Sources/OjitoCore/Live/SSHActions.swift:32-36` (`docker logs --tail N` con `timeout: .seconds(10)` y sin `head -c`) y `Sources/OjitoCore/Live/LogStream.swift:72-73` (`journalctl --lines 200` sin límite de bytes).
- **Escenario:**
  - **Plazo:** `container_logs` usa 10 s en lugar de los 30 s que fija el punto 5 de IA2. Un `docker logs` de un daemon lento falla con «No respondió a tiempo» cuando el doc prevé 30 s.
  - **Tamaño:** pongamos un contenedor que escribe una línea JSON de varios MB por evento (algo común con payloads o trazas volcadas). Las 200 líneas viajan completas por la conexión SSH compartida con el polling y se cargan en memoria (`CitadelSession.run` acumula todo el `stdout`). Recién después `OperatorToolbox.bounded` recorta a 64 KB. `run_command` sí acota en el servidor (`head -c` en `OperatorShell.wrapped`); los logs no.
- **Severidad:** menor.
