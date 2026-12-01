/* =====================================================================
   COLEGIO NOTAS: SCRIPT COMPLETO DE BASE DE DATOS (SQL Server)
   Ejecuta ESTE ARCHIVO ENTERO en SSMS (F5). Se puede repetir sin borrar datos.
   Contiene, en este orden:
     1. Base de datos: tablas, procedimientos, trigger y vistas
     2. Datos de ejemplo: año 2027, 1ro de secundaria A, montos y cursos
     3. Datos del colegio: nombre, teléfono y correo
     4. Usuario de la aplicación (colegio_app) y modo mixto

   Al terminar: REINICIA el servicio de SQL Server (Win + R -> services.msc),
   para activar el modo mixto y TCP/IP, y luego inicia el proyecto.
   Usuario director inicial: director@colegio.test (clave temporal en el README; cámbiala).
   ===================================================================== */


/* ########## PARTE 1 de 4: Base de datos: tablas, procedimientos, trigger y vistas (antes: 01_colegio_notas_sqlserver.sql) ########## */

/* =====================================================================
   Sistema de control de notas de colegio
   Motor: SQL Server 2016 SP1 o superior (se ejecuta en SQL Server Management Studio)
   Escala de notas: 0 a 20  |  Periodos: 4 bimestres por año escolar
   ===================================================================== */

IF DB_ID(N'colegio_notas') IS NULL
    CREATE DATABASE colegio_notas;
GO

USE colegio_notas;
GO

/* =====================================================================
   1. USUARIOS Y ROLES
   ===================================================================== */

IF OBJECT_ID(N'dbo.rol', N'U') IS NULL
CREATE TABLE dbo.rol (
    id_rol  TINYINT IDENTITY(1,1) NOT NULL,
    nombre  VARCHAR(20) NOT NULL,
    CONSTRAINT PK_rol PRIMARY KEY (id_rol),
    CONSTRAINT UQ_rol_nombre UNIQUE (nombre)
);

IF OBJECT_ID(N'dbo.usuario', N'U') IS NULL
CREATE TABLE dbo.usuario (
    id_usuario     INT IDENTITY(1,1) NOT NULL,
    id_rol         TINYINT       NOT NULL,
    dni            CHAR(8)       NOT NULL,
    nombres        NVARCHAR(80)  NOT NULL,
    apellidos      NVARCHAR(80)  NOT NULL,
    correo         NVARCHAR(120) NOT NULL,
    telefono       VARCHAR(15)   NULL,
    clave_hash     VARCHAR(255)  NOT NULL,   -- siempre hash (bcrypt), nunca texto plano
    estado         VARCHAR(10)   NOT NULL CONSTRAINT DF_usuario_estado DEFAULT 'ACTIVO',
    fecha_creacion DATETIME2(0)  NOT NULL CONSTRAINT DF_usuario_fecha DEFAULT SYSDATETIME(),
    CONSTRAINT PK_usuario PRIMARY KEY (id_usuario),
    CONSTRAINT UQ_usuario_dni UNIQUE (dni),
    CONSTRAINT UQ_usuario_correo UNIQUE (correo),
    CONSTRAINT CK_usuario_estado CHECK (estado IN ('ACTIVO','INACTIVO')),
    CONSTRAINT FK_usuario_rol FOREIGN KEY (id_rol) REFERENCES dbo.rol (id_rol)
);

IF OBJECT_ID(N'dbo.alumno', N'U') IS NULL
CREATE TABLE dbo.alumno (
    id_alumno          INT IDENTITY(1,1) NOT NULL,
    id_usuario         INT           NOT NULL,
    codigo             VARCHAR(20)   NOT NULL,
    fecha_nacimiento   DATE          NOT NULL,
    apoderado_nombre   NVARCHAR(120) NOT NULL,
    apoderado_telefono VARCHAR(15)   NOT NULL,
    CONSTRAINT PK_alumno PRIMARY KEY (id_alumno),
    CONSTRAINT UQ_alumno_usuario UNIQUE (id_usuario),
    CONSTRAINT UQ_alumno_codigo UNIQUE (codigo),
    CONSTRAINT FK_alumno_usuario FOREIGN KEY (id_usuario) REFERENCES dbo.usuario (id_usuario)
);

IF OBJECT_ID(N'dbo.profesor', N'U') IS NULL
CREATE TABLE dbo.profesor (
    id_profesor  INT IDENTITY(1,1) NOT NULL,
    id_usuario   INT          NOT NULL,
    especialidad NVARCHAR(80) NULL,
    CONSTRAINT PK_profesor PRIMARY KEY (id_profesor),
    CONSTRAINT UQ_profesor_usuario UNIQUE (id_usuario),
    CONSTRAINT FK_profesor_usuario FOREIGN KEY (id_usuario) REFERENCES dbo.usuario (id_usuario)
);
GO

/* ---------------------------------------------------------------------
   1.1 SOLICITUDES DE REGISTRO (el usuario se crea solo cuando el director aprueba)
   Una persona pide su cuenta desde "Crear cuenta". Mientras la solicitud esté
   PENDIENTE no existe en dbo.usuario, por eso no puede iniciar sesión.
   Al aprobar se crea el usuario (y alumno/profesor y matrícula); al rechazar
   la solicitud queda guardada como RECHAZADA.
   --------------------------------------------------------------------- */

IF OBJECT_ID(N'dbo.solicitud_registro', N'U') IS NULL
CREATE TABLE dbo.solicitud_registro (
    id_solicitud       INT IDENTITY(1,1) NOT NULL,
    rol                VARCHAR(10)   NOT NULL,   -- solo PROFESOR o ALUMNO; el director no se registra
    dni                CHAR(8)       NOT NULL,
    nombres            NVARCHAR(80)  NOT NULL,
    apellidos          NVARCHAR(80)  NOT NULL,
    correo             NVARCHAR(120) NOT NULL,
    telefono           VARCHAR(15)   NULL,
    clave_hash         VARCHAR(255)  NOT NULL,   -- hash (bcrypt) desde el registro; se copia a usuario al aprobar
    -- Datos que dbo.alumno exige (obligatorios si rol = ALUMNO)
    fecha_nacimiento   DATE          NULL,
    apoderado_nombre   NVARCHAR(120) NULL,
    apoderado_telefono VARCHAR(15)   NULL,
    -- Dato opcional de dbo.profesor
    especialidad       NVARCHAR(80)  NULL,
    -- Estado y resolución
    estado             VARCHAR(10)   NOT NULL CONSTRAINT DF_solicitud_estado DEFAULT 'PENDIENTE',
    fecha_solicitud    DATETIME2(0)  NOT NULL CONSTRAINT DF_solicitud_fecha DEFAULT SYSDATETIME(),
    fecha_resolucion   DATETIME2(0)  NULL,
    id_resuelto_por    INT           NULL,       -- director que aprobó o rechazó
    id_usuario_creado  INT           NULL,       -- usuario generado al aprobar
    motivo_rechazo     NVARCHAR(200) NULL,
    CONSTRAINT PK_solicitud_registro PRIMARY KEY (id_solicitud),
    INDEX IX_solicitud_estado_fecha (estado, fecha_solicitud),
    CONSTRAINT CK_solicitud_rol    CHECK (rol IN ('PROFESOR','ALUMNO')),
    CONSTRAINT CK_solicitud_estado CHECK (estado IN ('PENDIENTE','APROBADA','RECHAZADA')),
    CONSTRAINT CK_solicitud_datos_alumno CHECK (
        rol <> 'ALUMNO'
        OR (fecha_nacimiento IS NOT NULL AND apoderado_nombre IS NOT NULL AND apoderado_telefono IS NOT NULL)),
    CONSTRAINT CK_solicitud_resolucion CHECK (
           (estado = 'PENDIENTE' AND fecha_resolucion IS NULL     AND id_resuelto_por IS NULL     AND id_usuario_creado IS NULL)
        OR (estado = 'APROBADA'  AND fecha_resolucion IS NOT NULL AND id_resuelto_por IS NOT NULL AND id_usuario_creado IS NOT NULL)
        OR (estado = 'RECHAZADA' AND fecha_resolucion IS NOT NULL AND id_resuelto_por IS NOT NULL AND id_usuario_creado IS NULL)),
    CONSTRAINT FK_solicitud_resuelto_por   FOREIGN KEY (id_resuelto_por)   REFERENCES dbo.usuario (id_usuario),
    CONSTRAINT FK_solicitud_usuario_creado FOREIGN KEY (id_usuario_creado) REFERENCES dbo.usuario (id_usuario)
);
GO

-- No puede haber dos solicitudes PENDIENTES con el mismo DNI o correo
-- (las rechazadas o aprobadas sí pueden repetirse: alguien rechazado puede volver a intentar).
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UQ_solicitud_dni_pendiente' AND object_id = OBJECT_ID(N'dbo.solicitud_registro'))
    CREATE UNIQUE INDEX UQ_solicitud_dni_pendiente ON dbo.solicitud_registro (dni) WHERE estado = 'PENDIENTE';

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UQ_solicitud_correo_pendiente' AND object_id = OBJECT_ID(N'dbo.solicitud_registro'))
    CREATE UNIQUE INDEX UQ_solicitud_correo_pendiente ON dbo.solicitud_registro (correo) WHERE estado = 'PENDIENTE';
GO

/* =====================================================================
   2. INFORMACIÓN DEL COLEGIO (una sola fila)
   ===================================================================== */

IF OBJECT_ID(N'dbo.institucion', N'U') IS NULL
CREATE TABLE dbo.institucion (
    id_institucion TINYINT       NOT NULL CONSTRAINT DF_institucion_id DEFAULT 1,
    nombre         NVARCHAR(150) NOT NULL,
    mision         NVARCHAR(MAX) NULL,
    vision         NVARCHAR(MAX) NULL,
    direccion      NVARCHAR(200) NULL,
    telefono       VARCHAR(20)   NULL,
    correo         NVARCHAR(120) NULL,
    CONSTRAINT PK_institucion PRIMARY KEY (id_institucion),
    CONSTRAINT CK_institucion_unica CHECK (id_institucion = 1)
);
GO

/* =====================================================================
   3. ESTRUCTURA ACADÉMICA
   ===================================================================== */

IF OBJECT_ID(N'dbo.anio_escolar', N'U') IS NULL
CREATE TABLE dbo.anio_escolar (
    id_anio      SMALLINT IDENTITY(1,1) NOT NULL,
    nombre       VARCHAR(20) NOT NULL,                  -- ejemplo: '2026'
    fecha_inicio DATE        NOT NULL,
    fecha_fin    DATE        NOT NULL,
    estado       VARCHAR(10) NOT NULL CONSTRAINT DF_anio_estado DEFAULT 'ABIERTO',
    CONSTRAINT PK_anio_escolar PRIMARY KEY (id_anio),
    CONSTRAINT UQ_anio_nombre UNIQUE (nombre),
    CONSTRAINT CK_anio_estado CHECK (estado IN ('ABIERTO','CERRADO')),
    CONSTRAINT CK_anio_fechas CHECK (fecha_fin > fecha_inicio)
);

IF OBJECT_ID(N'dbo.bimestre', N'U') IS NULL
CREATE TABLE dbo.bimestre (
    id_bimestre  INT IDENTITY(1,1) NOT NULL,
    id_anio      SMALLINT    NOT NULL,
    numero       TINYINT     NOT NULL,
    fecha_inicio DATE        NOT NULL,
    fecha_fin    DATE        NOT NULL,
    estado       VARCHAR(10) NOT NULL CONSTRAINT DF_bimestre_estado DEFAULT 'ABIERTO',
    CONSTRAINT PK_bimestre PRIMARY KEY (id_bimestre),
    CONSTRAINT UQ_bimestre_anio_numero UNIQUE (id_anio, numero),
    CONSTRAINT CK_bimestre_numero CHECK (numero BETWEEN 1 AND 4),
    CONSTRAINT CK_bimestre_estado CHECK (estado IN ('ABIERTO','CERRADO')),
    CONSTRAINT CK_bimestre_fechas CHECK (fecha_fin > fecha_inicio),
    CONSTRAINT FK_bimestre_anio FOREIGN KEY (id_anio) REFERENCES dbo.anio_escolar (id_anio)
);

IF OBJECT_ID(N'dbo.grado', N'U') IS NULL
CREATE TABLE dbo.grado (
    id_grado TINYINT IDENTITY(1,1) NOT NULL,
    nombre   NVARCHAR(30) NOT NULL,                     -- ejemplo: '1ro'
    nivel    VARCHAR(12)  NOT NULL,
    CONSTRAINT PK_grado PRIMARY KEY (id_grado),
    CONSTRAINT UQ_grado_nombre_nivel UNIQUE (nombre, nivel),
    CONSTRAINT CK_grado_nivel CHECK (nivel IN ('INICIAL','PRIMARIA','SECUNDARIA'))
);

IF OBJECT_ID(N'dbo.seccion', N'U') IS NULL
CREATE TABLE dbo.seccion (
    id_seccion INT IDENTITY(1,1) NOT NULL,
    id_grado   TINYINT      NOT NULL,
    id_anio    SMALLINT     NOT NULL,
    nombre     NVARCHAR(5)  NOT NULL,                   -- ejemplo: 'A'
    capacidad  TINYINT      NOT NULL CONSTRAINT DF_seccion_capacidad DEFAULT 30,
    CONSTRAINT PK_seccion PRIMARY KEY (id_seccion),
    CONSTRAINT UQ_seccion_grado_anio_nombre UNIQUE (id_grado, id_anio, nombre),
    CONSTRAINT UQ_seccion_id_anio UNIQUE (id_seccion, id_anio),   -- permite la FK compuesta de matricula
    CONSTRAINT CK_seccion_capacidad CHECK (capacidad > 0),
    CONSTRAINT FK_seccion_grado FOREIGN KEY (id_grado) REFERENCES dbo.grado (id_grado),
    CONSTRAINT FK_seccion_anio  FOREIGN KEY (id_anio)  REFERENCES dbo.anio_escolar (id_anio)
);

IF OBJECT_ID(N'dbo.curso', N'U') IS NULL
CREATE TABLE dbo.curso (
    id_curso INT IDENTITY(1,1) NOT NULL,
    nombre   NVARCHAR(80) NOT NULL,
    CONSTRAINT PK_curso PRIMARY KEY (id_curso),
    CONSTRAINT UQ_curso_nombre UNIQUE (nombre)
);

-- Qué profesor dicta qué curso en qué sección
IF OBJECT_ID(N'dbo.asignacion', N'U') IS NULL
CREATE TABLE dbo.asignacion (
    id_asignacion INT IDENTITY(1,1) NOT NULL,
    id_curso      INT NOT NULL,
    id_seccion    INT NOT NULL,
    id_profesor   INT NOT NULL,
    CONSTRAINT PK_asignacion PRIMARY KEY (id_asignacion),
    CONSTRAINT UQ_asignacion_curso_seccion UNIQUE (id_curso, id_seccion),
    INDEX IX_asignacion_profesor (id_profesor),
    CONSTRAINT FK_asignacion_curso    FOREIGN KEY (id_curso)    REFERENCES dbo.curso (id_curso),
    CONSTRAINT FK_asignacion_seccion  FOREIGN KEY (id_seccion)  REFERENCES dbo.seccion (id_seccion),
    CONSTRAINT FK_asignacion_profesor FOREIGN KEY (id_profesor) REFERENCES dbo.profesor (id_profesor)
);
GO

/* =====================================================================
   4. MATRÍCULA Y NOTAS
   ===================================================================== */

-- id_anio se repite aquí para garantizar una sola matrícula por alumno y año.
-- La FK compuesta asegura que id_anio coincida con el año de la sección.
IF OBJECT_ID(N'dbo.matricula', N'U') IS NULL
CREATE TABLE dbo.matricula (
    id_matricula INT IDENTITY(1,1) NOT NULL,
    id_alumno    INT         NOT NULL,
    id_seccion   INT         NOT NULL,
    id_anio      SMALLINT    NOT NULL,
    fecha        DATETIME2(0) NOT NULL CONSTRAINT DF_matricula_fecha DEFAULT SYSDATETIME(),
    estado       VARCHAR(10)  NOT NULL CONSTRAINT DF_matricula_estado DEFAULT 'ACTIVA',
    CONSTRAINT PK_matricula PRIMARY KEY (id_matricula),
    CONSTRAINT UQ_matricula_alumno_anio UNIQUE (id_alumno, id_anio),
    INDEX IX_matricula_seccion (id_seccion),
    CONSTRAINT CK_matricula_estado CHECK (estado IN ('ACTIVA','ANULADA','RETIRADA')),
    CONSTRAINT FK_matricula_alumno FOREIGN KEY (id_alumno) REFERENCES dbo.alumno (id_alumno),
    CONSTRAINT FK_matricula_seccion_anio FOREIGN KEY (id_seccion, id_anio)
        REFERENCES dbo.seccion (id_seccion, id_anio)
);

IF OBJECT_ID(N'dbo.nota', N'U') IS NULL
CREATE TABLE dbo.nota (
    id_nota            INT IDENTITY(1,1) NOT NULL,
    id_matricula       INT          NOT NULL,
    id_asignacion      INT          NOT NULL,
    id_bimestre        INT          NOT NULL,
    tipo_evaluacion    NVARCHAR(30) NOT NULL CONSTRAINT DF_nota_tipo DEFAULT N'BIMESTRAL',  -- examen, práctica, tarea...
    valor              DECIMAL(4,2) NOT NULL,
    observacion        NVARCHAR(200) NULL,
    fecha_registro     DATETIME2(0) NOT NULL CONSTRAINT DF_nota_fecha_registro DEFAULT SYSDATETIME(),
    fecha_modificacion DATETIME2(0) NULL,    -- la actualiza el trigger trg_nota_fecha_modificacion
    CONSTRAINT PK_nota PRIMARY KEY (id_nota),
    CONSTRAINT UQ_nota_unica UNIQUE (id_matricula, id_asignacion, id_bimestre, tipo_evaluacion),
    INDEX IX_nota_asignacion_bimestre (id_asignacion, id_bimestre),
    INDEX IX_nota_bimestre (id_bimestre),
    CONSTRAINT CK_nota_valor CHECK (valor BETWEEN 0 AND 20),
    CONSTRAINT FK_nota_matricula  FOREIGN KEY (id_matricula)  REFERENCES dbo.matricula (id_matricula),
    CONSTRAINT FK_nota_asignacion FOREIGN KEY (id_asignacion) REFERENCES dbo.asignacion (id_asignacion),
    CONSTRAINT FK_nota_bimestre   FOREIGN KEY (id_bimestre)   REFERENCES dbo.bimestre (id_bimestre)
);
GO

-- Actualiza fecha_modificacion automáticamente (equivale al ON UPDATE de MySQL)
CREATE OR ALTER TRIGGER dbo.trg_nota_fecha_modificacion
ON dbo.nota
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE n
       SET fecha_modificacion = SYSDATETIME()
      FROM dbo.nota AS n
     INNER JOIN inserted AS i ON i.id_nota = n.id_nota;
END;
GO

-- Reglas de integridad de las notas:
--   1) El alumno (matrícula) y el curso (asignación) deben ser de la MISMA sección.
--   2) No se puede crear, modificar ni eliminar una nota de un bimestre CERRADO.
--      (Para corregir una nota hay que volver a abrir el bimestre.)
-- Revierte la operación completa y lanza un error controlado (50010 / 50011).
CREATE OR ALTER TRIGGER dbo.trg_nota_reglas
ON dbo.nota
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (SELECT 1
                 FROM inserted AS i
                INNER JOIN dbo.matricula  AS m ON m.id_matricula  = i.id_matricula
                INNER JOIN dbo.asignacion AS a ON a.id_asignacion = i.id_asignacion
                WHERE m.id_seccion <> a.id_seccion)
    BEGIN
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW 50010, 'No se puede registrar la nota: el alumno no pertenece a la sección de ese curso.', 1;
    END;

    IF EXISTS (SELECT 1
                 FROM (SELECT id_bimestre FROM inserted
                       UNION
                       SELECT id_bimestre FROM deleted) AS x
                INNER JOIN dbo.bimestre AS b ON b.id_bimestre = x.id_bimestre
                WHERE b.estado = 'CERRADO')
    BEGIN
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW 50011, 'El bimestre está cerrado: ya no se pueden crear, modificar ni eliminar notas.', 1;
    END;
END;
GO

/* =====================================================================
   5. PAGOS (matrícula primero, luego pensión mensual)
   ===================================================================== */

IF OBJECT_ID(N'dbo.config_pago', N'U') IS NULL
CREATE TABLE dbo.config_pago (
    id_config          SMALLINT IDENTITY(1,1) NOT NULL,
    id_anio            SMALLINT     NOT NULL,
    monto_matricula    DECIMAL(8,2) NOT NULL,
    monto_pension      DECIMAL(8,2) NOT NULL,
    CONSTRAINT PK_config_pago PRIMARY KEY (id_config),
    CONSTRAINT UQ_config_anio UNIQUE (id_anio),
    CONSTRAINT CK_config_montos CHECK (monto_matricula >= 0 AND monto_pension >= 0),
    CONSTRAINT FK_config_anio FOREIGN KEY (id_anio) REFERENCES dbo.anio_escolar (id_anio)
);

-- Si la tabla ya existía con las columnas antiguas, se eliminan (las pensiones ahora salen de los bimestres)
ALTER TABLE dbo.config_pago DROP CONSTRAINT IF EXISTS DF_config_cantidad;
ALTER TABLE dbo.config_pago DROP CONSTRAINT IF EXISTS DF_config_dia;
ALTER TABLE dbo.config_pago DROP CONSTRAINT IF EXISTS CK_config_dia;
ALTER TABLE dbo.config_pago DROP COLUMN IF EXISTS cantidad_pensiones;
ALTER TABLE dbo.config_pago DROP COLUMN IF EXISTS dia_vencimiento;

-- Deuda: una fila para la matrícula (numero = 0) y una por cada pensión (1..N)
IF OBJECT_ID(N'dbo.cuota', N'U') IS NULL
CREATE TABLE dbo.cuota (
    id_cuota          INT IDENTITY(1,1) NOT NULL,
    id_matricula      INT          NOT NULL,
    tipo              VARCHAR(10)  NOT NULL,
    numero            TINYINT      NOT NULL CONSTRAINT DF_cuota_numero DEFAULT 0,
    monto             DECIMAL(8,2) NOT NULL,
    fecha_vencimiento DATE         NOT NULL,
    estado            VARCHAR(10)  NOT NULL CONSTRAINT DF_cuota_estado DEFAULT 'PENDIENTE',
    CONSTRAINT PK_cuota PRIMARY KEY (id_cuota),
    CONSTRAINT UQ_cuota_unica UNIQUE (id_matricula, tipo, numero),
    INDEX IX_cuota_estado_venc (estado, fecha_vencimiento),
    CONSTRAINT CK_cuota_tipo CHECK (tipo IN ('MATRICULA','PENSION')),
    CONSTRAINT CK_cuota_estado CHECK (estado IN ('PENDIENTE','PAGADA','VENCIDA','ANULADA')),
    CONSTRAINT CK_cuota_monto CHECK (monto > 0),
    CONSTRAINT FK_cuota_matricula FOREIGN KEY (id_matricula) REFERENCES dbo.matricula (id_matricula)
);

-- Intentos de pago: una cuota puede tener varios (por ejemplo uno rechazado y otro aprobado)
IF OBJECT_ID(N'dbo.pago', N'U') IS NULL
CREATE TABLE dbo.pago (
    id_pago         INT IDENTITY(1,1) NOT NULL,
    id_cuota        INT          NOT NULL,
    monto           DECIMAL(8,2) NOT NULL,
    metodo          VARCHAR(20)  NOT NULL CONSTRAINT DF_pago_metodo DEFAULT 'PASARELA',  -- PASARELA, EFECTIVO, TRANSFERENCIA
    fecha_pago      DATETIME2(0) NOT NULL CONSTRAINT DF_pago_fecha DEFAULT SYSDATETIME(),
    id_transaccion  VARCHAR(100) NULL,                  -- ID que devuelve la pasarela
    estado          VARCHAR(10)  NOT NULL CONSTRAINT DF_pago_estado DEFAULT 'PENDIENTE',
    nro_comprobante VARCHAR(20)  NULL,
    CONSTRAINT PK_pago PRIMARY KEY (id_pago),
    INDEX IX_pago_cuota (id_cuota),
    CONSTRAINT CK_pago_estado CHECK (estado IN ('PENDIENTE','APROBADO','RECHAZADO')),
    CONSTRAINT CK_pago_monto CHECK (monto > 0),
    CONSTRAINT FK_pago_cuota FOREIGN KEY (id_cuota) REFERENCES dbo.cuota (id_cuota)
);
GO

-- En SQL Server una restricción UNIQUE solo admite un NULL; por eso se usan índices
-- únicos filtrados (permiten varios pagos sin transacción o sin comprobante).
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UQ_pago_transaccion' AND object_id = OBJECT_ID(N'dbo.pago'))
    CREATE UNIQUE INDEX UQ_pago_transaccion ON dbo.pago (id_transaccion) WHERE id_transaccion IS NOT NULL;

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UQ_pago_comprobante' AND object_id = OBJECT_ID(N'dbo.pago'))
    CREATE UNIQUE INDEX UQ_pago_comprobante ON dbo.pago (nro_comprobante) WHERE nro_comprobante IS NOT NULL;
GO

/* =====================================================================
   6. SEGURIDAD Y AUDITORÍA
   ===================================================================== */

IF OBJECT_ID(N'dbo.bitacora', N'U') IS NULL
CREATE TABLE dbo.bitacora (
    id_bitacora    BIGINT IDENTITY(1,1) NOT NULL,
    id_usuario     INT           NULL,                  -- quién hizo el cambio
    accion         VARCHAR(10)   NOT NULL,
    tabla_afectada VARCHAR(50)   NOT NULL,
    id_registro    INT           NULL,
    valor_anterior NVARCHAR(MAX) NULL,                  -- JSON
    valor_nuevo    NVARCHAR(MAX) NULL,                  -- JSON
    fecha          DATETIME2(0)  NOT NULL CONSTRAINT DF_bitacora_fecha DEFAULT SYSDATETIME(),
    CONSTRAINT PK_bitacora PRIMARY KEY (id_bitacora),
    INDEX IX_bitacora_tabla_registro (tabla_afectada, id_registro),
    INDEX IX_bitacora_usuario_fecha (id_usuario, fecha),
    CONSTRAINT CK_bitacora_accion CHECK (accion IN ('CREAR','MODIFICAR','ELIMINAR')),
    CONSTRAINT CK_bitacora_json_ant CHECK (valor_anterior IS NULL OR ISJSON(valor_anterior) = 1),
    CONSTRAINT CK_bitacora_json_nue CHECK (valor_nuevo IS NULL OR ISJSON(valor_nuevo) = 1),
    CONSTRAINT FK_bitacora_usuario FOREIGN KEY (id_usuario)
        REFERENCES dbo.usuario (id_usuario) ON DELETE SET NULL
);

IF OBJECT_ID(N'dbo.token_recuperacion', N'U') IS NULL
CREATE TABLE dbo.token_recuperacion (
    id_token       INT IDENTITY(1,1) NOT NULL,
    id_usuario     INT          NOT NULL,
    token_hash     CHAR(64)     NOT NULL,               -- se guarda el hash, no el token
    expira_en      DATETIME2(0) NOT NULL,
    usado          BIT          NOT NULL CONSTRAINT DF_token_usado DEFAULT 0,
    fecha_creacion DATETIME2(0) NOT NULL CONSTRAINT DF_token_fecha DEFAULT SYSDATETIME(),
    CONSTRAINT PK_token_recuperacion PRIMARY KEY (id_token),
    INDEX IX_token_hash (token_hash),
    CONSTRAINT FK_token_usuario FOREIGN KEY (id_usuario)
        REFERENCES dbo.usuario (id_usuario) ON DELETE CASCADE
);
GO

/* =====================================================================
   7. VISTAS (el promedio no se guarda, se calcula)
   ===================================================================== */

-- Promedio de cada alumno, por curso y bimestre
CREATE OR ALTER VIEW dbo.vw_promedio_bimestral AS
SELECT
    n.id_matricula,
    n.id_asignacion,
    n.id_bimestre,
    CAST(ROUND(AVG(n.valor), 2) AS DECIMAL(4,2)) AS promedio
FROM dbo.nota AS n
GROUP BY n.id_matricula, n.id_asignacion, n.id_bimestre;
GO

-- Promedio final por curso y condición (nota aprobatoria: 11)
CREATE OR ALTER VIEW dbo.vw_promedio_final_curso AS
SELECT
    p.id_matricula,
    p.id_asignacion,
    COUNT(*) AS bimestres_calificados,
    CAST(ROUND(AVG(p.promedio), 2) AS DECIMAL(4,2)) AS promedio_final,
    CASE WHEN ROUND(AVG(p.promedio), 2) >= 11 THEN 'APROBADO' ELSE 'DESAPROBADO' END AS condicion
FROM dbo.vw_promedio_bimestral AS p
GROUP BY p.id_matricula, p.id_asignacion;
GO

/* =====================================================================
   8. DATOS INICIALES
   ===================================================================== */

INSERT INTO dbo.rol (nombre)
SELECT v.nombre
FROM (VALUES ('DIRECTOR'), ('PROFESOR'), ('ALUMNO')) AS v(nombre)
WHERE NOT EXISTS (SELECT 1 FROM dbo.rol AS r WHERE r.nombre = v.nombre);

IF NOT EXISTS (SELECT 1 FROM dbo.institucion)
    INSERT INTO dbo.institucion (nombre, mision, vision, direccion, telefono, correo)
    VALUES (N'Nombre del colegio (editar)', N'Misión del colegio', N'Visión del colegio',
            N'Dirección del colegio', '000000000', N'contacto@colegio.test');

-- Usuario director inicial
--   correo: director@colegio.test   |   clave temporal: Admin2026!
--   Cambia la clave en el primer inicio de sesión.
INSERT INTO dbo.usuario (id_rol, dni, nombres, apellidos, correo, clave_hash)
SELECT r.id_rol, '00000001', N'Administrador', N'General', N'director@colegio.test',
       '$2b$10$59srTyQwXzc.F40jZzFuqeVWeBM9zwPa4164JkppT1W05cAjdA2su'
FROM dbo.rol AS r
WHERE r.nombre = 'DIRECTOR'
  AND NOT EXISTS (SELECT 1 FROM dbo.usuario AS u WHERE u.dni = '00000001');
GO

/* =====================================================================
   9. PROCEDIMIENTOS: APROBAR / RECHAZAR SOLICITUDES DE REGISTRO
   ===================================================================== */

-- Aprueba una solicitud en una sola transacción:
--   usuario + (alumno | profesor) + matrícula y cuotas (solo alumnos) + bitácora.
-- Si algo falla se revierte todo. @id_seccion es obligatorio para alumnos.
-- Cuotas del alumno (montos tomados de dbo.config_pago del año de la sección):
--   * Matrícula: vence 7 días después de la aprobación.
--   * Pensión N: una por bimestre (N = número de bimestre), vence al iniciar ese bimestre.
--     Solo se cobran los bimestres que aún no terminaron; si el alumno entra con el
--     bimestre ya empezado, esa pensión vence hoy.
CREATE OR ALTER PROCEDURE dbo.sp_aprobar_solicitud
    @id_solicitud INT,
    @id_director  INT,
    @id_seccion   INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRAN;

        DECLARE @rol VARCHAR(10), @dni CHAR(8), @nombres NVARCHAR(80), @apellidos NVARCHAR(80),
                @correo NVARCHAR(120), @telefono VARCHAR(15), @clave_hash VARCHAR(255),
                @fecha_nac DATE, @apo_nombre NVARCHAR(120), @apo_tel VARCHAR(15), @especialidad NVARCHAR(80);

        SELECT @rol = rol, @dni = dni, @nombres = nombres, @apellidos = apellidos, @correo = correo,
               @telefono = telefono, @clave_hash = clave_hash, @fecha_nac = fecha_nacimiento,
               @apo_nombre = apoderado_nombre, @apo_tel = apoderado_telefono, @especialidad = especialidad
          FROM dbo.solicitud_registro WITH (UPDLOCK, HOLDLOCK)
         WHERE id_solicitud = @id_solicitud AND estado = 'PENDIENTE';

        IF @@ROWCOUNT = 0
            THROW 50001, 'La solicitud no existe o ya fue resuelta.', 1;

        IF NOT EXISTS (SELECT 1 FROM dbo.usuario AS u
                       INNER JOIN dbo.rol AS r ON r.id_rol = u.id_rol
                       WHERE u.id_usuario = @id_director AND r.nombre = 'DIRECTOR' AND u.estado = 'ACTIVO')
            THROW 50002, 'Solo un director activo puede resolver solicitudes.', 1;

        IF EXISTS (SELECT 1 FROM dbo.usuario WHERE dni = @dni OR correo = @correo)
            THROW 50003, 'Ya existe un usuario con ese DNI o correo.', 1;

        DECLARE @id_anio SMALLINT, @codigo VARCHAR(20),
                @monto_matricula DECIMAL(8,2), @monto_pension DECIMAL(8,2),
                @hoy DATE = CAST(SYSDATETIME() AS DATE);

        IF @rol = 'ALUMNO'
        BEGIN
            IF @id_seccion IS NULL
                THROW 50004, 'Para aprobar a un alumno debes elegir su sección.', 1;

            DECLARE @capacidad TINYINT, @estado_anio VARCHAR(10), @anio_nombre VARCHAR(20);
            SELECT @id_anio = s.id_anio, @capacidad = s.capacidad, @estado_anio = a.estado, @anio_nombre = a.nombre
              FROM dbo.seccion AS s
             INNER JOIN dbo.anio_escolar AS a ON a.id_anio = s.id_anio
             WHERE s.id_seccion = @id_seccion;

            IF @id_anio IS NULL
                THROW 50005, 'La sección indicada no existe.', 1;
            IF @estado_anio <> 'ABIERTO'
                THROW 50006, 'El año escolar de esa sección está cerrado.', 1;
            IF (SELECT COUNT(*) FROM dbo.matricula WHERE id_seccion = @id_seccion AND estado = 'ACTIVA') >= @capacidad
                THROW 50007, 'La sección ya alcanzó su capacidad.', 1;

            -- Los montos deben estar configurados para ese año
            SELECT @monto_matricula = monto_matricula, @monto_pension = monto_pension
              FROM dbo.config_pago WHERE id_anio = @id_anio;
            IF @@ROWCOUNT = 0
                THROW 50008, 'Falta configurar los montos de pago (config_pago) para ese año escolar.', 1;
            IF NOT EXISTS (SELECT 1 FROM dbo.bimestre WHERE id_anio = @id_anio AND fecha_fin >= @hoy)
                THROW 50009, 'No hay bimestres vigentes o futuros para cobrar pensiones en ese año.', 1;

            -- Código de alumno: año + DNI (ajústalo si tu colegio usa otro formato)
            SET @codigo = LEFT(CONCAT(@anio_nombre, @dni), 20);
        END;

        -- 1) Usuario
        INSERT INTO dbo.usuario (id_rol, dni, nombres, apellidos, correo, telefono, clave_hash)
        SELECT r.id_rol, @dni, @nombres, @apellidos, @correo, @telefono, @clave_hash
          FROM dbo.rol AS r WHERE r.nombre = @rol;
        DECLARE @id_usuario INT = SCOPE_IDENTITY();

        -- 2) Alumno o profesor (+ matrícula)
        IF @rol = 'ALUMNO'
        BEGIN
            INSERT INTO dbo.alumno (id_usuario, codigo, fecha_nacimiento, apoderado_nombre, apoderado_telefono)
            VALUES (@id_usuario, @codigo, @fecha_nac, @apo_nombre, @apo_tel);
            DECLARE @id_alumno INT = SCOPE_IDENTITY();

            INSERT INTO dbo.matricula (id_alumno, id_seccion, id_anio)
            VALUES (@id_alumno, @id_seccion, @id_anio);
            DECLARE @id_matricula INT = SCOPE_IDENTITY();

            -- Cuota de matrícula (numero = 0), plazo de 7 días
            INSERT INTO dbo.cuota (id_matricula, tipo, numero, monto, fecha_vencimiento)
            VALUES (@id_matricula, 'MATRICULA', 0, @monto_matricula, DATEADD(DAY, 7, @hoy));

            -- Una pensión por bimestre que aún no terminó
            INSERT INTO dbo.cuota (id_matricula, tipo, numero, monto, fecha_vencimiento)
            SELECT @id_matricula, 'PENSION', b.numero, @monto_pension,
                   CASE WHEN b.fecha_inicio < @hoy THEN @hoy ELSE b.fecha_inicio END
              FROM dbo.bimestre AS b
             WHERE b.id_anio = @id_anio AND b.fecha_fin >= @hoy;
        END
        ELSE
        BEGIN
            INSERT INTO dbo.profesor (id_usuario, especialidad) VALUES (@id_usuario, @especialidad);
        END;

        -- 3) Cerrar la solicitud
        UPDATE dbo.solicitud_registro
           SET estado = 'APROBADA', fecha_resolucion = SYSDATETIME(),
               id_resuelto_por = @id_director, id_usuario_creado = @id_usuario
         WHERE id_solicitud = @id_solicitud;

        -- 4) Bitácora
        INSERT INTO dbo.bitacora (id_usuario, accion, tabla_afectada, id_registro, valor_anterior, valor_nuevo)
        VALUES (@id_director, 'MODIFICAR', 'solicitud_registro', @id_solicitud,
                N'{"estado":"PENDIENTE"}',
                (SELECT 'APROBADA' AS estado, @id_usuario AS id_usuario_creado FOR JSON PATH, WITHOUT_ARRAY_WRAPPER));

        INSERT INTO dbo.bitacora (id_usuario, accion, tabla_afectada, id_registro, valor_nuevo)
        VALUES (@id_director, 'CREAR', 'usuario', @id_usuario,
                (SELECT @rol AS rol, @dni AS dni, @correo AS correo FOR JSON PATH, WITHOUT_ARRAY_WRAPPER));

        COMMIT TRAN;
        SELECT @id_usuario AS id_usuario_creado;   -- el correo de aprobación lo envía la aplicación
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRAN;
        THROW;
    END CATCH;
END;
GO

-- Rechaza una solicitud pendiente (el motivo es opcional).
CREATE OR ALTER PROCEDURE dbo.sp_rechazar_solicitud
    @id_solicitud INT,
    @id_director  INT,
    @motivo       NVARCHAR(200) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRAN;

        IF NOT EXISTS (SELECT 1 FROM dbo.usuario AS u
                       INNER JOIN dbo.rol AS r ON r.id_rol = u.id_rol
                       WHERE u.id_usuario = @id_director AND r.nombre = 'DIRECTOR' AND u.estado = 'ACTIVO')
            THROW 50002, 'Solo un director activo puede resolver solicitudes.', 1;

        UPDATE dbo.solicitud_registro
           SET estado = 'RECHAZADA', fecha_resolucion = SYSDATETIME(),
               id_resuelto_por = @id_director, motivo_rechazo = @motivo
         WHERE id_solicitud = @id_solicitud AND estado = 'PENDIENTE';

        IF @@ROWCOUNT = 0
            THROW 50001, 'La solicitud no existe o ya fue resuelta.', 1;

        INSERT INTO dbo.bitacora (id_usuario, accion, tabla_afectada, id_registro, valor_anterior, valor_nuevo)
        VALUES (@id_director, 'MODIFICAR', 'solicitud_registro', @id_solicitud,
                N'{"estado":"PENDIENTE"}',
                (SELECT 'RECHAZADA' AS estado, @motivo AS motivo_rechazo FOR JSON PATH, WITHOUT_ARRAY_WRAPPER));

        COMMIT TRAN;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRAN;
        THROW;
    END CATCH;
END;
GO

-- Verificación rápida
SELECT name AS tabla FROM sys.tables ORDER BY name;
SELECT id_usuario, correo, id_rol FROM dbo.usuario;
SELECT id_solicitud, rol, correo, estado FROM dbo.solicitud_registro;
GO
GO


/* ########## PARTE 2 de 4: Datos de ejemplo: año 2027, 1ro de secundaria A, montos y cursos (antes: 02_datos_ejemplo.sql) ########## */

/* =====================================================================
   Datos de ejemplo: año escolar 2027, un solo grado (1ro de secundaria),
   matrícula S/ 300 y pensión S/ 450 (una por bimestre).
   Ejecutar DESPUÉS de colegio_notas_sqlserver.sql. Se puede repetir sin duplicar.
   ===================================================================== */
USE colegio_notas;
GO

IF NOT EXISTS (SELECT 1 FROM dbo.anio_escolar WHERE nombre = '2027')
    INSERT INTO dbo.anio_escolar (nombre, fecha_inicio, fecha_fin) VALUES ('2027', '2027-03-08', '2027-12-17');

DECLARE @anio SMALLINT = (SELECT id_anio FROM dbo.anio_escolar WHERE nombre = '2027');

INSERT INTO dbo.bimestre (id_anio, numero, fecha_inicio, fecha_fin)
SELECT @anio, v.n, v.ini, v.fin
FROM (VALUES (1,'2027-03-08','2027-05-14'), (2,'2027-05-24','2027-07-30'),
             (3,'2027-08-09','2027-10-15'), (4,'2027-10-18','2027-12-17')) AS v(n, ini, fin)
WHERE NOT EXISTS (SELECT 1 FROM dbo.bimestre b WHERE b.id_anio = @anio AND b.numero = v.n);

IF NOT EXISTS (SELECT 1 FROM dbo.grado WHERE nombre = N'1ro' AND nivel = 'SECUNDARIA')
    INSERT INTO dbo.grado (nombre, nivel) VALUES (N'1ro', 'SECUNDARIA');

DECLARE @grado TINYINT = (SELECT id_grado FROM dbo.grado WHERE nombre = N'1ro' AND nivel = 'SECUNDARIA');

IF NOT EXISTS (SELECT 1 FROM dbo.seccion WHERE id_grado = @grado AND id_anio = @anio AND nombre = N'A')
    INSERT INTO dbo.seccion (id_grado, id_anio, nombre, capacidad) VALUES (@grado, @anio, N'A', 30);

IF NOT EXISTS (SELECT 1 FROM dbo.config_pago WHERE id_anio = @anio)
    INSERT INTO dbo.config_pago (id_anio, monto_matricula, monto_pension)
    VALUES (@anio, 300.00, 450.00);

INSERT INTO dbo.curso (nombre)
SELECT v.nombre FROM (VALUES (N'Matemática'), (N'Comunicación'), (N'Ciencia y tecnología')) AS v(nombre)
WHERE NOT EXISTS (SELECT 1 FROM dbo.curso c WHERE c.nombre = v.nombre);
GO
GO


/* ########## PARTE 3 de 4: Datos del colegio: nombre, teléfono y correo (antes: 04_datos_colegio.sql) ########## */

/* Datos del colegio (los usan las boletas, los comprobantes y la pantalla de datos del colegio).
   Ejecutar en SSMS. Se puede repetir sin problema. */
USE colegio_notas;
GO
UPDATE dbo.institucion
   SET nombre = N'Oscar Miró Quesada',
       direccion = N'Valdiviezo, Ate',
       telefono = '957301371',
       correo = N'OMQ@gmail.com'
 WHERE id_institucion = 1;
GO
GO


/* ########## PARTE 4 de 4: Usuario de la aplicación (colegio_app) y modo mixto (antes: 03_paso2_usuario_app.sql) ########## */

/* =====================================================================
   PASO 2: usuario de la aplicación + modo de autenticación mixto
   Cómo usarlo: ábrelo en SSMS (conectado con tu usuario de Windows) y pulsa F5.
   Después REINICIA el servicio de SQL Server (Win + R -> services.msc ->
   "SQL Server (MSSQLSERVER)" o "(SQLEXPRESS)" -> clic derecho -> Reiniciar).
   Se puede ejecutar varias veces sin problema.
   Usuario: colegio_app   |   Clave: Colegio_Notas_2027x   (ya está en el .env)
   ===================================================================== */
USE master;
GO

-- Activa "SQL Server y Windows" (modo mixto). Se aplica al reiniciar el servicio.
EXEC xp_instance_regwrite N'HKEY_LOCAL_MACHINE', N'Software\Microsoft\MSSQLServer\MSSQLServer', N'LoginMode', REG_DWORD, 2;
GO

IF SUSER_ID(N'colegio_app') IS NULL
    CREATE LOGIN colegio_app WITH PASSWORD = N'Colegio_Notas_2027x', CHECK_POLICY = OFF;
ELSE
    ALTER LOGIN colegio_app WITH PASSWORD = N'Colegio_Notas_2027x';
GO

USE colegio_notas;
GO

IF USER_ID(N'colegio_app') IS NULL
    CREATE USER colegio_app FOR LOGIN colegio_app;
ELSE
    ALTER USER colegio_app WITH LOGIN = colegio_app;
GO

ALTER ROLE db_datareader ADD MEMBER colegio_app;
ALTER ROLE db_datawriter ADD MEMBER colegio_app;
GRANT EXECUTE TO colegio_app;
GO

/* ---------- Diagnóstico (solo lectura) ---------- */
-- Si dice "Solo Windows", reinicia el servicio de SQL Server para que el modo mixto se active.
SELECT CASE WHEN SERVERPROPERTY('IsIntegratedSecurityOnly') = 1
            THEN N'Solo Windows: reinicia el servicio de SQL Server para activar el modo mixto'
            ELSE N'Mixto (correcto)' END AS modo_autenticacion;

-- Lo correcto: Enabled = 1, TcpPort = 1433 y TcpDynamicPorts vacío.
-- Si Enabled = 0 o el puerto es otro, abre SQL Server Configuration Manager -> Protocols -> TCP/IP.
SELECT value_name, value_data
  FROM sys.dm_server_registry
 WHERE (registry_key LIKE N'%SuperSocketNetLib\Tcp'      AND value_name = N'Enabled')
    OR (registry_key LIKE N'%SuperSocketNetLib\Tcp\IPAll' AND value_name IN (N'TcpPort', N'TcpDynamicPorts'));
GO
GO
