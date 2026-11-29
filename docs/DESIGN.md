# Diseño

Mockups interactivos: https://claude.ai/artifact/P7mG8RusbxSWV2jdR8GqWM
Copia de las fuentes en `docs/design/mockups/` (HTML con los datos de ejemplo dentro de `renderVals()`; sirven para leer medidas, colores y textos exactos).

| Pantalla | Mockup | Vista SwiftUI |
|---|---|---|
| Dashboard | `Main.dc.html` | `DashboardView` |
| Popover de menu bar | `MenuBar.dc.html` | `MenuBarView` |
| Detalle de servidor | `Detalle.dc.html` | `DetailView` (dentro de `DashboardView`) |

## Dirección visual (D1)

Minimalismo con carácter: pocas cajas y bordes, jerarquía por tipografía, espacio y profundidad. Los datos son protagonistas (números grandes redondeados con `numericText`, anillos, sparklines y gráficos limpios). Los mockups siguen mandando en estructura, contenido y textos; la estética y las medidas son las de este documento.

- **Fondo vivo.** `AmbientBackground` es un `MeshGradient` 3×3 oscuro cuyo tono sigue el peor estado global (`AmbientMood`: en calma azul petróleo, atención ámbar, caído rojo, conectando neutro). Deriva lento (`Theme.Ambient.period`, 28 s) a 15 fps y solo mientras la ventana se ve y está activa; con «Reducir movimiento» queda quieto. El cambio de tono se anima con `Motion.mood`. Se extiende bajo la sidebar con `backgroundExtensionEffect()`.
- **Superficies, no cajas.** El contenido denso (cards, gráficos, contenedores, servicios) va sobre `surface`: blanco al 4,5 % con un filete de 1 pt, radio continuo de 20. En alerta suma un brillo radial y un filete del color de estado. Con «Reducir transparencia» pasa a `surfaceSolid`.
- **Liquid Glass donde aporta.** Toolbar y sidebar (sistema), panel de resumen del Dashboard (`glassPanel`), botones de acción (`.glass`, `.glassProminent`) agrupados en `GlassEffectContainer`, el selector de rango (el indicador es vidrio con `glassEffectID` y se funde de un segmento a otro) y los estados vacíos. El popover ya es vidrio: adentro solo superficies. Nunca vidrio sobre vidrio. Con «Reducir transparencia», `glassPanel` usa `surfaceSolid`.
- **Card → Detalle.** El Dashboard no usa `NavigationStack`: guarda el servidor elegido y la superficie de la card se transforma en el panel del encabezado del Detalle con `matchedGeometryEffect` (`heroSource`, `Motion.hero`). `navigationTransition(.zoom)` no existe en macOS (verificado en el SDK 27.2). Volver: botón de la toolbar, ⌘[ o Esc; la grilla vuelve a centrar la card de origen. Con «Reducir movimiento» es un fundido.
- **Componentes.** `RingGauge` / `RingMetric` / `HeroRing` (anillos con gradiente angular y brillo), `Sparkline` con curva suave y relleno degradado, `UsageTrack` en cápsula degradada, `StatusBadge` en cápsula con símbolo, `EmptyState` con símbolo que respira sobre vidrio, `shimmer` para la carga, `hoverLift` para el hover.

## Tokens (implementados en `App/Ojito/Theme/`)

### Colores (modo oscuro)
| Token | Valor | Uso |
|---|---|---|
| `canvas` | `#0B0C10` | base del fondo vivo |
| `surface` / `surfaceHover` | blanco 4,5 % / 7 % | cards y paneles, hover |
| `surfaceSolid` | `#1F2024` | superficies con «Reducir transparencia» |
| `hairline` | blanco 7 % | filetes |
| `track` | blanco 8 % | pista de anillos y barras |
| `textPrimary` / `textSecondary` / `textTertiary` / `textMuted` | `#F5F5F7` / `#A1A1A6` / `#98989D` / `#C7C7CC` | |
| `accent` | `#0A84FF` | CPU, primario |
| `ok` / `warn` / `danger` | `#30D158` / `#FF9F0A` / `#FF453A` | estado y umbrales |
| `warnText` / `dangerText` / `downText` | `#FFB340` / `#FF6961` / `#FFB4AE` | texto sobre fondos de estado |
| `memory` / `disk` | `#BF5AF2` / `#64D2FF` | memoria, disco |
| `netIn` / `netOut` | `#64A8FF` / `#FF9F0A` | red |
| `Ambient.calm…downGlow` | ver `Theme.Ambient` | tonos del fondo vivo por estado |

Badges y chips: color de estado al 16 % de fondo (`badgeFillOpacity`). Alerta en superficie: brillo al 22 % (`alertGlowOpacity`) y filete al 35 % (`alertStrokeOpacity`).

### Tipografía
| Token | Tamaño / peso |
|---|---|
| `display` | 44 bold rounded (stats del resumen) |
| `metricHero` | 34 semibold rounded (CPU de la card) |
| `metricBig` | 26 semibold rounded (valor de gráficos) |
| `metricSmall` | 13 semibold rounded (porcentajes de anillos y barras) |
| `title` | 28 bold (encabezados) |
| `headline` | 20 semibold (estados vacíos) |
| `cardTitle` | 15 semibold |
| `body` / `bodyMedium` | 13 |
| `caption` | 12 |
| `small` | 11 |
| `overline` | 10,5 semibold, mayúsculas, tracking 0,8 (`overlineStyle()`) |
| `mono` | `.monospaced` 12 — IPs, imágenes Docker, unidades systemd |

Todos los números con dígitos monoespaciados.

### Espaciado y forma
- Padding de la ventana: 28. Gap entre secciones: 28. Gap entre cards: 16. Padding de card: 20.
- Radios continuos: card 20, panel 28, botón 10, chip/badge cápsula.
- Barras: alto 5 en cápsula. Anillos: 34 pt (card), 64 pt (resumen), 76 pt (Detalle), trazo 5–7.

## Comportamiento
- Umbrales de color de barras y anillos: < 75 `ok`, 75–89 `warn`, ≥ 90 `danger`. El número también cambia de color desde 75.
- Card: CPU grande con sparkline de los últimos 15 min, anillos de RAM y disco, red entrante/saliente, uptime y SO.
- Encabezado del Detalle: anillos de CPU (load average), memoria, disco y swap.
- Gráficos del Detalle: Swift Charts (`AreaMark` degradado + `LineMark` con interpolación monótona), 3 guías punteadas, sin ejes, punto de cabeza con brillo. El selector de rango (15 min / 1 h / 24 h / 7 d) cambia la ventana del historial; 7 d queda deshabilitado en la v1.
- Resumen del Detalle: responde, en este orden, ¿está bien?, ¿qué está exigido?, ¿por qué? y ¿cómo se compara con lo normal?; después va el detalle técnico. Bloques:
  1. **Veredicto**: titular en lenguaje llano con el color del estado («Todo en orden», «Necesita atención: N cosas», «Sin conexión desde hace X»), cada problema en una línea que dice qué pasa y por qué importa (con sus acciones), y una tira de datos: encendido, SO, núcleos, RAM total y antigüedad del dato.
  2. **Signos vitales** (protagonista): CPU, Memoria, Disco y Red en mosaicos con número `display`, veredicto contra el umbral de Ajustes («Holgado» por debajo del 75 % del umbral, «Exigido» por debajo del umbral, «Al límite» desde el umbral; Red solo se compara con su normal), «Normal: X» (mediana del historial hasta 24 h, con al menos 30 min de datos; `VitalBaseline`), flecha contra la normal y sparkline de 15 min con la normal punteada. Contexto: carga por núcleo y chips de robo del proveedor y espera de disco (≥ 5 %), memoria libre y swap, punto de montaje más lleno y «Se llena en ~N días» (advertencia por debajo de 14), tasas de entrada y salida.
  3. **Qué está consumiendo ahora**: los 3 procesos y los 3 contenedores con más CPU; cada mitad se oculta si no hay datos.
  4. **Tendencias**: gráficos con selector de rango. Después, el agente y las columnas de eventos y cargas.
- Card caída: reemplaza las métricas por el bloque «Sin respuesta» con «Encender» (solo si hay proveedor) y «Reintentar conexión».
- Ícono de la barra de menú: el personaje (`OjitoGlyph`, 18 pt, dibujado con `NSBezierPath` desde `docs/design/brand/glifos/`) pone la cara del peor estado. Cuerpo en `labelColor`; el LED va en `labelColor` en calma y conectando (imagen plantilla) y en el color de estado en atención y caído. `.bounce` con alerta nueva.
- «En vivo · hace N s»: el punto respira y se pone gris si pasaron más de 3 intervalos sin datos.

## Marca
**Concepto.** «Ojito, el personaje»: un servidor de vidrio con un solo ojo en forma de píldora, ranuras de rack arriba y un LED abajo. Mira los servidores por vos y pone cara según el peor estado. Tagline: «Te avisa antes que tus clientes.»

**Expresiones por estado** (`MascotExpression`):

| Estado | Expresión | Ojo | LED |
|---|---|---|---|
| `online` | `calma` | píldora abierta con pupila y brillo | `ok` |
| `attention` (incluye conexión rechazada) | `atencion` | párpado a media asta y ceja | `warn` (`danger` si cambió la llave) |
| `down` | `caido` | cerrado, con «z» | `danger` |
| `unknown` | `conectando` | píldora entrecerrada | gris |

**Paleta:** Petróleo `#0D3640`, Noche `#0B0C10`, Esclera `#F5F5F7`, LED `#30D158`, Ámbar `#FF9F0A`, Coral `#FF453A`.

**Piezas** (`App/Ojito/Brand/`, fuentes en `docs/design/brand/`; las coordenadas de los SVG son la fuente de verdad):
- Ícono de app: `App/Ojito/AppIcon.icon` (Icon Composer), 4 capas: fondo, cuerpo de vidrio (Liquid Glass), ojo y LED. En modo oscuro el fondo pasa a un degradado Petróleo → Noche. Es fijo: no cambia por estado.
- Glifo de la barra: `OjitoGlyph`, ver § Comportamiento.
- `OjitoMascot(expression:size:)`: solo `Shape`s (viewBox 100 del ícono). Cambia de cara con `Theme.Motion.state`; parpadea cada 4–7 s al azar solo si se ve, la ventana está activa y no hay «Reducir movimiento»; en calma la pupila sigue al puntero mientras pasa por encima.
- `Wordmark(size:)`: «ojito» en SF Pro Rounded Black; las dos «o» son anillos con pupila (la primera mira a la derecha, la última a la izquierda) y el punto de la «i» es el LED (`ok`) sobre una «ı». Todo se mide en proporción al tamaño de la fuente.

**Dónde se usa el personaje:** el estado vacío sin servidores del dashboard («Todavía no estoy mirando nada»), el wordmark y la versión en Preferencias › General › Acerca de, el ícono de app y el glifo de la barra. Los demás estados vacíos siguen con SF Symbols.

## Movimiento y rendimiento
Muchas animaciones, todas medidas y baratas. Se usan los tokens de `Theme.Motion` y ningún valor suelto.

| Momento | Efecto | Token |
|---|---|---|
| Número que cambia (CPU, RAM, tasas, contadores) | `.contentTransition(.numericText(value:))` | `state` |
| Barra de uso | ancho y color interpolados | `state` |
| Cambio de estado (punto, badge) | color + `.contentTransition(.symbolEffect(.replace))` | `state` |
| Servidor caído | `.symbolEffect(.pulse)` en el punto, solo mientras se ve | sistema |
| Alerta nueva | `.symbolEffect(.bounce)` una vez en el ícono | sistema |
| Hover de card | `hoverLift`: escala 1,012 + sombra | `tap` |
| Aparición de cards, filas y secciones del Detalle | opacidad + escala 0,97 + 8 pt, escalonado con `Motion.stagger` | `layout` |
| Card → Detalle | `matchedGeometryEffect` de la superficie (`heroSource`) | `hero` |
| Selector de rango | indicador de vidrio que se funde (`glassEffectID`) | `emphasis` |
| Fondo vivo | deriva del `MeshGradient` a 15 fps; cambio de tono por estado | `mood` |
| Carga (sin snapshot) | `redacted` + `shimmer` (solo mientras carga) | `shimmer` |
| Anillos y barras | trazo interpolado | `state` |
| Alertas nuevas | `.wiggle` en la campana de la sidebar y el aviso del popover; `.bounce` en la stat de alertas | sistema |
| Estados vacíos, punto «en vivo», servidor caído | `.breathe` / `.pulse`, solo mientras se ve | sistema |
| Bloque rojo de caído / métricas | transición `.blurReplace` | `state` |
| Gráficos | entra el punto nuevo; la serie no se re-anima entera | `state` |
| Acción en curso (reiniciar, reboot) | `.symbolEffect(.rotate)` en el botón; al terminar, `.bounce` + `.sensoryFeedback(.success)` | `emphasis` |
| Popover y sheets | transiciones del sistema | sistema |

**Presupuestos** (se miden en V1 y en cada PR que toque `App/`):
- Ventana cerrada, en reposo: < 2% de CPU. Dashboard abierto y quieto: < 5%. RAM: < 150 MB con 4 servidores.
- Animaciones y scroll sin hitches a 120 Hz (Instruments, plantilla SwiftUI).

**Reglas:**
- El fondo vivo usa `TimelineView(.animation(minimumInterval:paused:))`, pausado si la ventana no se ve, no está activa o hay «Reducir movimiento». Un poll no lo redibuja: `StoreAmbientBackground` le pasa solo el `AmbientMood`.
- Nada animándose en vistas ocultas. `repeatForever` y `phaseAnimator` solo en vistas visibles; para todo lo repetitivo van primero los efectos de símbolo (los dibuja el sistema).
- Un solo reloj: `TimelineView(.periodic(from: .now, by: 1))` para «hace N s», y solo con la vista visible. Nada de `Timer` por vista.
- Observation granular: cada card lee solo su snapshot. Las subvistas chicas reciben valores, no el store entero.
- Gráficos: hasta ~300 puntos visibles (downsample del historial) y escalas fijas, para que no salten.
- Formatters estáticos y reutilizados. Sin `AnyView` y sin `GeometryReader` dentro de grillas o filas. `drawingGroup()` solo si Instruments lo justifica.
- Con «Reducir movimiento» (`accessibilityReduceMotion`), las transiciones pasan a opacidad y no hay efectos repetitivos.
