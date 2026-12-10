/* JIGLEMA | Punto 4. Pruebas de aceptacion de las operaciones de negocio.
   ADVERTENCIA: este script SI deja datos (un pedido de prueba, una variante
   de prueba, movimientos de inventario y filas de auditoria). Ejecutarlo
   AL FINAL, en una copia de pruebas recien cargada (01-06b, 07, 07b, 07d),
   nunca sobre la base compartida. Para volver a la carga original:
   reconstruir con 01-06b.
   No usa una transaccion externa a proposito: los SP de compra y
   cancelacion hacen ROLLBACK de toda la transaccion cuando fallan, que es
   justo lo que se prueba.
   Cada caso registra: estado inicial, EXEC o accion, esperado, obtenido.
   Ademas del mensaje de error se verifican saldos, pedidos y movimientos.
   La prueba de dos sesiones simultaneas esta en 07g_concurrencia_*.sql.
*/
USE JIGLEMA;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;
IF @@TRANCOUNT <> 0 THROW 51400, 'Ejecutar sin una transaccion externa abierta.', 1;
IF (SELECT COUNT(*) FROM dbo.PEDIDOS) <> 36
    THROW 51401, 'Se esperaba la carga original (36 pedidos). Ejecutar en una copia recien cargada.', 1;
IF EXISTS (SELECT 1 FROM dbo.VARIANTES_PRODUCTO WHERE SKU = 'ACEP-SIN-STOCK')
    THROW 51402, 'La prueba de aceptacion ya se ejecuto en esta base. Reconstruir con 01-06b.', 1;

DROP TABLE IF EXISTS #Aceptacion, #A5;
CREATE TABLE #Aceptacion (Id INT IDENTITY(1,1), Caso VARCHAR(70), EstadoInicial VARCHAR(250),
    Accion VARCHAR(250), Esperado VARCHAR(250), Obtenido VARCHAR(400), Resultado CHAR(4));
CREATE TABLE #A5 (IdControl INT, Control VARCHAR(60), Poblacion VARCHAR(150), RegistrosEvaluados INT,
    RegistrosConIncidencia INT, PorcentajeIncidencia DECIMAL(7,4), ProtegidoPor VARCHAR(150));

DECLARE @Sistema INT  = (SELECT IdUsuario FROM dbo.USUARIOS WHERE Correo = 'sistema@jiglema.test'),
        @Operador INT = (SELECT IdUsuario FROM dbo.USUARIOS WHERE Correo = 'operador@jiglema.test'),
        @Atencion INT = (SELECT IdUsuario FROM dbo.USUARIOS WHERE Correo = 'atencion@jiglema.test'),
        @Admin INT    = (SELECT IdUsuario FROM dbo.USUARIOS WHERE Correo = 'admin@jiglema.test'),
        @Tarjeta INT  = (SELECT IdMetodoPago FROM dbo.METODOS_PAGO WHERE NombreMetodo = 'Tarjeta');
DECLARE @Err INT, @Msg NVARCHAR(2048), @Ini VARCHAR(250), @Obt VARCHAR(400), @Ok BIT;
DECLARE @PedidosInicio INT = (SELECT COUNT(*) FROM dbo.PEDIDOS);
DECLARE @Carrito INT, @Mov INT;

-- Variantes vendibles elegidas de forma determinista
DECLARE @VarOK INT, @SkuOK VARCHAR(40), @StockOK INT,
        @VarB INT, @SkuB VARCHAR(40), @StockB INT,
        @VarC INT, @SkuC VARCHAR(40), @StockC INT;
SELECT TOP (1) @VarOK = IdVariante, @SkuOK = SKU, @StockOK = StockActual
FROM dbo.vw_StockPorVariante
WHERE StockActual >= 5 AND EstadoVariante = 'Activo' AND EstadoProducto = 'Activo'
ORDER BY StockActual DESC, IdVariante;
SELECT TOP (1) @VarB = IdVariante, @SkuB = SKU, @StockB = StockActual
FROM dbo.vw_StockPorVariante
WHERE StockActual BETWEEN 1 AND 20 AND EstadoVariante = 'Activo' AND EstadoProducto = 'Activo'
  AND IdVariante <> @VarOK
ORDER BY StockActual, IdVariante;
SELECT TOP (1) @VarC = IdVariante, @SkuC = SKU, @StockC = StockActual
FROM dbo.vw_StockPorVariante
WHERE StockActual BETWEEN 1 AND 20 AND EstadoVariante = 'Activo' AND EstadoProducto = 'Activo'
  AND IdVariante NOT IN (@VarOK, @VarB)
ORDER BY StockActual, IdVariante;

-- Clientes con pedidos previos y sin carrito activo
DECLARE @Cli1 INT = (SELECT IdCliente FROM dbo.CLIENTES WHERE Identificacion = '1-1037-2011'),
        @Cli2 INT = (SELECT IdCliente FROM dbo.CLIENTES WHERE Identificacion = '1-1074-2022'),
        @Cli3 INT = (SELECT IdCliente FROM dbo.CLIENTES WHERE Identificacion = '1-1111-2033');
DECLARE @Dir1 INT = (SELECT MIN(IdDireccion) FROM dbo.DIRECCIONES_CLIENTE WHERE IdCliente = @Cli1 AND Estado = 'Activo'),
        @Dir2 INT = (SELECT MIN(IdDireccion) FROM dbo.DIRECCIONES_CLIENTE WHERE IdCliente = @Cli2 AND Estado = 'Activo'),
        @Dir3 INT = (SELECT MIN(IdDireccion) FROM dbo.DIRECCIONES_CLIENTE WHERE IdCliente = @Cli3 AND Estado = 'Activo');

/* =====================================================================
   1. COMPRA VALIDA
   ===================================================================== */
DECLARE @Ped1 INT;
SET @Ini = CONCAT('Cliente ', @Cli1, ' sin carrito; ', @SkuOK, ' stock ', @StockOK, '; ', @PedidosInicio, ' pedidos');
SET @Err = 0;
BEGIN TRY
    EXEC dbo.usp_Carrito_AgregarLinea @IdCliente = @Cli1, @IdVariante = @VarOK, @Cantidad = 2, @IdCarrito = @Carrito OUTPUT;
    EXEC dbo.usp_Pedido_Comprar @IdCliente = @Cli1, @IdDireccion = @Dir1, @IdMetodoPago = @Tarjeta,
         @IdUsuario = @Sistema, @IdPedido = @Ped1 OUTPUT;
END TRY
BEGIN CATCH
    SELECT @Err = ERROR_NUMBER(), @Msg = ERROR_MESSAGE();
END CATCH;
SELECT @Obt = CONCAT('error ', @Err, '; pedido ', p.IdPedido, ' ', p.EstadoPedido,
              '; lineas ', (SELECT COUNT(*) FROM dbo.DETALLE_PEDIDO WHERE IdPedido = p.IdPedido),
              '; pago ', pg.EstadoPago, ' ', pg.Monto, ' (total ', p.Total, ')',
              '; stock ', @StockOK, '->', i.StockActual,
              '; salida ', (SELECT SUM(Cantidad) FROM dbo.MOVIMIENTOS_INVENTARIO
                            WHERE IdPedido = p.IdPedido AND TipoMovimiento = 'Salida'),
              '; historial ', (SELECT COUNT(*) FROM dbo.HISTORIAL_ESTADOS_PEDIDO WHERE IdPedido = p.IdPedido),
              '; carrito ', (SELECT Estado FROM dbo.CARRITOS WHERE IdCarrito = @Carrito)),
       @Ok = CASE WHEN @Err = 0 AND p.EstadoPedido = 'Confirmado' AND pg.EstadoPago = 'Aprobado'
                   AND pg.Monto = p.Total AND i.StockActual = @StockOK - 2
                   AND (SELECT SUM(Cantidad) FROM dbo.MOVIMIENTOS_INVENTARIO
                        WHERE IdPedido = p.IdPedido AND TipoMovimiento = 'Salida') = -2
                   AND (SELECT COUNT(*) FROM dbo.HISTORIAL_ESTADOS_PEDIDO WHERE IdPedido = p.IdPedido) = 2
                   AND (SELECT Estado FROM dbo.CARRITOS WHERE IdCarrito = @Carrito) = 'Convertido'
                  THEN 1 ELSE 0 END
FROM dbo.PEDIDOS AS p
INNER JOIN dbo.PAGOS AS pg ON pg.IdPedido = p.IdPedido
INNER JOIN dbo.INVENTARIO AS i ON i.IdVariante = @VarOK
WHERE p.IdPedido = @Ped1;
INSERT #Aceptacion VALUES ('1 Compra valida', @Ini,
  CONCAT('usp_Carrito_AgregarLinea (', @SkuOK, ' x2); usp_Pedido_Comprar'),
  'Pedido Confirmado, 1 linea, pago Aprobado = total, stock -2, salida -2, historial 2, carrito Convertido',
  ISNULL(@Obt, CONCAT('error ', @Err, ': ', @Msg)), CASE WHEN @Ok = 1 THEN 'PASS' ELSE 'FAIL' END);

/* =====================================================================
   2. COMPRA SIN STOCK
   2a. El carrito no acepta una variante sin existencias.
   2b. El stock se agota despues de llenar el carrito: la compra se rechaza.
   ===================================================================== */
DECLARE @VarCero INT, @ProdBasica INT = (SELECT IdProducto FROM dbo.PRODUCTOS WHERE Nombre = 'Camiseta Basica Algodon');
EXEC dbo.usp_Variante_Crear @IdProducto = @ProdBasica, @SKU = 'ACEP-SIN-STOCK', @Talla = 'XXL', @Color = 'Verde',
     @StockMinimo = 0, @IdVariante = @VarCero OUTPUT;
SET @Err = 0; SET @Msg = NULL;
BEGIN TRY
    EXEC dbo.usp_Carrito_AgregarLinea @IdCliente = @Cli2, @IdVariante = @VarCero, @Cantidad = 1, @IdCarrito = @Carrito OUTPUT;
END TRY
BEGIN CATCH
    SELECT @Err = ERROR_NUMBER(), @Msg = ERROR_MESSAGE();
END CATCH;
INSERT #Aceptacion SELECT '2a Agregar al carrito un SKU sin stock',
  'Variante ACEP-SIN-STOCK creada con usp_Variante_Crear, stock 0',
  'usp_Carrito_AgregarLinea (ACEP-SIN-STOCK x1)',
  'Error 50004; el cliente no queda con lineas en carrito',
  CONCAT('error ', @Err, ': ', @Msg, '; lineas en carrito ',
         (SELECT COUNT(*) FROM dbo.DETALLE_CARRITO AS d INNER JOIN dbo.CARRITOS AS c ON c.IdCarrito = d.IdCarrito
          WHERE c.IdCliente = @Cli2 AND c.Estado = 'Activo')),
  CASE WHEN @Err = 50004 AND NOT EXISTS (SELECT 1 FROM dbo.DETALLE_CARRITO AS d
        INNER JOIN dbo.CARRITOS AS c ON c.IdCarrito = d.IdCarrito WHERE c.IdCliente = @Cli2 AND c.Estado = 'Activo')
       THEN 'PASS' ELSE 'FAIL' END;

DECLARE @PedAntes INT, @SalidasAntes INT, @PedFalla INT;
EXEC dbo.usp_Carrito_AgregarLinea @IdCliente = @Cli2, @IdVariante = @VarB, @Cantidad = 1, @IdCarrito = @Carrito OUTPUT;
EXEC dbo.usp_Inventario_RegistrarMovimiento @IdVariante = @VarB, @TipoMovimiento = 'Salida', @Cantidad = @StockB,
     @Motivo = 'Prueba de aceptacion: agotar stock antes de comprar', @IdUsuario = @Operador, @IdMovimiento = @Mov OUTPUT;
SELECT @PedAntes = COUNT(*) FROM dbo.PEDIDOS;
SELECT @SalidasAntes = COUNT(*) FROM dbo.MOVIMIENTOS_INVENTARIO WHERE TipoMovimiento = 'Salida' AND IdPedido IS NOT NULL;
SET @Ini = CONCAT('Carrito de cliente ', @Cli2, ' con ', @SkuB, ' x1; luego stock ', @StockB, '->0 por merma');
SET @Err = 0; SET @Msg = NULL;
BEGIN TRY
    EXEC dbo.usp_Pedido_Comprar @IdCliente = @Cli2, @IdDireccion = @Dir2, @IdMetodoPago = @Tarjeta,
         @IdUsuario = @Sistema, @IdPedido = @PedFalla OUTPUT;
END TRY
BEGIN CATCH
    SELECT @Err = ERROR_NUMBER(), @Msg = ERROR_MESSAGE();
END CATCH;
INSERT #Aceptacion SELECT '2b Compra sin stock', @Ini, 'usp_Pedido_Comprar',
  'Error 50004; 0 pedidos nuevos; 0 salidas nuevas; stock sigue en 0; carrito sigue Activo',
  CONCAT('error ', @Err, ': ', @Msg, '; pedidos ', @PedAntes, '->', (SELECT COUNT(*) FROM dbo.PEDIDOS),
         '; salidas por venta ', @SalidasAntes, '->',
         (SELECT COUNT(*) FROM dbo.MOVIMIENTOS_INVENTARIO WHERE TipoMovimiento = 'Salida' AND IdPedido IS NOT NULL),
         '; stock ', (SELECT StockActual FROM dbo.INVENTARIO WHERE IdVariante = @VarB),
         '; carrito ', (SELECT Estado FROM dbo.CARRITOS WHERE IdCarrito = @Carrito)),
  CASE WHEN @Err = 50004 AND (SELECT COUNT(*) FROM dbo.PEDIDOS) = @PedAntes
        AND (SELECT COUNT(*) FROM dbo.MOVIMIENTOS_INVENTARIO WHERE TipoMovimiento = 'Salida' AND IdPedido IS NOT NULL) = @SalidasAntes
        AND (SELECT StockActual FROM dbo.INVENTARIO WHERE IdVariante = @VarB) = 0
        AND (SELECT Estado FROM dbo.CARRITOS WHERE IdCarrito = @Carrito) = 'Activo'
       THEN 'PASS' ELSE 'FAIL' END;
-- Se restituye el stock con una entrada (queda en el kardex) y se vacia el carrito.
EXEC dbo.usp_Inventario_RegistrarMovimiento @IdVariante = @VarB, @TipoMovimiento = 'Entrada', @Cantidad = @StockB,
     @Motivo = 'Prueba de aceptacion: reponer stock agotado', @IdUsuario = @Operador, @IdMovimiento = @Mov OUTPUT;
EXEC dbo.usp_Carrito_Vaciar @IdCliente = @Cli2;

/* =====================================================================
   3. PEDIDO DE DOS PRODUCTOS CON UNO AGOTADO: no hay pedido parcial.
   ===================================================================== */
DECLARE @StockOKAntes INT;
EXEC dbo.usp_Carrito_AgregarLinea @IdCliente = @Cli3, @IdVariante = @VarOK, @Cantidad = 1, @IdCarrito = @Carrito OUTPUT;
EXEC dbo.usp_Carrito_AgregarLinea @IdCliente = @Cli3, @IdVariante = @VarC, @Cantidad = 1, @IdCarrito = @Carrito OUTPUT;
EXEC dbo.usp_Inventario_RegistrarMovimiento @IdVariante = @VarC, @TipoMovimiento = 'Salida', @Cantidad = @StockC,
     @Motivo = 'Prueba de aceptacion: agotar un SKU del carrito', @IdUsuario = @Operador, @IdMovimiento = @Mov OUTPUT;
SELECT @StockOKAntes = StockActual FROM dbo.INVENTARIO WHERE IdVariante = @VarOK;
SELECT @PedAntes = COUNT(*) FROM dbo.PEDIDOS;
SELECT @SalidasAntes = COUNT(*) FROM dbo.MOVIMIENTOS_INVENTARIO WHERE TipoMovimiento = 'Salida' AND IdPedido IS NOT NULL;
SET @Ini = CONCAT('Carrito de cliente ', @Cli3, ': ', @SkuOK, ' x1 (stock ', @StockOKAntes, ') y ', @SkuC,
                  ' x1 (stock ', @StockC, '->0)');
SET @Err = 0; SET @Msg = NULL; SET @PedFalla = NULL;
BEGIN TRY
    EXEC dbo.usp_Pedido_Comprar @IdCliente = @Cli3, @IdDireccion = @Dir3, @IdMetodoPago = @Tarjeta,
         @IdUsuario = @Sistema, @IdPedido = @PedFalla OUTPUT;
END TRY
BEGIN CATCH
    SELECT @Err = ERROR_NUMBER(), @Msg = ERROR_MESSAGE();
END CATCH;
INSERT #Aceptacion SELECT '3 Dos productos, uno agotado', @Ini, 'usp_Pedido_Comprar',
  CONCAT('Error 50004 que nombra ', @SkuC, '; 0 pedidos; 0 salidas; stock de ', @SkuOK, ' sin cambio'),
  CONCAT('error ', @Err, ': ', @Msg, '; pedidos ', @PedAntes, '->', (SELECT COUNT(*) FROM dbo.PEDIDOS),
         '; salidas por venta ', @SalidasAntes, '->',
         (SELECT COUNT(*) FROM dbo.MOVIMIENTOS_INVENTARIO WHERE TipoMovimiento = 'Salida' AND IdPedido IS NOT NULL),
         '; stock ', @SkuOK, ' ', @StockOKAntes, '->', (SELECT StockActual FROM dbo.INVENTARIO WHERE IdVariante = @VarOK)),
  CASE WHEN @Err = 50004 AND @Msg LIKE '%' + @SkuC + '%'
        AND (SELECT COUNT(*) FROM dbo.PEDIDOS) = @PedAntes
        AND (SELECT COUNT(*) FROM dbo.MOVIMIENTOS_INVENTARIO WHERE TipoMovimiento = 'Salida' AND IdPedido IS NOT NULL) = @SalidasAntes
        AND (SELECT StockActual FROM dbo.INVENTARIO WHERE IdVariante = @VarOK) = @StockOKAntes
       THEN 'PASS' ELSE 'FAIL' END;
EXEC dbo.usp_Inventario_RegistrarMovimiento @IdVariante = @VarC, @TipoMovimiento = 'Entrada', @Cantidad = @StockC,
     @Motivo = 'Prueba de aceptacion: reponer SKU agotado', @IdUsuario = @Operador, @IdMovimiento = @Mov OUTPUT;
EXEC dbo.usp_Carrito_Vaciar @IdCliente = @Cli3;

/* =====================================================================
   4. CANCELACION Y SEGUNDO INTENTO: el stock se reintegra una sola vez.
   ===================================================================== */
DECLARE @StockAntesCancel INT = (SELECT StockActual FROM dbo.INVENTARIO WHERE IdVariante = @VarOK),
        @StockTras1 INT, @Err2 INT, @Msg2 NVARCHAR(2048);
SET @Ini = CONCAT('Pedido ', @Ped1, ' Confirmado; ', @SkuOK, ' stock ', @StockAntesCancel);
SET @Err = 0; SET @Msg = NULL;
BEGIN TRY
    EXEC dbo.usp_Pedido_Cancelar @IdPedido = @Ped1, @IdUsuario = @Atencion, @Motivo = 'Prueba de aceptacion: cliente desiste';
END TRY
BEGIN CATCH
    SELECT @Err = ERROR_NUMBER(), @Msg = ERROR_MESSAGE();
END CATCH;
SELECT @StockTras1 = StockActual FROM dbo.INVENTARIO WHERE IdVariante = @VarOK;
SET @Err2 = 0;
BEGIN TRY
    EXEC dbo.usp_Pedido_Cancelar @IdPedido = @Ped1, @IdUsuario = @Atencion, @Motivo = 'Segundo intento';
END TRY
BEGIN CATCH
    SELECT @Err2 = ERROR_NUMBER(), @Msg2 = ERROR_MESSAGE();
END CATCH;
INSERT #Aceptacion SELECT '4 Cancelacion y segundo intento', @Ini,
  'usp_Pedido_Cancelar dos veces sobre el mismo pedido',
  'Primera: sin error, Cancelado, stock +2, pago Reembolsado. Segunda: error 50004, stock igual, 1 movimiento de cancelacion',
  CONCAT('1a error ', @Err, '; estado ', (SELECT EstadoPedido FROM dbo.PEDIDOS WHERE IdPedido = @Ped1),
         '; stock ', @StockAntesCancel, '->', @StockTras1, '; pago ', (SELECT EstadoPago FROM dbo.PAGOS WHERE IdPedido = @Ped1),
         ' | 2a error ', @Err2, ': ', @Msg2, '; stock ', (SELECT StockActual FROM dbo.INVENTARIO WHERE IdVariante = @VarOK),
         '; movimientos Cancelacion ', (SELECT COUNT(*) FROM dbo.MOVIMIENTOS_INVENTARIO
                                        WHERE IdPedido = @Ped1 AND TipoMovimiento = 'Cancelacion')),
  CASE WHEN @Err = 0 AND @Err2 = 50004
        AND (SELECT EstadoPedido FROM dbo.PEDIDOS WHERE IdPedido = @Ped1) = 'Cancelado'
        AND @StockTras1 = @StockAntesCancel + 2
        AND (SELECT StockActual FROM dbo.INVENTARIO WHERE IdVariante = @VarOK) = @StockTras1
        AND (SELECT EstadoPago FROM dbo.PAGOS WHERE IdPedido = @Ped1) = 'Reembolsado'
        AND (SELECT COUNT(*) FROM dbo.MOVIMIENTOS_INVENTARIO WHERE IdPedido = @Ped1 AND TipoMovimiento = 'Cancelacion') = 1
       THEN 'PASS' ELSE 'FAIL' END;

/* =====================================================================
   5. TRANSICIONES INVALIDAS (el estado y el historial no cambian)
   ===================================================================== */
DECLARE @PEnt INT = (SELECT MIN(IdPedido) FROM dbo.PEDIDOS WHERE EstadoPedido = 'Entregado'),
        @PEnv INT = (SELECT MIN(IdPedido) FROM dbo.PEDIDOS WHERE EstadoPedido = 'Enviado'),
        @PCon INT = (SELECT MIN(IdPedido) FROM dbo.PEDIDOS WHERE EstadoPedido = 'Confirmado' AND IdPedido <> @Ped1);
DECLARE @HistAntes INT = (SELECT COUNT(*) FROM dbo.HISTORIAL_ESTADOS_PEDIDO WHERE IdPedido IN (@PEnt, @PEnv, @PCon));
DECLARE @E1 INT = 0, @E2 INT = 0, @E3 INT = 0;
BEGIN TRY
    EXEC dbo.usp_Pedido_CambiarEstado @IdPedido = @PEnt, @NuevoEstado = 'Preparando', @IdUsuario = @Operador;
END TRY BEGIN CATCH SET @E1 = ERROR_NUMBER(); END CATCH;
BEGIN TRY
    EXEC dbo.usp_Pedido_Cancelar @IdPedido = @PEnv, @IdUsuario = @Atencion, @Motivo = 'Prueba: cancelar despues del envio';
END TRY BEGIN CATCH SET @E2 = ERROR_NUMBER(); END CATCH;
BEGIN TRY
    EXEC dbo.usp_Pedido_CambiarEstado @IdPedido = @PCon, @NuevoEstado = 'Entregado', @IdUsuario = @Operador;
END TRY BEGIN CATCH SET @E3 = ERROR_NUMBER(); END CATCH;
INSERT #Aceptacion SELECT '5 Transiciones invalidas',
  CONCAT('Pedido ', @PEnt, ' Entregado; ', @PEnv, ' Enviado; ', @PCon, ' Confirmado; historial ', @HistAntes, ' filas'),
  'Entregado->Preparando; cancelar un Enviado; Confirmado->Entregado (salta pasos)',
  'Tres errores 50004; estados y historial sin cambio',
  CONCAT('errores ', @E1, ', ', @E2, ', ', @E3, '; estados ',
         (SELECT EstadoPedido FROM dbo.PEDIDOS WHERE IdPedido = @PEnt), '/',
         (SELECT EstadoPedido FROM dbo.PEDIDOS WHERE IdPedido = @PEnv), '/',
         (SELECT EstadoPedido FROM dbo.PEDIDOS WHERE IdPedido = @PCon), '; historial ',
         (SELECT COUNT(*) FROM dbo.HISTORIAL_ESTADOS_PEDIDO WHERE IdPedido IN (@PEnt, @PEnv, @PCon)), ' filas'),
  CASE WHEN @E1 = 50004 AND @E2 = 50004 AND @E3 = 50004
        AND (SELECT EstadoPedido FROM dbo.PEDIDOS WHERE IdPedido = @PEnt) = 'Entregado'
        AND (SELECT EstadoPedido FROM dbo.PEDIDOS WHERE IdPedido = @PEnv) = 'Enviado'
        AND (SELECT EstadoPedido FROM dbo.PEDIDOS WHERE IdPedido = @PCon) = 'Confirmado'
        AND (SELECT COUNT(*) FROM dbo.HISTORIAL_ESTADOS_PEDIDO WHERE IdPedido IN (@PEnt, @PEnv, @PCon)) = @HistAntes
       THEN 'PASS' ELSE 'FAIL' END;

/* =====================================================================
   6. CAMBIO DE PRECIO SIN ALTERAR EL HISTORIAL
   ===================================================================== */
DECLARE @Prod INT, @Nom VARCHAR(150), @Mar INT, @Cat INT, @Des VARCHAR(500), @Cos DECIMAL(12,2), @Pre DECIMAL(12,2);
SELECT TOP (1) @Prod = v.IdProducto
FROM dbo.DETALLE_PEDIDO AS d INNER JOIN dbo.VARIANTES_PRODUCTO AS v ON v.IdVariante = d.IdVariante
WHERE d.IdPedido = 1 ORDER BY d.IdDetalle;
SELECT @Nom = Nombre, @Mar = IdMarca, @Cat = IdCategoria, @Des = Descripcion, @Cos = Costo, @Pre = PrecioVenta
FROM dbo.PRODUCTOS WHERE IdProducto = @Prod;
DECLARE @LineasAntes DECIMAL(28,2), @PrecioHistAntes DECIMAL(28,2), @VentasAntes DECIMAL(28,2), @AudAntes INT;
SELECT @LineasAntes = SUM(CAST(d.SubtotalLinea AS DECIMAL(28,2))), @PrecioHistAntes = SUM(CAST(d.PrecioUnitario AS DECIMAL(28,2)))
FROM dbo.DETALLE_PEDIDO AS d INNER JOIN dbo.VARIANTES_PRODUCTO AS v ON v.IdVariante = d.IdVariante
WHERE v.IdProducto = @Prod;
SELECT @VentasAntes = SUM(CAST(IngresoNeto AS DECIMAL(28,2))) FROM dbo.vw_VentasLinea;
SELECT @AudAntes = COUNT(*) FROM dbo.AUDITORIA_CAMBIOS WHERE TablaAfectada = 'PRODUCTOS' AND IdRegistro = CAST(@Prod AS VARCHAR(100));
SET @Err = 0; SET @Msg = NULL;
DECLARE @PrecioNuevo DECIMAL(12,2) = @Pre + 5;
BEGIN TRY
    EXEC dbo.usp_Producto_Actualizar @IdProducto = @Prod, @Nombre = @Nom, @IdMarca = @Mar, @IdCategoria = @Cat,
         @Descripcion = @Des, @Costo = @Cos, @PrecioVenta = @PrecioNuevo;
END TRY
BEGIN CATCH
    SELECT @Err = ERROR_NUMBER(), @Msg = ERROR_MESSAGE();
END CATCH;
DECLARE @LineasDesp DECIMAL(28,2), @PrecioHistDesp DECIMAL(28,2);
SELECT @LineasDesp = SUM(CAST(d.SubtotalLinea AS DECIMAL(28,2))), @PrecioHistDesp = SUM(CAST(d.PrecioUnitario AS DECIMAL(28,2)))
FROM dbo.DETALLE_PEDIDO AS d INNER JOIN dbo.VARIANTES_PRODUCTO AS v ON v.IdVariante = d.IdVariante
WHERE v.IdProducto = @Prod;
INSERT #Aceptacion SELECT '6 Cambio de precio sin alterar el historial',
  CONCAT('Producto ', @Prod, ' precio ', @Pre, '; lineas historicas ', @LineasAntes, ' u.m.; ventas totales ', @VentasAntes),
  CONCAT('usp_Producto_Actualizar @PrecioVenta = ', @PrecioNuevo),
  'Catalogo con precio nuevo; lineas, precios historicos y ventas totales iguales; 1 fila de auditoria',
  CONCAT('error ', @Err, '; precio catalogo ', (SELECT PrecioVenta FROM dbo.PRODUCTOS WHERE IdProducto = @Prod),
         '; lineas ', @LineasDesp, '; suma precios historicos ', @PrecioHistAntes, '->', @PrecioHistDesp,
         '; ventas ', (SELECT SUM(CAST(IngresoNeto AS DECIMAL(28,2))) FROM dbo.vw_VentasLinea),
         '; auditoria +', (SELECT COUNT(*) FROM dbo.AUDITORIA_CAMBIOS
                           WHERE TablaAfectada = 'PRODUCTOS' AND IdRegistro = CAST(@Prod AS VARCHAR(100))) - @AudAntes),
  CASE WHEN @Err = 0 AND (SELECT PrecioVenta FROM dbo.PRODUCTOS WHERE IdProducto = @Prod) = @PrecioNuevo
        AND @LineasDesp = @LineasAntes AND @PrecioHistDesp = @PrecioHistAntes
        AND (SELECT SUM(CAST(IngresoNeto AS DECIMAL(28,2))) FROM dbo.vw_VentasLinea) = @VentasAntes
        AND (SELECT COUNT(*) FROM dbo.AUDITORIA_CAMBIOS
             WHERE TablaAfectada = 'PRODUCTOS' AND IdRegistro = CAST(@Prod AS VARCHAR(100))) = @AudAntes + 1
       THEN 'PASS' ELSE 'FAIL' END;
-- Se restituye el precio original (deja una segunda fila de auditoria).
EXEC dbo.usp_Producto_Actualizar @IdProducto = @Prod, @Nombre = @Nom, @IdMarca = @Mar, @IdCategoria = @Cat,
     @Descripcion = @Des, @Costo = @Cos, @PrecioVenta = @Pre;

/* =====================================================================
   7. DUPLICADOS RECHAZADOS (resena, marca y SKU)
   ===================================================================== */
DECLARE @RCli INT, @RProd INT, @IdNuevo INT, @NResenas INT = (SELECT COUNT(*) FROM dbo.RESENAS),
        @NMarcas INT = (SELECT COUNT(*) FROM dbo.MARCAS), @MarcaExistente VARCHAR(80), @SkuExistente VARCHAR(40);
SELECT TOP (1) @RCli = IdCliente, @RProd = IdProducto FROM dbo.RESENAS ORDER BY IdResena;
SELECT TOP (1) @MarcaExistente = NombreMarca FROM dbo.MARCAS ORDER BY IdMarca;
SELECT TOP (1) @SkuExistente = SKU FROM dbo.VARIANTES_PRODUCTO ORDER BY IdVariante;
SELECT @E1 = 0, @E2 = 0, @E3 = 0;
BEGIN TRY
    EXEC dbo.usp_Resena_Crear @IdCliente = @RCli, @IdProducto = @RProd, @Calificacion = 4,
         @Comentario = 'Duplicado de prueba', @IdResena = @IdNuevo OUTPUT;
END TRY BEGIN CATCH SET @E1 = ERROR_NUMBER(); END CATCH;
BEGIN TRY
    EXEC dbo.usp_Marca_Crear @NombreMarca = @MarcaExistente, @IdMarca = @IdNuevo OUTPUT;
END TRY BEGIN CATCH SET @E2 = ERROR_NUMBER(); END CATCH;
BEGIN TRY
    EXEC dbo.usp_Variante_Crear @IdProducto = @ProdBasica, @SKU = @SkuExistente, @Talla = 'XXL', @Color = 'Gris',
         @StockMinimo = 1, @IdVariante = @IdNuevo OUTPUT;
END TRY BEGIN CATCH SET @E3 = ERROR_NUMBER(); END CATCH;
INSERT #Aceptacion SELECT '7 Duplicados rechazados',
  CONCAT('Resena existente cliente ', @RCli, '/producto ', @RProd, '; marca ', @MarcaExistente, '; SKU ', @SkuExistente),
  'usp_Resena_Crear, usp_Marca_Crear y usp_Variante_Crear con datos repetidos',
  'Tres errores 50003; conteos de resenas y marcas sin cambio',
  CONCAT('errores ', @E1, ', ', @E2, ', ', @E3, '; resenas ', @NResenas, '->', (SELECT COUNT(*) FROM dbo.RESENAS),
         '; marcas ', @NMarcas, '->', (SELECT COUNT(*) FROM dbo.MARCAS)),
  CASE WHEN @E1 = 50003 AND @E2 = 50003 AND @E3 = 50003
        AND (SELECT COUNT(*) FROM dbo.RESENAS) = @NResenas AND (SELECT COUNT(*) FROM dbo.MARCAS) = @NMarcas
       THEN 'PASS' ELSE 'FAIL' END;

/* =====================================================================
   8. TRIGGER DE AUDITORIA SOBRE VARIAS FILAS (una sola instruccion)
   El UPDATE directo es un fixture de prueba: el trigger debe auditar cada
   fila con valor anterior, nuevo, fecha y usuario. Luego se revierte.
   ===================================================================== */
DECLARE @MaxAud INT = (SELECT ISNULL(MAX(IdAuditoria), 0) FROM dbo.AUDITORIA_CAMBIOS);
DECLARE @Tres TABLE (IdProducto INT PRIMARY KEY);
INSERT @Tres SELECT TOP (3) IdProducto FROM dbo.PRODUCTOS WHERE Estado = 'Activo' ORDER BY IdProducto;
EXEC sys.sp_set_session_context @key = N'IdUsuario', @value = @Admin;
UPDATE dbo.PRODUCTOS SET Costo = Costo + 0.01 WHERE IdProducto IN (SELECT IdProducto FROM @Tres);
DECLARE @Aud INT, @AudOk INT;
SELECT @Aud = COUNT(*),
       @AudOk = SUM(CASE WHEN a.IdUsuario = @Admin AND a.LoginSQL = SUSER_SNAME() AND a.TipoOperacion = 'UPDATE'
                          AND a.ValoresAnteriores LIKE '%Costo=' + CAST(p.Costo - 0.01 AS VARCHAR(20)) + '%'
                          AND a.ValoresNuevos     LIKE '%Costo=' + CAST(p.Costo AS VARCHAR(20)) + '%'
                          AND a.FechaOperacion >= DATEADD(MINUTE, -5, SYSDATETIME())
                         THEN 1 ELSE 0 END)
FROM dbo.AUDITORIA_CAMBIOS AS a
INNER JOIN dbo.PRODUCTOS AS p ON CAST(p.IdProducto AS VARCHAR(100)) = a.IdRegistro
WHERE a.IdAuditoria > @MaxAud AND a.TablaAfectada = 'PRODUCTOS';
UPDATE dbo.PRODUCTOS SET Costo = Costo - 0.01 WHERE IdProducto IN (SELECT IdProducto FROM @Tres);
EXEC sys.sp_set_session_context @key = N'IdUsuario', @value = NULL;
SELECT @E1 = 0, @E2 = 0;
BEGIN TRY
    UPDATE dbo.HISTORIAL_ESTADOS_PEDIDO SET Observacion = 'Intento de edicion'
    WHERE IdHistorial = (SELECT MIN(IdHistorial) FROM dbo.HISTORIAL_ESTADOS_PEDIDO);
END TRY BEGIN CATCH SET @E1 = ERROR_NUMBER(); END CATCH;
BEGIN TRY
    DELETE FROM dbo.MOVIMIENTOS_INVENTARIO WHERE IdMovimiento = (SELECT MIN(IdMovimiento) FROM dbo.MOVIMIENTOS_INVENTARIO);
END TRY BEGIN CATCH SET @E2 = ERROR_NUMBER(); END CATCH;
INSERT #Aceptacion SELECT '8 Triggers: auditoria multifila e inmutabilidad',
  CONCAT('Productos ', (SELECT STRING_AGG(CAST(IdProducto AS VARCHAR(10)), ',') FROM @Tres),
         '; ultima auditoria ', @MaxAud),
  'UPDATE de 3 productos en una sola instruccion (Costo + 0.01); UPDATE a HISTORIAL; DELETE a MOVIMIENTOS',
  '3 filas de auditoria con anterior, nuevo, fecha, login y usuario; historial y movimientos rechazan con 50004',
  CONCAT(@Aud, ' filas de auditoria (', ISNULL(@AudOk, 0), ' completas); historial error ', @E1,
         '; movimientos error ', @E2),
  CASE WHEN @Aud = 3 AND @AudOk = 3 AND @E1 = 50004 AND @E2 = 50004 THEN 'PASS' ELSE 'FAIL' END;

/* =====================================================================
   9. SALDOS FINALES Y AUSENCIA DE PEDIDOS PARCIALES
   ===================================================================== */
INSERT #A5 EXEC dbo.usp_A5_CalidadDatos;
INSERT #Aceptacion SELECT '9 Saldos y pedidos parciales',
  CONCAT(@PedidosInicio, ' pedidos al inicio'),
  'usp_A5_CalidadDatos y consultas de control',
  '1 pedido nuevo (el de la prueba 1); 0 pedidos sin lineas o sin pago; stock = suma de movimientos; 0 negativos',
  CONCAT((SELECT COUNT(*) FROM dbo.PEDIDOS) - @PedidosInicio, ' pedidos nuevos; sin lineas ',
         (SELECT COUNT(*) FROM dbo.PEDIDOS AS p WHERE NOT EXISTS (SELECT 1 FROM dbo.DETALLE_PEDIDO AS d WHERE d.IdPedido = p.IdPedido)),
         '; sin pago ', (SELECT COUNT(*) FROM dbo.PEDIDOS AS p WHERE NOT EXISTS (SELECT 1 FROM dbo.PAGOS AS g WHERE g.IdPedido = p.IdPedido)),
         '; stock no conciliado ', (SELECT RegistrosConIncidencia FROM #A5 WHERE IdControl = 5),
         '; negativos ', (SELECT RegistrosConIncidencia FROM #A5 WHERE IdControl = 4),
         '; totales no conciliados ', (SELECT RegistrosConIncidencia FROM #A5 WHERE IdControl = 3)),
  CASE WHEN (SELECT COUNT(*) FROM dbo.PEDIDOS) = @PedidosInicio + 1
        AND NOT EXISTS (SELECT 1 FROM dbo.PEDIDOS AS p WHERE NOT EXISTS (SELECT 1 FROM dbo.DETALLE_PEDIDO AS d WHERE d.IdPedido = p.IdPedido))
        AND NOT EXISTS (SELECT 1 FROM dbo.PEDIDOS AS p WHERE NOT EXISTS (SELECT 1 FROM dbo.PAGOS AS g WHERE g.IdPedido = p.IdPedido))
        AND NOT EXISTS (SELECT 1 FROM #A5 WHERE IdControl IN (3, 4, 5) AND RegistrosConIncidencia <> 0)
       THEN 'PASS' ELSE 'FAIL' END;

SELECT Id, Caso, EstadoInicial, Accion, Esperado, Obtenido, Resultado FROM #Aceptacion ORDER BY Id;
IF EXISTS (SELECT 1 FROM #Aceptacion WHERE Resultado <> 'PASS')
    THROW 51499, 'Hay pruebas de aceptacion en FAIL; revisar la tabla de resultados.', 1;
PRINT CONCAT('PASS: ', (SELECT COUNT(*) FROM #Aceptacion), ' pruebas de aceptacion. Falta 07g (dos sesiones).');
GO
