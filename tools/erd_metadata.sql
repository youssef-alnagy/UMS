-- erd_metadata.sql — dumps the LIVE schema metadata used by tools/generate_erd.py
-- RUN AS : UMS.   Output lines:
--   COL|table|column_id|column|data type|nullable(Y/N)|is_pk(Y/N)|is_fk(Y/N)|virtual(YES/NO)
--   REL|fk_name|child_table|child_columns|parent_table|fk_columns_mandatory(Y/N)|fk_unique(Y/N)
SET HEADING OFF
SET FEEDBACK OFF
SET PAGESIZE 0
SET LINESIZE 400
SET TRIMSPOOL ON
SET TRIMOUT ON
WITH pk AS (
  SELECT cc.table_name, cc.column_name FROM user_constraints c
    JOIN user_cons_columns cc ON cc.constraint_name = c.constraint_name
   WHERE c.constraint_type = 'P'),
fk AS (
  SELECT DISTINCT cc.table_name, cc.column_name FROM user_constraints c
    JOIN user_cons_columns cc ON cc.constraint_name = c.constraint_name
   WHERE c.constraint_type = 'R')
SELECT 'COL|' || c.table_name || '|' || c.column_id || '|' || c.column_name || '|' ||
       c.data_type ||
       CASE WHEN c.data_type = 'NUMBER' AND c.data_precision IS NOT NULL
              THEN '(' || c.data_precision || CASE WHEN c.data_scale > 0 THEN ',' || c.data_scale END || ')'
            WHEN c.data_type IN ('VARCHAR2', 'CHAR') THEN '(' || c.char_length || ')'
       END || '|' || c.nullable || '|' ||
       NVL2(pk.column_name, 'Y', 'N') || '|' || NVL2(fk.column_name, 'Y', 'N') || '|' || c.virtual_column
  FROM user_tab_cols c
  LEFT JOIN pk ON pk.table_name = c.table_name AND pk.column_name = c.column_name
  LEFT JOIN fk ON fk.table_name = c.table_name AND fk.column_name = c.column_name
 WHERE c.hidden_column = 'NO'
   AND c.table_name IN (SELECT table_name FROM user_tables)
 ORDER BY c.table_name, c.column_id;

SELECT 'REL|' || c.constraint_name || '|' || c.table_name || '|' ||
       (SELECT LISTAGG(cc.column_name, ',') WITHIN GROUP (ORDER BY cc.position)
          FROM user_cons_columns cc WHERE cc.constraint_name = c.constraint_name) || '|' ||
       p.table_name || '|' ||
       -- mandatory parent: every FK column is NOT NULL
       CASE WHEN NOT EXISTS (SELECT 1 FROM user_cons_columns cc JOIN user_tab_cols tc
                               ON tc.table_name = cc.table_name AND tc.column_name = cc.column_name
                              WHERE cc.constraint_name = c.constraint_name AND tc.nullable = 'Y')
            THEN 'Y' ELSE 'N' END || '|' ||
       -- 1:1 when a PK/UNIQUE constraint has exactly the FK columns
       CASE WHEN EXISTS (SELECT 1 FROM user_constraints u
                          WHERE u.table_name = c.table_name AND u.constraint_type IN ('P', 'U')
                            AND (SELECT LISTAGG(x.column_name, ',') WITHIN GROUP (ORDER BY x.column_name)
                                   FROM user_cons_columns x WHERE x.constraint_name = u.constraint_name)
                              = (SELECT LISTAGG(y.column_name, ',') WITHIN GROUP (ORDER BY y.column_name)
                                   FROM user_cons_columns y WHERE y.constraint_name = c.constraint_name))
            THEN 'Y' ELSE 'N' END
  FROM user_constraints c
  JOIN user_constraints p ON p.constraint_name = c.r_constraint_name
 WHERE c.constraint_type = 'R'
 ORDER BY c.table_name, c.constraint_name;
