/* JIGLEMA | Punto 4. Dos compras simultaneas de la ULTIMA unidad (paso 1 de 4).
   Preparar el escenario en una copia de pruebas (deja datos):
     - variante ACEP-ULTIMA-UNIDAD con stock exactamente 1 (entrada registrada);
     - clientes 1-1592-2176 (A) y 1-1629-2187 (B), cada uno con esa variante
       x1 en su carrito. El carrito no reserva stock: ambos pueden agregarla.
   Despues:
     paso 2: abrir una ventana de consulta y ejecutar 07g_concurrencia_2_sesion_A.sql
             (compra con @DemoraPrueba = 15 s: bloquea el stock y espera);
     paso 3: dentro de esos 15 s, en OTRA ventana (otra sesion), ejecutar
             07g_concurrencia_3_sesion_B.sql. B queda esperando el bloqueo;
     paso 4: cuando ambas terminen, ejecutar 07g_concurrencia_4_verificar.sql.
*/
USE JIGLEMA;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;
IF EXISTS (SELECT 1 FROM dbo.VARIANTES_PRODUCTO WHERE SKU = 'ACEP-ULTIMA-UNIDAD')
    THROW 51500, 'El escenario ya fue preparado en esta base. Reconstruir con 01-06b para repetirlo.', 1;

DECLARE @Prod INT = (SELECT IdProducto FROM dbo.PRODUCTOS WHERE Nombre = 'Camiseta Basica Algodon'),
        @Operador INT = (SELECT IdUsuario FROM dbo.USUARIOS WHERE Correo = 'operador@jiglema.test'),
        @CliA INT = (SELECT IdCliente FROM dbo.CLIENTES WHERE Identificacion = '1-1592-2176'),
        @CliB INT = (SELECT IdCliente FROM dbo.CLIENTES WHERE Identificacion = '1-1629-2187'),
        @Var INT, @Mov INT, @Carrito INT;

EXEC dbo.usp_Variante_Crear @IdProducto = @Prod, @SKU = 'ACEP-ULTIMA-UNIDAD', @Talla = 'XXL', @Color = 'Gris',
     @StockMinimo = 0, @IdVariante = @Var OUTPUT;
EXEC dbo.usp_Inventario_RegistrarMovimiento @IdVariante = @Var, @TipoMovimiento = 'Entrada', @Cantidad = 1,
     @Motivo = 'Prueba de concurrencia: ultima unidad', @IdUsuario = @Operador, @IdMovimiento = @Mov OUTPUT;

EXEC dbo.usp_Carrito_Vaciar @IdCliente = @CliA;
EXEC dbo.usp_Carrito_Vaciar @IdCliente = @CliB;
EXEC dbo.usp_Carrito_AgregarLinea @IdCliente = @CliA, @IdVariante = @Var, @Cantidad = 1, @IdCarrito = @Carrito OUTPUT;
EXEC dbo.usp_Carrito_AgregarLinea @IdCliente = @CliB, @IdVariante = @Var, @Cantidad = 1, @IdCarrito = @Carrito OUTPUT;

SELECT 'Estado inicial' AS Paso, v.SKU, i.StockActual,
       (SELECT COUNT(*) FROM dbo.DETALLE_CARRITO AS d INNER JOIN dbo.CARRITOS AS c ON c.IdCarrito = d.IdCarrito
        WHERE d.IdVariante = v.IdVariante AND c.Estado = 'Activo') AS CarritosConLaUnidad,
       (SELECT COUNT(*) FROM dbo.PEDIDOS) AS PedidosTotales
FROM dbo.VARIANTES_PRODUCTO AS v INNER JOIN dbo.INVENTARIO AS i ON i.IdVariante = v.IdVariante
WHERE v.IdVariante = @Var;
-- Esperado: StockActual = 1, CarritosConLaUnidad = 2.
GO
