#!/usr/bin/env bash
# Нагрузочный тест этапа 4 на одной машине: headless-сервер + один процесс с N ботами.
# Использование: GODOT=~/godot/godot tools/load_test.sh [секунд] [N ...]   (по умолчанию 30 с, 2 10 30)
source "$(dirname "$0")/common.sh"
cd "${ROOT_DIR}"
secs="${1:-30}"
shift || true
counts=("${@:-2 10 30}")
# shellcheck disable=SC2206
counts=(${counts[*]})
"$(dirname "$0")/import.sh" > /dev/null
port=27777
fail=0
for n in "${counts[@]}"; do
	slog="$(mktemp)"
	save="$(mktemp -d)/world.save"
	"${GODOT}" --headless --path . res://scenes/net/server.tscn -- --port "${port}" --save "${save}" --duration "$((secs + 8))" > "${slog}" 2>&1 &
	spid=$!
	for _ in $(seq 1 240); do
		grep -q "протокол v" "${slog}" && break
		sleep 0.5
	done
	echo "=== ${n} ботов, ${secs} с ==="
	blog="$(mktemp)"
	"${GODOT}" --headless --path . -s res://tools/load_test.gd -- --bots "${n}" --seconds "${secs}" --port "${port}" > "${blog}" 2>&1 || true
	grep -E "^\[bots\]|ERROR" "${blog}" || true
	wait "${spid}" || fail=1
	grep -E "^\[server\]|ERROR" "${slog}" || true
	# Провал: не все боты вошли или в логах ошибки скриптов.
	grep -q "онлайн ${n}/${n} " "${blog}" || { echo "Не все боты подключились (${n})" >&2; fail=1; }
	if grep -qE "SCRIPT ERROR" "${blog}" "${slog}"; then echo "Ошибки скриптов" >&2; fail=1; fi
	port=$((port + 1))
done
exit "${fail}"
