# Сторонние компоненты и ассеты

Разрешены только лицензии MIT, Apache 2.0, BSD, CC0, OFL (см. `AGENTS.md`). Каждый компонент — отдельной строкой.

| Название | Автор | Ссылка | Лицензия | Где используется | Попадает в сборку |
|----------|-------|--------|----------|------------------|-------------------|
| Godot Engine 4.7.2 | Juan Linietsky, Ariel Manzur и участники Godot Engine | https://godotengine.org/license | MIT | движок | да |
| Open Sans (шрифт интерфейса по умолчанию, встроен в Godot) | The Open Sans Project Authors | https://github.com/googlefonts/opensans | OFL 1.1 | весь интерфейс | да (в составе движка) |
| GUT — Godot Unit Test 9.7.1 | Tom "Butch" Wesley и участники | https://github.com/bitwes/Gut | MIT | `addons/gut`, тесты | нет (исключён в пресетах экспорта) |
| Шрифты GUT: Anonymous Pro, Courier Prime, Lobster Two | авторы шрифтов, см. `addons/gut/fonts/OFL.txt` | https://github.com/bitwes/Gut/tree/main/addons/gut/fonts | OFL 1.1 | панель GUT в редакторе | нет |
| Mobile Controls 1.0 (стик, круглые и квадратные кнопки, подсветка, значки действий; `assets/ui/controls/`) | Kenney | https://kenney.nl/assets/mobile-controls | CC0 1.0 | сенсорные кнопки и стик, ячейки инвентаря, полосы здоровья/сытости/воды, кнопки меню, пауза | да |
| Game Icons (`assets/ui/icons/*.png`) | Kenney | https://kenney.nl/assets/game-icons | CC0 1.0 | значки меню и кнопок «Присесть», «Вещи», «Стройка» | да |
| Crosshair Pack (`assets/ui/crosshair/crosshair020.png`) | Kenney | https://kenney.nl/assets/crosshair-pack | CC0 1.0 | прицел | да |
| Nature Kit (`assets/models/nature/*.glb`) | Kenney | https://kenney.nl/assets/nature-kit | CC0 1.0 | деревья, камни, рудные камни, кусты в мире (цвета перекрашены под палитру игры) | да |
| Survival Kit 2.0 (`assets/models/survival/*.glb`, `License.txt` рядом) | Kenney | https://kenney.nl/assets/survival-kit | CC0 1.0 | топоры и кирки в руке; ящики и бочка с лутом; ящик хранения, верстак, костёр, спальник, кровать; брёвна стен и проёмов, доски пола, крыши и двери построек. Текстура-палитра переведена в материалы по цвету скриптом `tools/assets/bake_colormap.py`, цвета — палитра игры | да |
| Волк из «Animated Animales Low Poly» (Animal Pack Vol.2, `assets/models/animals/wolf.glb`) | Quaternius | https://opengameart.org/content/animated-animales-low-poly | CC0 1.0 | волк | да |
| Deer Low Poly (rigged) (`assets/models/animals/deer.glb`) | crownjoshua | https://opengameart.org/content/deer-low-poly-rigged | CC0 1.0 | олень | да |
| White Bear (Low poly) (`assets/models/animals/bear.glb`) | STKRudy85 (Phelippeau Rudy) | https://opengameart.org/content/white-bear-low-poly | CC0 1.0 | медведь (перекрашен в бурый) | да |
| Russo One (`assets/fonts/RussoOne-Regular.ttf`) | Jovanny Lemonad | https://github.com/google/fonts/tree/main/ofl/russoone | OFL 1.1 (`assets/fonts/OFL-RussoOne.txt`) | заголовок и пункты главного меню | да |
| Фон главного меню (`assets/ui/menu_background.jpg`) | кадр из самой игры (сцена с моделями Nature Kit), снят `tools/capture_scene.gd` | — | собственный рендер проекта | главное меню | да |

| Иконка приложения «топор в скале и волна» (`assets/icons/source/icon_*.png`, производные `assets/icons/app_icon_*.png`, `adaptive_*_432.png`) | сгенерирована для проекта: Viktor AI image generation (модель gpt-image-2.5-sunburst, OpenAI GPT Image); уменьшение — Pillow (LANCZOS) | https://openai.com/policies/terms-of-use | собственная иконка проекта (сгенерирована по заказу; права на выход — у пользователя по условиям OpenAI), см. `docs/LICENSES.md` | иконка проекта и Android (обычная и адаптивная) | да |

Собственные ассеты проекта (созданы для «Пустого Берега», без сторонних источников):
- тема интерфейса `assets/ui_theme.tres`;
- иконки предметов `assets/icons/items/*.svg` и показателей `assets/icons/hud/*.svg` — нарисованы вручную в SVG (плоский стиль);
- процедурные модели: трава, вода (`scripts/world/test_terrain.gd`), пламя костра, знамя базы, мешок с вещами, стрела, копьё, лук,
  самопал, лестница и кодовый замок — строятся кодом из примитивов Godot; до перехода на модели Kenney и OpenGameArt — деревья, камни,
  руда, кусты, животные, ящики, бочка, инструменты в руке, костёр, верстак, ящик хранения, спальник, кровать и детали построек
  (сейчас запасной вариант в тех же скриптах, если файла модели нет);
- этап 2: детали построек (фундамент, стена, проём, дверь, перекрытие, крыша, лестница, кодовый замок —
  `scripts/building/building_view.gd`), ящик и знамя базы (`scripts/world/deployable_view.gd`) — процедурные модели из примитивов;
  иконки предметов `storage_box.svg`, `base_banner.svg`, `code_lock.svg` — нарисованы вручную в SVG;
  монохромный слой адаптивной иконки Android 13+ `assets/icons/adaptive_monochrome_432.png` (силуэт топора) —
  свой рисунок, исходник `assets/icons/source/adaptive_monochrome.svg`, PNG нарисован скриптом Pillow.

Внешних моделей, текстур и звуков на этапах 1–2 нет; на этапе 2 сторонних ассетов не добавлено. Иконка этапа 0 (`app_icon.svg`) заменена сгенерированной иконкой.

Спрайты интерфейса и модели — из бесплатных паков Kenney и CC0-моделей с OpenGameArt, лицензии лежат рядом с файлами (`License.txt`).
