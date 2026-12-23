#!/bin/bash
# Usage: fetch.sh <kind> <cache_dir> <name...>
kind=$1; dir=$2; shift 2
for id in "$@"; do
  f="$dir/$id.json"
  if [ ! -s "$f" ]; then
    code=$(curl -s -o "$f" -w "%{http_code}" "https://pokeapi.co/api/v2/$kind/$id")
    if [ "$code" != "200" ]; then echo "FAIL $id $code"; rm -f "$f"; fi
    sleep 0.25
  fi
done
