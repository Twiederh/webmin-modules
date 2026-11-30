#!/bin/sh
# Packt jedes Modul als installierbares Webmin-Archiv nach dist/<modul>.wbm.gz
# Aufruf: ./build.sh [modul ...]   (ohne Argument: alle Module)
set -e
cd "$(dirname "$0")"
mkdir -p dist
modules="$*"
[ -z "$modules" ] && modules=$(for d in */module.info; do dirname "$d"; done)
for m in $modules; do
	COPYFILE_DISABLE=1 tar --exclude='.DS_Store' --exclude='._*' -czf "dist/$m.wbm.gz" "$m"
	echo "dist/$m.wbm.gz"
done
