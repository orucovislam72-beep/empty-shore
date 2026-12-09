extends GutTest
## Этап 5: урон по постройкам по правилам материалов, взрывчатка, чертежи, баланс экономики
## (на реальных данных из data/), и подрыв постройки через авторитетный сервер.

const FEET: Vector3 = Vector3(3.0, 0.25, 7.0)

var s: SurvivalSession
var hy: int


func _new_session() -> SurvivalSession:
	var t: TerrainMath = TerrainMath.new(1, 0.0)
	var ses: SurvivalSession = SurvivalSession.new()
	ses.setup(ItemDB.load_default(), t, ResourceField.new(), -10.0, {
		"game": JsonData.load_dict(SurvivalSession.GAME_CFG_PATH),
		"recipes": JsonData.load_dict(Crafting.DEFAULT_PATH),
		"survival": JsonData.load_dict(SurvivalStats.DEFAULT_PATH),
		"day_night": JsonData.load_dict(DayNightCycle.DEFAULT_PATH),
		"deployables": JsonData.load_dict(Deployables.DEFAULT_PATH),
		"building": JsonData.load_dict(BuildingDefs.DEFAULT_PATH),
	})
	return ses


func before_each() -> void:
	s = _new_session()
	hy = s.building.foundation_hy(0, 0)


## Стена на северной стороне клетки (0,0) материала mat; игрок стоит к югу и смотрит на неё.
func _wall(mat: int) -> int:
	s.building.add_piece("foundation", 1, Vector4i(0, 0, hy, BuildingGrid.Slot.CELL), 0, "owner")
	var key: Vector4i = BuildingGrid.edge_key(0, 0, hy, 0, false)
	var id: int = s.building.add_piece("wall", mat, key, 0, "owner")
	assert_true(s.building.is_alive(id))
	return id


func _aim_at(id: int, dist: float) -> Array:
	var c: Vector3 = s.building.piece_aabb(id).get_center()
	var dir: Vector3 = Vector3(0, 0, -1) if s.building.along_x(s.building.p_key[id].w) else Vector3(-1, 0, 0)
	var eye: Vector3 = c - dir * dist
	s.set_player_pose(eye - Vector3(0, 1.65, 0), 0.0, 0.0)
	s.set_look_ray(eye, dir)
	return [eye, dir]


func test_damage_rules_by_material_from_data() -> void:
	var d: BuildingDefs = s.building.defs
	assert_gt(d.damage_mult(0, "melee"), 0.0, "дерево рубится")
	assert_eq(d.damage_mult(2, "melee"), 0.0, "металл ударом не взять")
	assert_eq(d.damage_mult(2, "projectile"), 0.0)
	for m: int in 3:
		assert_gt(d.damage_mult(m, "explosive"), 0.0, "взрывчатка берёт любой материал")
	assert_lt(d.damage_mult(1, "melee"), d.damage_mult(0, "melee"), "камень крепче дерева")
	assert_eq(d.damage_mult(9, "melee"), 0.0, "чужой материал — без урона")


func test_melee_damages_wood_but_not_metal() -> void:
	var id: int = _wall(0)
	s.inventory.add("stone_axe", 1)

	s.active_slot = 0
	var r: Array = _aim_at(id, 1.5)
	var hp0: float = s.building.p_hp[id]
	s.melee(r[0], r[1])
	var exp_hp: float = hp0 - s.items.melee_damage(s.active_item()) * s.building.defs.damage_mult(0, "melee")
	assert_almost_eq(s.building.p_hp[id], exp_hp, 0.01, "урон по дереву с множителем материала")
	s.building.set_material(id, 2)
	var hp_metal: float = s.building.p_hp[id]
	s.melee(r[0], r[1])
	assert_eq(s.building.p_hp[id], hp_metal, "металлическую стену ударом не повредить")


func test_blueprint_unlocks_recipe_and_is_saved() -> void:
	assert_true(s.crafting.needs_blueprint("explosive_charge"))

	s.inventory.add("gunpowder", 40)
	s.inventory.add("metal", 20)
	s.inventory.add("hide", 4)
	assert_eq(s.crafting.check("explosive_charge", s.inventory, PackedStringArray(["workbench_1"])), Crafting.Check.NEED_BLUEPRINT)
	s.inventory.clear_all()
	s.inventory.add("bp_explosive_charge", 1)
	s.active_slot = 0
	assert_eq(s.primary_kind(), SurvivalSession.Primary.LEARN)
	assert_eq(s.primary(Vector3.UP, Vector3.FORWARD, Vector3.ZERO, 0.0), SurvivalSession.Primary.LEARN)
	assert_eq(s.inventory.count_of("bp_explosive_charge"), 0, "чертёж израсходован")
	assert_true(s.crafting.is_known("explosive_charge"))
	s.inventory.add("gunpowder", 40)
	s.inventory.add("metal", 20)
	s.inventory.add("hide", 4)
	assert_eq(s.crafting.check("explosive_charge", s.inventory, PackedStringArray(["workbench_1"])), Crafting.Check.OK)
	# Сохранение игрока хранит изученное.
	var d: Dictionary = s.player_to_dict()
	var s2: SurvivalSession = _new_session()
	s2.player_from_dict(JSON.parse_string(JSON.stringify(d)))
	assert_true(s2.crafting.is_known("explosive_charge"), "чертёж сохраняется")
	# Повторно изучить нельзя — чертёж не тратится.
	s.inventory.clear_all()
	s.inventory.add("bp_explosive_charge", 1)
	assert_eq(s.primary(Vector3.UP, Vector3.FORWARD, Vector3.ZERO, 0.0), SurvivalSession.Primary.NONE)
	assert_eq(s.inventory.count_of("bp_explosive_charge"), 1)


func test_explosive_charge_breaks_stone_wall_in_two() -> void:
	var id: int = _wall(1)
	s.inventory.add("explosive_charge", 2)
	s.active_slot = 0
	var r: Array = _aim_at(id, 1.5)
	assert_eq(s.primary_kind(), SurvivalSession.Primary.PLANT)
	assert_eq(s.primary(r[0], r[1], Vector3.ZERO, 0.0), SurvivalSession.Primary.PLANT)
	assert_eq(s.charges_count(), 1)
	assert_eq(s.inventory.count_of("explosive_charge"), 1)
	var hp0: float = s.building.p_hp[id]
	s.tick_player(1.0)
	assert_eq(s.building.p_hp[id], hp0, "до срабатывания запала урона нет")
	s.tick_player(5.0)
	assert_eq(s.charges_count(), 0)
	assert_true(s.building.is_alive(id), "камень держит один заряд")
	assert_lt(s.building.p_hp[id], hp0)
	s.tick_player(1.0)  # перезарядка основной кнопки
	assert_eq(s.primary(r[0], r[1], Vector3.ZERO, 0.0), SurvivalSession.Primary.PLANT)
	s.tick_player(6.0)
	assert_false(s.building.is_alive(id), "второй заряд рушит каменную стену")


func test_plant_needs_piece_in_reach() -> void:
	s.inventory.add("explosive_charge", 1)
	s.active_slot = 0
	assert_eq(s.primary(Vector3(0, 50, 0), Vector3.UP, Vector3.ZERO, 0.0), SurvivalSession.Primary.NONE)
	assert_eq(s.inventory.count_of("explosive_charge"), 1, "без цели заряд не тратится")


## Баланс: рейд дороже постройки (в руде), и число зарядов на стену растёт с материалом.
func test_economy_raid_costs_more_than_wall() -> void:
	var cr: Crafting = s.crafting
	var ex: Dictionary = s.items.explosive("explosive_charge")
	var d: BuildingDefs = s.building.defs
	var powder_ore: float = float(cr.ingredients("gunpowder")["metal_ore"]) / float(cr.recipe("gunpowder")["count"])
	var metal_ore: float = float(cr.ingredients("metal")["metal_ore"])
	var ing: Dictionary = cr.ingredients("explosive_charge")
	var charge_ore: float = float(ing["gunpowder"]) * powder_ore + float(ing["metal"]) * metal_ore
	var prev: int = 0
	for m: int in 3:
		var hp: float = d.max_hp("wall", m)
		var n: int = int(ceil(hp / (float(ex["damage"]) * d.damage_mult(m, "explosive"))))
		assert_true(n >= prev, "зарядов на стену не меньше, чем у слабого материала")
		prev = n
	var metal_wall: Dictionary = d.cost("wall", 2)
	var n_metal: int = int(ceil(d.max_hp("wall", 2) / (float(ex["damage"]) * d.damage_mult(2, "explosive"))))
	assert_gt(charge_ore * n_metal, float(metal_wall["metal"]) * metal_ore, "подрыв металлической стены дороже её постройки")


func test_explosive_through_server_destroys_piece_for_everyone() -> void:
	var tcfg: Dictionary = JsonData.load_dict("res://tests/data/small_map.json")
	var terrain: TerrainMath = TerrainMath.from_config(tcfg)
	var water: float = JsonData.get_float(tcfg, "water_level", -4.0)
	var field: ResourceField = ResourceField.generate(JsonData.load_dict(ResourceField.DEFAULT_PATH), terrain, 128.0, water)
	var w: ServerWorld = ServerWorld.new(SurvivalSession.create(terrain, field, water), JsonData.load_dict(NetProtocol.CONFIG_PATH), JsonData.load_dict(PlayerController.CONFIG_PATH))
	w.handle_packet(10, NetProtocol.hello("00000000000000a1"))
	w.handle_packet(11, NetProtocol.hello("00000000000000b2"))
	var a: SurvivalSession = (w.players[10] as ServerWorld.Player).session
	var b: SurvivalSession = (w.players[11] as ServerWorld.Player).session
	a.inventory.add("wood", 500)
	var feet: Vector3 = a.player_position
	var pitch: float = asin(Vector3(0.0, -0.45, -1.0).normalized().y)
	a.set_player_pose(feet, 0.0, pitch)
	a.set_look_ray(w.movement.eye_of(feet), w.movement.look_dir(0.0, pitch))
	var pl: BuildingGrid.Placement = BuildingGrid.Placement.new()
	a.build_suggest("foundation", 0, 0, pl)
	assert_true(pl.is_valid())
	var ti: int = w.master.building.defs.piece_order.find("foundation")
	w.handle_packet(10, NetProtocol.action(1, NetProtocol.Act.BUILD_PLACE, 0.0, pitch, 0, "", {"type": ti, "mat": 0, "key": pl.key, "rot": 0}))
	assert_eq(w.master.building.count(), 1)
	w.tick()
	w.outbox.clear()
	# Чужой игрок встаёт туда же, закладывает заряд — сервер считает урон сам.
	b.player_position = feet
	b.inventory.clear_all()
	b.inventory.add("explosive_charge", 1)
	b.select_slot(0)
	w.handle_packet(11, NetProtocol.action(2, NetProtocol.Act.PRIMARY, 0.0, pitch))
	assert_eq(b.charges_count(), 1, "сервер принял закладку")
	for i: int in 120:
		w.tick()
	assert_eq(w.master.building.count(), 0, "деревянный фундамент разрушен одним зарядом")
	var gone: int = 0
	for e: Array in w.outbox:
		if int(e[0]) == 10 and int(NetProtocol.decode(e[1]).get("t", -1)) == NetProtocol.Msg.PIECES_GONE:
			gone += 1
	assert_eq(gone, 1, "владелец получил удаление детали")
