class_name UiSkin
extends RefCounted
## Спрайты интерфейса из бесплатных паков Kenney (CC0, см. CREDITS.md):
## Mobile Controls (стик, круглые и квадратные кнопки, подсветка, значки действий),
## Game Icons (значки меню), Crosshair Pack (прицел). Здесь же сборка StyleBoxTexture.

const ACCENT: Color = Color(0.85, 0.63, 0.25)
const TEXT: Color = Color(0.95, 0.95, 0.93)
## Подсветка из пака жёлтая (#FFCC33); множитель приводит её к акцентному цвету темы.
const HL_TINT: Color = Color(0.95, 0.85, 0.7)

static var BUTTON_CIRCLE: Texture2D = load("res://assets/ui/controls/button_circle.svg")
static var BUTTON_CIRCLE_HL: Texture2D = load("res://assets/ui/controls/button_circle_highlight.svg")
static var SLOT: Texture2D = load("res://assets/ui/controls/button_square.svg")
static var SLOT_HL: Texture2D = load("res://assets/ui/controls/button_square_highlight.svg")
static var WIDE: Texture2D = load("res://assets/ui/controls/button_square_wide.svg")
static var WIDE_LIGHT: Texture2D = load("res://assets/ui/controls/button_square_wide_light.svg")
static var WIDE_HL: Texture2D = load("res://assets/ui/controls/button_square_wide_highlight.svg")
static var BAR_TRACK: Texture2D = load("res://assets/ui/controls/bar_track.svg")
static var BAR_FILL: Texture2D = load("res://assets/ui/controls/bar_fill.svg")
static var STICK_PAD: Texture2D = load("res://assets/ui/controls/joystick_circle_pad_a.svg")
static var STICK_PAD_HL: Texture2D = load("res://assets/ui/controls/joystick_circle_pad_highlight.svg")
static var STICK_NUB: Texture2D = load("res://assets/ui/controls/joystick_circle_nub_a.svg")
static var CROSSHAIR: Texture2D = load("res://assets/ui/crosshair/crosshair020.png")
static var ICON_PAUSE: Texture2D = load("res://assets/ui/controls/icon_pause.svg")

## Значки кнопок действий (id кнопки из TouchControls.BUTTONS -> путь).
const ACTION_ICONS: Dictionary = {
	"attack": "res://assets/ui/controls/icon_sword.svg",
	"aim": "res://assets/ui/controls/icon_crosshair.svg",
	"jump": "res://assets/ui/controls/icon_jump.svg",
	"crouch": "res://assets/ui/icons/down.png",
	"reload": "res://assets/ui/controls/icon_arrow_rotate.svg",
	"interact": "res://assets/ui/controls/icon_hand.svg",
	"inventory": "res://assets/ui/icons/shoppingBasket.png",
	"build": "res://assets/ui/icons/home.png",
}

## Значки пунктов главного меню.
const MENU_ICONS: Dictionary = {
	"MENU_CONTINUE": "res://assets/ui/icons/right.png",
	"MENU_NEW_GAME": "res://assets/ui/icons/singleplayer.png",
	"MENU_MULTIPLAYER": "res://assets/ui/icons/multiplayer.png",
	"MENU_SETTINGS": "res://assets/ui/icons/gear.png",
	"MENU_QUIT": "res://assets/ui/icons/exitRight.png",
	"UI_BACK": "res://assets/ui/icons/return.png",
	"MENU_CONNECT": "res://assets/ui/icons/next.png",
	"MENU_NEW_GAME_YES": "res://assets/ui/icons/singleplayer.png",
}


const TITLE_FONT: String = "res://assets/fonts/RussoOne-Regular.ttf"


## Ставит спрайтовые кнопки и шрифт заголовков в тему проекта (вызывает автозагрузка Settings).
## Не в ui_theme.tres: на чистой копии тема грузится раньше, чем импортируются SVG, и импорт падал бы.
static func install_theme() -> void:
	var theme: Theme = ThemeDB.get_project_theme()
	if theme == null or WIDE == null:
		return
	var normal: StyleBoxTexture = box(WIDE, 16.0)
	var pressed: StyleBoxTexture = box(WIDE_LIGHT, 16.0, Vector2(24.0, 12.0), ACCENT)
	for type: StringName in [&"Button", &"OptionButton"]:
		theme.set_stylebox(&"normal", type, normal)
		theme.set_stylebox(&"hover", type, box(WIDE, 16.0, Vector2(24.0, 12.0), Color(1.35, 1.35, 1.4)))
		theme.set_stylebox(&"pressed", type, pressed)
		theme.set_stylebox(&"hover_pressed", type, pressed)
		theme.set_stylebox(&"focus", type, box(WIDE_HL, 16.0, Vector2(24.0, 12.0), HL_TINT))
		theme.set_stylebox(&"disabled", type, box(WIDE, 16.0, Vector2(24.0, 12.0), Color(1.0, 1.0, 1.0, 0.55)))
	var font: Font = load(TITLE_FONT) as Font if ResourceLoader.exists(TITLE_FONT) else null
	if font != null:
		theme.set_type_variation(&"TitleLabel", &"Label")
		theme.set_font(&"font", &"TitleLabel", font)
		theme.set_type_variation(&"TitleButton", &"Button")
		theme.set_font(&"font", &"TitleButton", font)


static func icon(path: String) -> Texture2D:
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


## Растягиваемая по девяти частям рамка из текстуры; margin — размер угла в пикселях текстуры.
static func box(tex: Texture2D, margin: float, content: Vector2 = Vector2(24.0, 12.0), tint: Color = Color.WHITE) -> StyleBoxTexture:
	var sb: StyleBoxTexture = StyleBoxTexture.new()
	sb.texture = tex
	sb.texture_margin_left = margin
	sb.texture_margin_right = margin
	sb.texture_margin_top = margin
	sb.texture_margin_bottom = margin
	sb.content_margin_left = content.x
	sb.content_margin_right = content.x
	sb.content_margin_top = content.y
	sb.content_margin_bottom = content.y
	sb.modulate_color = tint
	return sb
