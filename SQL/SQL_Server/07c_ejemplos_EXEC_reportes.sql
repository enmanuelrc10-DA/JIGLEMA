/* JIGLEMA | Punto 2. Ejemplos para demostracion y exportacion real.
   Ejecutar cada EXEC por separado para conservar su encabezado y resultado.
   La base debe estar cargada y el script 06 instalado.
*/
USE JIGLEMA;
GO
EXEC dbo.usp_R1_TopClientes @Desde='20260101',@Hasta='20261231';
GO
EXEC dbo.usp_R2_MatrizClienteCategoria @Desde='20260101',@Hasta='20261231';
GO
EXEC dbo.usp_R3_VentasMensualesMarca @Anio=2026;
GO
-- Exportar esta salida real como Evidencias/R4_evolucion_mensual_2026.csv
EXEC dbo.usp_R4_EvolucionMensual @Anio=2026;
GO
EXEC dbo.usp_R5_ProductosMasVendidos @Desde='20260101',@Hasta='20261231';
GO
EXEC dbo.usp_R6_InventarioCritico @SoloActivos=0;
GO
-- Exportar esta salida real como Evidencias/R7_rentabilidad_2026.csv
EXEC dbo.usp_R7_RentabilidadProducto @Desde='20260101',@Hasta='20261231';
GO
EXEC dbo.usp_R8_ClientesSinCompras @Modo='NUNCA';
GO
EXEC dbo.usp_R8_ClientesSinCompras @Modo='PERIODO',@Desde='20260301',@Hasta='20260331';
GO
EXEC dbo.usp_R9_ComparacionMensual @Anio=2026;
GO
EXEC dbo.usp_R10_ResumenPedidos @Desde='20260101',@Hasta='20261231',@Estado=NULL;
GO
EXEC dbo.usp_R10_ResumenPedidos @Estado='Cancelado';
GO
-- SP ya existente: imprimir/exportar desde cliente SQL encabezado y lineas
-- del pedido 1 como Evidencias/pedido_1.pdf. No programar otro SP.
EXEC dbo.usp_Pedido_Obtener @IdPedido=1;
GO
