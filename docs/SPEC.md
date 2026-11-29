# Spec — Ojito v1

## Objetivo

Ver de un vistazo, desde la barra de menú de macOS, si mis VPS están bien, y poder actuar (reiniciar un contenedor o servicio, reboot, abrir SSH) sin entrar a cada panel de proveedor.

## Usuario

Un solo usuario (yo), con entre 2 y 15 VPS Linux en varios proveedores, con Docker y servicios systemd.

## Alcance v1

### Servidores
- Alta, edición y baja de servidores: nombre, host/IP, puerto, usuario, autenticación (llave privada o agente SSH), proveedor opcional y token de API del proveedor opcional. El alta puede importar un host de `~/.ssh/config` (HostName, User, Port, IdentityFile e Include; los bloques `Match` y los saltos `ProxyJump`/`ProxyCommand` no se ejecutan ni se soportan).
- Registro de conexión por servidor (intentos, conexiones, desconexiones y fallas con su causa) en el Detalle › Registro, y en `connections.log` de Application Support (rota a `connections.log.1` al pasar 1 MB; sin secretos).
- Modo demo con servidores de ejemplo mientras no haya servidores propios; se puede apagar en Ajustes › General (`--mock` lo fuerza igual).
- Probar la conexión al guardar.
- Credenciales y tokens en Keychain.

### Métricas (por SSH, sin instalar nada en el servidor)
- Polling cada **2 s** del servidor que estoy mirando en Detalle; **10 s** para el resto. Configurable.
- CPU % (total) e historial; load average 1/5/15.
- Memoria usada/total, swap.
- Disco por punto de montaje (usado/total).
- Red: bytes/s de entrada y salida (sumando las interfaces que no son `lo`).
- Uptime, SO (`/etc/os-release`).
- Contenedores Docker: nombre, imagen, estado, CPU %, RAM.
- Servicios systemd: lista configurable por servidor (por defecto `docker ssh fail2ban ufw` más los que fallaron, vía `systemctl --failed`).
- El historial se guarda solo en memoria (las últimas 24 h, con resolución decreciente). Sin base de datos en la v1.

### Estado del servidor
- **En línea**: responde y nada supera los umbrales.
- **Atención**: responde, pero algún umbral está superado o hay un servicio o contenedor fallando.
- **Caído**: 3 polls seguidos sin respuesta.
- **Desconocido**: todavía no hubo un primer poll.

### Alertas
- Umbrales por defecto: CPU ≥ 90% sostenido 2 min, RAM ≥ 85%, disco ≥ 90%, servidor caído, servicio o contenedor fallando.
- Notificación de macOS al entrar en alerta y al recuperarse. Sin repetir mientras siga en alerta.
- Los umbrales son configurables globalmente.

### Acciones (todas piden confirmación)
- Reiniciar un contenedor (`docker restart`), ver sus últimas 200 líneas de logs.
- Reiniciar un servicio (`systemctl restart`, requiere sudo sin contraseña o usuario root; si falla, mostrar el error).
- Reboot del servidor (por SSH; si hay token de proveedor y no hay SSH, por la API).
- Encender el servidor (solo por la API del proveedor).
- Terminal por servidor en un panel del Detalle (SwiftTerm), junto a las estadísticas, o en la app de terminal por defecto (`ssh://`).
- Tráfico de nginx: pedidos/min, códigos 2xx–5xx, rutas e IPs más activas (solo con el Detalle abierto).
- Análisis por contenedor: CPU/RAM, salud, reinicios, uptime, imagen, puertos y logs en vivo con filtro por nivel y stack traces plegados.

### Proveedores (opcional por servidor)
- Hetzner Cloud, DigitalOcean, Vultr: estado de la máquina, power on/off/reboot, plan y región.

### Interfaz
- Ver `docs/DESIGN.md` y los mockups.
- Menu bar: ícono con un punto de color con el peor estado; el popover lista los servidores y las alertas.
- Ventana Dashboard y vista Detalle.
- Preferencias: intervalos, umbrales, iniciar al abrir la sesión.
- Modo oscuro primero; el modo claro es deseable, no obligatorio para la v1.

## Fuera de alcance v1
- Agente instalado en los servidores (preparado por diseño, ver `MetricsSource`).
- Persistencia del historial y múltiples usuarios.
- Windows/Linux, App Store.

## Criterios de aceptación globales
- Con 4 servidores configurados, el consumo de la app en reposo es < 2% de CPU y < 150 MB de RAM.
- Si un servidor no responde, la UI no se bloquea (los timeouts se manejan por servidor).
- Matar la red y volver a conectarla recupera todos los servidores sin reiniciar la app.
