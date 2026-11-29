# Arquitectura

```
┌───────────────── Ojito (SwiftUI, @MainActor) ──────────────────┐
│  MenuBarView   DashboardView   DetailView   SettingsView        │
│                     ▲ observa                                   │
│              MonitorStore (@Observable)                         │
│   servers, snapshots, history, alerts · orquesta el polling     │
└────────────────────┬────────────────────────────────────────────┘
                     │ usa protocolos (OjitoCore)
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
5. **Parser puro y testeado con fixtures reales.** `CollectorParser.parse(String) throws -> RawSample`. Los fixtures de distintas distros (Ubuntu 24.04, Debian 12, Alpine/busybox, sin Docker) van en `Tests/OjitoCoreTests/Fixtures/`.
6. **Historial en memoria.** `MetricsHistory` es un ring buffer por servidor: 15 min a 2 s, 24 h a 1 min (downsampling por promedio).
7. **Estado derivado.** `ServerStatus` se calcula en `StatusEvaluator` (puro) a partir del snapshot, los umbrales y los fallos consecutivos. La UI nunca decide el estado.
8. **Credenciales.** `CredentialStore` (protocolo) con `KeychainCredentialStore` (Security.framework, `kSecClassGenericPassword`, servicio `AppIdentity.keychainService` = `com.simix.ojito`). Las llaves privadas se guardan por su path o por su contenido en Keychain. Citadel 0.12 soporta contraseña y llaves RSA, Ed25519 y ECDSA (P-256/384/521), pero **no el agente SSH**: `AuthMethod.sshAgent` queda en el contrato por la spec y el transporte responde `ActionError.unsupported` hasta que haya soporte.
9. **Proveedores.** `ProviderClient` con una implementación por proveedor sobre `URLSession` async. No se agregan SDKs.
10. **Notificaciones.** `UserNotifications`. Requieren que la app corra como bundle (`.app`): se prueban desde Xcode (Run) o con `./scripts/bundle.sh`. `NotificationService` hace no-op si `Bundle.main.bundleIdentifier == nil` (por ejemplo, en tests).
11. **Comandos remotos.** Todo nombre que viaja a un comando remoto (contenedor, servicio) se escapa con `ShellQuote` (Core). Es el único camino permitido.

## Dependencias permitidas

| Paquete | Para qué |
|---|---|
| `orlandos-nl/Citadel` | Cliente SSH (fijado en 0.12.x en `Package.swift`) |
| XcodeGen (herramienta, no se linkea) | Genera `App/Ojito.xcodeproj` desde `App/project.yml` para no versionar `project.pbxproj` y evitar conflictos entre worktrees |
| swift-testing | Viene con el toolchain de Swift 6 |

## Concurrencia

- Modelos: `struct` y `Sendable`, `Codable` cuando se persisten (config de servidores en `~/Library/Application Support/Ojito/servers.json`, sin secretos).
- `SSHConnectionPool`, `SSHMetricsSource`, `DeltaCalculator`, `MetricsHistory`: `actor`.
- `MonitorStore`: `@MainActor @Observable`. Lanza un `Task` de polling por servidor y los cancela al borrar o pausar.

## Empaquetado

- `OjitoCore` es un paquete SwiftPM. La app es el target `Ojito` de `App/project.yml`, que depende del paquete local. Xcode copia el bundle de recursos de `OjitoCore` (con `collector.sh`) dentro del `.app`, así que `Bundle.module` funciona sin trucos.
- `scripts/bundle.sh` genera el proyecto con XcodeGen, compila con `xcodebuild` en Release y deja `build.noindex/Ojito.app`. `Info.plist` vive en `App/Ojito/Info.plist` (`LSUIElement = YES`: sin ícono en el Dock, solo menu bar; el Dashboard abre como ventana normal).
- Firma ad-hoc (`CODE_SIGN_IDENTITY = -`) con hardened runtime y **sin App Sandbox**: la app lee llaves de `~/.ssh` y abre Terminal, y el sandbox lo complicaría sin aportar en una app personal. La firma con Developer ID y la notarización quedan para cuando se distribuya.
- `Settings`, ícono (`Assets.xcassets`), login item (`SMAppService`) y notificaciones se prueban desde Xcode (Run) o desde el `.app`.
