class_name NetGameLink
extends Node
## Сетевая игра в игровой сцене (этап 4): связывает локальную сессию с Net. Локальная сессия остаётся
## «предсказанием» (сразу показывает удар, крафт), а авторитетное состояние приходит с сервера и
## перезаписывает её: инвентарь, здоровье/голод/жажда, запас узлов, детали построек, позиция игрока.
## Чужие игроки — простые капсулы, позы интерполируются (NetClient.remote_pose).

const STATUS_INTERVAL: float = 0.25

var session: SurvivalSession
var player: PlayerController

var _remote_root: Node3D
var _remotes: Dictionary = {}
var _mesh: CapsuleMesh
var _status: Label
var _status_t: float = 0.0
var _item_ids: PackedStringArray = PackedStringArray()


func bind(p_session: SurvivalSession, p_player: PlayerController, world_root: Node3D, hud_layer: CanvasLayer) -> void:
	session = p_session
	player = p_player
	session.animals_enabled = false
	session.animals.clear()
	_item_ids = session.items.ids()
	var c: NetClient = Net.client
	c.inventory_received.connect(_on_inventory)
	c.nodes_received.connect(_on_nodes)
	c.pieces_received.connect(_on_pieces)
	c.pieces_removed.connect(_on_pieces_gone)
	session.intent.connect(_on_intent)
	Net.set_terrain(session.terrain, session.chunk_grid.half)
	_remote_root = Node3D.new()
	_remote_root.name = "RemotePlayers"
	world_root.add_child(_remote_root)
	_mesh = CapsuleMesh.new()
	_mesh.radius = 0.35
	_mesh.height = 1.8
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.55, 0.3)
	_mesh.material = mat
	_status = Label.new()
	_status.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_status.position = Vector2(-260.0, 12.0)
	_status.custom_minimum_size = Vector2(240.0, 0.0)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(_status)


## Позиция появления — от сервера.
func spawn_position() -> Vector3:
	return Net.client.predicted


func update(delta: float) -> void:
	var c: NetClient = Net.client
	if c == null:
		return
	# Ввод для сервера — те же оси, что у персонажа.
	var mv: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var flags: int = 0
	if player.autorun:
		flags |= NetProtocol.FLAG_RUN
		if mv.y > -0.5:
			mv.y = -1.0
	if player.crouching:
		flags |= NetProtocol.FLAG_CROUCH
	Net.move = mv if player.is_active() and not c.dead else Vector2.ZERO
	Net.yaw = player.rotation.y
	Net.pitch = player.get_pitch()
	Net.flags = flags
	# Сверка с сервером: если тело ушло от серверной позиции дальше порога — ставим туда, где сервер.
	if player.is_active() and c.snaps > 0:
		var p: Vector3 = player.global_position
		var d: Vector2 = Vector2(p.x - c.predicted.x, p.z - c.predicted.z)
		if d.length() > c.snap_error * 2.0:
			player.global_position = c.predicted + Vector3(0.0, 0.3, 0.0)
	_apply_vitals(c)
	_update_remotes(c)
	_status_t -= delta
	if _status_t <= 0.0:
		_status_t = STATUS_INTERVAL
		_status.text = Net.status_text()


func _apply_vitals(c: NetClient) -> void:
	var st: SurvivalStats = session.stats
	if c.dead and not st.is_dead():
		st.damage(st.health + 1.0, "other")
		return
	if not c.dead:
		st.health = c.vitals.x * st.max_health
		st.hunger = c.vitals.y * st.max_hunger
		st.thirst = c.vitals.z * st.max_thirst


func _update_remotes(c: NetClient) -> void:
	var now: float = float(Time.get_ticks_msec())
	var rt: float = c.render_time(now)
	for id: Variant in c.remotes:
		var node: MeshInstance3D = _remotes.get(id)
		if node == null:
			node = MeshInstance3D.new()
			node.mesh = _mesh
			_remote_root.add_child(node)
			_remotes[id] = node
		var pose: Vector4 = c.remote_pose(int(id), rt)
		node.position = Vector3(pose.x, pose.y + 0.9, pose.z)
		node.rotation.y = pose.w
	for id: Variant in _remotes.keys():
		if not c.remotes.has(id):
			(_remotes[id] as Node).queue_free()
			_remotes.erase(id)


func _on_intent(act: int, arg: int, text: String) -> void:
	Net.send_action(act, arg, text)


func _on_inventory(slots: Array, active: int) -> void:
	var list: Array = []
	for e: PackedInt32Array in slots:
		if e[1] < 0 or e[1] >= _item_ids.size():
			continue
		list.append([e[0], _item_ids[e[1]], e[2], e[3], e[4]])
	session.inventory.from_dict({"slots": list})
	if active != session.active_slot:
		session.active_slot = active
		session.active_slot_changed.emit(active)


func _on_nodes(indices: PackedInt32Array, remaining: PackedInt32Array) -> void:
	var f: ResourceField = session.resources
	for i: int in indices.size():
		var n: int = indices[i]
		if n < 0 or n >= f.size():
			continue
		f.remaining[n] = remaining[i]
		f.node_changed.emit(n)


func _on_pieces(list: Array) -> void:
	var b: BuildingGrid = session.building
	for e: Dictionary in list:
		var key: Vector4i = e["key"]
		var ti: int = int(e["type"])
		if ti < 0 or ti >= b.defs.piece_order.size():
			continue
		var id: int = b.id_at(key)
		if id == -1:
			var type: String = b.defs.piece_order[ti]
			var depth: float = b.foundation_depth(key.x, key.y, key.z) if type == "foundation" else -1.0
			b.add_piece(type, int(e["mat"]), key, int(e["rot"]), "server", depth, float(e["hp"]))
		else:
			if b.p_mat[id] != int(e["mat"]):
				b.set_material(id, int(e["mat"]))
			b.set_hp(id, float(e["hp"]))


func _on_pieces_gone(keys: Array) -> void:
	var b: BuildingGrid = session.building
	for k: Variant in keys:
		var id: int = b.id_at(k)
		if id != -1:
			b.remove_piece(id)


func _exit_tree() -> void:
	if Net.client != null and Net.client.inventory_received.is_connected(_on_inventory):
		Net.client.inventory_received.disconnect(_on_inventory)
		Net.client.nodes_received.disconnect(_on_nodes)
		Net.client.pieces_received.disconnect(_on_pieces)
		Net.client.pieces_removed.disconnect(_on_pieces_gone)
