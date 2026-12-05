# Estado de validación · Punto 2

**Ejecución real completada: PASS.**

- Motor: Microsoft SQL Server 2019 Developer, 15.0.4510.2, Linux x64.
- Fecha: 5 de diciembre de 2026, 00:44:20–00:44:41, Costa Rica (06:44 UTC).
- Commit ejecutado: `5ef814ef9ccf40e955d6f14cc2bfc75b17f27957`.
- [Registro verificable de GitHub Actions #2](https://github.com/enmanuelrc10-DA/JIGLEMA/actions/runs/47490457220).
- [Paquete original de Actions](https://github.com/enmanuelrc10-DA/JIGLEMA/actions/runs/47490457220/artifacts/15919658943).
- Copia permanente en esta rama: `Evidencias/JIGLEMA-ejecucion-SQL-2.zip`.
- SHA256 ZIP: `7d47e8698e4d98abc87bb01fcc3f29a6568e66421f48e350e9b91c19b20320dd`.

| Comprobación | Resultado observado |
|---|---|
| Scripts originales 01–05 | Ejecutados en una base aislada; archivos conservados sin cambios. |
| Diez SP R1–R10 y ejemplos EXEC | Instalados y ejecutados correctamente. |
| Conciliación y parámetros (07) | 13 grupos PASS, incluidos los diez reportes y 11 parámetros inválidos rechazados. |
| Casos límite (07b) | PASS: producto/SKU, envío, pérdida bruta, fin de día, diciembre/enero, estados y precios históricos. ROLLBACK confirmó 36 pedidos originales. |
| Rol de reportes | Los diez SP ejecutados como usuario sin login con solo el rol; SELECT directo a CLIENTES denegado (229); usuario temporal eliminado. |
| Integridad de base | DBCC CHECKDB terminó sin errores. |
| Exportaciones reales | CSV R1–R10; R4 contiene 12 filas; R7 contiene 43. PDF del pedido 1 desde las cuatro salidas reales del SP operativo. |
| Respaldo | `JIGLEMA_validada.bak`; BACKUP WITH CHECKSUM y RESTORE VERIFYONLY WITH CHECKSUM correctos. |
| Lecturas y tiempos | R2/R7 capturados en `08_permisos_e_IO.log`; sin planes reales ni ensayo de volumen. |
| Auditoría de descarga | ZIP, todas las evidencias y todos los SQL cotejados contra sus SHA256. |

## Cifras conciliadas con las salidas del motor

31 pedidos válidos, 175 unidades; ingreso neto **7.231,13**, costo histórico **4.027,84** y utilidad bruta **3.203,29**, en unidades monetarias. Los 36 pedidos totales incluyen cinco cancelados. No se asigna moneda porque el modelo no la define.

## Contenido del paquete

`resultado.json` identifica fecha, motor, commit, run, EXEC, filas y SHA256. Los `.log` conservan la salida original de cada etapa, incluidas las pruebas 07/07b, permisos/IO e integridad y verificación del respaldo. Se incluyen diez CSV de reportes, cuatro CSV del pedido, `pedido_1.pdf`, el `.bak` y el log del servidor.

El primer intento falló con Msg 1934 durante la carga por QUOTED_IDENTIFIER. Se corrigió la conexión del ejecutor con `sqlcmd -I`; no se editaron los scripts del módulo operativo. La advertencia de eliminación de NULL en agregados se conserva y no impidió ninguna comprobación.

El motor de pruebas fue temporal y no estuvo conectado a la computadora del módulo operativo. El respaldo fue verificado, pero no restaurado después en el equipo local. Para restaurarlo en otro SQL Server, seguir la sección 10 del README y utilizar una base nueva.
