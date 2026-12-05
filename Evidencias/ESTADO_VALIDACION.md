# Estado de validación · Punto 2

**Este documento no acredita una ejecución de SQL Server.**

| Actividad | Estado real |
|---|---|
| Revisión del enunciado, scripts 01–05 y chat compartido | Realizada. |
| Diez procedimientos R1–R10 | Escritos; pendientes de instalación y ejecución en SQL Server. |
| Conservación de contribuciones ajenas | Verificada por comparación binaria con la copia ZIP recibida de GitHub. |
| Revisión estática | Estructura de lotes, delimitadores, diez SP, permisos y dependencias revisados. No equivale a compilación T-SQL. |
| Referencia independiente de carga | Calculada desde 05 con Decimal; coincide con 31 pedidos, 112 líneas, 175 unidades y 7.231,13 de ingreso. |
| Costo y utilidad esperados | 4.027,84 y 3.203,29 respectivamente, calculados fuera de SQL Server. |
| Script de pruebas de la carga | Preparado. No ejecutado en SQL Server. |
| Fixtures de casos límite | Preparados con ROLLBACK. No ejecutados en SQL Server. |
| Rendimiento y permisos de usuario | Pendiente medir en SQL Server. |
| Dos exportaciones reales CSV | Pendientes. No se entregan CSV simulados como evidencia. |
| Pedido PDF desde cliente SQL | Pendiente. |
| Publicación en GitHub | Consultar la rama `glenda/reportes-comerciales` y su propuesta de integración; ejecución SQL todavía pendiente. |

## Registro que debe completarse al ejecutar

Guardar la salida de `07_pruebas_reportes.sql`, incluyendo FechaEjecucion, BaseDatos, VersionSQLServer, Caso, Esperado, Obtenido y Resultado. Si hay error, conservar el mensaje y corregir antes de marcar la prueba como superada.

Para 07b, guardar el resultado de cada comprobación y la confirmación de ROLLBACK y de 36 pedidos originales. Las entradas artificiales están limitadas a una copia de pruebas. No son nuevas operaciones del comercio.

Archivos reales por adjuntar después de ejecutar:

- `validacion_SQL_Server.txt`: salida original completa de 07 y 07b, con fecha y versión.
- `R4_evolucion_mensual_2026.csv`: doce filas y encabezados.
- `R7_rentabilidad_2026.csv`: cuarenta y tres filas y encabezados, si la carga no cambió.
- `pedido_1.pdf`: encabezado y líneas del pedido, exportado o impreso desde cliente SQL.

Para integrar la contribución: crear una rama como `glenda/reportes-comerciales`, agregar solo los archivos nuevos de este componente y proponer su integración mediante Pull Request. No reemplazar 06 o 07 de otro integrante si aparecen después; conservar nombres separados y resolver la integración con el estado más reciente.
