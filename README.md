# Ojito

App nativa de macOS para ver en tiempo real el estado de tus VPS y actuar sobre ellos (contenedores, servicios, reboot) desde la barra de menú. Usa SSH, así que no hay que instalar nada en los servidores.

- Spec: `docs/SPEC.md`
- Arquitectura: `docs/ARCHITECTURE.md`
- Diseño: `docs/DESIGN.md` · [mockups](https://claude.ai/artifact/P7mG8RusbxSWV2jdR8GqWM)
- Plan y tareas por worktree: `docs/PLAN.md`, `docs/tasks/`

## Requisitos
- macOS 27+
- Xcode (con Swift 6) seleccionado como toolchain: `sudo xcode-select -s /Applications/Xcode.app`. Con solo Command Line Tools la app no compila.
- XcodeGen: `brew install xcodegen`.

## Uso
```bash
swift test                                  # tests de OjitoCore
./scripts/bundle.sh                         # build.noindex/Ojito.app (VERSION=0.2.0 para fijar la versión)
open build.noindex/Ojito.app --args --mock          # con datos de ejemplo
xcodegen generate --spec App/project.yml && open App/Ojito.xcodeproj   # desarrollo en Xcode
```

## Arranque con Orca
1. Crear el remoto en GitHub y hacer `git push -u origin main` (los PRs de cada worktree van contra `main`).
2. F0 (fundación) se hace en secuencia antes de abrir worktrees. Mergear.
3. Ola 1: los worktrees `w1`–`w4` en paralelo, cada uno con el prompt «Ejecutá la tarea `docs/tasks/W<n>.md`».
4. Ola 2: `w5` cuando W4 esté mergeada, e `i1a` cuando W1–W3 lo estén.
5. Después, en secuencia: I1b, I1c, R1 (2–3 jueces en paralelo) y V1. El orden completo está en `docs/PLAN.md`.
