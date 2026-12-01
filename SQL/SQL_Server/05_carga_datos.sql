/*
=====================================================================
PROYECTO II - INTRODUCCION AL ANALISIS DE DATOS
Script 05: Carga de datos ficticios mediante SP
(base de datos JIGLEMA, tienda de ropa)

Requiere: scripts 01, 02, 03a, 03b, 03c y 04 ejecutados sobre una base
VACIA. Se ejecuta UNA sola vez: para repetir la carga, vuelva a correr
el script 01 (recrea la base).

QUE CARGA (todo por SP; no hay INSERT directo fuera de los SP)
  10 marcas, 10 categorias, 50 productos, 130 variantes (SKU),
  20 clientes con sus direcciones, 36 pedidos, 5 promociones,
  20 resenas y 286 movimientos de inventario aprox. (iniciales,
  reposiciones, ajustes, mermas, ventas y reintegros por cancelacion).

ESCENARIOS QUE CUBRE
  - Pedidos de enero a noviembre de 2026; MARZO SIN VENTAS.
  - 16 clientes con pedidos (todos con 2 o mas) y 4 clientes SIN compras
    (identificaciones: 1-1592-2176, 1-1629-2187, 1-1666-2198, 1-1703-2209).
  - 1 a 8 productos por pedido; estados Confirmado, Preparando,
    Enviado, Entregado y Cancelado (5 cancelados con stock reintegrado).
  - Promociones: 2 vigentes, 2 vencidas y 1 futura, con fechas
    RELATIVAS a la fecha de ejecucion. 'CAM01' (Camiseta Basica
    Algodon) tiene dos vigentes a la vez para probar que no se
    combinan. Los pedidos de NOVIEMBRE se cargan despues de crear las
    promociones, por lo que algunas lineas llevan descuento; los
    anteriores se cargan sin promociones.
  - Variantes de prueba para el script 07:
        CAM01-ROJ-XL  con 1 unidad (ultima unidad / concurrencia)
        CAM01-ROJ-XS  con 0 unidades (agotado)
  - 11 SKU quedan bajo su stock minimo (para R6).
  - Todos los movimientos concilian con INVENTARIO.StockActual.

NOTAS
  - Las fechas de la carga son fijas (2026); no pueden ser futuras
    para SQL Server, asi que el reloj del servidor debe marcar el
    29-nov-2026 o posterior.
  - Las contrasenas de USUARIOS son un marcador (HASH_DEMO_NO_USAR),
    no una contrasena real.
  - Los SP usp_Carga_* son auxiliares de esta carga; no los usan la
    aplicacion ni Power BI.
=====================================================================
*/

USE JIGLEMA;
GO

/* =====================================================================
   1. SP AUXILIARES DE CARGA
   ===================================================================== */


/*Aca se insertan los datos para los que no se tiene store procedure se crea un store procedure 
y se insertan los datos para ello.
*/

-- Datos de referencia que no tienen SP operativo propio.
CREATE OR ALTER PROCEDURE dbo.usp_Carga_Referencia
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF EXISTS (SELECT 1 FROM dbo.ESTADOS_PEDIDO)
        THROW 50003, 'Los datos de referencia ya fueron cargados. Recree la base con el script 01.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        INSERT INTO dbo.ESTADOS_PEDIDO (NombreEstado, Orden, EsVenta, Descripcion) VALUES
            ('Pendiente',  1, 0, 'Pedido creado; pago aun no aprobado'),
            ('Confirmado', 2, 1, 'Pago aprobado; cuenta como venta'),
            ('Preparando', 3, 1, 'Pedido en preparacion'),
            ('Enviado',    4, 1, 'Pedido despachado'),
            ('Entregado',  5, 1, 'Pedido recibido por el cliente'),
            ('Cancelado',  6, 0, 'Pedido cancelado antes del envio');

        INSERT INTO dbo.TRANSICIONES_ESTADO (EstadoOrigen, EstadoDestino) VALUES
            ('Pendiente',  'Confirmado'),
            ('Pendiente',  'Cancelado'),
            ('Confirmado', 'Preparando'),
            ('Confirmado', 'Cancelado'),
            ('Preparando', 'Enviado'),
            ('Preparando', 'Cancelado'),
            ('Enviado',    'Entregado');

        INSERT INTO dbo.ROLES (NombreRol, Descripcion) VALUES
            ('Sistema',                'Acciones automaticas de la tienda en linea'),
            ('Administrador',          'Administracion general'),
            ('Operador de inventario', 'Inventario, preparacion y envios'),
            ('Atencion al cliente',    'Consultas, cancelaciones y resenas');

        INSERT INTO dbo.USUARIOS (IdRol, NombreCompleto, Correo, ContrasenaHash)
        SELECT r.IdRol, v.Nombre, v.Correo, 'HASH_DEMO_NO_USAR'
        FROM (VALUES
            ('Sistema',                'Sistema JIGLEMA',      'sistema@jiglema.test'),
            ('Administrador',          'Administrador JIGLEMA','admin@jiglema.test'),
            ('Operador de inventario', 'Operador Inventario',  'operador@jiglema.test'),
            ('Atencion al cliente',    'Atencion Cliente',     'atencion@jiglema.test')
        ) AS v (Rol, Nombre, Correo)
        INNER JOIN dbo.ROLES AS r ON r.NombreRol = v.Rol;

        INSERT INTO dbo.METODOS_PAGO (NombreMetodo, Descripcion) VALUES
            ('Tarjeta',      'Tarjeta de credito o debito (pago simulado)'),
            ('SINPE Movil',  'Transferencia SINPE Movil (pago simulado)'),
            ('Transferencia','Transferencia bancaria (pago simulado)');

        INSERT INTO dbo.PROVEEDORES (NombreProveedor, Identificacion, Telefono, Correo) VALUES
            ('Textiles del Valle S.A.',   '3-101-100001', '2200-1001', 'ventas@textilesvalle.test'),
            ('Importadora Moda Central',  '3-101-100002', '2200-1002', 'pedidos@modacentral.test'),
            ('Confecciones Tropicales',   '3-101-100003', '2200-1003', 'info@conftropicales.test'),
            ('Calzado y Accesorios CR',   '3-101-100004', '2200-1004', 'ventas@calzadocr.test');

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-- Promociones con fechas relativas a HOY (2 vigentes, 2 vencidas, 1 futura).
CREATE OR ALTER PROCEDURE dbo.usp_Carga_Promociones
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Hoy DATE = CAST(SYSDATETIME() AS DATE);

    IF EXISTS (SELECT 1 FROM dbo.PROMOCIONES)
        THROW 50003, 'Las promociones ya fueron cargadas.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        INSERT INTO dbo.PROMOCIONES
            (NombrePromocion, Descripcion, TipoDescuento, ValorDescuento, FechaInicio, FechaFin) VALUES
            ('Descuento de temporada', '15% en camisetas y camisas (vigente)',
             'Porcentaje', 15, DATEADD(DAY, -30, @Hoy), DATEADD(DAY, 30, @Hoy)),
            ('Liquidacion de calzado',  '8 de descuento fijo en calzado y en la camiseta basica (vigente)',
             'MontoFijo', 8, DATEADD(DAY, -10, @Hoy), DATEADD(DAY, 20, @Hoy)),
            ('Fin de ano anterior',     '25% en jeans y pantalones (vencida)',
             'Porcentaje', 25, DATEADD(DAY, -120, @Hoy), DATEADD(DAY, -60, @Hoy)),
            ('Semana de la chaqueta',   '10% en chaquetas (vencida)',
             'Porcentaje', 10, DATEADD(DAY, -200, @Hoy), DATEADD(DAY, -180, @Hoy)),
            ('Promo de verano',         '20% en vestidos y faldas (aun no inicia)',
             'Porcentaje', 20, DATEADD(DAY, 30, @Hoy), DATEADD(DAY, 60, @Hoy));

        -- Promocion por categoria
        INSERT INTO dbo.PRODUCTOS_PROMOCIONES (IdProducto, IdPromocion)
        SELECT p.IdProducto, pm.IdPromocion
        FROM (VALUES
            ('Descuento de temporada', 'Camisetas'),
            ('Descuento de temporada', 'Camisas'),
            ('Liquidacion de calzado', 'Calzado'),
            ('Fin de ano anterior',    'Pantalones'),
            ('Fin de ano anterior',    'Jeans'),
            ('Semana de la chaqueta',  'Chaquetas'),
            ('Promo de verano',        'Vestidos'),
            ('Promo de verano',        'Faldas')
        ) AS v (Promocion, Categoria)
        INNER JOIN dbo.PROMOCIONES AS pm ON pm.NombrePromocion = v.Promocion
        INNER JOIN dbo.CATEGORIAS  AS c  ON c.NombreCategoria  = v.Categoria
        INNER JOIN dbo.PRODUCTOS   AS p  ON p.IdCategoria      = c.IdCategoria;

        -- Un producto con DOS promociones vigentes (no se combinan)
        INSERT INTO dbo.PRODUCTOS_PROMOCIONES (IdProducto, IdPromocion)
        SELECT p.IdProducto, pm.IdPromocion
        FROM dbo.PRODUCTOS AS p
        INNER JOIN dbo.PROMOCIONES AS pm ON pm.NombrePromocion = 'Liquidacion de calzado'
        WHERE p.Nombre = 'Camiseta Basica Algodon';

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-- Movimiento de inventario por SKU, con fecha propia.
CREATE OR ALTER PROCEDURE dbo.usp_Carga_Movimiento
    @SKU       VARCHAR(40),
    @Tipo      VARCHAR(25),
    @Cantidad  INT,
    @Motivo    VARCHAR(300),
    @Fecha     DATETIME2,
    @Proveedor VARCHAR(150) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @IdVariante INT, @IdOperador INT, @IdProveedor INT, @IdMov INT;

    SELECT @IdVariante = IdVariante FROM dbo.VARIANTES_PRODUCTO WHERE SKU = @SKU;
    IF @IdVariante IS NULL
        THROW 50002, 'La carga referencia un SKU que no existe.', 1;
    SELECT @IdOperador = IdUsuario FROM dbo.USUARIOS WHERE Correo = 'operador@jiglema.test';
    IF @Proveedor IS NOT NULL
        SELECT @IdProveedor = IdProveedor FROM dbo.PROVEEDORES WHERE NombreProveedor = @Proveedor;

    EXEC dbo.usp_Inventario_RegistrarMovimiento
         @IdVariante = @IdVariante, @TipoMovimiento = @Tipo, @Cantidad = @Cantidad,
         @Motivo = @Motivo, @IdUsuario = @IdOperador, @IdProveedor = @IdProveedor,
         @IdMovimiento = @IdMov OUTPUT, @FechaMovimiento = @Fecha;
END;
GO

-- Un pedido completo: carrito -> compra -> estados hasta @EstadoFinal.
-- @Lineas = 'SKU:cantidad,SKU:cantidad,...'
CREATE OR ALTER PROCEDURE dbo.usp_Carga_Pedido
    @Identificacion    VARCHAR(20),
    @Fecha             DATETIME2,
    @Metodo            VARCHAR(80),
    @Lineas            VARCHAR(1000),
    @EstadoFinal       VARCHAR(20),
    @MotivoCancelacion VARCHAR(200) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @IdCliente INT, @IdDireccion INT, @IdMetodo INT;
    DECLARE @IdSistema INT, @IdOperador INT, @IdPedido INT, @IdCarrito INT;
    DECLARE @IdVariante INT, @Cant INT, @Sku VARCHAR(40), @Item VARCHAR(100);
    DECLARE @F DATETIME2;
    DECLARE @i INT = 1, @n INT;
    DECLARE @L TABLE (Orden INT IDENTITY(1,1), Item VARCHAR(100));

    IF @EstadoFinal NOT IN ('Confirmado', 'Preparando', 'Enviado', 'Entregado', 'Cancelado')
        THROW 50001, 'Estado final de carga no valido.', 1;

    SELECT @IdCliente = IdCliente FROM dbo.CLIENTES WHERE Identificacion = @Identificacion;
    IF @IdCliente IS NULL
        THROW 50002, 'La carga referencia un cliente que no existe.', 1;
    SELECT @IdDireccion = MIN(IdDireccion)
    FROM dbo.DIRECCIONES_CLIENTE WHERE IdCliente = @IdCliente AND Estado = 'Activo';
    SELECT @IdMetodo = IdMetodoPago FROM dbo.METODOS_PAGO WHERE NombreMetodo = @Metodo;
    SELECT @IdSistema  = IdUsuario FROM dbo.USUARIOS WHERE Correo = 'sistema@jiglema.test';
    SELECT @IdOperador = IdUsuario FROM dbo.USUARIOS WHERE Correo = 'operador@jiglema.test';

    INSERT INTO @L (Item)
    SELECT LTRIM(RTRIM(value)) FROM STRING_SPLIT(@Lineas, ',') ORDER BY value;
    SELECT @n = COUNT(*) FROM @L;

    WHILE @i <= @n
    BEGIN
        SELECT @Item = Item FROM @L WHERE Orden = @i;
        SET @Sku  = LEFT(@Item, CHARINDEX(':', @Item) - 1);
        SET @Cant = CAST(SUBSTRING(@Item, CHARINDEX(':', @Item) + 1, 10) AS INT);
        SET @IdVariante = NULL;
        SELECT @IdVariante = IdVariante FROM dbo.VARIANTES_PRODUCTO WHERE SKU = @Sku;
        IF @IdVariante IS NULL
            THROW 50002, 'La carga referencia un SKU que no existe.', 1;

        EXEC dbo.usp_Carrito_AgregarLinea
             @IdCliente = @IdCliente, @IdVariante = @IdVariante,
             @Cantidad = @Cant, @IdCarrito = @IdCarrito OUTPUT;
        SET @i += 1;
    END;

    EXEC dbo.usp_Pedido_Comprar
         @IdCliente = @IdCliente, @IdDireccion = @IdDireccion,
         @IdMetodoPago = @IdMetodo, @IdUsuario = @IdSistema,
         @FechaPedido = @Fecha, @IdPedido = @IdPedido OUTPUT;

    IF @EstadoFinal = 'Cancelado'
    BEGIN
        SET @F = DATEADD(DAY, 1, @Fecha);
        IF @F > SYSDATETIME() SET @F = SYSDATETIME();
        EXEC dbo.usp_Pedido_Cancelar
             @IdPedido = @IdPedido, @IdUsuario = @IdOperador,
             @Motivo = @MotivoCancelacion, @FechaCambio = @F;
        RETURN;
    END;

    IF @EstadoFinal IN ('Preparando', 'Enviado', 'Entregado')
    BEGIN
        SET @F = DATEADD(DAY, 1, @Fecha);
        IF @F > SYSDATETIME() SET @F = SYSDATETIME();
        EXEC dbo.usp_Pedido_CambiarEstado
             @IdPedido = @IdPedido, @NuevoEstado = 'Preparando', @IdUsuario = @IdOperador,
             @Observacion = 'Pedido en preparacion', @FechaCambio = @F;
    END;
    IF @EstadoFinal IN ('Enviado', 'Entregado')
    BEGIN
        SET @F = DATEADD(DAY, 2, @Fecha);
        IF @F > SYSDATETIME() SET @F = SYSDATETIME();
        EXEC dbo.usp_Pedido_CambiarEstado
             @IdPedido = @IdPedido, @NuevoEstado = 'Enviado', @IdUsuario = @IdOperador,
             @Observacion = 'Pedido despachado', @FechaCambio = @F;
    END;
    IF @EstadoFinal = 'Entregado'
    BEGIN
        SET @F = DATEADD(DAY, 5, @Fecha);
        IF @F > SYSDATETIME() SET @F = SYSDATETIME();
        EXEC dbo.usp_Pedido_CambiarEstado
             @IdPedido = @IdPedido, @NuevoEstado = 'Entregado', @IdUsuario = @IdOperador,
             @Observacion = 'Pedido recibido por el cliente', @FechaCambio = @F;
    END;
END;
GO

-- Resena por identificacion de cliente y nombre de producto.
CREATE OR ALTER PROCEDURE dbo.usp_Carga_Resena
    @Identificacion VARCHAR(20),
    @Producto       VARCHAR(150),
    @Calificacion   INT,
    @Comentario     VARCHAR(500),
    @Fecha          DATETIME2
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @IdCliente INT, @IdProducto INT, @IdResena INT;

    SELECT @IdCliente  = IdCliente  FROM dbo.CLIENTES  WHERE Identificacion = @Identificacion;
    SELECT @IdProducto = IdProducto FROM dbo.PRODUCTOS WHERE Nombre = @Producto;
    IF @IdCliente IS NULL OR @IdProducto IS NULL
        THROW 50002, 'La carga de resenas referencia un cliente o producto que no existe.', 1;

    EXEC dbo.usp_Resena_Crear
         @IdCliente = @IdCliente, @IdProducto = @IdProducto, @Calificacion = @Calificacion,
         @Comentario = @Comentario, @FechaResena = @Fecha, @IdResena = @IdResena OUTPUT;
END;
GO

/* =====================================================================
   2. DATOS DE REFERENCIA
   ===================================================================== */
EXEC dbo.usp_Carga_Referencia;
GO

/* =====================================================================
   3. MARCAS Y CATEGORIAS
   ===================================================================== */

 --Tablas transitorias para agregar marcas y categorias

CREATE TABLE #Marca (Id INT IDENTITY(1,1), Nombre VARCHAR(80));
INSERT INTO #Marca (Nombre) VALUES
    ('Urbano'),
    ('Costa Norte'),
    ('Volcan Wear'),
    ('Selva Moda'),
    ('Arenal'),
    ('Pura Vida Denim'),
    ('Cafe Tropical'),
    ('Montana Azul'),
    ('Rio Claro'),
    ('Bosque Verde');
GO
DECLARE @i INT = 1, @n INT;
DECLARE @nom VARCHAR(80), @id INT;
SELECT @n = COUNT(*) FROM #Marca;
WHILE @i <= @n
BEGIN
    SELECT @nom = Nombre FROM #Marca WHERE Id = @i;
    EXEC dbo.usp_Marca_Crear @NombreMarca = @nom, @IdMarca = @id OUTPUT;
    SET @i += 1;
END;
GO

CREATE TABLE #Cat (Id INT IDENTITY(1,1), Nombre VARCHAR(80));
INSERT INTO #Cat (Nombre) VALUES
    ('Camisetas'),
    ('Camisas'),
    ('Pantalones'),
    ('Jeans'),
    ('Vestidos'),
    ('Faldas'),
    ('Chaquetas'),
    ('Sudaderas'),
    ('Calzado'),
    ('Accesorios');
GO
DECLARE @i INT = 1, @n INT;
DECLARE @nom VARCHAR(80), @id INT;
SELECT @n = COUNT(*) FROM #Cat;
WHILE @i <= @n
BEGIN
    SELECT @nom = Nombre FROM #Cat WHERE Id = @i;
    EXEC dbo.usp_Categoria_Crear @NombreCategoria = @nom, @IdCategoria = @id OUTPUT;
    SET @i += 1;
END;
GO

/* =====================================================================
   4. PRODUCTOS Y VARIANTES (SKU)
   ===================================================================== */
CREATE TABLE #Prod (Id INT IDENTITY(1,1), Nombre VARCHAR(150), Marca VARCHAR(80), Categoria VARCHAR(80),
                   Descripcion VARCHAR(500), Costo DECIMAL(12,2), Precio DECIMAL(12,2));
INSERT INTO #Prod (Nombre, Marca, Categoria, Descripcion, Costo, Precio) VALUES
    ('Camiseta Basica Algodon', 'Urbano', 'Camisetas', 'Camiseta Basica Algodon de la marca Urbano', 10.77, 19.00),
    ('Camiseta Estampada Tropical', 'Selva Moda', 'Camisetas', 'Camiseta Estampada Tropical de la marca Selva Moda', 8.23, 17.50),
    ('Camiseta Polo Clasica', 'Cafe Tropical', 'Camisetas', 'Camiseta Polo Clasica de la marca Cafe Tropical', 6.17, 10.00),
    ('Camiseta Manga Larga', 'Bosque Verde', 'Camisetas', 'Camiseta Manga Larga de la marca Bosque Verde', 7.15, 11.50),
    ('Camiseta Deportiva Dry', 'Volcan Wear', 'Camisetas', 'Camiseta Deportiva Dry de la marca Volcan Wear', 12.65, 22.00),
    ('Camisa Lino Casual', 'Selva Moda', 'Camisas', 'Camisa Lino Casual de la marca Selva Moda', 10.32, 19.00),
    ('Camisa Oxford Slim', 'Cafe Tropical', 'Camisas', 'Camisa Oxford Slim de la marca Cafe Tropical', 11.52, 19.50),
    ('Camisa Cuadros Franela', 'Bosque Verde', 'Camisas', 'Camisa Cuadros Franela de la marca Bosque Verde', 19.17, 30.00),
    ('Camisa Guayabera', 'Volcan Wear', 'Camisas', 'Camisa Guayabera de la marca Volcan Wear', 13.22, 21.50),
    ('Camisa Denim Ligera', 'Pura Vida Denim', 'Camisas', 'Camisa Denim Ligera de la marca Pura Vida Denim', 19.62, 32.00),
    ('Pantalon Chino Recto', 'Cafe Tropical', 'Pantalones', 'Pantalon Chino Recto de la marca Cafe Tropical', 16.08, 34.50),
    ('Pantalon Cargo Utility', 'Bosque Verde', 'Pantalones', 'Pantalon Cargo Utility de la marca Bosque Verde', 24.49, 43.50),
    ('Pantalon Jogger Algodon', 'Volcan Wear', 'Pantalones', 'Pantalon Jogger Algodon de la marca Volcan Wear', 26.59, 42.00),
    ('Pantalon Vestir Slim', 'Pura Vida Denim', 'Pantalones', 'Pantalon Vestir Slim de la marca Pura Vida Denim', 12.62, 24.50),
    ('Pantalon Lino Playa', 'Rio Claro', 'Pantalones', 'Pantalon Lino Playa de la marca Rio Claro', 18.15, 28.50),
    ('Jean Slim Oscuro', 'Bosque Verde', 'Jeans', 'Jean Slim Oscuro de la marca Bosque Verde', 15.83, 32.50),
    ('Jean Recto Clasico', 'Volcan Wear', 'Jeans', 'Jean Recto Clasico de la marca Volcan Wear', 30.50, 47.00),
    ('Jean Skinny Elastico', 'Pura Vida Denim', 'Jeans', 'Jean Skinny Elastico de la marca Pura Vida Denim', 31.21, 49.00),
    ('Jean Mom Alto', 'Rio Claro', 'Jeans', 'Jean Mom Alto de la marca Rio Claro', 23.94, 40.50),
    ('Jean Bota Ancha', 'Costa Norte', 'Jeans', 'Jean Bota Ancha de la marca Costa Norte', 23.01, 43.00),
    ('Vestido Floral Midi', 'Volcan Wear', 'Vestidos', 'Vestido Floral Midi de la marca Volcan Wear', 42.49, 70.00),
    ('Vestido Camisero Lino', 'Pura Vida Denim', 'Vestidos', 'Vestido Camisero Lino de la marca Pura Vida Denim', 36.29, 69.00),
    ('Vestido Corto Casual', 'Rio Claro', 'Vestidos', 'Vestido Corto Casual de la marca Rio Claro', 18.29, 39.50),
    ('Vestido Largo Fiesta', 'Costa Norte', 'Vestidos', 'Vestido Largo Fiesta de la marca Costa Norte', 28.42, 48.00),
    ('Vestido Punto Basico', 'Arenal', 'Vestidos', 'Vestido Punto Basico de la marca Arenal', 29.87, 55.00),
    ('Falda Plisada Midi', 'Pura Vida Denim', 'Faldas', 'Falda Plisada Midi de la marca Pura Vida Denim', 16.37, 35.50),
    ('Falda Denim Corta', 'Rio Claro', 'Faldas', 'Falda Denim Corta de la marca Rio Claro', 18.29, 34.50),
    ('Falda Lapiz Oficina', 'Costa Norte', 'Faldas', 'Falda Lapiz Oficina de la marca Costa Norte', 11.55, 25.50),
    ('Falda Larga Estampada', 'Arenal', 'Faldas', 'Falda Larga Estampada de la marca Arenal', 13.48, 28.50),
    ('Falda Short Deportiva', 'Montana Azul', 'Faldas', 'Falda Short Deportiva de la marca Montana Azul', 15.44, 32.50),
    ('Chaqueta Denim Clasica', 'Rio Claro', 'Chaquetas', 'Chaqueta Denim Clasica de la marca Rio Claro', 27.98, 53.50),
    ('Chaqueta Cortaviento', 'Costa Norte', 'Chaquetas', 'Chaqueta Cortaviento de la marca Costa Norte', 42.48, 74.00),
    ('Chaqueta Bomber Ligera', 'Arenal', 'Chaquetas', 'Chaqueta Bomber Ligera de la marca Arenal', 31.86, 61.50),
    ('Chaqueta Impermeable', 'Montana Azul', 'Chaquetas', 'Chaqueta Impermeable de la marca Montana Azul', 21.30, 46.00),
    ('Chaqueta Blazer Casual', 'Urbano', 'Chaquetas', 'Chaqueta Blazer Casual de la marca Urbano', 20.97, 46.50),
    ('Sudadera Capucha Basica', 'Costa Norte', 'Sudaderas', 'Sudadera Capucha Basica de la marca Costa Norte', 22.34, 44.50),
    ('Sudadera Cuello Redondo', 'Arenal', 'Sudaderas', 'Sudadera Cuello Redondo de la marca Arenal', 19.28, 39.50),
    ('Sudadera Zip Deportiva', 'Montana Azul', 'Sudaderas', 'Sudadera Zip Deportiva de la marca Montana Azul', 30.47, 54.50),
    ('Sudadera Oversize', 'Urbano', 'Sudaderas', 'Sudadera Oversize de la marca Urbano', 18.10, 36.50),
    ('Sudadera Polar Ligera', 'Selva Moda', 'Sudaderas', 'Sudadera Polar Ligera de la marca Selva Moda', 27.98, 52.50),
    ('Tenis Urbanos Lona', 'Arenal', 'Calzado', 'Tenis Urbanos Lona de la marca Arenal', 42.71, 81.50),
    ('Zapato Casual Cuero', 'Montana Azul', 'Calzado', 'Zapato Casual Cuero de la marca Montana Azul', 42.39, 74.50),
    ('Sandalia Playera', 'Urbano', 'Calzado', 'Sandalia Playera de la marca Urbano', 30.80, 50.00),
    ('Bota Ligera Montana', 'Selva Moda', 'Calzado', 'Bota Ligera Montana de la marca Selva Moda', 34.06, 65.00),
    ('Mocasin Clasico', 'Cafe Tropical', 'Calzado', 'Mocasin Clasico de la marca Cafe Tropical', 46.56, 84.50),
    ('Gorra Bordada', 'Montana Azul', 'Accesorios', 'Gorra Bordada de la marca Montana Azul', 12.79, 24.00),
    ('Cinturon Cuero', 'Urbano', 'Accesorios', 'Cinturon Cuero de la marca Urbano', 7.63, 13.50),
    ('Bolso Bandolera', 'Selva Moda', 'Accesorios', 'Bolso Bandolera de la marca Selva Moda', 16.35, 28.00),
    ('Bufanda Algodon', 'Cafe Tropical', 'Accesorios', 'Bufanda Algodon de la marca Cafe Tropical', 20.20, 34.00),
    ('Mochila Urbana', 'Bosque Verde', 'Accesorios', 'Mochila Urbana de la marca Bosque Verde', 24.77, 39.50);
GO
DECLARE @i INT = 1, @n INT;
DECLARE @nom VARCHAR(150), @mar VARCHAR(80), @cat VARCHAR(80), @des VARCHAR(500), @cos DECIMAL(12,2), @pre DECIMAL(12,2);
DECLARE @idMarca INT, @idCat INT, @id INT;
SELECT @n = COUNT(*) FROM #Prod;
WHILE @i <= @n
BEGIN
    SELECT @nom = Nombre, @mar = Marca, @cat = Categoria, @des = Descripcion, @cos = Costo, @pre = Precio
    FROM #Prod WHERE Id = @i;
    SELECT @idMarca = IdMarca FROM dbo.MARCAS WHERE NombreMarca = @mar;
    SELECT @idCat = IdCategoria FROM dbo.CATEGORIAS WHERE NombreCategoria = @cat;
    EXEC dbo.usp_Producto_Crear @Nombre = @nom, @IdMarca = @idMarca, @IdCategoria = @idCat,
         @Descripcion = @des, @Costo = @cos, @PrecioVenta = @pre, @IdProducto = @id OUTPUT;
    SET @i += 1;
END;
GO

CREATE TABLE #Var (Id INT IDENTITY(1,1), Producto VARCHAR(150), SKU VARCHAR(40), Talla VARCHAR(5), Color VARCHAR(30), Minimo INT);
INSERT INTO #Var (Producto, SKU, Talla, Color, Minimo) VALUES
    ('Camiseta Basica Algodon', 'CAM01-AZU-L', 'L', 'Azul', 5),
    ('Camiseta Basica Algodon', 'CAM01-NEG-L', 'L', 'Negro', 5),
    ('Camiseta Basica Algodon', 'CAM01-NEG-S', 'S', 'Negro', 5),
    ('Camiseta Estampada Tropical', 'CAM02-BEI-L', 'L', 'Beige', 8),
    ('Camiseta Estampada Tropical', 'CAM02-BEI-XL', 'XL', 'Beige', 5),
    ('Camiseta Polo Clasica', 'CAM03-BEI-S', 'S', 'Beige', 8),
    ('Camiseta Polo Clasica', 'CAM03-GRI-S', 'S', 'Gris', 5),
    ('Camiseta Polo Clasica', 'CAM03-BEI-XL', 'XL', 'Beige', 5),
    ('Camiseta Manga Larga', 'CAM04-BLA-L', 'L', 'Blanco', 5),
    ('Camiseta Manga Larga', 'CAM04-BLA-M', 'M', 'Blanco', 5),
    ('Camiseta Manga Larga', 'CAM04-BEI-S', 'S', 'Beige', 5),
    ('Camiseta Deportiva Dry', 'CAM05-AZU-L', 'L', 'Azul', 5),
    ('Camiseta Deportiva Dry', 'CAM05-AZU-S', 'S', 'Azul', 5),
    ('Camiseta Deportiva Dry', 'CAM05-VER-XL', 'XL', 'Verde', 5),
    ('Camisa Lino Casual', 'CMS01-BLA-L', 'L', 'Blanco', 5),
    ('Camisa Lino Casual', 'CMS01-BLA-M', 'M', 'Blanco', 8),
    ('Camisa Lino Casual', 'CMS01-ROJ-S', 'S', 'Rojo', 5),
    ('Camisa Oxford Slim', 'CMS02-BEI-L', 'L', 'Beige', 5),
    ('Camisa Oxford Slim', 'CMS02-NEG-M', 'M', 'Negro', 5),
    ('Camisa Oxford Slim', 'CMS02-BEI-XL', 'XL', 'Beige', 5),
    ('Camisa Cuadros Franela', 'CMS03-BEI-L', 'L', 'Beige', 5),
    ('Camisa Cuadros Franela', 'CMS03-VER-S', 'S', 'Verde', 5),
    ('Camisa Guayabera', 'CMS04-BEI-M', 'M', 'Beige', 8),
    ('Camisa Guayabera', 'CMS04-BLA-M', 'M', 'Blanco', 5),
    ('Camisa Guayabera', 'CMS04-BLA-S', 'S', 'Blanco', 5),
    ('Camisa Denim Ligera', 'CMS05-BEI-M', 'M', 'Beige', 8),
    ('Camisa Denim Ligera', 'CMS05-BEI-XL', 'XL', 'Beige', 8),
    ('Camisa Denim Ligera', 'CMS05-ROJ-XL', 'XL', 'Rojo', 5),
    ('Pantalon Chino Recto', 'PAN01-GRI-L', 'L', 'Gris', 8),
    ('Pantalon Chino Recto', 'PAN01-GRI-XL', 'XL', 'Gris', 8),
    ('Pantalon Chino Recto', 'PAN01-ROJ-XL', 'XL', 'Rojo', 5),
    ('Pantalon Cargo Utility', 'PAN02-ROJ-L', 'L', 'Rojo', 5),
    ('Pantalon Cargo Utility', 'PAN02-GRI-M', 'M', 'Gris', 5),
    ('Pantalon Cargo Utility', 'PAN02-ROJ-XL', 'XL', 'Rojo', 8),
    ('Pantalon Jogger Algodon', 'PAN03-BLA-L', 'L', 'Blanco', 5),
    ('Pantalon Jogger Algodon', 'PAN03-AZU-XL', 'XL', 'Azul', 5),
    ('Pantalon Vestir Slim', 'PAN04-GRI-L', 'L', 'Gris', 5),
    ('Pantalon Vestir Slim', 'PAN04-AZU-XL', 'XL', 'Azul', 5),
    ('Pantalon Lino Playa', 'PAN05-NEG-L', 'L', 'Negro', 8),
    ('Pantalon Lino Playa', 'PAN05-ROJ-S', 'S', 'Rojo', 5),
    ('Jean Slim Oscuro', 'JEA01-VER-M', 'M', 'Verde', 8),
    ('Jean Slim Oscuro', 'JEA01-VER-S', 'S', 'Verde', 8),
    ('Jean Slim Oscuro', 'JEA01-VER-XL', 'XL', 'Verde', 5),
    ('Jean Recto Clasico', 'JEA02-BLA-S', 'S', 'Blanco', 8),
    ('Jean Recto Clasico', 'JEA02-GRI-S', 'S', 'Gris', 5),
    ('Jean Recto Clasico', 'JEA02-BLA-XL', 'XL', 'Blanco', 5),
    ('Jean Skinny Elastico', 'JEA03-VER-L', 'L', 'Verde', 8),
    ('Jean Skinny Elastico', 'JEA03-VER-M', 'M', 'Verde', 5),
    ('Jean Skinny Elastico', 'JEA03-NEG-XL', 'XL', 'Negro', 5),
    ('Jean Mom Alto', 'JEA04-GRI-L', 'L', 'Gris', 5),
    ('Jean Mom Alto', 'JEA04-GRI-M', 'M', 'Gris', 5),
    ('Jean Bota Ancha', 'JEA05-NEG-L', 'L', 'Negro', 5),
    ('Jean Bota Ancha', 'JEA05-ROJ-L', 'L', 'Rojo', 5),
    ('Jean Bota Ancha', 'JEA05-NEG-XL', 'XL', 'Negro', 5),
    ('Vestido Floral Midi', 'VES01-GRI-L', 'L', 'Gris', 5),
    ('Vestido Floral Midi', 'VES01-ROJ-L', 'L', 'Rojo', 5),
    ('Vestido Floral Midi', 'VES01-ROJ-XS', 'XS', 'Rojo', 5),
    ('Vestido Camisero Lino', 'VES02-ROJ-L', 'L', 'Rojo', 5),
    ('Vestido Camisero Lino', 'VES02-GRI-M', 'M', 'Gris', 5),
    ('Vestido Camisero Lino', 'VES02-ROJ-S', 'S', 'Rojo', 5),
    ('Vestido Corto Casual', 'VES03-AZU-S', 'S', 'Azul', 5),
    ('Vestido Corto Casual', 'VES03-VER-S', 'S', 'Verde', 5),
    ('Vestido Largo Fiesta', 'VES04-NEG-S', 'S', 'Negro', 5),
    ('Vestido Largo Fiesta', 'VES04-NEG-XS', 'XS', 'Negro', 8),
    ('Vestido Punto Basico', 'VES05-VER-L', 'L', 'Verde', 5),
    ('Vestido Punto Basico', 'VES05-BLA-S', 'S', 'Blanco', 5),
    ('Vestido Punto Basico', 'VES05-BLA-XS', 'XS', 'Blanco', 5),
    ('Falda Plisada Midi', 'FAL01-AZU-L', 'L', 'Azul', 5),
    ('Falda Plisada Midi', 'FAL01-BEI-S', 'S', 'Beige', 5),
    ('Falda Denim Corta', 'FAL02-BEI-L', 'L', 'Beige', 5),
    ('Falda Denim Corta', 'FAL02-BEI-M', 'M', 'Beige', 5),
    ('Falda Denim Corta', 'FAL02-GRI-M', 'M', 'Gris', 5),
    ('Falda Lapiz Oficina', 'FAL03-BEI-S', 'S', 'Beige', 5),
    ('Falda Lapiz Oficina', 'FAL03-BEI-XS', 'XS', 'Beige', 5),
    ('Falda Larga Estampada', 'FAL04-AZU-M', 'M', 'Azul', 5),
    ('Falda Larga Estampada', 'FAL04-BLA-M', 'M', 'Blanco', 5),
    ('Falda Short Deportiva', 'FAL05-GRI-M', 'M', 'Gris', 8),
    ('Falda Short Deportiva', 'FAL05-GRI-S', 'S', 'Gris', 8),
    ('Falda Short Deportiva', 'FAL05-GRI-XS', 'XS', 'Gris', 8),
    ('Chaqueta Denim Clasica', 'CHA01-GRI-M', 'M', 'Gris', 5),
    ('Chaqueta Denim Clasica', 'CHA01-GRI-S', 'S', 'Gris', 5),
    ('Chaqueta Denim Clasica', 'CHA01-VER-XL', 'XL', 'Verde', 5),
    ('Chaqueta Cortaviento', 'CHA02-VER-L', 'L', 'Verde', 8),
    ('Chaqueta Cortaviento', 'CHA02-NEG-M', 'M', 'Negro', 5),
    ('Chaqueta Cortaviento', 'CHA02-NEG-XL', 'XL', 'Negro', 5),
    ('Chaqueta Bomber Ligera', 'CHA03-VER-L', 'L', 'Verde', 5),
    ('Chaqueta Bomber Ligera', 'CHA03-VER-M', 'M', 'Verde', 8),
    ('Chaqueta Bomber Ligera', 'CHA03-AZU-XL', 'XL', 'Azul', 5),
    ('Chaqueta Impermeable', 'CHA04-BLA-L', 'L', 'Blanco', 5),
    ('Chaqueta Impermeable', 'CHA04-BLA-XL', 'XL', 'Blanco', 5),
    ('Chaqueta Blazer Casual', 'CHA05-BEI-S', 'S', 'Beige', 5),
    ('Chaqueta Blazer Casual', 'CHA05-ROJ-S', 'S', 'Rojo', 5),
    ('Chaqueta Blazer Casual', 'CHA05-ROJ-XL', 'XL', 'Rojo', 5),
    ('Sudadera Capucha Basica', 'SUD01-GRI-XXL', 'XXL', 'Gris', 8),
    ('Sudadera Capucha Basica', 'SUD01-ROJ-XXL', 'XXL', 'Rojo', 5),
    ('Sudadera Cuello Redondo', 'SUD02-GRI-L', 'L', 'Gris', 5),
    ('Sudadera Cuello Redondo', 'SUD02-GRI-XL', 'XL', 'Gris', 5),
    ('Sudadera Cuello Redondo', 'SUD02-ROJ-XXL', 'XXL', 'Rojo', 5),
    ('Sudadera Zip Deportiva', 'SUD03-GRI-XXL', 'XXL', 'Gris', 8),
    ('Sudadera Zip Deportiva', 'SUD03-NEG-XXL', 'XXL', 'Negro', 5),
    ('Sudadera Oversize', 'SUD04-BLA-M', 'M', 'Blanco', 5),
    ('Sudadera Oversize', 'SUD04-BLA-S', 'S', 'Blanco', 5),
    ('Sudadera Oversize', 'SUD04-VER-S', 'S', 'Verde', 5),
    ('Sudadera Polar Ligera', 'SUD05-BEI-S', 'S', 'Beige', 5),
    ('Sudadera Polar Ligera', 'SUD05-BLA-XL', 'XL', 'Blanco', 5),
    ('Tenis Urbanos Lona', 'CAL01-GRI-39', '39', 'Gris', 5),
    ('Tenis Urbanos Lona', 'CAL01-VER-39', '39', 'Verde', 5),
    ('Zapato Casual Cuero', 'CAL02-GRI-39', '39', 'Gris', 5),
    ('Zapato Casual Cuero', 'CAL02-GRI-40', '40', 'Gris', 5),
    ('Sandalia Playera', 'CAL03-AZU-38', '38', 'Azul', 5),
    ('Sandalia Playera', 'CAL03-AZU-40', '40', 'Azul', 5),
    ('Bota Ligera Montana', 'CAL04-ROJ-38', '38', 'Rojo', 5),
    ('Bota Ligera Montana', 'CAL04-AZU-39', '39', 'Azul', 5),
    ('Bota Ligera Montana', 'CAL04-AZU-40', '40', 'Azul', 5),
    ('Mocasin Clasico', 'CAL05-ROJ-38', '38', 'Rojo', 5),
    ('Mocasin Clasico', 'CAL05-AZU-39', '39', 'Azul', 5),
    ('Gorra Bordada', 'ACC01-BLA-Unica', 'Unica', 'Blanco', 8),
    ('Gorra Bordada', 'ACC01-ROJ-Unica', 'Unica', 'Rojo', 5),
    ('Cinturon Cuero', 'ACC02-AZU-Unica', 'Unica', 'Azul', 5),
    ('Cinturon Cuero', 'ACC02-ROJ-Unica', 'Unica', 'Rojo', 5),
    ('Bolso Bandolera', 'ACC03-AZU-Unica', 'Unica', 'Azul', 5),
    ('Bolso Bandolera', 'ACC03-BLA-Unica', 'Unica', 'Blanco', 8),
    ('Bolso Bandolera', 'ACC03-NEG-Unica', 'Unica', 'Negro', 5),
    ('Bufanda Algodon', 'ACC04-BLA-Unica', 'Unica', 'Blanco', 5),
    ('Bufanda Algodon', 'ACC04-ROJ-Unica', 'Unica', 'Rojo', 5),
    ('Bufanda Algodon', 'ACC04-VER-Unica', 'Unica', 'Verde', 8),
    ('Mochila Urbana', 'ACC05-BEI-Unica', 'Unica', 'Beige', 8),
    ('Mochila Urbana', 'ACC05-GRI-Unica', 'Unica', 'Gris', 5),
    ('Camiseta Basica Algodon', 'CAM01-ROJ-XL', 'XL', 'Rojo', 5),
    ('Camiseta Basica Algodon', 'CAM01-ROJ-XS', 'XS', 'Rojo', 5);
GO
DECLARE @i INT = 1, @n INT;
DECLARE @prod VARCHAR(150), @sku VARCHAR(40), @tal VARCHAR(5), @col VARCHAR(30), @min INT;
DECLARE @idProd INT, @id INT;
SELECT @n = COUNT(*) FROM #Var;
WHILE @i <= @n
BEGIN
    SELECT @prod = Producto, @sku = SKU, @tal = Talla, @col = Color, @min = Minimo
    FROM #Var WHERE Id = @i;
    SELECT @idProd = IdProducto FROM dbo.PRODUCTOS WHERE Nombre = @prod;
    EXEC dbo.usp_Variante_Crear @IdProducto = @idProd, @SKU = @sku, @Talla = @tal, @Color = @col,
         @StockMinimo = @min, @IdVariante = @id OUTPUT;
    SET @i += 1;
END;
GO

/* =====================================================================
   5. INVENTARIO: entradas iniciales, reposiciones, ajustes y mermas
   ===================================================================== */
CREATE TABLE #Mov (Id INT IDENTITY(1,1), Fecha DATETIME2, SKU VARCHAR(40), Tipo VARCHAR(25), Cantidad INT, Motivo VARCHAR(300), Proveedor VARCHAR(150));
INSERT INTO #Mov (Fecha, SKU, Tipo, Cantidad, Motivo, Proveedor) VALUES
    ('2026-01-02T08:00:00', 'CAM04-BLA-M', 'Entrada', 11, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:00:00', 'CMS05-ROJ-XL', 'Entrada', 21, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:00:00', 'FAL02-GRI-M', 'Entrada', 12, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:01:00', 'CAM03-BEI-S', 'Entrada', 24, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:03:00', 'CHA05-ROJ-XL', 'Entrada', 12, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:04:00', 'CAL04-AZU-40', 'Entrada', 18, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:04:00', 'FAL05-GRI-S', 'Entrada', 10, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:05:00', 'ACC03-NEG-Unica', 'Entrada', 19, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:05:00', 'CAL02-GRI-39', 'Entrada', 14, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:05:00', 'FAL04-AZU-M', 'Entrada', 16, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:06:00', 'CAL02-GRI-40', 'Entrada', 19, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:07:00', 'VES05-VER-L', 'Entrada', 18, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:08:00', 'ACC03-BLA-Unica', 'Entrada', 25, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:09:00', 'PAN01-ROJ-XL', 'Entrada', 13, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:09:00', 'SUD04-BLA-M', 'Entrada', 9, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:10:00', 'JEA05-ROJ-L', 'Entrada', 13, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:10:00', 'PAN05-ROJ-S', 'Entrada', 19, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:10:00', 'SUD01-ROJ-XXL', 'Entrada', 15, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:11:00', 'ACC02-ROJ-Unica', 'Entrada', 24, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:11:00', 'FAL01-BEI-S', 'Entrada', 18, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:11:00', 'FAL05-GRI-XS', 'Entrada', 13, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:13:00', 'JEA02-BLA-XL', 'Entrada', 27, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:13:00', 'VES01-ROJ-L', 'Entrada', 21, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:15:00', 'SUD02-GRI-L', 'Entrada', 18, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:16:00', 'CAL01-VER-39', 'Entrada', 16, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:17:00', 'CAM03-GRI-S', 'Entrada', 23, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:18:00', 'PAN03-AZU-XL', 'Entrada', 10, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:18:00', 'VES01-GRI-L', 'Entrada', 16, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:19:00', 'ACC04-BLA-Unica', 'Entrada', 18, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:19:00', 'CMS02-NEG-M', 'Entrada', 24, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:19:00', 'VES02-ROJ-S', 'Entrada', 19, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:20:00', 'CHA03-VER-M', 'Entrada', 13, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:20:00', 'JEA02-BLA-S', 'Entrada', 21, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:20:00', 'SUD05-BEI-S', 'Entrada', 11, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:23:00', 'ACC05-BEI-Unica', 'Entrada', 10, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:23:00', 'CAM01-NEG-S', 'Entrada', 15, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:23:00', 'CMS01-ROJ-S', 'Entrada', 16, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:24:00', 'CMS03-BEI-L', 'Entrada', 30, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:25:00', 'CAM04-BEI-S', 'Entrada', 8, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:25:00', 'CHA01-VER-XL', 'Entrada', 26, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:25:00', 'JEA04-GRI-M', 'Entrada', 12, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:26:00', 'FAL02-BEI-M', 'Entrada', 21, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:26:00', 'FAL03-BEI-S', 'Entrada', 22, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:27:00', 'CAL03-AZU-40', 'Entrada', 9, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:27:00', 'CMS01-BLA-M', 'Entrada', 20, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:27:00', 'JEA01-VER-XL', 'Entrada', 21, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:28:00', 'CAL01-GRI-39', 'Entrada', 15, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:28:00', 'CAM05-AZU-L', 'Entrada', 26, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:28:00', 'CHA05-ROJ-S', 'Entrada', 24, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:28:00', 'CMS03-VER-S', 'Entrada', 2, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:28:00', 'CMS05-BEI-XL', 'Entrada', 24, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:28:00', 'VES04-NEG-S', 'Entrada', 18, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:29:00', 'CHA01-GRI-S', 'Entrada', 24, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:29:00', 'JEA03-VER-M', 'Entrada', 23, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:29:00', 'PAN01-GRI-XL', 'Entrada', 15, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:29:00', 'VES03-AZU-S', 'Entrada', 19, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:30:00', 'CAM01-ROJ-XL', 'Entrada', 1, 'Inventario inicial (variante de prueba)', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:30:00', 'CHA04-BLA-XL', 'Entrada', 26, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:31:00', 'PAN03-BLA-L', 'Entrada', 13, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:31:00', 'SUD03-GRI-XXL', 'Entrada', 23, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:31:00', 'VES05-BLA-S', 'Entrada', 8, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:32:00', 'CMS02-BEI-XL', 'Entrada', 14, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:32:00', 'JEA03-VER-L', 'Entrada', 12, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:32:00', 'PAN02-ROJ-XL', 'Entrada', 32, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:33:00', 'CMS04-BEI-M', 'Entrada', 11, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:34:00', 'ACC03-AZU-Unica', 'Entrada', 15, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:34:00', 'SUD02-GRI-XL', 'Entrada', 10, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:34:00', 'VES02-ROJ-L', 'Entrada', 12, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:35:00', 'CAL04-ROJ-38', 'Entrada', 11, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:35:00', 'CAM04-BLA-L', 'Entrada', 21, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:35:00', 'CHA01-GRI-M', 'Entrada', 21, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:35:00', 'CHA03-AZU-XL', 'Entrada', 23, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:35:00', 'VES05-BLA-XS', 'Entrada', 2, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:36:00', 'FAL04-BLA-M', 'Entrada', 14, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:36:00', 'PAN02-GRI-M', 'Entrada', 19, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:36:00', 'SUD05-BLA-XL', 'Entrada', 7, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:37:00', 'CMS01-BLA-L', 'Entrada', 17, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:38:00', 'CAM02-BEI-L', 'Entrada', 27, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:38:00', 'SUD03-NEG-XXL', 'Entrada', 25, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:39:00', 'ACC01-ROJ-Unica', 'Entrada', 13, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:39:00', 'CMS05-BEI-M', 'Entrada', 14, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:39:00', 'FAL05-GRI-M', 'Entrada', 25, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:39:00', 'VES02-GRI-M', 'Entrada', 2, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:39:00', 'VES03-VER-S', 'Entrada', 17, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:40:00', 'CAM03-BEI-XL', 'Entrada', 18, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:40:00', 'CAM05-VER-XL', 'Entrada', 19, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:41:00', 'CAL04-AZU-39', 'Entrada', 25, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:42:00', 'ACC02-AZU-Unica', 'Entrada', 10, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:42:00', 'JEA03-NEG-XL', 'Entrada', 12, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:44:00', 'CHA02-NEG-M', 'Entrada', 23, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:44:00', 'PAN05-NEG-L', 'Entrada', 14, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:45:00', 'ACC01-BLA-Unica', 'Entrada', 23, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:45:00', 'PAN01-GRI-L', 'Entrada', 19, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:45:00', 'PAN02-ROJ-L', 'Entrada', 2, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:45:00', 'PAN04-GRI-L', 'Entrada', 13, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:46:00', 'ACC05-GRI-Unica', 'Entrada', 11, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:46:00', 'CHA02-NEG-XL', 'Entrada', 17, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:46:00', 'CHA05-BEI-S', 'Entrada', 2, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:46:00', 'JEA01-VER-M', 'Entrada', 13, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:46:00', 'PAN04-AZU-XL', 'Entrada', 12, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:46:00', 'SUD02-ROJ-XXL', 'Entrada', 7, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:47:00', 'CAM05-AZU-S', 'Entrada', 12, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:47:00', 'VES01-ROJ-XS', 'Entrada', 8, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:47:00', 'VES04-NEG-XS', 'Entrada', 1, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:48:00', 'ACC04-VER-Unica', 'Entrada', 24, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:48:00', 'CAM01-NEG-L', 'Entrada', 21, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:48:00', 'FAL02-BEI-L', 'Entrada', 13, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:48:00', 'JEA02-GRI-S', 'Entrada', 24, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:49:00', 'CAM02-BEI-XL', 'Entrada', 15, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:49:00', 'CMS02-BEI-L', 'Entrada', 9, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:50:00', 'ACC04-ROJ-Unica', 'Entrada', 22, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:51:00', 'CHA03-VER-L', 'Entrada', 22, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:51:00', 'FAL03-BEI-XS', 'Entrada', 4, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:52:00', 'CAL03-AZU-38', 'Entrada', 8, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:52:00', 'JEA01-VER-S', 'Entrada', 19, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:52:00', 'JEA05-NEG-XL', 'Entrada', 13, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:52:00', 'SUD04-VER-S', 'Entrada', 13, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:53:00', 'CAL05-ROJ-38', 'Entrada', 21, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:54:00', 'CHA04-BLA-L', 'Entrada', 10, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:54:00', 'CMS04-BLA-M', 'Entrada', 23, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:54:00', 'FAL01-AZU-L', 'Entrada', 14, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:55:00', 'CAL05-AZU-39', 'Entrada', 20, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-01-02T08:56:00', 'SUD01-GRI-XXL', 'Entrada', 3, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:57:00', 'CAM01-AZU-L', 'Entrada', 15, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:57:00', 'JEA04-GRI-L', 'Entrada', 26, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:57:00', 'SUD04-BLA-S', 'Entrada', 10, 'Inventario inicial', 'Importadora Moda Central'),
    ('2026-01-02T08:58:00', 'CHA02-VER-L', 'Entrada', 13, 'Inventario inicial', 'Confecciones Tropicales'),
    ('2026-01-02T08:58:00', 'CMS04-BLA-S', 'Entrada', 16, 'Inventario inicial', 'Textiles del Valle S.A.'),
    ('2026-01-02T08:58:00', 'JEA05-NEG-L', 'Entrada', 22, 'Inventario inicial', 'Calzado y Accesorios CR'),
    ('2026-05-11T09:53:00', 'CAM04-BEI-S', 'Entrada', 12, 'Reposicion de inventario', 'Textiles del Valle S.A.'),
    ('2026-05-16T09:38:00', 'JEA03-VER-M', 'Entrada', 10, 'Reposicion de inventario', 'Calzado y Accesorios CR'),
    ('2026-06-05T09:37:00', 'CAM03-BEI-XL', 'Entrada', 18, 'Reposicion de inventario', 'Importadora Moda Central'),
    ('2026-06-13T09:20:00', 'ACC03-BLA-Unica', 'Entrada', 14, 'Reposicion de inventario', 'Importadora Moda Central'),
    ('2026-06-14T09:10:00', 'PAN01-GRI-L', 'Entrada', 15, 'Reposicion de inventario', 'Importadora Moda Central'),
    ('2026-08-03T09:22:00', 'ACC04-VER-Unica', 'Entrada', 10, 'Reposicion de inventario', 'Textiles del Valle S.A.'),
    ('2026-09-08T15:39:00', 'SUD02-ROJ-XXL', 'Ajuste', -1, 'Ajuste por conteo fisico', NULL),
    ('2026-09-12T15:55:00', 'FAL01-BEI-S', 'Ajuste', -1, 'Ajuste por conteo fisico', NULL),
    ('2026-09-17T15:02:00', 'CHA02-NEG-M', 'Ajuste', -1, 'Ajuste por conteo fisico', NULL),
    ('2026-09-18T15:05:00', 'CHA01-GRI-S', 'Ajuste', -1, 'Ajuste por conteo fisico', NULL),
    ('2026-10-05T16:21:00', 'ACC03-NEG-Unica', 'Ajuste', 2, 'Ajuste por conteo fisico', NULL),
    ('2026-10-06T17:37:00', 'SUD03-NEG-XXL', 'Salida', 1, 'Merma: prenda danada en bodega', NULL),
    ('2026-10-06T17:48:00', 'CMS05-BEI-M', 'Salida', 1, 'Merma: prenda danada en bodega', NULL),
    ('2026-10-09T09:39:00', 'CMS04-BLA-M', 'Entrada', 13, 'Reposicion de inventario', 'Textiles del Valle S.A.'),
    ('2026-10-09T17:18:00', 'VES03-AZU-S', 'Salida', 1, 'Merma: prenda danada en bodega', NULL),
    ('2026-10-12T09:17:00', 'CMS04-BLA-S', 'Entrada', 16, 'Reposicion de inventario', 'Textiles del Valle S.A.'),
    ('2026-10-14T09:15:00', 'CMS01-ROJ-S', 'Entrada', 15, 'Reposicion de inventario', 'Textiles del Valle S.A.'),
    ('2026-10-16T16:20:00', 'CMS02-BEI-L', 'Ajuste', 2, 'Ajuste por conteo fisico', NULL),
    ('2026-10-17T09:57:00', 'CHA04-BLA-L', 'Entrada', 19, 'Reposicion de inventario', 'Confecciones Tropicales'),
    ('2026-10-19T09:18:00', 'FAL04-AZU-M', 'Entrada', 12, 'Reposicion de inventario', 'Confecciones Tropicales'),
    ('2026-10-23T09:41:00', 'JEA04-GRI-M', 'Entrada', 14, 'Reposicion de inventario', 'Importadora Moda Central');
GO
DECLARE @i INT = 1, @n INT;
DECLARE @fec DATETIME2, @sku VARCHAR(40), @tip VARCHAR(25), @can INT, @mot VARCHAR(300), @pro VARCHAR(150);
SELECT @n = COUNT(*) FROM #Mov;
WHILE @i <= @n
BEGIN
    SELECT @fec = Fecha, @sku = SKU, @tip = Tipo, @can = Cantidad, @mot = Motivo, @pro = Proveedor
    FROM #Mov WHERE Id = @i;
    EXEC dbo.usp_Carga_Movimiento @SKU = @sku, @Tipo = @tip, @Cantidad = @can,
         @Motivo = @mot, @Fecha = @fec, @Proveedor = @pro;
    SET @i += 1;
END;
GO

/* =====================================================================
   6. CLIENTES Y DIRECCIONES
   ===================================================================== */
CREATE TABLE #Cli (Id INT IDENTITY(1,1), Ident VARCHAR(20), Nombre VARCHAR(150), Correo VARCHAR(150), Tel VARCHAR(20), Fecha DATETIME2);
INSERT INTO #Cli (Ident, Nombre, Correo, Tel, Fecha) VALUES
    ('1-1000-2000', 'Maria Fernanda Solano Rojas', 'maria.solano1@correo.test', '8800-1000', '2025-12-05T09:00:00'),
    ('1-1037-2011', 'Jose Pablo Vargas Mora', 'jose.vargas2@correo.test', '8801-1013', '2025-12-18T09:00:00'),
    ('1-1074-2022', 'Ana Lucia Jimenez Castro', 'ana.jimenez3@correo.test', '8802-1026', '2026-01-04T09:00:00'),
    ('1-1111-2033', 'Carlos Andres Mora Araya', 'carlos.mora4@correo.test', '8803-1039', '2026-01-09T09:00:00'),
    ('1-1148-2044', 'Daniela Quesada Salas', 'daniela.quesada5@correo.test', '8804-1052', '2026-01-12T09:00:00'),
    ('1-1185-2055', 'Luis Diego Campos Vega', 'luis.campos6@correo.test', '8805-1065', '2026-01-15T09:00:00'),
    ('1-1222-2066', 'Paola Andrea Herrera Cruz', 'paola.herrera7@correo.test', '8806-1078', '2026-01-18T09:00:00'),
    ('1-1259-2077', 'Esteban Rodriguez Pineda', 'esteban.rodriguez8@correo.test', '8807-1091', '2026-01-20T09:00:00'),
    ('1-1296-2088', 'Karla Vanessa Soto Brenes', 'karla.soto9@correo.test', '8808-1104', '2025-12-28T09:00:00'),
    ('1-1333-2099', 'Mauricio Alfaro Cordero', 'mauricio.alfaro10@correo.test', '8809-1117', '2026-01-07T09:00:00'),
    ('1-1370-2110', 'Natalia Chaves Umana', 'natalia.chaves11@correo.test', '8810-1130', '2026-04-10T09:00:00'),
    ('1-1407-2121', 'Roberto Carlos Zuniga Leiva', 'roberto.zuniga12@correo.test', '8811-1143', '2026-04-22T09:00:00'),
    ('1-1444-2132', 'Sofia Alejandra Murillo Ramirez', 'sofia.murillo13@correo.test', '8812-1156', '2026-05-06T09:00:00'),
    ('1-1481-2143', 'Andres Felipe Gutierrez Mena', 'andres.gutierrez14@correo.test', '8813-1169', '2026-05-20T09:00:00'),
    ('1-1518-2154', 'Valeria Monge Barrantes', 'valeria.monge15@correo.test', '8814-1182', '2026-08-01T09:00:00'),
    ('1-1555-2165', 'Gabriel Esteban Acuna Porras', 'gabriel.acuna16@correo.test', '8815-1195', '2026-08-20T09:00:00'),
    ('1-1592-2176', 'Fabiola Segura Navarro', 'fabiola.segura17@correo.test', '8816-1208', '2026-02-10T09:00:00'),
    ('1-1629-2187', 'Ricardo Arce Lopez', 'ricardo.arce18@correo.test', '8817-1221', '2026-06-15T09:00:00'),
    ('1-1666-2198', 'Melissa Carvajal Duran', 'melissa.carvajal19@correo.test', '8818-1234', '2026-09-10T09:00:00'),
    ('1-1703-2209', 'Jorge Luis Badilla Quiros', 'jorge.badilla20@correo.test', '8819-1247', '2026-10-20T09:00:00');
GO
DECLARE @i INT = 1, @n INT;
DECLARE @ide VARCHAR(20), @nom VARCHAR(150), @cor VARCHAR(150), @tel VARCHAR(20), @fec DATETIME2, @id INT;
SELECT @n = COUNT(*) FROM #Cli;
WHILE @i <= @n
BEGIN
    SELECT @ide = Ident, @nom = Nombre, @cor = Correo, @tel = Tel, @fec = Fecha
    FROM #Cli WHERE Id = @i;
    EXEC dbo.usp_Cliente_Crear @Identificacion = @ide, @NombreCompleto = @nom, @Correo = @cor,
         @Telefono = @tel, @FechaRegistro = @fec, @IdCliente = @id OUTPUT;
    SET @i += 1;
END;
GO

CREATE TABLE #Dir (Id INT IDENTITY(1,1), Ident VARCHAR(20), Provincia VARCHAR(50), Canton VARCHAR(80), Distrito VARCHAR(80), Exacta VARCHAR(500));
INSERT INTO #Dir (Ident, Provincia, Canton, Distrito, Exacta) VALUES
    ('1-1000-2000', 'San Jose', 'Escazu', 'San Rafael', 'Casa 1, calle 1, 100 m al norte del parque'),
    ('1-1000-2000', 'Heredia', 'Belen', 'La Asuncion', 'Apartamento 1B, residencial Los Almendros'),
    ('1-1037-2011', 'San Jose', 'Desamparados', 'San Miguel', 'Casa 2, calle 4, 125 m al norte del parque'),
    ('1-1074-2022', 'Alajuela', 'Alajuela', 'San Jose', 'Casa 3, calle 7, 150 m al norte del parque'),
    ('1-1111-2033', 'Heredia', 'Heredia', 'Mercedes', 'Casa 4, calle 10, 175 m al norte del parque'),
    ('1-1111-2033', 'Puntarenas', 'Puntarenas', 'Barranca', 'Apartamento 4B, residencial Los Almendros'),
    ('1-1148-2044', 'Cartago', 'Cartago', 'Oriental', 'Casa 5, calle 13, 200 m al norte del parque'),
    ('1-1185-2055', 'Heredia', 'Belen', 'La Asuncion', 'Casa 6, calle 16, 225 m al norte del parque'),
    ('1-1222-2066', 'San Jose', 'Curridabat', 'Sanchez', 'Casa 7, calle 19, 250 m al norte del parque'),
    ('1-1222-2066', 'Cartago', 'La Union', 'Tres Rios', 'Apartamento 7B, residencial Los Almendros'),
    ('1-1259-2077', 'Guanacaste', 'Liberia', 'Liberia', 'Casa 8, calle 2, 275 m al norte del parque'),
    ('1-1296-2088', 'Puntarenas', 'Puntarenas', 'Barranca', 'Casa 9, calle 5, 300 m al norte del parque'),
    ('1-1333-2099', 'Limon', 'Limon', 'Limon', 'Casa 10, calle 8, 325 m al norte del parque'),
    ('1-1333-2099', 'Alajuela', 'Alajuela', 'San Jose', 'Apartamento 10B, residencial Los Almendros'),
    ('1-1370-2110', 'Alajuela', 'San Ramon', 'San Ramon', 'Casa 11, calle 11, 350 m al norte del parque'),
    ('1-1407-2121', 'Cartago', 'La Union', 'Tres Rios', 'Casa 12, calle 14, 375 m al norte del parque'),
    ('1-1444-2132', 'San Jose', 'Escazu', 'San Rafael', 'Casa 13, calle 17, 400 m al norte del parque'),
    ('1-1444-2132', 'Heredia', 'Belen', 'La Asuncion', 'Apartamento 13B, residencial Los Almendros'),
    ('1-1481-2143', 'San Jose', 'Desamparados', 'San Miguel', 'Casa 14, calle 20, 425 m al norte del parque'),
    ('1-1518-2154', 'Alajuela', 'Alajuela', 'San Jose', 'Casa 15, calle 3, 450 m al norte del parque'),
    ('1-1555-2165', 'Heredia', 'Heredia', 'Mercedes', 'Casa 16, calle 6, 475 m al norte del parque'),
    ('1-1555-2165', 'Puntarenas', 'Puntarenas', 'Barranca', 'Apartamento 16B, residencial Los Almendros'),
    ('1-1592-2176', 'Cartago', 'Cartago', 'Oriental', 'Casa 17, calle 9, 500 m al norte del parque'),
    ('1-1629-2187', 'Heredia', 'Belen', 'La Asuncion', 'Casa 18, calle 12, 525 m al norte del parque'),
    ('1-1666-2198', 'San Jose', 'Curridabat', 'Sanchez', 'Casa 19, calle 15, 550 m al norte del parque'),
    ('1-1666-2198', 'Cartago', 'La Union', 'Tres Rios', 'Apartamento 19B, residencial Los Almendros'),
    ('1-1703-2209', 'Guanacaste', 'Liberia', 'Liberia', 'Casa 20, calle 18, 575 m al norte del parque');
GO
DECLARE @i INT = 1, @n INT;
DECLARE @ide VARCHAR(20), @pro VARCHAR(50), @can VARCHAR(80), @dis VARCHAR(80), @exa VARCHAR(500), @idc INT, @id INT;
SELECT @n = COUNT(*) FROM #Dir;
WHILE @i <= @n
BEGIN
    SELECT @ide = Ident, @pro = Provincia, @can = Canton, @dis = Distrito, @exa = Exacta
    FROM #Dir WHERE Id = @i;
    SELECT @idc = IdCliente FROM dbo.CLIENTES WHERE Identificacion = @ide;
    EXEC dbo.usp_Direccion_Crear @IdCliente = @idc, @Provincia = @pro, @Canton = @can,
         @Distrito = @dis, @DireccionExacta = @exa, @IdDireccion = @id OUTPUT;
    SET @i += 1;
END;
GO

/* =====================================================================
   7. PEDIDOS DE ENERO A OCTUBRE (se cargan ANTES de crear las promociones)
   ===================================================================== */
-- Pedido 1: 2026-01-11 | 2 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1111-2033', @Fecha = '2026-01-11T19:00:00', @Metodo = 'Tarjeta',
     @Lineas = 'FAL04-BLA-M:3,CMS02-BEI-XL:2',
     @EstadoFinal = 'Entregado';
-- Pedido 2: 2026-01-14 | 2 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1296-2088', @Fecha = '2026-01-14T09:10:00', @Metodo = 'SINPE Movil',
     @Lineas = 'JEA03-VER-M:1,CMS04-BEI-M:2',
     @EstadoFinal = 'Entregado';
-- Pedido 3: 2026-01-15 | 2 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1000-2000', @Fecha = '2026-01-15T11:40:00', @Metodo = 'Transferencia',
     @Lineas = 'CHA02-NEG-M:1,SUD03-GRI-XXL:2',
     @EstadoFinal = 'Entregado';
-- Pedido 4: 2026-02-08 | 3 linea(s) | Cancelado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1074-2022', @Fecha = '2026-02-08T13:00:00', @Metodo = 'Tarjeta',
     @Lineas = 'FAL03-BEI-XS:1,FAL04-AZU-M:1,CMS05-BEI-XL:1',
     @EstadoFinal = 'Cancelado', @MotivoCancelacion = 'Cliente se arrepintio de la compra';
-- Pedido 5: 2026-02-09 | 8 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1074-2022', @Fecha = '2026-02-09T17:00:00', @Metodo = 'SINPE Movil',
     @Lineas = 'FAL05-GRI-XS:1,CAL04-AZU-39:1,FAL04-BLA-M:2,PAN02-GRI-M:2,SUD01-ROJ-XXL:2,ACC05-BEI-Unica:2,CMS02-NEG-M:1,JEA04-GRI-M:1',
     @EstadoFinal = 'Entregado';
-- Pedido 6: 2026-02-24 | 3 linea(s) | Cancelado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1148-2044', @Fecha = '2026-02-24T14:00:00', @Metodo = 'Transferencia',
     @Lineas = 'CAM05-AZU-S:2,SUD04-VER-S:1,JEA05-NEG-XL:2',
     @EstadoFinal = 'Cancelado', @MotivoCancelacion = 'Direccion de entrega incorrecta';
-- Pedido 7: 2026-04-06 | 3 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1037-2011', @Fecha = '2026-04-06T12:30:00', @Metodo = 'Tarjeta',
     @Lineas = 'PAN02-ROJ-XL:1,JEA03-VER-M:2,FAL01-AZU-L:1',
     @EstadoFinal = 'Entregado';
-- Pedido 8: 2026-04-10 | 5 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1333-2099', @Fecha = '2026-04-10T20:20:00', @Metodo = 'SINPE Movil',
     @Lineas = 'CAM05-VER-XL:1,CHA05-BEI-S:1,JEA04-GRI-L:2,SUD01-GRI-XXL:2,CAL04-AZU-40:2',
     @EstadoFinal = 'Entregado';
-- Pedido 9: 2026-04-17 | 1 linea(s) | Cancelado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1037-2011', @Fecha = '2026-04-17T16:20:00', @Metodo = 'Transferencia',
     @Lineas = 'CHA01-GRI-M:2',
     @EstadoFinal = 'Cancelado', @MotivoCancelacion = 'Cliente solicito cancelar antes del envio';
-- Pedido 10: 2026-05-02 | 3 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1185-2055', @Fecha = '2026-05-02T17:00:00', @Metodo = 'Tarjeta',
     @Lineas = 'JEA03-VER-L:1,CAM04-BLA-L:1,PAN04-AZU-XL:1',
     @EstadoFinal = 'Entregado';
-- Pedido 11: 2026-05-12 | 2 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1370-2110', @Fecha = '2026-05-12T10:20:00', @Metodo = 'SINPE Movil',
     @Lineas = 'CAM02-BEI-L:3,PAN02-ROJ-XL:3',
     @EstadoFinal = 'Entregado';
-- Pedido 12: 2026-05-17 | 4 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1185-2055', @Fecha = '2026-05-17T10:20:00', @Metodo = 'Transferencia',
     @Lineas = 'CMS02-NEG-M:1,CMS01-BLA-L:2,JEA05-NEG-XL:3,CAM05-AZU-L:1',
     @EstadoFinal = 'Entregado';
-- Pedido 13: 2026-05-23 | 6 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1407-2121', @Fecha = '2026-05-23T10:00:00', @Metodo = 'Tarjeta',
     @Lineas = 'JEA02-BLA-XL:2,VES02-ROJ-S:2,JEA01-VER-M:3,JEA04-GRI-L:1,SUD02-GRI-XL:2,PAN02-ROJ-XL:3',
     @EstadoFinal = 'Entregado';
-- Pedido 14: 2026-06-13 | 8 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1481-2143', @Fecha = '2026-06-13T10:10:00', @Metodo = 'SINPE Movil',
     @Lineas = 'CMS03-BEI-L:3,SUD04-BLA-S:1,SUD04-BLA-M:1,JEA01-VER-XL:1,ACC01-ROJ-Unica:1,CHA03-AZU-XL:1,JEA02-GRI-S:1,VES01-ROJ-L:1',
     @EstadoFinal = 'Entregado';
-- Pedido 15: 2026-06-15 | 4 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1222-2066', @Fecha = '2026-06-15T16:50:00', @Metodo = 'Transferencia',
     @Lineas = 'ACC03-BLA-Unica:3,JEA03-VER-M:1,VES02-ROJ-L:1,CHA01-GRI-M:1',
     @EstadoFinal = 'Entregado';
-- Pedido 16: 2026-06-16 | 2 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1148-2044', @Fecha = '2026-06-16T13:00:00', @Metodo = 'Tarjeta',
     @Lineas = 'CHA01-GRI-M:1,ACC04-VER-Unica:1',
     @EstadoFinal = 'Entregado';
-- Pedido 17: 2026-07-09 | 3 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1037-2011', @Fecha = '2026-07-09T12:30:00', @Metodo = 'SINPE Movil',
     @Lineas = 'PAN01-GRI-L:2,CAL02-GRI-40:1,PAN04-GRI-L:1',
     @EstadoFinal = 'Entregado';
-- Pedido 18: 2026-07-17 | 2 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1407-2121', @Fecha = '2026-07-17T12:00:00', @Metodo = 'Transferencia',
     @Lineas = 'CHA02-NEG-XL:1,FAL03-BEI-XS:2',
     @EstadoFinal = 'Entregado';
-- Pedido 19: 2026-07-22 | 5 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1222-2066', @Fecha = '2026-07-22T16:10:00', @Metodo = 'Tarjeta',
     @Lineas = 'CHA02-VER-L:2,VES02-GRI-M:2,SUD03-NEG-XXL:1,CMS04-BEI-M:2,CHA01-VER-XL:2',
     @EstadoFinal = 'Entregado';
-- Pedido 20: 2026-07-23 | 3 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1111-2033', @Fecha = '2026-07-23T11:00:00', @Metodo = 'SINPE Movil',
     @Lineas = 'CMS03-BEI-L:2,JEA02-GRI-S:2,ACC03-AZU-Unica:3',
     @EstadoFinal = 'Entregado';
-- Pedido 21: 2026-08-05 | 4 linea(s) | Cancelado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1296-2088', @Fecha = '2026-08-05T09:20:00', @Metodo = 'Transferencia',
     @Lineas = 'CMS02-BEI-XL:3,FAL01-BEI-S:2,ACC04-BLA-Unica:1,CHA03-VER-M:3',
     @EstadoFinal = 'Cancelado', @MotivoCancelacion = 'Cliente se arrepintio de la compra';
-- Pedido 22: 2026-08-10 | 3 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1370-2110', @Fecha = '2026-08-10T09:30:00', @Metodo = 'Tarjeta',
     @Lineas = 'CAL02-GRI-40:3,PAN03-AZU-XL:1,SUD03-NEG-XXL:2',
     @EstadoFinal = 'Entregado';
-- Pedido 23: 2026-08-18 | 1 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1000-2000', @Fecha = '2026-08-18T10:20:00', @Metodo = 'SINPE Movil',
     @Lineas = 'FAL01-BEI-S:1',
     @EstadoFinal = 'Entregado';
-- Pedido 24: 2026-09-06 | 2 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1518-2154', @Fecha = '2026-09-06T14:00:00', @Metodo = 'Transferencia',
     @Lineas = 'SUD02-GRI-L:3,CHA03-VER-L:2',
     @EstadoFinal = 'Entregado';
-- Pedido 25: 2026-09-07 | 4 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1000-2000', @Fecha = '2026-09-07T17:30:00', @Metodo = 'Tarjeta',
     @Lineas = 'CHA02-NEG-M:3,CAL03-AZU-38:1,CHA01-GRI-M:1,CHA05-ROJ-XL:1',
     @EstadoFinal = 'Entregado';
-- Pedido 26: 2026-09-13 | 7 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1185-2055', @Fecha = '2026-09-13T19:00:00', @Metodo = 'SINPE Movil',
     @Lineas = 'FAL05-GRI-S:1,PAN02-GRI-M:1,SUD04-VER-S:1,ACC02-ROJ-Unica:3,CAL02-GRI-40:1,VES05-BLA-S:1,CHA04-BLA-XL:1',
     @EstadoFinal = 'Entregado';
-- Pedido 27: 2026-09-14 | 6 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1555-2165', @Fecha = '2026-09-14T18:20:00', @Metodo = 'Transferencia',
     @Lineas = 'CMS04-BLA-M:1,SUD01-GRI-XXL:1,JEA02-BLA-S:1,ACC04-BLA-Unica:1,CAM02-BEI-L:1,VES05-VER-L:3',
     @EstadoFinal = 'Entregado';
-- Pedido 28: 2026-10-08 | 5 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1555-2165', @Fecha = '2026-10-08T19:00:00', @Metodo = 'Tarjeta',
     @Lineas = 'JEA02-GRI-S:3,VES04-NEG-S:2,ACC01-BLA-Unica:1,CAM04-BLA-L:1,JEA02-BLA-XL:2',
     @EstadoFinal = 'Entregado';
-- Pedido 29: 2026-10-15 | 4 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1259-2077', @Fecha = '2026-10-15T14:30:00', @Metodo = 'SINPE Movil',
     @Lineas = 'CAL03-AZU-40:1,JEA05-NEG-L:1,CAM05-AZU-S:1,CHA03-VER-L:1',
     @EstadoFinal = 'Entregado';
-- Pedido 30: 2026-10-20 | 1 linea(s) | Entregado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1444-2132', @Fecha = '2026-10-20T20:20:00', @Metodo = 'Transferencia',
     @Lineas = 'CHA01-GRI-S:2',
     @EstadoFinal = 'Entregado';
-- Pedido 31: 2026-10-23 | 4 linea(s) | Enviado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1444-2132', @Fecha = '2026-10-23T10:10:00', @Metodo = 'Tarjeta',
     @Lineas = 'PAN01-ROJ-XL:2,CHA03-VER-L:2,CMS05-BEI-M:1,ACC03-AZU-Unica:1',
     @EstadoFinal = 'Enviado';
GO

/* =====================================================================
   8. PROMOCIONES (fechas relativas a hoy)
   ===================================================================== */
EXEC dbo.usp_Carga_Promociones;
GO

/* =====================================================================
   9. PEDIDOS DE NOVIEMBRE (con promociones vigentes en las lineas elegibles)
   ===================================================================== */
-- Pedido 32: 2026-11-05 | 1 linea(s) | Cancelado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1518-2154', @Fecha = '2026-11-05T16:10:00', @Metodo = 'SINPE Movil',
     @Lineas = 'CMS04-BLA-S:1',
     @EstadoFinal = 'Cancelado', @MotivoCancelacion = 'Talla incorrecta solicitada';
-- Pedido 33: 2026-11-12 | 5 linea(s) | Enviado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1259-2077', @Fecha = '2026-11-12T16:30:00', @Metodo = 'Transferencia',
     @Lineas = 'CMS05-BEI-XL:1,FAL01-BEI-S:1,JEA01-VER-M:1,CMS01-ROJ-S:1,JEA03-VER-L:1',
     @EstadoFinal = 'Enviado';
-- Pedido 34: 2026-11-19 | 1 linea(s) | Preparando
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1333-2099', @Fecha = '2026-11-19T13:20:00', @Metodo = 'Tarjeta',
     @Lineas = 'CMS02-BEI-L:1',
     @EstadoFinal = 'Preparando';
-- Pedido 35: 2026-11-24 | 2 linea(s) | Confirmado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1481-2143', @Fecha = '2026-11-24T10:00:00', @Metodo = 'SINPE Movil',
     @Lineas = 'CMS02-BEI-XL:2,PAN03-AZU-XL:2',
     @EstadoFinal = 'Confirmado';
-- Pedido 36: 2026-11-28 | 3 linea(s) | Confirmado
EXEC dbo.usp_Carga_Pedido @Identificacion = '1-1444-2132', @Fecha = '2026-11-28T13:50:00', @Metodo = 'Transferencia',
     @Lineas = 'CAM01-AZU-L:1,CHA05-ROJ-XL:2,CMS02-BEI-L:1',
     @EstadoFinal = 'Confirmado';
GO

/* =====================================================================
   10. RESENAS (de clientes que recibieron el producto)
   ===================================================================== */
EXEC dbo.usp_Carga_Resena @Identificacion = '1-1111-2033', @Producto = 'Falda Larga Estampada', @Calificacion = 5,
     @Comentario = 'Muy buen acabado, lo recomiendo', @Fecha = '2026-01-18T19:00:00';
EXEC dbo.usp_Carga_Resena @Identificacion = '1-1296-2088', @Producto = 'Camisa Guayabera', @Calificacion = 5,
     @Comentario = 'Muy buen acabado, lo recomiendo', @Fecha = '2026-01-25T09:10:00';
EXEC dbo.usp_Carga_Resena @Identificacion = '1-1037-2011', @Producto = 'Pantalon Cargo Utility', @Calificacion = 2,
     @Comentario = 'La talla corre pequena', @Fecha = '2026-04-14T12:30:00';
EXEC dbo.usp_Carga_Resena @Identificacion = '1-1333-2099', @Producto = 'Chaqueta Blazer Casual', @Calificacion = 3,
     @Comentario = 'Regular, el color es distinto a la foto', @Fecha = '2026-04-17T20:20:00';
EXEC dbo.usp_Carga_Resena @Identificacion = '1-1185-2055', @Producto = 'Pantalon Vestir Slim', @Calificacion = 5,
     @Comentario = 'Muy buen acabado, lo recomiendo', @Fecha = '2026-05-12T17:00:00';
EXEC dbo.usp_Carga_Resena @Identificacion = '1-1185-2055', @Producto = 'Jean Skinny Elastico', @Calificacion = 5,
     @Comentario = 'Excelente calidad, muy comodo', @Fecha = '2026-05-13T17:00:00';
EXEC dbo.usp_Carga_Resena @Identificacion = '1-1370-2110', @Producto = 'Camiseta Estampada Tropical', @Calificacion = 3,
     @Comentario = 'Esta bien, esperaba algo mas de tela', @Fecha = '2026-05-26T10:20:00';
EXEC dbo.usp_Carga_Resena @Identificacion = '1-1185-2055', @Producto = 'Camiseta Deportiva Dry', @Calificacion = 4,
     @Comentario = 'Buena calidad por el precio', @Fecha = '2026-05-27T10:20:00';
EXEC dbo.usp_Carga_Resena @Identificacion = '1-1407-2121', @Producto = 'Vestido Camisero Lino', @Calificacion = 5,
     @Comentario = 'Supero mis expectativas', @Fecha = '2026-06-04T10:00:00';
EXEC dbo.usp_Carga_Resena @Identificacion = '1-1407-2121', @Producto = 'Sudadera Cuello Redondo', @Calificacion = 5,
     @Comentario = 'Muy buen acabado, lo recomiendo', @Fecha = '2026-06-04T10:00:00';
EXEC dbo.usp_Carga_Resena @Identificacion = '1-1481-2143', @Producto = 'Chaqueta Bomber Ligera', @Calificacion = 5,
     @Comentario = 'Supero mis expectativas', @Fecha = '2026-06-21T10:10:00';
EXEC dbo.usp_Carga_Resena @Identificacion = '1-1481-2143', @Producto = 'Camisa Cuadros Franela', @Calificacion = 4,
     @Comentario = 'Buena calidad por el precio', @Fecha = '2026-06-25T10:10:00';
EXEC dbo.usp_Carga_Resena @Identificacion = '1-1148-2044', @Producto = 'Bufanda Algodon', @Calificacion = 5,
     @Comentario = 'Supero mis expectativas', @Fecha = '2026-06-30T13:00:00';
EXEC dbo.usp_Carga_Resena @Identificacion = '1-1111-2033', @Producto = 'Bolso Bandolera', @Calificacion = 5,
     @Comentario = 'Excelente calidad, muy comodo', @Fecha = '2026-08-06T11:00:00';
EXEC dbo.usp_Carga_Resena @Identificacion = '1-1370-2110', @Producto = 'Sudadera Zip Deportiva', @Calificacion = 5,
     @Comentario = 'Excelente calidad, muy comodo', @Fecha = '2026-08-24T09:30:00';
EXEC dbo.usp_Carga_Resena @Identificacion = '1-1000-2000', @Producto = 'Falda Plisada Midi', @Calificacion = 5,
     @Comentario = 'Excelente calidad, muy comodo', @Fecha = '2026-08-31T10:20:00';
EXEC dbo.usp_Carga_Resena @Identificacion = '1-1185-2055', @Producto = 'Pantalon Cargo Utility', @Calificacion = 3,
     @Comentario = 'Regular, el color es distinto a la foto', @Fecha = '2026-09-21T19:00:00';
EXEC dbo.usp_Carga_Resena @Identificacion = '1-1555-2165', @Producto = 'Sudadera Capucha Basica', @Calificacion = 3,
     @Comentario = 'Regular, el color es distinto a la foto', @Fecha = '2026-09-22T18:20:00';
EXEC dbo.usp_Carga_Resena @Identificacion = '1-1555-2165', @Producto = 'Bufanda Algodon', @Calificacion = 2,
     @Comentario = 'La talla corre pequena', @Fecha = '2026-09-24T18:20:00';
EXEC dbo.usp_Carga_Resena @Identificacion = '1-1555-2165', @Producto = 'Gorra Bordada', @Calificacion = 2,
     @Comentario = 'No es lo que esperaba', @Fecha = '2026-10-22T19:00:00';
GO

DROP TABLE #Marca, #Cat, #Prod, #Var, #Mov, #Cli, #Dir;
GO

/* =====================================================================
   11. RESUMEN DE LA CARGA (conteos esperados entre parentesis)
   ===================================================================== */
SELECT 'Marcas' AS Concepto, COUNT(*) AS Filas, 10 AS Esperado FROM dbo.MARCAS
UNION ALL SELECT 'Categorias',  COUNT(*), 10 FROM dbo.CATEGORIAS
UNION ALL SELECT 'Productos',   COUNT(*), 50 FROM dbo.PRODUCTOS
UNION ALL SELECT 'Variantes (SKU)', COUNT(*), 130 FROM dbo.VARIANTES_PRODUCTO
UNION ALL SELECT 'Clientes',    COUNT(*), 20 FROM dbo.CLIENTES
UNION ALL SELECT 'Pedidos',     COUNT(*), 36 FROM dbo.PEDIDOS
UNION ALL SELECT 'Pedidos cancelados', COUNT(*), 5 FROM dbo.PEDIDOS WHERE EstadoPedido = 'Cancelado'
UNION ALL SELECT 'Lineas de pedido', COUNT(*), 124 FROM dbo.DETALLE_PEDIDO
UNION ALL SELECT 'Promociones', COUNT(*), 5 FROM dbo.PROMOCIONES
UNION ALL SELECT 'Resenas',     COUNT(*), 20 FROM dbo.RESENAS
UNION ALL SELECT 'Movimientos de inventario', COUNT(*), 286 FROM dbo.MOVIMIENTOS_INVENTARIO
UNION ALL SELECT 'Clientes sin pedidos', COUNT(*), 4
    FROM dbo.CLIENTES AS c
    WHERE NOT EXISTS (SELECT 1 FROM dbo.PEDIDOS AS p WHERE p.IdCliente = c.IdCliente)
UNION ALL SELECT 'SKU bajo el minimo', COUNT(*), 11
    FROM dbo.vw_StockPorVariante WHERE BajoMinimo = 1;
GO

PRINT 'Script 05 ejecutado: carga de datos ficticios completada.';
GO

