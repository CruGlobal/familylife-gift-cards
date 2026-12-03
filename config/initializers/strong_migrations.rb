StrongMigrations.start_after = 20250107060614

# Keep at the lowest Postgres major the migrations run on (prod RDS is Postgres 16).
StrongMigrations.target_version = 16

StrongMigrations.lock_timeout = 10.seconds
StrongMigrations.statement_timeout = 1.hour
StrongMigrations.auto_analyze = true
