-- Revision de Pruebas Defensa Profe

-----------------------------------------------------------------------------------------------
/* 1---≥10 marcas, 10 categorías, 50 productos, 20 clientes, 30 pedidos (≥15 clientes con ≥2), 
1–8 productos/pedido, 5 promociones, 20 reseñas y ≥30 movimientos conciliados. Varios meses, 
uno sin ventas, clientes sin compras, promociones vigente/vencida.*/
-----------------------------------------------------------------------------------------------

USE JIGLEMA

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

---MES DE MARZO SIN VENTAS

SELECT distinct MONTH(FechaPedido) FROM dbo.vw_VentasLinea
ORDER BY 1 

-- evidencias de csv y pdf estan aca: 

-- Evidencias/JIGLEMA-ejecucion-SQL-2.zip

-----------------------------------------------------------------------------------------
/*2- Pedir que expliquen pedido–línea–producto y cliente–dirección; 
revisar cardinalidad, opcionalidad y 3FN. Mostrar entidades restantes en el diagrama.*/
------------------------------------------------------------------------------------------
-- 

select * from pedidos

select * from dbo.DETALLE_PEDIDO

select * from clientes

select * from dbo.DIRECCIONES_CLIENTE

---------------------------------------------------------------------------------------------
/*3- Elegir dos tablas (línea de pedido y otra al azar); contrastar el diccionario con el 
esquema. Pedir regla de baja y definición de venta.*/
----------------------------------------------------------------------------------------------

select * from dbo.DETALLE_PEDIDO

select * from dbo.estados_pedido

------------------------------------------------------------------------------------------------
/*4- Mostrar DDL de producto y una tabla transaccional. Intentar insertar un SKU duplicado 
mediante  SP; comprobar que no se creó.*/
-------------------------------------------------------------------------------------------------

-----------------------------
------ TABLE PRODUCTOS ------
-----------------------------

CREATE TABLE dbo.PRODUCTOS
(
    IdProducto  INT IDENTITY(1,1) NOT NULL,
    Nombre      VARCHAR(150) NOT NULL,
    IdMarca     INT NOT NULL,
    IdCategoria INT NOT NULL,
    Descripcion VARCHAR(500) NULL,
    Costo       DECIMAL(12,2) NOT NULL,
    PrecioVenta DECIMAL(12,2) NOT NULL,
    Estado      VARCHAR(10) NOT NULL
        CONSTRAINT DF_PRODUCTOS_Estado DEFAULT 'Activo',

    CONSTRAINT PK_PRODUCTOS PRIMARY KEY (IdProducto), 
    CONSTRAINT FK_PRODUCTOS_MARCAS
        FOREIGN KEY (IdMarca) REFERENCES dbo.MARCAS(IdMarca), ---Id Marca se conecta con el id marca de marcas
    CONSTRAINT FK_PRODUCTOS_CATEGORIAS
        FOREIGN KEY (IdCategoria) REFERENCES dbo.CATEGORIAS(IdCategoria), ---Id Categoria se conecta con el id categoria de categorias
    CONSTRAINT CK_PRODUCTOS_Costo CHECK (Costo >= 0),  --Nada de costos menores a 0 o iguales a cerca -- regalado nada 
    CONSTRAINT CK_PRODUCTOS_PrecioVenta CHECK (PrecioVenta > 0), --Tampoco se regala nada 
    CONSTRAINT CK_PRODUCTOS_Estado CHECK (Estado IN ('Activo', 'Inactivo')) --Esta es muy usual el estado solo puede estar activo o inactivo
);
GO

--Crear Producto

GO

CREATE OR ALTER PROCEDURE dbo.usp_Producto_Crear
    @Nombre      VARCHAR(150),
    @IdMarca     INT,
    @IdCategoria INT,
    @Descripcion VARCHAR(500) = NULL,
    @Costo       DECIMAL(12,2),
    @PrecioVenta DECIMAL(12,2),
    @IdProducto  INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @Nombre = LTRIM(RTRIM(@Nombre));
    IF @Nombre IS NULL OR @Nombre = ''
        THROW 50001, 'El nombre del producto es obligatorio.', 1;
    IF @Costo IS NULL OR @Costo < 0
        THROW 50001, 'El costo debe ser mayor o igual a cero.', 1;
    IF @PrecioVenta IS NULL OR @PrecioVenta <= 0
        THROW 50001, 'El precio de venta debe ser mayor que cero.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.MARCAS WHERE IdMarca = @IdMarca AND Estado = 'Activo')
        THROW 50002, 'La marca no existe o esta inactiva.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.CATEGORIAS WHERE IdCategoria = @IdCategoria AND Estado = 'Activo')
        THROW 50002, 'La categoria no existe o esta inactiva.', 1;

    INSERT INTO dbo.PRODUCTOS (Nombre, IdMarca, IdCategoria, Descripcion, Costo, PrecioVenta)
    VALUES (@Nombre, @IdMarca, @IdCategoria, @Descripcion, @Costo, @PrecioVenta);
    SET @IdProducto = SCOPE_IDENTITY();
END;
GO

--Actualizar Producto

CREATE OR ALTER PROCEDURE dbo.usp_Producto_Actualizar
    @IdProducto  INT,
    @Nombre      VARCHAR(150),
    @IdMarca     INT,
    @IdCategoria INT,
    @Descripcion VARCHAR(500) = NULL,
    @Costo       DECIMAL(12,2),
    @PrecioVenta DECIMAL(12,2)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @Nombre = LTRIM(RTRIM(@Nombre));
    IF @Nombre IS NULL OR @Nombre = ''
        THROW 50001, 'El nombre del producto es obligatorio.', 1;
    IF @Costo IS NULL OR @Costo < 0
        THROW 50001, 'El costo debe ser mayor o igual a cero.', 1;
    IF @PrecioVenta IS NULL OR @PrecioVenta <= 0
        THROW 50001, 'El precio de venta debe ser mayor que cero.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.PRODUCTOS WHERE IdProducto = @IdProducto)
        THROW 50002, 'El producto no existe.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.MARCAS WHERE IdMarca = @IdMarca AND Estado = 'Activo')
        THROW 50002, 'La marca no existe o esta inactiva.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.CATEGORIAS WHERE IdCategoria = @IdCategoria AND Estado = 'Activo')
        THROW 50002, 'La categoria no existe o esta inactiva.', 1;

    UPDATE dbo.PRODUCTOS
    SET Nombre = @Nombre, IdMarca = @IdMarca, IdCategoria = @IdCategoria,
        Descripcion = @Descripcion, Costo = @Costo, PrecioVenta = @PrecioVenta
    WHERE IdProducto = @IdProducto;
END;
GO

--Cambiar estado de producto

CREATE OR ALTER PROCEDURE dbo.usp_Producto_CambiarEstado
    @IdProducto INT,
    @Estado     VARCHAR(10)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @Estado IS NULL OR @Estado NOT IN ('Activo', 'Inactivo')
        THROW 50001, 'El estado debe ser Activo o Inactivo.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.PRODUCTOS WHERE IdProducto = @IdProducto)
        THROW 50002, 'El producto no existe.', 1;
    IF @Estado = 'Activo'
       AND EXISTS (SELECT 1
                   FROM dbo.PRODUCTOS AS p
                   INNER JOIN dbo.MARCAS AS m ON m.IdMarca = p.IdMarca
                   INNER JOIN dbo.CATEGORIAS AS c ON c.IdCategoria = p.IdCategoria
                   WHERE p.IdProducto = @IdProducto
                     AND (m.Estado = 'Inactivo' OR c.Estado = 'Inactivo'))
        THROW 50004, 'No se puede activar el producto: su marca o categoria esta inactiva.', 1;

    UPDATE dbo.PRODUCTOS SET Estado = @Estado WHERE IdProducto = @IdProducto;
END;
GO

-- Detalle del catalogo: 3 resultados
--   1) datos del producto, calificacion y numero de resenas
--   2) variantes (SKU) con stock y disponibilidad
--   3) oferta vigente que aplica (0 o 1 fila)

CREATE OR ALTER PROCEDURE dbo.usp_Producto_Obtener
    @IdProducto INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.PRODUCTOS WHERE IdProducto = @IdProducto)
        THROW 50002, 'El producto no existe.', 1;

    SELECT p.IdProducto, p.Nombre, p.Descripcion,
           m.IdMarca, m.NombreMarca, c.IdCategoria, c.NombreCategoria,
           p.PrecioVenta, p.Costo, p.Estado,
           CAST(r.Promedio AS DECIMAL(3,2)) AS CalificacionPromedio,
           ISNULL(r.Cantidad, 0)            AS NumResenas
    FROM dbo.PRODUCTOS AS p
    INNER JOIN dbo.MARCAS AS m ON m.IdMarca = p.IdMarca
    INNER JOIN dbo.CATEGORIAS AS c ON c.IdCategoria = p.IdCategoria
    LEFT JOIN (SELECT IdProducto,
                      AVG(CAST(Calificacion AS DECIMAL(5,2))) AS Promedio,
                      COUNT(*) AS Cantidad
               FROM dbo.RESENAS
               GROUP BY IdProducto) AS r ON r.IdProducto = p.IdProducto
    WHERE p.IdProducto = @IdProducto;

    SELECT s.IdVariante, s.SKU, s.Talla, s.Color, s.EstadoVariante,
           s.StockActual,
           CAST(CASE WHEN s.EstadoVariante = 'Activo' AND s.StockActual > 0
                     THEN 1 ELSE 0 END AS BIT) AS Disponible
    FROM dbo.vw_StockPorVariante AS s
    WHERE s.IdProducto = @IdProducto
    ORDER BY s.Talla, s.Color;

    SELECT o.IdProductoPromocion, o.NombrePromocion, o.TipoDescuento,
           o.ValorDescuento, o.FechaFin, o.PrecioVenta,
           o.DescuentoUnitario, o.PrecioFinal
    FROM dbo.fn_MejorPromocion(@IdProducto) AS o;
END;
GO

-- Busqueda del catalogo con filtros. El filtro de precio usa el precio
-- de lista. @Estado = NULL devuelve todos los estados.

CREATE OR ALTER PROCEDURE dbo.usp_Producto_Buscar
    @Texto         VARCHAR(150)  = NULL,
    @IdMarca       INT           = NULL,
    @IdCategoria   INT           = NULL,
    @PrecioMin     DECIMAL(12,2) = NULL,
    @PrecioMax     DECIMAL(12,2) = NULL,
    @Estado        VARCHAR(10)   = 'Activo',
    @SoloConStock  BIT           = 0
AS
BEGIN
    SET NOCOUNT ON;

    IF @PrecioMin IS NOT NULL AND @PrecioMax IS NOT NULL AND @PrecioMin > @PrecioMax
        THROW 50001, 'El precio minimo no puede ser mayor que el maximo.', 1;

    SELECT p.IdProducto, p.Nombre,
           m.IdMarca, m.NombreMarca,
           c.IdCategoria, c.NombreCategoria,
           p.PrecioVenta,
           ISNULL(o.PrecioFinal, p.PrecioVenta) AS PrecioFinal,
           o.NombrePromocion,
           ISNULL(s.StockDisponible, 0)         AS StockDisponible,
           CAST(r.Promedio AS DECIMAL(3,2))     AS CalificacionPromedio,
           ISNULL(r.Cantidad, 0)                AS NumResenas,
           p.Estado
    FROM dbo.PRODUCTOS AS p
    INNER JOIN dbo.MARCAS AS m ON m.IdMarca = p.IdMarca
    INNER JOIN dbo.CATEGORIAS AS c ON c.IdCategoria = p.IdCategoria
    OUTER APPLY dbo.fn_MejorPromocion(p.IdProducto) AS o
    LEFT JOIN (SELECT IdProducto, SUM(StockActual) AS StockDisponible
               FROM dbo.vw_StockPorVariante
               WHERE EstadoVariante = 'Activo'
               GROUP BY IdProducto) AS s ON s.IdProducto = p.IdProducto
    LEFT JOIN (SELECT IdProducto,
                      AVG(CAST(Calificacion AS DECIMAL(5,2))) AS Promedio,
                      COUNT(*) AS Cantidad
               FROM dbo.RESENAS
               GROUP BY IdProducto) AS r ON r.IdProducto = p.IdProducto
    WHERE (@Texto       IS NULL OR p.Nombre LIKE '%' + @Texto + '%')
      AND (@IdMarca     IS NULL OR p.IdMarca = @IdMarca)
      AND (@IdCategoria IS NULL OR p.IdCategoria = @IdCategoria)
      AND (@PrecioMin   IS NULL OR p.PrecioVenta >= @PrecioMin)
      AND (@PrecioMax   IS NULL OR p.PrecioVenta <= @PrecioMax)
      AND (@Estado      IS NULL OR p.Estado = @Estado)
      AND (@SoloConStock = 0 OR ISNULL(s.StockDisponible, 0) > 0)
    ORDER BY p.Nombre;
END;
GO

---------------------------------------------------
---TABLA TRANSACCIONAL DE MOVIMIENTOS INVENTARIO---
----------------------------------------------------


--Movimientos inventario Create Table

CREATE TABLE dbo.MOVIMIENTOS_INVENTARIO
(
    IdMovimiento INT IDENTITY(1,1) NOT NULL,
    IdVariante   INT NOT NULL,
    IdUsuario    INT NOT NULL,     -- responsable
    IdProveedor  INT NULL,
    IdPedido     INT NULL,         -- pedido que origina la salida/cancelacion

    TipoMovimiento  VARCHAR(25) NOT NULL,
    Cantidad        INT NOT NULL,  -- con signo: salidas negativas
    Motivo          VARCHAR(300) NOT NULL,
    FechaMovimiento DATETIME2 NOT NULL
        CONSTRAINT DF_MOVIMIENTOS_INVENTARIO_Fecha DEFAULT SYSDATETIME(),

    CONSTRAINT PK_MOVIMIENTOS_INVENTARIO PRIMARY KEY (IdMovimiento),
    CONSTRAINT FK_MOVIMIENTOS_INVENTARIO_VARIANTES
        FOREIGN KEY (IdVariante) REFERENCES dbo.VARIANTES_PRODUCTO(IdVariante),
    CONSTRAINT FK_MOVIMIENTOS_INVENTARIO_USUARIOS
        FOREIGN KEY (IdUsuario) REFERENCES dbo.USUARIOS(IdUsuario),
    CONSTRAINT FK_MOVIMIENTOS_INVENTARIO_PROVEEDORES
        FOREIGN KEY (IdProveedor) REFERENCES dbo.PROVEEDORES(IdProveedor),
    CONSTRAINT FK_MOVIMIENTOS_INVENTARIO_PEDIDOS
        FOREIGN KEY (IdPedido) REFERENCES dbo.PEDIDOS(IdPedido),
    CONSTRAINT CK_MOVIMIENTOS_INVENTARIO_Tipo
        CHECK (TipoMovimiento IN ('Entrada', 'Salida', 'Ajuste',
                                  'Devolucion', 'Cancelacion')),
    CONSTRAINT CK_MOVIMIENTOS_INVENTARIO_Cantidad
        CHECK (
            (TipoMovimiento = 'Entrada' AND Cantidad > 0)
            OR (TipoMovimiento = 'Salida' AND Cantidad < 0)
            OR (TipoMovimiento = 'Ajuste' AND Cantidad <> 0)
            OR (TipoMovimiento IN ('Devolucion', 'Cancelacion')
                AND Cantidad > 0)
        ),
    -- Una cancelacion siempre pertenece a un pedido
    CONSTRAINT CK_MOVIMIENTOS_INVENTARIO_PedidoCancelacion
        CHECK (TipoMovimiento <> 'Cancelacion' OR IdPedido IS NOT NULL)
);
GO

-- El stock de un pedido cancelado se reintegra una sola vez por SKU
CREATE UNIQUE INDEX UX_MOVIMIENTOS_INVENTARIO_Cancelacion
    ON dbo.MOVIMIENTOS_INVENTARIO (IdPedido, IdVariante)
    WHERE TipoMovimiento = 'Cancelacion';
GO

-----DDL

CREATE OR ALTER PROCEDURE dbo.usp_Inventario_RegistrarMovimiento
    @IdVariante     INT,
    @TipoMovimiento VARCHAR(25),
    @Cantidad       INT,
    @Motivo         VARCHAR(300),
    @IdUsuario      INT,
    @IdProveedor    INT = NULL,
    @IdMovimiento   INT OUTPUT,
    @FechaMovimiento DATETIME2 = NULL   -- la app lo omite; la carga historica (05) lo informa
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Delta INT;

    SET @Motivo = LTRIM(RTRIM(@Motivo));
    IF @TipoMovimiento IS NULL OR @TipoMovimiento NOT IN ('Entrada', 'Salida', 'Ajuste')
        THROW 50001, 'El tipo de movimiento debe ser Entrada, Salida o Ajuste.', 1;
    IF @Cantidad IS NULL OR @Cantidad = 0
        THROW 50001, 'La cantidad debe ser distinta de cero.', 1;
    IF @TipoMovimiento IN ('Entrada', 'Salida') AND @Cantidad < 0
        THROW 50001, 'En Entrada y Salida la cantidad se indica en positivo.', 1;
    IF @Motivo IS NULL OR @Motivo = ''
        THROW 50001, 'El motivo del movimiento es obligatorio.', 1;
    IF @FechaMovimiento IS NOT NULL AND @FechaMovimiento > SYSDATETIME()
        THROW 50001, 'La fecha del movimiento no puede ser futura.', 1;
    IF @IdProveedor IS NOT NULL AND @TipoMovimiento <> 'Entrada'
        THROW 50001, 'Solo las entradas pueden indicar proveedor.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.USUARIOS WHERE IdUsuario = @IdUsuario AND Estado = 'Activo')
        THROW 50002, 'El usuario responsable no existe o esta inactivo.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.VARIANTES_PRODUCTO WHERE IdVariante = @IdVariante AND Estado = 'Activo')
        THROW 50002, 'La variante no existe o esta inactiva.', 1;
    IF @IdProveedor IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM dbo.PROVEEDORES WHERE IdProveedor = @IdProveedor AND Estado = 'Activo')
        THROW 50002, 'El proveedor no existe o esta inactivo.', 1;

    SET @Delta = CASE @TipoMovimiento
                    WHEN 'Salida' THEN -@Cantidad
                    ELSE @Cantidad
                 END;

    BEGIN TRY
        BEGIN TRANSACTION;

        UPDATE dbo.INVENTARIO
        SET StockActual = StockActual + @Delta
        WHERE IdVariante = @IdVariante
          AND StockActual + @Delta >= 0;

        IF @@ROWCOUNT = 0
            THROW 50004, 'Stock insuficiente: el movimiento dejaria el saldo en negativo.', 1;

        INSERT INTO dbo.MOVIMIENTOS_INVENTARIO
            (IdVariante, IdUsuario, IdProveedor, TipoMovimiento, Cantidad, Motivo, FechaMovimiento)
        VALUES
            (@IdVariante, @IdUsuario, @IdProveedor, @TipoMovimiento, @Delta, @Motivo,
             ISNULL(@FechaMovimiento, SYSDATETIME()));
        SET @IdMovimiento = SCOPE_IDENTITY();

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO


---Revisar Stock Minimo

-- Stock bajo el minimo (StockActual < StockMinimo), de variantes y
-- productos activos, con faltante y costo estimado de reposicion.
CREATE OR ALTER PROCEDURE dbo.usp_Inventario_StockBajoMinimo
    @IdCategoria INT = NULL,
    @IdMarca     INT = NULL
AS
BEGIN
    SET NOCOUNT ON;

    SELECT s.IdVariante, s.SKU, s.NombreProducto, s.NombreMarca, s.NombreCategoria,
           s.Talla, s.Color, s.StockActual, s.StockMinimo,
           s.UnidadesFaltantes, s.CostoVigente, s.CostoReposicion
    FROM dbo.vw_StockPorVariante AS s
    WHERE s.BajoMinimo = 1
      AND s.EstadoVariante = 'Activo'
      AND s.EstadoProducto = 'Activo'
      AND (@IdCategoria IS NULL OR s.IdCategoria = @IdCategoria)
      AND (@IdMarca     IS NULL OR s.IdMarca = @IdMarca)
    ORDER BY s.UnidadesFaltantes DESC, s.SKU;
END;
GO

--Movimientos de inventario

CREATE OR ALTER PROCEDURE dbo.usp_Inventario_Movimientos
    @IdVariante     INT         = NULL,
    @Desde          DATE        = NULL,
    @Hasta          DATE        = NULL,
    @TipoMovimiento VARCHAR(25) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    IF @Desde IS NOT NULL AND @Hasta IS NOT NULL AND @Desde > @Hasta
        THROW 50001, 'La fecha inicial no puede ser posterior a la final.', 1;

    SELECT mi.IdMovimiento, mi.FechaMovimiento, v.SKU, mi.TipoMovimiento,
           mi.Cantidad, mi.Motivo, u.NombreCompleto AS Responsable,
           mi.IdPedido, pv.NombreProveedor
    FROM dbo.MOVIMIENTOS_INVENTARIO AS mi
    INNER JOIN dbo.VARIANTES_PRODUCTO AS v ON v.IdVariante = mi.IdVariante
    INNER JOIN dbo.USUARIOS AS u ON u.IdUsuario = mi.IdUsuario
    LEFT JOIN dbo.PROVEEDORES AS pv ON pv.IdProveedor = mi.IdProveedor
    WHERE (@IdVariante     IS NULL OR mi.IdVariante = @IdVariante)
      AND (@Desde          IS NULL OR mi.FechaMovimiento >= @Desde)
      AND (@Hasta          IS NULL OR mi.FechaMovimiento < DATEADD(DAY, 1, CAST(@Hasta AS DATETIME2)))
      AND (@TipoMovimiento IS NULL OR mi.TipoMovimiento = @TipoMovimiento)
    ORDER BY mi.FechaMovimiento DESC, mi.IdMovimiento DESC;
END;
GO


-- INSERT DUPLICADO

---VER LOS VALORES DE LA TABLA

select * from variantes_producto


--- TRATAR DE INSERTAR EL PRIMER SKU DE NUEVO

EXEC dbo.usp_Variante_Crear
    @IdProducto = 1,
    @SKU = 'CAM01-AZU-L',
    @Talla = 'L',
    @Color = 'Azul',
    @StockMinimo = 5,
    @IdVariante = 1 ;

---  VERIFICAR QUE NO SE CREO

select * from variantes_producto



------------------------------------------------------------------------------------------------
/*5- Mostrar los cuatro índices no agrupados y la evidencia de utilidad; 
elegir uno y explicar su consulta/plan o lecturas. Mostrar permisos mínimos.*/
------------------------------------------------------------------------------------------------

-- IX1: ventas por rango de fecha y estado.
--      Consultas: R3, R4, R9, R10, A1, A2 (filtran pedidos por fecha y
--      estado) y el listado de pedidos. INCLUDE evita volver a la tabla.

CREATE NONCLUSTERED INDEX IX_PEDIDOS_Fecha
    ON dbo.PEDIDOS (FechaPedido)
    INCLUDE (EstadoPedido, IdCliente, Total);
GO

-- IX2: pedidos por cliente y fecha.
--      Consultas: R1, R8, A3 (perfil a fecha de corte), historial por cliente.

CREATE NONCLUSTERED INDEX IX_PEDIDOS_Cliente_Fecha
    ON dbo.PEDIDOS (IdCliente, FechaPedido DESC)
    INCLUDE (EstadoPedido, Total);
GO

-- IX3: lineas por variante (SKU).
--      Consultas: R5, R7, R2, R3 y A1/A4 al agrupar por producto, marca o
--      categoria. Cubre las columnas monetarias de la linea.
CREATE NONCLUSTERED INDEX IX_DETALLE_PEDIDO_Variante
    ON dbo.DETALLE_PEDIDO (IdVariante)
    INCLUDE (IdPedido, Cantidad, PrecioUnitario, CostoUnitario,
             DescuentoUnitario, SubtotalLinea);
GO

-- IX4: busqueda del catalogo por categoria y marca, con precio y estado.
--      Consultas: SP de busqueda con filtros de la pantalla de catalogo.
CREATE NONCLUSTERED INDEX IX_PRODUCTOS_Categoria_Marca
    ON dbo.PRODUCTOS (IdCategoria, IdMarca, PrecioVenta)
    INCLUDE (Nombre, Estado);
GO


----ESTOS SERIAN LOS PERMISOS MINIMOS PARA UN SELECT Y USAR LOS INDICES

GRANT SELECT ON dbo.PEDIDOS TO Usuario;
GRANT SELECT ON dbo.DETALLE_PEDIDO TO Usuario;
GRANT SELECT ON dbo.PRODUCTOS TO Usuario;

------------------------------------------------------------------------------------------------------------
/*
 6 - Elegir una de marcas, categorías, productos o clientes; ejecutar alta, 
lectura filtrada, edición y baja. Mostrar inventario de los demás CRUD, SP de catálogo y dos retornos de ID.
*/
-------------------------------------------------------------------------------------------------------------
------------
--- Marca---
------------
DECLARE @NuevaMarca INT;

--- CREAR MARCA DE TESTEO (Creacion)

EXEC dbo.usp_Marca_Crear
	@NombreMarca = 'Testeo',
	@IdMarca = @nuevamarca output;

-- INACTIVAR LA MARCA (Baja)

EXEC dbo.usp_Marca_CambiarEstado
    @IdMarca = 11,
    @Estado = 'Inactivo';

-- ACTIVAR LA MARCA (Alta)

EXEC dbo.usp_Marca_CambiarEstado
    @IdMarca = 11,
    @Estado = 'Activo';

--LECTURA FILTRADA

EXEC dbo.usp_Marca_Obtener @IdMarca = 11

--Edicion

EXEC dbo.usp_Marca_Actualizar
	@NombreMarca = 'Falacia',
	@IdMarca = 11;

EXEC dbo.usp_Marca_Obtener @IdMarca = 11


-----------------
--- Categoria ---
-----------------

DECLARE @NuevaCategoria INT;

--- CREAR CATEGORIA DE TESTEO (Creacion)

Exec dbo.usp_Categoria_Crear
    @NombreCategoria = 'Test',
    @IdCategoria  = @NuevaCategoria OUTPUT;

EXEC dbo.usp_Categoria_Obtener @IdCategoria = 11

-- INACTIVAR LA CATEGORIA (Baja)

EXEC dbo.usp_Categoria_CambiarEstado
    @IdCategoria = 11,
    @Estado = 'Inactivo';

EXEC dbo.usp_Categoria_Obtener @IdCategoria = 11

-- ACTIVAR LA categoria (Alta)

EXEC dbo.usp_Categoria_CambiarEstado
    @IdCategoria = 11,
    @Estado = 'Activo';

--LECTURA FILTRADA

EXEC dbo.usp_Categoria_Obtener @IdCategoria = 11

--Edicion

EXEC dbo.usp_Categoria_Actualizar
	@NombreCategoria = 'Falacia',
	@IdCategoria = 11;

EXEC dbo.usp_Categoria_Obtener @IdCategoria = 11

-----------------
--- Productos ---
-----------------

--NUEVO PRODUCTO

DECLARE @NuevoProducto INT;

EXEC dbo.usp_Producto_Crear
    @Nombre = 'Camiseta Deportiva',
    @IdMarca = 1,
    @IdCategoria = 1,
    @Descripcion = 'Camiseta deportiva azul',
    @Costo = 5000,
    @PrecioVenta = 8500,
    @IdProducto = @NuevoProducto OUTPUT;


EXEC dbo.usp_Producto_Obtener @IdProducto = 51

--BAJA

EXEC dbo.usp_Producto_CambiarEstado
    @IdProducto = 51,
    @Estado = 'Inactivo';

EXEC dbo.usp_Producto_Obtener @IdProducto = 51

-- ALTA

EXEC dbo.usp_Producto_CambiarEstado
    @IdProducto = 51,
    @Estado = 'Activo';

EXEC dbo.usp_Producto_Obtener @IdProducto = 51

-- LECTURA  -- filtra solo activos

exec dbo.usp_Producto_Buscar @Texto  = 'B'

-- EDICION

exec dbo.usp_Producto_Actualizar
    @Nombre = 'Camiseta Mal Hecha',
    @IdMarca = 1,
    @IdCategoria = 1,
    @Descripcion = 'Camiseta deportiva azul',
    @Costo = 5000,
    @PrecioVenta = 8500,
    @IdProducto = 51;

EXEC dbo.usp_Producto_Obtener @IdProducto = 51

-----------------
--- Clientes ----
-----------------

--crear cliente

DECLARE @NuevoIdCliente INT;

EXEC dbo.usp_Cliente_Crear
    @Identificacion = '12345678',
    @NombreCompleto = 'Juan Pérez',
    @Correo = 'juan.perez@correo.com',
    @Telefono = '5551234567',
    @IdCliente = @NuevoIdCliente OUTPUT;

EXEC dbo.usp_Cliente_Obtener @IdCliente = 21

--Baja

EXEC dbo.usp_Cliente_CambiarEstado
    @IdCliente = 21,
    @Estado = 'Inactivo';

EXEC dbo.usp_Cliente_Obtener @IdCliente = 21

--Alta

EXEC dbo.usp_Cliente_CambiarEstado
    @IdCliente = 21,
    @Estado = 'Activo';

EXEC dbo.usp_Cliente_Obtener @IdCliente = 21

--Lectura

exec dbo.usp_Cliente_Buscar @texto = 'i'

--Modificar

EXEC dbo.usp_Cliente_Actualizar
    @IdCliente = 21,
    @Identificacion = '987655521',
    @NombreCompleto = 'Emmanuel Ramírez Campos',
    @Correo = 'emmita@empresa.com',
    @Telefono = '8112345678';

EXEC dbo.usp_Cliente_Obtener @IdCliente = 21

SELECT * from auditoria_cambios

----CATALOGO

exec dbo.usp_Producto_Buscar 

--RETORNOS DE ID

exec dbo.usp_Producto_Buscar  @Texto  = 'BOLSO'

exec dbo.usp_Producto_Buscar  @Texto  = 'PANTA'

EXEC dbo.usp_Producto_Obtener @IdProducto = 48

EXEC dbo.usp_Producto_Obtener @IdProducto = 49

-------------------------------------------------------------------------------------------------------
/*7 Ejecutar bloque preparado de agregar, cambiar y retirar línea; incluir promoción vigente y vencida. 
	Pedir explicación de descuentos acumulables. */
-------------------------------------------------------------------------------------------------------

--- PROMOCIONES VIGENTES

SELECT *
FROM dbo.vw_PromocionesVigentes;


--- PROMOCIONES VENCIDAS

SELECT *
FROM dbo.PROMOCIONES
WHERE FechaFin < CAST(GETDATE() AS DATE);

---  PROMOCIONES FUTURAS

SELECT *
FROM dbo.PROMOCIONES
WHERE FechaInicio > CAST(GETDATE() AS DATE);

--- LOS DESCUENTOS NO SON ACUMULABLES

SELECT *
FROM dbo.PRODUCTOS
WHERE Nombre = 'Camiseta Basica Algodon';

SELECT *
FROM dbo.vw_PromocionesVigentes
WHERE IdProducto = 1 ;

SELECT *
FROM dbo.fn_MejorPromocion(1);


--- JUGAR CON EL CARRITO-----

--- AGREGAR LINEA AL CARRITO

DECLARE @IdCarrito INT;

EXEC dbo.usp_Carrito_AgregarLinea
    @IdCliente = 1,
    @IdVariante = 1,
    @Cantidad = 2,
    @IdCarrito = @IdCarrito OUTPUT;


-- CONSULTAR CARRITO

EXEC dbo.usp_Carrito_Obtener
    @IdCliente = 1;


-- MODIFICAR CANTIDAD

EXEC dbo.usp_Carrito_ModificarLinea
    @IdCliente = 1,
    @IdVariante = 1,
    @Cantidad = 5;

EXEC dbo.usp_Carrito_Obtener
    @IdCliente = 1;

-- RETIRAR LINEA

EXEC dbo.usp_Carrito_RetirarLinea
    @IdCliente = 1,
    @IdVariante = 1;

EXEC dbo.usp_Carrito_Obtener
    @IdCliente = 1;

---PROMOCION VIGENTE

DECLARE @IdCarrito INT;

EXEC dbo.usp_Carrito_AgregarLinea
    @IdCliente = 1,
    @IdVariante = 1,
    @Cantidad = 2,
    @IdCarrito = @IdCarrito OUTPUT;

EXEC dbo.usp_Carrito_Obtener
    @IdCliente = 1;

-----------------------------------------------------------
/*8 - Ejecutar un movimiento y una reseña inválida o 
duplicada; 
mostrar SP de entradas/salidas/ajustes, stock bajo mínimo 
y regla de reseñas.*/
------------------------------------------------------------

---- ENTRADA

DECLARE @IdMovimiento INT;

EXEC dbo.usp_Inventario_RegistrarMovimiento
    @IdVariante = 1,
    @TipoMovimiento = 'Entrada',
    @Cantidad = 10,
    @Motivo = 'Compra a proveedor',
    @IdUsuario = 1,
    @IdProveedor = NULL,
    @IdMovimiento = @IdMovimiento OUTPUT;

SELECT @IdMovimiento AS IdMovimientoGenerado;


--- SALIDA

DECLARE @IdMovimiento INT;

EXEC dbo.usp_Inventario_RegistrarMovimiento
    @IdVariante = 1,
    @TipoMovimiento = 'Salida',
    @Cantidad = 2,
    @Motivo = 'Venta mostrador',
    @IdUsuario = 1,
    @IdMovimiento = @IdMovimiento OUTPUT;

SELECT @IdMovimiento AS IdMovimientoGenerado;


--- STOCK INSUFUCIENTE

DECLARE @IdMovimiento INT;

EXEC dbo.usp_Inventario_RegistrarMovimiento
    @IdVariante = 1,
    @TipoMovimiento = 'Salida',
    @Cantidad = 999999,
    @Motivo = 'Prueba de error',
    @IdUsuario = 1,
    @IdMovimiento = @IdMovimiento OUTPUT;

--- HISTORIAL DE MOVIMIENTOS

EXEC dbo.usp_Inventario_Movimientos;


---- VER STOCK BAJO

EXEC dbo.usp_Inventario_StockBajoMinimo;

--- SP DE INVENTARIO

SELECT name
FROM sys.procedures
WHERE name LIKE '%Inventario%'
ORDER BY name;


----- REGLA DE RESENAS

----INVALIDA

DECLARE @IdResena INT;

EXEC dbo.usp_Resena_Crear
    @IdCliente = 1,
    @IdProducto = 1,
    @Calificacion = 6,
    @Comentario = 'Prueba de calificacion invalida',
    @IdResena = @IdResena OUTPUT;


--- VALIDA --- SI LA EJECUTA DOS VECES ES DUPLICADA

DECLARE @IdResena INT;

EXEC dbo.usp_Resena_Crear
    @IdCliente = 1,
    @IdProducto = 1,
    @Calificacion = 5,
    @Comentario = 'Excelente producto',
    @IdResena = @IdResena OUTPUT;

SELECT @IdResena AS IdResenaGenerada;

-----------------------------------------------------
/*9 - Con carrito de dos SKU disponibles, 
ejecutar compra.
Mostrar saldos antes/después, pedido, líneas, pago y 
movimientos; revisar validación de dirección y pago y 
bloque transaccional.*/
------------------------------------------------------

-- Saldos antes de la compra

SELECT
    vp.IdVariante,
    vp.SKU,
    i.StockActual
FROM dbo.VARIANTES_PRODUCTO vp
INNER JOIN dbo.INVENTARIO i
    ON vp.IdVariante = i.IdVariante
WHERE vp.IdVariante IN (1,2);


--- agregar dos sku al carrito

DECLARE @IdCarrito INT;

EXEC dbo.usp_Carrito_AgregarLinea
    @IdCliente = 1,
    @IdVariante = 1,
    @Cantidad = 2,
    @IdCarrito = @IdCarrito OUTPUT;

EXEC dbo.usp_Carrito_AgregarLinea
    @IdCliente = 1,
    @IdVariante = 2,
    @Cantidad = 1,
    @IdCarrito = @IdCarrito OUTPUT;

SELECT @IdCarrito AS IdCarrito;


--- carrito antes de comprar

EXEC dbo.usp_Carrito_Obtener
    @IdCliente = 1;

--- ejecutar compra

DECLARE @IdPedido INT;

EXEC dbo.usp_Pedido_Comprar
    @IdCliente = 1,
    @IdDireccion = 1,
    @IdMetodoPago = 1,
    @IdUsuario = 1,
    @IdPedido = @IdPedido OUTPUT;

SELECT @IdPedido AS PedidoGenerado;

--- inventario despues

SELECT
    vp.IdVariante,
    vp.SKU,
    i.StockActual
FROM dbo.VARIANTES_PRODUCTO vp
INNER JOIN dbo.INVENTARIO i
    ON i.IdVariante = vp.IdVariante
WHERE vp.IdVariante IN (1,2);

--- movimientos inventario


EXEC dbo.usp_Inventario_Movimientos;

---- Para las validaciones de metodo de pago y de direccion ver sp 

-------------------------------------------------------------------------
/*10 -Ejecutar casos preparados: un SKU sin stock y pedido de dos SKU con uno 
agotado. Comparar conteos de pedido, líneas, pago, movimientos y saldos 
antes/después.*/
---------------------------------------------------------------------------

--- SKU SIN STOCK

-----ver variantes sin stock

SELECT
    vp.IdVariante,
    vp.SKU,
    i.StockActual
FROM dbo.VARIANTES_PRODUCTO vp
INNER JOIN dbo.INVENTARIO i
    ON i.IdVariante = vp.IdVariante
WHERE i.StockActual = 0;

---- conteos antes

SELECT 'PedidosAntes' AS Tabla, COUNT(*) AS Total FROM dbo.PEDIDOS
UNION ALL
SELECT 'LineasAntes' AS Tabla, COUNT(*) AS Total FROM dbo.DETALLE_PEDIDO
UNION ALL
SELECT 'PagosAntes' AS Tabla, COUNT(*) AS Total FROM dbo.PAGOS
UNION ALL
SELECT 'MovimientosAntes' AS Tabla, COUNT(*) AS Total FROM dbo.MOVIMIENTOS_INVENTARIO;

--- sku agotado error de stock insuficiente

DECLARE @IdCarrito INT;

EXEC dbo.usp_Carrito_AgregarLinea
    @IdCliente = 1,
    @IdVariante = 59,
    @Cantidad = 1,
    @IdCarrito = @IdCarrito OUTPUT;

SELECT 'ConteoDespues' AS Tabla, COUNT(*) AS Total FROM dbo.PEDIDOS
UNION ALL
SELECT 'Contedodespues' AS Tabla, COUNT(*) AS Total FROM dbo.DETALLE_PEDIDO
UNION ALL
SELECT 'conteodespues' AS Tabla, COUNT(*) AS Total FROM dbo.PAGOS
UNION ALL
SELECT 'movimientosdespues' AS Tabla, COUNT(*) AS Total FROM dbo.MOVIMIENTOS_INVENTARIO;


-- UNO Y UNO --- SKU SIN STOCK Y CON STOCK

---------------------------------------------------------------------
---- SI PASA LA VARIANTE CON STOCK, NO PASA LA VARIANTE SIN STOCK----
--- A MI ME SIRVE QUE MUE COMPREN OCUPO LA PLATA --------------------
---------------------------------------------------------------------

DECLARE @IdCarrito INT

EXEC dbo.usp_Carrito_AgregarLinea
    @IdCliente = 1,
    @IdVariante = 1,
    @Cantidad = 1,
    @IdCarrito = @IdCarrito OUTPUT;

go

DECLARE @IdCarrito INT

EXEC dbo.usp_Carrito_AgregarLinea
    @IdCliente = 1,
    @IdVariante = 59,
    @Cantidad = 1,
    @IdCarrito = @IdCarrito OUTPUT;

--MOSTRAR CARRITO

EXEC dbo.usp_Carrito_Obtener
    @IdCliente = 1;

---EJECUTAR COMPRA

DECLARE @IdPedido INT;

EXEC dbo.usp_Pedido_Comprar
    @IdCliente = 1,
    @IdDireccion = 1,
    @IdMetodoPago = 1,
    @IdUsuario = 1,
    @IdPedido = @IdPedido OUTPUT;

SELECT 'ConteoDespues' AS Tabla, COUNT(*) AS Total FROM dbo.PEDIDOS
UNION ALL
SELECT 'Contedodespues' AS Tabla, COUNT(*) AS Total FROM dbo.DETALLE_PEDIDO
UNION ALL
SELECT 'conteodespues' AS Tabla, COUNT(*) AS Total FROM dbo.PAGOS
UNION ALL
SELECT 'movimientosdespues' AS Tabla, COUNT(*) AS Total FROM dbo.MOVIMIENTOS_INVENTARIO;


--------------------------------------------------------------------------------------
/*11 -Usar pedido previo al envío. Ejecutar una transición inválida, cancelar, repetir 
cancelación y consultar historial. Mostrar código transaccional de cancelación.*/
--------------------------------------------------------------------------------------

--- ESTADO INICIAL

EXEC dbo.usp_Pedido_Obtener
    @IdPedido = 35;

---- NO SE PUEDE PASAR DE CONFIRMADO A ENTREGADO DESDE CONFRIMADO

EXEC dbo.usp_Pedido_CambiarEstado
    @IdPedido = 35,
    @NuevoEstado = 'Entregado',
    @IdUsuario = 1,
    @Observacion = 'Prueba transicion invalida';

--- CANCELAR EL PEDIDO

EXEC dbo.usp_Pedido_Cancelar
    @IdPedido = 35,
    @IdUsuario = 1,
    @Motivo = 'Prueba de cancelacion';

EXEC dbo.usp_Pedido_Obtener
    @IdPedido = 35;

--- REPETIR LA CANCELACION

EXEC dbo.usp_Pedido_Cancelar
    @IdPedido = 35,
    @IdUsuario = 1,
    @Motivo = 'Segundo intento';

-- CONSULTAR HISTORIAL

EXEC dbo.usp_Pedido_Obtener
    @IdPedido = 35;

--- MOVIMIENTOS

SELECT *
FROM dbo.MOVIMIENTOS_INVENTARIO
WHERE IdPedido = 35
ORDER BY FechaMovimiento;

--- VER PEDIDO CANCELAR PARA MOSTRAR CODIGO

----------------------------------------------------------------------------
/*12 Abrir dos sesiones previamente listas y ejecutar dos compras 
simultáneas del último SKU disponible. Mostrar resultado de ambas y consulta 
final.*/
------------------------------------------------------------------------------

--VARIANTES CON SOLO UNA UNIDAD

SELECT
    vp.IdVariante,
    vp.SKU,
    p.Nombre,
    i.StockActual
FROM dbo.INVENTARIO i
INNER JOIN dbo.VARIANTES_PRODUCTO vp
    ON i.IdVariante = vp.IdVariante
INNER JOIN dbo.PRODUCTOS p
    ON vp.IdProducto = p.IdProducto
WHERE i.StockActual = 1;

--- SESION 1

DECLARE @IdCarrito INT;
DECLARE @IdPedido INT;

EXEC dbo.usp_Carrito_AgregarLinea
    @IdCliente = 1,
    @IdVariante = 64, -- última unidad
    @Cantidad = 1,
    @IdCarrito = @IdCarrito OUTPUT;

EXEC dbo.usp_Pedido_Comprar
    @IdCliente = 1,
    @IdDireccion = 1,
    @IdMetodoPago = 1,
    @IdUsuario = 1,
    @IdPedido = @IdPedido OUTPUT;

SELECT @IdPedido AS PedidoSesion1;

GO

-- SESION 2

DECLARE @IdCarrito INT;
DECLARE @IdPedido INT;

EXEC dbo.usp_Carrito_AgregarLinea
    @IdCliente = 2,
    @IdVariante = 64, -- misma variante
    @Cantidad = 1,
    @IdCarrito = @IdCarrito OUTPUT;

EXEC dbo.usp_Pedido_Comprar
    @IdCliente = 2,
    @IdDireccion = 2,
    @IdMetodoPago = 1,
    @IdUsuario = 1,
    @IdPedido = @IdPedido OUTPUT;

SELECT @IdPedido AS PedidoSesion2;

GO

--CONSULTA FINAL

SELECT
    vp.IdVariante,
    vp.SKU,
    i.StockActual
FROM dbo.VARIANTES_PRODUCTO vp
INNER JOIN dbo.INVENTARIO i
    ON vp.IdVariante = i.IdVariante
WHERE vp.IdVariante = 64;


---------------------------------------------------------------------
/*13 Mostrar tres vistas reutilizadas en SP y dos triggers justificados. 
Ejecutar actualización de ≥2 filas sobre el objeto auditado y 
consultar auditoría.*/
---------------------------------------------------------------------

--- vistas
--go 
--sp_helptext 'vw_VentasLinea';
--sp_helptext 'vw_PromocionesVigentes'
--sp_helptext 'vw_Stockporvariante';
--go

SELECT name
FROM sys.triggers
ORDER BY name;


EXEC dbo.usp_Producto_CambiarEstado
    @IdProducto = 51,
    @Estado = 'Inactivo';

exec dbo.usp_Producto_Actualizar
    @Nombre = 'Camiseta re Mal Hecha',
    @IdMarca = 1,
    @IdCategoria = 1,
    @Descripcion = 'Camiseta deportiva azul',
    @Costo = 5000,
    @PrecioVenta = 8500,
    @IdProducto = 51;

SELECT * FROM AUDITORIA_CAMBIOS

---------------------------------------------------------------
/*14 - Ejecutar SP R1; seleccionar un cliente y conciliar monto, 
pedidos y productos distintos con datos base.
*/
--------------------------------------------------------------

EXEC dbo.usp_R1_TopClientes;

-- CONCILIACION

SELECT
    IdCliente,
    SUM(IngresoNeto) AS MontoComprado,
    COUNT(DISTINCT IdPedido) AS CantidadPedidos,
    COUNT(DISTINCT IdProducto) AS ProductosDistintos
FROM dbo.vw_VentasLinea
WHERE IdCliente = 7
GROUP BY IdCliente;

-----------------------------------------------------------
/*15 Ejecutar R2 y contrastar una celda cliente/categoría c
on detalle. Mostrar PIVOT o agregación condicional.*/
-------------------------------------------------------------

EXEC dbo.usp_R2_MatrizClienteCategoria

SELECT
    IdCliente,
    IdCategoria,
    NombreCategoria,
    SUM(IngresoNeto) AS TotalCategoria
FROM dbo.vw_VentasLinea
WHERE IdCliente = 1
  AND IdCategoria = 1
GROUP BY
    IdCliente,
    IdCategoria,
    NombreCategoria;

-----------------------------------------------------------
/*16 Ejecutar R3 para un año que contenga un mes vacío y 
cambiar el año si el tiempo lo permite.*/
-------------------------------------------------------------

EXEC [dbo].[usp_R3_VentasMensualesMarca]
    @Anio = 2026;

----------------------------------------------------------
/* 17 Ejecutar R4, cotejar un mes con suma de líneas y 
conteo de pedidos distintos; revisar mes sin pedidos.*/
----------------------------------------------------------

EXEC dbo.usp_R4_EvolucionMensual
    @Anio = 2026;

--- cotejar

SELECT
    SUM(IngresoNeto) AS VentasNetas,
    COUNT(DISTINCT IdPedido) AS Pedidos,
    SUM(IngresoNeto) /
    NULLIF(COUNT(DISTINCT IdPedido),0) AS TicketPromedio
FROM dbo.vw_VentasLinea
WHERE YEAR(FechaPedido) = 2026
  AND MONTH(FechaPedido) = 2;

----------------------------------------------------------
/* 18 Ejecutar R7; cambiar precio de catálogo de un SKU vendido 
mediante SP; repetir y cotejar una fila..*/
----------------------------------------------------------
EXEC dbo.usp_R7_RentabilidadProducto;

EXEC dbo.usp_Producto_Actualizar
    @IdProducto = 32,
    @Nombre = 'Vestido Largo Fiesta',
    @IdMarca = 2,
    @IdCategoria = 5,
    @Descripcion = 'Vestido Largo Fiesta',
    @Costo = 25.00,
    @PrecioVenta = 88.99;  -- nuevo precio

EXEC dbo.usp_R7_RentabilidadProducto; -- no se altera

----------------------------------------------------------------
/*19 Ejecutar R9 en meses consecutivos, incluyendo mes con ventas 
cero; revisar uso de LAG.*/
-----------------------------------------------------------------

EXEC dbo.usp_R9_ComparacionMensual
    @Anio = 2026;

WITH VentasMes AS
(
    SELECT
        InicioMes,
        SUM(CAST(IngresoNeto AS DECIMAL(28,2))) AS VentasNetas
    FROM dbo.vw_VentasLinea
    WHERE YEAR(FechaPedido) = 2026
    GROUP BY InicioMes
)
SELECT
    InicioMes,
    VentasNetas,
    LAG(VentasNetas) OVER (ORDER BY InicioMes) AS VentasMesAnterior,
    VentasNetas
      - LAG(VentasNetas) OVER (ORDER BY InicioMes) AS VariacionAbsoluta,
    (VentasNetas
      - LAG(VentasNetas) OVER (ORDER BY InicioMes))
      / NULLIF(LAG(VentasNetas) OVER (ORDER BY InicioMes),0) * 100
      AS VariacionPorcentual
FROM VentasMes
ORDER BY InicioMes;

----------------------------------------------------------------
/*20 Ejecutar A1 para período de R4. Mostrar prueba de unicidad 
y suma neta; revisar CSV y ficha técnica.*/
-----------------------------------------------------------------
EXEC dbo.usp_A1_DetalleVentas
    @Desde = '2026-01-01',
    @Hasta = '2026-12-31';

--A1 - Detalle de ventas en formato plano
--   Granularidad: una fila por linea vendida (DETALLE_PEDIDO de un pedido
--   con EsVenta = 1). Clave: IdLinea (= IdDetalle); IdPedido+SKU tambien
--   es unica por UQ_DETALLE_PEDIDO_Pedido_Variante.
--   NULL: IdProductoPromocion NULL = la linea se vendio sin promocion.
--   Prueba (07d): IdLinea no se repite y SUM(IngresoNeto) del anio = R4.

SELECT
    Iddetalle,
    COUNT(*) AS Repeticiones
FROM
(
    SELECT *
    FROM dbo.vw_VentasLinea
    WHERE FechaPedido >= '2026-01-01'
      AND FechaPedido < '2027-01-01'
) AS X
GROUP BY Iddetalle
HAVING COUNT(*) > 1;

-----------------------------------------------------------------------
/*21 Ejecutar A2 para año conocido; comprobar conteo mes × categoría y 
un mes vacío; contrastar forma con R2.*/
-----------------------------------------------------------------------

exec dbo.usp_A2_SerieMensualCategoria
@anio = 2026

select 12 * (select count(*) from categorias)

EXEC dbo.usp_R2_MatrizClienteCategoria


-----------------------------------------------------------------------
/*22 Ejecutar A3 con fecha anterior a una compra conocida;
mostrar comparación antes/después de incorporar compra posterior 
al corte y cliente sin compras..*/
-----------------------------------------------------------------------

EXEC dbo.usp_A3_PerfilClientesCorte
    @FechaCorte = '2026-06-30';

EXEC dbo.usp_A3_PerfilClientesCorte
    @FechaCorte = '2026-11-30';

-----------------------------------------------------------------------
/*23 Ejecutar A4 con pedido preparado de tres SKU distintos, 
alguno con cantidad >1. Mostrar prueba aislada o contribución del pedido.*/
-----------------------------------------------------------------------

DECLARE @IdCarrito INT;

-- Agregar 2 bolsos
EXEC dbo.usp_Carrito_AgregarLinea
    @IdCliente = 3,
    @IdVariante = 121,
    @Cantidad = 2,
    @IdCarrito = @IdCarrito OUTPUT;

-- Agregar 1 bota
EXEC dbo.usp_Carrito_AgregarLinea
    @IdCliente = 3,
    @IdVariante = 113,
    @Cantidad = 1,
    @IdCarrito = @IdCarrito OUTPUT;

SELECT @IdCarrito AS IdCarrito;
GO

--- ejecutar compra

DECLARE @IdPedido INT;

EXEC dbo.usp_Pedido_Comprar
    @IdCliente = 3,
    @IdDireccion = 4,
    @IdMetodoPago = 1,
    @IdUsuario = 4,
    @FechaPedido = NULL,
    @IdPedido = @IdPedido OUTPUT,
    @DemoraPrueba = NULL;

USE JIGLEMA;
GO

EXEC dbo.usp_A4_CanastaParesSKU
    @Desde = '2026-12-01',
    @Hasta = '2026-12-31',
    @MinPedidos = 1;
GO

-------------------------------------------------------------------
/*24 Abrir PBIX; mostrar origen SQL Server Importar con EXEC. 
Iniciar actualización, explicar gráfico y cotejar una cifra 
con el mismo SP y parámetros en SSMS.*/
--------------------------------------------------------------------

drop table if exists #Ventas500;

CREATE TABLE #Ventas500 (
	idmarca int,
	nombremarca nvarchar(50),
	iniciomes date,
    VentasNetas DECIMAL(18,2),

);

INSERT INTO #Ventas500
EXEC dbo.usp_R3_VentasMensualesMarca
    @Anio = 2026;

SELECT SUM(VentasNetas) AS TotalVentasNetas
FROM #Ventas500;
