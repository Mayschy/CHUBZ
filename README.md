# CHUBZ

*Serious physics. Silly astronauts.*

Оригинальный одиночный 3D-симулятор ракет для ПК. Игровой интерфейс на английском.

## Первый прототип

Открой `project.godot` в Godot 4.8 stable и нажми F6 для открытой сцены или F5 для всего проекта. В ангаре можно добавить или убрать бак, а затем запустить ракету. Управление в полёте указано на экране. Возврат в ангар сохраняет конфигурацию в памяти до выхода из игры.

- `scenes/` — ангар и полигон.
- `scripts/parts/` и `data/parts/` — описание деталей и сборка.
- `scripts/flight/` — модель сил и адаптер составного тела Jolt.
- `assets/source/` и `assets/models/` — исходник Blender и игровые GLB.
- `tools/` — локальная генерация ассетов и проверка физики.

Сборка моделей из корня проекта через Blender 5.3: `blender -b -t 1 --factory-startup --python tools/build_models.py`.

Проверка из корня проекта через Godot console: `godot --headless --path . --editor --import`, затем `godot --headless --path . --script res://tools/check_prototype.gd`.

[Дизайн игры](docs/GAME_DESIGN.md) · [Арт-гайд](docs/ART_GUIDE.md) · [Дорожная карта](docs/ROADMAP.md)
