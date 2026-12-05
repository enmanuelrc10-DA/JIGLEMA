/* Punto 2 | Casos aislados en una COPIA de pruebas de JIGLEMA.
   Requiere 01-06 y la carga original. No ejecutar durante operaciones de otros.
   Inserta fixtures mediante DML de control permitido por el enunciado.
   SIEMPRE ROLLBACK: no persisten pedidos, cambios ni filas de auditoria.
   Los IDENTITY pueden dejar huecos aunque se revierta la transaccion.
   Son entradas artificiales de prueba analitica; NO son compras reales ni
   evidencia obtenida hasta ejecutar este archivo en SQL Server.
*/
USE JIGLEMA;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;
IF @@TRANCOUNT<>0 THROW 51100,'Ejecutar sin una transaccion externa abierta.',1;
IF (SELECT COUNT(*) FROM dbo.PEDIDOS)<>36
    THROW 51101,'Requiere una copia de la carga original de 36 pedidos.',1;
DROP TABLE IF EXISTS #CL_R1,#CL_R4,#CL_R7,#CL_R9,#CL_R8;

CREATE TABLE #CL_R1(IdCliente INT,Cliente VARCHAR(150),MontoComprado DECIMAL(28,2),CantidadPedidos INT,ProductosDistintos INT);
CREATE TABLE #CL_R4(InicioMes DATE,VentasNetas DECIMAL(28,2),Pedidos INT,TicketPromedio DECIMAL(28,4));
CREATE TABLE #CL_R7(IdProducto INT,NombreProducto VARCHAR(150),IdCategoria INT,NombreCategoria VARCHAR(80),Unidades BIGINT,IngresoNeto DECIMAL(28,2),CostoHistorico DECIMAL(28,2),UtilidadBruta DECIMAL(28,2));
CREATE TABLE #CL_R9(InicioMes DATE,VentasNetas DECIMAL(28,2),VentasMesAnterior DECIMAL(28,2),VariacionAbsoluta DECIMAL(28,2),VariacionPorcentual DECIMAL(28,4));
CREATE TABLE #CL_R8(IdCliente INT,Cliente VARCHAR(150),FechaRegistro DATETIME2,Estado VARCHAR(10));

DECLARE @Cliente INT=(SELECT IdCliente FROM dbo.CLIENTES WHERE Identificacion='1-1000-2000');
DECLARE @Direccion INT=(SELECT MIN(IdDireccion) FROM dbo.DIRECCIONES_CLIENTE WHERE IdCliente=@Cliente);
DECLARE @ClienteNC INT=(SELECT IdCliente FROM dbo.CLIENTES WHERE Identificacion='1-1592-2176');
DECLARE @DireccionNC INT=(SELECT MIN(IdDireccion) FROM dbo.DIRECCIONES_CLIENTE WHERE IdCliente=@ClienteNC);
DECLARE @VarA INT=(SELECT IdVariante FROM dbo.VARIANTES_PRODUCTO WHERE SKU='CAM01-ROJ-XL');
DECLARE @VarB INT=(SELECT IdVariante FROM dbo.VARIANTES_PRODUCTO WHERE SKU='CAM01-ROJ-XS');
DECLARE @Producto INT=(SELECT IdProducto FROM dbo.VARIANTES_PRODUCTO WHERE IdVariante=@VarA);
DECLARE @Pedido INT,@NetoAntes DECIMAL(28,2),@CostoAntes DECIMAL(28,2),@NetoDespues DECIMAL(28,2),@CostoDespues DECIMAL(28,2);
IF @Cliente IS NULL OR @Direccion IS NULL OR @VarA IS NULL OR @VarB IS NULL
    THROW 51102,'No se encontraron las claves de la carga original.',1;

BEGIN TRY
    BEGIN TRANSACTION;
    -- Venta en diciembre anterior: 2 SKU del MISMO producto, neto 100,
    -- costo 120, perdida bruta 20 y envio 20 (total pagadero 120).
    INSERT dbo.PEDIDOS(IdCliente,IdDireccion,FechaPedido,EstadoPedido,Subtotal,DescuentoTotal,CostoEnvio,Total,
        ProvinciaEntrega,CantonEntrega,DistritoEntrega,DireccionExactaEntrega)
    SELECT @Cliente,@Direccion,'2025-12-31T23:59:59.9999999','Confirmado',100,0,20,120,
        Provincia,Canton,Distrito,DireccionExacta FROM dbo.DIRECCIONES_CLIENTE WHERE IdDireccion=@Direccion;
    SET @Pedido=SCOPE_IDENTITY();
    INSERT dbo.DETALLE_PEDIDO(IdPedido,IdVariante,Cantidad,PrecioUnitario,CostoUnitario,DescuentoUnitario,SubtotalLinea)
    VALUES(@Pedido,@VarA,1,50,60,0,50),(@Pedido,@VarB,1,50,60,0,50);

    INSERT #CL_R1 EXEC dbo.usp_R1_TopClientes @Desde='20251231',@Hasta='20251231';
    IF (SELECT COUNT(*) FROM #CL_R1)<>1 OR NOT EXISTS
        (SELECT 1 FROM #CL_R1 WHERE CantidadPedidos=1 AND ProductosDistintos=1 AND MontoComprado=100)
        THROW 51103,'R1 cuenta SKU como productos o duplica el encabezado.',1;
    INSERT #CL_R4 EXEC dbo.usp_R4_EvolucionMensual @Anio=2025;
    IF NOT EXISTS(SELECT 1 FROM #CL_R4 WHERE InicioMes='20251201' AND VentasNetas=100 AND Pedidos=1 AND TicketPromedio=100)
        THROW 51104,'R4 incluyo envio o excluyo la ultima fraccion del dia.',1;
    INSERT #CL_R7 EXEC dbo.usp_R7_RentabilidadProducto @Desde='20250101',@Hasta='20251231';
    IF (SELECT SUM(UtilidadBruta) FROM #CL_R7)<>-20
        THROW 51109,'R7 no conserva la perdida bruta de la venta aislada.',1;
    TRUNCATE TABLE #CL_R7;
    INSERT #CL_R9 EXEC dbo.usp_R9_ComparacionMensual @Anio=2026;
    IF NOT EXISTS(SELECT 1 FROM #CL_R9 WHERE InicioMes='20260101' AND VentasMesAnterior=100 AND VariacionAbsoluta=299.50 AND VariacionPorcentual=299.5000)
        THROW 51105,'R9 no compara enero contra diciembre del anio anterior.',1;

    -- Pendiente y cancelado con importes grandes: no pueden aumentar ventas.
    INSERT dbo.PEDIDOS(IdCliente,IdDireccion,FechaPedido,EstadoPedido,Subtotal,DescuentoTotal,CostoEnvio,Total,
        ProvinciaEntrega,CantonEntrega,DistritoEntrega,DireccionExactaEntrega)
    SELECT @Cliente,@Direccion,'20260110','Pendiente',1000,0,0,1000,
        Provincia,Canton,Distrito,DireccionExacta FROM dbo.DIRECCIONES_CLIENTE WHERE IdDireccion=@Direccion;
    SET @Pedido=SCOPE_IDENTITY();
    INSERT dbo.DETALLE_PEDIDO(IdPedido,IdVariante,Cantidad,PrecioUnitario,CostoUnitario,DescuentoUnitario,SubtotalLinea)
    VALUES(@Pedido,@VarA,1,1000,10,0,1000);
    INSERT dbo.PEDIDOS(IdCliente,IdDireccion,FechaPedido,EstadoPedido,Subtotal,DescuentoTotal,CostoEnvio,Total,
        ProvinciaEntrega,CantonEntrega,DistritoEntrega,DireccionExactaEntrega)
    SELECT @ClienteNC,@DireccionNC,'20260110','Cancelado',2000,0,0,2000,
        Provincia,Canton,Distrito,DireccionExacta FROM dbo.DIRECCIONES_CLIENTE WHERE IdDireccion=@DireccionNC;
    SET @Pedido=SCOPE_IDENTITY();
    INSERT dbo.DETALLE_PEDIDO(IdPedido,IdVariante,Cantidad,PrecioUnitario,CostoUnitario,DescuentoUnitario,SubtotalLinea)
    VALUES(@Pedido,@VarB,1,2000,10,0,2000);
    TRUNCATE TABLE #CL_R4;
    INSERT #CL_R4 EXEC dbo.usp_R4_EvolucionMensual @Anio=2026;
    IF (SELECT SUM(VentasNetas) FROM #CL_R4)<>7231.13 OR (SELECT SUM(Pedidos) FROM #CL_R4)<>31
        THROW 51106,'Pendientes o cancelados contaminaron ventas.',1;
    INSERT #CL_R8 EXEC dbo.usp_R8_ClientesSinCompras @Modo='NUNCA';
    IF NOT EXISTS(SELECT 1 FROM #CL_R8 WHERE IdCliente=@ClienteNC)
        THROW 51110,'R8 elimino a un cliente que solo tiene una compra cancelada.',1;

    INSERT #CL_R7 EXEC dbo.usp_R7_RentabilidadProducto @Desde='20260101',@Hasta='20261231';
    SELECT @NetoAntes=SUM(IngresoNeto),@CostoAntes=SUM(CostoHistorico) FROM #CL_R7;
    UPDATE dbo.PRODUCTOS SET PrecioVenta=PrecioVenta*2,Costo=Costo*3 WHERE IdProducto=@Producto;
    TRUNCATE TABLE #CL_R7;
    INSERT #CL_R7 EXEC dbo.usp_R7_RentabilidadProducto @Desde='20260101',@Hasta='20261231';
    SELECT @NetoDespues=SUM(IngresoNeto),@CostoDespues=SUM(CostoHistorico) FROM #CL_R7;
    IF @NetoAntes<>@NetoDespues OR @CostoAntes<>@CostoDespues
        THROW 51107,'Cambiar el catalogo altero la rentabilidad historica.',1;

    ROLLBACK TRANSACTION;
    IF (SELECT COUNT(*) FROM dbo.PEDIDOS)<>36
        THROW 51108,'No se restauro el numero inicial de pedidos.',1;
    SELECT SYSDATETIME() AS FechaEjecucion,@@VERSION AS VersionSQLServer,
        'PASS' AS Resultado,'Fixtures revertidos; 36 pedidos originales' AS Reversion,
        'SKU/producto, envio, perdida, fin de dia, diciembre/enero, estados y precios historicos' AS Casos;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
DROP TABLE #CL_R1,#CL_R4,#CL_R7,#CL_R9,#CL_R8;
GO
