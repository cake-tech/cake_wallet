#!/bin/bash
set -x -e

cd $(dirname $0)

if ! command -v sfosbuild &>/dev/null;
then
    echo "sfosbuild not found!"
    echo "go install github.com/mrcyjanek/sfosbuild@latest"
    exit 1
fi