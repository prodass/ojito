# Grabador del servidor: diagnóstico

El grabador registra el servidor cada 2 min aunque Ojito esté cerrado. Formato y comandos de instalación: `docs/tasks/H3.md`.

## Dónde ver su estado

- **Ajustes → Servidores**, fila «Grabador»: Ojito lo calcula cada 2 min con lo mismo que el comando de abajo.
- **«Ampliar»** (7 días, 30 días, 1 año): una franja «Grabador detenido» marca cualquier rato sin registro.
- **Por SSH**, en solo lectura:

```sh
h=~/.local/share/ojito; d=$h/data; sha256sum < $h/recorder.sh; crontab -l | grep -c ojito/recorder.sh; du -sh $d; ls $d/full 2>/dev/null; tail -n 1 $d/m-* | cut -d' ' -f2
```

## Cómo leerlo

| Salida | Sano | Si no |
|---|---|---|
| Hash | El del `recorder.sh` de esta versión de Ojito | Otra versión: «Hay una versión nueva». Desconocido: «Modificado por fuera de Ojito», alerta de seguridad; revisá quién lo cambió antes de reinstalar |
| Cron | `1` | `0`: «Falta la línea de cron», el grabador no corre. «Reinstalar» la vuelve a poner |
| Espacio | ≤ 15 MB en 30 días | Presupuestos separados: 40 MB para métricas (`m-*`) y 10 MB para eventos (`e-*`). Antes de medir, comprime los días anteriores. Al pasarse, borra solo los archivos más viejos de esa clase, nunca el de hoy ni el más reciente de los días anteriores |
| `full` | No existe | Existe: dice qué clase dejó de escribir (`m`, `e` o `m e`) porque el archivo del día solo ya superó su presupuesto. Un evento ruidoso nunca detiene las métricas. Se libera al cambiar el día |
| Último dato | Segundos Unix de hace ≤ 2 min | Más de 10 min: «Sin datos nuevos». Revisá que `cron` esté activo y probá `sh ~/.local/share/ojito/recorder.sh check` |

## Archivos

Todo vive en `~/.local/share/ojito/` (carpetas 0700, archivos 0600) más una línea en el crontab del usuario. «Desinstalar» en Ajustes quita las dos cosas.

## Límites conocidos

- **Puertos con muchas conexiones (F11 de la revisión de Fable, aceptado):** el grabador lee `/proc/net/tcp` y `tcp6` enteros, que listan todas las conexiones y no solo las que escuchan. Medido por Fable en modo `record`: 3 ms sin conexiones, 15 ms con 5 000 conexiones locales (10 002 líneas) y 51 ms con 20 000 (40 002 líneas). En un proxy con decenas de miles de conexiones la corrida pasa varias veces el objetivo de 30 ms cada 2 min. Se acepta porque la alternativa (`ss -ltnH` y `ss -lunH`) suma dos procesos fijos por corrida.
- **Journal recortado:** cada corrida guarda hasta 200 líneas de ingresos y cuentas, 50 fallos de `sshd` y 40 errores del kernel y de systemd. Las líneas de `sshd` se clasifican por la primera palabra del mensaje, así un nombre de usuario con «Accepted» no entra entre los ingresos. Las líneas `(command continued)` de `sudo` se descartan porque llevan los argumentos. Lo que pasa de esos topes queda contado en un aviso `o journal <clase> N` y sigue en el journal del servidor mientras dure su retención.
- **Corrida fallida:** si el disco del servidor se llena, el grabador no pisa su línea base, no lee el journal y sale con 1; la corrida siguiente con espacio sigue desde donde estaba.
