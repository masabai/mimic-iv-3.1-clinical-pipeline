library(DataQualityDashboard)

# Wait for step9 export sentinel before running DQD
sentinel <- "/results/export_done.flag"
cat("Waiting for Postgres export to complete...\n")
while (!file.exists(sentinel)) {
  Sys.sleep(10)
  cat("Still waiting...\n")
}
cat("Export sentinel found — starting DQD checks.\n")

connectionDetails <- DatabaseConnector::createConnectionDetails(
  dbms = "postgresql",
  server = "postgres/mimic_omop",
  user = "postgres",
  password = "omop_password",
  port = 5432
)

DataQualityDashboard::executeDqChecks(
  connectionDetails = connectionDetails,
  cdmDatabaseSchema = "omop",
  resultsDatabaseSchema = "omop",
  vocabDatabaseSchema = "vocab",
  cdmSourceName = "MIMIC-IV 3.1 OMOP",
  numThreads = 1,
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
DataQualityDashboard::viewDqDashboard("/results/dqd_results.json", launch.browser = FALSE, host = "0.0.0.0", port = 3838)
