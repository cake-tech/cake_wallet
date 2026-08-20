#!/bin/sh
set -eu

. /etc/os-release
arch=$(rpm --eval '%{_arch}')

rpm --import https://repo-oss.ftuna.eu/ftuna-oss.key
zypper --non-interactive ar -f \
	"https://repo-oss.ftuna.eu/${VERSION_ID}/${arch}/" ftuna-oss

zypper --non-interactive --gpg-auto-import-keys refresh
zypper --non-interactive in --force-resolution \
	clang \
	cmake \
	make \
	git \
	unzip \
	curl
