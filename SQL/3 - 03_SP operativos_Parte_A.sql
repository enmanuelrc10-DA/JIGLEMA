/*
=====================================================================
PROYECTO II - INTRODUCCION AL ANALISIS DE DATOS
Script 03a: SP operativos - catalogos, clientes, inventario y resenas
(base de datos JIGLEMA, tienda de ropa)

Requiere: 01_esquema_indices.sql y 02_vistas.sql ejecutados.
Re-ejecutable: usa CREATE OR ALTER.
Las partes 03b (carrito) y 03c (compra, estados y cancelacion) siguen
la misma convencion; juntas forman el script "03 SP operativos".

CONVENCIONES
  - Nombre:      usp_<Entidad>_<Accion>
  - Parametros tipados; nunca se concatena texto en SQL dinamico.
  - Los SP que crean un registro devuelven su identificador por un
    parametro OUTPUT (@IdXxx OUTPUT).
  - La baja es logica (Estado = 'Inactivo'); no se borran registros que
    tienen historial.
  - Los errores de negocio se lanzan con THROW para que la aplicacion
    los muestre tal cual:
        50001  parametro obligatorio o invalido
        50002  registro no encontrado
        50003  registro duplicado
        50004  regla de negocio violada (estado, stock, dependencias)
    Las violaciones de CHECK/UNIQUE/FK de la base se propagan sin cambio.
  - Mensajes en ASCII (sin tildes) para evitar problemas de codificacion.

ORDEN: funcion auxiliar -> marcas -> categorias -> productos ->
       variantes -> clientes y direcciones -> inventario -> resenas ->
       permisos.
=====================================================================
*/

USE JIGLEMA;
GO

/* =====================================================================
   FUNCION AUXILIAR: dbo.fn_MejorPromocion
   Devuelve (0 o 1 fila) la promocion vigente que aplica a un producto.
   Las promociones NO se combinan: se elige la de mayor descuento por
   unidad (desempate: menor IdProductoPromocion).
     - Porcentaje: PrecioVenta * Valor / 100, redondeado a 2 decimales.
     - MontoFijo : Valor, limitado al precio de venta.
   Por construccion DescuentoUnitario <= PrecioVenta, asi que el precio
   final nunca es negativo. La reutilizan el catalogo, el carrito y la
   compra (scripts 03a, 03b y 03c).
   ===================================================================== */
CREATE OR ALTER FUNCTION dbo.fn_MejorPromocion (@IdProducto INT)
RETURNS TABLE
AS
RETURN
(
    SELECT TOP (1)
        x.IdProductoPromocion,
        x.IdPromocion,
        x.NombrePromocion,
        x.TipoDescuento,
        x.ValorDescuento,
        x.FechaFin,
        x.PrecioVenta,
        x.DescuentoUnitario,
        CAST(x.PrecioVenta - x.DescuentoUnitario AS DECIMAL(12,2)) AS PrecioFinal
    FROM
    (
        SELECT
            pv.IdProductoPromocion,
            pv.IdPromocion,
            pv.NombrePromocion,
            pv.TipoDescuento,
            pv.ValorDescuento,
            pv.FechaFin,
            p.PrecioVenta,
            CAST(CASE
                    WHEN pv.TipoDescuento = 'Porcentaje'
                        THEN ROUND(p.PrecioVenta * pv.ValorDescuento / 100.0, 2)
                    WHEN pv.ValorDescuento > p.PrecioVenta
                        THEN p.PrecioVenta
                    ELSE pv.ValorDescuento
                 END AS DECIMAL(12,2)) AS DescuentoUnitario
        FROM dbo.vw_PromocionesVigentes AS pv
        INNER JOIN dbo.PRODUCTOS AS p ON p.IdProducto = pv.IdProducto
        WHERE pv.IdProducto = @IdProducto
    ) AS x
    ORDER BY x.DescuentoUnitario DESC, x.IdProductoPromocion
);
GO

/* =====================================================================
   MARCAS
   ===================================================================== */


---Insert de Marcas

CREATE OR ALTER PROCEDURE dbo.usp_Marca_Crear
    @NombreMarca VARCHAR(80),
    @IdMarca     INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @NombreMarca = LTRIM(RTRIM(@NombreMarca));
    IF @NombreMarca IS NULL OR @NombreMarca = ''
        THROW 50001, 'El nombre de la marca es obligatorio.', 1;
    IF EXISTS (SELECT 1 FROM dbo.MARCAS WHERE NombreMarca = @NombreMarca)
        THROW 50003, 'Ya existe una marca con ese nombre.', 1;

    INSERT INTO dbo.MARCAS (NombreMarca) VALUES (@NombreMarca);
    SET @IdMarca = SCOPE_IDENTITY();
END;
GO

--Update de Marcas

CREATE OR ALTER PROCEDURE dbo.usp_Marca_Actualizar
    @IdMarca     INT,
    @NombreMarca VARCHAR(80)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @NombreMarca = LTRIM(RTRIM(@NombreMarca));
    IF @NombreMarca IS NULL OR @NombreMarca = ''
        THROW 50001, 'El nombre de la marca es obligatorio.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.MARCAS WHERE IdMarca = @IdMarca)
        THROW 50002, 'La marca no existe.', 1;
    IF EXISTS (SELECT 1 FROM dbo.MARCAS
               WHERE NombreMarca = @NombreMarca AND IdMarca <> @IdMarca)
        THROW 50003, 'Ya existe otra marca con ese nombre.', 1;

    UPDATE dbo.MARCAS SET NombreMarca = @NombreMarca WHERE IdMarca = @IdMarca;
END;
GO


-- Dar de baja una Marca o reactivarla

-- Baja logica (Inactivo) o reactivacion (Activo)
CREATE OR ALTER PROCEDURE dbo.usp_Marca_CambiarEstado
    @IdMarca INT,
    @Estado  VARCHAR(10)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @Estado IS NULL OR @Estado NOT IN ('Activo', 'Inactivo')
        THROW 50001, 'El estado debe ser Activo o Inactivo.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.MARCAS WHERE IdMarca = @IdMarca)
        THROW 50002, 'La marca no existe.', 1;
    IF @Estado = 'Inactivo'
       AND EXISTS (SELECT 1 FROM dbo.PRODUCTOS
                   WHERE IdMarca = @IdMarca AND Estado = 'Activo')
        THROW 50004, 'No se puede desactivar la marca: tiene productos activos.', 1;

    UPDATE dbo.MARCAS SET Estado = @Estado WHERE IdMarca = @IdMarca;
END;
GO

---Select de Marcas

CREATE OR ALTER PROCEDURE dbo.usp_Marca_Obtener
    @IdMarca INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.MARCAS WHERE IdMarca = @IdMarca)
        THROW 50002, 'La marca no existe.', 1;

    SELECT m.IdMarca, m.NombreMarca, m.Estado,
           (SELECT COUNT(*) FROM dbo.PRODUCTOS AS p
            WHERE p.IdMarca = m.IdMarca AND p.Estado = 'Activo') AS ProductosActivos
    FROM dbo.MARCAS AS m
    WHERE m.IdMarca = @IdMarca;
END;
GO

--Buscar Marcas

CREATE OR ALTER PROCEDURE dbo.usp_Marca_Buscar
    @Texto  VARCHAR(80) = NULL,
    @Estado VARCHAR(10) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    SELECT m.IdMarca, m.NombreMarca, m.Estado,
           (SELECT COUNT(*) FROM dbo.PRODUCTOS AS p
            WHERE p.IdMarca = m.IdMarca AND p.Estado = 'Activo') AS ProductosActivos
    FROM dbo.MARCAS AS m
    WHERE (@Texto  IS NULL OR m.NombreMarca LIKE '%' + @Texto + '%')
      AND (@Estado IS NULL OR m.Estado = @Estado)
    ORDER BY m.NombreMarca;
END;
GO

/* =====================================================================
   CATEGORIAS
   ===================================================================== */

--Crear Categorias

CREATE OR ALTER PROCEDURE dbo.usp_Categoria_Crear
    @NombreCategoria VARCHAR(80),
    @IdCategoria     INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @NombreCategoria = LTRIM(RTRIM(@NombreCategoria));
    IF @NombreCategoria IS NULL OR @NombreCategoria = ''
        THROW 50001, 'El nombre de la categoria es obligatorio.', 1;
    IF EXISTS (SELECT 1 FROM dbo.CATEGORIAS WHERE NombreCategoria = @NombreCategoria)
        THROW 50003, 'Ya existe una categoria con ese nombre.', 1;

    INSERT INTO dbo.CATEGORIAS (NombreCategoria) VALUES (@NombreCategoria);
    SET @IdCategoria = SCOPE_IDENTITY();
END;
GO

--Actualizar Categotias con un update

CREATE OR ALTER PROCEDURE dbo.usp_Categoria_Actualizar
    @IdCategoria     INT,
    @NombreCategoria VARCHAR(80)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @NombreCategoria = LTRIM(RTRIM(@NombreCategoria));
    IF @NombreCategoria IS NULL OR @NombreCategoria = ''
        THROW 50001, 'El nombre de la categoria es obligatorio.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.CATEGORIAS WHERE IdCategoria = @IdCategoria)
        THROW 50002, 'La categoria no existe.', 1;
    IF EXISTS (SELECT 1 FROM dbo.CATEGORIAS
               WHERE NombreCategoria = @NombreCategoria AND IdCategoria <> @IdCategoria)
        THROW 50003, 'Ya existe otra categoria con ese nombre.', 1;

    UPDATE dbo.CATEGORIAS SET NombreCategoria = @NombreCategoria
    WHERE IdCategoria = @IdCategoria;
END;
GO

--Cambiar estado de la categoria

CREATE OR ALTER PROCEDURE dbo.usp_Categoria_CambiarEstado
    @IdCategoria INT,
    @Estado      VARCHAR(10)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @Estado IS NULL OR @Estado NOT IN ('Activo', 'Inactivo')
        THROW 50001, 'El estado debe ser Activo o Inactivo.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.CATEGORIAS WHERE IdCategoria = @IdCategoria)
        THROW 50002, 'La categoria no existe.', 1;
    IF @Estado = 'Inactivo'
       AND EXISTS (SELECT 1 FROM dbo.PRODUCTOS
                   WHERE IdCategoria = @IdCategoria AND Estado = 'Activo')
        THROW 50004, 'No se puede desactivar la categoria: tiene productos activos.', 1;

    UPDATE dbo.CATEGORIAS SET Estado = @Estado WHERE IdCategoria = @IdCategoria;
END;
GO

--Select de categorias

CREATE OR ALTER PROCEDURE dbo.usp_Categoria_Obtener
    @IdCategoria INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.CATEGORIAS WHERE IdCategoria = @IdCategoria)
        THROW 50002, 'La categoria no existe.', 1;

    SELECT c.IdCategoria, c.NombreCategoria, c.Estado,
           (SELECT COUNT(*) FROM dbo.PRODUCTOS AS p
            WHERE p.IdCategoria = c.IdCategoria AND p.Estado = 'Activo') AS ProductosActivos
    FROM dbo.CATEGORIAS AS c
    WHERE c.IdCategoria = @IdCategoria;
END;
GO


--Buscar categorias

CREATE OR ALTER PROCEDURE dbo.usp_Categoria_Buscar
    @Texto  VARCHAR(80) = NULL,
    @Estado VARCHAR(10) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    SELECT c.IdCategoria, c.NombreCategoria, c.Estado,
           (SELECT COUNT(*) FROM dbo.PRODUCTOS AS p
            WHERE p.IdCategoria = c.IdCategoria AND p.Estado = 'Activo') AS ProductosActivos
    FROM dbo.CATEGORIAS AS c
    WHERE (@Texto  IS NULL OR c.NombreCategoria LIKE '%' + @Texto + '%')
      AND (@Estado IS NULL OR c.Estado = @Estado)
    ORDER BY c.NombreCategoria;
END;
GO

/* =====================================================================
   PRODUCTOS
   Cambiar costo o precio NO modifica ventas pasadas: DETALLE_PEDIDO
   guarda su propia copia de precio, costo y descuento.
   ===================================================================== */


--Crear Producto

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

/* =====================================================================
   VARIANTES (SKU)
   Crear una variante crea tambien su fila de INVENTARIO con stock 0.
   El stock solo cambia con usp_Inventario_RegistrarMovimiento (o con
   la compra y la cancelacion).
   ===================================================================== */


--Crear una variante de producto

CREATE OR ALTER PROCEDURE dbo.usp_Variante_Crear
    @IdProducto  INT,
    @SKU         VARCHAR(40),
    @Talla       VARCHAR(5),
    @Color       VARCHAR(30),
    @StockMinimo INT = 5,
    @IdVariante  INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @SKU   = LTRIM(RTRIM(@SKU));
    SET @Talla = LTRIM(RTRIM(@Talla));
    SET @Color = LTRIM(RTRIM(@Color));
    IF @SKU IS NULL OR @SKU = ''
        THROW 50001, 'El SKU es obligatorio.', 1;
    IF @Talla IS NULL OR @Talla = '' OR @Color IS NULL OR @Color = ''
        THROW 50001, 'La talla y el color son obligatorios.', 1;
    IF @StockMinimo IS NULL OR @StockMinimo < 0
        THROW 50001, 'El stock minimo debe ser mayor o igual a cero.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.PRODUCTOS WHERE IdProducto = @IdProducto AND Estado = 'Activo')
        THROW 50002, 'El producto no existe o esta inactivo.', 1;
    IF EXISTS (SELECT 1 FROM dbo.VARIANTES_PRODUCTO WHERE SKU = @SKU)
        THROW 50003, 'Ya existe una variante con ese SKU.', 1;
    IF EXISTS (SELECT 1 FROM dbo.VARIANTES_PRODUCTO
               WHERE IdProducto = @IdProducto AND Talla = @Talla AND Color = @Color)
        THROW 50003, 'El producto ya tiene una variante con esa talla y color.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        INSERT INTO dbo.VARIANTES_PRODUCTO (IdProducto, SKU, Talla, Color)
        VALUES (@IdProducto, @SKU, @Talla, @Color);
        SET @IdVariante = SCOPE_IDENTITY();

        INSERT INTO dbo.INVENTARIO (IdVariante, StockActual, StockMinimo)
        VALUES (@IdVariante, 0, @StockMinimo);

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

--Actualizar una variante de producto

CREATE OR ALTER PROCEDURE dbo.usp_Variante_Actualizar
    @IdVariante  INT,
    @SKU         VARCHAR(40),
    @Talla       VARCHAR(5),
    @Color       VARCHAR(30),
    @StockMinimo INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @IdProducto INT;

    SET @SKU   = LTRIM(RTRIM(@SKU));
    SET @Talla = LTRIM(RTRIM(@Talla));
    SET @Color = LTRIM(RTRIM(@Color));
    IF @SKU IS NULL OR @SKU = ''
        THROW 50001, 'El SKU es obligatorio.', 1;
    IF @Talla IS NULL OR @Talla = '' OR @Color IS NULL OR @Color = ''
        THROW 50001, 'La talla y el color son obligatorios.', 1;
    IF @StockMinimo IS NULL OR @StockMinimo < 0
        THROW 50001, 'El stock minimo debe ser mayor o igual a cero.', 1;

    SELECT @IdProducto = IdProducto
    FROM dbo.VARIANTES_PRODUCTO WHERE IdVariante = @IdVariante;
    IF @IdProducto IS NULL
        THROW 50002, 'La variante no existe.', 1;
    IF EXISTS (SELECT 1 FROM dbo.VARIANTES_PRODUCTO
               WHERE SKU = @SKU AND IdVariante <> @IdVariante)
        THROW 50003, 'Ya existe otra variante con ese SKU.', 1;
    IF EXISTS (SELECT 1 FROM dbo.VARIANTES_PRODUCTO
               WHERE IdProducto = @IdProducto AND Talla = @Talla AND Color = @Color
                 AND IdVariante <> @IdVariante)
        THROW 50003, 'El producto ya tiene otra variante con esa talla y color.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        UPDATE dbo.VARIANTES_PRODUCTO
        SET SKU = @SKU, Talla = @Talla, Color = @Color
        WHERE IdVariante = @IdVariante;

        UPDATE dbo.INVENTARIO
        SET StockMinimo = @StockMinimo
        WHERE IdVariante = @IdVariante;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

--Cambiar estado de producto

CREATE OR ALTER PROCEDURE dbo.usp_Variante_CambiarEstado
    @IdVariante INT,
    @Estado     VARCHAR(10)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @Estado IS NULL OR @Estado NOT IN ('Activo', 'Inactivo')
        THROW 50001, 'El estado debe ser Activo o Inactivo.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.VARIANTES_PRODUCTO WHERE IdVariante = @IdVariante)
        THROW 50002, 'La variante no existe.', 1;

    UPDATE dbo.VARIANTES_PRODUCTO SET Estado = @Estado WHERE IdVariante = @IdVariante;
END;
GO


---Buscar una variante del producto


CREATE OR ALTER PROCEDURE dbo.usp_Variante_Buscar
    @IdProducto     INT         = NULL,
    @SKU            VARCHAR(40) = NULL,
    @Estado         VARCHAR(10) = NULL,
    @SoloBajoMinimo BIT         = 0
AS
BEGIN
    SET NOCOUNT ON;

    SELECT s.IdVariante, s.SKU, s.Talla, s.Color, s.EstadoVariante,
           s.IdProducto, s.NombreProducto, s.NombreMarca, s.NombreCategoria,
           s.StockActual, s.StockMinimo, s.BajoMinimo
    FROM dbo.vw_StockPorVariante AS s
    WHERE (@IdProducto IS NULL OR s.IdProducto = @IdProducto)
      AND (@SKU        IS NULL OR s.SKU LIKE '%' + @SKU + '%')
      AND (@Estado     IS NULL OR s.EstadoVariante = @Estado)
      AND (@SoloBajoMinimo = 0 OR s.BajoMinimo = 1)
    ORDER BY s.NombreProducto, s.Talla, s.Color;
END;
GO

/* =====================================================================
   CLIENTES Y DIRECCIONES
   @FechaRegistro es opcional: la aplicacion lo omite (se usa la fecha
   actual) y la carga historica del script 05 lo informa.
   ===================================================================== */

--Crear un Cliente

CREATE OR ALTER PROCEDURE dbo.usp_Cliente_Crear
    @Identificacion VARCHAR(20),
    @NombreCompleto VARCHAR(150),
    @Correo         VARCHAR(150),
    @Telefono       VARCHAR(20),
    @FechaRegistro  DATETIME2 = NULL,
    @IdCliente      INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @Identificacion = LTRIM(RTRIM(@Identificacion));
    SET @NombreCompleto = LTRIM(RTRIM(@NombreCompleto));
    SET @Correo         = LTRIM(RTRIM(@Correo));
    SET @Telefono       = LTRIM(RTRIM(@Telefono));
    IF @Identificacion IS NULL OR @Identificacion = ''
        THROW 50001, 'La identificacion es obligatoria.', 1;
    IF @NombreCompleto IS NULL OR @NombreCompleto = ''
        THROW 50001, 'El nombre completo es obligatorio.', 1;
    IF @Correo IS NULL OR @Correo NOT LIKE '%_@_%._%'
        THROW 50001, 'El correo no tiene un formato valido.', 1;
    IF @Telefono IS NULL OR @Telefono = ''
        THROW 50001, 'El telefono es obligatorio.', 1;
    IF @FechaRegistro IS NOT NULL AND @FechaRegistro > SYSDATETIME()
        THROW 50001, 'La fecha de registro no puede ser futura.', 1;
    IF EXISTS (SELECT 1 FROM dbo.CLIENTES WHERE Identificacion = @Identificacion)
        THROW 50003, 'Ya existe un cliente con esa identificacion.', 1;
    IF EXISTS (SELECT 1 FROM dbo.CLIENTES WHERE Correo = @Correo)
        THROW 50003, 'Ya existe un cliente con ese correo.', 1;

    INSERT INTO dbo.CLIENTES (Identificacion, NombreCompleto, Correo, Telefono, FechaRegistro)
    VALUES (@Identificacion, @NombreCompleto, @Correo, @Telefono,
            ISNULL(@FechaRegistro, SYSDATETIME()));
    SET @IdCliente = SCOPE_IDENTITY();
END;
GO

--Actualizar un cliente

CREATE OR ALTER PROCEDURE dbo.usp_Cliente_Actualizar
    @IdCliente      INT,
    @Identificacion VARCHAR(20),
    @NombreCompleto VARCHAR(150),
    @Correo         VARCHAR(150),
    @Telefono       VARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @Identificacion = LTRIM(RTRIM(@Identificacion));
    SET @NombreCompleto = LTRIM(RTRIM(@NombreCompleto));
    SET @Correo         = LTRIM(RTRIM(@Correo));
    SET @Telefono       = LTRIM(RTRIM(@Telefono));
    IF @Identificacion IS NULL OR @Identificacion = ''
        THROW 50001, 'La identificacion es obligatoria.', 1;
    IF @NombreCompleto IS NULL OR @NombreCompleto = ''
        THROW 50001, 'El nombre completo es obligatorio.', 1;
    IF @Correo IS NULL OR @Correo NOT LIKE '%_@_%._%'
        THROW 50001, 'El correo no tiene un formato valido.', 1;
    IF @Telefono IS NULL OR @Telefono = ''
        THROW 50001, 'El telefono es obligatorio.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.CLIENTES WHERE IdCliente = @IdCliente)
        THROW 50002, 'El cliente no existe.', 1;
    IF EXISTS (SELECT 1 FROM dbo.CLIENTES
               WHERE Identificacion = @Identificacion AND IdCliente <> @IdCliente)
        THROW 50003, 'Ya existe otro cliente con esa identificacion.', 1;
    IF EXISTS (SELECT 1 FROM dbo.CLIENTES
               WHERE Correo = @Correo AND IdCliente <> @IdCliente)
        THROW 50003, 'Ya existe otro cliente con ese correo.', 1;

    UPDATE dbo.CLIENTES
    SET Identificacion = @Identificacion, NombreCompleto = @NombreCompleto,
        Correo = @Correo, Telefono = @Telefono
    WHERE IdCliente = @IdCliente;
END;
GO

--Cambiar el estado de un cliente

-- Un cliente con pedidos en curso no se puede desactivar.
CREATE OR ALTER PROCEDURE dbo.usp_Cliente_CambiarEstado
    @IdCliente INT,
    @Estado    VARCHAR(10)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @Estado IS NULL OR @Estado NOT IN ('Activo', 'Inactivo')
        THROW 50001, 'El estado debe ser Activo o Inactivo.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.CLIENTES WHERE IdCliente = @IdCliente)
        THROW 50002, 'El cliente no existe.', 1;
    IF @Estado = 'Inactivo'
       AND EXISTS (SELECT 1 FROM dbo.PEDIDOS
                   WHERE IdCliente = @IdCliente
                     AND EstadoPedido NOT IN ('Entregado', 'Cancelado'))
        THROW 50004, 'No se puede desactivar el cliente: tiene pedidos en curso.', 1;

    UPDATE dbo.CLIENTES SET Estado = @Estado WHERE IdCliente = @IdCliente;
END;
GO

--Clientes y direcciones

-- 2 resultados: datos del cliente y sus direcciones
CREATE OR ALTER PROCEDURE dbo.usp_Cliente_Obtener
    @IdCliente INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.CLIENTES WHERE IdCliente = @IdCliente)
        THROW 50002, 'El cliente no existe.', 1;

    SELECT c.IdCliente, c.Identificacion, c.NombreCompleto, c.Correo,
           c.Telefono, c.FechaRegistro, c.Estado,
           (SELECT COUNT(*) FROM dbo.PEDIDOS AS p
            WHERE p.IdCliente = c.IdCliente) AS NumPedidos
    FROM dbo.CLIENTES AS c
    WHERE c.IdCliente = @IdCliente;

    SELECT d.IdDireccion, d.Provincia, d.Canton, d.Distrito,
           d.DireccionExacta, d.Estado
    FROM dbo.DIRECCIONES_CLIENTE AS d
    WHERE d.IdCliente = @IdCliente
    ORDER BY d.IdDireccion;
END;
GO

--Select de clientes

CREATE OR ALTER PROCEDURE dbo.usp_Cliente_Buscar
    @Texto  VARCHAR(150) = NULL,
    @Estado VARCHAR(10)  = NULL
AS
BEGIN
    SET NOCOUNT ON;

    SELECT c.IdCliente, c.Identificacion, c.NombreCompleto, c.Correo,
           c.Telefono, c.FechaRegistro, c.Estado,
           (SELECT COUNT(*) FROM dbo.PEDIDOS AS p
            WHERE p.IdCliente = c.IdCliente) AS NumPedidos
    FROM dbo.CLIENTES AS c
    WHERE (@Texto IS NULL
           OR c.NombreCompleto LIKE '%' + @Texto + '%'
           OR c.Identificacion LIKE '%' + @Texto + '%'
           OR c.Correo         LIKE '%' + @Texto + '%')
      AND (@Estado IS NULL OR c.Estado = @Estado)
    ORDER BY c.NombreCompleto;
END;
GO


--Crear una direccion

CREATE OR ALTER PROCEDURE dbo.usp_Direccion_Crear
    @IdCliente       INT,
    @Provincia       VARCHAR(50),
    @Canton          VARCHAR(80),
    @Distrito        VARCHAR(80),
    @DireccionExacta VARCHAR(500),
    @IdDireccion     INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @Provincia       = LTRIM(RTRIM(@Provincia));
    SET @Canton          = LTRIM(RTRIM(@Canton));
    SET @Distrito        = LTRIM(RTRIM(@Distrito));
    SET @DireccionExacta = LTRIM(RTRIM(@DireccionExacta));
    IF @Provincia IS NULL OR @Provincia = '' OR @Canton IS NULL OR @Canton = ''
       OR @Distrito IS NULL OR @Distrito = ''
       OR @DireccionExacta IS NULL OR @DireccionExacta = ''
        THROW 50001, 'Provincia, canton, distrito y direccion exacta son obligatorios.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.CLIENTES WHERE IdCliente = @IdCliente AND Estado = 'Activo')
        THROW 50002, 'El cliente no existe o esta inactivo.', 1;

    INSERT INTO dbo.DIRECCIONES_CLIENTE (IdCliente, Provincia, Canton, Distrito, DireccionExacta)
    VALUES (@IdCliente, @Provincia, @Canton, @Distrito, @DireccionExacta);
    SET @IdDireccion = SCOPE_IDENTITY();
END;
GO

--Alterar una direccion

-- Cambiar una direccion no altera pedidos ya hechos: cada pedido guarda
-- su propia copia de la direccion de entrega.
CREATE OR ALTER PROCEDURE dbo.usp_Direccion_Actualizar
    @IdDireccion     INT,
    @Provincia       VARCHAR(50),
    @Canton          VARCHAR(80),
    @Distrito        VARCHAR(80),
    @DireccionExacta VARCHAR(500)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @Provincia       = LTRIM(RTRIM(@Provincia));
    SET @Canton          = LTRIM(RTRIM(@Canton));
    SET @Distrito        = LTRIM(RTRIM(@Distrito));
    SET @DireccionExacta = LTRIM(RTRIM(@DireccionExacta));
    IF @Provincia IS NULL OR @Provincia = '' OR @Canton IS NULL OR @Canton = ''
       OR @Distrito IS NULL OR @Distrito = ''
       OR @DireccionExacta IS NULL OR @DireccionExacta = ''
        THROW 50001, 'Provincia, canton, distrito y direccion exacta son obligatorios.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.DIRECCIONES_CLIENTE WHERE IdDireccion = @IdDireccion)
        THROW 50002, 'La direccion no existe.', 1;

    UPDATE dbo.DIRECCIONES_CLIENTE
    SET Provincia = @Provincia, Canton = @Canton, Distrito = @Distrito,
        DireccionExacta = @DireccionExacta
    WHERE IdDireccion = @IdDireccion;
END;
GO

--Cambiar estado de una direccion

CREATE OR ALTER PROCEDURE dbo.usp_Direccion_CambiarEstado
    @IdDireccion INT,
    @Estado      VARCHAR(10)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @Estado IS NULL OR @Estado NOT IN ('Activo', 'Inactivo')
        THROW 50001, 'El estado debe ser Activo o Inactivo.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.DIRECCIONES_CLIENTE WHERE IdDireccion = @IdDireccion)
        THROW 50002, 'La direccion no existe.', 1;

    UPDATE dbo.DIRECCIONES_CLIENTE SET Estado = @Estado WHERE IdDireccion = @IdDireccion;
END;
GO


--Select de direcciones

CREATE OR ALTER PROCEDURE dbo.usp_Direccion_Listar
    @IdCliente    INT,
    @SoloActivas  BIT = 1
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.CLIENTES WHERE IdCliente = @IdCliente)
        THROW 50002, 'El cliente no existe.', 1;

    SELECT d.IdDireccion, d.Provincia, d.Canton, d.Distrito,
           d.DireccionExacta, d.Estado
    FROM dbo.DIRECCIONES_CLIENTE AS d
    WHERE d.IdCliente = @IdCliente
      AND (@SoloActivas = 0 OR d.Estado = 'Activo')
    ORDER BY d.IdDireccion;
END;
GO

/* =====================================================================
   INVENTARIO
   Movimientos manuales: Entrada, Salida y Ajuste, siempre con motivo y
   responsable. Las salidas por venta y los reintegros por cancelacion
   los registran la compra y la cancelacion (script 03c).

   @Cantidad: magnitud positiva para Entrada y Salida; con signo y
   distinta de cero para Ajuste (positivo suma, negativo resta).

   El saldo se actualiza con un solo UPDATE condicionado
   (StockActual + delta >= 0): es atomico y no permite saldo negativo
   ni siquiera con dos sesiones simultaneas.
   ===================================================================== */


--Crear un movimiento de inventario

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

/* =====================================================================
   RESENAS
   Reglas: calificacion entera de 1 a 5, y UNA sola resena por cliente y
   producto. El duplicado se verifica aqui (mensaje claro) y lo
   garantiza la restriccion UNIQUE UQ_RESENAS_CLIENTE_PRODUCTO, que
   tambien lo impide si dos sesiones lo intentan a la vez.
   ===================================================================== */

--Crear Resena

CREATE OR ALTER PROCEDURE dbo.usp_Resena_Crear
    @IdCliente    INT,
    @IdProducto   INT,
    @Calificacion INT,
    @Comentario   VARCHAR(500) = NULL,
    @FechaResena  DATETIME2    = NULL,
    @IdResena     INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @Calificacion IS NULL OR @Calificacion NOT BETWEEN 1 AND 5
        THROW 50001, 'La calificacion debe ser un entero de 1 a 5.', 1;
    IF @FechaResena IS NOT NULL AND @FechaResena > SYSDATETIME()
        THROW 50001, 'La fecha de la resena no puede ser futura.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.CLIENTES WHERE IdCliente = @IdCliente AND Estado = 'Activo')
        THROW 50002, 'El cliente no existe o esta inactivo.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.PRODUCTOS WHERE IdProducto = @IdProducto)
        THROW 50002, 'El producto no existe.', 1;
    IF EXISTS (SELECT 1 FROM dbo.RESENAS
               WHERE IdCliente = @IdCliente AND IdProducto = @IdProducto)
        THROW 50003, 'Ya existe una resena de este cliente para este producto.', 1;

    INSERT INTO dbo.RESENAS (IdCliente, IdProducto, Calificacion, Comentario, FechaResena)
    VALUES (@IdCliente, @IdProducto, @Calificacion, @Comentario,
            ISNULL(@FechaResena, SYSDATETIME()));
    SET @IdResena = SCOPE_IDENTITY();
END;
GO

--Select de resenas

CREATE OR ALTER PROCEDURE dbo.usp_Resena_Listar
    @IdProducto INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.PRODUCTOS WHERE IdProducto = @IdProducto)
        THROW 50002, 'El producto no existe.', 1;

    SELECT r.IdResena, c.NombreCompleto AS Cliente, r.Calificacion,
           r.Comentario, r.FechaResena
    FROM dbo.RESENAS AS r
    INNER JOIN dbo.CLIENTES AS c ON c.IdCliente = r.IdCliente
    WHERE r.IdProducto = @IdProducto
    ORDER BY r.FechaResena DESC, r.IdResena DESC;
END;
GO

/* =====================================================================
   PERMISOS DE EJECUCION MINIMOS
   Nadie recibe permisos sobre las tablas: se accede solo por SP.
     rol_catalogo_lectura : solo consulta del catalogo.
     rol_operaciones      : SP operativos de esta parte.
   Los logins/usuarios y sus contrasenas NO se crean aqui; se asignan
   al rol en cada entorno (ver README). Los SP de 03b y 03c agregan sus
   propios GRANT.
   ===================================================================== */
IF DATABASE_PRINCIPAL_ID('rol_catalogo_lectura') IS NULL
    CREATE ROLE rol_catalogo_lectura;
GO
IF DATABASE_PRINCIPAL_ID('rol_operaciones') IS NULL
    CREATE ROLE rol_operaciones;
GO

GRANT EXECUTE ON OBJECT::dbo.usp_Producto_Buscar  TO rol_catalogo_lectura;
GRANT EXECUTE ON OBJECT::dbo.usp_Producto_Obtener TO rol_catalogo_lectura;
GRANT EXECUTE ON OBJECT::dbo.usp_Resena_Listar    TO rol_catalogo_lectura;
GO

GRANT EXECUTE ON OBJECT::dbo.usp_Marca_Crear                     TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Marca_Actualizar                TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Marca_CambiarEstado             TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Marca_Obtener                   TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Marca_Buscar                    TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Categoria_Crear                 TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Categoria_Actualizar            TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Categoria_CambiarEstado         TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Categoria_Obtener               TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Categoria_Buscar                TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Producto_Crear                  TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Producto_Actualizar             TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Producto_CambiarEstado          TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Producto_Obtener                TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Producto_Buscar                 TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Variante_Crear                  TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Variante_Actualizar             TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Variante_CambiarEstado          TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Variante_Buscar                 TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Cliente_Crear                   TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Cliente_Actualizar              TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Cliente_CambiarEstado           TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Cliente_Obtener                 TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Cliente_Buscar                  TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Direccion_Crear                 TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Direccion_Actualizar            TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Direccion_CambiarEstado         TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Direccion_Listar                TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Inventario_RegistrarMovimiento  TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Inventario_StockBajoMinimo      TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Inventario_Movimientos          TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Resena_Crear                    TO rol_operaciones;
GRANT EXECUTE ON OBJECT::dbo.usp_Resena_Listar                   TO rol_operaciones;
GO

PRINT 'Script 03a ejecutado: funcion y SP de catalogos, clientes, inventario y resenas creados.';
GO
