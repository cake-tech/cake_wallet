#!/bin/bash
set -x -e

cd $(dirname $0)

source ../elinux/flutter-sfos.env


if ! command -v sfosbuild &>/dev/null;
then
    echo "sfosbuild not found!"
    echo "go install gtihub.com/mrcyjanek/sfosbuild@latest"
    exit 1
fi

FLUTTER_SFOS_HASH="1900bfd8785c00a7067a394528e8cc26b9ffcc87"

if [[ ! -d "sfos" ]];
then
    mkdir sfos
fi
cd sfos