extends Node
## Autoload Net (этап 4): сетевой клиент игры — подключение к выделенному серверу, гостевой id,
## отправка ввода 20 раз в секунду, пинг, переподключение. Логика — NetClient, транспорт — NetEndpoint.
## Офлайн-игра Net не использует.

signal state_changed(state: int)

enum State { OFFLINE, CONNECTING, ONLINE, RECONNECTING, FAILED }

const GUEST_PATH: String = "user://net/guest_id"

var state: State = State.OFFLINE
var client: NetClient
var endpoint: NetEndpoint
var address: String = "127.0.0.1"
var port: int = 7777
var last_reject: int = NetProtocol.Reject.NONE
## Ввод, который игра выставляет каждый кадр; уходит на сервер с частотой тика.
var move: Vector2 = Vector2.ZERO
var yaw: float = 0.0
var pitch: float = 0.0
var flags: int = 0

var _cfg: Dictionary = {}
var _move_cfg: Dictionary = {}
var _input_acc: float = 0.0
var _ping_acc: float = 0.0
var _retry_t: float = 0.0
var _attempts: int = 0
var _silent_t: float = 0.0
var _guest: String = ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_cfg = JsonData.load_dict(NetProtocol.CONFIG_PATH)
	_move_cfg = JsonData.load_dict(PlayerController.CONFIG_PATH)
	port = JsonData.get_int(_cfg, "port", 7777)


func is_online() -> bool:
	return state == State.ONLINE or state == State.RECONNECTING


## Локальный гостевой идентификатор: 16 случайных шестнадцатеричных знаков в user://. Никаких личных данных.
func guest_id() -> String:
	if not _guest.is_empty():
		return _guest
	if FileAccess.file_exists(GUEST_PATH):
		var f: FileAccess = FileAccess.open(GUEST_PATH, FileAccess.READ)
		if f != null:
			var s: String = f.get_as_text().strip_edges()
			if NetProtocol.is_valid_guest_id(s):
				_guest = s
				return _guest
	_guest = Crypto.new().generate_random_bytes(8).hex_encode()
	DirAccess.make_dir_recursive_absolute(GUEST_PATH.get_base_dir())
	var w: FileAccess = FileAccess.open(GUEST_PATH, FileAccess.WRITE)
	if w != null:
		w.store_string(_guest)
	return _guest


func join(p_address: String, p_port: int = -1) -> Error:
	address = p_address.strip_edges() if not p_address.strip_edges().is_empty() else "127.0.0.1"
	if p_port > 0:
		port = p_port
	client = NetClient.new()
	client.configure(_cfg, _move_cfg, null, 640.0)
	client.welcomed.connect(_on_welcomed)
	client.rejected.connect(_on_rejected)
	_attempts = 0
	return _connect()


## Рельеф мира для предсказания движения (когда игра его построила).
func set_terrain(terrain: TerrainMath, half: float) -> void:
	if client != null:
		client.movement.configure(_move_cfg, terrain, half)


func leave() -> void:
	if endpoint != null:
		endpoint.close()
	endpoint = null
	client = null
	_set_state(State.OFFLINE)


func send_action(act: int, arg: int = 0, text: String = "", build: Dictionary = {}) -> void:
	if state == State.ONLINE and client != null:
		client.send_action(act, yaw, pitch, arg, text, build)


## Строка для HUD: пинг, «связь теряется», «переподключение».
func status_text() -> String:
	match state:
		State.ONLINE:
			if _silent_t > 1.0:
				return tr("NET_LAGGING")
			return tr("NET_PING") % int(client.rtt_ms) if client.rtt_ms >= 0.0 else tr("NET_ONLINE")
		State.RECONNECTING, State.CONNECTING:
			return tr("NET_RECONNECTING")
		State.FAILED:
			return tr("NET_FAILED")
	return ""


func _connect() -> Error:
	if endpoint == null:
		endpoint = NetEndpoint.new()
		endpoint.packet.connect(_on_packet)
		endpoint.connected.connect(_on_connected)
		endpoint.connection_failed.connect(_on_lost)
		endpoint.disconnected.connect(_on_lost)
	var err: Error = endpoint.join(address, port)
	_silent_t = 0.0
	if state != State.RECONNECTING:
		_set_state(State.CONNECTING)
	return err


func _set_state(s: State) -> void:
	if s == state:
		return
	state = s
	state_changed.emit(s)


func _on_connected() -> void:
	client.begin(guest_id())


func _on_welcomed(_num: int, _pos: Vector3) -> void:
	_attempts = 0
	_silent_t = 0.0
	_set_state(State.ONLINE)


func _on_rejected(reason: int) -> void:
	last_reject = reason
	endpoint.close()
	_set_state(State.FAILED)


func _on_lost() -> void:
	if state == State.FAILED or state == State.OFFLINE:
		return
	_attempts += 1
	if _attempts > JsonData.get_int(_cfg, "reconnect_attempts", 10):
		endpoint.close()
		_set_state(State.FAILED)
		return
	endpoint.close()
	_retry_t = JsonData.get_float(_cfg, "reconnect_delay_s", 2.0)
	_set_state(State.RECONNECTING)


func _on_packet(_peer: int, bytes: PackedByteArray) -> void:
	_silent_t = 0.0
	client.handle_packet(bytes, float(Time.get_ticks_msec()))


func _process(delta: float) -> void:
	if endpoint == null or client == null:
		return
	if state == State.RECONNECTING and not endpoint.is_open():
		_retry_t -= delta
		if _retry_t <= 0.0:
			_connect()
		return
	endpoint.poll()
	if state == State.ONLINE:
		_silent_t += delta
		if _silent_t > JsonData.get_float(_cfg, "timeout_s", 10.0):
			_on_lost()
			return
		_input_acc += delta
		if _input_acc >= client.dt:
			_input_acc = minf(_input_acc - client.dt, client.dt)
			client.send_input(move, yaw, pitch, flags)
		_ping_acc += delta
		if _ping_acc >= JsonData.get_float(_cfg, "ping_interval_s", 1.0):
			_ping_acc = 0.0
			client.send_ping(Time.get_ticks_msec())
	for e: Array in client.outbox:
		endpoint.send(1, e[0], e[1])
	client.outbox.clear()
