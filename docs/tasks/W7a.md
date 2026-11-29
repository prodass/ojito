# W7a — Terminal integrada por servidor

**Worktree:** `w7a-terminal` · **Depende de:** I1c · **En paralelo con:** W6, W7b
**Carpetas propias:** `Sources/OjitoCore/Transport/` (solo lo nuevo para PTY), `Tests/OjitoCoreTests/Transport*`, `App/Ojito/Views/Terminal/` (nuevo), `App/Ojito/Views/Detail/TerminalLauncher.swift`, `Package.swift` y `App/project.yml` (solo para sumar SwiftTerm)

## Contexto
El usuario quiere abrir una terminal por servidor **en un panel, mientras mira las estadísticas**, y también poder abrirla en su app de terminal por defecto (iTerm, Ghostty, Terminal…). Excepción al stack, aprobada por el pedido: **SwiftTerm** (MIT, `migueldeicaza/SwiftTerm`) como emulador de terminal; es la única dependencia nueva. Justificala en el PR.

## Hacer
1. **Sesión interactiva** en Core: un canal PTY sobre la conexión del pool de W2 (Citadel `withPTY`), con el mismo host key verificado y las credenciales del Keychain; sin nuevo login. Redimensionado de ventana (cols/rows), cierre limpio al cerrar el panel o desconectar, y sin fugas de canales (cerrá lo que llega tarde, como `openSession`).
2. **Panel de terminal** en el Detalle: se abre y cierra desde el header (atajo ⌘T), convive con las estadísticas (split redimensionable) y respeta `docs/DESIGN.md`. Fuente monoespaciada del sistema, colores del tema, sin animaciones mientras escribís. Solo existe mientras está abierto: cero costo cuando está cerrado.
3. **Abrir en la app de terminal por defecto:** la app registrada para `ssh://` (iTerm, Ghostty, Terminal…), con `ssh://usuario@host:puerto`. Si el servidor usa un archivo de clave, el comando lo incluye sin dejar archivos temporales: si hace falta un `.command`, se borra apenas la terminal lo abre. Reemplaza el `TerminalLauncher` actual, que hoy deja un archivo por servidor en la carpeta temporal.

## No tocar
`Views/Detail/` salvo `TerminalLauncher.swift`. Si `DetailView.swift` necesita cambios para alojar el panel, dejá el panel listo como vista independiente y anotá en el reporte la integración exacta: la hace el orquestador al mergear.

## Criterios de aceptación
- [ ] Tests con fakes: apertura del PTY, redimensionado, cierre y cierre de la sesión que llega tarde
- [ ] Integración opcional contra `linuxserver/openssh-server` (gated por env, como W2)
- [ ] Con el panel cerrado, la CPU en reposo no cambia respecto de `main`
- [ ] Ningún archivo temporal queda en disco después de abrir la terminal externa
- [ ] Regla «Cero basura en la Mac» de `CLAUDE.md`
