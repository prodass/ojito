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
| Espacio | ≤ 15 MB en 30 días | Cerca de 50 MB: mirá cuál de `m-*` o `e-*` crece |
| `full` | No existe | Existe: llegó al tope de 50 MB y dejó de escribir; se libera solo al purgar lo de más de 30 días |
| Último dato | Segundos Unix de hace ≤ 2 min | Más de 10 min: «Sin datos nuevos». Revisá que `cron` esté activo y probá `sh ~/.local/share/ojito/recorder.sh check` |

## Archivos

Todo vive en `~/.local/share/ojito/` (carpetas 0700, archivos 0600) más una línea en el crontab del usuario. «Desinstalar» en Ajustes quita las dos cosas.
