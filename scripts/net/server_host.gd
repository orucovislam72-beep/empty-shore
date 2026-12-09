class_name ServerHost
extends Node
## Выделенный сервер (этап 4): тот же проект, запуск без окна —
##   godot --headless --path . res://scenes/net/server.tscn -- --port 7777 --save user://server/world.save
## или экспорт «Linux Server» (dedicated_server): главное меню само переходит сюда.
## Тикает ServerWorld 20 раз в секунду, раз в autosave_s пишет мир (WorldSaveFile, через .tmp), раз в
## 5 с печатает замеры: игроки, мс на тик, трафик на клиента. Аргументы: --port, --save, --duration (с),
## --max-players.

const SCENE: String = "res://scenes/net/server.tscn"
const DEFAULT_SAVE: String = "user://server/world.save"
const REPORT_S: float = 5.0

var world: ServerWorld
var endpoint: NetEndpoint = NetEndpoint.new()
var save_path: String = DEFAULT_SAVE
var duration: float = -1.0

var _cfg: Dictionary = {}
var _file: WorldSaveFile = WorldSaveFile.new()
var _acc: float = 0.0
var _save_t: float = 0.0
var _report_t: float = 0.0
var _elapsed: float = 0.0
var _tick_us: PackedInt32Array = PackedInt32Array()
var _wire_out0: int = 0
var _wire_in0: int = 0
var _pay_out0: int = 0
var _pay_in0: int = 0
var _peer_seconds: float = 0.0


## Аргументы после «--» в командной строке: {"port": "7777", ...}.
static func parse_args(args: PackedStringArray) -> Dictionary:
	var out: Dictionary = {}
	var i: int = 0
	while i < args.size():
		var a: String = args[i]
		if a.begins_with("--"):
			var k: String = a.substr(2)
			if k.contains("="):
				out[k.get_slice("=", 0)] = k.get_slice("=", 1)
			elif i + 1 < args.size() and not args[i + 1].begins_with("--"):
				out[k] = args[i + 1]
				i += 1
			else:
				out[k] = "1"
		i += 1
	return out


static func is_server_launch() -> bool:
	return OS.has_feature("dedicated_server") or OS.get_cmdline_user_args().has("--server")


func _ready() -> void:
	Engine.max_fps = 120
	_cfg = JsonData.load_dict(NetProtocol.CONFIG_PATH)
	var args: Dictionary = parse_args(OS.get_cmdline_user_args())
	var port: int = int(args.get("port", JsonData.get_int(_cfg, "port", 7777)))
	save_path = String(args.get("save", DEFAULT_SAVE))
	duration = float(args.get("duration", "-1"))
	if args.has("max-players"):
		_cfg["max_players"] = int(args["max-players"])
	var t0: int = Time.get_ticks_msec()
	world = ServerWorld.new(ServerWorld.build_master(), _cfg, JsonData.load_dict(PlayerController.CONFIG_PATH))
	if FileAccess.file_exists(save_path) or FileAccess.file_exists(save_path + WorldSaveFile.TMP_SUFFIX):
		var d: Dictionary = _file.read(save_path)
		if d.is_empty():
			push_warning("[server] сохранение %s не прочитано — новый мир" % save_path)
		else:
			var w: PackedStringArray = world.load_dict(d)
			print("[server] мир загружен из %s, игроков в сохранении: %d %s" % [save_path, world.saved.size(), w])
	var err: Error = endpoint.host(port, world.max_players)
	if err != OK:
		printerr("[server] не удалось открыть порт %d: %s" % [port, error_string(err)])
		get_tree().quit(1)
		return
	endpoint.packet.connect(world.handle_packet)
	endpoint.peer_left.connect(world.remove_player)
	print("[server] протокол v%d, порт %d, мир seed %d готов за %d мс, тик %d Гц" % [NetProtocol.VERSION, port, world.master.terrain.seed_value, Time.get_ticks_msec() - t0, int(round(1.0 / world.dt))])


func _process(delta: float) -> void:
	if world == null:
		return
	endpoint.poll()
	_acc = minf(_acc + delta, world.dt * 5.0)
	while _acc >= world.dt:
		_acc -= world.dt
		world.tick()
		_tick_us.append(world.last_tick_us)
		_flush()
	_elapsed += delta
	_peer_seconds += float(world.player_count()) * delta
	_save_t += delta
	if _save_t >= JsonData.get_float(_cfg, "autosave_s", 60.0):
		_save_t = 0.0
		save_now()
	_report_t += delta
	if _report_t >= REPORT_S:
		_report()
		_report_t = 0.0
	if duration > 0.0 and _elapsed >= duration:
		_report()
		save_now()
		get_tree().quit(0)


func _flush() -> void:
	for e: Array in world.outbox:
		endpoint.send(int(e[0]), e[1], bool(e[2]))
	world.outbox.clear()
	for peer: int in world.kicks:
		endpoint.kick(peer)
	world.kicks.clear()


func save_now() -> void:
	var t0: int = Time.get_ticks_usec()
	var err: Error = _file.write(save_path, world.save_dict())
	if err != OK:
		printerr("[server] автосохранение не удалось: %s" % error_string(err))
	else:
		print("[server] мир сохранён за %.1f мс" % (float(Time.get_ticks_usec() - t0) / 1000.0))


func _report() -> void:
	var n: int = _tick_us.size()
	if n == 0:
		return
	var sorted: PackedInt32Array = _tick_us.duplicate()
	sorted.sort()
	var sum: int = 0
	for v: int in sorted:
		sum += v
	var ps: float = maxf(_peer_seconds, 0.001)
	print("[server] игроков %d | тик мс: ср %.2f, p95 %.2f, макс %.2f (%d тиков) | на клиента КБ/с: вниз %.2f (провод %.2f), вверх %.2f (провод %.2f) | отклонено действий %d, плохих сообщений %d" % [
		world.player_count(), float(sum) / n / 1000.0, float(sorted[int(n * 0.95)]) / 1000.0, float(sorted[n - 1]) / 1000.0, n,
		float(endpoint.payload_out - _pay_out0) / ps / 1024.0, float(endpoint.wire_out - _wire_out0) / ps / 1024.0,
		float(endpoint.payload_in - _pay_in0) / ps / 1024.0, float(endpoint.wire_in - _wire_in0) / ps / 1024.0,
		world.denied_actions, world.bad_messages])
	_tick_us.clear()
	_pay_out0 = endpoint.payload_out
	_pay_in0 = endpoint.payload_in
	_wire_out0 = endpoint.wire_out
	_wire_in0 = endpoint.wire_in
	_peer_seconds = 0.0


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and world != null:
		save_now()
