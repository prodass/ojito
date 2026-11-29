# I1c — Configuración y acciones desde la UI

**Worktree:** `i1c-config-ui` · **Depende de:** I1b mergeada en `main`
**Carpetas propias:** `App/Ojito/`

## Contexto
Con el store real andando, falta poder configurar Ojito sin tocar archivos y cerrar los flujos de acción. Leé el PR de I1b.

## Hacer
1. **Alta y edición de servidores:** una sheet con nombre, host, puerto, usuario, método de auth (selector de archivo de llave; el agente SSH aparece deshabilitado con «No disponible todavía»), proveedor opcional + token + ID de máquina (con un botón «Buscar» que liste las máquinas del proveedor si la API lo permite). «Probar conexión» antes de guardar.
2. **`SettingsView`:** intervalos (rápido/lento), umbrales y «Iniciar al abrir la sesión» (`SMAppService.mainApp`).
3. Navegación del menu bar al Detalle (lo que dejó W5).
4. Acciones de contenedores, servicios y reboot con confirmación y feedback de error.
5. `./scripts/bundle.sh` funcionando con todo.

## Criterios de aceptación
- [ ] Con al menos 2 VPS reales: métricas correctas comparadas con `htop`/`df` (±2%)
- [ ] Reiniciar un contenedor y un servicio de verdad, con confirmación y feedback de error
- [ ] «Iniciar al abrir la sesión» probado desde el `.app`
- [ ] Tests en verde
