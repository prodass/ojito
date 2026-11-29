# Arquitectura

```
┌─────────────── VPSMonitor (SwiftUI, @MainActor) ───────────────┐
│  MenuBarView   DashboardView   DetailView   SettingsView        │
│                     ▲ observa                                   │
│              MonitorStore (@Observable)                         │
│   servers, snapshots, history, alerts · orquesta el polling     │
└────────────────────┬────────────────────────────────────────────┘
                     │ usa protocolos (VPSMonitorCore)
     ┌───────────────┼──────────────────┬───────────────────┐
     ▼               ▼                  ▼                   ▼
MetricsSource   ServerActions     ProviderClient       AlertEngine
     │               │                  │                   │
SSHMetricsSource  SSHActions     Hetzner/DO/Vultr     umbrales → eventos
     │  (actor)                    (URLSession)
     ├── SSHConnectionPool (Citadel, una conexión persistente por servidor)
     ├── collector.sh (embebido) → salida por secciones
     └── CollectorParser (puro) + DeltaCalculator (CPU y red)
```

## Decisiones

1. **Sin agente en la v1.** Todo sale por SSH. `MetricsSource` abstrae el origen: después se puede sumar `AgentMetricsSource` (HTTP/WebSocket) sin tocar la UI.
2. **Un exec por poll.** Cada poll ejecuta un único script (`collector.sh`, embebido como recurso del paquete) que imprime secciones separadas por marcadores:
   ```
   ===STAT===      /proc/stat (primera línea "cpu")
   ===LOADAVG===   /proc/loadavg
   ===MEMINFO===   /proc/meminfo
   ===DF===        df -P -B1 -x tmpfs -x devtmpfs -x overlay
   ===NETDEV===    /proc/net/dev
   ===UPTIME===    /proc/uptime
   ===OS===        /etc/os-release (PRETTY_NAME)
   ===DOCKER===    docker ps -a --format '{{json .}}'   (vacío si no hay docker)
   ===DOCKERSTATS=== docker stats --no-stream --format '{{json .}}' (solo en el poll "full")
   ===SYSTEMD===   systemctl is-active <lista> ; systemctl --failed --plain --no-legend
   ===END===
   ```
   `docker stats` tarda alrededor de 1–2 s, así que solo corre en el poll **full** (cada 10 s o al abrir el Detalle). El poll **light** lo omite.
3. **Conexión persistente.** `SSHConnectionPool` (actor) mantiene un `SSHClient` de Citadel por servidor y lo reconecta con backoff exponencial (1, 2, 4… hasta 30 s). Cada exec tiene un timeout de 5 s.
4. **CPU y red por delta.** `/proc/stat` y `/proc/net/dev` son contadores acumulados. `DeltaCalculator` guarda la muestra anterior por servidor y calcula el porcentaje o los bytes/s. El primer poll devuelve `nil` para esos campos.
5. **Parser puro y testeado con fixtures reales.** `CollectorParser.parse(String) throws -> RawSample`. Los fixtures de distintas distros (Ubuntu 24.04, Debian 12, Alpine/busybox, sin Docker) van en `Tests/VPSMonitorCoreTests/Fixtures/`.
6. **Historial en memoria.** `MetricsHistory` es un ring buffer por servidor: 15 min a 2 s, 24 h a 1 min (downsampling por promedio).
7. **Estado derivado.** `ServerStatus` se calcula en `StatusEvaluator` (puro) a partir del snapshot, los umbrales y los fallos consecutivos. La UI nunca decide el estado.
8. **Credenciales.** `CredentialStore` (protocolo) con `KeychainCredentialStore` (Security.framework, `kSecClassGenericPassword`, servicio `com.simix.vpsmonitor`). Las llaves privadas se guardan por su path o por su contenido en Keychain; también se soporta el agente SSH (`SSH_AUTH_SOCK`) si Citadel lo permite. Si no, se documenta y queda fuera.
9. **Proveedores.** `ProviderClient` con una implementación por proveedor sobre `URLSession` async. No se agregan SDKs.
10. **Notificaciones.** `UserNotifications`. Ojo: requieren que la app corra como bundle (`.app`), no con `swift run`. `NotificationService` hace no-op si `Bundle.main.bundleIdentifier == nil`.

## Dependencias permitidas

| Paquete | Para qué |
|---|---|
| `orlandos-nl/Citadel` | Cliente SSH (W2 lo agrega a `Package.swift`) |
| swift-testing | Viene con el toolchain de Swift 6 |

## Concurrencia

- Modelos: `struct` y `Sendable`, `Codable` cuando se persisten (config de servidores en `~/Library/Application Support/VPSMonitor/servers.json`, sin secretos).
- `SSHConnectionPool`, `SSHMetricsSource`, `DeltaCalculator`, `MetricsHistory`: `actor`.
- `MonitorStore`: `@MainActor @Observable`. Lanza un `Task` de polling por servidor y los cancela al borrar o pausar.

## Empaquetado

`scripts/bundle.sh` compila en release, arma `build/VPSMonitor.app` con `Info.plist` (`LSUIElement = YES`: sin ícono en el Dock, solo menu bar; el Dashboard abre como ventana normal) y la firma ad-hoc (`codesign -s -`). La firma con Developer ID y la notarización quedan para cuando se distribuya.
