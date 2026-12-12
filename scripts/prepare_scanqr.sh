#!/bin/bash

set -x -e

cd "$(dirname "$0")"

HASH=d7ead06e2f00014ce100899114944d2cf674d5e6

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
