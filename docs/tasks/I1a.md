# I1a — Core real por SSH

**Worktree:** `i1a-core-ssh` · **Depende de:** W1, W2 y W3 mergeadas en `main`
**Carpetas propias:** `Sources/OjitoCore/Live/`, `Tests/OjitoCoreTests/Live*`

## Contexto
Juntar el collector, el parser, los deltas, el transporte y los proveedores en implementaciones reales de los contratos. Leé los PRs de W1–W3 («Cambios de contrato propuestos» y «Deuda técnica») antes de empezar. Todo es Core: TDD con fakes del transporte de W2 (`SSHSession`) y del `HTTPTransport` de W3.

## Hacer
1. **Contratos:** consolidar los cambios propuestos por W1–W3 que afecten a Core. Uno por commit, con los tests actualizados.
2. **`SSHMetricsSource: MetricsSource`**: combina `SSHConnectionPool` + `collector.sh` por stdin + `CollectorParser` + `DeltaCalculator`. `forget` desconecta y limpia los deltas.
3. **`SSHActions: ServerActions`**: `docker restart`, `docker logs --tail N`, `sudo -n systemctl restart` (si falla por sudo → `.permissionDenied` con un mensaje claro), reboot (`sudo -n reboot`, y si no hay SSH pero sí proveedor → API), `testConnection`. Todos los nombres se escapan con `ShellQuote`.

## Criterios de aceptación
- [ ] Tests con fakes: snapshot correcto desde un fixture, primer poll sin CPU/red, `forget` limpia deltas y conexión
- [ ] Tests de acciones: el comando enviado lleva los nombres escapados (probar con un nombre con `'` y `;`), `.permissionDenied` cuando sudo pide contraseña, fallback de reboot a la API
- [ ] Test de integración opcional contra `linuxserver/openssh-server` (variables `OJITO_IT_*`), deshabilitado por defecto
