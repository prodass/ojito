# Diseño

Mockups interactivos: https://claude.ai/artifact/P7mG8RusbxSWV2jdR8GqWM
Copia de las fuentes en `docs/design/mockups/` (HTML con los datos de ejemplo dentro de `renderVals()`; sirven para leer medidas, colores y textos exactos).

| Pantalla | Mockup | Vista SwiftUI |
|---|---|---|
| Dashboard | `Main.dc.html` | `DashboardView` |
| Popover de menu bar | `MenuBar.dc.html` | `MenuBarView` |
| Detalle de servidor | `Detalle.dc.html` | `DetailView` |

## Tokens (implementados en `App/Ojito/Theme/Theme.swift`)

### Colores (modo oscuro)
| Token | Hex | Uso |
|---|---|---|
| `bgCanvas` | `#111113` | fondo fuera de la ventana (solo mockup) |
| `bgWindow` | `#1C1C1E` | fondo de ventana |
| `bgToolbar` | `#232325` | barra de título/toolbar |
| `bgSidebar` | `#202022` | sidebar |
| `bgCard` | `#2C2C2E` | tarjetas, tablas |
| `bgControl` | `#3A3A3C` | tracks de barras, ítem seleccionado, divisores en card |
| `border` | `#38383A` | borde de ventana y separadores |
| `textPrimary` | `#F5F5F7` | |
| `textSecondary` | `#A1A1A6` | subtítulos, labels |
| `textTertiary` | `#98989D` | overlines, unidades |
| `accent` | `#0A84FF` | botón primario, línea de CPU |
| `ok` | `#30D158` | en línea, barras < 75% |
| `warn` | `#FF9F0A` | atención, barras 75–89% |
| `danger` | `#FF453A` | caído, barras ≥ 90% |
| `memory` | `#BF5AF2` | gráfico de memoria |
| `netIn` / `netOut` | `#64A8FF` / `#FF9F0A` | gráfico de red |

Para los badges de estado se usa el color al 16% de opacidad como fondo y el color pleno como texto. Para el borde de las cards en alerta, el color al 45%.

**En la app real, preferí los colores semánticos del sistema cuando existan** (`Color(nsColor: .windowBackgroundColor)`, `.controlBackgroundColor`, `.labelColor`, `.secondaryLabelColor`, `.systemGreen/Orange/Red/Blue/Purple`). Coinciden con estos hex en modo oscuro y te dan el modo claro gratis. Los hex de arriba son la referencia visual.

### Tipografía
Los mockups usan Inter como sustituto de SF Pro. En la app va la fuente del sistema.
| Token | Tamaño / peso |
|---|---|
| `title` | 24 bold (h1 del Detalle) |
| `headline` | 18 semibold (h1 del Dashboard) |
| `cardTitle` | 15 semibold |
| `body` | 13 regular/medium |
| `caption` | 12 regular |
| `overline` | 11 semibold, mayúsculas, tracking 0.06em |
| `metricBig` | 24 bold (resumen) / 22 bold (gráficos) |
| `mono` | `.monospaced` 12 — IPs, imágenes Docker, nombres de unidades systemd |

Números siempre con `.monospacedDigit()`.

### Espaciado y forma
- Padding de la ventana: 24. Gap entre secciones: 20–24. Gap entre cards: 16.
- Padding de card: 16–18. Radio: ventana 12, card 12, botón 8, chip/badge 6.
- Barras de métrica: alto 6, radio 3.
- Botones: alto 32–34 (toolbar/acciones), 26–30 (acciones de fila).

## Comportamiento
- Umbrales de color de las barras: < 75 `ok`, 75–89 `warn`, ≥ 90 `danger`. El número también cambia de color desde 75.
- Sparkline de la card: CPU de los últimos 15 min, sin ejes.
- Gráficos del Detalle: Swift Charts (`AreaMark` + `LineMark`), 3 líneas guía horizontales, sin ejes visibles. El selector de rango (15 min / 1 h / 24 h / 7 d) cambia la ventana del historial; 7 d queda deshabilitado en la v1 porque no hay persistencia.
- Card caída: reemplaza las métricas por el bloque rojo con «Encender» (solo si hay proveedor configurado) y «Reintentar conexión».
- Ícono de la barra de menú: SF Symbol `server.rack` más un punto con el peor estado (oculto si todo está en línea).
- «En vivo · actualizado hace N s»: el punto se pone gris si pasaron más de 3 intervalos sin datos.

## Materiales (macOS 27)
- **Liquid Glass para el chrome:** toolbar, sidebar (lo da `NavigationSplitView`), popover y botones de acción (`.buttonStyle(.glass)`, `.glassProminent` para el primario). Vidrios vecinos van juntos en un `GlassEffectContainer`: se dibujan en un solo pase y se funden al aparecer o desaparecer.
- **El contenido denso va sobre sólido:** cards, tablas y gráficos usan los fondos de `Theme`, que son más legibles y más baratos. Nunca vidrio sobre vidrio.
- Los mockups mandan en jerarquía, medidas, textos y colores de estado. Los materiales evolucionan a Liquid Glass solo donde dice arriba.

## Movimiento y rendimiento
Muchas animaciones, todas medidas y baratas. Se usan los tokens de `Theme.Motion` y ningún valor suelto.

| Momento | Efecto | Token |
|---|---|---|
| Número que cambia (CPU, RAM, tasas, contadores) | `.contentTransition(.numericText(value:))` | `state` |
| Barra de uso | ancho y color interpolados | `state` |
| Cambio de estado (punto, badge) | color + `.contentTransition(.symbolEffect(.replace))` | `state` |
| Servidor caído | `.symbolEffect(.pulse)` en el punto, solo mientras se ve | sistema |
| Alerta nueva | `.symbolEffect(.bounce)` una vez en el ícono | sistema |
| Hover de card | `scaleEffect(1.01)` + sombra suave | `tap` |
| Aparición de cards y filas | opacidad + escala 0,98, escalonado con `Motion.stagger` | `layout` |
| Bloque rojo de caído / métricas | transición `.blurReplace` | `state` |
| Gráficos | entra el punto nuevo; la serie no se re-anima entera | `state` |
| Acción en curso (reiniciar, reboot) | `.symbolEffect(.rotate)` en el botón; al terminar, `.bounce` + `.sensoryFeedback(.success)` | `emphasis` |
| Popover y sheets | transiciones del sistema | sistema |

**Presupuestos** (se miden en V1 y en cada PR que toque `App/`):
- Ventana cerrada, en reposo: < 2% de CPU. Dashboard abierto y quieto: < 5%. RAM: < 150 MB con 4 servidores.
- Animaciones y scroll sin hitches a 120 Hz (Instruments, plantilla SwiftUI).

**Reglas:**
- Nada animándose en vistas ocultas. `repeatForever` y `phaseAnimator` solo en vistas visibles; para todo lo repetitivo van primero los efectos de símbolo (los dibuja el sistema).
- Un solo reloj: `TimelineView(.periodic(from: .now, by: 1))` para «hace N s», y solo con la vista visible. Nada de `Timer` por vista.
- Observation granular: cada card lee solo su snapshot. Las subvistas chicas reciben valores, no el store entero.
- Gráficos: hasta ~300 puntos visibles (downsample del historial) y escalas fijas, para que no salten.
- Formatters estáticos y reutilizados. Sin `AnyView` y sin `GeometryReader` dentro de grillas o filas. `drawingGroup()` solo si Instruments lo justifica.
- Con «Reducir movimiento» (`accessibilityReduceMotion`), las transiciones pasan a opacidad y no hay efectos repetitivos.
