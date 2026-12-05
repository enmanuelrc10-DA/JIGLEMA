"""Ejecuta JIGLEMA en un contenedor aislado de SQL Server 2019 Developer.

Solo para GitHub Actions/Linux x64. No conecta con bases del equipo.
Requiere aceptar expresamente la licencia de Microsoft mediante ACCEPT_EULA=Y.
Las evidencias se generan de resultados reales; cualquier fallo termina el job.
"""
import csv
import hashlib
import json
import os
from pathlib import Path
import secrets
import subprocess
import time
from datetime import datetime, timezone
from xml.sax.saxutils import escape

import pymssql
from reportlab.lib import colors
from reportlab.lib.pagesizes import A4, landscape
from reportlab.lib.styles import getSampleStyleSheet
from reportlab.platypus import SimpleDocTemplate, Paragraph, Spacer, Table, TableStyle

ROOT = Path(__file__).resolve().parents[2]
SQL = Path(__file__).resolve().parent
OUT = ROOT / 'Ejecucion_SQL'
OUT.mkdir(exist_ok=True)
CONTAINER = 'jiglema-validacion'
IMAGE = 'mcr.microsoft.com/mssql/server:2019-latest'
PASSWORD = secrets.token_urlsafe(30) + 'aA9!'
os.environ['MSSQL_SA_PASSWORD'] = PASSWORD
os.environ['SQLCMDPASSWORD'] = PASSWORD
print('::add-mask::' + PASSWORD, flush=True)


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


def resultsets(cursor):
    sets = []
    while True:
        if cursor.description:
            sets.append(([col[0] for col in cursor.description], cursor.fetchall()))
        if not cursor.nextset():
            return sets


def save_result(name, sets):
    for i, (columns, rows) in enumerate(sets, 1):
        suffix = '' if len(sets) == 1 else '_' + str(i)
        with (OUT / (name + suffix + '.csv')).open('w', encoding='utf-8-sig', newline='') as stream:
            writer = csv.writer(stream)
            writer.writerow(columns)
            writer.writerows(rows)


if os.environ.get('ACCEPT_EULA') != 'Y':
    raise SystemExit('Falta aceptacion explicita de licencia Microsoft: ACCEPT_EULA=Y')

started = datetime.now(timezone.utc).isoformat()
status = {'inicio_utc': started, 'commit': os.environ.get('GITHUB_SHA'),
          'run_url': os.environ.get('GITHUB_SERVER_URL', '') + '/' + os.environ.get('GITHUB_REPOSITORY', '')
          + '/actions/runs/' + os.environ.get('GITHUB_RUN_ID', ''), 'resultado': 'ERROR'}
try:
    run(['docker', 'pull', IMAGE])
    run(['docker', 'run', '-d', '--name', CONTAINER, '-e', 'ACCEPT_EULA',
         '-e', 'MSSQL_SA_PASSWORD', '-e', 'MSSQL_PID=Developer',
         '-p', '127.0.0.1:1433:1433', IMAGE])
    CMD = run(['docker', 'exec', CONTAINER, 'sh', '-c',
               'if test -x /opt/mssql-tools18/bin/sqlcmd; then echo /opt/mssql-tools18/bin/sqlcmd; '
               'else echo /opt/mssql-tools/bin/sqlcmd; fi'], capture_output=True, text=True).stdout.strip()
    ready = False
    for attempt in range(60):
        probe = subprocess.run(['docker', 'exec', '-e', 'SQLCMDPASSWORD', CONTAINER,
                                CMD, '-S', 'localhost', '-U', 'sa', '-C', '-b', '-Q', 'SELECT 1;'],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if probe.returncode == 0:
            ready = True
            break
        time.sleep(2)
    if not ready:
        raise RuntimeError('SQL Server no inicio dentro del plazo.')
    run(['docker', 'cp', str(SQL), CONTAINER + ':/scripts'])
    names = ['01_esquema_indices.sql', '02_vistas.sql', '03_SP operativos_Parte_A.sql',
             '03_SP operativos_Parte_B.sql', '03_SP operativos_Parte_C.sql', '04_Triggers.sql',
             '05_carga_datos.sql', '06_reportes_comerciales.sql', '07_pruebas_reportes.sql',
             '07b_casos_limite_reportes.sql', '07c_ejemplos_EXEC_reportes.sql']
    for name in names:
        sqlcmd(Path(name).stem, file=name)
    sqlcmd('08_permisos_e_IO', query="""
USE JIGLEMA;
CREATE USER prueba_reportes_ci WITHOUT LOGIN;
ALTER ROLE rol_reportes_comerciales ADD MEMBER prueba_reportes_ci;
EXECUTE AS USER='prueba_reportes_ci';
EXEC dbo.usp_R1_TopClientes;
EXEC dbo.usp_R2_MatrizClienteCategoria;
EXEC dbo.usp_R3_VentasMensualesMarca @Anio=2026;
EXEC dbo.usp_R4_EvolucionMensual @Anio=2026;
EXEC dbo.usp_R5_ProductosMasVendidos;
EXEC dbo.usp_R6_InventarioCritico;
EXEC dbo.usp_R7_RentabilidadProducto;
EXEC dbo.usp_R8_ClientesSinCompras;
EXEC dbo.usp_R9_ComparacionMensual @Anio=2026;
EXEC dbo.usp_R10_ResumenPedidos;
BEGIN TRY
    EXEC('SELECT TOP(1) * FROM dbo.CLIENTES;');
    THROW 51200,'El usuario de reportes puede leer tablas directamente.',1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER()<>229 THROW;
    PRINT 'PASS: diez reportes con EXECUTE; SELECT directo denegado.';
END CATCH;
REVERT;
DROP USER prueba_reportes_ci;
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
EXEC dbo.usp_R2_MatrizClienteCategoria @Desde='20260101',@Hasta='20261231';
EXEC dbo.usp_R7_RentabilidadProducto @Desde='20260101',@Hasta='20261231';
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
DBCC CHECKDB(JIGLEMA) WITH NO_INFOMSGS;
""")
    conn = pymssql.connect(server='127.0.0.1', user='sa', password=PASSWORD,
                           database='JIGLEMA', autocommit=True)
    cursor = conn.cursor()
    cursor.execute('SET QUOTED_IDENTIFIER ON;')
    cursor.execute('SELECT @@VERSION, SYSDATETIMEOFFSET(), DB_NAME();')
    version, timestamp, database = cursor.fetchone()
    status.update({'motor': version, 'fecha_servidor': str(timestamp), 'base_datos': database})
    exports = {
        'R1_top_clientes': "EXEC dbo.usp_R1_TopClientes @Desde='20260101',@Hasta='20261231';",
        'R2_matriz_cliente_categoria': "EXEC dbo.usp_R2_MatrizClienteCategoria @Desde='20260101',@Hasta='20261231';",
        'R3_ventas_marca': 'EXEC dbo.usp_R3_VentasMensualesMarca @Anio=2026;',
        'R4_evolucion_mensual_2026': 'EXEC dbo.usp_R4_EvolucionMensual @Anio=2026;',
        'R5_productos_mas_vendidos': "EXEC dbo.usp_R5_ProductosMasVendidos @Desde='20260101',@Hasta='20261231';",
        'R6_inventario_critico': 'EXEC dbo.usp_R6_InventarioCritico;',
        'R7_rentabilidad_2026': "EXEC dbo.usp_R7_RentabilidadProducto @Desde='20260101',@Hasta='20261231';",
        'R8_clientes_sin_compras': "EXEC dbo.usp_R8_ClientesSinCompras @Modo='NUNCA';",
        'R9_comparacion_mensual': 'EXEC dbo.usp_R9_ComparacionMensual @Anio=2026;',
        'R10_resumen_pedidos': "EXEC dbo.usp_R10_ResumenPedidos @Desde='20260101',@Hasta='20261231';",
        'pedido_1': 'EXEC dbo.usp_Pedido_Obtener @IdPedido=1;'}
    status['exportaciones'] = {}
    for name, query in exports.items():
        cursor.execute(query)
        sets = resultsets(cursor)
        save_result(name, sets)
        status['exportaciones'][name] = {'exec': query, 'filas': [len(rows) for _, rows in sets]}
        if name == 'pedido_1':
            styles = getSampleStyleSheet()
            body = [Paragraph('JIGLEMA — Pedido 1', styles['Title']),
                    Paragraph('Salida real de dbo.usp_Pedido_Obtener. Importes en unidades monetarias.', styles['Normal']),
                    Paragraph(escape(str(timestamp)), styles['Normal'])]
            for number, (cols, rows) in enumerate(sets, 1):
                body += [Spacer(1, 12), Paragraph('Resultado ' + str(number), styles['Heading2'])]
                # Fichas verticales para conservar legibilidad de encabezados anchos.
                for row in rows:
                    cells = [[Paragraph(escape(str(col)), styles['Normal']),
                              Paragraph(escape('NULL' if val is None else str(val)), styles['Normal'])]
                             for col, val in zip(cols, row)]
                    table = Table(cells, colWidths=[180, 350], hAlign='LEFT')
                    table.setStyle(TableStyle([('GRID', (0, 0), (-1, -1), .3, colors.grey),
                                               ('VALIGN', (0, 0), (-1, -1), 'TOP')]))
                    body += [table, Spacer(1, 8)]
            SimpleDocTemplate(str(OUT / 'pedido_1.pdf'), pagesize=A4).build(body)
    conn.close()
    sqlcmd('09_respaldo_verificado', query="""
BACKUP DATABASE JIGLEMA TO DISK='/var/opt/mssql/data/JIGLEMA_validada.bak'
WITH INIT, COMPRESSION, CHECKSUM;
RESTORE VERIFYONLY FROM DISK='/var/opt/mssql/data/JIGLEMA_validada.bak' WITH CHECKSUM;
""")
    run(['docker', 'cp', CONTAINER + ':/var/opt/mssql/data/JIGLEMA_validada.bak', str(OUT)])
    status['resultado'] = 'PASS'
except Exception as error:
    status['error'] = str(error)
    raise
finally:
    with (OUT / 'servidor.log').open('w', encoding='utf-8') as stream:
        subprocess.run(['docker', 'logs', CONTAINER], stdout=stream, stderr=subprocess.STDOUT)
    status['fin_utc'] = datetime.now(timezone.utc).isoformat()
    status['sha256_scripts'] = {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in SQL.glob('*.sql')}
    status['sha256_evidencias'] = {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in OUT.iterdir() if p.is_file() and p.name != 'resultado.json'}
    (OUT / 'resultado.json').write_text(json.dumps(status, ensure_ascii=False, indent=2), encoding='utf-8')
    subprocess.run(['docker', 'rm', '-f', CONTAINER], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

