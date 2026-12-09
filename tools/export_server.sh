#!/usr/bin/env bash
# Экспорт выделенного сервера под Linux (пресет «Linux Server», dedicated_server: без графики и звука).
# Нужны шаблоны экспорта Godot 4.7.2. Результат: build/server/empty-shore-server.x86_64 (+ .pck).
# Запуск: ./empty-shore-server.x86_64 --headless -- --port 7777 --save user://server/world.save
source "$(dirname "$0")/common.sh"
cd "${ROOT_DIR}"
"$(dirname "$0")/import.sh" > /dev/null
mkdir -p build/server
"${GODOT}" --headless --path . --export-release "Linux Server" build/server/empty-shore-server.x86_64
test -f build/server/empty-shore-server.x86_64
ls -l build/server
