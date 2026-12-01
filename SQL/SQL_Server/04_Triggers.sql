/*
=====================================================================
PROYECTO II - INTRODUCCION AL ANALISIS DE DATOS
Script 04: Triggers  (base de datos JIGLEMA, tienda de ropa)

Requiere: 01, 02 y 03 ejecutados.
Re-ejecutable: usa CREATE OR ALTER (SQL Server 2016 SP1 o superior).

TRIGGERS Y JUSTIFICACION
  1) trg_PRODUCTOS_Auditoria  (AFTER UPDATE, multifila)
     Registra en AUDITORIA_CAMBIOS UNA fila por cada producto cuyo
     nombre, marca, categoria, costo, precio o estado cambio, con valor
     anterior, valor nuevo, fecha y usuario. Es la evidencia de quien
     cambio un precio y cuando; las ventas pasadas no se alteran
     porque cada linea guarda su propio precio y costo.
     Funciona con UPDATE de una o de muchas filas en una sola
     instruccion (set-based, sin cursores).
     Usuario: siempre se guarda el login de SQL Server (LoginSQL). Si la
     aplicacion informa su usuario con
         EXEC sp_set_session_context @key = N'IdUsuario', @value = <id>;
     tambien se guarda IdUsuario (solo si existe en USUARIOS).

  2) trg_HISTORIAL_Inmutable  (INSTEAD OF UPDATE, DELETE)
     HISTORIAL_ESTADOS_PEDIDO es la bitacora de quien cambio el estado
     de un pedido y cuando. No se corrige ni se borra: un error se
     compensa con un nuevo cambio de estado.

  3) trg_MOVIMIENTOS_Inmutable  (INSTEAD OF UPDATE, DELETE)
     MOVIMIENTOS_INVENTARIO respalda la conciliacion del stock. Un
     movimiento mal registrado se compensa con un ajuste, nunca se
     edita ni se borra.

  Los triggers 2 y 3 aplican la misma regla de integridad a dos
  bitacoras; ninguno de los SP del proyecto actualiza ni borra esas
  tablas (solo insertan).
=====================================================================
*/

USE JIGLEMA;
GO

/* =====================================================================
   TRIGGER 1: auditoria multifila de PRODUCTOS
   ===================================================================== */

--Este trigger se dispara cuando hay un cambio en los productos

CREATE OR ALTER TRIGGER dbo.trg_PRODUCTOS_Auditoria
ON dbo.PRODUCTOS
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM inserted)
        RETURN;

    INSERT INTO dbo.AUDITORIA_CAMBIOS
        (IdUsuario, TablaAfectada, IdRegistro, TipoOperacion, Descripcion,
         ValoresAnteriores, ValoresNuevos)
    SELECT
        u.IdUsuario,
        'PRODUCTOS',
        CAST(i.IdProducto AS VARCHAR(100)),
        'UPDATE',
        'Cambio en producto',
        CONCAT('Nombre=', d.Nombre,
               '; IdMarca=', d.IdMarca,
               '; IdCategoria=', d.IdCategoria,
               '; Costo=', d.Costo,
               '; PrecioVenta=', d.PrecioVenta,
               '; Estado=', d.Estado),
        CONCAT('Nombre=', i.Nombre,
               '; IdMarca=', i.IdMarca,
               '; IdCategoria=', i.IdCategoria,
               '; Costo=', i.Costo,
               '; PrecioVenta=', i.PrecioVenta,
               '; Estado=', i.Estado)
    FROM inserted AS i
    INNER JOIN deleted AS d ON d.IdProducto = i.IdProducto
    LEFT JOIN dbo.USUARIOS AS u
           ON u.IdUsuario = TRY_CAST(SESSION_CONTEXT(N'IdUsuario') AS INT)
    -- solo filas donde cambio algo auditable (comparacion segura con NULL)
    WHERE NOT EXISTS (SELECT d.Nombre, d.IdMarca, d.IdCategoria,
                             d.Costo, d.PrecioVenta, d.Estado
                      INTERSECT
                      SELECT i.Nombre, i.IdMarca, i.IdCategoria,
                             i.Costo, i.PrecioVenta, i.Estado);
END;
GO

/* =====================================================================
   TRIGGER 2: el historial de estados de pedidos no se modifica ni borra
   ===================================================================== */

--- garantiza que los registros históricos de pedidos no puedan modificarse ni eliminarse.

CREATE OR ALTER TRIGGER dbo.trg_HISTORIAL_Inmutable
ON dbo.HISTORIAL_ESTADOS_PEDIDO
INSTEAD OF UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    THROW 50004, 'El historial de estados es de solo lectura: no se puede modificar ni borrar. Registre un nuevo cambio de estado.', 1;
END;
GO

/* =====================================================================
   TRIGGER 3: los movimientos de inventario no se modifican ni borran
   ===================================================================== */

----- garantiza que los registros de movimientos de inventario no puedan modificarse ni eliminarse.

CREATE OR ALTER TRIGGER dbo.trg_MOVIMIENTOS_Inmutable
ON dbo.MOVIMIENTOS_INVENTARIO
INSTEAD OF UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    THROW 50004, 'Los movimientos de inventario son de solo lectura: no se pueden modificar ni borrar. Compense con un ajuste.', 1;
END;
GO

PRINT 'Script 04 ejecutado: 3 triggers creados en JIGLEMA.';
GO
