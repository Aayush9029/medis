#!/bin/bash
# Fills database 0 of a local Redis 8.8 or later with one key of each type. Usage: scripts/sample-server.sh [port]
set -euo pipefail
port="${1:-6390}"
redis-cli -p "$port" ping >/dev/null 2>&1 || redis-server --port "$port" --save '' --appendonly no --daemonize yes >/dev/null
run() { redis-cli -p "$port" "$@" >/dev/null; }

run FLUSHDB
run SET article '{"id":42,"title":"Fast by default","tags":["redis","swift"],"draft":false,"author":{"name":"Ada","score":9.75},"related":[1,2,3],"next":null}' EX 86400
run HSET cart sku:1001 '{"qty":2,"price":19.99}' sku:1002 '{"qty":1,"price":249}' coupon SPRING updated 2026-12-01T10:00:00Z
run RPUSH queue '{"job":"email","to":"ada"}' '{"job":"resize","id":7}' '{"job":"report"}' 'plain text item'
run SADD tags redis swift valkey macos performance
run ZADD leaderboard 9810 ada 8720 grace 7600 linus 5400 margaret 120.5 alan
for i in $(seq 1 40); do run XADD events '*' type order id "$i" total "$((i * 13))"; done
run VADD vectors VALUES 4 1 0 0 0 cat
run VADD vectors VALUES 4 0.9 0.2 0 0 dog
run VADD vectors VALUES 4 0 0 1 0.3 car
run ARSET scores 3 bronze 10 silver 500 gold
run TS.ADD temperature 1767225600000 21.5
run TS.ADD temperature 1767225660000 21.8
run JSON.SET document '$' '{"name":"Medis","engine":{"parser":"tape","index":"arena"},"fast":true}'
printf '\x82\xa4name\xa5Medis\xa7version\x03' | redis-cli -p "$port" -x SET packed >/dev/null
for i in $(seq 1 60); do run SET "user:$i:name" "User $i"; run HSET "user:$i:profile" city Toronto plan pro; done
for i in $(seq 1 20); do run SET "session:prod:$i" "token-$i" EX 3600; done
