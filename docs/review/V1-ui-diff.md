# V1 — Diferencias de UI y mediciones

Rama `prodass/v1-visual`. Dirección visual: D1 (`docs/DESIGN.md`); los mockups de `docs/design/mockups/` valen por estructura y contenido.

## Cómo se validó

Sin permisos de captura ni de Accesibilidad, las pantallas se validaron con renders offscreen: un paquete descartable en `build.noindex/render` que compila una copia de `App/Ojito` contra `OjitoCore`, monta cada vista en un `NSHostingView` dentro de una ventana invisible con el store de demo (`XCODE_RUNNING_FOR_PREVIEWS`, sin disco ni Keychain) y la rasteriza con `cacheDisplay`.

Límites del método:

- `glassEffect` y los estilos `.glass`/`.glassProminent` hacen que toda la rasterización por CPU salga blanca. En la copia del arnés se reemplazan por su rama opaca (`surfaceSolid`, la misma de «Reducir transparencia») y por `.bordered`/`.borderedProminent`. El vidrio real no aparece en los renders.
- `ImageRenderer` no sirve para pantallas completas: rechaza vistas de plataforma (`NavigationSplitView`, `List`) y dibuja el marcador de «no soportado».
- Los controles AppKit con vibrancy (fila seleccionada de la sidebar, selector de pestañas de Preferencias, toolbar) no se dibujan bien; no son defectos de la app.
- El escalonado de aparición se desactiva en la copia para capturar el estado final.

## Diferencias

| Pantalla | Elemento | Esperado | Actual | Estado |
|---|---|---|---|---|
| Detalle | Procesos y tráfico de nginx | Se ven mientras el Detalle está abierto | Cada poll `light` (cada 2 s) reemplazaba el snapshot y los borraba: «Cargando procesos…» y «No hay un access.log» hasta el siguiente `full` | Corregido: `ServerMonitor` conserva procesos, tráfico y stats de contenedores del último `full` |
| Detalle | CPU/RAM por contenedor | Barras estables | Pasaban a «—» en cada poll `light` (mismo bug) | Corregido con lo anterior |
| Detalle (demo) | Sección Procesos | Con datos | El mock no traía procesos | Corregido: el mock agrega 5 procesos en el poll `full` |
| Detalle | Contenedores con Docker colgado | Distinguir colgado de ausente | Se veía «Docker no está instalado o no hay permisos» | Corregido: marcador `timeout` en `collector.sh`, `MetricsSnapshot.dockerTimedOut` y texto «Docker no respondió a tiempo» |
| Dashboard | Encabezado | «Dashboard de servidores», «CPU · últimos 15 min», «Tráfico total» | «Todos los servidores», «CPU · 15 min», «Tráfico entrante» | Aceptado: textos de D1 |
| Dashboard | Búsqueda y «Agregar servidor» | En la cabecera | En la toolbar (no aparece en renders) | Aceptado |
| Detalle | Tabla de contenedores | Columnas Nombre, Imagen, Estado, Acciones | Nombre e imagen en una columna, acciones sin encabezado | Aceptado: D1 compacta la tabla |
| Detalle | Botón de terminal | «Terminal SSH» | «Terminal» / «Ocultar terminal» | Aceptado |
| Dashboard 900 px | Grilla | Sin cortes | Una columna, resumen en dos filas, sin truncados | OK |
| Nombres de 30 caracteres | Card y header del Detalle | Sin romper el layout | Card trunca con «…»; header muestra el nombre entero y baja las acciones a otra fila | OK |
| Popover | Modo claro | Legible | Depende de que `preferredColorScheme(.dark)` oscurezca la ventana del `MenuBarExtra`. Con la app forzada a apariencia clara en el arnés, el texto blanco queda sobre fondo claro (render 07) | A verificar a mano con el sistema en modo claro |

Sin pendientes bloqueantes.

## Rendimiento (Release, `--mock`)

| Medida | Presupuesto | Resultado |
|---|---|---|
| CPU con la ventana cerrada, en reposo | < 2 % | 0,03 % (0,02 s de CPU en 60 s, por `ps -o cputime`) |
| RAM | < 150 MB | 20 MB de footprint (`footprint`), 79 MB de RSS |
| Time Profiler 30 s en reposo (`xctrace --attach`) | — | 10 muestras (~10 ms), todas del poll del mock; 0 riesgos de hang |

Sin medir (requieren abrir la ventana o interactuar, imposible sin GUI): CPU con el Dashboard abierto y hitches en scroll, hover, cambio de estado y apertura del Detalle.

Revisión de código contra «Movimiento y rendimiento»: sin `Timer`, sin `AnyView`; los `GeometryReader` están en el overlay de un gráfico y en la barra de estados de nginx, no en filas de grilla; el fondo vivo pausa sin visibilidad, sin ventana activa o con «Reducir movimiento»; los relojes son `TimelineView` dentro de vistas visibles.

## Pendiente

- Capturas reales con vidrio para `docs/design/screenshots/` (requieren permiso de grabación de pantalla).
- CPU con el Dashboard abierto e Instruments (plantilla SwiftUI) con interacción.
- VoiceOver en el popover y el Dashboard.
- Popover con el sistema en modo claro: si se ve claro, darle a `MenuBarView` un fondo oscuro propio.
