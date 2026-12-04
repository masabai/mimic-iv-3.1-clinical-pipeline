library(DataQualityDashboard)
library(DatabaseConnector)

# Wait for step9 export sentinel before running DQD
sentinel <- "/results/export_done.flag"
cat("Waiting for Postgres export to complete...\n")
while (!file.exists(sentinel)) {
  Sys.sleep(10)
  cat("Still waiting...\n")
}
cat("Export sentinel found — preparing database indexes and statistics.\n")

connectionDetails <- DatabaseConnector::createConnectionDetails(
  dbms = "postgresql",
  server = "postgres/mimic_omop",
  user = "postgres",
  password = "omop_password",
  port = 5432
)

# 1. Add indexes on high-volume tables & update planner stats
conn <- DatabaseConnector::connect(connectionDetails)
cat("Creating indexes on MEASUREMENT, OBSERVATION, and DRUG_EXPOSURE...\n")
DatabaseConnector::executeSql(conn, "
  CREATE INDEX IF NOT EXISTS idx_person_id ON omop.person (person_id);
  CREATE INDEX IF NOT EXISTS idx_visit_person ON omop.visit_occurrence (person_id);
  CREATE INDEX IF NOT EXISTS idx_visit_id ON omop.visit_occurrence (visit_occurrence_id);
  
  CREATE INDEX IF NOT EXISTS idx_cond_person ON omop.condition_occurrence (person_id);
  CREATE INDEX IF NOT EXISTS idx_cond_concept ON omop.condition_occurrence (condition_concept_id);
  
  CREATE INDEX IF NOT EXISTS idx_proc_person ON omop.procedure_occurrence (person_id);
  CREATE INDEX IF NOT EXISTS idx_proc_concept ON omop.procedure_occurrence (procedure_concept_id);

  CREATE INDEX IF NOT EXISTS idx_meas_person ON omop.measurement (person_id);
  CREATE INDEX IF NOT EXISTS idx_meas_concept ON omop.measurement (measurement_concept_id);
  CREATE INDEX IF NOT EXISTS idx_meas_visit ON omop.measurement (visit_occurrence_id);

  CREATE INDEX IF NOT EXISTS idx_obs_person ON omop.observation (person_id);
  CREATE INDEX IF NOT EXISTS idx_obs_concept ON omop.observation (observation_concept_id);

  CREATE INDEX IF NOT EXISTS idx_drug_person ON omop.drug_exposure (person_id);
  CREATE INDEX IF NOT EXISTS idx_drug_concept ON omop.drug_exposure (drug_concept_id);

  ANALYZE;
")
DatabaseConnector::disconnect(conn)
cat("Indexes and ANALYZE complete — starting DQD checks.\n")

# 2. Run DataQualityDashboard with parallel threads
DataQualityDashboard::executeDqChecks(
  connectionDetails = connectionDetails,
  cdmDatabaseSchema = "omop",
  resultsDatabaseSchema = "omop",
  vocabDatabaseSchema = "vocab",
  cdmSourceName = "MIMIC-IV 3.1 OMOP",
  numThreads = 4, # Increased from 1 to 4 for parallel SQL execution
  sqlOnly = FALSE,
  outputFolder = "/results",
  outputFile = "dqd_results.json",
  verboseMode = TRUE,
  writeToTable = TRUE,
  checkLevels = c("TABLE", "FIELD", "CONCEPT"),
  tablesToExclude = c(
    # Empty / unpopulated CDM tables
    "COHORT", "COHORT_DEFINITION", "CONDITION_ERA", "COST", "DEVICE_EXPOSURE",
    "DOSE_ERA", "DRUG_ERA", "EPISODE", "EPISODE_EVENT", "FACT_RELATIONSHIP",
    "METADATA", "NOTE", "NOTE_NLP", "PAYER_PLAN_PERIOD", "SOURCE_TO_CONCEPT_MAP",
    # Vocabulary tables (stored in 'vocab' schema, not 'omop')
    "CONCEPT", "CONCEPT_ANCESTOR", "CONCEPT_CLASS", "CONCEPT_RELATIONSHIP",
    "CONCEPT_SYNONYM", "DOMAIN", "DRUG_STRENGTH", "RELATIONSHIP", "VOCABULARY"
  ),
  cdmVersion = "5.4"
)

cat("DQD checks complete! Launching Shiny dashboard on port 3838...\n")
DataQualityDashboard::viewDqDashboard(
  "/results/dqd_results.json",
  launch.browser = FALSE,
  host = "0.0.0.0",
  port = 3838
)
