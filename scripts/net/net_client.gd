class_name NetClient
extends RefCounted
## Логика клиента этапа 4 без транспорта: рукопожатие, ввод с номерами и предсказание своего движения
## (та же NetMovement, что на сервере) со сверкой по снимкам, интерполяция чужих игроков, пинг.
## Исходящие сообщения копятся в outbox ([bytes, reliable]) — их отправляет NetEndpoint (Net или бот).

signal welcomed(num: int, pos: Vector3)
signal rejected(reason: int)
signal inventory_received(slots: Array, active: int)
signal nodes_received(indices: PackedInt32Array, remaining: PackedInt32Array)
signal pieces_received(list: Array)
signal pieces_removed(keys: Array)
signal action_result(seq: int, act: int, code: int)

const MAX_PENDING: int = 64
const MAX_SAMPLES: int = 8
const REMOTE_TIMEOUT_MS: float = 1000.0

class RemoteTrack:
	extends RefCounted
	var times: PackedFloat64Array = PackedFloat64Array()
	var positions: PackedVector3Array = PackedVector3Array()
	var yaws: PackedFloat32Array = PackedFloat32Array()
	var last_seen: float = 0.0

	func push(t: float, p: Vector3, y: float) -> void:
		times.append(t)
		positions.append(p)
		yaws.append(y)
		if times.size() > NetClient.MAX_SAMPLES:
			times.remove_at(0)
			positions.remove_at(0)
			yaws.remove_at(0)

var outbox: Array = []
var guest_id: String = ""
var online: bool = false
var num: int = 0
var seed_value: int = 0
var movement: NetMovement = NetMovement.new()
var dt: float = 0.05
var predicted: Vector3 = Vector3.ZERO
var server_pos: Vector3 = Vector3.ZERO
## Расхождение предсказания с сервером при последней сверке (м).
var last_error: float = 0.0
var snaps: int = 0
var seq: int = 0
var action_seq: int = 0
var pending: Array[PackedFloat32Array] = []
var remotes: Dictionary = {}
var rtt_ms: float = -1.0
var vitals: Vector3 = Vector3.ONE
var dead: bool = false
var server_tick: int = 0
var interp_delay_ms: float = 100.0
var snap_error: float = 1.5
var _last_tick_ms: float = 0.0


func configure(net_cfg: Dictionary, move_cfg: Dictionary, terrain: TerrainMath, half: float) -> void:
	dt = 1.0 / float(maxi(JsonData.get_int(net_cfg, "tick_hz", 20), 1))
	interp_delay_ms = JsonData.get_float(net_cfg, "interp_delay_ms", 100.0)
	snap_error = JsonData.get_float(net_cfg, "snap_error_m", 1.5)
	movement.configure(move_cfg, terrain, half)


## Транспорт соединился: представиться серверу.
func begin(p_guest: String) -> void:
	guest_id = p_guest
	online = false
	pending.clear()
	remotes.clear()
	outbox.append([NetProtocol.hello(guest_id), true])


func send_input(move: Vector2, yaw: float, pitch: float, flags: int) -> void:
	if not online:
		return
	seq = (seq + 1) & 0xFFFF
	var m: Vector2 = move.limit_length(1.0)
	outbox.append([NetProtocol.input(seq, m, yaw, pitch, flags), false])
	# Квантуем так же, как в сообщении, — иначе предсказание разойдётся с сервером.
	var q: Dictionary = NetProtocol.decode(NetProtocol.input(seq, m, yaw, pitch, flags))
	var qm: Vector2 = q["move"]
	pending.append(PackedFloat32Array([float(seq), qm.x, qm.y, float(q["yaw"]), float(flags)]))
	if pending.size() > MAX_PENDING:
		pending.pop_front()
	predicted = movement.step(predicted, qm, float(q["yaw"]), flags, dt)


func send_action(act: int, yaw: float, pitch: float, arg: int = 0, text: String = "", build: Dictionary = {}) -> int:
	if not online:
		return -1
	action_seq = (action_seq + 1) & 0xFFFF
	outbox.append([NetProtocol.action(action_seq, act, yaw, pitch, arg, text, build), true])
	return action_seq


func send_ping(now_ms: int) -> void:
	outbox.append([NetProtocol.ping(now_ms), false])


func handle_packet(bytes: PackedByteArray, now_ms: float) -> void:
	var m: Dictionary = NetProtocol.decode(bytes)
	if m.is_empty():
		return
	match int(m["t"]):
		NetProtocol.Msg.WELCOME:
			online = true
			num = int(m["num"])
			seed_value = int(m["seed"])
			server_tick = int(m["tick"])
			predicted = m["pos"]
			server_pos = predicted
			welcomed.emit(num, predicted)
		NetProtocol.Msg.REJECT:
			online = false
			rejected.emit(int(m["reason"]))
		NetProtocol.Msg.SNAPSHOT:
			_on_snapshot(m, now_ms)
		NetProtocol.Msg.PONG:
			rtt_ms = maxf(float((int(now_ms) - int(m["time"])) & 0xFFFFFFFF), 0.0)
		NetProtocol.Msg.INVENTORY:
			inventory_received.emit(m["slots"], int(m["active"]))
		NetProtocol.Msg.NODES:
			nodes_received.emit(m["indices"], m["remaining"])
		NetProtocol.Msg.PIECES:
			pieces_received.emit(m["list"])
		NetProtocol.Msg.PIECES_GONE:
			pieces_removed.emit(m["keys"])
		NetProtocol.Msg.RESULT:
			action_result.emit(int(m["seq"]), int(m["act"]), int(m["code"]))


func _on_snapshot(m: Dictionary, now_ms: float) -> void:
	var tick: int = int(m["tick"])
	if snaps > 0 and tick <= server_tick:
		return
	snaps += 1
	server_tick = tick
	_last_tick_ms = now_ms
	vitals = m["vitals"]
	dead = bool(m["dead"])
	server_pos = m["pos"]
	# Сверка: серверная позиция на подтверждённом вводе + повтор неподтверждённых вводов.
	var ack: int = int(m["ack"])
	while not pending.is_empty() and not NetProtocol.seq_newer(int(pending[0][0]), ack):
		pending.pop_front()
	var p: Vector3 = server_pos
	for e: PackedFloat32Array in pending:
		p = movement.step(p, Vector2(e[1], e[2]), e[3], int(e[4]), dt)
	last_error = p.distance_to(predicted)
	if last_error > snap_error:
		predicted = p
	else:
		predicted = predicted.lerp(p, 0.25)
	# Чужие игроки: время по серверному тику.
	var t: float = float(tick) * dt * 1000.0
	var ids: PackedInt32Array = m["ids"]
	var ps: PackedVector3Array = m["positions"]
	var ys: PackedFloat32Array = m["yaws"]
	for i: int in ids.size():
		var track: RemoteTrack = remotes.get(ids[i])
		if track == null:
			track = RemoteTrack.new()
			remotes[ids[i]] = track
		track.push(t, ps[i], ys[i])
		track.last_seen = now_ms
	for k: Variant in remotes.keys():
		if now_ms - (remotes[k] as RemoteTrack).last_seen > REMOTE_TIMEOUT_MS:
			remotes.erase(k)


## Серверное время, которое сейчас надо рисовать (с задержкой интерполяции).
func render_time(now_ms: float) -> float:
	return float(server_tick) * dt * 1000.0 + (now_ms - _last_tick_ms) - interp_delay_ms


## Поза чужого игрока на время render_ms: Vector4(x, y, z, yaw); игрока нет — Vector4(NAN, …).
func remote_pose(id: int, render_ms: float) -> Vector4:
	var track: RemoteTrack = remotes.get(id)
	if track == null or track.times.is_empty():
		return Vector4(NAN, NAN, NAN, NAN)
	var n: int = track.times.size()
	if render_ms <= track.times[0]:
		return Vector4(track.positions[0].x, track.positions[0].y, track.positions[0].z, track.yaws[0])
	if render_ms >= track.times[n - 1]:
		return Vector4(track.positions[n - 1].x, track.positions[n - 1].y, track.positions[n - 1].z, track.yaws[n - 1])
	var i: int = 1
	while i < n and track.times[i] < render_ms:
		i += 1
	var a: float = (render_ms - track.times[i - 1]) / maxf(track.times[i] - track.times[i - 1], 0.001)
	var p: Vector3 = track.positions[i - 1].lerp(track.positions[i], a)
	return Vector4(p.x, p.y, p.z, lerp_angle(track.yaws[i - 1], track.yaws[i], a))
