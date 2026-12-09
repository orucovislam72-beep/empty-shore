class_name ServerWorld
extends RefCounted
## Авторитетный сервер этапа 4 без сети и сцен: принимает байты сообщений от игроков, сам считает движение
## (NetMovement), действия (SurvivalSession каждого игрока в общем мире), рассылает снимки и изменения мира
## только по зоне интереса. Транспорт (ENet) — NetEndpoint в ServerHost; здесь только очередь исходящих
## сообщений outbox и список kicks — так логику можно тестировать без сети.

class Player:
	extends RefCounted
	var peer: int = 0
	var num: int = 0
	var guest: String = ""
	var session: SurvivalSession
	var inputs: Array[Dictionary] = []
	var last_seq: int = -1
	var ack: int = 0
	var yaw: float = 0.0
	var pitch: float = 0.0
	var tokens: float = 0.0
	var violations: int = 0
	## Номера чанков, состояние которых игрок уже получил.
	var known: Dictionary = {}
	var chunk: Vector2i = Vector2i(-9999, -9999)
	var inv_dirty: bool = true

## Исходящие: [peer, bytes, reliable].
var outbox: Array = []
## Игроки, которых транспорт должен отключить после отправки outbox.
var kicks: PackedInt32Array = PackedInt32Array()
var master: SurvivalSession
var players: Dictionary = {}
## Сохранённое состояние ушедших игроков: guest → SurvivalSession.player_to_dict().
var saved: Dictionary = {}
var tick_count: int = 0
var dt: float = 0.05
var movement: NetMovement = NetMovement.new()
var interest_r: int = 2
var max_players: int = 32
var input_queue_max: int = 3
var actions_per_s: float = 8.0
var action_burst: float = 12.0
## Счётчики для замеров и тестов.
var denied_actions: int = 0
var bad_messages: int = 0
var last_tick_us: int = 0

var _next_num: int = 1
var _dirty_nodes: Dictionary = {}
var _piece_add: Dictionary = {}
var _piece_gone: Array[Vector4i] = []
var _item_index: Dictionary = {}


func _init(p_master: SurvivalSession, net_cfg: Dictionary = {}, move_cfg: Dictionary = {}) -> void:
	master = p_master
	master.animals_enabled = false
	dt = 1.0 / float(maxi(JsonData.get_int(net_cfg, "tick_hz", 20), 1))
	interest_r = maxi(JsonData.get_int(net_cfg, "interest_radius_chunks", 2), 0)
	max_players = maxi(JsonData.get_int(net_cfg, "max_players", 32), 1)
	input_queue_max = maxi(JsonData.get_int(net_cfg, "input_queue_max", 3), 1)
	actions_per_s = JsonData.get_float(net_cfg, "actions_per_s", 8.0)
	action_burst = JsonData.get_float(net_cfg, "action_burst", 12.0)
	movement.configure(move_cfg, master.terrain, master.chunk_grid.half)
	var ids: PackedStringArray = master.items.ids()
	for i: int in ids.size():
		_item_index[ids[i]] = i
	master.resources.node_changed.connect(_on_node_changed)
	master.building.piece_added.connect(_on_piece_changed)
	master.building.piece_changed.connect(_on_piece_changed)
	master.building.piece_removed.connect(_on_piece_removed)


## Общий мир сервера по данным data/ (тот же остров, что у клиента: seed из world.json).
static func build_master() -> SurvivalSession:
	var gen: WorldGen = WorldGen.new(JsonData.load_dict(WorldStreamer.CONFIG_PATH))
	var field: ResourceField = ResourceField.generate_world(JsonData.load_dict(ResourceField.DEFAULT_PATH), gen)
	var loot_cfg: Dictionary = JsonData.load_dict(WorldContainers.DEFAULT_PATH)
	var boxes: WorldContainers = WorldContainers.new()
	boxes.configure(loot_cfg, null, null)
	boxes.generate_points(loot_cfg, gen)
	return SurvivalSession.create(gen, field, gen.water_level, boxes)


func player_count() -> int:
	return players.size()


func player_by_guest(guest: String) -> Player:
	for k: Variant in players:
		var p: Player = players[k]
		if p.guest == guest:
			return p
	return null


func _send(peer: int, bytes: PackedByteArray, reliable: bool) -> void:
	outbox.append([peer, bytes, reliable])


# --- Входящие -------------------------------------------------------------------

func handle_packet(peer: int, bytes: PackedByteArray) -> void:
	var m: Dictionary = NetProtocol.decode(bytes)
	if m.is_empty():
		bad_messages += 1
		return
	var t: int = int(m["t"])
	if not players.has(peer):
		if t == NetProtocol.Msg.HELLO:
			_on_hello(peer, m)
		else:
			bad_messages += 1
		return
	var p: Player = players[peer]
	match t:
		NetProtocol.Msg.INPUT:
			_on_input(p, m)
		NetProtocol.Msg.ACTION:
			_on_action(p, m)
		NetProtocol.Msg.PING:
			_send(peer, NetProtocol.pong(int(m["time"])), false)
		_:
			bad_messages += 1


func _on_hello(peer: int, m: Dictionary) -> void:
	if int(m["version"]) != NetProtocol.VERSION:
		_refuse(peer, NetProtocol.Reject.VERSION)
		return
	var guest: String = String(m["guest"])
	if not NetProtocol.is_valid_guest_id(guest):
		_refuse(peer, NetProtocol.Reject.BAD_ID)
		return
	var old: Player = player_by_guest(guest)
	if old != null:
		# Переподключение раньше, чем сервер заметил обрыв: старое соединение закрываем.
		_send(old.peer, NetProtocol.reject(NetProtocol.Reject.REPLACED), true)
		kicks.append(old.peer)
		remove_player(old.peer)
	if players.size() >= max_players:
		_refuse(peer, NetProtocol.Reject.FULL)
		return
	var p: Player = Player.new()
	p.peer = peer
	p.num = _next_num
	_next_num = (_next_num % 65000) + 1
	p.guest = guest
	p.tokens = action_burst
	var s: SurvivalSession = SurvivalSession.create(master.terrain, master.resources, master.water_level, master.containers)
	s.share_world(master)
	s.player_id = guest
	if saved.has(guest):
		s.player_from_dict(saved[guest])
	else:
		var a: float = float(p.num) * 2.39996
		var sp: Vector3 = master.spawn_point + Vector3(cos(a), 0.0, sin(a)) * (1.5 + 0.5 * float(p.num % 8))
		sp.y = master.terrain.height_at(sp.x, sp.z)
		s.player_position = sp
	p.yaw = s.player_yaw
	p.pitch = s.player_pitch
	p.session = s
	s.inventory.changed.connect(_mark_inventory.bind(peer))
	s.active_slot_changed.connect(_mark_inventory_slot.bind(peer))
	players[peer] = p
	_send(peer, NetProtocol.welcome(p.num, master.terrain.seed_value, tick_count, s.player_position), true)


func _refuse(peer: int, reason: int) -> void:
	_send(peer, NetProtocol.reject(reason), true)
	kicks.append(peer)


func _mark_inventory(peer: int) -> void:
	if players.has(peer):
		(players[peer] as Player).inv_dirty = true


func _mark_inventory_slot(_slot: int, peer: int) -> void:
	_mark_inventory(peer)


func _on_input(p: Player, m: Dictionary) -> void:
	var seq: int = int(m["seq"])
	if p.last_seq >= 0 and not NetProtocol.seq_newer(seq, p.last_seq):
		return
	p.last_seq = seq
	p.inputs.append(m)
	while p.inputs.size() > input_queue_max:
		p.inputs.pop_front()


func _on_action(p: Player, m: Dictionary) -> void:
	var seq: int = int(m["seq"])
	var act: int = int(m["act"])
	if p.tokens < 1.0:
		p.violations += 1
		denied_actions += 1
		_send(p.peer, NetProtocol.result(seq, act, NetProtocol.RESULT_DENIED), true)
		return
	p.tokens -= 1.0
	var s: SurvivalSession = p.session
	p.yaw = float(m["yaw"])
	p.pitch = clampf(float(m["pitch"]), -1.5, 1.5)
	var feet: Vector3 = s.player_position
	var eye: Vector3 = movement.eye_of(feet)
	var dir: Vector3 = movement.look_dir(p.yaw, p.pitch)
	s.set_player_pose(feet, p.yaw, p.pitch)
	s.set_look_ray(eye, dir)
	var code: int = 0
	match act:
		NetProtocol.Act.PRIMARY:
			code = s.primary(eye, dir, feet, p.yaw)
		NetProtocol.Act.INTERACT:
			code = s.interact(feet, p.yaw)
		NetProtocol.Act.SELECT_SLOT:
			s.select_slot(int(m["arg"]))
			code = s.active_slot
		NetProtocol.Act.CRAFT:
			code = s.craft(String(m["text"]))
		NetProtocol.Act.RESPAWN:
			if s.stats.is_dead():
				s.respawn(int(m["arg"]))
				code = 0
			else:
				code = NetProtocol.RESULT_DENIED
		NetProtocol.Act.BUILD_PLACE:
			code = _build_place(s, m.get("build", {}))
	_send(p.peer, NetProtocol.result(seq, act, code), true)


func _build_place(s: SurvivalSession, b: Dictionary) -> int:
	var defs: BuildingDefs = master.building.defs
	var ti: int = int(b.get("type", -1))
	var mat: int = int(b.get("mat", -1))
	var rot: int = int(b.get("rot", 0))
	if ti < 0 or ti >= defs.piece_order.size() or mat < 0 or mat >= defs.material_order.size() or rot < 0 or rot > 3:
		return NetProtocol.RESULT_DENIED
	var pl: BuildingGrid.Placement = BuildingGrid.Placement.new()
	pl.type = defs.piece_order[ti]
	pl.material = mat
	pl.key = b.get("key", Vector4i.ZERO)
	pl.rot = rot
	pl.depth = master.building.foundation_depth(pl.key.x, pl.key.y, pl.key.z) if pl.type == "foundation" else 1.0
	return s.build_place(pl)


func remove_player(peer: int) -> void:
	if not players.has(peer):
		return
	var p: Player = players[peer]
	saved[p.guest] = p.session.player_to_dict()
	players.erase(peer)


# --- Тик ------------------------------------------------------------------------

func tick() -> void:
	var t0: int = Time.get_ticks_usec()
	tick_count += 1
	master.tick_world(dt)
	for k: Variant in players:
		var p: Player = players[k]
		var s: SurvivalSession = p.session
		p.tokens = minf(p.tokens + actions_per_s * dt, action_burst)
		var pos: Vector3 = s.player_position
		if not p.inputs.is_empty() and not s.stats.is_dead():
			# Не больше одного ввода за тик: скорость не превысить, сколько бы вводов ни пришло.
			var m: Dictionary = p.inputs.pop_front()
			p.ack = int(m["seq"])
			p.yaw = float(m["yaw"])
			p.pitch = clampf(float(m["pitch"]), -1.5, 1.5)
			pos = movement.step(pos, m["move"], p.yaw, int(m["flags"]), dt)
		s.set_player_pose(pos, p.yaw, p.pitch)
		s.tick_player(dt)
	_replicate()
	last_tick_us = Time.get_ticks_usec() - t0


func _chunk_of(pos: Vector3) -> Vector2i:
	return master.chunk_grid.coord_of(pos.x, pos.z)


func _in_interest(center: Vector2i, c: Vector2i) -> bool:
	return absi(c.x - center.x) <= interest_r and absi(c.y - center.y) <= interest_r


func _replicate() -> void:
	var grid: ChunkGrid = master.chunk_grid
	# Чужие игроки — по позициям этого тика.
	var nums: PackedInt32Array = PackedInt32Array()
	var poss: PackedVector3Array = PackedVector3Array()
	var yaws: PackedFloat32Array = PackedFloat32Array()
	var chunks: Array[Vector2i] = []
	for k: Variant in players:
		var p: Player = players[k]
		nums.append(p.num)
		poss.append(p.session.player_position)
		yaws.append(p.yaw)
		chunks.append(_chunk_of(p.session.player_position))
	var gone: Array[Vector4i] = _piece_gone
	_piece_gone = []
	var idx: int = 0
	for k: Variant in players:
		var p: Player = players[k]
		var s: SurvivalSession = p.session
		var c: Vector2i = chunks[idx]
		idx += 1
		if c != p.chunk:
			p.chunk = c
			_update_known(p, grid)
		# Изменения узлов и построек — только в известных игроку чанках.
		if not _dirty_nodes.is_empty():
			var ni: PackedInt32Array = PackedInt32Array()
			var nr: PackedInt32Array = PackedInt32Array()
			for n: Variant in _dirty_nodes:
				if p.known.has(int(_dirty_nodes[n])):
					ni.append(int(n))
					nr.append(master.resources.remaining[int(n)])
			if not ni.is_empty():
				_send(p.peer, NetProtocol.nodes(ni, nr), true)
		if not _piece_add.is_empty():
			var list: Array = []
			for id: Variant in _piece_add:
				if master.building.is_alive(int(id)) and p.known.has(int(_piece_add[id])):
					list.append(_piece_entry(int(id)))
			if not list.is_empty():
				_send(p.peer, NetProtocol.pieces(list), true)
		if not gone.is_empty():
			var keys: Array[Vector4i] = []
			for key: Vector4i in gone:
				keys.append(key)
			_send(p.peer, NetProtocol.pieces_gone(keys), true)
		if p.inv_dirty:
			p.inv_dirty = false
			_send(p.peer, _inventory_msg(s), true)
		# Снимок: свои данные и чужие игроки в зоне интереса.
		var ids: PackedInt32Array = PackedInt32Array()
		var ps: PackedVector3Array = PackedVector3Array()
		var ys: PackedFloat32Array = PackedFloat32Array()
		for j: int in nums.size():
			if nums[j] != p.num and _in_interest(c, chunks[j]):
				ids.append(nums[j])
				ps.append(poss[j])
				ys.append(yaws[j])
		var st: SurvivalStats = s.stats
		var vitals: Vector3 = Vector3(st.health / st.max_health, st.hunger / st.max_hunger, st.thirst / st.max_thirst)
		_send(p.peer, NetProtocol.snapshot(tick_count, p.ack, s.player_position, vitals, st.is_dead(), ids, ps, ys), false)
	_dirty_nodes.clear()
	_piece_add.clear()


## Игрок перешёл в другой чанк: досылаем состояние новых чанков зоны, забываем дальние.
func _update_known(p: Player, grid: ChunkGrid) -> void:
	var want: Dictionary = {}
	for dz: int in range(-interest_r, interest_r + 1):
		for dx: int in range(-interest_r, interest_r + 1):
			var cc: Vector2i = p.chunk + Vector2i(dx, dz)
			if grid.is_inside(cc):
				want[grid.index_of_coord(cc)] = true
	for ci: Variant in p.known.keys():
		if not want.has(ci):
			p.known.erase(ci)
	var ni: PackedInt32Array = PackedInt32Array()
	var nr: PackedInt32Array = PackedInt32Array()
	var fresh: Dictionary = {}
	var f: ResourceField = master.resources
	for ci: Variant in want:
		if p.known.has(ci):
			continue
		p.known[ci] = true
		fresh[ci] = true
		var r: Vector2i = f.chunk_range(int(ci))
		for i: int in range(r.x, r.x + r.y):
			if f.remaining[i] < f.stock_of(i):
				ni.append(i)
				nr.append(f.remaining[i])
	if not ni.is_empty():
		_send(p.peer, NetProtocol.nodes(ni, nr), true)
	if fresh.is_empty():
		return
	var list: Array = []
	var alive: PackedInt32Array = PackedInt32Array()
	master.building.alive_ids(alive)
	for id: int in alive:
		if fresh.has(_piece_chunk(id)):
			list.append(_piece_entry(id))
	if not list.is_empty():
		_send(p.peer, NetProtocol.pieces(list), true)


func _piece_chunk(id: int) -> int:
	var c: Vector3 = master.building.piece_aabb(id).get_center()
	return master.chunk_grid.index_of(c.x, c.z)


func _piece_entry(id: int) -> Dictionary:
	var b: BuildingGrid = master.building
	return {"type": b.defs.piece_order.find(b.p_type[id]), "mat": b.p_mat[id], "key": b.p_key[id], "rot": b.p_rot[id], "hp": b.p_hp[id]}


func _inventory_msg(s: SurvivalSession) -> PackedByteArray:
	var slots: Array = []
	var inv: Inventory = s.inventory
	for i: int in Inventory.TOTAL:
		if inv.is_empty(i):
			continue
		slots.append(PackedInt32Array([i, int(_item_index.get(inv.slot_id(i), NetProtocol.EMPTY_ITEM)), inv.slot_count(i), inv.slot_durability(i), inv.slot_ammo(i)]))
	return NetProtocol.inventory(slots, s.active_slot)


func _on_node_changed(index: int) -> void:
	_dirty_nodes[index] = master.resources.node_chunk[index] if index < master.resources.node_chunk.size() else 0


func _on_piece_changed(id: int) -> void:
	_piece_add[id] = _piece_chunk(id)


func _on_piece_removed(id: int) -> void:
	_piece_add.erase(id)
	_piece_gone.append(master.building.p_key[id])


# --- Сохранение -----------------------------------------------------------------

## Мир и все игроки (онлайн и ушедшие) — для WorldSaveFile.
func save_dict() -> Dictionary:
	var d: Dictionary = master.to_dict()
	var all: Dictionary = saved.duplicate(false)
	for k: Variant in players:
		var p: Player = players[k]
		all[p.guest] = p.session.player_to_dict()
	d["players"] = all
	return d


func load_dict(d: Dictionary) -> PackedStringArray:
	var w: PackedStringArray = master.from_dict(d)
	var pl: Variant = d.get("players", {})
	saved = (pl as Dictionary).duplicate(false) if typeof(pl) == TYPE_DICTIONARY else {}
	return w
