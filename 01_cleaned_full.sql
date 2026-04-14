--------------------------------------------------------------------------------
-- 01_cleaned_full.sql
-- 원본 SQL을 CTE 기반으로 정리한 완전본 (pivot 70컬럼 모두 전개)
-- - 구문 오류(LE CASE 괄호 누락) 수정
-- - B 서브쿼리의 COL19 모순 필터는 OR로 해석 (주석 표시)
-- - 이중 중복제거(DISTINCT + RN=1) 중 DISTINCT 유지, 내부 GROUP BY는 DISTINCT로 대체
-- - 의미는 원본과 동일 유지, 튜닝은 03_optimized.sql에서 진행
--------------------------------------------------------------------------------

WITH
-- [L1] TBL1 + TBL2(BE,BE1) 1차 셀프조인 ----------------------------------------
base_tbl1 AS (
    SELECT /*+ FULL(T) FULL(BE) FULL(BE1) */ DISTINCT
           T.COL19, T.COL4, T.COL1, T.COL3, T.COL11, T.COL12,
           T.COL2,  T.COL5, T.COL9, T.COL7, T.COL8, T.COL10, T.COL6,
           BE1.COL1  AS COL20,
           BE.COL15  AS COL17,
           BE1.COL15 AS COL18
      FROM SCHEMA1.TBL1 T
      LEFT JOIN SCHEMA1.TBL2 BE
        ON  BE.COL1   = T.COL1
        AND BE.COL3  IN ('STR8','STR9')
        AND BE.COL20 IN ('STR10','STR11')
        AND BE.COL15 IS NOT NULL
        AND BE.COL15 <> '-'
        AND BE.COL11  BETWEEN SYSDATE - 30 AND SYSDATE
      LEFT JOIN SCHEMA1.TBL2 BE1
        ON  BE1.COL1   = T.COL1
        AND BE1.COL20 IN ('STR11')
        AND BE1.COL15 <> '-'
        AND BE1.COL11  BETWEEN SYSDATE - 30 AND SYSDATE
     WHERE T.COL19 IN ('STR12','STR13')
       AND T.COL3   = 'STR14'
       AND T.COL11  BETWEEN SYSDATE - 30 AND SYSDATE
       AND (T.COL2 LIKE 'STR15%' OR T.COL2 LIKE 'STR16%')
),

-- [L2] base_tbl1 + TBL2(BE2,BE3) 2차 셀프조인 ----------------------------------
assy_raw AS (
    SELECT /*+ FULL(BE2) FULL(BE3) */
           A.COL4, A.COL1, A.COL3, A.COL11, A.COL12 AS COL13,
           A.COL2, A.COL7, A.COL5, A.COL8, A.COL9, A.COL10, A.COL6,
           NVL(NVL(NVL(BE3.COL15, BE2.COL16), A.COL17), A.COL18) AS COL14
      FROM base_tbl1 A
      LEFT JOIN SCHEMA1.TBL2 BE2
        ON  BE2.COL1   = A.COL1
        AND BE2.COL20 IN ('STR11')
        AND BE2.COL16 <> '-'
        AND BE2.COL11  BETWEEN SYSDATE - 30 AND SYSDATE
      LEFT JOIN SCHEMA1.TBL2 BE3
        ON  BE3.COL1  = BE2.COL16
        AND BE3.COL3  = 'STR8'
        AND BE3.COL20 IN ('STR10')
        AND BE3.COL15 <> '-'
        AND BE3.COL11  BETWEEN SYSDATE - 30 AND SYSDATE
),

-- [L3] ASSY : 중복 제거 -------------------------------------------------------
assy AS (
    SELECT DISTINCT
           COL1, COL3, COL4, COL2, COL7, COL8, COL9, COL10,
           COL5, COL6, COL11, COL12, COL13, COL14
      FROM assy_raw
),

-- [L4] LE : TBL2 CASE 매핑 ----------------------------------------------------
le AS (
    SELECT /*+ FULL(BE) */
           COL21, COL1, COL22,
           CASE
             WHEN COL3 IN ('STR17','STR14') AND COL22 LIKE 'STR18%'
                  AND COL20 = 'STR19' AND COL23 = 'STR20'      THEN COL15
             WHEN COL3 IN ('STR17')          AND COL20 = 'STR11'
                  AND COL23 = 'STR22'                          THEN COL15
             WHEN COL3 IN ('STR14')          AND COL20 = 'STR11'
                  AND COL23 = 'STR22'                          THEN COL15
             WHEN COL3 IN ('STR21')          AND COL20 = 'STR11'
                  AND COL23 = 'STR22'                          THEN COL15
             WHEN COL3 IN ('STR17','STR14') AND COL22 LIKE 'STR18%'
                  AND COL20 = 'STR19'                          THEN COL15
             WHEN COL3 IN ('STR17','STR21') AND COL20 = 'STR23' THEN COL15
           END AS COL15
      FROM SCHEMA1.TBL2 BE
     WHERE COL11  BETWEEN SYSDATE - 30 AND SYSDATE
       AND COL20 IN ('STR19','STR23','STR11')
       AND COL15 <> '-'
       AND COL3  IN ('STR17','STR14','STR21')
       AND (
              (COL3 IN ('STR17','STR14') AND COL22 LIKE 'STR18%' AND COL20 = 'STR19')
           OR (COL3 IN ('STR17','STR14','STR21') AND COL20 = 'STR11' AND COL23 = 'STR22')
           OR (COL3 IN ('STR17','STR21') AND COL20 = 'STR23')
           )
),

-- [L5] CHIP_ORDER : TBL7 CONNECT BY 전개 --------------------------------------
chip_order AS (
    SELECT c.COL6, c.COL9, c.CHIP_ORDER
      FROM (
             SELECT SUBSTR(a.COL26, -3, 3) AS COL6,
                    a.COL9,
                    ROW_NUMBER() OVER (PARTITION BY a.COL19, a.COL26
                                       ORDER BY a.COL9) AS CHIP_ORDER
               FROM (SELECT COL19, COL26, COL2, COL27, COL28,
                            COL9, COL29, COL30
                       FROM SCHEMA1.TBL7
                      WHERE COL9 <> 0) a,
                    (SELECT LEVEL AS NUM
                       FROM DUAL
                    CONNECT BY LEVEL <= (SELECT MAX(COL29)
                                           FROM SCHEMA1.TBL7
                                          WHERE COL9 <> 0)) b
              WHERE b.NUM BETWEEN 1 AND a.COL29
           ) c
     GROUP BY c.COL6, c.COL9, c.CHIP_ORDER
),

-- [L6] B : TBL5 + CHIP_ORDER --------------------------------------------------
-- ⚠ 원본: WHERE COL19 IN ('STR12','STR13') AND COL19 IN ('STR27','STR28')
--    → 항상 공집합이므로 의도적으로 OR (합집합)로 해석.
b AS (
    SELECT COL25, COL18, COL19, COL20, COL6, COL9, COL21
      FROM (
             SELECT SBL.COL25, SBL.COL18, SBL.COL19, SBL.COL20,
                    SUBSTR(SBL.COL2, -3, 3)        AS COL6,
                    NVL(co.CHIP_ORDER, SBL.COL9)   AS COL9,
                    SBL.COL21,
                    ROW_NUMBER() OVER (PARTITION BY SBL.COL25, SBL.COL18,
                                                    SBL.COL19, SBL.COL2, SBL.COL9
                                       ORDER BY SBL.COL21 DESC) AS RN
               FROM SCHEMA1.TBL5 SBL
               LEFT JOIN chip_order co
                 ON  co.COL6       = SUBSTR(SBL.COL2, -3, 3)
                 AND co.CHIP_ORDER = SBL.COL9
              WHERE SBL.COL19 IN ('STR12','STR13','STR27','STR28')
                AND SBL.COL21 >= SYSDATE - 30
           )
     WHERE RN = 1
     GROUP BY COL25, COL18, COL19, COL20, COL6, COL9, COL21
),

-- [L7] F : TBL3 + ASSY + LE + MAT + MM2 + B -----------------------------------
f AS (
    SELECT /*+ FULL(A) FULL(MAT) FULL(MM2) USE_HASH(A ASSY LE MAT MM2 B) */ DISTINCT
           A.COL1,
           A.COL2            AS A_COL2,
           ASSY.COL2         AS ASSY_COL2,
           A.COL3            AS COL5,
           A.COL4,
           A.COL5,
           A.COL6,
           ASSY.COL7,
           ASSY.COL8,
           ASSY.COL9,
           ASSY.COL10,
           ASSY.COL11,
           ASSY.COL12,
           ASSY.COL13,
           ASSY.COL14,
           LE.COL15,
           LE.COL22          AS COL16,
           LE.COL21          AS COL17,
           B.COL18,
           B.COL19,
           B.COL20,
           B.COL9            AS B_COL9,
           B.COL21,
           NVL(MAT.COL3, MM2.COL3) AS COL3,
           NVL(MAT.COL4, MM2.COL4) AS COL4
      FROM SCHEMA1.TBL3 A
      INNER JOIN assy ASSY
        ON  A.COL1 = ASSY.COL1
        AND A.COL3 = ASSY.COL3
        AND A.COL4 = ASSY.COL4
        AND A.COL5 = ASSY.COL5
        AND A.COL6 = ASSY.COL6
      LEFT JOIN le LE
        ON  LE.COL1  = ASSY.COL1
        AND LE.COL21 = 'STR12'
      LEFT JOIN SCHEMA1.TBL4 MAT
        ON  MAT.COL1  = LE.COL15
        AND MAT.COL24 IN ('STR24','STR25')
        AND MAT.COL3  IN ('STR17','STR14','STR21')
        AND MAT.COL4 LIKE 'STR26%'
        AND MAT.COL11 >= SYSDATE - 30
      LEFT JOIN SCHEMA1.TBL4 MM2
        ON  MM2.COL1  = LE.COL1
        AND MM2.COL24 IN ('STR24','STR25')
        AND MM2.COL3  IN ('STR17','STR14','STR21')
        AND MM2.COL4 LIKE 'STR26%'
        AND MM2.COL11 >= SYSDATE - 30
      LEFT JOIN b B
        ON  B.COL25  = A.COL25
        AND B.COL6   = A.COL6
        AND B.COL9   = ASSY.COL9
     WHERE A.COL19 = 'STR12'
       AND A.COL3  = 'STR14'
       AND A.COL11 >= SYSDATE - 30
),

-- [L8] DCT : TBL1 집계 --------------------------------------------------------
dct AS (
    SELECT /*+ FULL(LCT) */
           LCT.COL1 AS COL31,
           LCT.COL2 AS COL32,
           LCT.COL5 AS COL33,
           LCT.COL3 AS COL34,
           LCT.COL113,
           LCT.COL114,
           MAX(LCT.COL8)  AS COL21,
           MIN(LCT.COL9)  AS COL22,
           SUM(LCT.COL10) AS COL23,
           MAX(LCT.COL11) AS COL25
      FROM SCHEMA1.TBL1 LCT
     WHERE LCT.COL19 IN ('STR12','STR13')
       AND LCT.COL3  IN ('STR27','STR28')
       AND LCT.COL11 >= SYSDATE - 30
     GROUP BY LCT.COL1, LCT.COL2, LCT.COL5, LCT.COL3, LCT.COL113, LCT.COL114
),

-- [L9] DC : TBL6 pivot --------------------------------------------------------
sb_dedup AS (
    SELECT COL1, COL3, COL31, COL32, COL21
      FROM (
             SELECT /*+ FULL(SB) */
                    COL1, COL3, COL31, COL32, COL21,
                    ROW_NUMBER() OVER (PARTITION BY COL1, COL3, COL31
                                       ORDER BY COL21 DESC) AS RK
               FROM SCHEMA1.TBL6 SB
              WHERE (COL31 LIKE 'STR97%' OR COL31 LIKE 'STR98%')
                AND COL3  IN ('STR27','STR28')
                AND COL21 >= SYSDATE - 30
           )
     WHERE RK = 1
),
dc_pivot AS (
    SELECT COL1, COL3, COL21,
           SUM(CASE WHEN COL31 = 'STR29' THEN COL32 ELSE 0 END) AS COL28,
           SUM(CASE WHEN COL31 = 'STR30' THEN COL32 ELSE 0 END) AS COL29,
           SUM(CASE WHEN COL31 = 'STR31' THEN COL32 ELSE 0 END) AS COL30,
           SUM(CASE WHEN COL31 = 'STR32' THEN COL32 ELSE 0 END) AS COL31_V,
           SUM(CASE WHEN COL31 = 'STR33' THEN COL32 ELSE 0 END) AS COL32_V,
           SUM(CASE WHEN COL31 = 'STR34' THEN COL32 ELSE 0 END) AS COL33,
           SUM(CASE WHEN COL31 = 'STR35' THEN COL32 ELSE 0 END) AS COL34,
           SUM(CASE WHEN COL31 = 'STR36' THEN COL32 ELSE 0 END) AS COL35,
           SUM(CASE WHEN COL31 = 'STR37' THEN COL32 ELSE 0 END) AS COL36,
           SUM(CASE WHEN COL31 = 'STR38' THEN COL32 ELSE 0 END) AS COL37,
           SUM(CASE WHEN COL31 = 'STR39' THEN COL32 ELSE 0 END) AS COL38,
           SUM(CASE WHEN COL31 = 'STR40' THEN COL32 ELSE 0 END) AS COL39,
           SUM(CASE WHEN COL31 = 'STR41' THEN COL32 ELSE 0 END) AS COL40,
           SUM(CASE WHEN COL31 = 'STR42' THEN COL32 ELSE 0 END) AS COL41,
           SUM(CASE WHEN COL31 = 'STR43' THEN COL32 ELSE 0 END) AS COL42,
           SUM(CASE WHEN COL31 = 'STR44' THEN COL32 ELSE 0 END) AS COL43,
           SUM(CASE WHEN COL31 = 'STR45' THEN COL32 ELSE 0 END) AS COL44,
           SUM(CASE WHEN COL31 = 'STR46' THEN COL32 ELSE 0 END) AS COL45,
           SUM(CASE WHEN COL31 = 'STR47' THEN COL32 ELSE 0 END) AS COL46,
           SUM(CASE WHEN COL31 = 'STR48' THEN COL32 ELSE 0 END) AS COL47,
           SUM(CASE WHEN COL31 = 'STR49' THEN COL32 ELSE 0 END) AS COL48,
           SUM(CASE WHEN COL31 = 'STR50' THEN COL32 ELSE 0 END) AS COL49,
           SUM(CASE WHEN COL31 = 'STR51' THEN COL32 ELSE 0 END) AS COL50,
           SUM(CASE WHEN COL31 = 'STR52' THEN COL32 ELSE 0 END) AS COL51,
           SUM(CASE WHEN COL31 = 'STR53' THEN COL32 ELSE 0 END) AS COL52,
           SUM(CASE WHEN COL31 = 'STR54' THEN COL32 ELSE 0 END) AS COL53,
           SUM(CASE WHEN COL31 = 'STR55' THEN COL32 ELSE 0 END) AS COL54,
           SUM(CASE WHEN COL31 = 'STR56' THEN COL32 ELSE 0 END) AS COL55,
           SUM(CASE WHEN COL31 = 'STR57' THEN COL32 ELSE 0 END) AS COL56,
           SUM(CASE WHEN COL31 = 'STR58' THEN COL32 ELSE 0 END) AS COL57,
           SUM(CASE WHEN COL31 = 'STR59' THEN COL32 ELSE 0 END) AS COL58,
           SUM(CASE WHEN COL31 = 'STR60' THEN COL32 ELSE 0 END) AS COL59,
           SUM(CASE WHEN COL31 = 'STR61' THEN COL32 ELSE 0 END) AS COL60,
           SUM(CASE WHEN COL31 = 'STR62' THEN COL32 ELSE 0 END) AS COL61,
           SUM(CASE WHEN COL31 = 'STR63' THEN COL32 ELSE 0 END) AS COL62,
           SUM(CASE WHEN COL31 = 'STR64' THEN COL32 ELSE 0 END) AS COL63,
           SUM(CASE WHEN COL31 = 'STR65' THEN COL32 ELSE 0 END) AS COL64,
           SUM(CASE WHEN COL31 = 'STR66' THEN COL32 ELSE 0 END) AS COL65,
           SUM(CASE WHEN COL31 = 'STR67' THEN COL32 ELSE 0 END) AS COL66,
           SUM(CASE WHEN COL31 = 'STR68' THEN COL32 ELSE 0 END) AS COL67,
           SUM(CASE WHEN COL31 = 'STR69' THEN COL32 ELSE 0 END) AS COL68,
           SUM(CASE WHEN COL31 = 'STR70' THEN COL32 ELSE 0 END) AS COL69,
           SUM(CASE WHEN COL31 = 'STR71' THEN COL32 ELSE 0 END) AS COL70,
           SUM(CASE WHEN COL31 = 'STR72' THEN COL32 ELSE 0 END) AS COL71,
           SUM(CASE WHEN COL31 = 'STR73' THEN COL32 ELSE 0 END) AS COL72,
           SUM(CASE WHEN COL31 = 'STR74' THEN COL32 ELSE 0 END) AS COL73,
           SUM(CASE WHEN COL31 = 'STR75' THEN COL32 ELSE 0 END) AS COL74,
           SUM(CASE WHEN COL31 = 'STR76' THEN COL32 ELSE 0 END) AS COL75,
           SUM(CASE WHEN COL31 = 'STR77' THEN COL32 ELSE 0 END) AS COL76,
           SUM(CASE WHEN COL31 = 'STR78' THEN COL32 ELSE 0 END) AS COL77,
           SUM(CASE WHEN COL31 = 'STR79' THEN COL32 ELSE 0 END) AS COL78,
           SUM(CASE WHEN COL31 = 'STR80' THEN COL32 ELSE 0 END) AS COL79,
           SUM(CASE WHEN COL31 = 'STR81' THEN COL32 ELSE 0 END) AS COL80,
           SUM(CASE WHEN COL31 = 'STR82' THEN COL32 ELSE 0 END) AS COL81,
           SUM(CASE WHEN COL31 = 'STR83' THEN COL32 ELSE 0 END) AS COL82,
           SUM(CASE WHEN COL31 = 'STR84' THEN COL32 ELSE 0 END) AS COL83,
           SUM(CASE WHEN COL31 = 'STR85' THEN COL32 ELSE 0 END) AS COL84,
           SUM(CASE WHEN COL31 = 'STR86' THEN COL32 ELSE 0 END) AS COL85,
           SUM(CASE WHEN COL31 = 'STR87' THEN COL32 ELSE 0 END) AS COL86,
           SUM(CASE WHEN COL31 = 'STR88' THEN COL32 ELSE 0 END) AS COL87,
           -- 원본 동일: COL88~COL97 은 pivot에 없음 (상위 F 컬럼)
           SUM(CASE WHEN COL31 = 'STR89' THEN COL32 ELSE 0 END) AS COL98,
           SUM(CASE WHEN COL31 = 'STR90' THEN COL32 ELSE 0 END) AS COL99,
           SUM(CASE WHEN COL31 = 'STR91' THEN COL32 ELSE 0 END) AS COL100,
           SUM(CASE WHEN COL31 = 'STR92' THEN COL32 ELSE 0 END) AS COL101,
           SUM(CASE WHEN COL31 = 'STR93' THEN COL32 ELSE 0 END) AS COL102,
           SUM(CASE WHEN COL31 = 'STR94' THEN COL32 ELSE 0 END) AS COL25,
           SUM(CASE WHEN COL31 = 'STR95' THEN COL32 ELSE 0 END) AS COL26,
           SUM(CASE WHEN COL31 = 'STR96' THEN COL32 ELSE 0 END) AS COL27,
           ROW_NUMBER() OVER (PARTITION BY COL1, COL3 ORDER BY COL21 DESC) AS RK2
      FROM sb_dedup
     GROUP BY COL1, COL3, COL21
),
dc AS (
    SELECT *
      FROM dc_pivot
     WHERE RK2 = 1
),

-- [L10] 최상위 : F + DCT + DC ------------------------------------------------
joined AS (
    SELECT /*+ USE_HASH(F DC) */ DISTINCT
           F.COL1,
           F.A_COL2   AS COL2,
           CASE F.COL3
             WHEN 'STR1' THEN 'STR99'
             WHEN 'STR2' THEN 'STR100'
             WHEN 'STR3' THEN 'STR101'
             WHEN 'STR4' THEN 'STR102'
             WHEN 'STR5' THEN 'STR103'
             WHEN 'STR6' THEN 'STR104'
             WHEN 'STR7' THEN 'STR105'
             ELSE F.COL3
           END                                           AS COL3,
           F.COL4,
           F.COL5, F.COL6, F.COL7, F.COL8, F.COL9, F.COL10,
           F.COL11, F.COL12, F.COL13, F.COL14, F.COL15, F.COL16, F.COL17,
           F.COL18, F.COL19,
           NVL(F.COL20, F.COL21)                          AS COL20,
           DCT.COL21                                      AS COL21,
           DCT.COL22                                      AS COL22,
           NVL(DCT.COL23, DCT.COL25)                      AS COL23,
           TO_CHAR(NVL(DCT.COL23, DCT.COL25),'YYYYMMDD')  AS COL24,
           DC.COL25, DC.COL26, DC.COL27,
           DC.COL28, DC.COL29, DC.COL30,
           DC.COL31_V AS COL31, DC.COL32_V AS COL32,
           DC.COL33, DC.COL34, DC.COL35, DC.COL36, DC.COL37,
           DC.COL38, DC.COL39, DC.COL40, DC.COL41, DC.COL42,
           DC.COL43, DC.COL44, DC.COL45, DC.COL46, DC.COL47,
           DC.COL48, DC.COL49, DC.COL50, DC.COL51, DC.COL52,
           DC.COL53, DC.COL54, DC.COL55, DC.COL56, DC.COL57,
           DC.COL58, DC.COL59, DC.COL60, DC.COL61, DC.COL62,
           DC.COL63, DC.COL64, DC.COL65, DC.COL66, DC.COL67,
           DC.COL68, DC.COL69, DC.COL70, DC.COL71, DC.COL72,
           DC.COL73, DC.COL74, DC.COL75, DC.COL76, DC.COL77,
           DC.COL78, DC.COL79, DC.COL80, DC.COL81, DC.COL82,
           DC.COL83, DC.COL84, DC.COL85, DC.COL86, DC.COL87,
           CAST(NULL AS NUMBER) AS COL88,  CAST(NULL AS NUMBER) AS COL89,
           CAST(NULL AS NUMBER) AS COL90,  CAST(NULL AS NUMBER) AS COL91,
           CAST(NULL AS NUMBER) AS COL92,  CAST(NULL AS NUMBER) AS COL93,
           CAST(NULL AS NUMBER) AS COL94,  CAST(NULL AS NUMBER) AS COL95,
           CAST(NULL AS NUMBER) AS COL96,  CAST(NULL AS NUMBER) AS COL97,
           DC.COL98, DC.COL99, DC.COL100, DC.COL101, DC.COL102,
           DCT.COL113 AS COL103, DCT.COL114 AS COL104,
           CAST(NULL AS NUMBER) AS COL105, CAST(NULL AS NUMBER) AS COL106,
           CAST(NULL AS NUMBER) AS COL107, CAST(NULL AS NUMBER) AS COL108,
           CAST(NULL AS NUMBER) AS COL109, CAST(NULL AS NUMBER) AS COL110,
           CAST(NULL AS NUMBER) AS COL111, CAST(NULL AS NUMBER) AS COL112,
           DCT.COL113,
           DCT.COL114,
           ROW_NUMBER() OVER (PARTITION BY F.COL1 ORDER BY F.COL3 ASC) AS RN
      FROM f F
      LEFT JOIN dct DCT
        ON  DCT.COL31 = F.COL18
        AND DCT.COL34 = F.COL19
      LEFT JOIN dc  DC
        ON  DC.COL1 = F.COL18
        AND DC.COL3 = F.COL19
        AND F.COL21 BETWEEN DC.COL21 - 1 AND DC.COL21 + 1
)
SELECT *
  FROM joined
 WHERE RN = 1
 ORDER BY COL1, COL2, COL3, COL4, COL5, COL6, COL7, COL8, COL9;
