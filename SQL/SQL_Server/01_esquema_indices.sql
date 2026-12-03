/*
=====================================================================
PROYECTO II - INTRODUCCION AL ANALISIS DE DATOS
Script 01: Esquema e indices  (base de datos JIGLEMA, tienda de ropa)

Integrantes:
  Emmanuel Ramirez Campos
  Glenda Rosales Montero
  Jimena Vargas Bolanos

Notas de diseno:
  - El script es re-ejecutable: ELIMINA y vuelve a crear la base JIGLEMA.
    Usar solo en entornos de desarrollo/prueba.
  - Solo contiene DDL. Los datos (incluidos los catalogos de estados y
    transiciones) se cargan mediante SP en el script 05.
  - Archivo en ASCII puro (sin tildes ni enie) para evitar problemas de
    codificacion en SSMS / sqlcmd / Git.
  - Una linea de pedido guarda precio, costo y descuento historicos.
    Ingreso de la linea = Cantidad * (PrecioUnitario - DescuentoUnitario).
  - Politica de descuentos: una linea admite como maximo UNA promocion
    (DETALLE_PEDIDO.IdProductoPromocion). Las promociones no se combinan.
  - Politica de baja: se usa Estado 'Activo'/'Inactivo'; no se borran
    registros que tengan historial.
=====================================================================
*/

USE master;
GO

IF DB_ID('JIGLEMA') IS NOT NULL
BEGIN
    ALTER DATABASE JIGLEMA SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE JIGLEMA;
END;
GO

CREATE DATABASE JIGLEMA;
GO

USE JIGLEMA;
GO

-- Necesarios para indices filtrados
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

/* =====================================================================
   1. CATALOGO: MARCAS, CATEGORIAS, PRODUCTOS, IMAGENES, VARIANTES (SKU)
   ===================================================================== */

---MARCAS

/*
Tiene solo 3 columnas, id marca es el primary key, el nombre de la marca debe ser unico y  el estado debe estar en activo en inactivo
*/

CREATE TABLE dbo.MARCAS
(
    IdMarca     INT IDENTITY(1,1) NOT NULL,
    NombreMarca VARCHAR(80) NOT NULL,
    Estado      VARCHAR(10) NOT NULL --Pequeno para almacenar menos datps
        CONSTRAINT DF_MARCAS_Estado DEFAULT 'Activo', --Si no le ponen nada es activo

    CONSTRAINT PK_MARCAS PRIMARY KEY (IdMarca), --- Id Marca es primary Key y se genera de 1 en 1
    CONSTRAINT UQ_MARCAS_NombreMarca UNIQUE (NombreMarca), -- El nombre de Marca no se puede repetir
    CONSTRAINT CK_MARCAS_Estado CHECK (Estado IN ('Activo', 'Inactivo')) --El cliente solo puede ser actico o incativo
);
GO

--CATEGORIAS

-- Igual que marcas, esta tiene 3 columnas y tiene similares restricciones

CREATE TABLE dbo.CATEGORIAS
(
    IdCategoria     INT IDENTITY(1,1) NOT NULL, --es primary Key y se genera de 1 en 1
    NombreCategoria VARCHAR(80) NOT NULL, --no se puede repetir
    Estado          VARCHAR(10) NOT NULL --Si no le ponen nada es activo
        CONSTRAINT DF_CATEGORIAS_Estado DEFAULT 'Activo', 
---Los contraints son:

    CONSTRAINT PK_CATEGORIAS PRIMARY KEY (IdCategoria),
    CONSTRAINT UQ_CATEGORIAS_NombreCategoria UNIQUE (NombreCategoria),
    CONSTRAINT CK_CATEGORIAS_Estado CHECK (Estado IN ('Activo', 'Inactivo'))
);
GO

-- Productos 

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

--Imagenes Productos

CREATE TABLE dbo.IMAGENES_PRODUCTOS
(
    IdImagenProducto INT IDENTITY(1,1) NOT NULL,
    IdProducto       INT NOT NULL,
    RutaImagen       VARCHAR(500) NOT NULL,
    EsPrincipal      BIT NOT NULL
        CONSTRAINT DF_IMAGENES_PRODUCTOS_EsPrincipal DEFAULT 0,
    Orden            INT NOT NULL
        CONSTRAINT DF_IMAGENES_PRODUCTOS_Orden DEFAULT 1, --El orden sirve para mostrar la imagen en orden, la primera que aparece es 1

    CONSTRAINT PK_IMAGENES_PRODUCTOS PRIMARY KEY (IdImagenProducto), 
    CONSTRAINT FK_IMAGENES_PRODUCTOS_PRODUCTOS
        FOREIGN KEY (IdProducto) REFERENCES dbo.PRODUCTOS(IdProducto), ---Toda imagen debe estar relacionada a un producto
    CONSTRAINT CK_IMAGENES_PRODUCTOS_Orden CHECK (Orden > 0) ---No puede haber orden 0
);
GO

-- Una sola imagen principal por producto
CREATE UNIQUE INDEX UX_IMAGENES_PRODUCTOS_Principal
    ON dbo.IMAGENES_PRODUCTOS (IdProducto)
    WHERE EsPrincipal = 1;
GO

--- Variantes


-- Variante = SKU vendible (producto + talla + color)
CREATE TABLE dbo.VARIANTES_PRODUCTO
(
    IdVariante INT IDENTITY(1,1) NOT NULL,
    IdProducto INT NOT NULL,
    SKU        VARCHAR(40) NOT NULL,
    Talla      VARCHAR(5) NOT NULL,
    Color      VARCHAR(30) NOT NULL,
    Estado     VARCHAR(10) NOT NULL
        CONSTRAINT DF_VARIANTES_PRODUCTO_Estado DEFAULT 'Activo',

    CONSTRAINT PK_VARIANTES_PRODUCTO PRIMARY KEY (IdVariante),
    CONSTRAINT FK_VARIANTES_PRODUCTO_PRODUCTOS
        FOREIGN KEY (IdProducto) REFERENCES dbo.PRODUCTOS(IdProducto),
    CONSTRAINT UQ_VARIANTES_PRODUCTO_SKU UNIQUE (SKU), ----EL SKU solo puede ser unico
    CONSTRAINT UQ_VARIANTES_PRODUCTO_COMBINACION
        UNIQUE (IdProducto, Talla, Color),
    -- 'Unica' permite accesorios sin talla (gorras, bolsos, cinturones)
    CONSTRAINT CK_VARIANTES_PRODUCTO_Talla
        CHECK (Talla IN ('XS', 'S', 'M', 'L', 'XL', 'XXL', 'Unica',
                         '36', '37', '38', '39', '40', '41', '42')), ---Tallas definidas al inicio, para facilidad de la base de datos
    CONSTRAINT CK_VARIANTES_PRODUCTO_Color
        CHECK (Color IN ('Negro', 'Blanco', 'Azul', 'Rojo',
                         'Gris', 'Verde', 'Beige')), ---Colores definidos para facilidad de la base de datos
    CONSTRAINT CK_VARIANTES_PRODUCTO_Estado
        CHECK (Estado IN ('Activo', 'Inactivo')) --- El chequeo de siempre, si esta activo o no 
);
GO

/* =====================================================================
   2. CLIENTES, DIRECCIONES, ROLES Y USUARIOS (personal interno)
   ===================================================================== */

--Clientes

CREATE TABLE dbo.CLIENTES
(
    IdCliente      INT IDENTITY(1,1) NOT NULL,
    Identificacion VARCHAR(20) NOT NULL,
    NombreCompleto VARCHAR(150) NOT NULL,
    Correo         VARCHAR(150) NOT NULL,
    Telefono       VARCHAR(20) NOT NULL,
    FechaRegistro  DATETIME2 NOT NULL
        CONSTRAINT DF_CLIENTES_FechaRegistro DEFAULT SYSDATETIME(),
    Estado         VARCHAR(10) NOT NULL
        CONSTRAINT DF_CLIENTES_Estado DEFAULT 'Activo',

    CONSTRAINT PK_CLIENTES PRIMARY KEY (IdCliente), ---Id Cliente es primary key
    CONSTRAINT UQ_CLIENTES_Identificacion UNIQUE (Identificacion), --Que la cedula sea unica
    CONSTRAINT UQ_CLIENTES_Correo UNIQUE (Correo), --Que no dupliquen correos
    CONSTRAINT CK_CLIENTES_Correo CHECK (Correo LIKE '%_@_%._%'), ---Que sea un correo
    CONSTRAINT CK_CLIENTES_Estado CHECK (Estado IN ('Activo', 'Inactivo'))
);
GO

--Direcciones

CREATE TABLE dbo.DIRECCIONES_CLIENTE
(
    IdDireccion     INT IDENTITY(1,1) NOT NULL, 
    IdCliente       INT NOT NULL,
    Provincia       VARCHAR(50) NOT NULL,
    Canton          VARCHAR(80) NOT NULL,
    Distrito        VARCHAR(80) NOT NULL,
    DireccionExacta VARCHAR(500) NOT NULL,
    Estado          VARCHAR(10) NOT NULL
        CONSTRAINT DF_DIRECCIONES_CLIENTE_Estado DEFAULT 'Activo',

    CONSTRAINT PK_DIRECCIONES_CLIENTE PRIMARY KEY (IdDireccion),
    CONSTRAINT FK_DIRECCIONES_CLIENTE_CLIENTES
        FOREIGN KEY (IdCliente) REFERENCES dbo.CLIENTES(IdCliente),
    -- Permite que PEDIDOS garantice que la direccion es del mismo cliente
    CONSTRAINT UQ_DIRECCIONES_CLIENTE_Cliente_Direccion
        UNIQUE (IdCliente, IdDireccion), --que no se duplique la misma direccion por cliente
    CONSTRAINT CK_DIRECCIONES_CLIENTE_Estado
        CHECK (Estado IN ('Activo', 'Inactivo')) --La regla universal 
);
GO

--Roles para los usuarios

CREATE TABLE dbo.ROLES
(
    IdRol       INT IDENTITY(1,1) NOT NULL,
    NombreRol   VARCHAR(80) NOT NULL,
    Descripcion VARCHAR(300) NULL,

    CONSTRAINT PK_ROLES PRIMARY KEY (IdRol), 
    CONSTRAINT UQ_ROLES_NombreRol UNIQUE (NombreRol)
);
GO

--Usuarios

-- Sigue validaciones similares a  clientes la contrasena es un hash oculto

CREATE TABLE dbo.USUARIOS
(
    IdUsuario      INT IDENTITY(1,1) NOT NULL,
    IdRol          INT NOT NULL,
    NombreCompleto VARCHAR(150) NOT NULL,
    Correo         VARCHAR(150) NOT NULL,
    ContrasenaHash VARCHAR(255) NOT NULL,
    Estado         VARCHAR(10) NOT NULL
        CONSTRAINT DF_USUARIOS_Estado DEFAULT 'Activo',

    CONSTRAINT PK_USUARIOS PRIMARY KEY (IdUsuario), -- Id Usuario es unico 
    CONSTRAINT FK_USUARIOS_ROLES
        FOREIGN KEY (IdRol) REFERENCES dbo.ROLES(IdRol), ---Usuarios referencia roles por id rol para saber que rol tiene cada usuario
    CONSTRAINT UQ_USUARIOS_Correo UNIQUE (Correo),
    CONSTRAINT CK_USUARIOS_Correo CHECK (Correo LIKE '%_@_%._%'), --Que sea un correo
    CONSTRAINT CK_USUARIOS_Estado CHECK (Estado IN ('Activo', 'Inactivo')) --Esta no hace falta ni comentarla es que sea un correo
);
GO

/* =====================================================================
   3. PROVEEDORES E INVENTARIO (stock por variante)
   ===================================================================== */


--Proveedores

CREATE TABLE dbo.PROVEEDORES
(
    IdProveedor     INT IDENTITY(1,1) NOT NULL,
    NombreProveedor VARCHAR(150) NOT NULL,
    Identificacion  VARCHAR(30) NOT NULL,
    Telefono        VARCHAR(20) NOT NULL,
    Correo          VARCHAR(150) NULL,
    Estado          VARCHAR(10) NOT NULL
        CONSTRAINT DF_PROVEEDORES_Estado DEFAULT 'Activo',

    CONSTRAINT PK_PROVEEDORES PRIMARY KEY (IdProveedor), --unico y se hace 1 a 1
    CONSTRAINT UQ_PROVEEDORES_Identificacion UNIQUE (Identificacion), --Vendor ceula fisica o juridica es IDunico
    CONSTRAINT CK_PROVEEDORES_Estado CHECK (Estado IN ('Activo', 'Inactivo'))
);
GO

--Productos Proveedores

CREATE TABLE dbo.PRODUCTOS_PROVEEDORES
(
    IdProductoProveedor     INT IDENTITY(1,1) NOT NULL,
    IdProducto              INT NOT NULL,
    IdProveedor             INT NOT NULL,
    CodigoProductoProveedor VARCHAR(50) NULL,
    CostoAdquisicion        DECIMAL(12,2) NOT NULL,
    Estado                  VARCHAR(10) NOT NULL
        CONSTRAINT DF_PRODUCTOS_PROVEEDORES_Estado DEFAULT 'Activo',

    CONSTRAINT PK_PRODUCTOS_PROVEEDORES PRIMARY KEY (IdProductoProveedor),
    CONSTRAINT FK_PRODUCTOS_PROVEEDORES_PRODUCTOS 
        FOREIGN KEY (IdProducto) REFERENCES dbo.PRODUCTOS(IdProducto),
    CONSTRAINT FK_PRODUCTOS_PROVEEDORES_PROVEEDORES
        FOREIGN KEY (IdProveedor) REFERENCES dbo.PROVEEDORES(IdProveedor),
    CONSTRAINT UQ_PRODUCTOS_PROVEEDORES UNIQUE (IdProducto, IdProveedor),
    CONSTRAINT CK_PRODUCTOS_PROVEEDORES_Costo CHECK (CostoAdquisicion >= 0), ---Costo de adquisicion debe ser mayor a 0
    CONSTRAINT CK_PRODUCTOS_PROVEEDORES_Estado
        CHECK (Estado IN ('Activo', 'Inactivo'))
);
GO

--Inventario

CREATE TABLE dbo.INVENTARIO
(
    IdInventario INT IDENTITY(1,1) NOT NULL,
    IdVariante   INT NOT NULL,
    StockActual  INT NOT NULL
        CONSTRAINT DF_INVENTARIO_StockActual DEFAULT 0,
    StockMinimo  INT NOT NULL
        CONSTRAINT DF_INVENTARIO_StockMinimo DEFAULT 5, --default es 5

    CONSTRAINT PK_INVENTARIO PRIMARY KEY (IdInventario),
    CONSTRAINT FK_INVENTARIO_VARIANTES_PRODUCTO
        FOREIGN KEY (IdVariante) REFERENCES dbo.VARIANTES_PRODUCTO(IdVariante),
    CONSTRAINT UQ_INVENTARIO_IdVariante UNIQUE (IdVariante),
    -- Ultima defensa contra sobreventa, incluso con compras simultaneas
    CONSTRAINT CK_INVENTARIO_StockActual CHECK (StockActual >= 0), --Stock no debe ser menor a 1
    CONSTRAINT CK_INVENTARIO_StockMinimo CHECK (StockMinimo >= 0) --stock debe ser minimo debe ser mayor a  0
);
GO

/* =====================================================================
   4. ESTADOS DE PEDIDO Y TRANSICIONES PERMITIDAS
      (catalogos; se cargan en el script 05)
   ===================================================================== */

   --Estados de Pedido

CREATE TABLE dbo.ESTADOS_PEDIDO
(
    NombreEstado VARCHAR(20) NOT NULL,
    Orden        TINYINT NOT NULL,
    -- 1 = el pedido en este estado cuenta como venta (confirmado o posterior)
    EsVenta      BIT NOT NULL,
    Descripcion  VARCHAR(200) NULL,

    CONSTRAINT PK_ESTADOS_PEDIDO PRIMARY KEY (NombreEstado),
    CONSTRAINT UQ_ESTADOS_PEDIDO_Orden UNIQUE (Orden)
);
GO

--Transacciones

CREATE TABLE dbo.TRANSICIONES_ESTADO
(
    EstadoOrigen  VARCHAR(20) NOT NULL,
    EstadoDestino VARCHAR(20) NOT NULL,

    CONSTRAINT PK_TRANSICIONES_ESTADO
        PRIMARY KEY (EstadoOrigen, EstadoDestino),
    CONSTRAINT FK_TRANSICIONES_ESTADO_Origen
        FOREIGN KEY (EstadoOrigen) REFERENCES dbo.ESTADOS_PEDIDO(NombreEstado),
    CONSTRAINT FK_TRANSICIONES_ESTADO_Destino
        FOREIGN KEY (EstadoDestino) REFERENCES dbo.ESTADOS_PEDIDO(NombreEstado),
    CONSTRAINT CK_TRANSICIONES_ESTADO_Distintos
        CHECK (EstadoOrigen <> EstadoDestino)
);
GO

/* =====================================================================
   5. PAGOS: METODOS, PROMOCIONES
   ===================================================================== */


--Metodos de Pago

CREATE TABLE dbo.METODOS_PAGO
(
    IdMetodoPago INT IDENTITY(1,1) NOT NULL,
    NombreMetodo VARCHAR(80) NOT NULL,
    Descripcion  VARCHAR(300) NULL,
    Estado       VARCHAR(10) NOT NULL
        CONSTRAINT DF_METODOS_PAGO_Estado DEFAULT 'Activo',

    CONSTRAINT PK_METODOS_PAGO PRIMARY KEY (IdMetodoPago), 
    CONSTRAINT UQ_METODOS_PAGO_Nombre UNIQUE (NombreMetodo), --metodo de pago debe ser unico
    CONSTRAINT CK_METODOS_PAGO_Estado CHECK (Estado IN ('Activo', 'Inactivo')) -- la misma regla de siempre seria bueno dejar los cheques inactivos :)
);
GO

--Promociones

CREATE TABLE dbo.PROMOCIONES
(
    IdPromocion     INT IDENTITY(1,1) NOT NULL,
    NombrePromocion VARCHAR(120) NOT NULL,
    Descripcion     VARCHAR(300) NULL,
    TipoDescuento   VARCHAR(20) NOT NULL,
    ValorDescuento  DECIMAL(12,2) NOT NULL,
    FechaInicio     DATE NOT NULL,
    FechaFin        DATE NOT NULL,
    Estado          VARCHAR(10) NOT NULL
        CONSTRAINT DF_PROMOCIONES_Estado DEFAULT 'Activo', 

    CONSTRAINT PK_PROMOCIONES PRIMARY KEY (IdPromocion),
    CONSTRAINT CK_PROMOCIONES_TipoDescuento
        CHECK (TipoDescuento IN ('Porcentaje', 'MontoFijo')),
    CONSTRAINT CK_PROMOCIONES_ValorDescuento
        CHECK (
            (TipoDescuento = 'Porcentaje'
                AND ValorDescuento > 0 AND ValorDescuento <= 100)
            OR
            (TipoDescuento = 'MontoFijo' AND ValorDescuento > 0)
        ),
    CONSTRAINT CK_PROMOCIONES_Fechas CHECK (FechaFin >= FechaInicio),
    CONSTRAINT CK_PROMOCIONES_Estado CHECK (Estado IN ('Activo', 'Inactivo'))
);
GO

--Productos Promociones

CREATE TABLE dbo.PRODUCTOS_PROMOCIONES
(
    IdProductoPromocion INT IDENTITY(1,1) NOT NULL,
    IdProducto          INT NOT NULL,
    IdPromocion         INT NOT NULL,

    CONSTRAINT PK_PRODUCTOS_PROMOCIONES PRIMARY KEY (IdProductoPromocion),
    CONSTRAINT FK_PRODUCTOS_PROMOCIONES_PRODUCTOS
        FOREIGN KEY (IdProducto) REFERENCES dbo.PRODUCTOS(IdProducto),
    CONSTRAINT FK_PRODUCTOS_PROMOCIONES_PROMOCIONES
        FOREIGN KEY (IdPromocion) REFERENCES dbo.PROMOCIONES(IdPromocion),
    CONSTRAINT UQ_PRODUCTOS_PROMOCIONES UNIQUE (IdProducto, IdPromocion)
);
GO

/* =====================================================================
   6. PEDIDOS, LINEAS, HISTORIAL DE ESTADOS Y PAGOS
   ===================================================================== */


--Pedidos

CREATE TABLE dbo.PEDIDOS
(
    IdPedido    INT IDENTITY(1,1) NOT NULL,
    IdCliente   INT NOT NULL,
    IdDireccion INT NOT NULL,
    FechaPedido DATETIME2 NOT NULL
        CONSTRAINT DF_PEDIDOS_FechaPedido DEFAULT SYSDATETIME(),
    EstadoPedido VARCHAR(20) NOT NULL
        CONSTRAINT DF_PEDIDOS_EstadoPedido DEFAULT 'Pendiente',

    Subtotal       DECIMAL(12,2) NOT NULL,
    DescuentoTotal DECIMAL(12,2) NOT NULL
        CONSTRAINT DF_PEDIDOS_DescuentoTotal DEFAULT 0,
    CostoEnvio     DECIMAL(12,2) NOT NULL
        CONSTRAINT DF_PEDIDOS_CostoEnvio DEFAULT 0,
    Total          DECIMAL(12,2) NOT NULL,

    -- Copia historica de la direccion de entrega
    ProvinciaEntrega       VARCHAR(50) NOT NULL,
    CantonEntrega          VARCHAR(80) NOT NULL,
    DistritoEntrega        VARCHAR(80) NOT NULL,
    DireccionExactaEntrega VARCHAR(500) NOT NULL,

    CONSTRAINT PK_PEDIDOS PRIMARY KEY (IdPedido),
    CONSTRAINT FK_PEDIDOS_CLIENTES
        FOREIGN KEY (IdCliente) REFERENCES dbo.CLIENTES(IdCliente),
    CONSTRAINT FK_PEDIDOS_DIRECCIONES
        FOREIGN KEY (IdCliente, IdDireccion)
        REFERENCES dbo.DIRECCIONES_CLIENTE (IdCliente, IdDireccion),
    CONSTRAINT FK_PEDIDOS_ESTADOS_PEDIDO
        FOREIGN KEY (EstadoPedido)
        REFERENCES dbo.ESTADOS_PEDIDO (NombreEstado),
    CONSTRAINT CK_PEDIDOS_Subtotal CHECK (Subtotal >= 0),
    CONSTRAINT CK_PEDIDOS_DescuentoTotal
        CHECK (DescuentoTotal >= 0 AND DescuentoTotal <= Subtotal),
    CONSTRAINT CK_PEDIDOS_CostoEnvio CHECK (CostoEnvio >= 0),
    -- El total nunca es negativo y siempre concilia con sus componentes
    CONSTRAINT CK_PEDIDOS_Total
        CHECK (Total >= 0
               AND Total = ROUND(Subtotal - DescuentoTotal + CostoEnvio, 2))
);
GO


--Detalle de Pedido

CREATE TABLE dbo.DETALLE_PEDIDO
(
    IdDetalle  INT IDENTITY(1,1) NOT NULL,
    IdPedido   INT NOT NULL,
    IdVariante INT NOT NULL,

    Cantidad          INT NOT NULL,
    -- Valores historicos: no cambian si luego cambia el catalogo
    PrecioUnitario    DECIMAL(12,2) NOT NULL,
    CostoUnitario     DECIMAL(12,2) NOT NULL,
    DescuentoUnitario DECIMAL(12,2) NOT NULL
        CONSTRAINT DF_DETALLE_PEDIDO_Descuento DEFAULT 0,
    SubtotalLinea     DECIMAL(12,2) NOT NULL,

    -- Promocion aplicada (maximo una por linea; NULL = sin promocion)
    IdProductoPromocion INT NULL,

    CONSTRAINT PK_DETALLE_PEDIDO PRIMARY KEY (IdDetalle),
    CONSTRAINT FK_DETALLE_PEDIDO_PEDIDOS
        FOREIGN KEY (IdPedido) REFERENCES dbo.PEDIDOS(IdPedido),
    CONSTRAINT FK_DETALLE_PEDIDO_VARIANTES
        FOREIGN KEY (IdVariante) REFERENCES dbo.VARIANTES_PRODUCTO(IdVariante),
    CONSTRAINT FK_DETALLE_PEDIDO_PRODUCTOS_PROMOCIONES
        FOREIGN KEY (IdProductoPromocion)
        REFERENCES dbo.PRODUCTOS_PROMOCIONES (IdProductoPromocion),
    -- Un SKU aparece una sola vez por pedido (clave para A4 y R1)
    CONSTRAINT UQ_DETALLE_PEDIDO_Pedido_Variante UNIQUE (IdPedido, IdVariante),
    CONSTRAINT CK_DETALLE_PEDIDO_Cantidad CHECK (Cantidad > 0),
    CONSTRAINT CK_DETALLE_PEDIDO_Precio CHECK (PrecioUnitario >= 0),
    CONSTRAINT CK_DETALLE_PEDIDO_Costo CHECK (CostoUnitario >= 0),
    CONSTRAINT CK_DETALLE_PEDIDO_Descuento
        CHECK (DescuentoUnitario >= 0 AND DescuentoUnitario <= PrecioUnitario),
    CONSTRAINT CK_DETALLE_PEDIDO_Subtotal
        CHECK (SubtotalLinea =
               ROUND(Cantidad * (PrecioUnitario - DescuentoUnitario), 2))
);
GO

--Historial de Estados de Pedido

CREATE TABLE dbo.HISTORIAL_ESTADOS_PEDIDO
(
    IdHistorial    INT IDENTITY(1,1) NOT NULL,
    IdPedido       INT NOT NULL,
    IdUsuario      INT NOT NULL,   -- responsable del cambio
    EstadoAnterior VARCHAR(20) NULL,  -- NULL en el registro inicial
    EstadoNuevo    VARCHAR(20) NOT NULL,
    FechaCambio    DATETIME2 NOT NULL
        CONSTRAINT DF_HISTORIAL_ESTADOS_PEDIDO_Fecha DEFAULT SYSDATETIME(),
    Observacion    VARCHAR(300) NULL,

    CONSTRAINT PK_HISTORIAL_ESTADOS_PEDIDO PRIMARY KEY (IdHistorial),
    CONSTRAINT FK_HISTORIAL_ESTADOS_PEDIDO_PEDIDOS
        FOREIGN KEY (IdPedido) REFERENCES dbo.PEDIDOS(IdPedido),
    CONSTRAINT FK_HISTORIAL_ESTADOS_PEDIDO_USUARIOS
        FOREIGN KEY (IdUsuario) REFERENCES dbo.USUARIOS(IdUsuario),
    CONSTRAINT FK_HISTORIAL_ESTADOS_PEDIDO_Nuevo
        FOREIGN KEY (EstadoNuevo) REFERENCES dbo.ESTADOS_PEDIDO(NombreEstado),
    -- Solo se registran transiciones permitidas (se omite si Anterior es NULL)
    CONSTRAINT FK_HISTORIAL_ESTADOS_PEDIDO_Transicion
        FOREIGN KEY (EstadoAnterior, EstadoNuevo)
        REFERENCES dbo.TRANSICIONES_ESTADO (EstadoOrigen, EstadoDestino)
);
GO

--Pagos

CREATE TABLE dbo.PAGOS
(
    IdPago       INT IDENTITY(1,1) NOT NULL,
    IdPedido     INT NOT NULL,
    IdMetodoPago INT NOT NULL,
    FechaPago    DATETIME2 NOT NULL
        CONSTRAINT DF_PAGOS_FechaPago DEFAULT SYSDATETIME(), --fecha default la del sistema
    Monto        DECIMAL(12,2) NOT NULL,
    EstadoPago   VARCHAR(20) NOT NULL
        CONSTRAINT DF_PAGOS_Estado DEFAULT 'Pendiente',
    Referencia   VARCHAR(100) NULL,

    CONSTRAINT PK_PAGOS PRIMARY KEY (IdPago),
    CONSTRAINT FK_PAGOS_PEDIDOS
        FOREIGN KEY (IdPedido) REFERENCES dbo.PEDIDOS(IdPedido),
    CONSTRAINT FK_PAGOS_METODOS_PAGO
        FOREIGN KEY (IdMetodoPago) REFERENCES dbo.METODOS_PAGO(IdMetodoPago),
    CONSTRAINT CK_PAGOS_Monto CHECK (Monto > 0),
    CONSTRAINT CK_PAGOS_Estado
        CHECK (EstadoPago IN ('Pendiente', 'Aprobado',
                              'Rechazado', 'Reembolsado'))
);
GO

-- Un pedido tiene como maximo un pago aprobado
CREATE UNIQUE INDEX UX_PAGOS_Aprobado_Pedido
    ON dbo.PAGOS (IdPedido)
    WHERE EstadoPago = 'Aprobado';
GO

/* =====================================================================
   7. MOVIMIENTOS DE INVENTARIO (despues de PEDIDOS para poder ligarlos)
   ===================================================================== */


--Movimientos inventario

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

/* =====================================================================
   8. RESENAS Y CARRITOS
   ===================================================================== */

--Resenas

CREATE TABLE dbo.RESENAS
(
    IdResena    INT IDENTITY(1,1) NOT NULL,
    IdCliente   INT NOT NULL,
    IdProducto  INT NOT NULL,
    Calificacion INT NOT NULL,
    Comentario  VARCHAR(500) NULL,
    FechaResena DATETIME2 NOT NULL
        CONSTRAINT DF_RESENAS_FechaResena DEFAULT SYSDATETIME(), --default sistema

    CONSTRAINT PK_RESENAS PRIMARY KEY (IdResena),
    CONSTRAINT FK_RESENAS_CLIENTES
        FOREIGN KEY (IdCliente) REFERENCES dbo.CLIENTES(IdCliente),
    CONSTRAINT FK_RESENAS_PRODUCTOS
        FOREIGN KEY (IdProducto) REFERENCES dbo.PRODUCTOS(IdProducto),
    -- Regla contra duplicados: una resena por cliente y producto
    CONSTRAINT UQ_RESENAS_CLIENTE_PRODUCTO UNIQUE (IdCliente, IdProducto),
    CONSTRAINT CK_RESENAS_Calificacion CHECK (Calificacion BETWEEN 1 AND 5)
);
GO

--Carritos

CREATE TABLE dbo.CARRITOS
(
    IdCarrito           INT IDENTITY(1,1) NOT NULL,
    IdCliente           INT NULL,
    IdentificadorSesion VARCHAR(100) NULL,
    FechaCreacion       DATETIME2 NOT NULL
        CONSTRAINT DF_CARRITOS_FechaCreacion DEFAULT SYSDATETIME(), --default sistena
    FechaActualizacion  DATETIME2 NOT NULL
        CONSTRAINT DF_CARRITOS_FechaActualizacion DEFAULT SYSDATETIME(), ---default sitema
    Estado              VARCHAR(15) NOT NULL 
        CONSTRAINT DF_CARRITOS_Estado DEFAULT 'Activo',

    CONSTRAINT PK_CARRITOS PRIMARY KEY (IdCarrito),
    CONSTRAINT FK_CARRITOS_CLIENTES
        FOREIGN KEY (IdCliente) REFERENCES dbo.CLIENTES(IdCliente),
    CONSTRAINT CK_CARRITOS_Propietario
        CHECK ((IdCliente IS NOT NULL AND IdentificadorSesion IS NULL)
               OR (IdCliente IS NULL AND IdentificadorSesion IS NOT NULL)),
    CONSTRAINT CK_CARRITOS_Estado
        CHECK (Estado IN ('Activo', 'Convertido', 'Abandonado'))
);
GO

-- Un solo carrito activo por cliente (o por sesion)
CREATE UNIQUE INDEX UX_CARRITOS_Activo_Cliente
    ON dbo.CARRITOS (IdCliente)
    WHERE Estado = 'Activo' AND IdCliente IS NOT NULL;
GO

CREATE UNIQUE INDEX UX_CARRITOS_Activo_Sesion
    ON dbo.CARRITOS (IdentificadorSesion)
    WHERE Estado = 'Activo' AND IdentificadorSesion IS NOT NULL;
GO

--Dettalle Carrito

CREATE TABLE dbo.DETALLE_CARRITO
(
    IdDetalleCarrito   INT IDENTITY(1,1) NOT NULL,
    IdCarrito          INT NOT NULL,
    IdVariante         INT NOT NULL,
    Cantidad           INT NOT NULL,
    FechaAgregado      DATETIME2 NOT NULL
        CONSTRAINT DF_DETALLE_CARRITO_FechaAgregado DEFAULT SYSDATETIME(),
    FechaActualizacion DATETIME2 NOT NULL
        CONSTRAINT DF_DETALLE_CARRITO_FechaActualizacion DEFAULT SYSDATETIME(),

    CONSTRAINT PK_DETALLE_CARRITO PRIMARY KEY (IdDetalleCarrito),
    CONSTRAINT FK_DETALLE_CARRITO_CARRITOS
        FOREIGN KEY (IdCarrito) REFERENCES dbo.CARRITOS(IdCarrito),
    CONSTRAINT FK_DETALLE_CARRITO_VARIANTES
        FOREIGN KEY (IdVariante) REFERENCES dbo.VARIANTES_PRODUCTO(IdVariante),
    CONSTRAINT UQ_DETALLE_CARRITO_Carrito_Variante
        UNIQUE (IdCarrito, IdVariante),
    CONSTRAINT CK_DETALLE_CARRITO_Cantidad CHECK (Cantidad > 0)
);
GO

/* =====================================================================
   9. AUDITORIA (la llenan los triggers del script 04)
   ===================================================================== */

--Auditoria

CREATE TABLE dbo.AUDITORIA_CAMBIOS
(
    IdAuditoria INT IDENTITY(1,1) NOT NULL,
    IdUsuario   INT NULL,    -- usuario de la aplicacion, si se conoce
    -- Usuario de SQL Server que ejecuto el cambio (siempre disponible)
    LoginSQL    SYSNAME NOT NULL
        CONSTRAINT DF_AUDITORIA_CAMBIOS_Login DEFAULT SUSER_SNAME(),

    TablaAfectada VARCHAR(100) NOT NULL,
    IdRegistro    VARCHAR(100) NOT NULL,
    TipoOperacion VARCHAR(20) NOT NULL,
    Descripcion   VARCHAR(500) NULL,

    ValoresAnteriores VARCHAR(MAX) NULL,
    ValoresNuevos     VARCHAR(MAX) NULL,

    FechaOperacion DATETIME2 NOT NULL
        CONSTRAINT DF_AUDITORIA_CAMBIOS_Fecha DEFAULT SYSDATETIME(),
    DireccionIP    VARCHAR(45) NULL,

    CONSTRAINT PK_AUDITORIA_CAMBIOS PRIMARY KEY (IdAuditoria),
    CONSTRAINT FK_AUDITORIA_CAMBIOS_USUARIOS
        FOREIGN KEY (IdUsuario) REFERENCES dbo.USUARIOS(IdUsuario),
    CONSTRAINT CK_AUDITORIA_CAMBIOS_Operacion
        CHECK (TipoOperacion IN ('INSERT', 'UPDATE', 'DELETE',
                                 'LOGIN', 'LOGOUT', 'OTRO'))
);
GO

/* =====================================================================
   10. INDICES NO AGRUPADOS
   ===================================================================== */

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

PRINT 'Script 01 ejecutado: esquema e indices de JIGLEMA creados.';
GO
