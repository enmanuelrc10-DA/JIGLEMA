/* JIGLEMA | Punto 4. Concurrencia, paso 3: SESION B (ventana 2).
   Ejecutar mientras la sesion A sigue esperando. B intenta comprar la
   misma ultima unidad: queda bloqueada hasta que A confirma, luego ve el
   stock en 0 y es rechazada completa (sin pedido parcial).
   Resultado esperado de B: error 50004 y SegundosTranscurridos > 0
   (evidencia de que espero el bloqueo de A).
*/
USE JIGLEMA;
GO
SET NOCOUNT ON;
DECLARE @Cli INT = (SELECT IdCliente FROM dbo.CLIENTES WHERE Identificacion = '1-1629-2187'),
        @Sistema INT = (SELECT IdUsuario FROM dbo.USUARIOS WHERE Correo = 'sistema@jiglema.test'),
        @Metodo INT = (SELECT IdMetodoPago FROM dbo.METODOS_PAGO WHERE NombreMetodo = 'Tarjeta'),
        @Dir INT, @Pedido INT, @Inicio DATETIME2 = SYSDATETIME();
SELECT @Dir = MIN(IdDireccion) FROM dbo.DIRECCIONES_CLIENTE WHERE IdCliente = @Cli AND Estado = 'Activo';
BEGIN TRY
    EXEC dbo.usp_Pedido_Comprar @IdCliente = @Cli, @IdDireccion = @Dir, @IdMetodoPago = @Metodo,
         @IdUsuario = @Sistema, @IdPedido = @Pedido OUTPUT;
    SELECT 'Sesion B' AS Sesion, 'Compra aceptada' AS Resultado, @Pedido AS IdPedido,
           DATEDIFF(SECOND, @Inicio, SYSDATETIME()) AS SegundosTranscurridos;
END TRY
BEGIN CATCH
    SELECT 'Sesion B' AS Sesion, CONCAT('Rechazada ', ERROR_NUMBER(), ': ', ERROR_MESSAGE()) AS Resultado,
           NULL AS IdPedido, DATEDIFF(SECOND, @Inicio, SYSDATETIME()) AS SegundosTranscurridos;
END CATCH;
GO
