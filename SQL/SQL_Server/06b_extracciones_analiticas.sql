/*
PROYECTO II - JIGLEMA | Punto 3: cinco extracciones para ciencia de datos
Destino: SQL Server 2019. Dependencias: scripts 01-05 (y 06 para comparar).
Instala UNICAMENTE cinco SP (A1-A5) y un rol de ejecucion. No cambia tablas,
vistas, datos ni los SP de otros integrantes. CREATE OR ALTER permite reinstalar.

Reglas comunes (mismas que R1-R10, ver Documentacion/README_extracciones.md):
 - Cada SP devuelve UNA sola tabla de salida, sin filas de subtotales.
 - Venta = linea de vw_VentasLinea (estado con EsVenta = 1). Excepcion: A3
   reconstruye el estado de cada pedido A LA FECHA DE CORTE con el historial.
 - IngresoNeto = SubtotalLinea = Cantidad*(PrecioUnitario-DescuentoUnitario),
   valores historicos de la linea. Sin envio.
 - Fechas y montos en tipos nativos (DATE, DATETIME2, DECIMAL); sin simbolos.
   Montos en unidades monetarias (u.m.): la carga no declara moneda.
 - Fechas @Desde/@Hasta inclusivas; NULL = sin limite.
 - Sin datos personales: se entrega IdCliente, nunca nombre ni correo.
 - Parametros tipados; ningun SP concatena entradas del usuario.
*/
USE JIGLEMA;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* =====================================================================
   A1 - Detalle de ventas en formato plano
   Granularidad: una fila por linea vendida (DETALLE_PEDIDO de un pedido
   con EsVenta = 1). Clave: IdLinea (= IdDetalle); IdPedido+SKU tambien
   es unica por UQ_DETALLE_PEDIDO_Pedido_Variante.
   NULL: IdProductoPromocion NULL = la linea se vendio sin promocion.
   Prueba (07d): IdLinea no se repite y SUM(IngresoNeto) del anio = R4.
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.usp_A1_DetalleVentas
    @Desde DATE = NULL,
    @Hasta DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @Desde IS NOT NULL AND @Hasta IS NOT NULL AND @Desde > @Hasta
        THROW 50001, 'Desde no puede ser posterior a Hasta.', 1;
    DECLARE @Fin DATETIME2 = CASE WHEN @Hasta IS NULL OR @Hasta = '99991231'
        THEN NULL ELSE DATEADD(DAY, 1, CAST(@Hasta AS DATETIME2)) END;

    SELECT
        v.IdPedido,
        v.IdDetalle                                         AS IdLinea,
        v.FechaPedido,                                      -- DATETIME2
        v.FechaVenta,                                       -- DATE
        v.EstadoPedido,
        v.IdCliente,                                        -- seudonimo, sin nombre ni correo
        v.SKU,
        v.IdProducto,
        v.IdCategoria,
        v.NombreCategoria                                   AS Categoria,
        v.IdMarca,
        v.NombreMarca                                       AS Marca,
        v.Cantidad,                                         -- unidades
        v.PrecioUnitario,                                   -- u.m. por unidad, historico
        v.DescuentoUnitario,                                -- u.m. por unidad, historico
        CAST(v.Cantidad * v.DescuentoUnitario AS DECIMAL(12,2)) AS DescuentoLinea,
        v.IngresoNeto,                                      -- u.m., sin envio
        v.IdProductoPromocion
    FROM dbo.vw_VentasLinea AS v
    WHERE (@Desde IS NULL OR v.FechaPedido >= @Desde)
      AND (@Fin   IS NULL OR v.FechaPedido <  @Fin)
    ORDER BY v.FechaPedido, v.IdPedido, v.IdDetalle;
END;
GO

/* =====================================================================
   A2 - Serie mensual en formato largo
   Granularidad: una fila por mes del anio y categoria del catalogo.
   Clave: (inicio_mes, id_categoria). Todas las combinaciones existen,
   aunque no haya ventas: unidades = 0 e ingreso_neto = 0 (nunca NULL).
   Se incluyen TODAS las categorias del catalogo (activas e inactivas):
   la baja logica no borra historia. Con 10 categorias -> 120 filas.
   Contraste con R2: R2 es ANCHA (una columna por categoria, para leer);
   A2 es LARGA (una fila por observacion, para modelar o graficar).
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.usp_A2_SerieMensualCategoria
    @Anio INT
AS
BEGIN
    SET NOCOUNT ON;
    IF @Anio IS NULL OR @Anio NOT BETWEEN 1 AND 9998
        THROW 50001, 'Anio debe estar entre 1 y 9998.', 1;
    DECLARE @Inicio DATE = DATEFROMPARTS(@Anio, 1, 1);
    DECLARE @Fin    DATE = DATEFROMPARTS(@Anio + 1, 1, 1);

    ;WITH Meses AS
    (
        SELECT DATEFROMPARTS(@Anio, n.Mes, 1) AS InicioMes
        FROM (VALUES (1),(2),(3),(4),(5),(6),(7),(8),(9),(10),(11),(12)) AS n(Mes)
    ), Ventas AS
    (
        SELECT InicioMes, IdCategoria,
               SUM(Cantidad)                           AS Unidades,
               SUM(CAST(IngresoNeto AS DECIMAL(28,2))) AS IngresoNeto
        FROM dbo.vw_VentasLinea
        WHERE FechaPedido >= @Inicio AND FechaPedido < @Fin
        GROUP BY InicioMes, IdCategoria
    )
    SELECT
        m.InicioMes                                       AS inicio_mes,
        c.IdCategoria                                     AS id_categoria,
        CAST(ISNULL(v.Unidades, 0) AS INT)                AS unidades,
        CAST(ISNULL(v.IngresoNeto, 0) AS DECIMAL(28,2))   AS ingreso_neto
    FROM Meses AS m
    CROSS JOIN dbo.CATEGORIAS AS c
    LEFT JOIN Ventas AS v
           ON v.InicioMes = m.InicioMes AND v.IdCategoria = c.IdCategoria
    ORDER BY m.InicioMes, c.IdCategoria;
END;
GO

/* =====================================================================
   A3 - Perfil de clientes a una fecha de corte
   Granularidad: una fila por cliente registrado hasta el fin del dia de
   corte. Clave: IdCliente (FechaCorte se repite como dato de la foto).
   Sin fuga de informacion: solo cuenta pedidos con FechaPedido hasta el
   corte y evalua su estado COMO ERA AL CORTE (ultimo registro de
   HISTORIAL_ESTADOS_PEDIDO con FechaCambio hasta el corte). Asi, una
   compra posterior no suma y una cancelacion posterior no resta.
   Sin compras al corte: DiasDesdeUltimaCompra = NULL, NumeroPedidos = 0,
   MontoAcumulado = 0. Dias = DATEDIFF en dias calendario.
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.usp_A3_PerfilClientesCorte
    @FechaCorte DATE
AS
BEGIN
    SET NOCOUNT ON;
    IF @FechaCorte IS NULL OR @FechaCorte >= '99991231'
        THROW 50001, 'FechaCorte es obligatoria y debe ser anterior a 9999-12-31.', 1;
    DECLARE @Fin DATETIME2 = DATEADD(DAY, 1, CAST(@FechaCorte AS DATETIME2));

    ;WITH EstadoAlCorte AS
    (
        SELECT p.IdPedido, p.IdCliente, p.FechaPedido, ult.EstadoNuevo AS Estado
        FROM dbo.PEDIDOS AS p
        CROSS APPLY
        (
            SELECT TOP (1) h.EstadoNuevo
            FROM dbo.HISTORIAL_ESTADOS_PEDIDO AS h
            WHERE h.IdPedido = p.IdPedido
              AND h.FechaCambio < @Fin
            ORDER BY h.FechaCambio DESC, h.IdHistorial DESC
        ) AS ult
        WHERE p.FechaPedido < @Fin
    ), Validos AS
    (
        SELECT ec.IdPedido, ec.IdCliente, ec.FechaPedido
        FROM EstadoAlCorte AS ec
        INNER JOIN dbo.ESTADOS_PEDIDO AS e ON e.NombreEstado = ec.Estado
        WHERE e.EsVenta = 1
    ), NetoPedido AS
    (
        SELECT d.IdPedido, SUM(CAST(d.SubtotalLinea AS DECIMAL(28,2))) AS Neto
        FROM dbo.DETALLE_PEDIDO AS d
        WHERE EXISTS (SELECT 1 FROM Validos AS v WHERE v.IdPedido = d.IdPedido)
        GROUP BY d.IdPedido
    ), Perfil AS
    (
        SELECT v.IdCliente,
               COUNT(DISTINCT v.IdPedido) AS NumeroPedidos,
               MAX(v.FechaPedido)         AS UltimaCompra,
               SUM(n.Neto)                AS Monto
        FROM Validos AS v
        INNER JOIN NetoPedido AS n ON n.IdPedido = v.IdPedido
        GROUP BY v.IdCliente
    )
    SELECT
        @FechaCorte                                               AS FechaCorte,
        c.IdCliente,
        CAST(c.FechaRegistro AS DATE)                             AS FechaRegistro,
        DATEDIFF(DAY, CAST(c.FechaRegistro AS DATE), @FechaCorte) AS DiasDesdeRegistro,
        DATEDIFF(DAY, CAST(pf.UltimaCompra AS DATE), @FechaCorte) AS DiasDesdeUltimaCompra,
        ISNULL(pf.NumeroPedidos, 0)                               AS NumeroPedidos,
        CAST(ISNULL(pf.Monto, 0) AS DECIMAL(28,2))                AS MontoAcumulado
    FROM dbo.CLIENTES AS c
    LEFT JOIN Perfil AS pf ON pf.IdCliente = c.IdCliente
    WHERE c.FechaRegistro < @Fin
    ORDER BY c.IdCliente;
END;
GO

/* =====================================================================
   A4 - Canasta de productos (pares de SKU)
   Granularidad: una fila por par NO ORDENADO de SKU distintos que
   aparecen juntos en al menos @MinPedidos pedidos validos.
   Clave: (SKU_A, SKU_B) con SKU_A < SKU_B en orden binario (BIN2), que
   no depende de la intercalacion del servidor: A-B y B-A no se duplican.
   Se cuenta presencia (DISTINCT IdPedido, SKU), no unidades: un pedido
   con 3 SKU aporta 3 pares aunque una linea tenga varias unidades.
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.usp_A4_CanastaParesSKU
    @Desde      DATE = NULL,
    @Hasta      DATE = NULL,
    @MinPedidos INT  = 1
AS
BEGIN
    SET NOCOUNT ON;
    IF @Desde IS NOT NULL AND @Hasta IS NOT NULL AND @Desde > @Hasta
        THROW 50001, 'Desde no puede ser posterior a Hasta.', 1;
    IF @MinPedidos IS NULL OR @MinPedidos < 1
        THROW 50001, 'MinPedidos debe ser 1 o mayor.', 1;
    DECLARE @Fin DATETIME2 = CASE WHEN @Hasta IS NULL OR @Hasta = '99991231'
        THEN NULL ELSE DATEADD(DAY, 1, CAST(@Hasta AS DATETIME2)) END;

    ;WITH SkuPedido AS
    (
        SELECT DISTINCT IdPedido, SKU
        FROM dbo.vw_VentasLinea
        WHERE (@Desde IS NULL OR FechaPedido >= @Desde)
          AND (@Fin   IS NULL OR FechaPedido <  @Fin)
    )
    SELECT
        a.SKU                      AS SKU_A,
        b.SKU                      AS SKU_B,
        COUNT(DISTINCT a.IdPedido) AS PedidosConPar
    FROM SkuPedido AS a
    INNER JOIN SkuPedido AS b
            ON b.IdPedido = a.IdPedido
           AND a.SKU COLLATE Latin1_General_BIN2 < b.SKU COLLATE Latin1_General_BIN2
    GROUP BY a.SKU, b.SKU
    HAVING COUNT(DISTINCT a.IdPedido) >= @MinPedidos
    ORDER BY PedidosConPar DESC,
             a.SKU COLLATE Latin1_General_BIN2,
             b.SKU COLLATE Latin1_General_BIN2;
END;
GO

/* =====================================================================
   A5 - Calidad de datos
   Granularidad: una fila por control. Clave: IdControl.
   Columnas: poblacion evaluada, registros evaluados, registros con
   incidencia y porcentaje = incidencias*100/evaluados (NULL si no hay
   denominador). ProtegidoPor nombra la restriccion que impide el error
   (NULL = ninguna lo impide; el control es la unica defensa).
   Un 0 es valido cuando una restriccion previene el error.

   Controles y poblacion:
    1 SKU duplicado          : todas las variantes. Incidencia = variante
                               cuyo SKU normalizado (UPPER+TRIM) aparece
                               mas de una vez.
    2 Categoria ausente      : todos los productos. Incidencia = IdCategoria
                               NULL o sin fila en CATEGORIAS.
    3 Total que no concilia  : todos los pedidos. Incidencia = Subtotal <>
                               suma bruta de lineas, DescuentoTotal <> suma
                               de descuentos de lineas, o Total <> Subtotal
                               - Descuento + Envio. (El CHECK solo garantiza
                               la tercera; las dos primeras no tienen
                               restriccion.)
    4 Stock negativo         : filas de INVENTARIO. Incidencia StockActual<0.
    5 Stock vs movimientos   : filas de INVENTARIO. Incidencia = StockActual
                               distinto de la suma de MOVIMIENTOS_INVENTARIO.
    6 Pedido valido sin lineas: pedidos con EsVenta = 1 sin DETALLE_PEDIDO.
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.usp_A5_CalidadDatos
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Controles TABLE
    (
        IdControl              INT          NOT NULL PRIMARY KEY,
        Control                VARCHAR(60)  NOT NULL,
        Poblacion              VARCHAR(150) NOT NULL,
        RegistrosEvaluados     INT          NOT NULL,
        RegistrosConIncidencia INT          NOT NULL,
        ProtegidoPor           VARCHAR(150) NULL
    );

    -- 1. SKU duplicado (funcion de ventana sobre el SKU normalizado)
    INSERT INTO @Controles
    SELECT 1, 'SKU duplicado', 'Todas las variantes (VARIANTES_PRODUCTO)',
           COUNT(*),
           ISNULL(SUM(CASE WHEN x.Repeticiones > 1 THEN 1 ELSE 0 END), 0),
           'UQ_VARIANTES_PRODUCTO_SKU'
    FROM (SELECT COUNT(*) OVER (PARTITION BY UPPER(LTRIM(RTRIM(v.SKU)))) AS Repeticiones
          FROM dbo.VARIANTES_PRODUCTO AS v) AS x;

    -- 2. Producto con categoria ausente
    INSERT INTO @Controles
    SELECT 2, 'Producto con categoria ausente', 'Todos los productos (PRODUCTOS)',
           COUNT(*),
           ISNULL(SUM(CASE WHEN c.IdCategoria IS NULL THEN 1 ELSE 0 END), 0),
           'NOT NULL + FK_PRODUCTOS_CATEGORIAS'
    FROM dbo.PRODUCTOS AS p
    LEFT JOIN dbo.CATEGORIAS AS c ON c.IdCategoria = p.IdCategoria;

    -- 3. Total de pedido que no concilia con sus lineas
    INSERT INTO @Controles
    SELECT 3, 'Total de pedido que no concilia', 'Todos los pedidos, incluidos cancelados (PEDIDOS)',
           COUNT(*),
           ISNULL(SUM(CASE WHEN p.Subtotal       <> ISNULL(l.Bruto, 0)
                             OR p.DescuentoTotal <> ISNULL(l.Descuento, 0)
                             OR p.Total <> p.Subtotal - p.DescuentoTotal + p.CostoEnvio
                           THEN 1 ELSE 0 END), 0),
           NULL
    FROM dbo.PEDIDOS AS p
    LEFT JOIN
    (
        SELECT IdPedido,
               SUM(ROUND(CAST(Cantidad * PrecioUnitario    AS DECIMAL(28,4)), 2)) AS Bruto,
               SUM(ROUND(CAST(Cantidad * DescuentoUnitario AS DECIMAL(28,4)), 2)) AS Descuento
        FROM dbo.DETALLE_PEDIDO
        GROUP BY IdPedido
    ) AS l ON l.IdPedido = p.IdPedido;

    -- 4. Stock negativo
    INSERT INTO @Controles
    SELECT 4, 'Stock negativo', 'Filas de inventario (INVENTARIO)',
           COUNT(*),
           ISNULL(SUM(CASE WHEN i.StockActual < 0 THEN 1 ELSE 0 END), 0),
           'CK_INVENTARIO_StockActual'
    FROM dbo.INVENTARIO AS i;

    -- 5. Stock que no concilia con los movimientos registrados
    INSERT INTO @Controles
    SELECT 5, 'Stock que no concilia con movimientos', 'Filas de inventario (INVENTARIO)',
           COUNT(*),
           ISNULL(SUM(CASE WHEN i.StockActual <> ISNULL(m.Neto, 0) THEN 1 ELSE 0 END), 0),
           NULL
    FROM dbo.INVENTARIO AS i
    LEFT JOIN (SELECT IdVariante, SUM(Cantidad) AS Neto
               FROM dbo.MOVIMIENTOS_INVENTARIO
               GROUP BY IdVariante) AS m ON m.IdVariante = i.IdVariante;

    -- 6. Pedido valido sin lineas
    INSERT INTO @Controles
    SELECT 6, 'Pedido valido sin lineas', 'Pedidos con EsVenta = 1',
           COUNT(*),
           ISNULL(SUM(CASE WHEN d.IdPedido IS NULL THEN 1 ELSE 0 END), 0),
           NULL
    FROM dbo.PEDIDOS AS p
    INNER JOIN dbo.ESTADOS_PEDIDO AS e ON e.NombreEstado = p.EstadoPedido
    LEFT JOIN (SELECT DISTINCT IdPedido FROM dbo.DETALLE_PEDIDO) AS d
           ON d.IdPedido = p.IdPedido
    WHERE e.EsVenta = 1;

    SELECT
        IdControl,
        Control,
        Poblacion,
        RegistrosEvaluados,
        RegistrosConIncidencia,
        CAST(RegistrosConIncidencia * 100.0 / NULLIF(RegistrosEvaluados, 0)
             AS DECIMAL(7,4)) AS PorcentajeIncidencia,   -- NULL = sin denominador
        ProtegidoPor
    FROM @Controles
    ORDER BY IdControl;
END;
GO

/* Rol de ejecucion: EXECUTE sobre las cinco extracciones, sin acceso
   directo a tablas (encadenamiento de propiedad dbo). El DBA asigna
   usuarios al rol; aqui no se crean logins ni contrasenas. */
IF DATABASE_PRINCIPAL_ID('rol_extracciones_analiticas') IS NULL
    CREATE ROLE rol_extracciones_analiticas;
GO
GRANT EXECUTE ON OBJECT::dbo.usp_A1_DetalleVentas          TO rol_extracciones_analiticas;
GRANT EXECUTE ON OBJECT::dbo.usp_A2_SerieMensualCategoria  TO rol_extracciones_analiticas;
GRANT EXECUTE ON OBJECT::dbo.usp_A3_PerfilClientesCorte    TO rol_extracciones_analiticas;
GRANT EXECUTE ON OBJECT::dbo.usp_A4_CanastaParesSKU        TO rol_extracciones_analiticas;
GRANT EXECUTE ON OBJECT::dbo.usp_A5_CalidadDatos           TO rol_extracciones_analiticas;
GO

PRINT 'Script 06b ejecutado: extracciones A1-A5 y rol creados.';
GO
