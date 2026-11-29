# R2 — Juez A

Se revisó el commit c1651eb (tareas M1, T1 e IA2) leyendo el código contra `docs/tasks/{M1,T1,IA2}.md`, `CLAUDE.md`, `docs/ESTADO.md` y los tests de `Tests/OjitoCoreTests/`. No se compiló ni se ejecutó nada.

Resumen: 0 bloqueantes, 2 importantes, 4 menores.

---

## Bloqueantes

No hay hallazgos bloqueantes. Se verificó lo siguiente:
- **Socket:** el archivo queda en 0600 dentro de una carpeta 0700. Solo acepta conexiones del mismo usuario (`getpeereid`) y una sola conexión por corrida. Las escrituras usan `SO_NOSIGPIPE`, `SO_SNDTIMEO` y el tope de 1 MB por línea.
- **Comandos aprobados:** el registro guarda pedidos exactos y cada aprobación sirve para una sola ejecución.
- **Antes del arranque:** `approve` deniega mientras el `init` no está validado.
- **Comillas:** `ShellQuote` se usa en logs y en `run_command`.
- **Redacción:** se aplica a las salidas, a los errores y a las vistas previas.
- **Plazo de 5 minutos:** el vencimiento funciona porque `AgentStore.ask` atiende la cancelación.

## Importantes

### 1. Si la corrida del operador falla, se pierde la lista de comandos ya ejecutados en el servidor
- **Dónde:** `Sources/OjitoCore/Agents/AgentRunner.swift:67-70` y `App/Ojito/Store/AgentStore.swift:374-385`
- **Escenario:**
  1. El usuario aprueba y Ojito ejecuta, por ejemplo, `systemctl restart nginx` y `docker compose up -d`.
  2. Después la corrida termina con error: `error_max_turns` (el límite es `--max-turns 12`), el timeout de 15 minutos, `outputTooLarge` (ver hallazgo 2), el límite de la suscripción o la cancelación del usuario.
  3. `investigate` propaga el error antes de llamar a `toolbox.executedSteps()`. `AgentStore` solo guarda `.failed(error.localizedDescription)`. Si el usuario canceló, la corrida directamente desaparece (`return`).
  4. El usuario no ve qué comandos con efectos se ejecutaron en producción ni qué devolvieron.

  El punto 7 del doc pide que la respuesta liste los comandos ejecutados con su salida, y eso importa justamente cuando la corrida falla. Ningún test cubre los pasos de una corrida que falla.
- **Severidad:** importante.

### 2. El tope de 1 MB de salida del CLI, heredado del analista, se queda corto para el operador
- **Dónde:** `Sources/OjitoCore/Agents/AgentRunner.swift:16` y `:133-135`; `Sources/OjitoCore/Agents/OperatorToolbox.swift:155-159`
- **Escenario:**
  - `consume` suma todos los bytes de stdout y corta con `AgentFailure.outputTooLarge` al pasar `defaultOutputLimit = 1 << 20`.
  - En modo operador, con `--output-format stream-json --verbose`, el stream incluye cada `tool_result`. Cada resultado de `run_command` puede traer hasta 64 KB, más el escape de JSON.
  - `--max-turns` limita turnos, no llamadas a herramientas: un turno puede pedir varias herramientas en paralelo.
  - Unas 15 o 16 salidas grandes (`journalctl`, `dmesg`, `ps aux` en un servidor cargado) superan 1 MB. La corrida aborta al final con «salida demasiado grande», sin respuesta y, por el hallazgo 1, sin la lista de comandos.

  IA2 reutilizó el valor sin ajustarlo al nuevo modo, y ningún test combina varias salidas de 64 KB con el límite del runner.
- **Severidad:** importante.

## Menores

### 3. Los logs que pide el operador no se acotan en el servidor y usan un timeout distinto del pedido
- **Dónde:** `Sources/OjitoCore/Agents/OperatorExecutor.swift:19-28`, `Sources/OjitoCore/Live/SSHActions.swift:32-37` y `Sources/OjitoCore/Live/LogStream.swift:71-73`
- **Escenario:**
  - `run_command` se acota en el servidor con `| head -c`. En cambio, `container_logs` y `service_logs` traen las 200 líneas completas por SSH y recién en la Mac se recortan a 64 KB.
  - Un contenedor que escribe líneas JSON de 100 KB transfiere unos 20 MB y los carga en memoria para devolver 64 KB.
  - Además, `containerLogs` usa un timeout de 10 s y no los 30 s del punto 5 del doc.
- **Severidad:** menor.

### 4. Una aprobación de otra ventana bloquea a las demás
- **Dónde:** `App/Ojito/Views/Agent/AgentApprovalSheet.swift:91-99`
- **Escenario:**
  - El presentador solo mira `agent.approvals.first`.
  - Hay dos corridas a la vez: un operador en el servidor A, cuya terminal está en ventana propia, y otro en el servidor B, en el Dashboard.
  - Si la primera aprobación es la de A y su ventana está tapada o minimizada, el Dashboard no muestra la de B aunque esté pendiente. Si nadie la ve, el pedido de B se deniega por timeout a los 5 minutos.
  - Pasa lo mismo al revés. El comportamiento viene de T3 (commit 7697fd8) sobre el archivo de IA2.
- **Severidad:** menor.

### 5. `collector.sh` vuelve a correr `df` después de un timeout y duplica la espera
- **Dónde:** `Sources/OjitoCore/Resources/collector.sh:150`, junto con `Sources/OjitoCore/Live/SSHMetricsSource.swift:6-8` y `Sources/OjitoCore/Monitoring/ServerMonitor.swift:323-335`
- **Escenario:**
  - `limit 2 df -P -B1 … || limit 2 df -Pk` ejecuta el segundo `df` ante cualquier fallo, también cuando `timeout` devuelve 124.
  - Con un montaje NFS trabado, la sección `disk` tarda unos 4 s sin dar datos. En un poll sin secciones lentas (por ejemplo core, disk, docker y restarts de un servidor visible), el exec tiene 5 s. Basta que Docker sume un poco para superarlos y que falle el poll entero.
  - Como `disk` sigue vencida, cada reintento la vuelve a pedir. A los 3 fallos seguidos el servidor queda «Caído» y se pierden también CPU y RAM.
  - Probablemente es previo a M1 (corrección de I2), pero el archivo es de M1. Alcanzaría con hacer el fallback solo cuando el código de salida no es 124.
- **Severidad:** menor.

### 6. Huecos de tests en el operador que dejarían pasar regresiones de seguridad o de auditoría
- **Dónde:** `Tests/OjitoCoreTests/AgentsOperatorToolboxTests.swift` y `Sources/OjitoCore/Agents/OperatorToolbox.swift:90-97`
- **Escenario:** faltan tres tests:
  - Ninguno prueba que `approve` con `tool_name = "mcp__ojito__approve"` (recursión) se deniegue sin preguntar. Hoy se deniega porque `OperatorRequest.parse` devuelve `nil`, pero un cambio en `parse` o en `readOnlyTools` lo rompería sin aviso.
  - Ninguno prueba que una aprobación de logs concedida con `allowsLogs = true` no se ejecute si el pedido llega con otros parámetros normalizados (nombre con espacios o `lines` fuera de rango).
  - Ninguno cubre los pasos de una corrida que falla (hallazgo 1).
- **Severidad:** menor.
