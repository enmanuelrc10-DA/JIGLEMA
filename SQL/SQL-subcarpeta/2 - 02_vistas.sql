/*
=====================================================================
PROYECTO II - INTRODUCCION AL ANALISIS DE DATOS
Script 02: Vistas  (base de datos JIGLEMA, tienda de ropa)

Requiere: 01_esquema_indices.sql ejecutado.
Re-ejecutable: usa CREATE OR ALTER (SQL Server 2016 SP1 o superior).

Las vistas son objetos auxiliares: NO sustituyen a los SP. Cada una
define UNA sola vez una regla que luego reutilizan varios SP.

  vw_VentasLinea         -> que cuenta como venta y como se mide una linea
  vw_StockPorVariante    -> stock actual, minimo, faltante y costo de reponer
  vw_PromocionesVigentes -> que promociones aplican hoy

Reutilizacion prevista (se confirma en los scripts 03 y 06):
  vw_VentasLinea         : R1, R2, R3, R4, R5, R7, R9, A1, A2, A3, A4
  vw_StockPorVariante    : R6, SP de stock bajo minimo, disponibilidad
                           del catalogo, A5 (stock negativo)
  vw_PromocionesVigentes : SP de catalogo (ofertas), SP de carrito
=====================================================================
*/

USE JIGLEMA;
GO

/* =====================================================================
   VISTA 1: vw_VentasLinea
   Una fila por linea vendida de un pedido que cuenta como venta.

   Regla de venta: el estado del pedido tiene EsVenta = 1
   (Confirmado o posterior). Quedan fuera Pendiente y Cancelado.

   IngresoNeto = SubtotalLinea = Cantidad * (PrecioUnitario -
   DescuentoUnitario). No incluye el envio (CostoEnvio es del pedido).
   Precio, costo y descuento son los historicos de la venta.
   ===================================================================== */

   --- Esta vista dice si es venta o no basado en el estado detalla cada venta en linea por cada una de sus caracteristicas y saca la informacion en sola vista
   ---- es como la vista de sales 

CREATE OR ALTER VIEW dbo.vw_VentasLinea
AS
SELECT
    p.IdPedido,
    d.IdDetalle,
    p.FechaPedido,
    CAST(p.FechaPedido AS DATE)  FechaVenta,
    DATEFROMPARTS(YEAR(p.FechaPedido),
	MONTH(p.FechaPedido), 1) InicioMes,
    p.IdCliente,
    p.EstadoPedido,
    v.IdVariante,
    v.SKU,
    v.Talla,
    v.Color,
    pr.IdProducto,
    pr.Nombre NombreProducto,
    m.IdMarca,
    m.NombreMarca,
    c.IdCategoria,
    c.NombreCategoria,
    d.Cantidad,
    d.PrecioUnitario,
    d.CostoUnitario,
    d.DescuentoUnitario,
    d.IdProductoPromocion,
    d.SubtotalLinea IngresoNeto,
    CAST(d.Cantidad * d.CostoUnitario AS DECIMAL(12,2)) CostoTotal,
    CAST(d.SubtotalLinea - d.Cantidad * d.CostoUnitario
         AS DECIMAL(12,2))  UtilidadBruta
FROM dbo.PEDIDOS AS p
INNER JOIN dbo.ESTADOS_PEDIDO       AS e  ON e.NombreEstado = p.EstadoPedido
INNER JOIN dbo.DETALLE_PEDIDO       AS d  ON d.IdPedido     = p.IdPedido
INNER JOIN dbo.VARIANTES_PRODUCTO   AS v  ON v.IdVariante   = d.IdVariante
INNER JOIN dbo.PRODUCTOS            AS pr ON pr.IdProducto  = v.IdProducto
INNER JOIN dbo.MARCAS               AS m  ON m.IdMarca      = pr.IdMarca
INNER JOIN dbo.CATEGORIAS           AS c  ON c.IdCategoria  = pr.IdCategoria
WHERE e.EsVenta = 1;
GO




/* =====================================================================
   VISTA 2: vw_StockPorVariante
   Una fila por variante (SKU) con su inventario.

   Regla de stock critico: StockActual < StockMinimo (estrictamente
   menor). UnidadesFaltantes = StockMinimo - StockActual (0 si no esta
   bajo el minimo). CostoReposicion = UnidadesFaltantes * Costo vigente
   del producto (costo ESTIMADO, no historico).
   ===================================================================== */

---Esta vista ayuda a saber cuanto de cada producto por variante hay en el inventario dependiendo de cada variante

CREATE OR ALTER VIEW dbo.vw_StockPorVariante
AS
SELECT
    v.IdVariante,
    v.SKU,
    v.Talla,
    v.Color,
    v.Estado  EstadoVariante,
    pr.IdProducto,
    pr.Nombre NombreProducto,
    pr.Estado EstadoProducto,
    pr.Costo  CostoVigente,
    pr.PrecioVenta  PrecioVigente,
    m.IdMarca,
    m.NombreMarca,
    c.IdCategoria,
    c.NombreCategoria,
    i.StockActual,
    i.StockMinimo,
    CASE WHEN i.StockActual < i.StockMinimo
         THEN 1 ELSE 0 END  BajoMinimo,
    CASE WHEN i.StockActual < i.StockMinimo
         THEN i.StockMinimo - i.StockActual
         ELSE 0 END  UnidadesFaltantes,
    CAST(CASE WHEN i.StockActual < i.StockMinimo
              THEN (i.StockMinimo - i.StockActual) * pr.Costo
              ELSE 0 END AS DECIMAL(12,2)) CostoReposicion
FROM dbo.VARIANTES_PRODUCTO AS v
INNER JOIN dbo.INVENTARIO   AS i  ON i.IdVariante  = v.IdVariante
INNER JOIN dbo.PRODUCTOS    AS pr ON pr.IdProducto = v.IdProducto
INNER JOIN dbo.MARCAS       AS m  ON m.IdMarca     = pr.IdMarca
INNER JOIN dbo.CATEGORIAS   AS c  ON c.IdCategoria = pr.IdCategoria;
GO

/* =====================================================================
   VISTA 3: vw_PromocionesVigentes
   Una fila por producto con una promocion vigente HOY.

   Regla de vigencia: la promocion esta Activa y la fecha actual cae
   entre FechaInicio y FechaFin (ambas inclusive).

   Politica: las promociones NO se combinan. Si un producto tiene mas
   de una vigente, el SP que calcula el precio debe elegir una (la de
   mayor descuento por unidad) y guardar su IdProductoPromocion en la
   linea. Esa regla se implementa en los SP del script 03.
   ===================================================================== */


---Esta vista nos dice que promociones hay vigentes,  para mostrar e a los clientes aquellas que solo estan vigentes

CREATE OR ALTER VIEW dbo.vw_PromocionesVigentes
AS
SELECT
    pp.IdProductoPromocion,
    pp.IdProducto,
    pm.IdPromocion,
    pm.NombrePromocion,
    pm.TipoDescuento,
    pm.ValorDescuento,
    pm.FechaInicio,
    pm.FechaFin
FROM dbo.PRODUCTOS_PROMOCIONES AS pp
INNER JOIN dbo.PROMOCIONES     AS pm ON pm.IdPromocion = pp.IdPromocion
WHERE pm.Estado = 'Activo'
  AND CAST(SYSDATETIME() AS DATE) BETWEEN pm.FechaInicio AND pm.FechaFin;
GO

PRINT 'Script 02 ejecutado: 3 vistas creadas en JIGLEMA.';
GO