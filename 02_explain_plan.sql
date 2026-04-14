--------------------------------------------------------------------------------
-- 02_explain_plan.sql
-- Oracle EXPLAIN PLAN 수집 + 실제 실행 통계 수집 스크립트
--
-- 사용 순서:
--   1) PLAN_TABLE 이 없으면 @?/rdbms/admin/utlxplan 로 생성
--   2) 아래 블록을 원하는 도구(SQL*Plus / SQL Developer / SQLcl)에서 실행
--   3) 플랜 3종 (기본 / ALL / ADVANCED) + 실행시 plan hash + row source 통계
--------------------------------------------------------------------------------

SET LINESIZE 200
SET PAGESIZE 1000
SET LONG  100000
SET LONGCHUNKSIZE 100000
SET SERVEROUTPUT OFF
ALTER SESSION SET STATISTICS_LEVEL = ALL;

-- =============================================================================
-- A. 정적 EXPLAIN PLAN (쿼리 실행 없음, CBO 예상치만)
-- =============================================================================
EXPLAIN PLAN SET STATEMENT_ID = 'sql_clean_v1' FOR
@01_cleaned_full.sql
/

-- A-1. 기본 출력
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(
                        statement_id => 'sql_clean_v1',
                        format       => 'TYPICAL'));

-- A-2. 프레디킷 / 프로젝션 포함
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(
                        statement_id => 'sql_clean_v1',
                        format       => 'ALL +OUTLINE +PREDICATE +PROJECTION'));

-- A-3. 힌트 분석 포함 (Oracle 12c+)
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(
                        statement_id => 'sql_clean_v1',
                        format       => 'ADVANCED +HINT_REPORT'));

-- =============================================================================
-- B. 실제 실행 + 런타임 통계 (E-Rows / A-Rows / Buffers / 시간)
--    -> 병목 진단에 가장 유용. 소요시간 주의.
-- =============================================================================

-- B-1. 실행 (결과는 버림)
SELECT /*+ GATHER_PLAN_STATISTICS MONITOR */ COUNT(*) AS row_cnt
  FROM (
         -- 01_cleaned_full.sql 본문을 그대로 붙여넣어 실행
         -- (도구에서 @01_cleaned_full.sql 로 대체 가능)
       );

-- B-2. 마지막 실행 플랜 + 실측치
SELECT *
  FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(
                 format => 'ALLSTATS LAST +PEEKED_BINDS +OUTLINE'));

-- B-3. SQL Monitor 리포트 (Tuning Pack 필요, Oracle 11g+)
SELECT DBMS_SQLTUNE.REPORT_SQL_MONITOR(
           type        => 'TEXT',
           report_level=> 'ALL'
       ) AS monitor_report
  FROM DUAL;

-- =============================================================================
-- C. 한번에 플랜 해시가 바뀌는지 확인
-- =============================================================================
SELECT sql_id, plan_hash_value, child_number,
       executions, elapsed_time/1e6 AS elapsed_sec,
       buffer_gets, rows_processed
  FROM v$sql
 WHERE sql_text LIKE '%sql_clean_v1%'
 ORDER BY last_active_time DESC;

-- =============================================================================
-- D. 참고: 각 서브블록만 따로 돌려 EXPLAIN 보기 위한 조각 (병목 추적용)
-- =============================================================================

-- D-1. CHIP_ORDER CTE 단독 (CONNECT BY 폭발 확인)
EXPLAIN PLAN SET STATEMENT_ID = 'chip_only' FOR
WITH chip_order AS (
    SELECT c.COL6, c.COL9, c.CHIP_ORDER
      FROM (SELECT SUBSTR(a.COL26,-3,3) AS COL6, a.COL9,
                   ROW_NUMBER() OVER (PARTITION BY a.COL19, a.COL26 ORDER BY a.COL9) CHIP_ORDER
              FROM (SELECT COL19, COL26, COL9, COL29 FROM SCHEMA1.TBL7 WHERE COL9<>0) a,
                   (SELECT LEVEL NUM FROM DUAL
                     CONNECT BY LEVEL <= (SELECT MAX(COL29) FROM SCHEMA1.TBL7 WHERE COL9<>0)) b
             WHERE b.NUM BETWEEN 1 AND a.COL29
           ) c
     GROUP BY c.COL6, c.COL9, c.CHIP_ORDER
)
SELECT COUNT(*) FROM chip_order;

SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(statement_id=>'chip_only', format=>'ALL'));

-- D-2. DC pivot 단독
EXPLAIN PLAN SET STATEMENT_ID = 'dc_only' FOR
SELECT /*+ FULL(SB) */ COUNT(*)
  FROM SCHEMA1.TBL6 SB
 WHERE (COL31 LIKE 'STR97%' OR COL31 LIKE 'STR98%')
   AND COL3  IN ('STR27','STR28')
   AND COL21 >= SYSDATE - 30;

SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(statement_id=>'dc_only', format=>'ALL'));

-- =============================================================================
-- E. 실행 순서 읽는 법 (요약)
--    - DBMS_XPLAN 결과의 Id 들여쓰기 깊은 것부터 위로 올라가며 실행
--    - Operation 에 * 표시가 있으면 프레디킷 섹션에 필터 조건 표기
--    - A-Rows vs E-Rows 차이가 10배 이상이면 통계 문제 (DBMS_STATS.GATHER_*)
--    - Buffers 가 가장 큰 step 이 실제 I/O 병목
-- =============================================================================
