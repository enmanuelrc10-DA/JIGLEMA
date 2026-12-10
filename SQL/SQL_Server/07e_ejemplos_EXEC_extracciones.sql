/* JIGLEMA | Punto 3. Ejemplos de EXEC y exportacion de las muestras CSV.
   Ejecutar cada EXEC por separado. Requiere 01-05 y 06b instalados.

   Exportar un CSV con encabezados y sin filas de subtotales (sqlcmd,
   desde una terminal; -s"," separa columnas, -W quita espacios de relleno,
   -I activa QUOTED_IDENTIFIER y SET NOCOUNT ON evita la linea "(n rows)"):

   sqlcmd -S localhost -d JIGLEMA -E -I -W -s"," -w 65535 ^
     -Q "SET NOCOUNT ON; EXEC dbo.usp_A1_DetalleVentas @Desde='20260101',@Hasta='20261231';" ^
     -o Evidencias\extracciones\A1_detalle_ventas.csv

   sqlcmd agrega una fila de guiones bajo el encabezado: borrarla (o en SSMS
   usar Resultados > clic derecho > "Guardar resultados como..." CSV con
   "Incluir encabezados de columna" activado en Opciones de consulta).
   Con DBeaver: Exportar resultado > CSV, con encabezado, sin totales.
   El validador 08b_validacion_punto3_4.py genera los cinco CSV sin pasos
   manuales.
*/
USE JIGLEMA;
GO
-- A1: una fila por linea vendida en 2026 (112 filas con la carga 05)
EXEC dbo.usp_A1_DetalleVentas @Desde = '20260101', @Hasta = '20261231';
GO
-- A2: una fila por mes y categoria (12 x 10 = 120 filas)
EXEC dbo.usp_A2_SerieMensualCategoria @Anio = 2026;
GO
-- A3: foto de clientes al 30 de junio de 2026 (16 clientes registrados)
EXEC dbo.usp_A3_PerfilClientesCorte @FechaCorte = '20260630';
GO
-- A3 con otra fecha: el pedido 4 (cancelado el 9 de febrero) cuenta al corte del 8
EXEC dbo.usp_A3_PerfilClientesCorte @FechaCorte = '20260208';
GO
-- A4: todos los pares de SKU comprados juntos (202 pares)
EXEC dbo.usp_A4_CanastaParesSKU;
GO
-- A4 solo con pares repetidos en dos o mas pedidos (1 par)
EXEC dbo.usp_A4_CanastaParesSKU @MinPedidos = 2;
GO
-- A5: seis controles de calidad (todos en 0 con la carga 05)
EXEC dbo.usp_A5_CalidadDatos;
GO
