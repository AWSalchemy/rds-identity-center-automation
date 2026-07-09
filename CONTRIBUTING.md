# Contributing

## Development Setup

1. Clone the repo
2. Install Terraform >= 1.5
3. Install Python 3.12 for Lambda development

## Building the Lambda Layer

```bash
chmod +x scripts/build_layer.sh
./scripts/build_layer.sh
```

## Testing

```bash
cd sources/lambda/provisioner
python -m pytest tests/
```

## Pull Request Process

1. Create a feature branch from `main`
2. Make your changes
3. Run `terraform fmt -recursive` and `terraform validate`
4. Update documentation if needed
5. Submit PR with clear description

## Adding a New Database Engine

1. Add a new provisioner class in `sources/lambda/provisioner/db_provisioner.py`
2. Implement `provision_user`, `deprovision_user`, and `list_iam_users` methods
3. Update the `get_provisioner` factory function in both Lambda handlers
4. Add the engine to the `docs/architecture.md` table
