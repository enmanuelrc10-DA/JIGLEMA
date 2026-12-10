"""Pruebas de db.py sin servidor (conexion simulada). Ejecutar: python -m unittest test_db.py"""
import unittest

from db import ErrorSP, Jiglema, cadena_conexion, interpretar_error


class CursorFalso:
    def __init__(self, conjuntos, error=None):
        self.conjuntos, self.error, self.i = conjuntos, error, 0
        self.sql = self.valores = None

    def execute(self, sql, *valores):
        self.sql, self.valores = sql, valores
        if self.error:
            raise self.error

    @property
    def description(self):
        if self.i < len(self.conjuntos) and self.conjuntos[self.i] is not None:
            return [(c,) for c in self.conjuntos[self.i][0]]
        return None

    def fetchall(self):
        return self.conjuntos[self.i][1]

    def nextset(self):
        self.i += 1
        return self.i < len(self.conjuntos)


class ConexionFalsa:
    def __init__(self, cursor):
        self._cursor, self.cerrada = cursor, False

    def cursor(self):
        return self._cursor

    def close(self):
        self.cerrada = True


class PruebasDb(unittest.TestCase):
    def test_parametros_como_marcadores(self):
        cur = CursorFalso([(['IdProducto', 'Nombre'], [(1, 'Camisa')])])
        db = Jiglema('x', conectar=lambda: ConexionFalsa(cur))
        r = db.ejecutar('usp_Producto_Buscar', {'Texto': "o'neil; DROP TABLE x", 'IdMarca': None})
        self.assertEqual(cur.sql, 'SET NOCOUNT ON; EXEC dbo.usp_Producto_Buscar @Texto = ?, @IdMarca = ?;')
        self.assertEqual(cur.valores, ("o'neil; DROP TABLE x", None))  # el texto viaja como parametro
        self.assertEqual(r.tabla(), [{'IdProducto': 1, 'Nombre': 'Camisa'}])
        self.assertIn("@Texto = 'o''neil; DROP TABLE x'", r.exec_texto)

    def test_output(self):
        cur = CursorFalso([(['Salida'], [(11,)])])
        r = Jiglema('x', conectar=lambda: ConexionFalsa(cur)).ejecutar(
            'usp_Marca_Crear', {'NombreMarca': 'Nueva'}, salida='IdMarca')
        self.assertEqual(cur.sql, 'SET NOCOUNT ON; DECLARE @Salida INT; EXEC dbo.usp_Marca_Crear '
                                  '@NombreMarca = ?, @IdMarca = @Salida OUTPUT; SELECT @Salida AS Salida;')
        self.assertEqual(r.salida, 11)
        self.assertEqual(r.tablas, [])

    def test_varios_resultados(self):
        cur = CursorFalso([(['a'], [(1,)]), (['b'], [(2,), (3,)]), (['c'], [])])
        r = Jiglema('x', conectar=lambda: ConexionFalsa(cur)).ejecutar('usp_Producto_Obtener', {'IdProducto': 1})
        self.assertEqual(len(r.tablas), 3)
        self.assertEqual(r.tabla(1), [{'b': 2}, {'b': 3}])

    def test_error_del_sp(self):
        error = Exception('42000', '[42000] [Microsoft][ODBC Driver 18 for SQL Server][SQL Server]'
                                   'Ya existe una marca con ese nombre. (50003) (SQLExecDirectW)')
        conexion = ConexionFalsa(CursorFalso([], error=error))
        db = Jiglema('x', conectar=lambda: conexion)
        with self.assertRaises(ErrorSP) as ctx:
            db.ejecutar('usp_Marca_Crear', {'NombreMarca': 'Urbano'}, salida='IdMarca')
        self.assertEqual(ctx.exception.numero, 50003)
        self.assertEqual(ctx.exception.mensaje, 'Ya existe una marca con ese nombre.')
        self.assertEqual(str(ctx.exception), 'Error 50003 en dbo.usp_Marca_Crear: Ya existe una marca con ese nombre.')
        self.assertTrue(conexion.cerrada)

    def test_nombres_no_permitidos(self):
        db = Jiglema('x', conectar=lambda: None)
        with self.assertRaises(ValueError):
            db.ejecutar('sp_executesql', {})
        with self.assertRaises(ValueError):
            db.ejecutar('usp_Marca_Buscar', {'Texto = 1; --': 'x'})

    def test_error_sin_formato(self):
        self.assertEqual(interpretar_error(Exception('Login timeout')), (None, 'Login timeout'))

    def test_cadena(self):
        c = cadena_conexion({'servidor': 'srv', 'usuario': 'u', 'contrasena': 'p'})
        self.assertIn('SERVER=srv;DATABASE=JIGLEMA;UID=u;PWD=p;', c)
        c = cadena_conexion({'servidor': 'srv', 'autenticacion_windows': 'true'})
        self.assertIn('Trusted_Connection=yes', c)
        self.assertNotIn('UID=', c)


if __name__ == '__main__':
    unittest.main()
