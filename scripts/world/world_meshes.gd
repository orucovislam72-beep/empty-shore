class_name WorldMeshes
extends RefCounted
## Low-poly модели мира. Деревья, камни, руда и кусты — модели Kenney Nature Kit (CC0, assets/models/nature),
## ящики и бочки — Kenney Survival Kit (CC0, assets/models/survival), олень, волк и медведь — CC0-модели с OpenGameArt
## (assets/models/animals), см. CREDITS.md; остальное — процедурные модели из примитивов. Каждая модель сводится в одну поверхность
## с цветами вершин и общим материалом: один draw call на MultiMesh. Модели строятся один раз и кэшируются.

static var _cache: Dictionary = {}
static var _material: StandardMaterial3D


## Общий материал «цвет из вершин».
static func vertex_material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.roughness = 1.0
	return _material


## Сборщик одной поверхности из примитивов с цветом.
class Builder:
	var verts: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var colors: PackedColorArray = PackedColorArray()
	var indices: PackedInt32Array = PackedInt32Array()

	func add(pm: PrimitiveMesh, xf: Transform3D, color: Color) -> void:
		add_arrays(pm.get_mesh_arrays(), xf, color)

	## Поверхность из массивов Mesh (примитив или модель) одним цветом; без индексов — по треугольникам подряд.
	func add_arrays(arrs: Array, xf: Transform3D, color: Color) -> void:
		var v: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = arrs[Mesh.ARRAY_NORMAL]
		var idx: PackedInt32Array = PackedInt32Array()
		if arrs[Mesh.ARRAY_INDEX] != null:
			idx = arrs[Mesh.ARRAY_INDEX]
		if idx.is_empty():
			idx.resize(v.size())
			for k: int in v.size():
				idx[k] = k
		var base: int = verts.size()
		var nb: Basis = xf.basis.inverse().transposed()
		for i: int in v.size():
			verts.append(xf * v[i])
			normals.append((nb * n[i]).normalized())
			colors.append(color)
		for i: int in idx.size():
			indices.append(base + idx[i])

	func commit() -> ArrayMesh:
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh: ArrayMesh = ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, WorldMeshes.vertex_material())
		return mesh


static func get_mesh(id: String) -> Mesh:
	if _cache.has(id):
		return _cache[id]
	var m: Mesh
	match id:
		"tree":
			m = _model(MODEL_TREE, Vector3(2.8, 6.0, 2.8), TREE_COLORS, "")
			if m == null:
				m = _tree()
		"rock":
			m = _model(MODEL_ROCK, Vector3(2.2, 1.25, 2.1), ROCK_COLORS, "")
			if m == null:
				m = _rock(Color(0.5, 0.5, 0.52), Color(0.0, 0.0, 0.0, 0.0))
		"ore":
			m = _model(MODEL_ORE, Vector3(2.2, 1.1, 1.9), ORE_COLORS, "crystals")
			if m == null:
				m = _rock(Color(0.42, 0.38, 0.35), Color(0.85, 0.55, 0.22))
		"bush":
			m = _model(MODEL_BUSH, Vector3(1.5, 0.95, 1.5), BUSH_COLORS, "berries")
			if m == null:
				m = _bush()
		"crate":
			m = _model(MODEL_CRATE, Vector3(1.0, 0.7, 0.7), CRATE_COLORS, "", YAW_90)
			if m == null:
				m = _crate(Color(0.55, 0.38, 0.22), Color(0.38, 0.25, 0.14))
		"crate_military":
			m = _model(MODEL_CRATE, Vector3(1.0, 0.7, 0.7), CRATE_MILITARY_COLORS, "", YAW_90)
			if m == null:
				m = _crate(Color(0.33, 0.4, 0.27), Color(0.22, 0.27, 0.18))
		"barrel":
			m = _model(MODEL_BARREL, Vector3(0.74, 1.0, 0.74), BARREL_COLORS, "")
			if m == null:
				m = _barrel()
		"bag":
			m = _bag()
		"deer":
			m = _animal(MODEL_DEER, 1.75, DEER_COLORS, Basis.IDENTITY)
			if m == null:
				m = _quadruped(Color(0.55, 0.38, 0.24), Vector3(0.45, 0.55, 1.3), 0.95, 0.75, true)
		"wolf":
			m = _animal(MODEL_WOLF, 1.5, WOLF_COLORS, Basis(Vector3.UP, -PI * 0.5))
			if m == null:
				m = _quadruped(Color(0.45, 0.45, 0.47), Vector3(0.36, 0.4, 1.1), 0.6, 0.5, false)
		"bear":
			m = _animal(MODEL_BEAR, 2.3, BEAR_COLORS, Basis(Vector3.UP, PI))
			if m == null:
				m = _quadruped(Color(0.3, 0.21, 0.15), Vector3(0.9, 0.85, 1.8), 0.75, 0.6, false)
		"arrow":
			m = _arrow()
		"grass":
			m = _grass()
		_:
			push_error("WorldMeshes: нет модели %s" % id)
			m = BoxMesh.new()
	_cache[id] = m
	return m


# --- Модели Kenney Nature Kit (CC0) ------------------------------------------------------

const MODEL_TREE: String = "res://assets/models/nature/tree_pineSmallC.glb"
const MODEL_ROCK: String = "res://assets/models/nature/stone_largeD.glb"
const MODEL_ORE: String = "res://assets/models/nature/stone_largeF.glb"
const MODEL_BUSH: String = "res://assets/models/nature/plant_bushDetailed.glb"
## Цвета по имени материала модели (начало имени): палитра игры вместо цветов пака.
const TREE_COLORS: Dictionary = {"wood": Color(0.4, 0.27, 0.18), "leafs": Color(0.2, 0.4, 0.25)}
const ROCK_COLORS: Dictionary = {"stone": Color(0.53, 0.53, 0.55), "_default": Color(0.44, 0.44, 0.47)}
const ORE_COLORS: Dictionary = {"stone": Color(0.43, 0.39, 0.36), "_default": Color(0.85, 0.55, 0.22)}
const BUSH_COLORS: Dictionary = {"grass": Color(0.24, 0.44, 0.23)}


# --- Модели Kenney Survival Kit (CC0) и животные (CC0) ---------------------------------
# Survival Kit переведён с текстуры-палитры на материалы по цвету (tools/assets/bake_colormap.py):
# имена материалов — полосы палитры Kenney (clay — светлое дерево, tan — светлые доски, steel — металл и т. д.).

const MODEL_CRATE: String = "res://assets/models/survival/box-large.glb"
const MODEL_BARREL: String = "res://assets/models/survival/barrel.glb"
const MODEL_DEER: String = "res://assets/models/animals/deer.glb"
const MODEL_WOLF: String = "res://assets/models/animals/wolf.glb"
const MODEL_BEAR: String = "res://assets/models/animals/bear.glb"
const YAW_90: Basis = Basis(Vector3(0.0, 0.0, -1.0), Vector3(0.0, 1.0, 0.0), Vector3(1.0, 0.0, 0.0))
const CRATE_COLORS: Dictionary = {"clay": Color(0.55, 0.38, 0.22), "tan": Color(0.38, 0.25, 0.14)}
const CRATE_MILITARY_COLORS: Dictionary = {"clay": Color(0.33, 0.4, 0.27), "tan": Color(0.22, 0.27, 0.18)}
const BARREL_COLORS: Dictionary = {"red": Color(0.27, 0.42, 0.5), "steel": Color(0.2, 0.22, 0.24)}
const DEER_COLORS: Dictionary = {"deer_skin": Color(0.55, 0.38, 0.24), "deer_horn": Color(0.85, 0.8, 0.68), "Deer_hoaves": Color(0.16, 0.12, 0.1)}
const WOLF_COLORS: Dictionary = {"Wolf": Color(0.45, 0.45, 0.47)}
const BEAR_COLORS: Dictionary = {"Material": Color(0.3, 0.21, 0.15)}


## Животное: модель с сохранёнными пропорциями, длина тела length (м) вдоль +Z (голова вперёд), лапы в нуле.
static func _animal(path: String, length: float, palette: Dictionary, rot: Basis) -> ArrayMesh:
	var b: Builder = Builder.new()
	if not add_model(b, path, Vector3(0.0, 0.0, length), palette, rot):
		return null
	return b.commit()


## Модель из файла, вписанная в габарит size (основание в нуле); null, если файла нет (тогда процедурная замена).
## extra: "berries" — ягоды на кусте, "crystals" — кристаллы руды, "" — без деталей. rot — поворот модели до вписывания.
static func _model(path: String, size: Vector3, palette: Dictionary, extra: String, rot: Basis = Basis.IDENTITY) -> ArrayMesh:
	var b: Builder = Builder.new()
	if not add_model(b, path, size, palette, rot):
		return null
	match extra:
		"berries":
			_berries(b, size)
		"crystals":
			_ore_crystals(b, size)
	return b.commit()


## Добавляет все поверхности модели (glb) в Builder: цвет из палитры по имени материала, масштаб под size.
## Нулевая ось в size — масштаб по ней как у остальных (пропорции сохраняются); rot — поворот до вписывания;
## place — куда поставить вписанную модель (центр основания в начале координат place).
static func add_model(b: Builder, path: String, size: Vector3, palette: Dictionary, rot: Basis = Basis.IDENTITY, place: Transform3D = Transform3D.IDENTITY) -> bool:
	if not ResourceLoader.exists(path):
		push_warning("WorldMeshes: нет модели %s" % path)
		return false
	var scene: PackedScene = load(path) as PackedScene
	if scene == null:
		return false
	var root: Node = scene.instantiate()
	var parts: Array = []
	_collect_meshes(root, Transform3D(rot, Vector3.ZERO), parts)
	root.free()
	if parts.is_empty():
		return false
	var lo: Vector3 = Vector3.INF
	var hi: Vector3 = -Vector3.INF
	for part: Array in parts:
		var aabb: AABB = (part[1] as Transform3D) * (part[0] as Mesh).get_aabb()
		lo = lo.min(aabb.position)
		hi = hi.max(aabb.end)
	var ext: Vector3 = (hi - lo).max(Vector3(0.001, 0.001, 0.001))
	var center: Vector3 = Vector3((lo.x + hi.x) * 0.5, lo.y, (lo.z + hi.z) * 0.5)
	var k: Vector3 = size / ext
	var uniform: float = maxf(maxf(k.x, k.y), k.z)
	for i: int in 3:
		if size[i] <= 0.0:
			k[i] = uniform
	var fit: Transform3D = place * Transform3D(Basis.from_scale(k), Vector3.ZERO) * Transform3D(Basis.IDENTITY, -center)
	for part: Array in parts:
		var mesh: Mesh = part[0]
		var xf: Transform3D = fit * (part[1] as Transform3D)
		for si: int in mesh.get_surface_count():
			b.add_arrays(mesh.surface_get_arrays(si), xf, _surface_color(mesh, si, palette))
	return true


static func _collect_meshes(n: Node, xf: Transform3D, out: Array) -> void:
	var t: Transform3D = xf
	if n is Node3D:
		t = xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		out.append([(n as MeshInstance3D).mesh, t])
	for c: Node in n.get_children():
		_collect_meshes(c, t, out)


static func _surface_color(mesh: Mesh, si: int, palette: Dictionary) -> Color:
	var mat: Material = mesh.surface_get_material(si)
	var mat_name: String = mat.resource_name if mat != null else ""
	for key: String in palette:
		if mat_name.begins_with(key):
			return palette[key]
	if mat is BaseMaterial3D:
		return (mat as BaseMaterial3D).albedo_color
	return Color(0.5, 0.5, 0.5)


## Ягоды на кусте.
static func _berries(b: Builder, size: Vector3) -> void:
	var berry: SphereMesh = _sphere(0.11, 0.22, 5, 2)
	var h: float = size.y
	for p: Vector3 in [Vector3(0.42, 0.55, 0.3), Vector3(-0.38, 0.62, 0.28), Vector3(0.05, 0.7, -0.45), Vector3(-0.15, 0.9, 0.05), Vector3(0.3, 0.45, -0.35)]:
		b.add(berry, Transform3D(Basis.IDENTITY, Vector3(p.x, p.y * h, p.z)), Color(0.72, 0.17, 0.22))


## Кристаллы руды, торчащие из камня.
static func _ore_crystals(b: Builder, size: Vector3) -> void:
	var crystal: CylinderMesh = _cyl(0.0, 0.16, 0.45, 4)
	crystal.cap_top = false
	for p: Vector3 in [Vector3(0.4, 0.75, 0.25), Vector3(-0.45, 0.65, -0.15), Vector3(0.1, 0.9, -0.35)]:
		var pos: Vector3 = Vector3(p.x, p.y * size.y, p.z)
		var nd: Vector3 = Vector3(p.x, 0.8, p.z).normalized()
		var basis: Basis = Basis.looking_at(nd, Vector3.FORWARD if absf(nd.y) > 0.9 else Vector3.UP) * Basis(Vector3.RIGHT, -PI * 0.5)
		b.add(crystal, Transform3D(basis, pos), Color(0.9, 0.58, 0.22))


static func _cyl(top: float, bottom: float, h: float, seg: int, caps: bool = true) -> CylinderMesh:
	var c: CylinderMesh = CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	c.radial_segments = seg
	c.rings = 0
	c.cap_top = caps
	c.cap_bottom = caps
	return c


static func _box(size: Vector3) -> BoxMesh:
	var b: BoxMesh = BoxMesh.new()
	b.size = size
	return b


static func _sphere(r: float, h: float, seg: int, rings: int) -> SphereMesh:
	var s: SphereMesh = SphereMesh.new()
	s.radius = r
	s.height = h
	s.radial_segments = seg
	s.rings = rings
	return s


## Дерево: ствол и крона-конус, основание в нуле (те же размеры, что на этапах 1–2).
static func _tree() -> ArrayMesh:
	var b: Builder = Builder.new()
	b.add(_cyl(0.12, 0.22, 2.4, 6, false), Transform3D(Basis.IDENTITY, Vector3(0.0, 1.0, 0.0)), Color(0.36, 0.26, 0.18))
	var crown: CylinderMesh = _cyl(0.0, 1.5, 4.0, 7)
	crown.cap_top = false
	b.add(crown, Transform3D(Basis.IDENTITY, Vector3(0.0, 3.4, 0.0)), Color(0.2, 0.38, 0.24))
	return b.commit()


static func _rock(body: Color, vein: Color) -> ArrayMesh:
	var b: Builder = Builder.new()
	b.add(_sphere(0.9, 1.1, 6, 3), Transform3D(Basis.from_scale(Vector3(1.2, 1.0, 1.0)), Vector3(0.0, 0.25, 0.0)), body)
	if vein.a > 0.0:
		var crystal: CylinderMesh = _cyl(0.0, 0.18, 0.45, 4)
		crystal.cap_top = false
		for p: Vector3 in [Vector3(0.4, 0.6, 0.3), Vector3(-0.5, 0.5, -0.2), Vector3(0.1, 0.75, -0.45)]:
			var nd: Vector3 = p.normalized()
			var basis: Basis = Basis.looking_at(nd, Vector3.FORWARD if absf(nd.y) > 0.9 else Vector3.UP) * Basis(Vector3.RIGHT, -PI * 0.5)
			b.add(crystal, Transform3D(basis, p), vein)
	return b.commit()


static func _bush() -> ArrayMesh:
	var b: Builder = Builder.new()
	b.add(_sphere(0.7, 1.0, 7, 3), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.45, 0.0)), Color(0.23, 0.42, 0.22))
	var berry: SphereMesh = _sphere(0.12, 0.24, 5, 2)
	for p: Vector3 in [Vector3(0.45, 0.6, 0.35), Vector3(-0.4, 0.7, 0.3), Vector3(0.05, 0.75, -0.55), Vector3(-0.2, 0.95, 0.0)]:
		b.add(berry, Transform3D(Basis.IDENTITY, p), Color(0.7, 0.18, 0.22))
	return b.commit()


static func _crate(body: Color, band: Color) -> ArrayMesh:
	var b: Builder = Builder.new()
	b.add(_box(Vector3(1.0, 0.7, 0.7)), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.35, 0.0)), body)
	b.add(_box(Vector3(1.04, 0.1, 0.74)), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.2, 0.0)), band)
	b.add(_box(Vector3(1.04, 0.1, 0.74)), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.55, 0.0)), band)
	return b.commit()


static func _barrel() -> ArrayMesh:
	var b: Builder = Builder.new()
	b.add(_cyl(0.36, 0.36, 1.0, 10), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.5, 0.0)), Color(0.27, 0.42, 0.5))
	b.add(_cyl(0.38, 0.38, 0.07, 10), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.25, 0.0)), Color(0.2, 0.22, 0.24))
	b.add(_cyl(0.38, 0.38, 0.07, 10), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.75, 0.0)), Color(0.2, 0.22, 0.24))
	return b.commit()


static func _bag() -> ArrayMesh:
	var b: Builder = Builder.new()
	b.add(_sphere(0.42, 0.62, 8, 4), Transform3D(Basis.from_scale(Vector3(1.0, 1.0, 0.8)), Vector3(0.0, 0.3, 0.0)), Color(0.42, 0.33, 0.22))
	b.add(_cyl(0.08, 0.14, 0.18, 6), Transform3D(Basis.IDENTITY, Vector3(0.0, 0.66, 0.0)), Color(0.3, 0.23, 0.15))
	return b.commit()


## Четвероногое: туловище size, голова впереди (+Z), четыре ноги; основание в нуле.
static func _quadruped(c: Color, size: Vector3, leg_h: float, head_h: float, antlers: bool) -> ArrayMesh:
	var b: Builder = Builder.new()
	var body_y: float = leg_h + size.y * 0.5
	b.add(_box(size), Transform3D(Basis.IDENTITY, Vector3(0.0, body_y, 0.0)), c)
	var dark: Color = c.darkened(0.3)
	var hs: Vector3 = Vector3(size.x * 0.7, size.y * 0.6, size.z * 0.35)
	b.add(_box(hs), Transform3D(Basis.IDENTITY, Vector3(0.0, leg_h + size.y * 0.5 + head_h * 0.35, size.z * 0.5 + hs.z * 0.4)), c.lightened(0.05))
	b.add(_box(Vector3(hs.x * 0.6, hs.y * 0.5, hs.z * 0.5)), Transform3D(Basis.IDENTITY, Vector3(0.0, leg_h + size.y * 0.4 + head_h * 0.3, size.z * 0.5 + hs.z * 0.95)), dark)
	var lw: float = maxf(size.x * 0.22, 0.08)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			b.add(_box(Vector3(lw, leg_h, lw)), Transform3D(Basis.IDENTITY, Vector3(sx * (size.x * 0.5 - lw * 0.5), leg_h * 0.5, sz * (size.z * 0.5 - lw))), dark)
	if antlers:
		var hy: float = leg_h + size.y * 0.5 + head_h * 0.35 + hs.y * 0.5
		for sx2: float in [-1.0, 1.0]:
			b.add(_box(Vector3(0.05, 0.4, 0.05)), Transform3D(Basis(Vector3.FORWARD, sx2 * 0.4), Vector3(sx2 * 0.12, hy + 0.18, size.z * 0.5 + hs.z * 0.2)), Color(0.85, 0.8, 0.68))
	return b.commit()


## Стрела/пуля: тонкий стержень вдоль +Z длиной 0,8 м.
static func _arrow() -> ArrayMesh:
	var b: Builder = Builder.new()
	b.add(_box(Vector3(0.025, 0.025, 0.8)), Transform3D(Basis.IDENTITY, Vector3.ZERO), Color(0.9, 0.85, 0.7))
	return b.commit()


## Пучок травы: три вертикальных треугольника под 60°, цвет от корня к кончику, без освещения.
static func _grass() -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var root_col: Color = Color(0.22, 0.36, 0.17)
	var tip_col: Color = Color(0.52, 0.66, 0.33)
	for i: int in 3:
		var ang: float = i * PI / 3.0
		var dir: Vector3 = Vector3(cos(ang), 0.0, sin(ang)) * 0.25
		st.set_normal(Vector3.UP)
		st.set_color(root_col)
		st.add_vertex(-dir)
		st.set_normal(Vector3.UP)
		st.set_color(tip_col)
		st.add_vertex(Vector3(0.0, 0.55, 0.0))
		st.set_normal(Vector3.UP)
		st.set_color(root_col)
		st.add_vertex(dir)
	var mesh: ArrayMesh = st.commit()
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.surface_set_material(0, mat)
	return mesh


## Вода: плоскость side × side на высоте level (2 треугольника), непрозрачная — дешевле для мобильного GPU.
static func make_water(side: float, level: float) -> MeshInstance3D:
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(side, side)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.17, 0.33, 0.42)
	mat.roughness = 0.25
	mat.metallic_specular = 0.6
	plane.material = mat
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "Water"
	mi.mesh = plane
	mi.position = Vector3(0.0, level, 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Буфер MultiMesh (3D, без цветов): 12 float на экземпляр — строки базиса и origin.
static func write_transform(buf: PackedFloat32Array, index: int, b: Basis, origin: Vector3) -> void:
	var o: int = index * 12
	buf[o + 0] = b.x.x
	buf[o + 1] = b.y.x
	buf[o + 2] = b.z.x
	buf[o + 3] = origin.x
	buf[o + 4] = b.x.y
	buf[o + 5] = b.y.y
	buf[o + 6] = b.z.y
	buf[o + 7] = origin.y
	buf[o + 8] = b.x.z
	buf[o + 9] = b.y.z
	buf[o + 10] = b.z.z
	buf[o + 11] = origin.z
