extends GutTest
## Синтетический FPS: проверяется реальный обработчик сцены и Label HUD, не производительность.

var _game: Node
var _hud: Hud
var _settings: Dictionary


func before_each() -> void:
	_settings = Settings.data.to_dict()
	Settings.data.auto_quality = true
	Settings.data.apply_preset("high")
	_game = load("res://scripts/core/game.gd").new()
	# Без запуска мира: обработчик автокачества не зависит от сессии.
	_hud = Hud.new()
	add_child(_hud)
	_game.get("_auto_quality").configure(Settings.data.auto_quality_params())


func after_each() -> void:
	_game.free()
	_hud.free()
	Settings.data.from_dict(_settings)
	Settings.commit()


func _frames(count: int, fps: float) -> void:
	for i: int in count:
		_game.call("_tick_auto_quality", 0.125, fps)


func test_low_fps_lowers_quality_and_displays_russian_notice() -> void:
	watch_signals(Events)
	_frames(40, 60.0) # прогрев 5 с
	_frames(79, 24.0) # 9,875 с — ещё рано
	assert_eq(Settings.data.quality_preset, "high")
	assert_signal_not_emitted(Events, "quality_auto_lowered")
	_frames(2, 24.0) # больше 10 с подряд
	assert_eq(Settings.data.quality_preset, "medium")
	assert_eq(get_signal_emit_count(Events, "quality_auto_lowered"), 1)
	assert_eq(get_signal_emit_count(Events, "toast_requested"), 1)
	var label: Label = _hud.get("_toast_label")
	assert_true(label.visible)
	assert_eq(label.text, tr("TOAST_QUALITY_LOWERED") % tr("PRESET_MEDIUM"))
	assert_false(label.text.contains("TOAST_"))
	assert_almost_eq(get_tree().root.scaling_3d_scale, Settings.data.effective_render_scale(), 0.001)


func test_exactly_25_fps_breaks_low_fps_streak() -> void:
	_frames(40, 60.0)
	_frames(72, 24.0)
	_frames(1, 25.0)
	_frames(72, 24.0)
	assert_eq(Settings.data.quality_preset, "high")


func test_disabled_or_minimum_quality_does_not_notify() -> void:
	watch_signals(Events)
	Settings.data.auto_quality = false
	_frames(160, 20.0)
	assert_eq(Settings.data.quality_preset, "high")
	Settings.data.auto_quality = true
	Settings.data.apply_preset("low")
	Settings.data.render_scale = 0.5
	_frames(160, 20.0)
	assert_eq(Settings.data.render_scale, 0.5)
	assert_signal_not_emitted(Events, "quality_auto_lowered")
	assert_signal_not_emitted(Events, "toast_requested")
