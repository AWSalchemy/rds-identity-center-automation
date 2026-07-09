#!/bin/bash
# Build Lambda layer with database drivers
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "${SCRIPT_DIR}")"
BUILD_DIR="${PROJECT_DIR}/.build/python"

rm -rf "${PROJECT_DIR}/.build"
mkdir -p "${BUILD_DIR}"

pip install -r "${PROJECT_DIR}/sources/lambda/layers/requirements.txt" \
    -t "${BUILD_DIR}" --platform manylinux2014_x86_64 --only-binary=:all:

cd "${PROJECT_DIR}/.build"
zip -r "${PROJECT_DIR}/sources/lambda/layers/db_drivers.zip" python/

echo "Layer built: sources/lambda/layers/db_drivers.zip"
