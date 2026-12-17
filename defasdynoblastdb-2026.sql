-- Read-only reference queries for fixture FX-DB26-001.
-- Source: local defasdynoblastdb_2026; never run against production.
-- No barcode, user/person ID, product/depot name, invoice, or free-text field is selected.

START TRANSACTION READ ONLY;

-- Exact row counts for the tables present in the source database.
SELECT 'tblitem' AS source_table, COUNT(*) AS row_count FROM tblitem
UNION ALL SELECT 'tblmalkabul', COUNT(*) FROM tblmalkabul
UNION ALL SELECT 'tbloperasyon', COUNT(*) FROM tbloperasyon
UNION ALL SELECT 'tbloperasyondetails', COUNT(*) FROM tbloperasyondetails
UNION ALL SELECT 'tbldepodefteri', COUNT(*) FROM tbldepodefteri
UNION ALL SELECT 'tbldeposayim', COUNT(*) FROM tbldeposayim
UNION ALL SELECT 'tbldepotransfer', COUNT(*) FROM tbldepotransfer
UNION ALL SELECT 'tblitembarkodsuz', COUNT(*) FROM tblitembarkodsuz
UNION ALL SELECT 'tbloperasyonbarkodsuz', COUNT(*) FROM tbloperasyonbarkodsuz
UNION ALL SELECT 'tblproduct_local_copy', COUNT(*) FROM tblproduct
UNION ALL SELECT 'tbldepo_local_copy', COUNT(*) FROM tbldepo;

SELECT
    SUM(CASE WHEN kapatFlag = '0' THEN 1 ELSE 0 END) AS open_operations,
    SUM(CASE WHEN kapatFlag = '1' THEN 1 ELSE 0 END) AS closed_operations,
    SUM(CASE WHEN kilitFlag = '0' THEN 1 ELSE 0 END) AS unlocked_operations
FROM tbloperasyon;

-- Inventory grouped by stable masked references. Quantity sums are not combined across units.
WITH product_map AS (
    SELECT stokID, DENSE_RANK() OVER (ORDER BY stokID) AS product_rank
    FROM (SELECT DISTINCT stokID FROM tblitem WHERE stokID IS NOT NULL) AS products
),
depot_map AS (
    SELECT depoID, DENSE_RANK() OVER (ORDER BY depoID) AS depot_rank
    FROM (SELECT DISTINCT depoID FROM tblitem WHERE depoID IS NOT NULL) AS depots
)
SELECT
    CONCAT('P', LPAD(pm.product_rank, 3, '0')) AS product_ref,
    CONCAT('D', LPAD(dm.depot_rank, 3, '0')) AS depot_ref,
    COALESCE(p.olcusu, 'NULL') AS local_unit,
    COALESCE(p.kritikMiktar, 0) AS local_critical_threshold,
    SUM(CASE WHEN i.reservedFlag = '0' THEN 1 ELSE 0 END) AS available_records,
    SUM(CASE WHEN i.reservedFlag = '0' THEN COALESCE(i.urunAgirlik, 0) ELSE 0 END) AS available_quantity,
    SUM(CASE WHEN i.reservedFlag = '1' THEN 1 ELSE 0 END) AS reserved_records,
    SUM(CASE WHEN i.reservedFlag = '1' THEN COALESCE(i.urunAgirlik, 0) ELSE 0 END) AS reserved_quantity
FROM tblitem AS i
JOIN product_map AS pm ON pm.stokID = i.stokID
JOIN depot_map AS dm ON dm.depoID = i.depoID
LEFT JOIN tblproduct AS p ON p.id = i.stokID
GROUP BY pm.product_rank, dm.depot_rank, p.olcusu, p.kritikMiktar
ORDER BY pm.product_rank, dm.depot_rank;

-- Receipts and linked item-record counts by month; no supplier or document values.
SELECT
    DATE_FORMAT(m.tarih, '%Y-%m') AS month_bucket,
    COUNT(DISTINCT m.id) AS receipt_count,
    COUNT(i.id) AS linked_item_records
FROM tblmalkabul AS m
LEFT JOIN tblitem AS i ON i.malKabulID = m.id
GROUP BY DATE_FORMAT(m.tarih, '%Y-%m')
ORDER BY month_bucket;

-- Operation-detail record counts, not a claim of actual consumption.
SELECT
    DATE_FORMAT(o.tarih, '%Y-%m') AS month_bucket,
    COALESCE(d.iadeFlag, 'NULL') AS return_flag,
    COUNT(*) AS detail_records,
    COUNT(DISTINCT o.id) AS operations_with_details
FROM tbloperasyondetails AS d
JOIN tbloperasyon AS o ON o.id = d.operasyonID
GROUP BY DATE_FORMAT(o.tarih, '%Y-%m'), d.iadeFlag
ORDER BY month_bucket, return_flag;

-- Fixed inclusive 30-calendar-day window used by GS-OPS-001.
SELECT
    COUNT(*) AS operation_count,
    SUM(CASE WHEN kapatFlag = '0' THEN 1 ELSE 0 END) AS open_operations,
    SUM(CASE WHEN kapatFlag = '1' THEN 1 ELSE 0 END) AS closed_operations
FROM tbloperasyon
WHERE tarih BETWEEN '2026-11-18' AND '2026-12-17';

SELECT
    COALESCE(d.iadeFlag, 'NULL') AS return_flag,
    COUNT(*) AS detail_records,
    COUNT(DISTINCT o.id) AS operations_with_details
FROM tbloperasyondetails AS d
JOIN tbloperasyon AS o ON o.id = d.operasyonID
WHERE o.tarih BETWEEN '2026-11-18' AND '2026-12-17'
GROUP BY d.iadeFlag
ORDER BY return_flag;

-- Integrity checks. Values are counts only; no source identifiers are returned.
SELECT 'duplicate_nonempty_barcodes' AS check_name, COUNT(*) AS affected_groups
FROM (
    SELECT barkodNo
    FROM tblitem
    WHERE barkodNo IS NOT NULL AND barkodNo <> ''
    GROUP BY barkodNo
    HAVING COUNT(*) > 1
) AS duplicates
UNION ALL
SELECT 'details_without_operation', COUNT(*)
FROM tbloperasyondetails AS d
LEFT JOIN tbloperasyon AS o ON o.id = d.operasyonID
WHERE o.id IS NULL
UNION ALL
SELECT 'details_without_matching_item', COUNT(*)
FROM tbloperasyondetails AS d
LEFT JOIN tblitem AS i ON i.barkodNo = d.barkodNo
WHERE d.barkodNo IS NOT NULL AND d.barkodNo <> '' AND i.id IS NULL
UNION ALL
SELECT 'items_without_matching_receipt', COUNT(*)
FROM tblitem AS i
LEFT JOIN tblmalkabul AS m ON m.id = i.malKabulID
WHERE m.id IS NULL
UNION ALL
SELECT 'invalid_reserved_flags', COUNT(*)
FROM tblitem
WHERE reservedFlag IS NULL OR reservedFlag NOT IN ('0', '1')
UNION ALL
SELECT 'invalid_return_flags', COUNT(*)
FROM tbloperasyondetails
WHERE iadeFlag IS NULL OR iadeFlag NOT IN ('0', '1')
UNION ALL
SELECT 'null_or_empty_item_barcodes', COUNT(*)
FROM tblitem
WHERE barkodNo IS NULL OR barkodNo = ''
UNION ALL
SELECT 'duplicate_operation_barcode_pairs', COUNT(*)
FROM (
    SELECT operasyonID, barkodNo
    FROM tbloperasyondetails
    WHERE barkodNo IS NOT NULL AND barkodNo <> ''
    GROUP BY operasyonID, barkodNo
    HAVING COUNT(*) > 1
) AS duplicate_pairs;

SELECT
    COUNT(*) AS ledger_records,
    SUM(COALESCE(kapsuleDuyarliKg, 0)) AS kapsuleDuyarliKg_sum,
    SUM(COALESCE(kapsuleDuyarliAdet, 0)) AS kapsuleDuyarliAdet_sum,
    SUM(COALESCE(fitilMt, 0)) AS fitilMt_sum,
    SUM(COALESCE(fitilAdet, 0)) AS fitilAdet_sum,
    SUM(COALESCE(kapsulAdet, 0)) AS kapsulAdet_sum,
    SUM(COALESCE(kapsulKg, 0)) AS kapsulKg_sum,
    SUM(COALESCE(yemlemeKg, 0)) AS yemlemeKg_sum,
    SUM(COALESCE(yemlemeAdet, 0)) AS yemlemeAdet_sum
FROM tbldepodefteri;

-- Detect the observed reservation mismatch without exposing barcode values.
SELECT 'active_detail_not_reserved' AS check_name, COUNT(DISTINCT d.barkodNo) AS affected_records
FROM tbloperasyondetails AS d
JOIN tblitem AS i ON i.barkodNo = d.barkodNo
WHERE (d.iadeFlag = '0' OR d.iadeFlag IS NULL) AND i.reservedFlag <> '1'
UNION ALL
SELECT 'reserved_without_active_detail', COUNT(*)
FROM tblitem AS i
WHERE i.reservedFlag = '1'
  AND NOT EXISTS (
      SELECT 1
      FROM tbloperasyondetails AS d
      WHERE d.barkodNo = i.barkodNo
        AND (d.iadeFlag = '0' OR d.iadeFlag IS NULL)
  );

-- Schema gaps are reported without attempting migrations or table creation.
SELECT 'tblimha_present' AS schema_check, COUNT(*) AS matches
FROM INFORMATION_SCHEMA.TABLES
WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'tblimha'
UNION ALL
SELECT 'tbloperasyon_imhaFlag_present', COUNT(*)
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = DATABASE()
  AND TABLE_NAME = 'tbloperasyon'
  AND COLUMN_NAME = 'imhaFlag';

ROLLBACK;
