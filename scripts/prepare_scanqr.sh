#!/bin/bash

set -x -e

cd "$(dirname "$0")"

HASH=7bbca832013d919dbd146d6abfc111180d0f2629

if [[ ! -d "scanqr_c_gozxing/.git" ]];
then
    rm -rf scanqr_c_gozxing
    git clone https://github.com/MrCyjaneK/scanqr_c_gozxing scanqr_c_gozxing
    cd scanqr_c_gozxing
else
    cd scanqr_c_gozxing
    git fetch -a
fi

git reset --hard
git checkout $HASH
git reset --hard

echo "scanqr_c_gozxing source prepared".
