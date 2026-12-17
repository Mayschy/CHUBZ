# v0.0.14 — совместный полёт: контракт для агентов

Решения владельца (17.12.2026):
- Новый пассажирский модуль: одно место. Капсула = кресло пилота, модуль = кресло пассажира.
  Модулей может быть несколько (по месту в каждом).
- Если свободного пассажирского места нет, второй игрок летит «зрителем»: камера следит
  за ракетой хоста, окно «No passenger module — watching the flight», управления нет.
- Пилотом может быть любой игрок. Пересадка только на земле: выйти, дойти до люка и сесть.
  Сесть в кабину можно только когда она пуста. Хост решает, кто где сидит.
- Пассажир «AFK»: может открыть карту (M) и показывать эмоции 1–4. Справа внизу видны
  лица обоих чубзиков (портреты) с эмоциями.
- Выходить и ходить по планете могут все, функционал снаружи одинаковый.
- Хост вылетел — клиенты выходят в меню (как сейчас). Возврат в ангар / перезапуск решает хост.

Технические решения (CLAUDE):
- Физика ракеты и ступеней только на хосте (как в ангаре). Клиенты получают тела ракеты
  в координатах планеты (float64 через world.gd: planet()/local()), каждый держит свой
  плавающий ноль координат. Интерполяция 100 мс, как в hall_net.
- Ходьба снаружи считается у самого игрока (client-authoritative), остальным рассылается
  поза в координатах планеты. Причина: рельеф, лифт и рамка уровня считаются локально,
  через хоста это даёт задержку и много кода. Ракета у клиента — кинематическая копия.
- Solo не меняется: все новые ветки под `if flight.net` / `Session.online()`.
- Кресло определяется uid строки layout (entry.uid) детали capsule/passenger. Тело, в котором
  сейчас эта деталь (после разделения ступеней), находится по stack.entries.

## Владение файлами (никто не трогает чужие файлы)

| Агент | Файлы |
|---|---|
| A — модуль | `data/parts/passenger.tres`, `assets/models/passenger.glb`, `tools/build_models.py` (функция passenger), `scripts/workshop.gd`, `scripts/parts/rocket_stack.gd`, `scripts/parts/rocket_part.gd`, `scripts/hall.gd` (ROWS), `scripts/hall_assembly.gd` (формы), `scripts/hall_orders.gd`, `scripts/hangar.gd` |
| B — кресла и посадка | `scripts/flight/boarding.gd`, новый `scripts/flight/seats.gd` |
| C — экипаж на экране и чужие чубзики снаружи | `scripts/flight/pip_cam.gd`, `scripts/flight/flight_hud.gd`, новые `scripts/flight/crew_panel.gd`, `scripts/net/flight_avatars.gd` |
| D — репликация полёта | новый `scripts/net/flight_net.gd`, `scripts/net/session.gd` (маршрут сцен), `scripts/flight/launch.gd`, `scripts/flight/flight_staging.gd`, `scripts/flight/crash_debris.gd`, `scripts/net/flight_wait.gd` |
| E — тесты | новые `tools/check_net_flight.gd`, `tools/run_net_flight_checks.sh/.ps1`, при необходимости `tools/net_probe.gd` (только добавлять) |

## Интерфейсы

A → все:
- `Workshop.CATALOG["passenger"]` (RocketPart, id `&"passenger"`, title «C-02 Crew Pod» или похоже),
  крепления как у капсулы снизу и сверху (на модуль можно поставить капсулу/парашют).
- `RocketStack.PASSENGER` (preload). `Workshop.valid()` по-прежнему требует ровно одну капсулу;
  passenger не считается капсулой.
- `static func RocketStack.seat_rows(entries: Array) -> Array` → `[{"uid": int, "kind": "pilot"|"passenger"}]`
  в порядке: пилот, затем пассажиры снизу вверх.

B → D, C:
- `boarding.seat: String` — "pilot" | "passenger" | "" (снаружи или зритель); в Solo всегда "pilot".
- `boarding.seat_uid: int` — uid детали кресла, где сидит локальный игрок.
- `boarding.hatches() -> Array` `[{"uid", "kind", "position": Vector3 (global)}]` по текущим телам.
- `boarding.near_seat() -> Dictionary` — ближайший доступный люк снаружи или {}.
- `boarding.net` (Node или null). Если не null: посадка вызывает `net.request_seat(uid)`, а сесть
  разрешает только хост вызовом `boarding.enter_seat(uid, kind)`; отказ — `boarding.refuse(text)`.
  Выход: `boarding.disembark()` работает как сейчас, но от люка своего кресла; при net
  дополнительно `net.seat_left(uid)`.
- Без net `board()` = `enter_seat(capsule_uid, "pilot")`, поведение Solo прежнее.
- Сигналы `disembarking` / `boarded` остаются.
- `boarding.player` — локальный чубзик снаружи (как сейчас).

C → D:
- `flight_hud.set_crew(list: Array)` — `[{"peer": int, "name": String, "color": Color, "seat": String, "emotion": int}]`;
  портреты справа внизу (свой + остальные, до 3), каждый со своей эмоцией и подписью-ником.
  В Solo список из одного (свой) — выглядит как сейчас.
- `flight_hud.emote(peer, index)`; локальные 1–4 по-прежнему через `flight.portrait`.
- `flight_hud.spectator(on: bool, text: String)` — плашка зрителя.
- `FlightAvatars` (`scripts/net/flight_avatars.gd`, Node): `update(peer, planet_pos: PackedFloat64Array,
  yaw: float, look: float, emotion: int, outside: bool)`; `remove(peer)`; рисует чужих чубзиков
  (pip.glb через hall_player с puppet = true) с табличкой ника, интерполяция, пересчёт planet→local
  через `flight.world.local()` каждый кадр.

D:
- `FlightSession.net` (Node или null); `flight_net.gd` добавляется в launch только при Session.online().
- Хост: тела `[rocket] + detached` 20 Гц: позиция planet (float64 → два float32 hi/lo или
  PackedFloat64Array), кватернион, скорость; Telemetry-снимок; события reliable: launch/ignite,
  separate(cuts), shatter(body), splash, finish(ok), vehicle_lost, legs, chute.
- Клиент-пилот шлёт ввод (throttle_command, steering, stage, legs, stabilization) 30 Гц; хост применяет.
- Кресла: хост хранит `{uid: peer}`, раздаёт `seats(map)`; при входе на площадку хост в пилоте,
  клиенты в свободных пассажирских, иначе зрители.
- Поза снаружи: каждый шлёт хосту свою позу (planet, yaw, look, emotion, outside), хост раздаёт всем.
- Session: хост в PAD → клиенты тоже в PAD (не FlightWait). FlightWait остаётся только как запасной.

E:
- Сценарии на 127.0.0.1 (как run_net_checks): хост + клиент с модулем: оба в креслах, взлёт клиента
  пассажиром, клиент видит ракету там же (м), портреты двух, карта у пассажира, посадка,
  выход обоих, смена пилота (кабина пустая → клиент садится → клиент-пилот взлетает), ракета
  без модуля → клиент-зритель, отключение хоста в полёте → клиент в меню.

Порты для тестов: каждый агент берёт свой (A 7810, B 7820, C 7830, D 7840, E 7850).
Рабочие копии в VM: `$HOME/v14/<буква>` (rsync из $HOME/mnt/CHUBZ без .git, builds, .godot).
Godot: `$HOME/Godot_v4.8-stable_linux.x86_64`. Коммиты делает только CLAUDE-координатор.
