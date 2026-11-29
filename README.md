# VPS Monitor

App nativa de macOS para ver en tiempo real el estado de tus VPS y actuar sobre ellos (contenedores, servicios, reboot) desde la barra de menú. Usa SSH, así que no hay que instalar nada en los servidores.

- Spec: `docs/SPEC.md`
- Arquitectura: `docs/ARCHITECTURE.md`
- Diseño: `docs/DESIGN.md` · [mockups](https://claude.ai/artifact/P7mG8RusbxSWV2jdR8GqWM)
- Plan y tareas por worktree: `docs/PLAN.md`, `docs/tasks/`

## Requisitos
- macOS 14+
- Command Line Tools (`xcode-select --install`), con Swift 6. **No hace falta Xcode.**

## Uso
```bash
swift run VPSMonitor -- --mock   # con datos de ejemplo
swift test
./scripts/bundle.sh              # build/VPSMonitor.app
```

## Arranque con Orca
1. El repo ya viene con git y un commit inicial en `main`: crear el remoto en GitHub y hacer `git push -u origin main`.
2. Abrir el repo en Orca y crear el worktree `f0-fundacion` con Claude Code, usando como prompt: «Ejecutá la tarea `docs/tasks/F0.md`». Mergear.
3. Crear los 5 worktrees de la ola 1 (`w1`–`w5`), cada uno con «Ejecutá la tarea `docs/tasks/W<n>.md`», en paralelo.
4. Mergear W1–W5 y después I1, R1 (2–3 jueces en paralelo) y V1.
