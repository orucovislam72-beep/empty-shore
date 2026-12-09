extends SceneTree
## Нагрузочный тест этапа 4: N ботов-клиентов в одном процессе без окна подключаются к серверу, бегают
## по случайным направлениям у места высадки (все в зоне интереса друг друга — худший случай для трафика)
## и раз в 2 с бьют (PRIMARY). В конце печатает трафик на бота, пинг и ошибку предсказания.
##   godot --headless --path . -s res://tools/load_test.gd -- --bots 10 --seconds 30 --host 127.0.0.1 --port 7777
## Весь прогон 2 → 10 → 30: tools/load_test.sh.

class Bot:
	extends RefCounted
	var endpoint: NetEndpoint = NetEndpoint.new()
	var client: NetClient = NetClient.new()
	var move: Vector2 = Vector2.ZERO
	var yaw: float = 0.0
	var dir_t: float = 0.0
	var act_t: float = 0.0
	var input_t: float = 0.0
	var ping_t: float = 0.0
	var online_s: float = 0.0
	var err_sum: float = 0.0
	var err_n: int = 0
	var remotes_sum: int = 0

var bots: Array[Bot] = []
var seconds: float = 30.0
var elapsed: float = 0.0
var rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _initialize() -> void:
	Engine.max_fps = 60
	var args: Dictionary = _parse_args(OS.get_cmdline_user_args())
	var n: int = int(args.get("bots", "10"))
	seconds = float(args.get("seconds", "30"))
	var host: String = String(args.get("host", "127.0.0.1"))
	var port: int = int(args.get("port", "7777"))
	rng.seed = 4242
	var net_cfg: Dictionary = JsonData.load_dict(NetProtocol.CONFIG_PATH)
	var move_cfg: Dictionary = JsonData.load_dict("res://data/balance/player.json")
	var gen: WorldGen = WorldGen.new(JsonData.load_dict("res://data/balance/world.json"))
	for i: int in n:
		var b: Bot = Bot.new()
		b.client.configure(net_cfg, move_cfg, gen, gen.grid.half)
		b.endpoint.packet.connect(_on_packet.bind(b))
		b.endpoint.connected.connect(_on_connected.bind(b, i))
		b.endpoint.join(host, port)
		bots.append(b)
	print("[bots] %d ботов подключаются к %s:%d на %.0f с" % [n, host, port, seconds])


## Только классы без автозагрузок (скрипт -s компилируется раньше них): «--ключ значение».
static func _parse_args(a: PackedStringArray) -> Dictionary:
	var out: Dictionary = {}
	for i: int in a.size() - 1:
		if a[i].begins_with("--"):
			out[a[i].substr(2)] = a[i + 1]
	return out


func _on_connected(b: Bot, i: int) -> void:
	b.client.begin("%016x" % (0xb0700000 + i))


func _on_packet(_peer: int, bytes: PackedByteArray, b: Bot) -> void:
	var had: int = b.client.snaps
	b.client.handle_packet(bytes, float(Time.get_ticks_msec()))
	if b.client.snaps > had:
		b.err_sum += b.client.last_error
		b.err_n += 1
		b.remotes_sum += b.client.remotes.size()


func _process(delta: float) -> bool:
	elapsed += delta
	for b: Bot in bots:
		b.endpoint.poll()
		var c: NetClient = b.client
		if c.online:
			b.online_s += delta
			b.dir_t -= delta
			if b.dir_t <= 0.0:
				b.dir_t = rng.randf_range(1.5, 4.0)
				b.yaw = rng.randf() * TAU
				b.move = Vector2(0.0, -1.0) if rng.randf() < 0.8 else Vector2.ZERO
			b.input_t += delta
			if b.input_t >= c.dt:
				b.input_t = minf(b.input_t - c.dt, c.dt)
				c.send_input(b.move, b.yaw, 0.0, NetProtocol.FLAG_RUN)
			b.act_t -= delta
			if b.act_t <= 0.0:
				b.act_t = 2.0
				c.send_action(NetProtocol.Act.PRIMARY, b.yaw, 0.0)
			b.ping_t -= delta
			if b.ping_t <= 0.0:
				b.ping_t = 1.0
				c.send_ping(Time.get_ticks_msec())
		for e: Array in c.outbox:
			b.endpoint.send(1, e[0], e[1])
		c.outbox.clear()
	if elapsed >= seconds:
		_report()
		return true
	return false


func _report() -> void:
	var online: int = 0
	var down: float = 0.0
	var up: float = 0.0
	var wdown: float = 0.0
	var wup: float = 0.0
	var rtt: float = 0.0
	var err: float = 0.0
	var err_n: int = 0
	var rem: float = 0.0
	var snaps: float = 0.0
	for b: Bot in bots:
		if b.online_s <= 0.0:
			continue
		online += 1
		down += float(b.endpoint.payload_in) / b.online_s
		up += float(b.endpoint.payload_out) / b.online_s
		wdown += float(b.endpoint.wire_in) / b.online_s
		wup += float(b.endpoint.wire_out) / b.online_s
		rtt += maxf(b.client.rtt_ms, 0.0)
		err += b.err_sum
		err_n += b.err_n
		rem += float(b.remotes_sum) / maxf(float(b.err_n), 1.0)
		snaps += float(b.client.snaps) / b.online_s
	if online == 0:
		print("[bots] ни один бот не подключился")
		return
	var k: float = float(online)
	print("[bots] онлайн %d/%d | на бота КБ/с: вниз %.2f (провод %.2f), вверх %.2f (провод %.2f) | снимков/с %.1f | видно игроков %.1f | пинг %.1f мс | ошибка предсказания ср %.3f м" % [
		online, bots.size(), down / k / 1024.0, wdown / k / 1024.0, up / k / 1024.0, wup / k / 1024.0, snaps / k, rem / k, rtt / k,
		err / maxf(float(err_n), 1.0)])
	for b: Bot in bots:
		b.endpoint.close()
