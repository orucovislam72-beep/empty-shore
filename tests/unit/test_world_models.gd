extends GutTest
## Модели вместо процедурных заглушек: инструменты в руке, животные, ящики, постройки, костёр и верстак —
## файлы CC0 на месте, грузятся без текстур, вписаны в прежние габариты (столкновения не меняются), одна поверхность,
## в бюджете треугольников. Источники — в CREDITS.md.

const SURVIVAL: Array[String] = ["tool-axe", "tool-axe-upgraded", "tool-pickaxe", "tool-pickaxe-upgraded", "box-large",
	"chest", "barrel", "workbench", "campfire-pit", "bedroll", "bedroll-frame", "fence-fortified", "floor"]
const ANIMALS: Array[String] = ["deer", "wolf", "bear"]


func _aabb(m: Mesh) -> AABB:
	return m.get_aabb()


func _tris(m: Mesh) -> int:
	var n: int = 0
	for si: int in m.get_surface_count():
		var idx: PackedInt32Array = m.surface_get_arrays(si)[Mesh.ARRAY_INDEX]
		n += idx.size() / 3
	return n


func test_survival_models_load_without_textures() -> void:
	for name: String in SURVIVAL:
		var path: String = "res://assets/models/survival/%s.glb" % name
		assert_true(ResourceLoader.exists(path), "нет файла %s" % path)
		var scene: PackedScene = load(path) as PackedScene
		assert_not_null(scene, path)
		if scene == null:
			continue
		var root: Node = scene.instantiate()
		var meshes: Array = []
		WorldMeshes._collect_meshes(root, Transform3D.IDENTITY, meshes)
		root.free()
		assert_gt(meshes.size(), 0, path)
		for part: Array in meshes:
			var mesh: Mesh = part[0]
			for si: int in mesh.get_surface_count():
				var mat: BaseMaterial3D = mesh.surface_get_material(si) as BaseMaterial3D
				if mat != null:
					assert_null(mat.albedo_texture, "%s: текстура должна быть переведена в цвета" % path)


func test_animals_are_models_in_budget() -> void:
	# Прежние процедурные животные — 6–8 коробок (до ~100 треугольников); модели — сотни, но до 1500.
	var heights: Dictionary = {"deer": [1.3, 2.3], "wolf": [0.7, 1.4], "bear": [1.1, 2.0]}
	for id: String in ANIMALS:
		assert_true(ResourceLoader.exists("res://assets/models/animals/%s.glb" % id), id)
		var m: Mesh = WorldMeshes.get_mesh(id)
		assert_eq(m.get_surface_count(), 1, "%s: одна поверхность — один draw call на вид" % id)
		var tris: int = _tris(m)
		assert_gt(tris, 200, "%s: модель, а не коробки" % id)
		assert_lt(tris, 1500, "%s: бюджет треугольников" % id)
		var box: AABB = _aabb(m)
		assert_almost_eq(box.position.y, 0.0, 0.02, "%s: лапы на земле" % id)
		assert_between(box.size.y, float(heights[id][0]), float(heights[id][1]), "%s: высота" % id)
		assert_gt(box.size.z, box.size.x, "%s: тело вдоль +Z" % id)


func test_crates_and_barrel_keep_footprint() -> void:
	for id: String in ["crate", "crate_military"]:
		var box: AABB = _aabb(WorldMeshes.get_mesh(id))
		assert_almost_eq(box.size.x, 1.0, 0.02, id)
		assert_almost_eq(box.size.y, 0.7, 0.02, id)
		assert_almost_eq(box.size.z, 0.7, 0.02, id)
		assert_gt(_tris(WorldMeshes.get_mesh(id)), 40, "%s: модель Survival Kit" % id)
	var barrel: AABB = _aabb(WorldMeshes.get_mesh("barrel"))
	assert_almost_eq(barrel.size.y, 1.0, 0.02)
	assert_gt(_tris(WorldMeshes.get_mesh("barrel")), 200)


func test_held_tools_use_models() -> void:
	for id: String in ["stone_axe", "metal_axe", "stone_pickaxe", "metal_pickaxe"]:
		var m: ArrayMesh = HeldItemView.make_tool_mesh(id)
		assert_eq(m.get_surface_count(), 1, id)
		assert_gt(_tris(m), 60, "%s: модель, а не два примитива" % id)
		var box: AABB = m.get_aabb()
		assert_almost_eq(box.size.y, HeldItemView.TOOL_LENGTH, 0.01, id)
		assert_almost_eq(box.position.y, HeldItemView.TOOL_BASE.y, 0.01, id)


func test_deployables_use_models_with_old_footprint() -> void:
	var view: DeployableView = DeployableView.new()
	add_child_autofree(view)
	var chest: AABB = view._mesh("storage_box").get_aabb()
	# Тело ящика — коробка 1,0 × 0,7 × 0,6: модель вписана в неё.
	assert_almost_eq(chest.size.x, 1.0, 0.02)
	assert_almost_eq(chest.size.y, 0.7, 0.02)
	assert_almost_eq(chest.size.z, 0.6, 0.02)
	var bed: AABB = view._mesh("bed").get_aabb()
	assert_almost_eq(bed.size.x, 1.0, 0.02)
	assert_almost_eq(bed.size.z, 2.0, 0.02)
	for key: String in ["campfire_base", "workbench", "storage_box", "sleeping_bag", "bed"]:
		var m: Mesh = view._mesh(key)
		assert_eq(m.get_surface_count(), 1, key)
		assert_gt(_tris(m), 80, "%s: модель Survival Kit" % key)


func test_building_pieces_use_models_in_collision_box() -> void:
	var grid: BuildingGrid = BuildingGrid.new(BuildingDefs.load_default(), TerrainMath.new(1, 0.0), -10.0)
	var view: BuildingView = BuildingView.new()
	add_child_autofree(view)
	view.bind(grid)
	var d: BuildingDefs = grid.defs
	var wall: AABB = view.mesh_for("wall").get_aabb()
	assert_almost_eq(wall.size.x, d.grid, 0.02)
	assert_almost_eq(wall.size.y, d.wall_h, 0.02)
	assert_almost_eq(wall.size.z, d.wall_t, 0.02)
	assert_gt(_tris(view.mesh_for("wall")), 100, "стена — частокол из модели")
	var door: AABB = view.mesh_for("door").get_aabb()
	assert_almost_eq(door.size.y, d.doorway_h - 0.02, 0.02)
	for type: String in ["foundation", "floor", "wall", "doorway", "roof", "door"]:
		var m: Mesh = view.mesh_for(type)
		assert_eq(m.get_surface_count(), 1, type)
		assert_lt(_tris(m), 1000, "%s: бюджет треугольников" % type)


func test_credits_list_new_models() -> void:
	var text: String = FileAccess.get_file_as_string("res://CREDITS.md")
	for s: String in ["Survival Kit", "Animal Pack Vol.2", "Deer Low Poly", "White Bear (Low poly)", "bake_colormap.py"]:
		assert_true(text.contains(s), "нет записи в CREDITS.md: %s" % s)
