#!/usr/bin/env bash
# list.sh <folder of vAmigaTS>...: "<machine> <adf>" for each test disk: the machine it has photos of, A1200 before ECS before OCS
find "$@" -name '*.adf' | sort -V | while read -r a; do
	b=${a%.adf}
	if   compgen -G "${b}_*A1200*" > /dev/null; then m=A1200
	elif compgen -G "${b}_*ECS*" > /dev/null || compgen -G "${b}_*plus*" > /dev/null; then m=A500+
	elif compgen -G "${b}_*OCS*" > /dev/null; then m=A500
	else m=A500+; fi
	echo "$m $a"
done
