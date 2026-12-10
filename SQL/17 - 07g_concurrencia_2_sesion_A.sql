/* JIGLEMA | Punto 4. Concurrencia, paso 2: SESION A (ventana 1).
   Compra la ultima unidad. @DemoraPrueba hace que, con el stock YA
   bloqueado (UPDLOCK, HOLDLOCK), espere 15 segundos antes de validar y
   confirmar. En ese intervalo ejecutar 07g_concurrencia_3_sesion_B.sql
   en otra ventana. Resultado esperado de A: compra aceptada.
*/
USE JIGLEMA;
GO
SET NOCOUNT ON;
DECLARE @Cli INT = (SELECT IdCliente FROM dbo.CLIENTES WHERE Identificacion = '1-1592-2176'),
        @Sistema INT = (SELECT IdUsuario FROM dbo.USUARIOS WHERE Correo = 'sistema@jiglema.test'),
        @Metodo INT = (SELECT IdMetodoPago FROM dbo.METODOS_PAGO WHERE NombreMetodo = 'Tarjeta'),
        @Dir INT, @Pedido INT, @Inicio DATETIME2 = SYSDATETIME();
SELECT @Dir = MIN(IdDireccion) FROM dbo.DIRECCIONES_CLIENTE WHERE IdCliente = @Cli AND Estado = 'Activo';
BEGIN TRY
    EXEC dbo.usp_Pedido_Comprar @IdCliente = @Cli, @IdDireccion = @Dir, @IdMetodoPago = @Metodo,
         @IdUsuario = @Sistema, @IdPedido = @Pedido OUTPUT, @DemoraPrueba = '00:00:15';
    SELECT 'Sesion A' AS Sesion, 'Compra aceptada' AS Resultado, @Pedido AS IdPedido,
           DATEDIFF(SECOND, @Inicio, SYSDATETIME()) AS SegundosTranscurridos;
END TRY
BEGIN CATCH
    SELECT 'Sesion A' AS Sesion, CONCAT('Rechazada ', ERROR_NUMBER(), ': ', ERROR_MESSAGE()) AS Resultado,
           NULL AS IdPedido, DATEDIFF(SECOND, @Inicio, SYSDATETIME()) AS SegundosTranscurridos;
END CATCH;
GO
