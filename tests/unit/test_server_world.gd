extends GutTest
## Авторитетный сервер этапа 4 без сети: вход гостем, версия протокола, движение считает сервер
## (флуд вводом не ускоряет), лимит действий, добыча и постройка — проверки сервера и рассылка
## изменений, зона интереса, сохранение мира и игроков, переподключение.

const G1: String = "00000000000000a1"
const G2: String = "00000000000000b2"
const G3: String = "00000000000000c3"

var w: ServerWorld
var net_cfg: Dictionary
var move_cfg: Dictionary


func _master() -> SurvivalSession:
	var tcfg: Dictionary = JsonData.load_dict("res://tests/data/small_map.json")
	var terrain: TerrainMath = TerrainMath.from_config(tcfg)
	var water: float = JsonData.get_float(tcfg, "water_level", -4.0)
	var field: ResourceField = ResourceField.generate(JsonData.load_dict(ResourceField.DEFAULT_PATH), terrain, 128.0, water)
	return SurvivalSession.create(terrain, field, water)


func before_each() -> void:
	net_cfg = JsonData.load_dict(NetProtocol.CONFIG_PATH)
	move_cfg = JsonData.load_dict(PlayerController.CONFIG_PATH)
	w = ServerWorld.new(_master(), net_cfg, move_cfg)


func _join(peer: int, guest: String) -> ServerWorld.Player:
	w.handle_packet(peer, NetProtocol.hello(guest))
	return w.players.get(peer)


## Сообщения, ушедшие игроку peer, раскодированные; очередь очищается.
func _take(peer: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var rest: Array = []
	for e: Array in w.outbox:
		if int(e[0]) == peer:
			out.append(NetProtocol.decode(e[1]))
		else:
			rest.append(e)
	w.outbox = rest
	return out


func _of_type(list: Array[Dictionary], t: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for m: Dictionary in list:
		if int(m.get("t", -1)) == t:
			out.append(m)
	return out


func test_wrong_version_and_bad_guest_are_rejected() -> void:
	w.handle_packet(10, NetProtocol.hello(G1, NetProtocol.VERSION + 1))
	var r: Array[Dictionary] = _take(10)
	assert_eq(int(r[0]["t"]), NetProtocol.Msg.REJECT)
	assert_eq(int(r[0]["reason"]), NetProtocol.Reject.VERSION)
	assert_true(w.kicks.has(10))
	w.handle_packet(11, NetProtocol.hello("Ivan Petrov"))
	assert_eq(int(_take(11)[0]["reason"]), NetProtocol.Reject.BAD_ID)
	assert_eq(w.player_count(), 0)
	w.handle_packet(12, NetProtocol.input(1, Vector2.ONE, 0.0, 0.0, 0))
	assert_eq(w.player_count(), 0, "без приветствия ввод не принимается")
	assert_eq(w.bad_messages, 1)


func test_guest_joins_and_gets_welcome_inventory_snapshot() -> void:
	var p: ServerWorld.Player = _join(10, G1)
	assert_not_null(p)
	w.tick()
	var msgs: Array[Dictionary] = _take(10)
	assert_eq(int(msgs[0]["t"]), NetProtocol.Msg.WELCOME)
	assert_eq(int(msgs[0]["seed"]), w.master.terrain.seed_value)
	assert_eq(_of_type(msgs, NetProtocol.Msg.INVENTORY).size(), 1)
	assert_eq(_of_type(msgs, NetProtocol.Msg.SNAPSHOT).size(), 1)
	assert_eq(p.session.player_id, G1, "права построек — по гостевому id")


func test_server_moves_player_and_input_flood_does_not_speed_up() -> void:
	var p: ServerWorld.Player = _join(10, G1)
	var start: Vector3 = p.session.player_position
	for i: int in 50:
		w.handle_packet(10, NetProtocol.input(i + 1, Vector2(0.0, -1.0), 0.0, 0.0, NetProtocol.FLAG_RUN))
	w.tick()
	var run: float = JsonData.get_float(move_cfg, "run_speed", 6.5)
	var moved: float = Vector2(p.session.player_position.x - start.x, p.session.player_position.z - start.z).length()
	assert_almost_eq(moved, run * w.dt, 0.01, "за тик — один ввод, сколько бы ни прислали")
	for i: int in 10:
		w.tick()
	moved = Vector2(p.session.player_position.x - start.x, p.session.player_position.z - start.z).length()
	assert_lte(moved, run * w.dt * (1 + w.input_queue_max) + 0.01, "очередь ввода ограничена")
	assert_almost_eq(p.session.player_position.y, w.master.terrain.height_at(p.session.player_position.x, p.session.player_position.z), 0.01)
	w.handle_packet(10, NetProtocol.input(3, Vector2(1.0, 0.0), 0.0, 0.0, 0))
	assert_true(p.inputs.is_empty(), "старый номер ввода отброшен")


func test_action_rate_limit() -> void:
	_join(10, G1)
	_take(10)
	for i: int in 40:
		w.handle_packet(10, NetProtocol.action(i + 1, NetProtocol.Act.SELECT_SLOT, 0.0, 0.0, i % 6))
	var denied: int = 0
	for m: Dictionary in _of_type(_take(10), NetProtocol.Msg.RESULT):
		if int(m["code"]) == NetProtocol.RESULT_DENIED:
			denied += 1
	assert_eq(denied, 40 - int(w.action_burst), "сверх запаса — отказ")
	for i: int in 20:
		w.tick()
	w.handle_packet(10, NetProtocol.action(100, NetProtocol.Act.SELECT_SLOT, 0.0, 0.0, 2))
	var last: Array[Dictionary] = _of_type(_take(10), NetProtocol.Msg.RESULT)
	assert_eq(int(last[0]["code"]), 2, "запас восстановился со временем")


func _nearest_node(item: String, from: Vector3) -> int:
	var f: ResourceField = w.master.resources
	var best: int = -1
	var best_d: float = INF
	for i: int in f.size():
		if f.item_of(i) == item and f.is_available(i) and f.positions[i].distance_to(from) < best_d:
			best_d = f.positions[i].distance_to(from)
			best = i
	return best


func test_gather_is_checked_by_server_and_replicated() -> void:
	var a: ServerWorld.Player = _join(10, G1)
	var b: ServerWorld.Player = _join(11, G2)
	w.tick()
	_take(10)
	_take(11)
	var f: ResourceField = w.master.resources
	var node: int = _nearest_node("wood", a.session.player_position)
	var c: Vector3 = f.hit_center(node)
	# Стоим в 2 м от дерева и смотрим на центр.
	var feet: Vector3 = c + Vector3(2.0, 0.0, 0.0)
	feet.y = w.master.terrain.height_at(feet.x, feet.z)
	a.session.player_position = feet
	var dir: Vector3 = (c - w.movement.eye_of(feet)).normalized()
	var yaw: float = atan2(-dir.x, -dir.z)
	var pitch: float = asin(dir.y)
	var before: int = f.remaining[node]
	w.handle_packet(10, NetProtocol.action(1, NetProtocol.Act.PRIMARY, yaw, pitch))
	assert_lt(f.remaining[node], before, "удар по дереву с сервера")
	assert_gt(a.session.inventory.count_of("wood"), 0)
	w.tick()
	var na: Array[Dictionary] = _of_type(_take(10), NetProtocol.Msg.NODES)
	var nb: Array[Dictionary] = _of_type(_take(11), NetProtocol.Msg.NODES)
	assert_eq(na.size(), 1)
	assert_eq(nb.size(), 1, "второй игрок рядом тоже видит изменение")
	assert_eq((nb[0]["indices"] as PackedInt32Array)[0], node)
	assert_eq((nb[0]["remaining"] as PackedInt32Array)[0], f.remaining[node])
	# Тот же удар издалека — сервер не засчитывает (дистанцию считает по своей позиции).
	a.session.player_position = feet + Vector3(30.0, 0.0, 0.0)
	var mid: int = f.remaining[node]
	for i: int in 30:
		w.tick()
	w.handle_packet(10, NetProtocol.action(2, NetProtocol.Act.PRIMARY, yaw, pitch))
	assert_eq(f.remaining[node], mid, "далеко — удара нет")


func test_build_place_through_server() -> void:
	var a: ServerWorld.Player = _join(10, G1)
	var b: ServerWorld.Player = _join(11, G2)
	var s: SurvivalSession = a.session
	s.inventory.add("wood", 500)
	w.tick()
	_take(10)
	_take(11)
	var feet: Vector3 = s.player_position
	var dir: Vector3 = Vector3(0.0, -0.45, -1.0).normalized()
	s.set_player_pose(feet, 0.0, asin(dir.y))
	s.set_look_ray(w.movement.eye_of(feet), w.movement.look_dir(0.0, asin(dir.y)))
	var pl: BuildingGrid.Placement = BuildingGrid.Placement.new()
	s.build_suggest("foundation", 0, 0, pl)
	assert_true(pl.is_valid(), "у места высадки можно поставить фундамент")
	var ti: int = w.master.building.defs.piece_order.find("foundation")
	var build: Dictionary = {"type": ti, "mat": 0, "key": pl.key, "rot": 0}
	w.handle_packet(10, NetProtocol.action(1, NetProtocol.Act.BUILD_PLACE, 0.0, asin(dir.y), 0, "", build))
	var res: Array[Dictionary] = _of_type(_take(10), NetProtocol.Msg.RESULT)
	assert_eq(int(res[0]["code"]), SurvivalSession.Build.OK)
	assert_eq(w.master.building.count(), 1)
	assert_eq(b.session.building, w.master.building, "постройки общие")
	w.tick()
	var pb: Array[Dictionary] = _of_type(_take(11), NetProtocol.Msg.PIECES)
	assert_eq(pb.size(), 1, "второй игрок получил деталь")
	assert_eq(((pb[0]["list"] as Array)[0] as Dictionary)["key"], pl.key)
	# Повтор на занятое место и мусорный тип — отказ.
	w.handle_packet(10, NetProtocol.action(2, NetProtocol.Act.BUILD_PLACE, 0.0, asin(dir.y), 0, "", build))
	w.handle_packet(10, NetProtocol.action(3, NetProtocol.Act.BUILD_PLACE, 0.0, 0.0, 0, "", {"type": 200, "mat": 0, "key": pl.key, "rot": 0}))
	res = _of_type(_take(10), NetProtocol.Msg.RESULT)
	assert_ne(int(res[0]["code"]), SurvivalSession.Build.OK)
	assert_eq(int(res[1]["code"]), NetProtocol.RESULT_DENIED)
	assert_eq(w.master.building.count(), 1)


func test_interest_area_hides_far_players() -> void:
	w.master.chunk_grid = ChunkGrid.new(1280.0, 64.0)
	var a: ServerWorld.Player = _join(10, G1)
	var b: ServerWorld.Player = _join(11, G2)
	var c: ServerWorld.Player = _join(12, G3)
	a.session.player_position = Vector3(0, 0, 0)
	b.session.player_position = Vector3(100, 0, 0)
	c.session.player_position = Vector3(400, 0, 0)
	w.tick()
	var snap: Dictionary = _of_type(_take(10), NetProtocol.Msg.SNAPSHOT)[0]
	var ids: PackedInt32Array = snap["ids"]
	assert_true(ids.has(b.num), "в 100 м — видно")
	assert_false(ids.has(c.num), "в 400 м — вне зоны интереса")
	assert_false(ids.has(a.num), "себя в списке нет")


func test_save_restore_and_reconnect() -> void:
	var a: ServerWorld.Player = _join(10, G1)
	a.session.inventory.add("stone", 77)
	a.session.player_position = Vector3(5.0, w.master.terrain.height_at(5.0, 6.0), 6.0)
	# Переподключение раньше, чем сервер заметил обрыв.
	var a2: ServerWorld.Player = _join(20, G1)
	assert_true(w.kicks.has(10), "старое соединение закрыто")
	assert_false(w.players.has(10))
	assert_eq(a2.session.inventory.count_of("stone"), 77, "вещи на месте после переподключения")
	assert_almost_eq(a2.session.player_position.x, 5.0, 0.01)
	w.tick()
	var data: Dictionary = JSON.parse_string(JSON.stringify(w.save_dict()))
	var w2: ServerWorld = ServerWorld.new(_master(), net_cfg, move_cfg)
	w2.load_dict(data)
	w2.handle_packet(30, NetProtocol.hello(G1))
	var a3: ServerWorld.Player = w2.players[30]
	assert_eq(a3.session.inventory.count_of("stone"), 77, "инвентарь после перезапуска сервера")
	assert_almost_eq(a3.session.player_position.z, 6.0, 0.01)
	w2.handle_packet(31, NetProtocol.hello(G2))
	var fresh: ServerWorld.Player = w2.players[31]
	assert_eq(fresh.session.inventory.count_of("stone"), 0, "новый гость — с нуля")


func test_disconnect_keeps_state_and_frees_slot() -> void:
	var a: ServerWorld.Player = _join(10, G1)
	a.session.inventory.add("wood", 5)
	w.remove_player(10)
	assert_eq(w.player_count(), 0)
	assert_true(w.saved.has(G1))
	var back: ServerWorld.Player = _join(11, G1)
	assert_eq(back.session.inventory.count_of("wood"), 5)


func test_server_full() -> void:
	w.max_players = 1
	_join(10, G1)
	w.handle_packet(11, NetProtocol.hello(G2))
	assert_eq(int(_take(11)[0]["reason"]), NetProtocol.Reject.FULL)


func test_real_world_node_changes_only_reach_interest_area() -> void:
	w = ServerWorld.new(ServerWorld.build_master(), net_cfg, move_cfg)
	var a: ServerWorld.Player = _join(10, G1)
	var far: ServerWorld.Player = _join(11, G2)
	var f: ResourceField = w.master.resources
	var node: int = _nearest_node("wood", w.master.spawn_point)
	var c: Vector3 = f.hit_center(node)
	var feet: Vector3 = c + Vector3(2.0, 0.0, 0.0)
	feet.y = w.master.terrain.height_at(feet.x, feet.z)
	a.session.player_position = feet
	var fp: Vector3 = feet + Vector3(400.0, 0.0, 0.0) if feet.x < 0.0 else feet - Vector3(400.0, 0.0, 0.0)
	far.session.player_position = fp
	w.tick()
	_take(10)
	_take(11)
	var dir: Vector3 = (c - w.movement.eye_of(feet)).normalized()
	w.handle_packet(10, NetProtocol.action(1, NetProtocol.Act.PRIMARY, atan2(-dir.x, -dir.z), asin(dir.y)))
	w.tick()
	assert_eq(_of_type(_take(10), NetProtocol.Msg.NODES).size(), 1, "рядом — изменение пришло")
	assert_eq(_of_type(_take(11), NetProtocol.Msg.NODES).size(), 0, "в 400 м — нет")
	assert_eq(w.master.chunk_grid.count(), 400, "остров 20 × 20 чанков")
