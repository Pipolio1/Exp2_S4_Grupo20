/* ===========================================================
   CASO 1 – Programa de Puntos CÍRCULO ALL THE BEST
   =========================================================== */

VAR b_anno_proceso NUMBER;

-- ============================================================
-- ASIGNAR VALOR (ejecutar PRIMERO antes del bloque)
-- Opciones válidas según tus datos:
-- EXEC :b_anno_proceso := 2024;  -- Procesa año 2023
-- EXEC :b_anno_proceso := 2025;  -- Procesa año 2024
-- EXEC :b_anno_proceso := 2026;  -- Procesa año 2025 (RECOMENDADO)
-- ============================================================

EXEC :b_anno_proceso := 2026;

-- ============================================================
-- PREPARACIÓN DE TABLAS
-- ============================================================

BEGIN
   EXECUTE IMMEDIATE 'TRUNCATE TABLE DETALLE_PUNTOS_TARJETA_CATB';
   EXECUTE IMMEDIATE 'TRUNCATE TABLE RESUMEN_PUNTOS_TARJETA_CATB';
   DBMS_OUTPUT.PUT_LINE('Tablas truncadas correctamente');
END;
/

-- ============================================================
-- BLOQUE PRINCIPAL PL/SQL
-- ============================================================

SET SERVEROUTPUT ON;

DECLARE
   -- VARRAY para puntos: 250 normal, 300/550/700 extras
   TYPE tipo_arr_puntos IS VARRAY(4) OF NUMBER;
   arr_puntos tipo_arr_puntos := tipo_arr_puntos(250, 300, 550, 700);
   
   -- Registro PL/SQL para datos del cliente
   TYPE tipo_reg_cliente IS RECORD (
      es_beneficiario BOOLEAN
   );
   reg_cliente tipo_reg_cliente;
   
   -- Variables para FETCH del cursor
   v_numrun            CLIENTE.numrun%TYPE;
   v_dvrun             CLIENTE.dvrun%TYPE;
   v_nro_tarjeta       TRANSACCION_TARJETA_CLIENTE.nro_tarjeta%TYPE;
   v_nro_transaccion   TRANSACCION_TARJETA_CLIENTE.nro_transaccion%TYPE;
   v_fecha_transaccion TRANSACCION_TARJETA_CLIENTE.fecha_transaccion%TYPE;
   v_tipo_transaccion  TIPO_TRANSACCION_TARJETA.nombre_tptran_tarjeta%TYPE;
   v_monto_transaccion TRANSACCION_TARJETA_CLIENTE.monto_transaccion%TYPE;
   v_cod_tipo_trans    TIPO_TRANSACCION_TARJETA.cod_tptran_tarjeta%TYPE;
   v_cod_tipo_cliente  CLIENTE.cod_tipo_cliente%TYPE;
   v_mes_anno          VARCHAR2(6);
   
   -- Variables para cálculos de puntos
   v_puntos_normales   NUMBER;
   v_puntos_extras     NUMBER;
   v_puntos_totales    NUMBER;
   v_monto_anual       NUMBER;
   
   -- Tramos de monto para puntos extras (ingresados paramétricamente)
   v_tramo1_inf        NUMBER := 500000;
   v_tramo1_sup        NUMBER := 700000;
   v_tramo2_inf        NUMBER := 700001;
   v_tramo2_sup        NUMBER := 900000;
   v_tramo3_inf        NUMBER := 900001;
   
   -- Control de proceso
   v_anno_procesar     NUMBER;
   v_total_esperado    PLS_INTEGER := 0;
   v_procesados        PLS_INTEGER := 0;
   
   /* ----------------------------------------------------------
      CURSOR SIN PARÁMETRO: Variable de Cursor (SYS_REFCURSOR)
      Recupera todas las transacciones del año anterior al parámetro
      ---------------------------------------------------------- */
   cur_transacciones SYS_REFCURSOR;
   
   /* ----------------------------------------------------------
      CURSOR CON PARÁMETRO: Cursor Explícito
      Obtiene monto anual acumulado de un cliente específico
      ---------------------------------------------------------- */
   CURSOR cur_monto_anual (p_numrun NUMBER, p_anno NUMBER) IS
      SELECT NVL(SUM(ttc.monto_transaccion), 0)
      FROM   TRANSACCION_TARJETA_CLIENTE ttc
             JOIN TARJETA_CLIENTE tc ON (ttc.nro_tarjeta = tc.nro_tarjeta)
      WHERE  tc.numrun = p_numrun
        AND  EXTRACT(YEAR FROM ttc.fecha_transaccion) = p_anno;

BEGIN
   /* ----------------------------------------------------------
      VALIDACIÓN DE VARIABLE BIND
      ---------------------------------------------------------- */
   IF :b_anno_proceso IS NULL THEN
      DBMS_OUTPUT.PUT_LINE('ERROR: Ejecute primero: EXEC :b_anno_proceso := [valor];');
      RETURN;
   END IF;
   
   -- Calcular año a procesar (anterior al año del parámetro)
   v_anno_procesar := :b_anno_proceso - 1;
   DBMS_OUTPUT.PUT_LINE('Año a procesar: ' || v_anno_procesar);
   
   /* ----------------------------------------------------------
      CONTAR TOTAL DE TRANSACCIONES A PROCESAR
      Sentencia SELECT con función EXTRACT para obtener año
      ---------------------------------------------------------- */
   SELECT COUNT(*)
   INTO   v_total_esperado
   FROM   TRANSACCION_TARJETA_CLIENTE ttc
          JOIN TARJETA_CLIENTE tc ON (ttc.nro_tarjeta = tc.nro_tarjeta)
          JOIN CLIENTE c ON (tc.numrun = c.numrun)
          JOIN TIPO_TRANSACCION_TARJETA ttt ON (ttc.cod_tptran_tarjeta = ttt.cod_tptran_tarjeta)
   WHERE  EXTRACT(YEAR FROM ttc.fecha_transaccion) = v_anno_procesar;
   
   DBMS_OUTPUT.PUT_LINE('Total transacciones encontradas: ' || v_total_esperado);
   
   IF v_total_esperado = 0 THEN
      DBMS_OUTPUT.PUT_LINE('No hay datos para procesar en el año ' || v_anno_procesar);
      RETURN;
   END IF;
   
   /* ----------------------------------------------------------
      ABRIR CURSOR SIN PARÁMETRO
      Sentencia OPEN ejecuta el SELECT y crea el set activo
      ---------------------------------------------------------- */
   OPEN cur_transacciones FOR
      SELECT c.numrun, c.dvrun, ttc.nro_tarjeta, ttc.nro_transaccion,
             ttc.fecha_transaccion, ttt.nombre_tptran_tarjeta,
             ttc.monto_transaccion, ttt.cod_tptran_tarjeta,
             c.cod_tipo_cliente, TO_CHAR(ttc.fecha_transaccion, 'MMYYYY')
      FROM   TRANSACCION_TARJETA_CLIENTE ttc
             JOIN TARJETA_CLIENTE tc ON (ttc.nro_tarjeta = tc.nro_tarjeta)
             JOIN CLIENTE c ON (tc.numrun = c.numrun)
             JOIN TIPO_TRANSACCION_TARJETA ttt ON (ttc.cod_tptran_tarjeta = ttt.cod_tptran_tarjeta)
      WHERE  EXTRACT(YEAR FROM ttc.fecha_transaccion) = v_anno_procesar
      ORDER  BY ttc.fecha_transaccion, c.numrun, ttc.nro_transaccion;
   
   /* ----------------------------------------------------------
      BUCLE DE PROCESAMIENTO
      ---------------------------------------------------------- */
   LOOP
      -- Sentencia FETCH: Recupera fila actual del cursor
      FETCH cur_transacciones 
      INTO  v_numrun, v_dvrun, v_nro_tarjeta, v_nro_transaccion,
            v_fecha_transaccion, v_tipo_transaccion, v_monto_transaccion,
            v_cod_tipo_trans, v_cod_tipo_cliente, v_mes_anno;
      
      -- Atributo %NOTFOUND: Verifica fin del set activo
      EXIT WHEN cur_transacciones%NOTFOUND;
      
      v_procesados := v_procesados + 1;
      
      /* ------------------------------------------------------
         LÓGICA DE NEGOCIO: Cálculo de puntos en PL/SQL
         ------------------------------------------------------ */
      
      -- Determinar si es beneficiario (Dueña Casa=30, Pensionado=40)
      IF v_cod_tipo_cliente IN (30, 40) THEN
         reg_cliente.es_beneficiario := TRUE;
      ELSE
         reg_cliente.es_beneficiario := FALSE;
      END IF;
      
      -- Calcular puntos normales: 250 por cada $100.000
      v_puntos_normales := FLOOR(v_monto_transaccion / 100000) * arr_puntos(1);
      v_puntos_extras := 0;
      
      -- Calcular puntos extras si es beneficiario
      IF reg_cliente.es_beneficiario THEN
         -- Abrir cursor con parámetro para obtener monto anual
         OPEN cur_monto_anual(v_numrun, v_anno_procesar);
         FETCH cur_monto_anual INTO v_monto_anual;
         CLOSE cur_monto_anual;
         
         -- Estructura IF-ELSIF para aplicar puntos según tramo
         IF v_monto_anual BETWEEN v_tramo1_inf AND v_tramo1_sup THEN
            v_puntos_extras := FLOOR(v_monto_transaccion / 100000) * arr_puntos(2); -- 300
         ELSIF v_monto_anual BETWEEN v_tramo2_inf AND v_tramo2_sup THEN
            v_puntos_extras := FLOOR(v_monto_transaccion / 100000) * arr_puntos(3); -- 550
         ELSIF v_monto_anual >= v_tramo3_inf THEN
            v_puntos_extras := FLOOR(v_monto_transaccion / 100000) * arr_puntos(4); -- 700
         END IF;
      END IF;
      
      -- Sumar puntos totales
      v_puntos_totales := v_puntos_normales + v_puntos_extras;
      
      /* ------------------------------------------------------
         INSERT EN TABLA DETALLE
         ------------------------------------------------------ */
      INSERT INTO DETALLE_PUNTOS_TARJETA_CATB (
         numrun, dvrun, nro_tarjeta, nro_transaccion,
         fecha_transaccion, tipo_transaccion, monto_transaccion, puntos_allthebest
      ) VALUES (
         v_numrun, v_dvrun, v_nro_tarjeta, v_nro_transaccion,
         v_fecha_transaccion, v_tipo_transaccion, v_monto_transaccion, v_puntos_totales
      );
      
   END LOOP;
   
   -- Cerrar cursor sin parámetro
   CLOSE cur_transacciones;
   
   /* ----------------------------------------------------------
      GENERAR TABLA RESUMEN POR MES-AÑO
      ---------------------------------------------------------- */
   INSERT INTO RESUMEN_PUNTOS_TARJETA_CATB (
      mes_anno, monto_total_compras, total_puntos_compras,
      monto_total_avances, total_puntos_avances,
      monto_total_savances, total_puntos_savances
   )
   SELECT mes_anno,
          SUM(CASE WHEN cod_tipo_trans = 101 THEN monto ELSE 0 END),
          SUM(CASE WHEN cod_tipo_trans = 101 THEN puntos ELSE 0 END),
          SUM(CASE WHEN cod_tipo_trans = 102 THEN monto ELSE 0 END),
          SUM(CASE WHEN cod_tipo_trans = 102 THEN puntos ELSE 0 END),
          SUM(CASE WHEN cod_tipo_trans = 103 THEN monto ELSE 0 END),
          SUM(CASE WHEN cod_tipo_trans = 103 THEN puntos ELSE 0 END)
   FROM   (
      SELECT ttc.cod_tptran_tarjeta as cod_tipo_trans,
             ttc.monto_transaccion as monto,
             dp.puntos_allthebest as puntos,
             TO_CHAR(ttc.fecha_transaccion, 'MMYYYY') as mes_anno
      FROM   TRANSACCION_TARJETA_CLIENTE ttc
             JOIN DETALLE_PUNTOS_TARJETA_CATB dp 
               ON (ttc.nro_tarjeta = dp.nro_tarjeta 
               AND ttc.nro_transaccion = dp.nro_transaccion)
      WHERE  EXTRACT(YEAR FROM ttc.fecha_transaccion) = v_anno_procesar
   )
   GROUP  BY mes_anno
   ORDER  BY mes_anno;
   
   /* ----------------------------------------------------------
      CONTROL TRANSACCIONAL: Validar antes de COMMIT
      ---------------------------------------------------------- */
   IF v_procesados = v_total_esperado THEN
      COMMIT;
      DBMS_OUTPUT.PUT_LINE('========================================');
      DBMS_OUTPUT.PUT_LINE('PROCESO COMPLETADO CORRECTAMENTE');
      DBMS_OUTPUT.PUT_LINE('Transacciones procesadas: ' || v_procesados);
      DBMS_OUTPUT.PUT_LINE('Meses en resumen: ' || SQL%ROWCOUNT);
      DBMS_OUTPUT.PUT_LINE('========================================');
   ELSE
      ROLLBACK;
      DBMS_OUTPUT.PUT_LINE('ERROR: Validación fallida');
      DBMS_OUTPUT.PUT_LINE('Esperadas: ' || v_total_esperado || 
                           ', Procesadas: ' || v_procesados);
   END IF;
   
EXCEPTION
   WHEN OTHERS THEN
      ROLLBACK;
      DBMS_OUTPUT.PUT_LINE('ERROR CRÍTICO: ' || SQLERRM);
      RAISE;
END;
/

-- ============================================================
-- VALIDACIÓN: Consultas de resultado
-- ============================================================

-- Ver detalle (orden: fecha ASC, RUN ASC, nro transacción ASC)
SELECT numrun, dvrun, nro_tarjeta, nro_transaccion, 
       TO_CHAR(fecha_transaccion, 'DD/MM/YYYY') as fecha,
       tipo_transaccion, monto_transaccion, puntos_allthebest
FROM   DETALLE_PUNTOS_TARJETA_CATB
ORDER  BY fecha_transaccion, numrun, nro_transaccion;

-- Ver resumen (orden: mes_anno ASC)
SELECT mes_anno, 
       monto_total_compras, total_puntos_compras,
       monto_total_avances, total_puntos_avances,
       monto_total_savances, total_puntos_savances
FROM   RESUMEN_PUNTOS_TARJETA_CATB
ORDER  BY mes_anno;






/* ===========================================================
   CASO 2 – Aporte SBIF para Avances y Súper Avances
   
   Objetivo: Calcular aporte a SBIF basado en monto total de 
   transacciones (con interés) de Avances y Súper Avances.
   =========================================================== */

VAR b_anno_proceso NUMBER;

EXEC :b_anno_proceso := 2026;

-- ============================================================
-- PREPARACIÓN DE TABLAS
-- ============================================================

BEGIN
   EXECUTE IMMEDIATE 'TRUNCATE TABLE DETALLE_APORTE_SBIF';
   EXECUTE IMMEDIATE 'TRUNCATE TABLE RESUMEN_APORTE_SBIF';
   DBMS_OUTPUT.PUT_LINE('Tablas truncadas');
END;
/

-- ============================================================
-- BLOQUE PRINCIPAL PL/SQL
-- ============================================================

SET SERVEROUTPUT ON;

DECLARE
   /* ----------------------------------------------------------
      REGISTRO PL/SQL
      ---------------------------------------------------------- */
   TYPE tipo_reg_detalle IS RECORD (
      numrun            CLIENTE.numrun%TYPE,
      dvrun             CLIENTE.dvrun%TYPE,
      nro_tarjeta       TRANSACCION_TARJETA_CLIENTE.nro_tarjeta%TYPE,
      nro_transaccion   TRANSACCION_TARJETA_CLIENTE.nro_transaccion%TYPE,
      fecha_transaccion TRANSACCION_TARJETA_CLIENTE.fecha_transaccion%TYPE,
      tipo_transaccion  TIPO_TRANSACCION_TARJETA.nombre_tptran_tarjeta%TYPE,
      monto_transaccion NUMBER,
      aporte_sbif       NUMBER
   );
   reg_detalle tipo_reg_detalle;
   
   -- Variables auxiliares
   v_cod_tipo_trans    TIPO_TRANSACCION_TARJETA.cod_tptran_tarjeta%TYPE;
   v_total_esperado    PLS_INTEGER := 0;
   v_procesados        PLS_INTEGER := 0;
   v_porc_aporte       NUMBER;
   
   /* ----------------------------------------------------------
      CURSOR CON PARÁMETRO 1: Transacciones del año
      ---------------------------------------------------------- */
   CURSOR cur_transacciones (p_anno NUMBER) IS
      SELECT c.numrun, c.dvrun, ttc.nro_tarjeta, ttc.nro_transaccion,
             ttc.fecha_transaccion, ttt.nombre_tptran_tarjeta,
             ttc.monto_total_transaccion,
             ttt.cod_tptran_tarjeta
      FROM   TRANSACCION_TARJETA_CLIENTE ttc
             JOIN TARJETA_CLIENTE tc ON (ttc.nro_tarjeta = tc.nro_tarjeta)
             JOIN CLIENTE c ON (tc.numrun = c.numrun)
             JOIN TIPO_TRANSACCION_TARJETA ttt ON (ttc.cod_tptran_tarjeta = ttt.cod_tptran_tarjeta)
      WHERE  EXTRACT(YEAR FROM ttc.fecha_transaccion) = p_anno
        AND  ttc.cod_tptran_tarjeta IN (102, 103)
      ORDER  BY ttc.fecha_transaccion, c.numrun;
   
   /* ----------------------------------------------------------
      CURSOR CON PARÁMETRO 2: Porcentaje según tramo
      ---------------------------------------------------------- */
   CURSOR cur_porcentaje (p_monto NUMBER) IS
      SELECT porc_aporte_sbif
      FROM   TRAMO_APORTE_SBIF
      WHERE  p_monto BETWEEN tramo_inf_av_sav AND tramo_sup_av_sav;

BEGIN
   IF :b_anno_proceso IS NULL THEN
      DBMS_OUTPUT.PUT_LINE('ERROR: Asigne :b_anno_proceso');
      RETURN;
   END IF;
   
   DBMS_OUTPUT.PUT_LINE('Procesando año: ' || :b_anno_proceso);
   
   /* ----------------------------------------------------------
      CONTAR TOTAL A PROCESAR
      ---------------------------------------------------------- */
   SELECT COUNT(*)
   INTO   v_total_esperado
   FROM   TRANSACCION_TARJETA_CLIENTE
   WHERE  EXTRACT(YEAR FROM fecha_transaccion) = :b_anno_proceso
     AND  cod_tptran_tarjeta IN (102, 103);
   
   DBMS_OUTPUT.PUT_LINE('Total a procesar: ' || v_total_esperado);
   
   IF v_total_esperado = 0 THEN
      DBMS_OUTPUT.PUT_LINE('No hay datos');
      RETURN;
   END IF;
   
   /* ----------------------------------------------------------
      PROCESAR CON CURSOR CON PARÁMETRO 1
      ---------------------------------------------------------- */
   OPEN cur_transacciones(:b_anno_proceso);
   
   LOOP
      -- CORREGIDO: Ahora capturo las 8 columnas del SELECT
      FETCH cur_transacciones 
      INTO  reg_detalle.numrun, 
            reg_detalle.dvrun, 
            reg_detalle.nro_tarjeta,
            reg_detalle.nro_transaccion, 
            reg_detalle.fecha_transaccion,
            reg_detalle.tipo_transaccion, 
            reg_detalle.monto_transaccion,
            v_cod_tipo_trans;  -- Esta variable faltaba!
      
      EXIT WHEN cur_transacciones%NOTFOUND;
      
      v_procesados := v_procesados + 1;
      
      /* ------------------------------------------------------
         CALCULAR APORTE SBIF EN PL/SQL
         ------------------------------------------------------ */
      
      -- Buscar porcentaje con cursor con parámetro 2
      OPEN cur_porcentaje(reg_detalle.monto_transaccion);
      FETCH cur_porcentaje INTO v_porc_aporte;
      
      IF cur_porcentaje%NOTFOUND THEN
         v_porc_aporte := 0;
      END IF;
      CLOSE cur_porcentaje;
      
      -- Calcular aporte
      reg_detalle.aporte_sbif := ROUND(reg_detalle.monto_transaccion * v_porc_aporte / 100);
      
      -- Insertar detalle
      INSERT INTO DETALLE_APORTE_SBIF VALUES (
         reg_detalle.numrun, reg_detalle.dvrun, reg_detalle.nro_tarjeta,
         reg_detalle.nro_transaccion, reg_detalle.fecha_transaccion,
         reg_detalle.tipo_transaccion, reg_detalle.monto_transaccion,
         reg_detalle.aporte_sbif
      );
      
   END LOOP;
   
   CLOSE cur_transacciones;
   
   /* ----------------------------------------------------------
      GENERAR RESUMEN
      ---------------------------------------------------------- */
   INSERT INTO RESUMEN_APORTE_SBIF (
      mes_anno, tipo_transaccion,
      monto_total_transacciones, aporte_total_abif
   )
   SELECT TO_CHAR(fecha_transaccion, 'MMYYYY'),
          tipo_transaccion,
          SUM(monto_transaccion),
          SUM(aporte_sbif)
   FROM   DETALLE_APORTE_SBIF
   GROUP  BY TO_CHAR(fecha_transaccion, 'MMYYYY'), tipo_transaccion
   ORDER  BY 1, 2;
   
   /* ----------------------------------------------------------
      VALIDACIÓN Y COMMIT
      ---------------------------------------------------------- */
   IF v_procesados = v_total_esperado THEN
      COMMIT;
      DBMS_OUTPUT.PUT_LINE('OK: Procesadas ' || v_procesados || ' transacciones');
      DBMS_OUTPUT.PUT_LINE('Resumen: ' || SQL%ROWCOUNT || ' registros');
   ELSE
      ROLLBACK;
      DBMS_OUTPUT.PUT_LINE('ERROR: Esperadas ' || v_total_esperado || 
                           ', Procesadas ' || v_procesados);
   END IF;
   
EXCEPTION
   WHEN OTHERS THEN
      ROLLBACK;
      DBMS_OUTPUT.PUT_LINE('ERROR: ' || SQLERRM);
      RAISE;
END;
/

-- ============================================================
-- VALIDACIÓN
-- ============================================================

SELECT * FROM DETALLE_APORTE_SBIF ORDER BY fecha_transaccion, numrun;
SELECT * FROM RESUMEN_APORTE_SBIF ORDER BY mes_anno, tipo_transaccion;