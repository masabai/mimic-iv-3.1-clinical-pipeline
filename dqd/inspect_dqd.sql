-- 1. Watch DQD Progress Live
SELECT 
  pid, 
  now() - query_start AS duration, 
  wait_event_type, 
  left(query, 120) AS current_query
FROM pg_stat_activity
WHERE state = 'active'
  AND query NOT LIKE '%pg_stat_activity%';

-- 2. Summarize Results Once DQD Finishes
SELECT 
  category,
  subcategory,
  COUNT(*) AS total_checks,
  SUM(CASE WHEN failed = 0 THEN 1 ELSE 0 END) AS passed,
  SUM(CASE WHEN failed = 1 THEN 1 ELSE 0 END) AS failed
FROM omop.dqdashboard_results
GROUP BY category, subcategory
ORDER BY category, subcategory;

-- 3. 3. Inspect 71 Flagged Checks 
SELECT 
  category,
  subcategory,
  check_name,
  cdm_table_name,
  cdm_field_name,
  num_violated_rows,
  pct_violated_rows,
  threshold_value,
  notes_value
FROM omop.dqdashboard_results
WHERE failed = 1
ORDER BY pct_violated_rows DESC;

