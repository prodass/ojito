Objetivo: barra más liviana, detener/iniciar contenedores y un Resumen del servidor pensado como reporte para un gerente de IT.
Rama: prodass/tablero-servidor · entrega: un PR (ask-on-risk) · tests: `swift test` (swift-testing); UI validada con `--mock`.

## Specs

- S1 Barra: "El nav del header lo veoy muy grande, ademas dentro de un servidor los iconos se ven muy agrupados". Controles más chicos y con aire entre grupos; sin el botón Snapshot deshabilitado; en el detalle no se repite «Agregar servidor».
- S2 Contenedores: "Me gustaria poder apagar contenedores." Detener un contenedor en marcha e iniciar uno detenido, con confirmación al detener, por `ShellQuote`, igual que reiniciar.
- S3 Desglose de CPU: el snapshot expone robo (steal) e espera de disco (iowait) en % para dar el primer indicio en un VPS.
- S4 Resumen: "Los signos vitales que son practicamente lo mas importante no tiene mucha importancia, siento que no dicen nada. Me gustaria que lo analices como si fueras un gestor de redes y servidores que le esta reportando el estado a un gerente IT, que tiene idea pero que no sabe tanto. Que le importa, que es necesario que sepa. Ademas tener la mayor cantidad de informacion posible como para tener un primer indicio cuando algo sale mal. Que este bien ordenado y presentado."
- S5 Notificación sin logo: caché de usernoted; sin cambio de código (comando de reparación dado al usuario).

## Tasks

- T3 · S3 · inline · hecho · 1d1a622
- T4 · S4 · delegado (writer opus; motivo: paralelo con T1/T2, superficies disjuntas) · hecho, pendiente OK visual del usuario con --mock
- T1 · S1 · inline · hecho · d424e51
- T2 · S2 · inline · hecho · 7e34a49 (RED: stopContainer inexistente; GREEN: 714 tests)

## Log

- L1 (2026-11-29) Pedido original: header grande e íconos agrupados en el detalle; notificaciones sin logo; poder apagar contenedores; rediseño de la vista principal del servidor para un gerente IT; analizar con prioridad si Ojito disparó el CPU de smx_prod.
- L2 CPU smx_prod: el `ps` pegado muestra promedio de vida (las filas 100%/400% son el propio ps); Alloy es el mayor consumidor sostenido; Ojito no deja procesos residentes. Pedido al usuario `top -b -n1`, `vmstat 1 5` y conteo de logins SSH.
- L3 Notificación: bundle instalado con CFBundleIconName y AppIcon.icns válidos → caché de usernoted.
- L4 T1/T2/T3 verdes: swift test 714, bundle Debug sin warnings nuevos. «Agregar servidor» queda solo icono y solo en la lista; Snapshot deshabilitado eliminado.
- L5 T4 entregado por el writer (RED VitalBaseline sin símbolo → GREEN 7 tests). Parent agregó cpuBreakdown al mock y .processes al Resumen (un ps cada 10 s solo con el Resumen abierto). 721 tests, bundle Debug sin warnings.
- L6 (2026-11-29) Pedidos: «En los discos, la barra no marca correctamente lo que se esta usando y lo libre»; signos vitales arriba y atención + consumo en dos columnas; Tendencias ampliable con historial; header bugeado; terminal rápida en cada servidor del menú. Hecho: df Disponible (ecea2bd), layout (289f1d4), barra compacta (37579d4), menú (675d1ac), historial ampliado (20e6a09, 361bfff).
- L7 «Si no hay nada, pone en el header que esta todo bien, bien minimalista y nada mas.» Hecho (6fb0a7b). Historial en el servidor: se analiza aparte.
