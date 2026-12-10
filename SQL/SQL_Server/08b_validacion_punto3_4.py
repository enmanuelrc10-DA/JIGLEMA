"""Valida los puntos 3 y 4 de JIGLEMA en un contenedor aislado de SQL Server 2019 Developer.

Mismo enfoque que 08_validacion_sqlserver.py (punto 2): solo para GitHub
Actions/Linux x64, no conecta con bases del equipo y exige ACCEPT_EULA=Y.
Orden: 01-06b, 07, 07b, 07d (A1-A5), exportacion CSV A1-A5, permisos del rol
de extracciones y de la app, 07f (aceptacion), concurrencia real con dos
conexiones simultaneas (07g) y verificacion. Cualquier fallo termina el job.
Evidencias: Ejecucion_SQL_punto3_4/ (logs, CSV, resultado.json).
"""
import csv
import hashlib
import json
import os
import re
import secrets
import subprocess
import threading
import time
from datetime import datetime, timezone
from pathlib import Path

import pymssql

ROOT = Path(__file__).resolve().parents[2]
SQL = Path(__file__).resolve().parent
OUT = ROOT / 'Ejecucion_SQL_punto3_4'
(OUT / 'extracciones').mkdir(parents=True, exist_ok=True)
CONTAINER = 'jiglema-validacion-p34'
IMAGE = 'mcr.microsoft.com/mssql/server:2019-latest'
PASSWORD = secrets.token_urlsafe(30) + 'aA9!'
os.environ['MSSQL_SA_PASSWORD'] = PASSWORD
os.environ['SQLCMDPASSWORD'] = PASSWORD
print('::add-mask::' + PASSWORD, flush=True)
OPCIONES = ('SET ANSI_NULLS ON; SET ANSI_PADDING ON; SET ANSI_WARNINGS ON; SET ARITHABORT ON; '
            'SET CONCAT_NULL_YIELDS_NULL ON; SET QUOTED_IDENTIFIER ON; SET NUMERIC_ROUNDABORT OFF;')
CMD = None


def run(args, **kwargs):
    return subprocess.run(args, check=True, **kwargs)


def sqlcmd(label, *, file=None, query=None):
    args = ['docker', 'exec', '-e', 'SQLCMDPASSWORD', CONTAINER, CMD,
            '-S', 'localhost', '-U', 'sa', '-C', '-I', '-b', '-r', '1', '-w', '65535']
    args += ['-i', '/scripts/' + file] if file else ['-Q', query]
    print('Ejecutando: ' + label, flush=True)
    with (OUT / (label + '.log')).open('w', encoding='utf-8') as log:
        result = subprocess.run(args, stdout=log, stderr=subprocess.STDOUT)
    if result.returncode:
        print((OUT / (label + '.log')).read_text(), flush=True)
        raise RuntimeError('Fallo SQL: ' + label)


def conectar():
    conn = pymssql.connect(server='127.0.0.1', user='sa', password=PASSWORD, database='JIGLEMA', autocommit=True)
    conn.cursor().execute(OPCIONES)
    return conn


def lotes(path):
    """Lotes de un .sql separados por GO (sin el USE inicial)."""
    texto = path.read_text(encoding='utf-8')
    return [b.strip() for b in re.split(r'^\s*GO\s*$', texto, flags=re.M | re.I)
            if b.strip() and not re.fullmatch(r'(?is)(/\*.*?\*/\s*)?USE\s+JIGLEMA;?', b.strip())]


def filas(cursor):
    salida = []
    while True:
        if cursor.description:
            salida.append(([c[0] for c in cursor.description], cursor.fetchall()))
        if not cursor.nextset():
            return salida


def guardar_csv(path, columnas, datos):
    with path.open('w', encoding='utf-8', newline='') as stream:
        writer = csv.writer(stream)
        writer.writerow(columnas)
        writer.writerows(datos)


if os.environ.get('ACCEPT_EULA') != 'Y':
    raise SystemExit('Falta aceptacion explicita de licencia Microsoft: ACCEPT_EULA=Y')

status = {'inicio_utc': datetime.now(timezone.utc).isoformat(), 'commit': os.environ.get('GITHUB_SHA'),
          'run_url': os.environ.get('GITHUB_SERVER_URL', '') + '/' + os.environ.get('GITHUB_REPOSITORY', '')
          + '/actions/runs/' + os.environ.get('GITHUB_RUN_ID', ''), 'resultado': 'ERROR'}
try:
    run(['docker', 'pull', IMAGE])
    run(['docker', 'run', '-d', '--name', CONTAINER, '-e', 'ACCEPT_EULA', '-e', 'MSSQL_SA_PASSWORD',
         '-e', 'MSSQL_PID=Developer', '-p', '127.0.0.1:1433:1433', IMAGE])
    CMD = run(['docker', 'exec', CONTAINER, 'sh', '-c',
               'if test -x /opt/mssql-tools18/bin/sqlcmd; then echo /opt/mssql-tools18/bin/sqlcmd; '
               'else echo /opt/mssql-tools/bin/sqlcmd; fi'], capture_output=True, text=True).stdout.strip()
    for _ in range(60):
        probe = subprocess.run(['docker', 'exec', '-e', 'SQLCMDPASSWORD', CONTAINER, CMD, '-S', 'localhost',
                                '-U', 'sa', '-C', '-b', '-Q', 'SELECT 1;'],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if probe.returncode == 0:
            break
        time.sleep(2)
    else:
        raise RuntimeError('SQL Server no inicio dentro del plazo.')
    run(['docker', 'cp', str(SQL), CONTAINER + ':/scripts'])
    # Script de la app con una clave aleatoria que cumple la politica (no se guarda en evidencias)
    clave_app = secrets.token_urlsafe(24) + 'bB7#'
    print('::add-mask::' + clave_app, flush=True)
    app_sql = Path('/tmp/crear_usuario_app.sql')
    app_sql.write_text((ROOT / 'Aplicacion' / 'crear_usuario_app.sql').read_text(encoding='utf-8')
                       .replace('CAMBIAR_POR_UNA_CLAVE_SEGURA', clave_app), encoding='utf-8')
    run(['docker', 'cp', str(app_sql), CONTAINER + ':/scripts/crear_usuario_app.sql'])
    app_sql.unlink()

    # 1) Instalacion completa y pruebas de solo lectura (puntos 2 y 3)
    for name in ['01_esquema_indices.sql', '02_vistas.sql', '03_SP operativos_Parte_A.sql',
                 '03_SP operativos_Parte_B.sql', '03_SP operativos_Parte_C.sql', '04_Triggers.sql',
                 '05_carga_datos.sql', '06_reportes_comerciales.sql', '06b_extracciones_analiticas.sql',
                 '07_pruebas_reportes.sql', '07b_casos_limite_reportes.sql', '07d_pruebas_extracciones.sql']:
        sqlcmd(Path(name).stem, file=name)

    # 2) Muestras CSV reales de A1-A5 (encabezado, sin subtotales)
    conn = conectar()
    cur = conn.cursor()
    cur.execute('SELECT @@VERSION, SYSDATETIMEOFFSET();')
    status['motor'], fecha = cur.fetchone()
    status['fecha_servidor'] = str(fecha)
    extracciones = {
        'A1_detalle_ventas_2026': "EXEC dbo.usp_A1_DetalleVentas @Desde='20260101',@Hasta='20261231';",
        'A2_serie_mensual_categoria_2026': 'EXEC dbo.usp_A2_SerieMensualCategoria @Anio=2026;',
        'A3_perfil_clientes_corte_2026-06-30': "EXEC dbo.usp_A3_PerfilClientesCorte @FechaCorte='20260630';",
        'A4_canasta_pares_sku': 'EXEC dbo.usp_A4_CanastaParesSKU;',
        'A5_calidad_datos': 'EXEC dbo.usp_A5_CalidadDatos;'}
    status['extracciones'] = {}
    for nombre, query in extracciones.items():
        cur.execute(query)
        conjuntos = filas(cur)
        if len(conjuntos) != 1:
            raise RuntimeError(f'{nombre} debe devolver una sola tabla; devolvio {len(conjuntos)}')
        columnas, datos = conjuntos[0]
        guardar_csv(OUT / 'extracciones' / (nombre + '.csv'), columnas, datos)
        status['extracciones'][nombre] = {'exec': query, 'filas': len(datos), 'columnas': columnas}
    conn.close()

    # 3) Permisos minimos: rol de extracciones y usuario de la aplicacion
    sqlcmd('08b_permisos_extracciones', query="""
USE JIGLEMA;
CREATE USER prueba_extracciones_ci WITHOUT LOGIN;
ALTER ROLE rol_extracciones_analiticas ADD MEMBER prueba_extracciones_ci;
EXECUTE AS USER='prueba_extracciones_ci';
EXEC dbo.usp_A1_DetalleVentas @Desde='20260101',@Hasta='20260131';
EXEC dbo.usp_A2_SerieMensualCategoria @Anio=2026;
EXEC dbo.usp_A3_PerfilClientesCorte @FechaCorte='20260630';
EXEC dbo.usp_A4_CanastaParesSKU @MinPedidos=2;
EXEC dbo.usp_A5_CalidadDatos;
BEGIN TRY
    EXEC('SELECT TOP(1) * FROM dbo.PEDIDOS;');
    THROW 51600,'El rol de extracciones puede leer tablas directamente.',1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER()<>229 THROW;
    PRINT 'PASS: cinco extracciones con EXECUTE; SELECT directo denegado.';
END CATCH;
REVERT;
DROP USER prueba_extracciones_ci;
""")
    sqlcmd('08b_usuario_app', file='crear_usuario_app.sql')

    # 4) Aceptacion (deja datos de prueba)
    sqlcmd('07f_pruebas_aceptacion', file='07f_pruebas_aceptacion.sql')

    # 5) Concurrencia real: dos sesiones compran la ultima unidad
    sqlcmd('07g_concurrencia_1_preparar', file='07g_concurrencia_1_preparar.sql')
    resultados = {}

    def sesion(nombre, archivo, espera):
        time.sleep(espera)
        c = conectar()
        try:
            cursor = c.cursor()
            salida = []
            for lote in lotes(SQL / archivo):
                cursor.execute(lote)
                salida += filas(cursor)
            resultados[nombre] = [dict(zip(cols, map(str, fila))) for cols, datos in salida for fila in datos]
        except Exception as error:  # se registra y se evalua despues
            resultados[nombre] = [{'error': str(error)}]
        finally:
            c.close()

    hilos = [threading.Thread(target=sesion, args=('A', '07g_concurrencia_2_sesion_A.sql', 0)),
             threading.Thread(target=sesion, args=('B', '07g_concurrencia_3_sesion_B.sql', 4))]
    for h in hilos:
        h.start()
    for h in hilos:
        h.join(timeout=120)
    status['concurrencia'] = resultados
    (OUT / '07g_concurrencia_sesiones.json').write_text(json.dumps(resultados, ensure_ascii=False, indent=2),
                                                        encoding='utf-8')
    a, b = resultados.get('A', [{}])[0], resultados.get('B', [{}])[0]
    if a.get('Resultado') != 'Compra aceptada' or not str(b.get('Resultado', '')).startswith('Rechazada 50004'):
        raise RuntimeError(f'Concurrencia inesperada: A={a} B={b}')
    if int(b.get('SegundosTranscurridos', '0')) < 5:
        raise RuntimeError('La sesion B no espero el bloqueo de A.')
    sqlcmd('07g_concurrencia_4_verificar', file='07g_concurrencia_4_verificar.sql')
    sqlcmd('08b_integridad', query='DBCC CHECKDB(JIGLEMA) WITH NO_INFOMSGS;')
    status['resultado'] = 'PASS'
except Exception as error:
    status['error'] = str(error)
    raise
finally:
    with (OUT / 'servidor.log').open('w', encoding='utf-8') as stream:
        subprocess.run(['docker', 'logs', CONTAINER], stdout=stream, stderr=subprocess.STDOUT)
    status['fin_utc'] = datetime.now(timezone.utc).isoformat()
    status['sha256_scripts'] = {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in SQL.glob('*.sql')}
    status['sha256_evidencias'] = {str(p.relative_to(OUT)): hashlib.sha256(p.read_bytes()).hexdigest()
                                   for p in OUT.rglob('*') if p.is_file() and p.name != 'resultado.json'}
    (OUT / 'resultado.json').write_text(json.dumps(status, ensure_ascii=False, indent=2), encoding='utf-8')
    subprocess.run(['docker', 'rm', '-f', CONTAINER], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
