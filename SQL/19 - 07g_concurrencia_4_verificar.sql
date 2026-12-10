/* JIGLEMA | Punto 4. Concurrencia, paso 4: verificacion de saldos.
   No basta con el mensaje de error: se comprueba que solo UNA compra
   quedo registrada, que el stock es 0 (nunca negativo), que existe una
   sola salida por venta y que el stock concilia con los movimientos.
*/
USE JIGLEMA;
GO
SET NOCOUNT ON;
DECLARE @Var INT = (SELECT IdVariante FROM dbo.VARIANTES_PRODUCTO WHERE SKU = 'ACEP-ULTIMA-UNIDAD');
IF @Var IS NULL THROW 51501, 'Primero ejecutar 07g_concurrencia_1_preparar.sql.', 1;
DECLARE @CliA INT = (SELECT IdCliente FROM dbo.CLIENTES WHERE Identificacion = '1-1592-2176'),
        @CliB INT = (SELECT IdCliente FROM dbo.CLIENTES WHERE Identificacion = '1-1629-2187');
DECLARE @Pedidos INT = (SELECT COUNT(DISTINCT IdPedido) FROM dbo.DETALLE_PEDIDO WHERE IdVariante = @Var),
        @Stock INT = (SELECT StockActual FROM dbo.INVENTARIO WHERE IdVariante = @Var),
        @Movs INT = (SELECT SUM(Cantidad) FROM dbo.MOVIMIENTOS_INVENTARIO WHERE IdVariante = @Var),
        @Salidas INT = (SELECT COUNT(*) FROM dbo.MOVIMIENTOS_INVENTARIO WHERE IdVariante = @Var AND TipoMovimiento = 'Salida'),
        @Ganador INT = (SELECT MIN(p.IdCliente) FROM dbo.PEDIDOS AS p
                        INNER JOIN dbo.DETALLE_PEDIDO AS d ON d.IdPedido = p.IdPedido WHERE d.IdVariante = @Var),
        @CarritoPerdedor VARCHAR(15);
SELECT @CarritoPerdedor = c.Estado FROM dbo.CARRITOS AS c
WHERE c.IdCliente = CASE WHEN @Ganador = @CliA THEN @CliB ELSE @CliA END AND c.Estado = 'Activo';

SELECT 'Concurrencia: ultima unidad' AS Caso,
       'Stock inicial 1; dos carritos con la unidad; A con demora de 15 s, B en otra sesion' AS EstadoInicial,
       '1 pedido; stock 0; 1 salida; stock = suma de movimientos; el perdedor conserva su carrito Activo' AS Esperado,
       CONCAT(@Pedidos, ' pedido(s); stock ', @Stock, '; ', @Salidas, ' salida(s); suma movimientos ', @Movs,
              '; gano cliente ', @Ganador, '; carrito del otro ', ISNULL(@CarritoPerdedor, 'sin carrito activo')) AS Obtenido,
       CASE WHEN @Pedidos = 1 AND @Stock = 0 AND @Salidas = 1 AND @Movs = @Stock
                 AND @Ganador IN (@CliA, @CliB) AND @CarritoPerdedor = 'Activo'
            THEN 'PASS' ELSE 'FAIL' END AS Resultado;

-- Detalle para la evidencia
SELECT p.IdPedido, p.IdCliente, p.FechaPedido, p.EstadoPedido, d.Cantidad
FROM dbo.PEDIDOS AS p INNER JOIN dbo.DETALLE_PEDIDO AS d ON d.IdPedido = p.IdPedido
WHERE d.IdVariante = @Var;
SELECT IdMovimiento, TipoMovimiento, Cantidad, IdPedido, Motivo, FechaMovimiento
FROM dbo.MOVIMIENTOS_INVENTARIO WHERE IdVariante = @Var ORDER BY IdMovimiento;

IF NOT (@Pedidos = 1 AND @Stock = 0 AND @Salidas = 1 AND @Movs = @Stock
        AND @Ganador IN (@CliA, @CliB) AND @CarritoPerdedor = 'Activo')
    THROW 51599, 'La prueba de concurrencia no cumple lo esperado; revisar el detalle.', 1;
PRINT 'PASS: una sola compra de la ultima unidad; saldos conciliados.';
GO
