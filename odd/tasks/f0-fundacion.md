# F0 — Fundación de Ojito
Objetivo: dejar el esqueleto compilando con Xcode (app) + SwiftPM (Core), renombrado a Ojito y con los contratos ajustados antes de la ola 1.
Rama: `f0-fundacion` · Entrega: single-pr · Tests: `swift test` (swift-testing) y `xcodebuild` para la app.

## Specs
- S1 — Renombrar la app: «quiero que la app (por ahora) se llame Ojito». Alcance acordado: rename completo (targets `Ojito`/`OjitoCore`, bundle id `com.simix.ojito`, servicio de Keychain, carpeta de Application Support, docs). Nombre centralizado para que un cambio futuro sea trivial.
- S2 — Xcode: «si utilizamos XCode y alguna de las cosas que evitamos usar antes es mejor hacerlo en xcode preparalo asi». Asunción: Core sigue en SwiftPM; la app pasa a un target de Xcode generado con XcodeGen (`App/project.yml`), `.xcodeproj` fuera de git.
- S3 — `ServerConfig` no usa `.sshAgent` como default (Citadel 0.12.1 no soporta agente).
- S4 — Helper de escapado de shell compartido en Core para nombres de contenedores y servicios.
- S5 — Docs y tareas actualizadas: rutas nuevas, stack, comandos, convención de commits (conventional commits en español), I1 partida en tres, W5 después de W4.
- S6 — `swift build` y `swift test` en verde; la app compila con `xcodebuild` y `collector.sh` se encuentra dentro del `.app` (requiere Xcode instalado).

## Tasks
- [x] T1 — S1, S2 — inline — rename + reestructura (Package solo Core, app en `App/`) — `ea1aed2`
- [x] T2 — S3, S4 — inline — ajustes de contrato con tests (RED: `cannot find 'ShellQuote'`; GREEN: 15 tests) — `3ff35ea`
- [x] T3 — S5 — inline — docs y tareas — commit de docs
- [x] T4 — S6 — inline — verificación de la app con Xcode + XcodeGen — commit de cierre

## Log
- L1 (2026-11-28) — «Quiero que analices la carpeta de este proyecto que arranque desde la app de Claude. Quiero que la implementemos desde aca, orca. Que te parece? Analizalo a fondo y dame un informe de lo que propone y plantea. Para analizarlo y hacerle ajustes. Ademas, decime si ya esta todo rpepardo para compilar la aplicacion y demas.»
- L2 (2026-11-28) — «ah y quiero que la app (por ahora) se llame Ojito»
- L3 (2026-11-28) — «Okey perfecto. Vamos con eso. Instalo Xcode entonces? La idea era evitarlo pero bueno. Ademas, si utilizamos XCode y alguna de las cosas que evitamos usar antes es mejor hacerlo en xcode preparalo asi»
- L4 — Evidencia: con solo Command Line Tools, el target SwiftUI falla (`@State` es macro en el SDK 27 y `SwiftUIMacros` no viene en CLT). Core compila y los 8 tests pasan.
- L5 — Con CLT, `swift test` no carga el plugin de swift-testing de forma confiable (falla con el build system por defecto y con `native`). Parche hasta tener Xcode: `swift test -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing`.
- L6 — Decisiones: XcodeGen con `project.yml` en `App/` (el paquete sigue en la raíz para que `swift test` funcione igual en cada worktree); sin App Sandbox (lee `~/.ssh` y abre Terminal); `.sshAgent` queda en el contrato por la spec, pero ya no es el default. Pendiente de decisión de producto: si un contenedor `exited` con código distinto de 0 cuenta como «fallando».
- L7 — Siguiente paso: el usuario instala Xcode y XcodeGen; después T4 (`./scripts/bundle.sh`, abrir el `.app`, verificar `collector.sh` en el bundle).
- L8 (2026-11-28) — «Ahi instale xcode, revisa.» Evidencia con `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` (Xcode 27.2, 27B52): `libSwiftUIMacros.dylib` presente en la plataforma macOS; `swift build` limpio y `swift test` 15/15 sin `-plugin-path` y sin warnings del linker (queda solo un warning del `Package.swift` de BigInt, dependencia de Citadel); typecheck Swift 6 de `App/Ojito` contra `OjitoCore`: 0 errores, 0 warnings. Falta: `xcode-select -s` (sudo) y `brew install xcodegen` para cerrar T4.
- L9 (2026-11-28) — «Listo, corri.» `xcode-select -p` → Xcode; `swift test` 15/15 sin variables. `bundle.sh`: BUILD SUCCEEDED, universal, firma ad-hoc + hardened runtime válida, `collector.sh` idéntico dentro de `Ojito_OjitoCore.bundle`; app con `--mock`: 0,0% CPU y 84 MB en reposo.
- L10 — Verificador independiente (opus, clon limpio): S1, S3, S4, S5, S6 PASS; S2 PARTIAL por B1 (`bundle.sh` ignoraba `VERSION`, que el script base respetaba). Corrección: `VERSION` → `MARKETING_VERSION` y `CURRENT_PROJECT_VERSION`; recheck: `VERSION=9.9.9` → 9.9.9/9.9.9, sin variable → 0.1.0/1. Advisories tomados: mensaje de `xcode-select` cuando Xcode está pero no seleccionado; W3 guarda fixtures en `Fixtures/Providers/` para no generar warnings de recursos sin declarar. Advisories no tomados: test que ate `project.yml`/`Info.plist` a `AppIdentity`; recordar a W2/I1a usar `--` antes de nombres (ShellQuote no evita inyección de opciones).
