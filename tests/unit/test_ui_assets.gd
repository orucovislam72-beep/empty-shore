extends GutTest
## Спрайты интерфейса и модели мира из паков Kenney (CC0): файлы на месте, грузятся, записаны в CREDITS.md.


func test_ui_skin_textures_load() -> void:
	for tex: Texture2D in [UiSkin.BUTTON_CIRCLE, UiSkin.BUTTON_CIRCLE_HL, UiSkin.SLOT, UiSkin.SLOT_HL, UiSkin.WIDE,
			UiSkin.WIDE_LIGHT, UiSkin.WIDE_HL, UiSkin.BAR_TRACK, UiSkin.BAR_FILL, UiSkin.STICK_PAD, UiSkin.STICK_PAD_HL,
			UiSkin.STICK_NUB, UiSkin.CROSSHAIR, UiSkin.ICON_PAUSE]:
		assert_not_null(tex)
		if tex != null:
			assert_gt(tex.get_width(), 0)


## SVG импортируются с увеличением, чтобы крупные кнопки на телефоне не были мыльными.
func test_project_theme_uses_sprite_buttons() -> void:
	var theme: Theme = ThemeDB.get_project_theme()
	assert_not_null(theme)
	if theme != null:
		assert_true(theme.get_stylebox(&"normal", &"Button") is StyleBoxTexture)
		assert_true(theme.has_font(&"font", &"TitleLabel"))


func test_svg_imported_large_enough() -> void:
	assert_gte(UiSkin.BUTTON_CIRCLE.get_width(), 160)
	assert_gte(UiSkin.STICK_PAD.get_width(), 200)
	assert_gte(UiSkin.WIDE.get_width(), 256)


func test_every_touch_button_has_icon() -> void:
	for spec: Dictionary in TouchControls.BUTTONS:
		var path: String = UiSkin.ACTION_ICONS.get(spec["id"], "")
		assert_false(path.is_empty(), "нет значка для кнопки %s" % spec["id"])
		assert_not_null(UiSkin.icon(path), "значок не грузится: %s" % path)


func test_menu_icons_load() -> void:
	for key: String in UiSkin.MENU_ICONS:
		assert_not_null(UiSkin.icon(UiSkin.MENU_ICONS[key]), "значок меню не грузится: %s" % key)


func test_touch_buttons_get_icons_in_scene() -> void:
	var tc: TouchControls = TouchControls.new()
	tc.size = Vector2(1280.0, 720.0)
	add_child_autofree(tc)
	var with_icon: int = 0
	for n: Node in tc.get_children():
		if n is TouchButton and (n as TouchButton).icon != null:
			with_icon += 1
	assert_eq(with_icon, TouchControls.BUTTONS.size())


func test_nature_models_replace_procedural_meshes() -> void:
	for path: String in [WorldMeshes.MODEL_TREE, WorldMeshes.MODEL_ROCK, WorldMeshes.MODEL_ORE, WorldMeshes.MODEL_BUSH]:
		var b: WorldMeshes.Builder = WorldMeshes.Builder.new()
		assert_true(WorldMeshes.add_model(b, path, Vector3(1.0, 2.0, 1.0), {}), "модель не грузится: %s" % path)
		assert_gt(b.verts.size(), 0)
		# Модель вписана в габарит: основание в нуле, высота 2 м.
		var top: float = 0.0
		var bottom: float = 1.0
		for v: Vector3 in b.verts:
			top = maxf(top, v.y)
			bottom = minf(bottom, v.y)
		assert_almost_eq(top, 2.0, 0.01)
		assert_almost_eq(bottom, 0.0, 0.01)


func test_world_meshes_stay_single_surface() -> void:
	for id: String in ["tree", "rock", "ore", "bush"]:
		var m: Mesh = WorldMeshes.get_mesh(id)
		assert_not_null(m)
		if m != null:
			assert_eq(m.get_surface_count(), 1, "%s: одна поверхность — один draw call" % id)


func test_credits_list_kenney_packs() -> void:
	var text: String = FileAccess.get_file_as_string("res://CREDITS.md")
	for pack: String in ["Mobile Controls", "Game Icons", "Crosshair Pack", "Nature Kit", "Russo One"]:
		assert_true(text.contains(pack), "нет записи в CREDITS.md: %s" % pack)
