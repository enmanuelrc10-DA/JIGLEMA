/*
=====================================================================
PROYECTO II - INTRODUCCION AL ANALISIS DE DATOS
Script 03b: SP operativos - carrito y promociones
(base de datos JIGLEMA, tienda de ropa)

Requiere: 01, 02 y 03a ejecutados.
Re-ejecutable: usa CREATE OR ALTER.
Misma convencion de errores que 03a (50001 a 50004, THROW).

REGLAS DE NEGOCIO DE ESTE SCRIPT
  Persistencia: el carrito de un cliente vive en CARRITOS y
    DETALLE_CARRITO; un cliente tiene un solo carrito Activo (lo
    garantiza el indice unico filtrado UX_CARRITOS_Activo_Cliente).
  Linea: un SKU aparece una sola vez por carrito; agregar el mismo SKU
    suma cantidades.
  Stock: se valida al agregar o modificar (la cantidad en carrito no
    puede superar el stock actual), pero el carrito NO reserva stock.
    La validacion definitiva ocurre en la compra (script 03c).
  Calculo (se repite identico en la compra, por eso vive en funciones):
    Subtotal  = suma de Cantidad * PrecioUnitario de las lineas
                (antes de descuentos y envio)
    Descuento = suma de Cantidad * DescuentoUnitario
    Envio     = dbo.fn_CostoEnvio(Subtotal - Descuento)
    Total     = Subtotal - Descuento + Envio
  Descuentos: las promociones NO se combinan. Cada producto recibe, como
    maximo, la promocion vigente de mayor descuento por unidad
    (dbo.fn_MejorPromocion). El descuento por unidad nunca supera el
    precio, por lo que ni la linea ni el total pueden ser negativos.
  Envio: gratis. fn_CostoEnvio devuelve siempre 0. Si el negocio cambia
    la politica, solo se modifica esa funcion.
  Alcance: solo carritos de clientes registrados. La columna
    IdentificadorSesion de CARRITOS no se usa en este alcance.
=====================================================================
*/

USE JIGLEMA;
GO

/* =====================================================================
   FUNCION: dbo.fn_CostoEnvio
   Politica vigente: envio gratis (0.00). Recibe el monto despues de
   descuento por si la politica cambia a "gratis sobre un umbral".
   ===================================================================== */
CREATE OR ALTER FUNCTION dbo.fn_CostoEnvio (@MontoDespuesDescuento DECIMAL(12,2))
RETURNS DECIMAL(12,2)
AS
BEGIN
    RETURN CAST(0 AS DECIMAL(12,2));
END;
GO

/* =====================================================================
   FUNCION: dbo.fn_CarritoLineas
   Lineas de un carrito con precio, costo y descuento vigentes, y el
   indicador Disponible (variante y producto activos y stock suficiente).
   Las reutilizan usp_Carrito_Obtener y la compra (03c).
   ===================================================================== */

CREATE OR ALTER FUNCTION dbo.fn_CarritoLineas (@IdCarrito INT)
RETURNS TABLE
AS
RETURN
(
    SELECT
        dc.IdDetalleCarrito,
        dc.IdVariante,
        v.SKU,
        v.Talla,
        v.Color,
        pr.IdProducto,
        pr.Nombre                                            AS NombreProducto,
        dc.Cantidad,
        pr.PrecioVenta                                       AS PrecioUnitario,
        pr.Costo                                             AS CostoUnitario,
        CAST(ISNULL(o.DescuentoUnitario, 0) AS DECIMAL(12,2)) AS DescuentoUnitario,
        o.IdProductoPromocion,
        o.NombrePromocion,
        CAST(pr.PrecioVenta - ISNULL(o.DescuentoUnitario, 0)
             AS DECIMAL(12,2))                               AS PrecioFinalUnitario,
        CAST(dc.Cantidad * pr.PrecioVenta AS DECIMAL(12,2))  AS SubtotalBruto,
        CAST(dc.Cantidad * ISNULL(o.DescuentoUnitario, 0)
             AS DECIMAL(12,2))                               AS DescuentoLinea,
        CAST(dc.Cantidad * (pr.PrecioVenta - ISNULL(o.DescuentoUnitario, 0))
             AS DECIMAL(12,2))                               AS SubtotalLinea,
        i.StockActual,
        CAST(CASE WHEN v.Estado = 'Activo'
                   AND pr.Estado = 'Activo'
                   AND i.StockActual >= dc.Cantidad
                  THEN 1 ELSE 0 END AS BIT)                  AS Disponible
    FROM dbo.DETALLE_CARRITO AS dc
    INNER JOIN dbo.VARIANTES_PRODUCTO AS v  ON v.IdVariante  = dc.IdVariante
    INNER JOIN dbo.PRODUCTOS          AS pr ON pr.IdProducto = v.IdProducto
    INNER JOIN dbo.INVENTARIO         AS i  ON i.IdVariante  = dc.IdVariante
    OUTER APPLY dbo.fn_MejorPromocion(pr.IdProducto) AS o
    WHERE dc.IdCarrito = @IdCarrito
);
GO

/* =====================================================================
   Agregar una linea al carrito (crea el carrito si no hay uno activo).
   Si el SKU ya esta en el carrito, suma la cantidad.
   ===================================================================== */


--Crear carrito enn linea

CREATE OR ALTER PROCEDURE dbo.usp_Carrito_AgregarLinea
    @IdCliente  INT,
    @IdVariante INT,
    @Cantidad   INT,
    @IdCarrito  INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @CantActual INT = 0;
    DECLARE @Stock      INT;

    IF @Cantidad IS NULL OR @Cantidad <= 0
        THROW 50001, 'La cantidad debe ser mayor que cero.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.CLIENTES WHERE IdCliente = @IdCliente AND Estado = 'Activo')
        THROW 50002, 'El cliente no existe o esta inactivo.', 1;
    IF NOT EXISTS (SELECT 1
                   FROM dbo.VARIANTES_PRODUCTO AS v
                   INNER JOIN dbo.PRODUCTOS AS p ON p.IdProducto = v.IdProducto
                   WHERE v.IdVariante = @IdVariante
                     AND v.Estado = 'Activo' AND p.Estado = 'Activo')
        THROW 50002, 'La variante no existe o no esta disponible para la venta.', 1;

    SELECT @Stock = StockActual FROM dbo.INVENTARIO WHERE IdVariante = @IdVariante;

    BEGIN TRY
        BEGIN TRANSACTION;

        SELECT @IdCarrito = IdCarrito
        FROM dbo.CARRITOS
        WHERE IdCliente = @IdCliente AND Estado = 'Activo';

        IF @IdCarrito IS NULL
        BEGIN
            INSERT INTO dbo.CARRITOS (IdCliente) VALUES (@IdCliente);
            SET @IdCarrito = SCOPE_IDENTITY();
        END;

        SELECT @CantActual = Cantidad
        FROM dbo.DETALLE_CARRITO
        WHERE IdCarrito = @IdCarrito AND IdVariante = @IdVariante;

        IF @CantActual + @Cantidad > ISNULL(@Stock, 0)
            THROW 50004, 'Stock insuficiente para la cantidad solicitada.', 1;

        IF EXISTS (SELECT 1 FROM dbo.DETALLE_CARRITO
                   WHERE IdCarrito = @IdCarrito AND IdVariante = @IdVariante)
            UPDATE dbo.DETALLE_CARRITO
            SET Cantidad = Cantidad + @Cantidad,
                FechaActualizacion = SYSDATETIME()
            WHERE IdCarrito = @IdCarrito AND IdVariante = @IdVariante;
        ELSE
            INSERT INTO dbo.DETALLE_CARRITO (IdCarrito, IdVariante, Cantidad)
            VALUES (@IdCarrito, @IdVariante, @Cantidad);

        UPDATE dbo.CARRITOS SET FechaActualizacion = SYSDATETIME()
        WHERE IdCarrito = @IdCarrito;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO


--Modificar Carrito

-- Fija la cantidad de una linea existente (valor final, no incremento).
CREATE OR ALTER PROCEDURE dbo.usp_Carrito_ModificarLinea
    @IdCliente  INT,
    @IdVariante INT,
    @Cantidad   INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @IdCarrito INT;
    DECLARE @Stock     INT;

    IF @Cantidad IS NULL OR @Cantidad <= 0
        THROW 50001, 'La cantidad debe ser mayor que cero. Para quitar la linea use usp_Carrito_RetirarLinea.', 1;

    SELECT @IdCarrito = IdCarrito
    FROM dbo.CARRITOS
    WHERE IdCliente = @IdCliente AND Estado = 'Activo';

    IF @IdCarrito IS NULL
        THROW 50002, 'El cliente no tiene un carrito activo.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.DETALLE_CARRITO
                   WHERE IdCarrito = @IdCarrito AND IdVariante = @IdVariante)
        THROW 50002, 'Esa variante no esta en el carrito.', 1;

    SELECT @Stock = StockActual FROM dbo.INVENTARIO WHERE IdVariante = @IdVariante;
    IF @Cantidad > ISNULL(@Stock, 0)
        THROW 50004, 'Stock insuficiente para la cantidad solicitada.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        UPDATE dbo.DETALLE_CARRITO
        SET Cantidad = @Cantidad, FechaActualizacion = SYSDATETIME()
        WHERE IdCarrito = @IdCarrito AND IdVariante = @IdVariante;

        UPDATE dbo.CARRITOS SET FechaActualizacion = SYSDATETIME()
        WHERE IdCarrito = @IdCarrito;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO


--Eliminar carrito

CREATE OR ALTER PROCEDURE dbo.usp_Carrito_RetirarLinea
    @IdCliente  INT,
    @IdVariante INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @IdCarrito INT;

    SELECT @IdCarrito = IdCarrito
    FROM dbo.CARRITOS
    WHERE IdCliente = @IdCliente AND Estado = 'Activo';

    IF @IdCarrito IS NULL
        THROW 50002, 'El cliente no tiene un carrito activo.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.DETALLE_CARRITO
                   WHERE IdCarrito = @IdCarrito AND IdVariante = @IdVariante)
        THROW 50002, 'Esa variante no esta en el carrito.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        DELETE FROM dbo.DETALLE_CARRITO
        WHERE IdCarrito = @IdCarrito AND IdVariante = @IdVariante;

        UPDATE dbo.CARRITOS SET FechaActualizacion = SYSDATETIME()
        WHERE IdCarrito = @IdCarrito;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

--Quitar lineas del carritoo y que el carrito siga activo

-- Quita todas las lineas; el carrito sigue activo. Sin carrito no hace nada.
CREATE OR ALTER PROCEDURE dbo.usp_Carrito_Vaciar
    @IdCliente INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @IdCarrito INT;

    SELECT @IdCarrito = IdCarrito
    FROM dbo.CARRITOS
    WHERE IdCliente = @IdCliente AND Estado = 'Activo';

    IF @IdCarrito IS NULL
        RETURN;

    BEGIN TRY
        BEGIN TRANSACTION;

        DELETE FROM dbo.DETALLE_CARRITO WHERE IdCarrito = @IdCarrito;
        UPDATE dbo.CARRITOS SET FechaActualizacion = SYSDATETIME()
        WHERE IdCarrito = @IdCarrito;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-- Consultar el carrito

-- Consulta el carrito con precios y promociones vigentes. 2 resultados:
--   1) lineas del carrito (vacio si no hay carrito)
--   2) totales: Subtotal, Descuento, Envio, Total y ListoParaComprar
CREATE OR ALTER PROCEDURE dbo.usp_Carrito_Obtener
    @IdCliente INT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @IdCarrito INT;

    IF NOT EXISTS (SELECT 1 FROM dbo.CLIENTES WHERE IdCliente = @IdCliente)
        THROW 50002, 'El cliente no existe.', 1;

    SELECT @IdCarrito = IdCarrito
    FROM dbo.CARRITOS
    WHERE IdCliente = @IdCliente AND Estado = 'Activo';

    SELECT l.IdVariante, l.SKU, l.NombreProducto, l.Talla, l.Color,
           l.Cantidad, l.PrecioUnitario, l.DescuentoUnitario,
           l.PrecioFinalUnitario, l.NombrePromocion,
           l.SubtotalBruto, l.DescuentoLinea, l.SubtotalLinea,
           l.StockActual, l.Disponible
    FROM dbo.fn_CarritoLineas(ISNULL(@IdCarrito, 0)) AS l
    ORDER BY l.NombreProducto, l.Talla, l.Color;

    SELECT t.IdCarrito,
           t.NumLineas,
           t.Unidades,
           t.Subtotal,
           t.Descuento,
           e.CostoEnvio                                        AS Envio,
           CAST(t.Subtotal - t.Descuento + e.CostoEnvio
                AS DECIMAL(12,2))                              AS Total,
           CAST(CASE WHEN t.NumLineas > 0 AND t.LineasNoDisponibles = 0
                     THEN 1 ELSE 0 END AS BIT)                 AS ListoParaComprar
    FROM (SELECT @IdCarrito                                    AS IdCarrito,
                 COUNT(*)                                      AS NumLineas,
                 ISNULL(SUM(Cantidad), 0)                      AS Unidades,
                 ISNULL(SUM(SubtotalBruto), 0)                 AS Subtotal,
                 ISNULL(SUM(DescuentoLinea), 0)                AS Descuento,
                 ISNULL(SUM(CASE WHEN Disponible = 0 THEN 1 ELSE 0 END), 0)
                                                               AS LineasNoDisponibles
          FROM dbo.fn_CarritoLineas(ISNULL(@IdCarrito, 0))) AS t
    CROSS APPLY (SELECT dbo.fn_CostoEnvio(t.Subtotal - t.Descuento) AS CostoEnvio) AS e;
END;
GO

/* =====================================================================
   PERMISOS
   ===================================================================== */
GRANT EXECUTE ON OBJECT::dbo.usp_Carrito_AgregarLinea   TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Carrito_ModificarLinea TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Carrito_RetirarLinea   TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Carrito_Vaciar         TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Carrito_Obtener        TO rol_operaciones;
GO

PRINT 'Script 03b ejecutado: funciones y SP del carrito creados.';
GO
