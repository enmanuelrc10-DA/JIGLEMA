/*
=====================================================================
PROYECTO II - INTRODUCCION AL ANALISIS DE DATOS
Script 03c: SP operativos - compra, seguimiento y cancelacion
(base de datos JIGLEMA, tienda de ropa)

Requiere: 01, 02, 03a y 03b ejecutados, y -para ejecutar los SP- los
catalogos del script 05 (estados, transiciones, usuario Sistema,
metodos de pago).
Re-ejecutable: usa CREATE OR ALTER.
Misma convencion de errores que 03a (50001 a 50004, THROW).

FLUJO DE ESTADOS (se carga en ESTADOS_PEDIDO y TRANSICIONES_ESTADO)
  Estados (Orden, EsVenta):
     Pendiente 1/0, Confirmado 2/1, Preparando 3/1,
     Enviado 4/1, Entregado 5/1, Cancelado 6/0
  Transiciones permitidas:
     Pendiente  -> Confirmado | Cancelado
     Confirmado -> Preparando | Cancelado
     Preparando -> Enviado    | Cancelado
     Enviado    -> Entregado
  Entregado y Cancelado son finales. No se cancela despues del envio.
  Los SP consultan TRANSICIONES_ESTADO: cambiar el flujo es cambiar
  datos, no codigo.

REGLAS DE ESTE SCRIPT
  Compra: una sola transaccion registra pedido, lineas, pago simulado,
    descuento de stock y movimientos, y marca el carrito como
    Convertido. El pedido nace Pendiente y, al aprobarse el pago
    simulado dentro de la misma transaccion, pasa a Confirmado (queda
    historial de ambos pasos). Si cualquier linea no tiene stock, no
    se registra NADA (sin pedidos parciales).
  Concurrencia: antes de validar, la compra bloquea (UPDLOCK, HOLDLOCK)
    las filas de INVENTARIO de las lineas, en orden ascendente de
    IdVariante (el mismo orden evita interbloqueos). Dos compradores de
    la ultima unidad se serializan: el segundo espera, ve el stock ya
    descontado y es rechazado. CHECK StockActual >= 0 es la ultima
    defensa.
  Precio: la compra toma precio, costo y descuento VIGENTES al momento
    de comprar (no los del carrito) y los guarda en cada linea.
  Cancelacion: solo desde estados con transicion a Cancelado. Reintegra
    el stock una sola vez (reintegra lo que descontaron las salidas del
    pedido; el indice UX_MOVIMIENTOS_INVENTARIO_Cancelacion es la red de
    seguridad) y marca el pago como Reembolsado. Un segundo intento es
    rechazado.
  Fechas opcionales (@FechaPedido, @FechaCambio): la aplicacion las
    omite (fecha actual); la carga historica del script 05 las informa.
    No pueden ser futuras ni anteriores al ultimo cambio del pedido.
  Responsable: todo cambio recibe un @IdUsuario activo.
  Prueba de concurrencia: usp_Pedido_Comprar acepta @DemoraPrueba
    ('00:00:10', por ejemplo). Espera ese tiempo DESPUES de bloquear el
    stock, lo que permite ejecutar la segunda compra en otra sesion y
    comprobar que queda rechazada. Es solo para el script 07.
=====================================================================
*/

USE JIGLEMA;
GO

/* =====================================================================
   COMPRA
   Convierte el carrito activo del cliente en un pedido confirmado.
   Devuelve el IdPedido por OUTPUT.
   ===================================================================== */

---Hace que el carrito se vuelva una compra

CREATE OR ALTER PROCEDURE dbo.usp_Pedido_Comprar
    @IdCliente    INT,
    @IdDireccion  INT,
    @IdMetodoPago INT,
    @IdUsuario    INT,
    @FechaPedido  DATETIME2 = NULL,
    @IdPedido     INT OUTPUT,
    @DemoraPrueba CHAR(8)   = NULL   -- SOLO pruebas de concurrencia ('hh:mm:ss')
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @IdCarrito INT;
    DECLARE @Ahora     DATETIME2;
    DECLARE @Subtotal  DECIMAL(12,2);
    DECLARE @Descuento DECIMAL(12,2);
    DECLARE @Envio     DECIMAL(12,2);
    DECLARE @Total     DECIMAL(12,2);
    DECLARE @Prov      VARCHAR(50);
    DECLARE @Cant      VARCHAR(80);
    DECLARE @Dist      VARCHAR(80);
    DECLARE @Exacta    VARCHAR(500);
    DECLARE @IdVar     INT = 0;
    DECLARE @Bloqueo   INT;
    DECLARE @SkuFalla  VARCHAR(40);
    DECLARE @Msg       NVARCHAR(2048);

    IF @FechaPedido IS NOT NULL AND @FechaPedido > SYSDATETIME()
        THROW 50001, 'La fecha del pedido no puede ser futura.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.CLIENTES WHERE IdCliente = @IdCliente AND Estado = 'Activo')
        THROW 50002, 'El cliente no existe o esta inactivo.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.USUARIOS WHERE IdUsuario = @IdUsuario AND Estado = 'Activo')
        THROW 50002, 'El usuario responsable no existe o esta inactivo.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.METODOS_PAGO WHERE IdMetodoPago = @IdMetodoPago AND Estado = 'Activo')
        THROW 50002, 'El metodo de pago no existe o esta inactivo.', 1;

    SELECT @Prov = Provincia, @Cant = Canton, @Dist = Distrito, @Exacta = DireccionExacta
    FROM dbo.DIRECCIONES_CLIENTE
    WHERE IdDireccion = @IdDireccion AND IdCliente = @IdCliente AND Estado = 'Activo';
    IF @Prov IS NULL
        THROW 50002, 'La direccion no existe, esta inactiva o no pertenece al cliente.', 1;

    SELECT @IdCarrito = IdCarrito
    FROM dbo.CARRITOS
    WHERE IdCliente = @IdCliente AND Estado = 'Activo';
    IF @IdCarrito IS NULL
        THROW 50002, 'El cliente no tiene un carrito activo.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.DETALLE_CARRITO WHERE IdCarrito = @IdCarrito)
        THROW 50004, 'El carrito esta vacio.', 1;

    SET @Ahora = ISNULL(@FechaPedido, SYSDATETIME());

    BEGIN TRY
        BEGIN TRANSACTION;

        -- 1) Bloqueo ordenado del inventario de las lineas
        WHILE 1 = 1
        BEGIN
            SELECT TOP (1) @IdVar = IdVariante
            FROM dbo.DETALLE_CARRITO
            WHERE IdCarrito = @IdCarrito AND IdVariante > @IdVar
            ORDER BY IdVariante;

            IF @@ROWCOUNT = 0 BREAK;

            SELECT @Bloqueo = StockActual
            FROM dbo.INVENTARIO WITH (UPDLOCK, HOLDLOCK)
            WHERE IdVariante = @IdVar;
        END;

        -- Gancho de prueba: con el stock ya bloqueado, espera para poder
        -- lanzar la segunda compra desde otra sesion (script 07).
        -- La aplicacion NUNCA lo informa.
        IF @DemoraPrueba IS NOT NULL
            WAITFOR DELAY @DemoraPrueba;

        -- 2) Lineas con precios vigentes y stock ya protegido por el bloqueo
        SELECT l.*
        INTO #Lineas
        FROM dbo.fn_CarritoLineas(@IdCarrito) AS l;

        -- 3) Una linea sin stock (o no vendible) impide la compra completa
        SELECT TOP (1) @SkuFalla = SKU
        FROM #Lineas
        WHERE Disponible = 0
        ORDER BY SKU;

        IF @SkuFalla IS NOT NULL
        BEGIN
            SET @Msg = CONCAT('Sin stock suficiente o producto no disponible para el SKU ',
                              @SkuFalla, '. La compra completa fue rechazada.');
            THROW 50004, @Msg, 1;
        END;

        -- 4) Totales
        SELECT @Subtotal  = SUM(SubtotalBruto),
               @Descuento = SUM(DescuentoLinea)
        FROM #Lineas;
        SET @Envio = dbo.fn_CostoEnvio(@Subtotal - @Descuento);
        SET @Total = @Subtotal - @Descuento + @Envio;

        IF @Total <= 0
            THROW 50004, 'El total del pedido debe ser mayor que cero.', 1;

        -- 5) Pedido (nace Pendiente) y primer registro del historial
        INSERT INTO dbo.PEDIDOS
            (IdCliente, IdDireccion, FechaPedido, EstadoPedido,
             Subtotal, DescuentoTotal, CostoEnvio, Total,
             ProvinciaEntrega, CantonEntrega, DistritoEntrega, DireccionExactaEntrega)
        VALUES
            (@IdCliente, @IdDireccion, @Ahora, 'Pendiente',
             @Subtotal, @Descuento, @Envio, @Total,
             @Prov, @Cant, @Dist, @Exacta);
        SET @IdPedido = SCOPE_IDENTITY();

        INSERT INTO dbo.HISTORIAL_ESTADOS_PEDIDO
            (IdPedido, IdUsuario, EstadoAnterior, EstadoNuevo, FechaCambio, Observacion)
        VALUES
            (@IdPedido, @IdUsuario, NULL, 'Pendiente', @Ahora, 'Pedido creado desde el carrito');

        -- 6) Lineas con precio, costo y descuento historicos
        INSERT INTO dbo.DETALLE_PEDIDO
            (IdPedido, IdVariante, Cantidad, PrecioUnitario, CostoUnitario,
             DescuentoUnitario, SubtotalLinea, IdProductoPromocion)
        SELECT @IdPedido, IdVariante, Cantidad, PrecioUnitario, CostoUnitario,
               DescuentoUnitario, SubtotalLinea, IdProductoPromocion
        FROM #Lineas;

        -- 7) Pago simulado aprobado
        INSERT INTO dbo.PAGOS
            (IdPedido, IdMetodoPago, FechaPago, Monto, EstadoPago, Referencia)
        VALUES
            (@IdPedido, @IdMetodoPago, @Ahora, @Total, 'Aprobado',
             CONCAT('SIM-', @IdPedido));

        -- 8) Descuento de existencias y movimientos de salida
        UPDATE i
        SET i.StockActual = i.StockActual - l.Cantidad
        FROM dbo.INVENTARIO AS i
        INNER JOIN #Lineas AS l ON l.IdVariante = i.IdVariante;

        INSERT INTO dbo.MOVIMIENTOS_INVENTARIO
            (IdVariante, IdUsuario, IdPedido, TipoMovimiento, Cantidad, Motivo, FechaMovimiento)
        SELECT l.IdVariante, @IdUsuario, @IdPedido, 'Salida', -l.Cantidad,
               CONCAT('Venta - pedido ', @IdPedido), @Ahora
        FROM #Lineas AS l;

        -- 9) Pago aprobado: el pedido pasa a Confirmado
        UPDATE dbo.PEDIDOS SET EstadoPedido = 'Confirmado' WHERE IdPedido = @IdPedido;

        INSERT INTO dbo.HISTORIAL_ESTADOS_PEDIDO
            (IdPedido, IdUsuario, EstadoAnterior, EstadoNuevo, FechaCambio, Observacion)
        VALUES
            (@IdPedido, @IdUsuario, 'Pendiente', 'Confirmado', @Ahora, 'Pago simulado aprobado');

        -- 10) El carrito queda convertido
        UPDATE dbo.CARRITOS
        SET Estado = 'Convertido', FechaActualizacion = SYSDATETIME()
        WHERE IdCarrito = @IdCarrito;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        SET @IdPedido = NULL;
        THROW;
    END CATCH
END;
GO

/* =====================================================================
   SEGUIMIENTO: cambio de estado (excepto cancelacion)
   Valida la transicion contra TRANSICIONES_ESTADO y registra fecha y
   responsable. Para cancelar se usa usp_Pedido_Cancelar.
   ===================================================================== */


--Cambia el estado del pedido


CREATE OR ALTER PROCEDURE dbo.usp_Pedido_CambiarEstado
    @IdPedido     INT,
    @NuevoEstado  VARCHAR(20),
    @IdUsuario    INT,
    @Observacion  VARCHAR(300) = NULL,
    @FechaCambio  DATETIME2    = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Actual       VARCHAR(20);
    DECLARE @FechaPedido  DATETIME2;
    DECLARE @UltimaFecha  DATETIME2;
    DECLARE @Ahora        DATETIME2;
    DECLARE @Msg          NVARCHAR(2048);

    IF @NuevoEstado IS NULL
        THROW 50001, 'El nuevo estado es obligatorio.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.ESTADOS_PEDIDO WHERE NombreEstado = @NuevoEstado)
        THROW 50001, 'El estado indicado no existe.', 1;
    IF @NuevoEstado = 'Cancelado'
        THROW 50004, 'Para cancelar un pedido use usp_Pedido_Cancelar (reintegra el stock).', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.USUARIOS WHERE IdUsuario = @IdUsuario AND Estado = 'Activo')
        THROW 50002, 'El usuario responsable no existe o esta inactivo.', 1;
    IF @FechaCambio IS NOT NULL AND @FechaCambio > SYSDATETIME()
        THROW 50001, 'La fecha del cambio no puede ser futura.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        SELECT @Actual = EstadoPedido, @FechaPedido = FechaPedido
        FROM dbo.PEDIDOS WITH (UPDLOCK, ROWLOCK)
        WHERE IdPedido = @IdPedido;

        IF @Actual IS NULL
            THROW 50002, 'El pedido no existe.', 1;

        IF NOT EXISTS (SELECT 1 FROM dbo.TRANSICIONES_ESTADO
                       WHERE EstadoOrigen = @Actual AND EstadoDestino = @NuevoEstado)
        BEGIN
            SET @Msg = CONCAT('Transicion no permitida: de ', @Actual, ' a ', @NuevoEstado, '.');
            THROW 50004, @Msg, 1;
        END;

        SELECT @UltimaFecha = MAX(FechaCambio)
        FROM dbo.HISTORIAL_ESTADOS_PEDIDO
        WHERE IdPedido = @IdPedido;

        SET @Ahora = ISNULL(@FechaCambio, SYSDATETIME());
        IF @Ahora < ISNULL(@UltimaFecha, @FechaPedido)
            THROW 50001, 'La fecha del cambio no puede ser anterior al ultimo cambio del pedido.', 1;

        UPDATE dbo.PEDIDOS SET EstadoPedido = @NuevoEstado WHERE IdPedido = @IdPedido;

        INSERT INTO dbo.HISTORIAL_ESTADOS_PEDIDO
            (IdPedido, IdUsuario, EstadoAnterior, EstadoNuevo, FechaCambio, Observacion)
        VALUES
            (@IdPedido, @IdUsuario, @Actual, @NuevoEstado, @Ahora, @Observacion);

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

/* =====================================================================
   CANCELACION
   Reintegra el stock UNA sola vez, marca el pago como Reembolsado y
   registra el cambio. Un segundo intento sobre el mismo pedido es
   rechazado y no mueve existencias.
   ===================================================================== */

---Cancela el pedido y devuelve al stock

CREATE OR ALTER PROCEDURE dbo.usp_Pedido_Cancelar
    @IdPedido     INT,
    @IdUsuario    INT,
    @Motivo       VARCHAR(200),
    @FechaCambio  DATETIME2 = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Actual       VARCHAR(20);
    DECLARE @FechaPedido  DATETIME2;
    DECLARE @UltimaFecha  DATETIME2;
    DECLARE @Ahora        DATETIME2;
    DECLARE @IdVar        INT = 0;
    DECLARE @Bloqueo      INT;
    DECLARE @Msg          NVARCHAR(2048);

    SET @Motivo = LTRIM(RTRIM(@Motivo));
    IF @Motivo IS NULL OR @Motivo = ''
        THROW 50001, 'El motivo de la cancelacion es obligatorio.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.USUARIOS WHERE IdUsuario = @IdUsuario AND Estado = 'Activo')
        THROW 50002, 'El usuario responsable no existe o esta inactivo.', 1;
    IF @FechaCambio IS NOT NULL AND @FechaCambio > SYSDATETIME()
        THROW 50001, 'La fecha de la cancelacion no puede ser futura.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        SELECT @Actual = EstadoPedido, @FechaPedido = FechaPedido
        FROM dbo.PEDIDOS WITH (UPDLOCK, ROWLOCK)
        WHERE IdPedido = @IdPedido;

        IF @Actual IS NULL
            THROW 50002, 'El pedido no existe.', 1;
        IF @Actual = 'Cancelado'
            THROW 50004, 'El pedido ya fue cancelado; el stock no se reintegra dos veces.', 1;
        IF NOT EXISTS (SELECT 1 FROM dbo.TRANSICIONES_ESTADO
                       WHERE EstadoOrigen = @Actual AND EstadoDestino = 'Cancelado')
        BEGIN
            SET @Msg = CONCAT('No se puede cancelar un pedido en estado ', @Actual, '.');
            THROW 50004, @Msg, 1;
        END;

        SELECT @UltimaFecha = MAX(FechaCambio)
        FROM dbo.HISTORIAL_ESTADOS_PEDIDO
        WHERE IdPedido = @IdPedido;

        SET @Ahora = ISNULL(@FechaCambio, SYSDATETIME());
        IF @Ahora < ISNULL(@UltimaFecha, @FechaPedido)
            THROW 50001, 'La fecha de la cancelacion no puede ser anterior al ultimo cambio del pedido.', 1;

        -- Bloqueo ordenado del inventario de las salidas del pedido
        WHILE 1 = 1
        BEGIN
            SELECT TOP (1) @IdVar = IdVariante
            FROM dbo.MOVIMIENTOS_INVENTARIO
            WHERE IdPedido = @IdPedido AND TipoMovimiento = 'Salida' AND IdVariante > @IdVar
            ORDER BY IdVariante;

            IF @@ROWCOUNT = 0 BREAK;

            SELECT @Bloqueo = StockActual
            FROM dbo.INVENTARIO WITH (UPDLOCK, HOLDLOCK)
            WHERE IdVariante = @IdVar;
        END;

        -- Reintegro: contrapartida exacta de las salidas del pedido
        INSERT INTO dbo.MOVIMIENTOS_INVENTARIO
            (IdVariante, IdUsuario, IdPedido, TipoMovimiento, Cantidad, Motivo, FechaMovimiento)
        SELECT mi.IdVariante, @IdUsuario, @IdPedido, 'Cancelacion', -mi.Cantidad,
               CONCAT('Cancelacion pedido ', @IdPedido, ': ', @Motivo), @Ahora
        FROM dbo.MOVIMIENTOS_INVENTARIO AS mi
        WHERE mi.IdPedido = @IdPedido AND mi.TipoMovimiento = 'Salida';

        UPDATE i
        SET i.StockActual = i.StockActual + s.Unidades
        FROM dbo.INVENTARIO AS i
        INNER JOIN (SELECT IdVariante, SUM(-Cantidad) AS Unidades
                    FROM dbo.MOVIMIENTOS_INVENTARIO
                    WHERE IdPedido = @IdPedido AND TipoMovimiento = 'Salida'
                    GROUP BY IdVariante) AS s ON s.IdVariante = i.IdVariante;

        UPDATE dbo.PAGOS
        SET EstadoPago = 'Reembolsado'
        WHERE IdPedido = @IdPedido AND EstadoPago = 'Aprobado';

        UPDATE dbo.PEDIDOS SET EstadoPedido = 'Cancelado' WHERE IdPedido = @IdPedido;

        INSERT INTO dbo.HISTORIAL_ESTADOS_PEDIDO
            (IdPedido, IdUsuario, EstadoAnterior, EstadoNuevo, FechaCambio, Observacion)
        VALUES
            (@IdPedido, @IdUsuario, @Actual, 'Cancelado', @Ahora, @Motivo);

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

/* =====================================================================
   CONSULTAS DE SEGUIMIENTO
   ===================================================================== */

-- Historial por cliente. 2 resultados:
--   1) pedidos del cliente
--   2) cambios de estado de esos pedidos, con fecha y responsable
CREATE OR ALTER PROCEDURE dbo.usp_Pedido_HistorialCliente
    @IdCliente INT,
    @IdPedido  INT  = NULL,
    @Desde     DATE = NULL,
    @Hasta     DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.CLIENTES WHERE IdCliente = @IdCliente)
        THROW 50002, 'El cliente no existe.', 1;
    IF @Desde IS NOT NULL AND @Hasta IS NOT NULL AND @Desde > @Hasta
        THROW 50001, 'La fecha inicial no puede ser posterior a la final.', 1;

    SELECT p.IdPedido, p.FechaPedido, p.EstadoPedido,
           (SELECT COUNT(*) FROM dbo.DETALLE_PEDIDO AS d
            WHERE d.IdPedido = p.IdPedido) AS NumLineas,
           p.Subtotal, p.DescuentoTotal, p.CostoEnvio, p.Total
    FROM dbo.PEDIDOS AS p
    WHERE p.IdCliente = @IdCliente
      AND (@IdPedido IS NULL OR p.IdPedido = @IdPedido)
      AND (@Desde IS NULL OR p.FechaPedido >= @Desde)
      AND (@Hasta IS NULL OR p.FechaPedido < DATEADD(DAY, 1, CAST(@Hasta AS DATETIME2)))
    ORDER BY p.FechaPedido DESC, p.IdPedido DESC;

    SELECT h.IdPedido, p.FechaPedido, h.FechaCambio,
           h.EstadoAnterior, h.EstadoNuevo,
           u.NombreCompleto AS Responsable, h.Observacion
    FROM dbo.HISTORIAL_ESTADOS_PEDIDO AS h
    INNER JOIN dbo.PEDIDOS AS p ON p.IdPedido = h.IdPedido
    INNER JOIN dbo.USUARIOS AS u ON u.IdUsuario = h.IdUsuario
    WHERE p.IdCliente = @IdCliente
      AND (@IdPedido IS NULL OR p.IdPedido = @IdPedido)
      AND (@Desde IS NULL OR p.FechaPedido >= @Desde)
      AND (@Hasta IS NULL OR p.FechaPedido < DATEADD(DAY, 1, CAST(@Hasta AS DATETIME2)))
    ORDER BY h.IdPedido, h.FechaCambio, h.IdHistorial;
END;
GO

-- Detalle completo de un pedido (sirve para exportarlo a PDF o
-- imprimirlo desde el cliente SQL). 4 resultados:
--   1) encabezado y direccion de entrega   2) lineas
--   3) pago                                4) historial de estados

CREATE OR ALTER PROCEDURE dbo.usp_Pedido_Obtener
    @IdPedido INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.PEDIDOS WHERE IdPedido = @IdPedido)
        THROW 50002, 'El pedido no existe.', 1;

    SELECT p.IdPedido, p.FechaPedido, p.EstadoPedido,
           c.IdCliente, c.NombreCompleto AS Cliente, c.Correo,
           p.Subtotal, p.DescuentoTotal, p.CostoEnvio, p.Total,
           p.ProvinciaEntrega, p.CantonEntrega, p.DistritoEntrega,
           p.DireccionExactaEntrega
    FROM dbo.PEDIDOS AS p
    INNER JOIN dbo.CLIENTES AS c ON c.IdCliente = p.IdCliente
    WHERE p.IdPedido = @IdPedido;

    SELECT d.IdDetalle, v.SKU, pr.Nombre AS Producto, v.Talla, v.Color,
           d.Cantidad, d.PrecioUnitario, d.DescuentoUnitario, d.SubtotalLinea
    FROM dbo.DETALLE_PEDIDO AS d
    INNER JOIN dbo.VARIANTES_PRODUCTO AS v ON v.IdVariante = d.IdVariante
    INNER JOIN dbo.PRODUCTOS AS pr ON pr.IdProducto = v.IdProducto
    WHERE d.IdPedido = @IdPedido
    ORDER BY d.IdDetalle;

    SELECT pg.IdPago, m.NombreMetodo AS MetodoPago, pg.FechaPago,
           pg.Monto, pg.EstadoPago, pg.Referencia
    FROM dbo.PAGOS AS pg
    INNER JOIN dbo.METODOS_PAGO AS m ON m.IdMetodoPago = pg.IdMetodoPago
    WHERE pg.IdPedido = @IdPedido
    ORDER BY pg.IdPago;

    SELECT h.FechaCambio, h.EstadoAnterior, h.EstadoNuevo,
           u.NombreCompleto AS Responsable, h.Observacion
    FROM dbo.HISTORIAL_ESTADOS_PEDIDO AS h
    INNER JOIN dbo.USUARIOS AS u ON u.IdUsuario = h.IdUsuario
    WHERE h.IdPedido = @IdPedido
    ORDER BY h.FechaCambio, h.IdHistorial;
END;
GO

/* =====================================================================
   PERMISOS
   ===================================================================== */
GRANT EXECUTE ON OBJECT::dbo.usp_Pedido_Comprar         TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Pedido_CambiarEstado   TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Pedido_Cancelar        TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Pedido_HistorialCliente TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Pedido_Obtener         TO rol_operaciones;
GO

PRINT 'Script 03c ejecutado: SP de compra, estados y cancelacion creados.';
GO
