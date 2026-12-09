class_name TouchButton
extends Control
## Круглая сенсорная кнопка: спрайт кнопки и значок действия из пака Kenney Mobile Controls (CC0),
## под значком — короткая подпись. Нажатие отправляет действие InputMap через Input.parse_input_event,
## поэтому для игры нет разницы между кнопкой на экране, клавиатурой и геймпадом.
## Касания распределяет TouchControls (мультитач), сама кнопка мышь не ловит.


var action: StringName = &""
var label_key: String = ""
var icon: Texture2D = null
var toggle: bool = false
var radius: float = 40.0
var pressed: bool = false
var _finger: int = -1


func setup(p_action: StringName, p_label_key: String, p_toggle: bool = false, p_icon: Texture2D = null) -> void:
	action = p_action
	icon = p_icon
	label_key = p_label_key
	toggle = p_toggle
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_label(key: String) -> void:
	if label_key != key:
		label_key = key
		queue_redraw()


func set_radius(r: float) -> void:
	radius = r
	size = Vector2(r * 2.0, r * 2.0)
	queue_redraw()


func center() -> Vector2:
	return global_position + size * 0.5


## Попадание с запасом: зона нажатия чуть больше рисунка (не требуем точного попадания).
func hit(point: Vector2) -> bool:
	return visible and point.distance_to(center()) <= radius * 1.15


func finger_down(index: int) -> void:
	_finger = index
	if toggle:
		_set_pressed(not pressed)
	else:
		_set_pressed(true)
	Settings.haptic(15)


func finger_up(index: int) -> void:
	if index != _finger:
		return
	_finger = -1
	if not toggle:
		_set_pressed(false)


func release_all() -> void:
	_finger = -1
	_set_pressed(false)


func _set_pressed(value: bool) -> void:
	if pressed == value:
		return
	pressed = value
	if action != &"":
		var ev: InputEventAction = InputEventAction.new()
		ev.action = action
		ev.pressed = value
		ev.strength = 1.0 if value else 0.0
		Input.parse_input_event(ev)
	queue_redraw()


func _draw() -> void:
	var c: Vector2 = size * 0.5
	var rect: Rect2 = Rect2(c - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
	draw_texture_rect(UiSkin.BUTTON_CIRCLE, rect, false, Color(1.3, 1.25, 1.2) if pressed else Color.WHITE)
	if pressed:
		draw_texture_rect(UiSkin.BUTTON_CIRCLE_HL, rect, false, UiSkin.HL_TINT)
	var tint: Color = UiSkin.ACCENT if pressed else UiSkin.TEXT
	var has_label: bool = not label_key.is_empty()
	var icon_y: float = c.y - (radius * 0.16 if has_label else 0.0)
	if icon != null:
		var side: float = radius * (0.72 if has_label else 0.9)
		draw_texture_rect(icon, Rect2(c.x - side * 0.5, icon_y - side * 0.5, side, side), false, tint)
	if not has_label:
		return
	var font: Font = get_theme_font(&"font", &"Label")
	var fs: int = int(clampf(radius * 0.25, 12.0, 20.0)) if icon != null else int(clampf(radius * 0.36, 14.0, 30.0))
	var text: String = tr(label_key)
	var ts: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, fs)
	var ty: float = c.y + radius * 0.62 if icon != null else c.y + fs * 0.35
	draw_string(font, Vector2(c.x - ts.x * 0.5 + 1.0, ty + 1.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.0, 0.0, 0.0, 0.6))
	draw_string(font, Vector2(c.x - ts.x * 0.5, ty), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, tint)
