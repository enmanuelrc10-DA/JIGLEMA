"""Capa de acceso a SQL Server para la aplicacion JIGLEMA.

Regla del proyecto: la aplicacion NO contiene SQL de negocio. Cada accion
ejecuta un procedimiento almacenado con parametros tipados (marcadores ?).
Los nombres de SP y de parametros salen de este codigo, nunca del usuario;
los VALORES viajan siempre como parametros, sin concatenarlos.
La conexion vive en el servidor (Streamlit ejecuta Python del lado del
servidor): el navegador nunca recibe credenciales.
"""
from __future__ import annotations

import re
from dataclasses import dataclass, field
from decimal import Decimal
from typing import Any

try:  # pyodbc solo es necesario al conectarse de verdad
    import pyodbc
except ImportError:  # pragma: no cover - se informa en la interfaz
    pyodbc = None

_NOMBRE_SP = re.compile(r'^usp_[A-Za-z0-9_]+$')
_NOMBRE_PARAM = re.compile(r'^[A-Za-z][A-Za-z0-9_]*$')
# Ejemplo de mensaje de pyodbc:
# [42000] [Microsoft][ODBC Driver 18 for SQL Server][SQL Server]La marca no existe. (50002) (SQLExecDirectW)
_MENSAJE_SQL = re.compile(r'\[SQL Server\](?P<msg>.*?)\s*\((?P<num>\d+)\)', re.S)


class ErrorSP(Exception):
    """Error devuelto por SQL Server al ejecutar un SP (THROW o restriccion)."""

    def __init__(self, sp: str, numero: int | None, mensaje: str, exec_texto: str):
        super().__init__(mensaje)
        self.sp, self.numero, self.mensaje, self.exec_texto = sp, numero, mensaje, exec_texto

    def __str__(self) -> str:
        numero = f'Error {self.numero}' if self.numero else 'Error'
        return f'{numero} en dbo.{self.sp}: {self.mensaje}'


@dataclass
class Resultado:
    """Resultados de un EXEC: una lista de tablas (columnas, filas)."""
    exec_texto: str
    tablas: list[tuple[list[str], list[tuple]]] = field(default_factory=list)
    salida: Any = None  # valor de un parametro OUTPUT, si lo hubo

    def tabla(self, i: int = 0) -> list[dict]:
        if i >= len(self.tablas):
            return []
        columnas, filas = self.tablas[i]
        return [dict(zip(columnas, fila)) for fila in filas]


def interpretar_error(error: Exception) -> tuple[int | None, str]:
    """Extrae numero y mensaje del primer error de SQL Server."""
    texto = ' '.join(str(a) for a in getattr(error, 'args', ()) if a) or str(error)
    coincidencia = _MENSAJE_SQL.search(texto)
    if coincidencia:
        return int(coincidencia.group('num')), coincidencia.group('msg').strip()
    return None, texto.strip()


def cadena_conexion(cfg: dict) -> str:
    """Arma la cadena ODBC desde la configuracion (secrets.toml o variables)."""
    partes = [f"DRIVER={{{cfg.get('driver', 'ODBC Driver 18 for SQL Server')}}}",
              f"SERVER={cfg['servidor']}",
              f"DATABASE={cfg.get('base_datos', 'JIGLEMA')}"]
    if str(cfg.get('autenticacion_windows', 'false')).lower() == 'true':
        partes.append('Trusted_Connection=yes')
    else:
        partes += [f"UID={cfg['usuario']}", f"PWD={cfg['contrasena']}"]
    partes.append(f"Encrypt={cfg.get('encrypt', 'yes')}")
    partes.append(f"TrustServerCertificate={cfg.get('trust_server_certificate', 'yes')}")
    return ';'.join(partes) + ';'


def _literal(valor: Any) -> str:
    """Solo para MOSTRAR el EXEC en pantalla; nunca se envia asi al servidor."""
    if valor is None:
        return 'NULL'
    if isinstance(valor, bool):
        return '1' if valor else '0'
    if isinstance(valor, (int, float, Decimal)):
        return str(valor)
    return "'" + str(valor).replace("'", "''") + "'"


class Jiglema:
    """Ejecuta SP de la base JIGLEMA."""

    def __init__(self, conexion: str, conectar=None):
        self._conexion = conexion
        self._conectar = conectar  # inyectable para pruebas sin servidor

    def ejecutar(self, sp: str, parametros: dict | None = None, salida: str | None = None,
                 tipo_salida: str = 'INT') -> Resultado:
        """EXEC dbo.<sp> con parametros nombrados y, opcionalmente, un OUTPUT.

        autocommit=True: cada SP controla su propia transaccion
        (BEGIN TRAN / COMMIT / ROLLBACK dentro del SP).
        """
        if self._conectar is None and pyodbc is None:
            raise RuntimeError('Falta el paquete pyodbc (pip install -r requirements.txt).')
        conectar = self._conectar or (lambda: pyodbc.connect(self._conexion, autocommit=True, timeout=10))
        if not _NOMBRE_SP.match(sp):
            raise ValueError(f'Nombre de SP no permitido: {sp}')
        parametros = parametros or {}
        for nombre in list(parametros) + ([salida] if salida else []):
            if not _NOMBRE_PARAM.match(nombre):
                raise ValueError(f'Nombre de parametro no permitido: {nombre}')
        if tipo_salida not in ('INT', 'BIGINT'):
            raise ValueError('Tipo de salida no permitido')

        asignaciones = [f'@{nombre} = ?' for nombre in parametros]
        mostrar = [f'@{nombre} = {_literal(valor)}' for nombre, valor in parametros.items()]
        if salida:
            asignaciones.append(f'@{salida} = @Salida OUTPUT')
            mostrar.append(f'@{salida} = @Salida OUTPUT')
        exec_sql = f"EXEC dbo.{sp} {', '.join(asignaciones)};".replace(' ;', ';')
        if salida:
            sql = f'SET NOCOUNT ON; DECLARE @Salida {tipo_salida}; {exec_sql} SELECT @Salida AS Salida;'
        else:
            sql = f'SET NOCOUNT ON; {exec_sql}'
        exec_texto = f"EXEC dbo.{sp} {', '.join(mostrar)};".replace(' ;', ';')

        resultado = Resultado(exec_texto=exec_texto)
        try:
            conexion = conectar()
            try:
                cursor = conexion.cursor()
                cursor.execute(sql, *parametros.values())
                while True:
                    if cursor.description:
                        columnas = [c[0] for c in cursor.description]
                        resultado.tablas.append((columnas, [tuple(f) for f in cursor.fetchall()]))
                    if not cursor.nextset():
                        break
            finally:
                conexion.close()
        except Exception as error:  # pyodbc.Error y errores de conexion
            if isinstance(error, (ValueError, RuntimeError)):
                raise
            numero, mensaje = interpretar_error(error)
            raise ErrorSP(sp, numero, mensaje, exec_texto) from error

        if salida and resultado.tablas:
            columnas, filas = resultado.tablas.pop()  # el SELECT @Salida es el ultimo resultado
            resultado.salida = filas[0][0] if filas else None
        return resultado
