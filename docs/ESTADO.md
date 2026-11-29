# Estado de Ojito

**Última actualización:** 2026-11-29 · **main:** después de V1 (PR #12) · **Tests:** 301 en verde

## Hecho

| Tarea | Qué | PR |
|---|---|---|
| F0 | Fundación: Xcode + XcodeGen, contratos | — |
| W1–W4 | Collector y parser, SSH + Keychain, APIs de proveedores, Dashboard y Detalle | — |
| W5 | Menu bar, AlertEngine, notificaciones | #1 |
| I1a | `SSHMetricsSource`, `SSHActions`, `ActionError.hostKeyChanged` | #2 |
| I1b | Store real: polling en Core, persistencia, sueño/despertar | #3 |
| D1 | Rediseño visual: Liquid Glass, fondo vivo, transiciones | #4 |
| I1c | Preferencias, alta y edición de servidores, navegación, acciones | #5 |
| W6 | Alertas con histéresis, contenedores en bucle, top de procesos | #6 |
| W7b | Tráfico de nginx, análisis de contenedores, logs en vivo | #7 |
| W7a | Terminal integrada por servidor (SwiftTerm 1.11.2) | #8 |
| R1 | Revisión ciega, 2 jueces: `docs/review/R1-juez-*.md` | — |
| I2 | Correcciones de R1 (Core #10, App #9 y #11) | #9–#11 |
| V1 | Validación visual, Docker colgado, datos entre polls: `docs/review/V1-ui-diff.md` | #12 |

Medido en Release con `--mock` y la ventana cerrada: 0,03 % de CPU y 20 MB.

## Próximo

`docs/planes/plan-02-rendimiento-ui-terminal-agentes.md`: firma estable, error de Llavero, carga de datos por secciones, Detalle con pestañas, terminal inmersiva y agentes de IA.

## Pendiente

- El popover con macOS en modo claro: en el render offscreen queda ilegible. Verificarlo en la app real.
- Necesitan GUI: CPU con el Dashboard abierto, hitches con interacción (Instruments) y VoiceOver.
- Capturas reales para `docs/design/screenshots`.
- Deuda conocida (ver los PRs): el PTY comparte la conexión del pool; Citadel no cierra el canal si el pedido de PTY falla; `pcpu` de `ps` es el promedio de vida del proceso.

## Cómo funciona (resumen)

`Servidor ──SSH──► collector.sh ──► Parser ──► Deltas ──► Historial ──► Estado ──► Alertas ──► UI`

- Una conexión SSH persistente por servidor (backoff 1–30 s) y un solo exec por poll: `collector.sh` por stdin, sin nada instalado en el servidor.
- Poll **light** para todos; poll **full** (docker stats de los contenedores visibles, procesos, nginx) solo para el servidor en el Detalle, cada 10 s.
- Historial en memoria: 15 min a 2 s y 24 h a 1 min. Estados: Online, Atención, Caído, Rechazado.
- Alertas: CPU ≥ 90 % sostenido 2 min, RAM ≥ 85 %, disco ≥ 90 % (con histéresis de 5 puntos), caído tras 3 fallos, contenedor `unhealthy` o 3 reinicios en 5 min, 5xx de nginx ≥ 5 % en 5 min.
- Seguridad: credenciales en el Keychain, host keys TOFU con «Volver a confiar…» confirmado, nombres remotos escapados con `ShellQuote`, terminal sobre la conexión ya verificada.
- Observation granular: un `ServerLiveState` por servidor, así un poll redibuja solo ese servidor.

## Cómo seguir en una sesión nueva

1. Leé `CLAUDE.md` (regla principal: cero basura en la Mac), este archivo y `docs/PLAN.md`.
2. Para trabajo nuevo: crear `docs/tasks/<ID>.md`, lanzar workers de Orca con worktrees desde `main` y mergear por PR con rebase. Al cerrar cada worktree: borrar builds y temporales, `lsregister -u` y `-gc`, y verificar que `mdfind "kMDItemFSName == 'Ojito*.app'"` dé 0.
3. Builds: `CONFIGURATION=Debug ./scripts/bundle.sh` para iterar; `./scripts/bundle.sh` (Release) solo para medir y cerrar.
