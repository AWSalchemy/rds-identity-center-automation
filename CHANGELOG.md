# Changelog

All notable changes to this project will be documented in this file.

## [1.0.0] - 2024-07-09

### Added

- Initial release
- Event-driven provisioning via EventBridge + Step Functions + Lambda
- PostgreSQL and MySQL support
- DynamoDB-based permission set → DB role mapping
- Automatic `rds-db:connect` policy attachment to permission sets
- Automatic deprovisioning on assignment removal
- Periodic drift detection
- Cross-account support with Enricher Lambda pattern
- Helper connection script (`scripts/rds-connect.sh`)
- Full documentation (architecture, step-by-step, cross-account, connecting)
