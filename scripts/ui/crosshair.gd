class_name Crosshair
extends Control
## Прицел: спрайт из Kenney Crosshair Pack (CC0, вариант с тёмной обводкой — виден и на песке, и на небе).


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(36.0, 36.0)
	size = custom_minimum_size


func _draw() -> void:
	draw_texture_rect(UiSkin.CROSSHAIR, Rect2(Vector2.ZERO, size), false, Color(1.0, 1.0, 1.0, 0.9))
