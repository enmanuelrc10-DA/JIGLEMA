/*
PROYECTO II - JIGLEMA | Punto 2: reportes comerciales R1-R10
Componente asignado a Glenda Rosales Montero. Desarrollo con asistencia IA.
Destino: SQL Server 2019. Dependencias: scripts 01-05 del repositorio.
Instala UNICAMENTE diez SP y un rol de lectura; no cambia tablas, vistas,
datos ni los SP de otros integrantes. CREATE OR ALTER permite reinstalar.

Reglas comunes:
 - Venta: vw_VentasLinea, cuyo estado tiene EsVenta=1.
 - Ingreso: Cantidad*(PrecioUnitario-DescuentoUnitario), valores historicos;
   SubtotalLinea ya contiene ese neto. No volver a restar el descuento.
 - Sin envio en ventas, ticket o rentabilidad. R10 si presenta total pagadero.
 - Producto comercial = IdProducto; SKU = IdVariante (talla/color).
 - Fechas Desde/Hasta inclusivas; NULL = sin limite. 9999-12-31 admite
   todo el ultimo dia sin provocar overflow de DATEADD.
 - Dinero numerico, DECIMAL(28,2); ticket DECIMAL(28,4), porcentaje 4 decimales.
 - Estados/categorias/marcas inactivos no borran el historial comercial.
 - No se asigna moneda: la carga original no declara su unidad monetaria.
Ejecucion y evidencia: ver Documentacion/README_reportes.md.
*/
USE JIGLEMA;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* R1: Top 5 clientes por ingreso neto. Empate: pedidos DESC, ID ASC. */
CREATE OR ALTER PROCEDURE dbo.usp_R1_TopClientes
    @Desde DATE = NULL,
    @Hasta DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @Desde IS NOT NULL AND @Hasta IS NOT NULL AND @Desde > @Hasta
        THROW 50001, 'Desde no puede ser posterior a Hasta.', 1;
    DECLARE @Fin DATETIME2 = CASE WHEN @Hasta IS NULL OR @Hasta = '99991231'
        THEN NULL ELSE DATEADD(DAY, 1, CAST(@Hasta AS DATETIME2)) END;

    SELECT TOP (5) c.IdCliente, c.NombreCompleto AS Cliente,
        CAST(SUM(CAST(v.IngresoNeto AS DECIMAL(28,2))) AS DECIMAL(28,2)) AS MontoComprado,
        COUNT(DISTINCT v.IdPedido) AS CantidadPedidos,
        COUNT(DISTINCT v.IdProducto) AS ProductosDistintos
    FROM dbo.vw_VentasLinea AS v
    INNER JOIN dbo.CLIENTES AS c ON c.IdCliente = v.IdCliente
    WHERE (@Desde IS NULL OR v.FechaPedido >= @Desde)
      AND (@Fin IS NULL OR v.FechaPedido < @Fin)
    GROUP BY c.IdCliente, c.NombreCompleto
    HAVING COUNT(DISTINCT v.IdPedido) > 0
    ORDER BY MontoComprado DESC, CantidadPedidos DESC, c.IdCliente;
END;
GO

/* R2: Matriz cliente/categoria, incluye ceros y todos los clientes.
   Columnas Categoria_<Id>_<Nombre>, unicas aun con nombres parecidos.
   SQL dinamico SOLO con IDs enteros y nombres del catalogo protegidos
   con QUOTENAME. Los parametros del usuario se aplican en SQL estatico.
   El bloque dinamico consulta temporales, evitando permisos directos
   sobre tablas para el rol de reportes (sin EXECUTE AS OWNER).
*/
CREATE OR ALTER PROCEDURE dbo.usp_R2_MatrizClienteCategoria
    @Desde DATE = NULL,
    @Hasta DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @Desde IS NOT NULL AND @Hasta IS NOT NULL AND @Desde > @Hasta
        THROW 50001, 'Desde no puede ser posterior a Hasta.', 1;
    DECLARE @Fin DATETIME2 = CASE WHEN @Hasta IS NULL OR @Hasta = '99991231'
        THEN NULL ELSE DATEADD(DAY, 1, CAST(@Hasta AS DATETIME2)) END;

    SELECT IdCliente, NombreCompleto AS Cliente INTO #Clientes FROM dbo.CLIENTES;
    SELECT IdCliente, IdCategoria,
        SUM(CAST(IngresoNeto AS DECIMAL(28,2))) AS Monto
    INTO #Importes
    FROM dbo.vw_VentasLinea
    WHERE (@Desde IS NULL OR FechaPedido >= @Desde)
      AND (@Fin IS NULL OR FechaPedido < @Fin)
    GROUP BY IdCliente, IdCategoria;

    DECLARE @Columnas NVARCHAR(MAX), @SQL NVARCHAR(MAX);
    SELECT @Columnas = STRING_AGG(CAST(
        N'CAST(COALESCE(SUM(CASE WHEN i.IdCategoria = '
        + CONVERT(NVARCHAR(11), IdCategoria)
        + N' THEN i.Monto END),0) AS DECIMAL(28,2)) AS '
        + QUOTENAME(N'Categoria_' + CONVERT(NVARCHAR(11), IdCategoria) + N'_' + NombreCategoria)
        AS NVARCHAR(MAX)), N',') WITHIN GROUP (ORDER BY IdCategoria)
    FROM dbo.CATEGORIAS;

    IF @Columnas IS NULL
    BEGIN
        SELECT IdCliente, Cliente FROM #Clientes ORDER BY IdCliente;
        RETURN;
    END;
    SET @SQL = N'SELECT c.IdCliente, c.Cliente, ' + @Columnas
        + N' FROM #Clientes AS c LEFT JOIN #Importes AS i ON i.IdCliente=c.IdCliente'
        + N' GROUP BY c.IdCliente,c.Cliente ORDER BY c.IdCliente;';
    EXEC sys.sp_executesql @SQL;
END;
GO

/* R3: 12 meses por cada marca, incluso marcas sin ventas. */
CREATE OR ALTER PROCEDURE dbo.usp_R3_VentasMensualesMarca
    @Anio INT
AS
BEGIN
    SET NOCOUNT ON;
    IF @Anio IS NULL OR @Anio NOT BETWEEN 1 AND 9998
        THROW 50001, 'Anio debe estar entre 1 y 9998.', 1;
    DECLARE @Inicio DATE = DATEFROMPARTS(@Anio,1,1);
    DECLARE @Fin DATE = DATEFROMPARTS(@Anio+1,1,1);
    ;WITH Meses AS
    (
        SELECT DATEFROMPARTS(@Anio,n.Mes,1) AS InicioMes
        FROM (VALUES(1),(2),(3),(4),(5),(6),(7),(8),(9),(10),(11),(12)) AS n(Mes)
    ), Ventas AS
    (
        SELECT IdMarca, InicioMes, SUM(CAST(IngresoNeto AS DECIMAL(28,2))) AS VentasNetas
        FROM dbo.vw_VentasLinea
        WHERE FechaPedido >= @Inicio AND FechaPedido < @Fin
        GROUP BY IdMarca, InicioMes
    )
    SELECT m.IdMarca, m.NombreMarca, x.InicioMes,
        CAST(ISNULL(v.VentasNetas,0) AS DECIMAL(28,2)) AS VentasNetas
    FROM dbo.MARCAS AS m CROSS JOIN Meses AS x
    LEFT JOIN Ventas AS v ON v.IdMarca=m.IdMarca AND v.InicioMes=x.InicioMes
    ORDER BY m.IdMarca, x.InicioMes;
END;
GO

/* R4: evolucion mensual, 12 filas. Ticket=ventas netas/pedidos distintos.
   Un mes sin pedidos tiene ventas=0, pedidos=0, ticket=NULL. */
CREATE OR ALTER PROCEDURE dbo.usp_R4_EvolucionMensual
    @Anio INT
AS
BEGIN
    SET NOCOUNT ON;
    IF @Anio IS NULL OR @Anio NOT BETWEEN 1 AND 9998
        THROW 50001, 'Anio debe estar entre 1 y 9998.', 1;
    DECLARE @Inicio DATE = DATEFROMPARTS(@Anio,1,1);
    DECLARE @Fin DATE = DATEFROMPARTS(@Anio+1,1,1);
    ;WITH Meses AS
    (
        SELECT DATEFROMPARTS(@Anio,n.Mes,1) AS InicioMes
        FROM (VALUES(1),(2),(3),(4),(5),(6),(7),(8),(9),(10),(11),(12)) AS n(Mes)
    ), Ventas AS
    (
        SELECT InicioMes, SUM(CAST(IngresoNeto AS DECIMAL(28,2))) AS VentasNetas,
            COUNT(DISTINCT IdPedido) AS Pedidos
        FROM dbo.vw_VentasLinea
        WHERE FechaPedido >= @Inicio AND FechaPedido < @Fin
        GROUP BY InicioMes
    )
    SELECT m.InicioMes,
        CAST(ISNULL(v.VentasNetas,0) AS DECIMAL(28,2)) AS VentasNetas,
        ISNULL(v.Pedidos,0) AS Pedidos,
        CAST(CAST(v.VentasNetas AS DECIMAL(28,2)) / NULLIF(v.Pedidos,0) AS DECIMAL(28,4)) AS TicketPromedio
    FROM Meses AS m LEFT JOIN Ventas AS v ON v.InicioMes=m.InicioMes
    ORDER BY m.InicioMes;
END;
GO

/* R5: dos top 10 en UNA tabla; Ranking='UNIDADES' o 'INGRESOS'.
   Empates en ambos: nombre ASC, ID ASC. Las variantes se consolidan
   por producto, no compiten como productos comerciales distintos. */
CREATE OR ALTER PROCEDURE dbo.usp_R5_ProductosMasVendidos
    @Desde DATE = NULL,
    @Hasta DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @Desde IS NOT NULL AND @Hasta IS NOT NULL AND @Desde > @Hasta
        THROW 50001, 'Desde no puede ser posterior a Hasta.', 1;
    DECLARE @Fin DATETIME2 = CASE WHEN @Hasta IS NULL OR @Hasta = '99991231'
        THEN NULL ELSE DATEADD(DAY,1,CAST(@Hasta AS DATETIME2)) END;
    ;WITH Productos AS
    (
        SELECT IdProducto, NombreProducto, IdMarca, NombreMarca, IdCategoria, NombreCategoria,
            SUM(CAST(Cantidad AS BIGINT)) AS Unidades,
            CAST(SUM(CAST(IngresoNeto AS DECIMAL(28,2))) AS DECIMAL(28,2)) AS IngresoNeto
        FROM dbo.vw_VentasLinea
        WHERE (@Desde IS NULL OR FechaPedido >= @Desde)
          AND (@Fin IS NULL OR FechaPedido < @Fin)
        GROUP BY IdProducto,NombreProducto,IdMarca,NombreMarca,IdCategoria,NombreCategoria
    ), Posiciones AS
    (
        SELECT *, ROW_NUMBER() OVER(ORDER BY Unidades DESC,NombreProducto,IdProducto) AS PorUnidades,
            ROW_NUMBER() OVER(ORDER BY IngresoNeto DESC,NombreProducto,IdProducto) AS PorIngresos
        FROM Productos
    )
    SELECT CAST('UNIDADES' AS VARCHAR(8)) AS Ranking, PorUnidades AS Posicion,
        IdProducto,NombreProducto,IdMarca,NombreMarca,IdCategoria,NombreCategoria,Unidades,IngresoNeto
    FROM Posiciones WHERE PorUnidades<=10
    UNION ALL
    SELECT CAST('INGRESOS' AS VARCHAR(8)), PorIngresos,
        IdProducto,NombreProducto,IdMarca,NombreMarca,IdCategoria,NombreCategoria,Unidades,IngresoNeto
    FROM Posiciones WHERE PorIngresos<=10
    ORDER BY Ranking DESC,Posicion;
END;
GO

/* R6: inventario critico a nivel SKU (la unidad de control de stock).
   Incluye inactivos por defecto: siguen siendo existencias fisicas.
   La reposicion usa costo vigente; no es rentabilidad historica. */
CREATE OR ALTER PROCEDURE dbo.usp_R6_InventarioCritico
    @IdMarca INT = NULL,
    @IdCategoria INT = NULL,
    @SoloActivos BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    IF @SoloActivos IS NULL
        THROW 50001, 'SoloActivos debe ser 0 o 1.', 1;
    SELECT s.IdVariante,s.SKU,s.IdProducto,s.NombreProducto,
        s.IdMarca,s.NombreMarca,s.IdCategoria,s.NombreCategoria,s.Talla,s.Color,
        s.EstadoVariante,s.EstadoProducto,s.StockActual,s.StockMinimo,s.UnidadesFaltantes,
        CAST(s.CostoVigente AS DECIMAL(28,2)) AS CostoUnitarioReposicion,
        CAST(s.UnidadesFaltantes * CAST(s.CostoVigente AS DECIMAL(28,2)) AS DECIMAL(28,2)) AS CostoReposicion
    FROM dbo.vw_StockPorVariante AS s
    WHERE s.BajoMinimo=1
      AND (@IdMarca IS NULL OR s.IdMarca=@IdMarca)
      AND (@IdCategoria IS NULL OR s.IdCategoria=@IdCategoria)
      AND (@SoloActivos=0 OR (s.EstadoVariante='Activo' AND s.EstadoProducto='Activo'))
    ORDER BY s.UnidadesFaltantes DESC,s.SKU;
END;
GO

/* R7: rentabilidad por producto. Usa costo y precio de la linea,
   nunca costo/precio actual del catalogo. Perdidas se conservan. */
CREATE OR ALTER PROCEDURE dbo.usp_R7_RentabilidadProducto
    @Desde DATE = NULL,
    @Hasta DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @Desde IS NOT NULL AND @Hasta IS NOT NULL AND @Desde > @Hasta
        THROW 50001, 'Desde no puede ser posterior a Hasta.', 1;
    DECLARE @Fin DATETIME2 = CASE WHEN @Hasta IS NULL OR @Hasta='99991231'
        THEN NULL ELSE DATEADD(DAY,1,CAST(@Hasta AS DATETIME2)) END;
    SELECT IdProducto,NombreProducto,IdCategoria,NombreCategoria,
        SUM(CAST(Cantidad AS BIGINT)) AS Unidades,
        CAST(SUM(CAST(IngresoNeto AS DECIMAL(28,2))) AS DECIMAL(28,2)) AS IngresoNeto,
        CAST(SUM(CAST(Cantidad AS DECIMAL(18,0))*CAST(CostoUnitario AS DECIMAL(18,2))) AS DECIMAL(28,2)) AS CostoHistorico,
        CAST(CAST(SUM(CAST(IngresoNeto AS DECIMAL(28,2))) AS DECIMAL(28,2))
            - CAST(SUM(CAST(Cantidad AS DECIMAL(18,0))*CAST(CostoUnitario AS DECIMAL(18,2))) AS DECIMAL(28,2)) AS DECIMAL(28,2)) AS UtilidadBruta
    FROM dbo.vw_VentasLinea
    WHERE (@Desde IS NULL OR FechaPedido>=@Desde)
      AND (@Fin IS NULL OR FechaPedido<@Fin)
    GROUP BY IdProducto,NombreProducto,IdCategoria,NombreCategoria
    ORDER BY UtilidadBruta DESC,IdProducto;
END;
GO

/* R8: NUNCA = ninguna venta valida en toda su historia; PERIODO =
   ninguna venta valida dentro de Desde/Hasta (incluye nunca compradores).
   Un cliente con solo pendientes o cancelados sigue sin compras validas.
   En PERIODO se excluyen registros posteriores al ultimo dia solicitado.
*/
CREATE OR ALTER PROCEDURE dbo.usp_R8_ClientesSinCompras
    @Modo VARCHAR(7) = 'PERIODO',
    @Desde DATE = NULL,
    @Hasta DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @Modo IS NULL OR @Modo NOT IN ('NUNCA','PERIODO')
        THROW 50001, 'Modo debe ser NUNCA o PERIODO.', 1;
    IF @Desde IS NOT NULL AND @Hasta IS NOT NULL AND @Desde>@Hasta
        THROW 50001, 'Desde no puede ser posterior a Hasta.', 1;
    DECLARE @Fin DATETIME2 = CASE WHEN @Hasta IS NULL OR @Hasta='99991231'
        THEN NULL ELSE DATEADD(DAY,1,CAST(@Hasta AS DATETIME2)) END;
    SELECT c.IdCliente,c.NombreCompleto AS Cliente,c.FechaRegistro,c.Estado
    FROM dbo.CLIENTES AS c
    WHERE (@Modo='NUNCA' OR @Fin IS NULL OR c.FechaRegistro<@Fin)
      AND NOT EXISTS
      (
          SELECT 1 FROM dbo.PEDIDOS AS p
          INNER JOIN dbo.ESTADOS_PEDIDO AS e ON e.NombreEstado=p.EstadoPedido
          WHERE p.IdCliente=c.IdCliente AND e.EsVenta=1
            AND (@Modo='NUNCA' OR @Desde IS NULL OR p.FechaPedido>=@Desde)
            AND (@Modo='NUNCA' OR @Fin IS NULL OR p.FechaPedido<@Fin)
      )
    ORDER BY c.IdCliente;
END;
GO

/* R9: variacion contra el mes CALENDARIO anterior, incluso enero contra
   diciembre del anio anterior. Se generan 13 meses antes de aplicar LAG.
   Si no existe ninguna venta anterior al inicio del mes: sin base, NULL.
   Si el mes previo es cero pero existe historia: diferencia numerica;
   porcentaje=NULL por denominador cero. No se llama crecimiento infinito.
*/
CREATE OR ALTER PROCEDURE dbo.usp_R9_ComparacionMensual
    @Anio INT
AS
BEGIN
    SET NOCOUNT ON;
    IF @Anio IS NULL OR @Anio NOT BETWEEN 1 AND 9998
        THROW 50001, 'Anio debe estar entre 1 y 9998.', 1;
    DECLARE @Inicio DATE=DATEFROMPARTS(@Anio,1,1);
    DECLARE @Fin DATE=DATEFROMPARTS(@Anio+1,1,1);
    DECLARE @Previo DATE=CASE WHEN @Anio=1 THEN @Inicio ELSE DATEADD(MONTH,-1,@Inicio) END;
    DECLARE @PrimeraVenta DATETIME2=(SELECT MIN(FechaPedido) FROM dbo.vw_VentasLinea);
    ;WITH Meses AS
    (
        SELECT DATEADD(MONTH,CASE WHEN @Anio=1 AND n.Desfase=-1 THEN 0 ELSE n.Desfase END,@Inicio) AS InicioMes
        FROM (VALUES(-1),(0),(1),(2),(3),(4),(5),(6),(7),(8),(9),(10),(11)) AS n(Desfase)
        WHERE @Anio>1 OR n.Desfase>=0
    ), Ventas AS
    (
        SELECT InicioMes,SUM(CAST(IngresoNeto AS DECIMAL(28,2))) AS VentasNetas
        FROM dbo.vw_VentasLinea
        WHERE FechaPedido>=@Previo AND FechaPedido<@Fin
        GROUP BY InicioMes
    ), Serie AS
    (
        SELECT m.InicioMes,CAST(ISNULL(v.VentasNetas,0) AS DECIMAL(28,2)) AS VentasNetas
        FROM Meses AS m LEFT JOIN Ventas AS v ON v.InicioMes=m.InicioMes
    ), Comparacion AS
    (
        SELECT *,LAG(VentasNetas) OVER(ORDER BY InicioMes) AS VentasMesAnterior
        FROM Serie
    )
    SELECT InicioMes,VentasNetas,
        CASE WHEN @PrimeraVenta<InicioMes THEN VentasMesAnterior END AS VentasMesAnterior,
        CAST(CASE WHEN @PrimeraVenta<InicioMes THEN VentasNetas-VentasMesAnterior END AS DECIMAL(28,2)) AS VariacionAbsoluta,
        CAST(CASE WHEN @PrimeraVenta<InicioMes
            THEN (VentasNetas-VentasMesAnterior)/NULLIF(VentasMesAnterior,0)*100
            END AS DECIMAL(28,4)) AS VariacionPorcentual
    FROM Comparacion WHERE InicioMes>=@Inicio
    ORDER BY InicioMes;
END;
GO

/* R10: una fila por pedido; total pagadero incluye envio, ventas netas
   no. Las lineas se agregan ANTES del JOIN: encabezados no se duplican.
   Sin filtro incluye pendientes y cancelados, aunque no sean ventas. */
CREATE OR ALTER PROCEDURE dbo.usp_R10_ResumenPedidos
    @Desde DATE = NULL,
    @Hasta DATE = NULL,
    @Estado VARCHAR(20) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @Desde IS NOT NULL AND @Hasta IS NOT NULL AND @Desde>@Hasta
        THROW 50001, 'Desde no puede ser posterior a Hasta.', 1;
    IF @Estado IS NOT NULL AND NOT EXISTS
        (SELECT 1 FROM dbo.ESTADOS_PEDIDO WHERE NombreEstado=@Estado)
        THROW 50001, 'Estado no existe en ESTADOS_PEDIDO.', 1;
    DECLARE @Fin DATETIME2=CASE WHEN @Hasta IS NULL OR @Hasta='99991231'
        THEN NULL ELSE DATEADD(DAY,1,CAST(@Hasta AS DATETIME2)) END;
    ;WITH Lineas AS
    (
        SELECT d.IdPedido,COUNT(*) AS NumeroLineas
        FROM dbo.DETALLE_PEDIDO AS d
        INNER JOIN dbo.PEDIDOS AS p ON p.IdPedido=d.IdPedido
        WHERE (@Desde IS NULL OR p.FechaPedido>=@Desde)
          AND (@Fin IS NULL OR p.FechaPedido<@Fin)
          AND (@Estado IS NULL OR p.EstadoPedido=@Estado)
        GROUP BY d.IdPedido
    )
    SELECT p.IdPedido,c.IdCliente,c.NombreCompleto AS Cliente,p.FechaPedido,
        p.EstadoPedido AS Estado,ISNULL(l.NumeroLineas,0) AS NumeroLineas,
        CAST(p.Subtotal AS DECIMAL(28,2)) AS Subtotal,
        CAST(p.DescuentoTotal AS DECIMAL(28,2)) AS DescuentoTotal,
        CAST(p.CostoEnvio AS DECIMAL(28,2)) AS CostoEnvio,
        CAST(p.Total AS DECIMAL(28,2)) AS Total
    FROM dbo.PEDIDOS AS p
    INNER JOIN dbo.CLIENTES AS c ON c.IdCliente=p.IdCliente
    LEFT JOIN Lineas AS l ON l.IdPedido=p.IdPedido
    WHERE (@Desde IS NULL OR p.FechaPedido>=@Desde)
      AND (@Fin IS NULL OR p.FechaPedido<@Fin)
      AND (@Estado IS NULL OR p.EstadoPedido=@Estado)
    ORDER BY p.FechaPedido,p.IdPedido;
END;
GO

/* Rol separado, EXECUTE sobre estos diez SP; no acceso directo a tablas.
   El DBA asigna usuarios al rol. No se crean logins ni contrasenas. */
IF DATABASE_PRINCIPAL_ID('rol_reportes_comerciales') IS NULL
    CREATE ROLE rol_reportes_comerciales;
GO
GRANT EXECUTE ON OBJECT::dbo.usp_R1_TopClientes TO rol_reportes_comerciales;
GRANT EXECUTE ON OBJECT::dbo.usp_R2_MatrizClienteCategoria TO rol_reportes_comerciales;
GRANT EXECUTE ON OBJECT::dbo.usp_R3_VentasMensualesMarca TO rol_reportes_comerciales;
GRANT EXECUTE ON OBJECT::dbo.usp_R4_EvolucionMensual TO rol_reportes_comerciales;
GRANT EXECUTE ON OBJECT::dbo.usp_R5_ProductosMasVendidos TO rol_reportes_comerciales;
GRANT EXECUTE ON OBJECT::dbo.usp_R6_InventarioCritico TO rol_reportes_comerciales;
GRANT EXECUTE ON OBJECT::dbo.usp_R7_RentabilidadProducto TO rol_reportes_comerciales;
GRANT EXECUTE ON OBJECT::dbo.usp_R8_ClientesSinCompras TO rol_reportes_comerciales;
GRANT EXECUTE ON OBJECT::dbo.usp_R9_ComparacionMensual TO rol_reportes_comerciales;
GRANT EXECUTE ON OBJECT::dbo.usp_R10_ResumenPedidos TO rol_reportes_comerciales;
GO
