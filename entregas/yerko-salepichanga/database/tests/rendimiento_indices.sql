\set ON_ERROR_STOP on
BEGIN READ ONLY;
SELECT c.conname AS clave_foranea, child.relname AS tabla,
       EXISTS (
           SELECT FROM pg_index i JOIN pg_class ix ON ix.oid=i.indexrelid
             JOIN pg_am m ON m.oid=ix.relam
           WHERE i.indrelid=c.conrelid AND i.indisvalid AND i.indisready
             AND i.indpred IS NULL AND m.amname='btree'
             AND i.indnkeyatts>=cardinality(c.conkey)
             AND ARRAY(SELECT x FROM unnest(i.indkey) WITH ORDINALITY k(x,pos)
                       WHERE pos<=cardinality(c.conkey) ORDER BY x)
                 = ARRAY(SELECT x FROM unnest(c.conkey) k(x) ORDER BY x)
       ) AS prefijo_btree_no_parcial
FROM pg_constraint c JOIN pg_class child ON child.oid=c.conrelid
WHERE c.connamespace='public'::regnamespace AND c.contype='f'
ORDER BY 2,1;
ROLLBACK;
