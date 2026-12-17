# v0.0.15 — правки и красота: контракт для агентов

Запросы владельца (17.12.2026, вечер):
1. Гость в коопе не видит зелёное свечение (призрак) при креплении детали.
2. Лифт на площадке у каждого свой — должен быть общий.
3. Ракета слишком легко разбивается: даже с парашютом при посадке ~8 м/с. Усилить парашют или запас прочности.
4. Гость может пользоваться терминалом покупки деталей.
5. Внутренний вид кабины (капсула) и пассажирского модуля: вид от первого лица по клавише, настоящие рабочие окна (видно мир снаружи), детально проработанный интерьер.
6. Показатели и меню симпатичнее, с текстурами; приборы в полёте как настоящая приборная доска (лампочки, шкалы), а не синие квадраты. Экран перегружен: тематические окна-панели, которые можно свернуть/развернуть (шторки/слайдеры).
7. Карта: настоящая планета, понятнее.
8. Огонь (выхлоп) и вода (всплески, брызги) намного реалистичнее и красивее.
9. Рабочий EXE.

## Владение файлами

| Агент | Файлы |
|---|---|
| A — ангар (п.1, 4) | `scripts/net/hall_net.gd`, `scripts/hall_orders.gd`, `scripts/hall.gd`, `scripts/hall_assembly.gd`, `scripts/hall_grip.gd`, `tools/check_net.gd` (добавлять проверки) |
| B — площадка и прочность (п.2, 3) | `scripts/flight/boarding.gd`, `scripts/flight/seats.gd`, `scripts/net/flight_net.gd`, `scripts/flight/rocket_body.gd`, `scripts/flight/reentry.gd`, `scripts/flight/rocket_forces.gd`, `scripts/parts/hardware.gd`, `tools/check_net_flight.gd` (добавлять проверки), новые тесты |
| C — интерьер и вид от первого лица (п.5) | `tools/build_models.py` (новые функции интерьеров), новые `assets/models/*_interior.glb`, `assets/source/*`, новый `scripts/flight/cockpit_view.gd`, `scripts/flight/flight_camera.gd`, `scripts/flight/launch.gd` (только подключение вида и клавиша) |
| D — приборы, меню, панели (п.6) | `scripts/flight/instruments.gd`, `scripts/flight/flight_hud.gd`, `scripts/flight/crew_panel.gd`, `scripts/flight/mission_menu.gd`, `scripts/flight/hatch_badge.gd`, `scripts/set_dressing.gd`, `scripts/navigation.gd` (вид меню), `scripts/hall_console_panel.gd`, `scripts/menu.gd` (вид), `scripts/net/lobby.gd` (вид), новые `assets/ui/*`, новые `scripts/ui/*` |
| E — карта и эффекты (п.7, 8) | `scripts/flight/map.gd`, `scripts/flight/exhaust.gd`, `scripts/flight/splash_fx.gd`, `scripts/flight/crash_debris.gd` (только визуал), новые `assets/fx/*`, новые шейдеры `scripts/fx/*` |

Координатор (CLAUDE): интеграция, версия 0.0.15, сборка, LOG, README, коммиты.

## Правила для всех
- Solo не ломать. Существующие тесты должны проходить. Если правка физики (B) меняет числа в тестах — это допустимо, но все проверки должны оставаться PASS, изменённые числа перечислить в отчёте.
- Работать в своей копии `$HOME/v15/<буква>` (rsync из `$HOME/mnt/CHUBZ` без .git/builds/.godot, затем import). Готовые СВОИ файлы копировать обратно в `$HOME/mnt/CHUBZ`. Никаких git-записей.
- Визуальная проверка обязательна для C, D, E: Godot с окном через `xvfb-run -a -s "-screen 0 1920x1080x24" godot --rendering-driver opengl3 --path . ...` и `get_viewport().get_texture().get_image().save_png(...)`; снимки смотреть (device_stage_files + Read) и класть в `builds/agent_<буква>/`.
- Blender: `$HOME/bpyenv/bin/python3 tools/build_models.py --only <имя>` (bpy 5.3 уже установлен).
- Godot: `$HOME/Godot_v4.8-stable_linux.x86_64`. Вызов device_bash ≤ ~175 с; фоновые процессы умирают с вызовом — гонять на переднем плане.
- В `--script` тестах не называть автозагрузки и class_name (FlightSession, HallSession, RocketBody) идентификаторами; брать через root.get_node и нетипизированные переменные.
- Порты тестов: A 7910, B 7920, C 7930, D 7940, E 7950.
