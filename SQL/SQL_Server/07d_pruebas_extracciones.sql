/* JIGLEMA | Punto 3. Comprobaciones reproducibles de A1-A5.
   Ejecutar despues de 06 y 06b, sobre la carga original 05 SIN operaciones
   posteriores (antes de 07e, que si agrega pedidos de prueba).
   Las comprobaciones que necesitan datos aislados (A3, A4, A5) los crean
   dentro de una transaccion que SIEMPRE se revierte: no persiste nada y no
   se desactiva ninguna restriccion. Los IDENTITY pueden quedar con huecos.
   Cada caso registra Esperado / Obtenido / Resultado; al final, si hay
   algun FAIL, el script termina con error (sqlcmd -b devuelve codigo 1).
   Las cifras esperadas vienen de Documentacion/referencia_punto3/
   referencia_punto3.json (calculadas desde 05; no son salidas ya obtenidas).
*/
USE JIGLEMA;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;
IF @@TRANCOUNT <> 0 THROW 51300, 'Ejecutar sin una transaccion externa abierta.', 1;
IF (SELECT COUNT(*) FROM dbo.PEDIDOS) <> 36
 OR (SELECT COUNT(*) FROM dbo.CATEGORIAS) <> 10
 OR (SELECT COUNT(*) FROM dbo.CLIENTES) <> 20
 OR (SELECT COUNT(*) FROM dbo.VARIANTES_PRODUCTO) <> 130
    THROW 51301, 'La base no coincide con la carga 05 original. Usar una copia recien cargada (01-06b).', 1;

DROP TABLE IF EXISTS #Pruebas, #A1, #R4, #A2, #R2, #A3a, #A3b, #A3c, #A4, #A5, #SkuPrueba;
CREATE TABLE #Pruebas (Id INT IDENTITY(1,1), Caso VARCHAR(80), Esperado VARCHAR(200),
                       Obtenido VARCHAR(200), Resultado CHAR(4));

-- Contratos de salida que se reutilizan en todo el script
CREATE TABLE #A1 (IdPedido INT, IdLinea INT, FechaPedido DATETIME2, FechaVenta DATE, EstadoPedido VARCHAR(20),
    IdCliente INT, SKU VARCHAR(40), IdProducto INT, IdCategoria INT, Categoria VARCHAR(80), IdMarca INT,
    Marca VARCHAR(80), Cantidad INT, PrecioUnitario DECIMAL(12,2), DescuentoUnitario DECIMAL(12,2),
    DescuentoLinea DECIMAL(12,2), IngresoNeto DECIMAL(12,2), IdProductoPromocion INT);
CREATE TABLE #R4 (InicioMes DATE, VentasNetas DECIMAL(28,2), Pedidos INT, TicketPromedio DECIMAL(28,4));
CREATE TABLE #A2 (inicio_mes DATE, id_categoria INT, unidades INT, ingreso_neto DECIMAL(28,2));
CREATE TABLE #R2 (IdCliente INT, Cliente VARCHAR(150), C1 DECIMAL(28,2), C2 DECIMAL(28,2), C3 DECIMAL(28,2),
    C4 DECIMAL(28,2), C5 DECIMAL(28,2), C6 DECIMAL(28,2), C7 DECIMAL(28,2), C8 DECIMAL(28,2),
    C9 DECIMAL(28,2), C10 DECIMAL(28,2));
CREATE TABLE #A3a (FechaCorte DATE, IdCliente INT, FechaRegistro DATE, DiasDesdeRegistro INT,
    DiasDesdeUltimaCompra INT, NumeroPedidos INT, MontoAcumulado DECIMAL(28,2));
SELECT * INTO #A3b FROM #A3a WHERE 1 = 0;
SELECT * INTO #A3c FROM #A3a WHERE 1 = 0;
CREATE TABLE #A4 (SKU_A VARCHAR(40), SKU_B VARCHAR(40), PedidosConPar INT);
CREATE TABLE #A5 (IdControl INT, Control VARCHAR(60), Poblacion VARCHAR(150), RegistrosEvaluados INT,
    RegistrosConIncidencia INT, PorcentajeIncidencia DECIMAL(7,4), ProtegidoPor VARCHAR(150));
GO

/* =====================================================================
   0. Granularidad y tipos: una sola tabla de salida con tipos nativos.
   sys.dm_exec_describe_first_result_set_for_object lee el contrato real.
   ===================================================================== */
DECLARE @Contrato TABLE (Sp SYSNAME, Columna SYSNAME, Tipo VARCHAR(40));
INSERT @Contrato VALUES
 ('usp_A1_DetalleVentas','FechaPedido','datetime2(7)'), ('usp_A1_DetalleVentas','FechaVenta','date'),
 ('usp_A1_DetalleVentas','PrecioUnitario','decimal(12,2)'), ('usp_A1_DetalleVentas','IngresoNeto','decimal(12,2)'),
 ('usp_A2_SerieMensualCategoria','inicio_mes','date'), ('usp_A2_SerieMensualCategoria','unidades','int'),
 ('usp_A2_SerieMensualCategoria','ingreso_neto','decimal(28,2)'),
 ('usp_A3_PerfilClientesCorte','FechaCorte','date'), ('usp_A3_PerfilClientesCorte','DiasDesdeUltimaCompra','int'),
 ('usp_A3_PerfilClientesCorte','MontoAcumulado','decimal(28,2)'),
 ('usp_A4_CanastaParesSKU','SKU_A','varchar(40)'), ('usp_A4_CanastaParesSKU','PedidosConPar','int'),
 ('usp_A5_CalidadDatos','RegistrosEvaluados','int'), ('usp_A5_CalidadDatos','PorcentajeIncidencia','decimal(7,4)');
DECLARE @Faltan INT =
 (SELECT COUNT(*)
  FROM @Contrato AS c
  OUTER APPLY (SELECT TOP (1) 1 AS Coincide
               FROM sys.dm_exec_describe_first_result_set_for_object(OBJECT_ID(N'dbo.' + c.Sp), 0) AS d
               WHERE d.name = c.Columna AND d.system_type_name = c.Tipo) AS x
  WHERE x.Coincide IS NULL);
DECLARE @Pii INT =
 (SELECT COUNT(*) FROM sys.dm_exec_describe_first_result_set_for_object(OBJECT_ID('dbo.usp_A1_DetalleVentas'), 0)
  WHERE name LIKE '%Correo%' OR name LIKE '%NombreCompleto%' OR name = 'Cliente');
INSERT #Pruebas SELECT '0 Tipos nativos y A1 sin datos personales',
  '14 columnas con el tipo esperado; 0 columnas de nombre/correo',
  CONCAT(14 - @Faltan, ' con tipo esperado; ', @Pii, ' columnas personales'),
  CASE WHEN @Faltan = 0 AND @Pii = 0 THEN 'PASS' ELSE 'FAIL' END;
GO

/* =====================================================================
   A1. Clave de linea unica y conciliacion con R4.
   ===================================================================== */
INSERT #A1 EXEC dbo.usp_A1_DetalleVentas @Desde = '20260101', @Hasta = '20261231';
INSERT #R4 EXEC dbo.usp_R4_EvolucionMensual @Anio = 2026;
DECLARE @Filas INT = (SELECT COUNT(*) FROM #A1),
        @Claves INT = (SELECT COUNT(DISTINCT IdLinea) FROM #A1),
        @SumaA1 DECIMAL(28,2) = (SELECT SUM(CAST(IngresoNeto AS DECIMAL(28,2))) FROM #A1),
        @SumaR4 DECIMAL(28,2) = (SELECT SUM(VentasNetas) FROM #R4),
        @Formula INT = (SELECT COUNT(*) FROM #A1
                        WHERE IngresoNeto <> Cantidad * (PrecioUnitario - DescuentoUnitario)
                           OR DescuentoLinea <> Cantidad * DescuentoUnitario);
INSERT #Pruebas SELECT 'A1-1 Clave de linea no se repite', '112 filas; 112 IdLinea distintos',
  CONCAT(@Filas, ' filas; ', @Claves, ' distintos'),
  CASE WHEN @Filas = 112 AND @Claves = 112 THEN 'PASS' ELSE 'FAIL' END;
INSERT #Pruebas SELECT 'A1-2 Suma neta 2026 = R4', '7231.13 en A1 y en R4',
  CONCAT('A1 ', @SumaA1, '; R4 ', @SumaR4),
  CASE WHEN @SumaA1 = @SumaR4 AND @SumaA1 = 7231.13 THEN 'PASS' ELSE 'FAIL' END;
DECLARE @MesesDistintos INT = (SELECT COUNT(*) FROM (
    SELECT DATEFROMPARTS(YEAR(FechaVenta), MONTH(FechaVenta), 1) AS Mes,
           SUM(CAST(IngresoNeto AS DECIMAL(28,2))) AS Ventas, COUNT(DISTINCT IdPedido) AS Pedidos
    FROM #A1 GROUP BY DATEFROMPARTS(YEAR(FechaVenta), MONTH(FechaVenta), 1)
    EXCEPT
    SELECT InicioMes, VentasNetas, Pedidos FROM #R4 WHERE Pedidos > 0) AS x);
INSERT #Pruebas SELECT 'A1-3 Conciliacion mes a mes con R4 y formula de linea',
  '0 meses distintos; 0 lineas fuera de formula',
  CONCAT(@MesesDistintos, ' meses distintos; ', @Formula, ' lineas fuera de formula'),
  CASE WHEN @MesesDistintos = 0 AND @Formula = 0 THEN 'PASS' ELSE 'FAIL' END;
GO

/* =====================================================================
   A2. 120 combinaciones y contraste con la matriz ancha de R2.
   ===================================================================== */
INSERT #A2 EXEC dbo.usp_A2_SerieMensualCategoria @Anio = 2026;
DECLARE @Filas INT = (SELECT COUNT(*) FROM #A2),
        @Claves INT = (SELECT COUNT(*) FROM (SELECT DISTINCT inicio_mes, id_categoria FROM #A2) AS k),
        @Nulos INT = (SELECT COUNT(*) FROM #A2 WHERE unidades IS NULL OR ingreso_neto IS NULL),
        @Suma DECIMAL(28,2) = (SELECT SUM(ingreso_neto) FROM #A2),
        @Unidades INT = (SELECT SUM(unidades) FROM #A2),
        @Marzo INT = (SELECT COUNT(*) FROM #A2 WHERE inicio_mes = '20260301' AND unidades = 0 AND ingreso_neto = 0);
INSERT #Pruebas SELECT 'A2-1 Todas las combinaciones mes x categoria',
  '120 filas; 120 claves; 0 NULL; marzo 10 filas en cero',
  CONCAT(@Filas, ' filas; ', @Claves, ' claves; ', @Nulos, ' NULL; marzo ', @Marzo, ' en cero'),
  CASE WHEN @Filas = 120 AND @Claves = 120 AND @Nulos = 0 AND @Marzo = 10 THEN 'PASS' ELSE 'FAIL' END;
INSERT #Pruebas SELECT 'A2-2 Totales del anio', '7231.13 u.m.; 175 unidades',
  CONCAT(@Suma, ' u.m.; ', @Unidades, ' unidades'),
  CASE WHEN @Suma = 7231.13 AND @Unidades = 175 THEN 'PASS' ELSE 'FAIL' END;

INSERT #R2 EXEC dbo.usp_R2_MatrizClienteCategoria @Desde = '20260101', @Hasta = '20261231';
DECLARE @Difieren INT = (SELECT COUNT(*) FROM (
    SELECT id_categoria, SUM(ingreso_neto) AS Monto FROM #A2 GROUP BY id_categoria
    EXCEPT
    SELECT u.IdCategoria, u.Monto
    FROM (SELECT SUM(C1) C1, SUM(C2) C2, SUM(C3) C3, SUM(C4) C4, SUM(C5) C5,
                 SUM(C6) C6, SUM(C7) C7, SUM(C8) C8, SUM(C9) C9, SUM(C10) C10 FROM #R2) AS s
    CROSS APPLY (VALUES (1, s.C1), (2, s.C2), (3, s.C3), (4, s.C4), (5, s.C5),
                        (6, s.C6), (7, s.C7), (8, s.C8), (9, s.C9), (10, s.C10)) AS u(IdCategoria, Monto)) AS x);
INSERT #Pruebas SELECT 'A2-3 Forma larga (A2) = forma ancha (R2) por categoria',
  '0 categorias con monto distinto; 20x12 ancho vs 120x4 largo',
  CONCAT(@Difieren, ' categorias distintas; R2 ', (SELECT COUNT(*) FROM #R2), ' filas x 12 col; A2 ',
         (SELECT COUNT(*) FROM #A2), ' filas x 4 col'),
  CASE WHEN @Difieren = 0 THEN 'PASS' ELSE 'FAIL' END;
GO

/* =====================================================================
   A3. Perfil a fecha de corte, sin fuga de informacion.
   ===================================================================== */
INSERT #A3a EXEC dbo.usp_A3_PerfilClientesCorte @FechaCorte = '20260630';
DECLARE @Filas INT = (SELECT COUNT(*) FROM #A3a),
        @SinCompra INT = (SELECT COUNT(*) FROM #A3a WHERE NumeroPedidos = 0),
        @SinCompraOk INT = (SELECT COUNT(*) FROM #A3a
                            WHERE NumeroPedidos = 0 AND DiasDesdeUltimaCompra IS NULL AND MontoAcumulado = 0),
        @Pedidos INT = (SELECT SUM(NumeroPedidos) FROM #A3a),
        @Monto DECIMAL(28,2) = (SELECT SUM(MontoAcumulado) FROM #A3a);
INSERT #Pruebas SELECT 'A3-1 Corte 2026-06-30: poblacion y regla de NULL',
  '16 clientes; 4 sin compras con NULL/0/0; 13 pedidos; 3211.50 u.m.',
  CONCAT(@Filas, ' clientes; ', @SinCompra, ' sin compras (', @SinCompraOk, ' con NULL/0/0); ',
         @Pedidos, ' pedidos; ', @Monto, ' u.m.'),
  CASE WHEN @Filas = 16 AND @SinCompra = 4 AND @SinCompraOk = 4 AND @Pedidos = 13 AND @Monto = 3211.50
       THEN 'PASS' ELSE 'FAIL' END;

-- Estado al corte: el pedido 4 se compro el 2026-02-08 y se cancelo el
-- 2026-02-09. Al corte del 08 era una venta confirmada y debe contarse.
TRUNCATE TABLE #A3b;
INSERT #A3b EXEC dbo.usp_A3_PerfilClientesCorte @FechaCorte = '20260208';
DECLARE @Cli3 VARCHAR(60) = (SELECT CONCAT(DiasDesdeUltimaCompra, '/', NumeroPedidos, '/', MontoAcumulado)
                             FROM #A3b WHERE IdCliente = 3);
INSERT #Pruebas SELECT 'A3-2 Corte 2026-02-08: estado reconstruido con historial',
  '10 clientes; 4 pedidos; 485.50; cliente 3 = 0/1/86.00',
  CONCAT((SELECT COUNT(*) FROM #A3b), ' clientes; ', (SELECT SUM(NumeroPedidos) FROM #A3b), ' pedidos; ',
         (SELECT SUM(MontoAcumulado) FROM #A3b), '; cliente 3 = ', ISNULL(@Cli3, 'ausente')),
  CASE WHEN (SELECT COUNT(*) FROM #A3b) = 10 AND (SELECT SUM(NumeroPedidos) FROM #A3b) = 4
        AND (SELECT SUM(MontoAcumulado) FROM #A3b) = 485.50 AND @Cli3 = '0/1/86.00'
       THEN 'PASS' ELSE 'FAIL' END;
GO

-- Prueba exigida: una compra posterior al corte no cambia el perfil.
-- Se hace una compra REAL con los SP operativos y luego se revierte.
DECLARE @Cliente INT = 1, @Var INT, @Carrito INT, @Pedido INT,
        @Dir INT, @Usuario INT, @Metodo INT, @Cambios INT, @Antes INT, @Despues INT,
        @Hoy DATE = CAST(SYSDATETIME() AS DATE);
SELECT @Dir = MIN(IdDireccion) FROM dbo.DIRECCIONES_CLIENTE WHERE IdCliente = @Cliente AND Estado = 'Activo';
SELECT @Usuario = IdUsuario FROM dbo.USUARIOS WHERE Correo = 'sistema@jiglema.test';
SELECT @Metodo = IdMetodoPago FROM dbo.METODOS_PAGO WHERE NombreMetodo = 'Tarjeta';
SELECT TOP (1) @Var = IdVariante FROM dbo.vw_StockPorVariante
WHERE StockActual >= 1 AND EstadoVariante = 'Activo' AND EstadoProducto = 'Activo'
ORDER BY StockActual DESC, IdVariante;
TRUNCATE TABLE #A3b;
TRUNCATE TABLE #A3c;
INSERT #A3c EXEC dbo.usp_A3_PerfilClientesCorte @FechaCorte = @Hoy;
SELECT @Antes = NumeroPedidos FROM #A3c WHERE IdCliente = @Cliente;
TRUNCATE TABLE #A3c;
BEGIN TRY
    BEGIN TRANSACTION;
    EXEC dbo.usp_Carrito_AgregarLinea @IdCliente = @Cliente, @IdVariante = @Var, @Cantidad = 1,
         @IdCarrito = @Carrito OUTPUT;
    EXEC dbo.usp_Pedido_Comprar @IdCliente = @Cliente, @IdDireccion = @Dir, @IdMetodoPago = @Metodo,
         @IdUsuario = @Usuario, @IdPedido = @Pedido OUTPUT;
    INSERT #A3b EXEC dbo.usp_A3_PerfilClientesCorte @FechaCorte = '20260630';
    INSERT #A3c EXEC dbo.usp_A3_PerfilClientesCorte @FechaCorte = @Hoy;
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    INSERT #Pruebas SELECT 'A3-3 Compra posterior al corte', 'Sin error', ERROR_MESSAGE(), 'FAIL';
END CATCH;
SELECT @Cambios = (SELECT COUNT(*) FROM (SELECT * FROM #A3a EXCEPT SELECT * FROM #A3b) AS x)
                + (SELECT COUNT(*) FROM (SELECT * FROM #A3b EXCEPT SELECT * FROM #A3a) AS y);
SELECT @Despues = NumeroPedidos FROM #A3c WHERE IdCliente = @Cliente;
IF @Pedido IS NOT NULL
INSERT #Pruebas SELECT 'A3-3 Compra posterior al corte no cambia el perfil',
  'Corte 2026-06-30: 0 filas distintas; corte hoy: cliente 1 suma 1 pedido',
  CONCAT('Pedido de prueba ', @Pedido, ' (revertido): ', @Cambios, ' filas distintas; hoy ', @Antes, ' -> ', @Despues),
  CASE WHEN @Cambios = 0 AND (SELECT COUNT(*) FROM #A3b) = 16 AND @Despues = @Antes + 1 THEN 'PASS' ELSE 'FAIL' END;
GO

/* =====================================================================
   A4. Pares ordenados, conteo por pedido y no por unidades.
   ===================================================================== */
INSERT #A4 EXEC dbo.usp_A4_CanastaParesSKU;
DECLARE @Oraculo INT = (SELECT SUM(n * (n - 1) / 2) FROM (
    SELECT p.IdPedido, COUNT(DISTINCT d.IdVariante) AS n
    FROM dbo.PEDIDOS AS p
    INNER JOIN dbo.ESTADOS_PEDIDO AS e ON e.NombreEstado = p.EstadoPedido AND e.EsVenta = 1
    INNER JOIN dbo.DETALLE_PEDIDO AS d ON d.IdPedido = p.IdPedido
    GROUP BY p.IdPedido) AS x);
DECLARE @Pares INT = (SELECT COUNT(*) FROM #A4),
        @Suma INT = (SELECT SUM(PedidosConPar) FROM #A4),
        @MalOrden INT = (SELECT COUNT(*) FROM #A4
                         WHERE SKU_A COLLATE Latin1_General_BIN2 >= SKU_B COLLATE Latin1_General_BIN2),
        @Espejo INT = (SELECT COUNT(*) FROM #A4 AS a INNER JOIN #A4 AS b ON b.SKU_A = a.SKU_B AND b.SKU_B = a.SKU_A);
INSERT #Pruebas SELECT 'A4-1 Pares sin duplicar A-B / B-A',
  '202 pares; suma 203 = oraculo sobre tablas; 0 mal ordenados; 0 espejos',
  CONCAT(@Pares, ' pares; suma ', @Suma, ' (oraculo ', @Oraculo, '); ', @MalOrden, ' mal ordenados; ', @Espejo, ' espejos'),
  CASE WHEN @Pares = 202 AND @Suma = 203 AND @Suma = @Oraculo AND @MalOrden = 0 AND @Espejo = 0
       THEN 'PASS' ELSE 'FAIL' END;
GO

-- Prueba exigida: un pedido con 3 SKU distintos aporta 3 pares, aunque una
-- linea tenga varias unidades. Fixture aislado en una fecha sin ventas.
DECLARE @Cliente INT = 1, @Dir INT, @Pedido INT, @V1 INT, @V2 INT, @V3 INT;
SELECT @Dir = MIN(IdDireccion) FROM dbo.DIRECCIONES_CLIENTE WHERE IdCliente = @Cliente;
SELECT @V1 = MIN(IdVariante) FROM dbo.VARIANTES_PRODUCTO;
SELECT @V2 = MIN(IdVariante) FROM dbo.VARIANTES_PRODUCTO WHERE IdVariante > @V1;
SELECT @V3 = MIN(IdVariante) FROM dbo.VARIANTES_PRODUCTO WHERE IdVariante > @V2;
TRUNCATE TABLE #A4;
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT dbo.PEDIDOS (IdCliente, IdDireccion, FechaPedido, EstadoPedido, Subtotal, DescuentoTotal,
                        CostoEnvio, Total, ProvinciaEntrega, CantonEntrega, DistritoEntrega, DireccionExactaEntrega)
    SELECT @Cliente, @Dir, '2025-06-15T10:00:00', 'Confirmado', 70, 0, 0, 70,
           Provincia, Canton, Distrito, DireccionExacta
    FROM dbo.DIRECCIONES_CLIENTE WHERE IdDireccion = @Dir;
    SET @Pedido = SCOPE_IDENTITY();
    INSERT dbo.DETALLE_PEDIDO (IdPedido, IdVariante, Cantidad, PrecioUnitario, CostoUnitario, DescuentoUnitario, SubtotalLinea)
    VALUES (@Pedido, @V1, 5, 10, 5, 0, 50), (@Pedido, @V2, 1, 10, 5, 0, 10), (@Pedido, @V3, 1, 10, 5, 0, 10);
    INSERT #A4 EXEC dbo.usp_A4_CanastaParesSKU @Desde = '20250615', @Hasta = '20250615';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    INSERT #Pruebas SELECT 'A4-2 Fixture de 3 SKU', 'Sin error', ERROR_MESSAGE(), 'FAIL';
END CATCH;
INSERT #Pruebas SELECT 'A4-2 Pedido de 3 SKU (una linea con 5 unidades)',
  '3 pares, cada uno con PedidosConPar = 1',
  CONCAT((SELECT COUNT(*) FROM #A4), ' pares; suma ', ISNULL((SELECT SUM(PedidosConPar) FROM #A4), 0)),
  CASE WHEN (SELECT COUNT(*) FROM #A4) = 3 AND NOT EXISTS (SELECT 1 FROM #A4 WHERE PedidosConPar <> 1)
       THEN 'PASS' ELSE 'FAIL' END;
GO

/* =====================================================================
   A5. Controles sobre la base real y defectos demostrados en aislamiento.
   ===================================================================== */
INSERT #A5 EXEC dbo.usp_A5_CalidadDatos;
DECLARE @Base VARCHAR(200) = (SELECT STRING_AGG(CONCAT(IdControl, ':', RegistrosConIncidencia, '/', RegistrosEvaluados), ' ')
                                     WITHIN GROUP (ORDER BY IdControl) FROM #A5);
INSERT #Pruebas SELECT 'A5-1 Base cargada sin incidencias',
  '1:0/130 2:0/50 3:0/36 4:0/130 5:0/130 6:0/31; porcentaje 0.0000',
  @Base,
  CASE WHEN @Base = '1:0/130 2:0/50 3:0/36 4:0/130 5:0/130 6:0/31'
        AND NOT EXISTS (SELECT 1 FROM #A5 WHERE PorcentajeIncidencia <> 0 OR PorcentajeIncidencia IS NULL)
       THEN 'PASS' ELSE 'FAIL' END;
GO

-- Defecto real 1: encabezado que no concilia con sus lineas. Ninguna
-- restriccion lo impide (el CHECK solo ata Total a sus componentes).
DECLARE @Obtenido VARCHAR(60);
TRUNCATE TABLE #A5;
BEGIN TRY
    BEGIN TRANSACTION;
    UPDATE dbo.PEDIDOS SET Subtotal = Subtotal + 10, Total = Total + 10
    WHERE IdPedido = (SELECT MIN(IdPedido) FROM dbo.PEDIDOS);
    INSERT #A5 EXEC dbo.usp_A5_CalidadDatos;
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
SELECT @Obtenido = CONCAT(RegistrosConIncidencia, '/', RegistrosEvaluados, ' = ', PorcentajeIncidencia, '%')
FROM #A5 WHERE IdControl = 3;
INSERT #Pruebas SELECT 'A5-2 Defecto aislado: total que no concilia', '1/36 = 2.7778%', ISNULL(@Obtenido, 'sin salida'),
  CASE WHEN @Obtenido = '1/36 = 2.7778%' THEN 'PASS' ELSE 'FAIL' END;
GO

-- Defecto real 2: stock modificado sin movimiento que lo respalde.
DECLARE @Obtenido VARCHAR(60);
TRUNCATE TABLE #A5;
BEGIN TRY
    BEGIN TRANSACTION;
    UPDATE dbo.INVENTARIO SET StockActual = StockActual + 1
    WHERE IdVariante = (SELECT MIN(IdVariante) FROM dbo.INVENTARIO);
    INSERT #A5 EXEC dbo.usp_A5_CalidadDatos;
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
SELECT @Obtenido = CONCAT(RegistrosConIncidencia, '/', RegistrosEvaluados, ' = ', PorcentajeIncidencia, '%')
FROM #A5 WHERE IdControl = 5;
INSERT #Pruebas SELECT 'A5-3 Defecto aislado: stock sin movimiento', '1/130 = 0.7692%', ISNULL(@Obtenido, 'sin salida'),
  CASE WHEN @Obtenido = '1/130 = 0.7692%' THEN 'PASS' ELSE 'FAIL' END;
GO

-- Controles con 0 garantizado: la restriccion rechaza el defecto. Cada
-- intento va en su propia transaccion revertida; si la restriccion faltara,
-- tampoco quedaria el dato.
DECLARE @E1 INT, @E2 INT, @E3 INT;
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT dbo.VARIANTES_PRODUCTO (IdProducto, SKU, Talla, Color)
    SELECT TOP (1) IdProducto, SKU, 'XXL', 'Verde' FROM dbo.VARIANTES_PRODUCTO ORDER BY IdVariante;
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @E1 = ERROR_NUMBER();
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
BEGIN TRY
    BEGIN TRANSACTION;
    UPDATE dbo.INVENTARIO SET StockActual = -1 WHERE IdVariante = (SELECT MIN(IdVariante) FROM dbo.INVENTARIO);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @E2 = ERROR_NUMBER();
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT dbo.PRODUCTOS (Nombre, IdMarca, IdCategoria, Costo, PrecioVenta)
    SELECT 'Producto sin categoria (prueba)', MIN(IdMarca), NULL, 1, 2 FROM dbo.MARCAS;
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @E3 = ERROR_NUMBER();
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
INSERT #Pruebas SELECT 'A5-4 Restricciones previenen SKU duplicado, stock negativo y categoria ausente',
  'Errores 2627 (UNIQUE), 547 (CHECK), 515 (NOT NULL)',
  CONCAT(ISNULL(CAST(@E1 AS VARCHAR(10)), 'aceptado'), ', ', ISNULL(CAST(@E2 AS VARCHAR(10)), 'aceptado'), ', ',
         ISNULL(CAST(@E3 AS VARCHAR(10)), 'aceptado')),
  CASE WHEN @E1 = 2627 AND @E2 = 547 AND @E3 = 515 THEN 'PASS' ELSE 'FAIL' END;
GO

-- Tabla temporal: la misma regla de A5-1 detecta duplicados que la
-- restriccion impide guardar (mayusculas y espacios). Sin filas, NULL.
CREATE TABLE #SkuPrueba (SKU VARCHAR(40) NOT NULL);
INSERT #SkuPrueba VALUES ('CAM01-ROJ-XL'), (' cam01-roj-xl '), ('CAM01-ROJ-XS');
DECLARE @Eval INT, @Inc INT, @Pct DECIMAL(7,4), @PctVacio DECIMAL(7,4);
SELECT @Eval = COUNT(*), @Inc = ISNULL(SUM(CASE WHEN r > 1 THEN 1 ELSE 0 END), 0)
FROM (SELECT COUNT(*) OVER (PARTITION BY UPPER(LTRIM(RTRIM(SKU)))) AS r FROM #SkuPrueba) AS x;
SET @Pct = CAST(@Inc * 100.0 / NULLIF(@Eval, 0) AS DECIMAL(7,4));
DELETE FROM #SkuPrueba;
SELECT @PctVacio = CAST(ISNULL(SUM(CASE WHEN r > 1 THEN 1 ELSE 0 END), 0) * 100.0 / NULLIF(COUNT(*), 0) AS DECIMAL(7,4))
FROM (SELECT COUNT(*) OVER (PARTITION BY UPPER(LTRIM(RTRIM(SKU)))) AS r FROM #SkuPrueba) AS x;
INSERT #Pruebas SELECT 'A5-5 Regla de SKU duplicado en tabla temporal y denominador cero',
  '2/3 = 66.6667%; sin filas = NULL',
  CONCAT(@Inc, '/', @Eval, ' = ', @Pct, '%; sin filas = ', ISNULL(CAST(@PctVacio AS VARCHAR(20)), 'NULL')),
  CASE WHEN @Inc = 2 AND @Eval = 3 AND @Pct = 66.6667 AND @PctVacio IS NULL THEN 'PASS' ELSE 'FAIL' END;
GO

/* Comprobacion final: la base quedo igual que antes del script. */
INSERT #Pruebas SELECT 'Z Base intacta despues de las pruebas', '36 pedidos; 0 carritos activos',
  CONCAT((SELECT COUNT(*) FROM dbo.PEDIDOS), ' pedidos; ',
         (SELECT COUNT(*) FROM dbo.CARRITOS WHERE Estado = 'Activo'), ' carritos activos'),
  CASE WHEN (SELECT COUNT(*) FROM dbo.PEDIDOS) = 36
        AND NOT EXISTS (SELECT 1 FROM dbo.CARRITOS WHERE Estado = 'Activo')
       THEN 'PASS' ELSE 'FAIL' END;

SELECT Id, Caso, Esperado, Obtenido, Resultado FROM #Pruebas ORDER BY Id;
DECLARE @Fallos INT = (SELECT COUNT(*) FROM #Pruebas WHERE Resultado <> 'PASS');
IF @Fallos > 0
    THROW 51399, 'Hay comprobaciones de A1-A5 en FAIL; revisar la tabla de resultados.', 1;
PRINT CONCAT('PASS: ', (SELECT COUNT(*) FROM #Pruebas), ' comprobaciones de A1-A5.');
GO
