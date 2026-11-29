# I1b — Store real

**Worktree:** `i1b-store` · **Depende de:** I1a y W5 mergeadas en `main`
**Carpetas propias:** `App/Ojito/Store/`, `App/Ojito/OjitoApp.swift`, `Sources/OjitoCore/Persistence/`, `Tests/OjitoCoreTests/Persistence*`, `Tests/OjitoCoreTests/Store*`

## Contexto
Conectar el store a las piezas reales. Leé los PRs de W4, W5 e I1a («Cambios de contrato propuestos» y «Deuda técnica»). Lo que se pueda testear va a Core (persistencia, lógica de polling con fakes); el store queda como orquestador fino.

## Hacer
1. **`MonitorStore`:**
   - Usar `MetricsHistory` en lugar de `cpuHistory`.
   - Integrar `AlertEngine` + `NotificationService` (sacar el observer temporal de W5).
   - Persistencia de `servers.json` en `AppIdentity.applicationSupportDirectory()`; secretos en `KeychainCredentialStore`.
   - Bootstrap: si hay servidores guardados → SSH; si no, o con `--mock` → mock, con un banner «Modo demo · Agregá tu primer servidor».
   - Estado del proveedor: consultar `ProviderClient.machineState` cada 60 s para los servidores con proveedor; si el servidor está caído y el proveedor dice `off`, el bloque rojo muestra «Encender».
   - Pausar el polling cuando la Mac duerme (`NSWorkspace.willSleepNotification`) y reanudarlo al despertar.
   - Al pasar un servidor a foco, cortar la espera del poll lento para que el poll rápido arranque enseguida.
2. `MenuBarIcon` de W5 en `OjitoApp.swift`.

## Criterios de aceptación
- [ ] Tests con fakes de `MetricsSource`: ok → falla ×3 → caído → recupera, y un servidor borrado deja de pollearse
- [ ] Tests de persistencia: ida y vuelta de `servers.json` sin secretos
- [ ] Cortar la red → servidores caídos en unos 30 s; volverla → se recuperan solos, con notificaciones de ida y vuelta
- [ ] CPU de la app en reposo < 2% y RAM < 150 MB con 4 servidores (Instruments o Monitor de Actividad)
