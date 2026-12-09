extends GutTest
## Дымовые тесты игровой сцены: ландшафт строится в потоке, персонаж стоит на земле,
## сессия выживания работает в сцене (удар по дереву → дерево в инвентаре),
## сохранение и «Продолжить» восстанавливают состояние.

var _scene: Node


func before_all() -> void:
	# Отдельная папка: тесты не трогают сохранения игрока.
	SaveGame.save_dir = "user://test_saves/scene"


func after_all() -> void:
	SaveGame.delete_slot(SaveGame.MAIN_SLOT)
	SaveGame.save_dir = SaveGame.SAVE_DIR


func after_each() -> void:
	if is_instance_valid(_scene):
		_scene.queue_free()
	get_tree().paused = false
	SaveGame.continue_requested = false
	await wait_physics_frames(2)


func _start_game() -> Node:
	_scene = (load("res://scenes/main/game.tscn") as PackedScene).instantiate()
	add_child(_scene)
	await wait_until(func() -> bool: return _scene.get("session") != null and bool(_scene.call("is_world_ready")), 20.0)
	return _scene


func test_game_scene_builds_terrain_and_player_lands() -> void:
	await _start_game()
	var terrain: WorldStreamer = _scene.get_node("World")
	assert_true(terrain.is_built, "раскладка мира построена")
	assert_gt(terrain.resource_field.size(), 3000, "ресурсные узлы расставлены по всему острову")
	assert_gt(terrain.loaded_count(), 0, "чанки вокруг игрока подгружены")
	var player: PlayerController = _scene.get_node("Player")
	await wait_physics_frames(90)
	assert_true(player.is_on_floor(), "персонаж стоит на земле")
	var ground_y: float = terrain.height_at(player.global_position.x, player.global_position.z)
	assert_almost_eq(player.global_position.y, ground_y, 0.5)


func test_pause_toggles_tree_pause() -> void:
	_scene = (load("res://scenes/main/game.tscn") as PackedScene).instantiate()
	add_child(_scene)
	await wait_process_frames(2)
	Events.pause_requested.emit()
	assert_true(get_tree().paused)
	Events.pause_requested.emit()
	assert_false(get_tree().paused, "повторный сигнал закрывает паузу")


func test_gather_in_scene_then_save_and_continue() -> void:
	SaveGame.delete_slot(SaveGame.MAIN_SLOT)
	await _start_game()
	var session: SurvivalSession = _scene.get("session")
	var player: PlayerController = _scene.get_node("Player")
	await wait_physics_frames(30)
	# Ставим игрока перед ближайшим к точке высадки деревом и смотрим на него.
	var f: ResourceField = session.resources
	var tree: int = -1
	var sp: Vector3 = session.spawn_point
	for i: int in f.size():
		if f.item_of(i) == "wood" and (tree == -1 or f.positions[i].distance_to(sp) < f.positions[tree].distance_to(sp)):
			tree = i
	var c: Vector3 = f.hit_center(tree)
	var stand: Vector3 = f.positions[tree] + Vector3(0.0, 0.0, 2.0)
	stand.y = session.terrain.height_at(stand.x, stand.z)
	await _teleport(stand + Vector3(0.0, 0.3, 0.0))
	player.set_look(0.0, 0.0)
	await wait_physics_frames(20)
	var cam: Camera3D = _scene.get_node("Player/Head/Camera")
	var dir: Vector3 = (c - cam.global_position).normalized()
	player.set_look(atan2(-dir.x, -dir.z), asin(clampf(dir.y, -1.0, 1.0)))
	await wait_process_frames(2)
	Input.action_press("attack")
	await wait_seconds(2.0)
	Input.action_release("attack")
	assert_gt(session.inventory.count_of("wood"), 0, "удар по дереву в сцене добывает дерево")
	var wood: int = session.inventory.count_of("wood")
	# Сохранение и продолжение.
	_scene.call("_save_now")
	assert_true(SaveGame.has_slot(SaveGame.MAIN_SLOT))
	_scene.queue_free()
	await wait_process_frames(2)
	SaveGame.continue_requested = true
	await _start_game()
	var s2: SurvivalSession = _scene.get("session")
	assert_eq(s2.inventory.count_of("wood"), wood, "дерево сохранилось")
	assert_lt(s2.resources.remaining[tree], s2.resources.stock_of(tree), "запас дерева сохранился")
	var p2: PlayerController = _scene.get_node("Player")
	assert_almost_eq(p2.global_position.x, stand.x, 1.0, "игрок там же")
	SaveGame.delete_slot(SaveGame.MAIN_SLOT)


func test_inventory_screen_opens_and_crafts() -> void:
	SaveGame.delete_slot(SaveGame.MAIN_SLOT)
	await _start_game()
	var session: SurvivalSession = _scene.get("session")
	session.inventory.add("wood", 40)
	session.inventory.add("stone", 15)
	var inv_screen: InventoryScreen = _scene.get_node("InventoryScreen")
	_scene.call("_toggle_inventory")
	assert_true(inv_screen.is_open())
	inv_screen.call("_on_craft", "stone_axe")
	assert_eq(session.crafting.queue.size(), 1, "топор в очереди")
	await wait_seconds(4.5)
	assert_eq(session.inventory.count_of("stone_axe"), 1, "топор сделан, пока открыт экран")
	_scene.call("_toggle_inventory")
	assert_false(inv_screen.is_open())


func test_inventory_tap_tap_and_drop_move_items() -> void:
	SaveGame.delete_slot(SaveGame.MAIN_SLOT)
	await _start_game()
	var session: SurvivalSession = _scene.get("session")
	session.inventory.add("wood", 10)
	var from: int = Inventory.BACKPACK_START
	assert_eq(session.inventory.slot_id(from), "wood")
	var inv_screen: InventoryScreen = _scene.get_node("InventoryScreen")
	_scene.call("_toggle_inventory")
	# «Нажми-нажми»: выбрать предмет, затем пустую ячейку быстрой панели.
	inv_screen.call("_on_slot_tapped", from)
	inv_screen.call("_on_slot_tapped", 3)
	assert_eq(session.inventory.slot_id(3), "wood", "перенос нажатиями")
	# Перетаскивание: проверки ячейки-приёмника и сам перенос.
	var target: InventorySlot = null
	for n: Node in inv_screen.find_children("*", "InventorySlot", true, false):
		if (n as InventorySlot).slot == Inventory.EQUIP_START:
			target = n
	assert_not_null(target)
	assert_false(target.call("_can_drop_data", Vector2.ZERO, {"inv_slot": 3}), "дерево не надеть на голову")
	var back: InventorySlot = null
	for n: Node in inv_screen.find_children("*", "InventorySlot", true, false):
		if (n as InventorySlot).slot == from + 5:
			back = n
	assert_true(back.call("_can_drop_data", Vector2.ZERO, {"inv_slot": 3}))
	back.call("_drop_data", Vector2.ZERO, {"inv_slot": 3})
	assert_eq(session.inventory.slot_id(from + 5), "wood", "перенос перетаскиванием")
	_scene.call("_toggle_inventory")

## Подгрузка чанков на ходу: персонаж бежит 12 м/с через несколько чанков, главный поток тратит на постройку
## чанков не больше бюджета budget_ms (2 мс) за кадр. Цикл проверяет время перед каждым шагом, поэтому кадр
## может превысить бюджет не больше чем на один шаг. Замер — на машине, где идут тесты (не телефон).
func test_streaming_while_running_stays_in_frame_budget() -> void:
	await _start_game()
	var w: WorldStreamer = _scene.get_node("World")
	var p: PlayerController = _scene.get_node("Player")
	var start: Vector3 = p.global_position
	await wait_physics_frames(30)
	w.reset_stats()
	var steps0: int = w.steps_done
	var dt: float = 1.0 / 60.0
	for f: int in 600:
		var x: float = start.x + 12.0 * dt * float(f)
		p.global_position = Vector3(x, w.height_at(x, start.z - 40.0) + 0.1, start.z - 40.0)
		await wait_physics_frames(1)
	var worst_ms: float = w.worst_frame_us / 1000.0
	var step_ms: float = w.worst_step_us / 1000.0
	gut.p("подгрузка на бегу: шагов %d, худший кадр %.2f мс, худший шаг %.2f мс, чанков загружено %d" % [w.steps_done - steps0, worst_ms, step_ms, w.loaded_count()])
	assert_gt(w.steps_done - steps0, 0, "на бегу чанки достраивались")
	assert_lte(worst_ms, 2.0 + step_ms + 0.05, "бюджет кадра: 2 мс + не больше одного шага")


## Перенести персонажа в pos, дождавшись подгрузки чанка со столкновениями (рельеф и деревья).
func _teleport(pos: Vector3) -> void:
	var p: PlayerController = _scene.get_node("Player")
	p.deactivate()
	p.global_position = pos
	var w: WorldStreamer = _scene.get_node("World")
	await wait_until(func() -> bool: return w.is_collision_ready(pos) and w.colliders_ready(pos), 15.0)
	p.activate_at(pos)
