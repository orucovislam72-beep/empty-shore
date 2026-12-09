class_name NetProtocol
extends RefCounted
## Компактные двоичные сообщения сети (этап 4). Первый байт — тип сообщения, дальше поля фиксированной
## ширины (StreamPeerBuffer, little-endian). Таблица сообщений — docs/NETWORK.md. Раскодирование чужих байт
## никогда не падает: неверное сообщение даёт пустой словарь.

const VERSION: int = 1
const CONFIG_PATH: String = "res://data/balance/net.json"
## Позиции чужих игроков: 1/20 м в int16 (±1638 м — остров 1280 м помещается).
const POS_SCALE: float = 20.0
const MAX_ENTITIES: int = 255
const EMPTY_ITEM: int = 0xFFFF

enum Msg {
	HELLO = 1, INPUT = 2, ACTION = 3, PING = 4,
	WELCOME = 20, REJECT = 21, SNAPSHOT = 22, INVENTORY = 23, NODES = 24, PIECES = 25, PIECES_GONE = 26,
	PONG = 27, RESULT = 28,
}
enum Reject { NONE = 0, VERSION = 1, BAD_ID = 2, FULL = 3, BAD_MESSAGE = 4, REPLACED = 5 }
enum Act { PRIMARY = 1, INTERACT = 2, SELECT_SLOT = 3, CRAFT = 4, BUILD_PLACE = 5, RESPAWN = 6 }
## Код RESULT, когда сервер отклонил действие лимитом частоты или проверкой формата.
const RESULT_DENIED: int = 255

const FLAG_RUN: int = 1
const FLAG_CROUCH: int = 2
const FLAG_JUMP: int = 4


static func is_valid_guest_id(id: String) -> bool:
	if id.length() != 16:
		return false
	for c: String in id:
		if not ("0123456789abcdef".contains(c)):
			return false
	return true


static func seq_newer(a: int, b: int) -> bool:
	## true, если номер a новее b (номера 16 бит, по кругу).
	var d: int = (a - b) & 0xFFFF
	return d != 0 and d < 0x8000


static func _buf(type: int) -> StreamPeerBuffer:
	var b: StreamPeerBuffer = StreamPeerBuffer.new()
	b.put_u8(type)
	return b


static func _put_yaw(b: StreamPeerBuffer, yaw: float) -> void:
	b.put_u16(int(round(fposmod(yaw, TAU) / TAU * 65535.0)) & 0xFFFF)


static func _get_yaw(b: StreamPeerBuffer) -> float:
	return float(b.get_u16()) / 65535.0 * TAU


static func _put_pitch(b: StreamPeerBuffer, pitch: float) -> void:
	b.put_16(clampi(int(round(pitch * 20000.0)), -32767, 32767))


static func _get_pitch(b: StreamPeerBuffer) -> float:
	return float(b.get_16()) / 20000.0


static func _put_short_string(b: StreamPeerBuffer, s: String) -> void:
	var bytes: PackedByteArray = s.to_ascii_buffer()
	b.put_u8(mini(bytes.size(), 255))
	b.put_data(bytes.slice(0, 255))


static func _get_short_string(b: StreamPeerBuffer) -> String:
	var n: int = b.get_u8()
	if b.get_available_bytes() < n:
		return ""
	var r: Array = b.get_data(n)
	return (r[1] as PackedByteArray).get_string_from_ascii()


static func _put_pos16(b: StreamPeerBuffer, p: Vector3) -> void:
	b.put_16(clampi(int(round(p.x * POS_SCALE)), -32767, 32767))
	b.put_16(clampi(int(round(p.y * POS_SCALE)), -32767, 32767))
	b.put_16(clampi(int(round(p.z * POS_SCALE)), -32767, 32767))


static func _get_pos16(b: StreamPeerBuffer) -> Vector3:
	var x: float = float(b.get_16()) / POS_SCALE
	var y: float = float(b.get_16()) / POS_SCALE
	var z: float = float(b.get_16()) / POS_SCALE
	return Vector3(x, y, z)


static func _put_key(b: StreamPeerBuffer, k: Vector4i) -> void:
	b.put_16(k.x)
	b.put_16(k.y)
	b.put_16(k.z)
	b.put_u8(k.w)


static func _get_key(b: StreamPeerBuffer) -> Vector4i:
	var x: int = b.get_16()
	var y: int = b.get_16()
	var z: int = b.get_16()
	var w: int = b.get_u8()
	return Vector4i(x, y, z, w)


# --- Клиент → сервер ------------------------------------------------------------

static func hello(guest_id: String, version: int = VERSION) -> PackedByteArray:
	var b: StreamPeerBuffer = _buf(Msg.HELLO)
	b.put_u16(version)
	_put_short_string(b, guest_id)
	return b.data_array


## Ввод за один тик (9 байт): номер, стик (−1..1 → int8), поворот, наклон, флаги (бег, присед, прыжок).
static func input(seq: int, move: Vector2, yaw: float, pitch: float, flags: int) -> PackedByteArray:
	var b: StreamPeerBuffer = _buf(Msg.INPUT)
	b.put_u16(seq & 0xFFFF)
	var m: Vector2 = move.limit_length(1.0)
	b.put_8(clampi(int(round(m.x * 127.0)), -127, 127))
	b.put_8(clampi(int(round(m.y * 127.0)), -127, 127))
	_put_yaw(b, yaw)
	_put_pitch(b, pitch)
	b.put_u8(flags & 0xFF)
	return b.data_array


## Намерение. Аргументы по виду: SELECT_SLOT — arg (слот); CRAFT — text (рецепт); RESPAWN — arg (точка, −1 —
## побережье); BUILD_PLACE — build {type, mat, key, rot}. Каждое несёт направление взгляда в момент нажатия.
static func action(seq: int, act: int, yaw: float, pitch: float, arg: int = 0, text: String = "", build: Dictionary = {}) -> PackedByteArray:
	var b: StreamPeerBuffer = _buf(Msg.ACTION)
	b.put_u16(seq & 0xFFFF)
	b.put_u8(act)
	_put_yaw(b, yaw)
	_put_pitch(b, pitch)
	match act:
		Act.SELECT_SLOT:
			b.put_u8(clampi(arg, 0, 255))
		Act.RESPAWN:
			b.put_16(clampi(arg, -1, 32767))
		Act.CRAFT:
			_put_short_string(b, text)
		Act.BUILD_PLACE:
			b.put_u8(int(build.get("type", 0)))
			b.put_u8(int(build.get("mat", 0)))
			_put_key(b, build.get("key", Vector4i.ZERO))
			b.put_u8(int(build.get("rot", 0)))
	return b.data_array


static func ping(t_ms: int) -> PackedByteArray:
	var b: StreamPeerBuffer = _buf(Msg.PING)
	b.put_u32(t_ms & 0xFFFFFFFF)
	return b.data_array


# --- Сервер → клиент ------------------------------------------------------------

static func welcome(num: int, seed_value: int, tick: int, pos: Vector3) -> PackedByteArray:
	var b: StreamPeerBuffer = _buf(Msg.WELCOME)
	b.put_u16(VERSION)
	b.put_u16(num)
	b.put_u32(seed_value & 0xFFFFFFFF)
	b.put_u32(tick & 0xFFFFFFFF)
	b.put_float(pos.x)
	b.put_float(pos.y)
	b.put_float(pos.z)
	return b.data_array


static func reject(reason: int) -> PackedByteArray:
	var b: StreamPeerBuffer = _buf(Msg.REJECT)
	b.put_u8(reason)
	b.put_u16(VERSION)
	return b.data_array


static func pong(t_ms: int) -> PackedByteArray:
	var b: StreamPeerBuffer = _buf(Msg.PONG)
	b.put_u32(t_ms & 0xFFFFFFFF)
	return b.data_array


static func result(seq: int, act: int, code: int) -> PackedByteArray:
	var b: StreamPeerBuffer = _buf(Msg.RESULT)
	b.put_u16(seq & 0xFFFF)
	b.put_u8(act)
	b.put_u8(code)
	return b.data_array


## Снимок для одного игрока: тик, последний применённый ввод, своя позиция (float), здоровье/голод/жажда
## (0..255), флаг гибели и чужие игроки зоны интереса по 9 байт: номер, позиция int16 ×3, поворот u8.
static func snapshot(tick: int, ack: int, pos: Vector3, vitals: Vector3, dead: bool, ids: PackedInt32Array, positions: PackedVector3Array, yaws: PackedFloat32Array) -> PackedByteArray:
	var b: StreamPeerBuffer = _buf(Msg.SNAPSHOT)
	b.put_u32(tick & 0xFFFFFFFF)
	b.put_u16(ack & 0xFFFF)
	b.put_float(pos.x)
	b.put_float(pos.y)
	b.put_float(pos.z)
	b.put_u8(clampi(int(round(vitals.x * 255.0)), 0, 255))
	b.put_u8(clampi(int(round(vitals.y * 255.0)), 0, 255))
	b.put_u8(clampi(int(round(vitals.z * 255.0)), 0, 255))
	b.put_u8(1 if dead else 0)
	var n: int = mini(ids.size(), MAX_ENTITIES)
	b.put_u8(n)
	for i: int in n:
		b.put_u16(ids[i])
		_put_pos16(b, positions[i])
		b.put_u8(int(round(fposmod(yaws[i], TAU) / TAU * 255.0)) & 0xFF)
	return b.data_array


## Инвентарь целиком (только непустые слоты): слот u8, предмет u16 (номер в ItemDB.ids()), число u16,
## прочность i16, патроны u8; в конце активный слот.
static func inventory(slots: Array, active_slot: int) -> PackedByteArray:
	var b: StreamPeerBuffer = _buf(Msg.INVENTORY)
	b.put_u8(active_slot)
	b.put_u8(mini(slots.size(), 255))
	for i: int in mini(slots.size(), 255):
		var e: PackedInt32Array = slots[i]
		b.put_u8(e[0])
		b.put_u16(e[1])
		b.put_u16(clampi(e[2], 0, 65535))
		b.put_16(clampi(e[3], -1, 32767))
		b.put_u8(clampi(e[4], 0, 255))
	return b.data_array


## Состояние ресурсных узлов: номер u32, запас u16.
static func nodes(indices: PackedInt32Array, remaining: PackedInt32Array) -> PackedByteArray:
	var b: StreamPeerBuffer = _buf(Msg.NODES)
	var n: int = mini(indices.size(), 65535)
	b.put_u16(n)
	for i: int in n:
		b.put_u32(indices[i])
		b.put_u16(clampi(remaining[i], 0, 65535))
	return b.data_array


## Детали построек (12 байт): тип u8 (BuildingDefs.piece_order), материал u8, ключ сетки (i16 ×3 + слот u8),
## поворот u8, прочность u16 (в десятых долях).
static func pieces(list: Array) -> PackedByteArray:
	var b: StreamPeerBuffer = _buf(Msg.PIECES)
	var n: int = mini(list.size(), 65535)
	b.put_u16(n)
	for i: int in n:
		var e: Dictionary = list[i]
		b.put_u8(int(e["type"]))
		b.put_u8(int(e["mat"]))
		_put_key(b, e["key"])
		b.put_u8(int(e["rot"]))
		b.put_u16(clampi(int(round(float(e["hp"]) * 10.0)), 0, 65535))
	return b.data_array


static func pieces_gone(keys: Array[Vector4i]) -> PackedByteArray:
	var b: StreamPeerBuffer = _buf(Msg.PIECES_GONE)
	var n: int = mini(keys.size(), 65535)
	b.put_u16(n)
	for i: int in n:
		_put_key(b, keys[i])
	return b.data_array


# --- Раскодирование ---------------------------------------------------------------

## Минимальная длина тела сообщения (без байта типа) — короче считается испорченным.
static func _min_size(t: int) -> int:
	match t:
		Msg.HELLO: return 3
		Msg.INPUT: return 9
		Msg.ACTION: return 7
		Msg.PING, Msg.PONG: return 4
		Msg.WELCOME: return 24
		Msg.REJECT: return 3
		Msg.SNAPSHOT: return 23
		Msg.INVENTORY: return 2
		Msg.NODES, Msg.PIECES, Msg.PIECES_GONE: return 2
		Msg.RESULT: return 4
	return -1


static func decode(bytes: PackedByteArray) -> Dictionary:
	if bytes.is_empty():
		return {}
	var b: StreamPeerBuffer = StreamPeerBuffer.new()
	b.data_array = bytes
	var t: int = b.get_u8()
	var need: int = _min_size(t)
	if need < 0 or b.get_available_bytes() < need:
		return {}
	var m: Dictionary = {"t": t}
	match t:
		Msg.HELLO:
			m["version"] = b.get_u16()
			m["guest"] = _get_short_string(b)
		Msg.INPUT:
			m["seq"] = b.get_u16()
			var mx: float = float(b.get_8()) / 127.0
			var my: float = float(b.get_8()) / 127.0
			m["move"] = Vector2(mx, my).limit_length(1.0)
			m["yaw"] = _get_yaw(b)
			m["pitch"] = _get_pitch(b)
			m["flags"] = b.get_u8()
		Msg.ACTION:
			m["seq"] = b.get_u16()
			var act: int = b.get_u8()
			m["act"] = act
			m["yaw"] = _get_yaw(b)
			m["pitch"] = _get_pitch(b)
			match act:
				Act.SELECT_SLOT:
					if b.get_available_bytes() < 1:
						return {}
					m["arg"] = b.get_u8()
				Act.RESPAWN:
					if b.get_available_bytes() < 2:
						return {}
					m["arg"] = b.get_16()
				Act.CRAFT:
					if b.get_available_bytes() < 1:
						return {}
					m["text"] = _get_short_string(b)
				Act.BUILD_PLACE:
					if b.get_available_bytes() < 10:
						return {}
					var type: int = b.get_u8()
					var mat: int = b.get_u8()
					var key: Vector4i = _get_key(b)
					m["build"] = {"type": type, "mat": mat, "key": key, "rot": b.get_u8()}
				Act.PRIMARY, Act.INTERACT:
					pass
				_:
					return {}
		Msg.PING, Msg.PONG:
			m["time"] = b.get_u32()
		Msg.WELCOME:
			m["version"] = b.get_u16()
			m["num"] = b.get_u16()
			m["seed"] = b.get_u32()
			m["tick"] = b.get_u32()
			var x: float = b.get_float()
			var y: float = b.get_float()
			m["pos"] = Vector3(x, y, b.get_float())
		Msg.REJECT:
			m["reason"] = b.get_u8()
			m["version"] = b.get_u16()
		Msg.RESULT:
			m["seq"] = b.get_u16()
			m["act"] = b.get_u8()
			m["code"] = b.get_u8()
		Msg.SNAPSHOT:
			m["tick"] = b.get_u32()
			m["ack"] = b.get_u16()
			var x: float = b.get_float()
			var y: float = b.get_float()
			m["pos"] = Vector3(x, y, b.get_float())
			var hp: float = float(b.get_u8()) / 255.0
			var food: float = float(b.get_u8()) / 255.0
			m["vitals"] = Vector3(hp, food, float(b.get_u8()) / 255.0)
			m["dead"] = b.get_u8() != 0
			var n: int = b.get_u8()
			if b.get_available_bytes() < n * 9:
				return {}
			var ids: PackedInt32Array = PackedInt32Array()
			var ps: PackedVector3Array = PackedVector3Array()
			var ys: PackedFloat32Array = PackedFloat32Array()
			for i: int in n:
				ids.append(b.get_u16())
				ps.append(_get_pos16(b))
				ys.append(float(b.get_u8()) / 255.0 * TAU)
			m["ids"] = ids
			m["positions"] = ps
			m["yaws"] = ys
		Msg.INVENTORY:
			m["active"] = b.get_u8()
			var n: int = b.get_u8()
			if b.get_available_bytes() < n * 8:
				return {}
			var slots: Array = []
			for i: int in n:
				var slot: int = b.get_u8()
				var item: int = b.get_u16()
				var count: int = b.get_u16()
				var dur: int = b.get_16()
				slots.append(PackedInt32Array([slot, item, count, dur, b.get_u8()]))
			m["slots"] = slots
		Msg.NODES:
			var n: int = b.get_u16()
			if b.get_available_bytes() < n * 6:
				return {}
			var idx: PackedInt32Array = PackedInt32Array()
			var rem: PackedInt32Array = PackedInt32Array()
			for i: int in n:
				idx.append(b.get_u32())
				rem.append(b.get_u16())
			m["indices"] = idx
			m["remaining"] = rem
		Msg.PIECES:
			var n: int = b.get_u16()
			if b.get_available_bytes() < n * 12:
				return {}
			var list: Array = []
			for i: int in n:
				var type: int = b.get_u8()
				var mat: int = b.get_u8()
				var key: Vector4i = _get_key(b)
				var rot: int = b.get_u8()
				list.append({"type": type, "mat": mat, "key": key, "rot": rot, "hp": float(b.get_u16()) / 10.0})
			m["list"] = list
		Msg.PIECES_GONE:
			var n: int = b.get_u16()
			if b.get_available_bytes() < n * 7:
				return {}
			var keys: Array[Vector4i] = []
			for i: int in n:
				keys.append(_get_key(b))
			m["keys"] = keys
	return m
