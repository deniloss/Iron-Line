# 2026-12-30 — Ревизия кода: архитектура, мёртвый код, прочие замечания

Режим: read-only (файлы проекта не менялись). Проверено на рабочей копии
`04a95c2 !!!` + незакоммиченные правки (`project.godot`, `scenes/arenas/WW1Map.tscn`,
`generated/ww1_terrain_assets.tres`, новый `addons/rts_camera_3d/`).

## 0. Что и как проверялось

| Что | Как |
| :--- | :--- |
| Игровой код | Прочитаны все `.gd` вне `addons/` и `demo/` — 40 файлов, ~9.9k строк (Unit 1354, FrontlineHUD 1063, Squad 822, ww1_map_generator 742, squad_icon_atlas 430) |
| Мёртвый код | Автосканирование: имя каждого `func`/`var`/`const`/`signal` искалось по всем `.gd`/`.tscn`/`.tres`/`.godot` проекта с подсчётом ссылок (свой файл включён). Отдельно искались приватные `_func`, поля/константы только с объявлением, сигналы без emit/connect |
| Тесты | Прогнаны все 20 headless-раннеров проекта (обёрткой `SceneTree`, раннеры вызывают `quit()`) |
| Предупреждения | `get_godot_errors` (сессия редактора) + вывод раннеров |
| Сцены/доки | `get_scene_tree`-эквивалент через SceneState в тестах, `git diff/show`, сверка `CONTEXT.md`/`PROJECT_MAP.md`/`README.md` с кодом |

## 1. Состояние тестов: 1359 из 1362 зелёные, 3 падения

| Раннер | Проверок | Итог |
| :--- | ---: | :--- |
| M0, M1, M2, M3, M4 | 22 / 96 / 112 / 173 / 123 | 0 падений |
| M5, M6, S2, S3 | 12 / 190 / 64 / 70 | 0 падений |
| M7 tracer / HUD / icons | 79 / 94 / 100 | 0 падений |
| M8 cover / prone / entrench / morale / terrain | 37 / 22 / 28 / 32 / 47 | 0 падений |
| **WW1 карта** | **61** | **3 падения** |

Падения `tests/ww1_map_test_runner.gd` (в `CONTEXT.md` записано «61 проверка, всё ок» —
это уже неверно):

1. `CameraRig лежит в сцене статически` (`ww1_map_test_runner.gd:66-71`) — в
   `WW1Map.tscn:547` теперь стоит `RTSCamera` из аддона вместо `CameraRig`.
   **Причина — незакоммиченная правка владельца**, не регрессия кода.
2. `6 домов-инстансов в сцене (найдено 7)` (строка 72) — тест считает все узлы-инстансы,
   а `RTSCamera` — седьмой инстанс. Тот же источник.
3. `у 6 домов в файле есть группа navmesh_source (найдено 0)` (строки 76-82) —
   **падение было и до правки**: группа объявлена в самих сценах домов
   (`scenes/props/WW1Farmhouse.tscn:49`, `WW1Barn.tscn:41`), а `SceneState.get_node_groups()`
   у инстанса в родительской сцене её не показывает; `groups=` в `WW1Map.tscn` нет ни
   в HEAD, ни в рабочей копии. Это ошибка ожидания в тесте (или требование
   дублировать группу в `.tscn`).

Побочно при загрузке карты печатается ошибка `load: .../rts_camera.tscn:3 — invalid UID:
uid://d0dp4d3kq0pp3` (см. §6).

## 2. Мёртвый код (проверено перекрёстными ссылками)

| Файл:строка | Символ | Чем подтверждено |
| :--- | :--- | :--- |
| `entities/unit.gd:465` | `get_route_points()` | Ни одной ссылки в `.gd`/`.tscn`/`.tres`; единственное упоминание — старый отчёт `docs/reports/2026-12-28-m1-prikazy.md` |
| `entities/unit.gd:249` | `var _entrench_tick_timer` | Подтверждено предупреждением парсера: «declared but never used» |
| `simulation/cover_index.gd:25` | `get_points()` | Не вызывается |
| `simulation/perf_counters.gd:15` | `cover_queries` | Объявлен, сбрасывается (`:27`) и попадает в `snapshot()` (`:40`), но нигде не инкрементируется — счётчик всегда 0 |
| `systems/formation.gd:94` | `build_squad_slots()` | Заменён на `build_squad_formation()` (S3), ссылок нет |
| `systems/squad_profile.gd:21` | `get_initial_count()` | Не вызывается (у `Squad` свой `initial_count`) |
| `systems/trench_layer.gd:69` | `get_records()` | Не вызывается (есть `get_trench_count`, `get_cover_point_near`) |
| `systems/trench_layer.gd:266-267` | `_clear_tail_slot()` | Тонкая обёртка над `_clear_slot`, вызывается один раз (`:122`) |
| `systems/trench_layer.gd:88-92` | ветка в `_on_trench_progressed` | `if clamped < record.progress: return` (:88) делает `if clamped + 0.0001 < record.progress: return` (:91) **недостижимым** |
| `ui/squad_icon_atlas.gd:19` | `const GLYPH_SIZE` | Не читается (глифы рисуются литералами) |
| `ui/squad_icon_atlas.gd:110,148,160` | `get_base_texture()`, `get_squad_image()`, `get_squad_texture()` | Не вызываются; маркер использует `get_texture()`/`get_image()` |
| `ui/squad_marker_layer.gd:75` | `get_atlas()` | Не вызывается |
| `perf/perf_probe.gd:34` | `is_finished()` | Не вызывается |

Итого: 13 единиц мёртвого кода (7 функций, 3 константы/поля, 1 счётчик, 2 участка
внутри живых функций). Ничего из этого не ломает игру — это уборка.

## 3. API, которое живёт только ради тестов

Не мёртвое, но в игре не вызывается: `SelectionController.select_units`/`clear_selection`,
`Squad.set_visibility_provider`/`get_slot_positions`/`is_column_formation`,
`SquadMarkerLayer.refresh_squads`/`get_marker_count`, `TrenchLayer.get_trench_count`/
`get_cover_point_near`, `TracererView.find_flight_slot`/`get_head_position`/`get_tail_position`,
`ShotGeometry.point_clearance`, `UnitIndex.get_rebuild_count`,
`RouteView.get_last_points`, вся публичная группа `FrontlineHUD.get_*` (10 методов).
Это осознанный тестовый шов, но именно он «держит» половину API — при рефакторинге
менять его нужно вместе с тестами.

Отдельно: **`SquadVisibility` подключён только в тестах** (`tests/m7_icons_test_runner.gd:356`),
ни одна арена не ставит провайдера, — то есть крючок тумана войны (BL-017) в игре не активен.

## 4. Дублирование и «вторые пути»

1. **Две камеры.** `systems/camera_rig.gd` (`CameraRig`, WASD + колесо + тачпад, работает на
   паузе) и аддон `addons/rts_camera_3d/rts_camera.gd` (`RTSCamera`, ПКМ-вращение, edge-pan,
   зум к курсору). В `WW1Map.tscn` теперь стоит вторая. Конфликт: у `RTSCamera` ПКМ —
   вращение камеры, а ПКМ в проекте — `order_move`; кроме того аддон сам регистрирует в
   рантайме `move_forward/backward/left/right`, `rotate_left/right`, `sprint`
   (`rts_camera.gd:288-307`), которых нет в `project.godot`.
2. **Два сигнала на один выстрел.** `EventBus.shot_visual_requested` (M7) и legacy
   `EventBus.shot_fired` (`unit.gd:1074`). `TracerView` держит дедупликацию по паре
   `(instance_id, shots_fired)` (`tracer_view.gd:53-55,165-178`) — хрупкая связь;
   тесты M7 отдельно проверяют legacy-линию.
3. **Второй путь «юнит без squad»** живёт во всех системах: `OrderController.issue_order`
   и `_issue_unit_order` (`:63,198`), `RouteView` (`get_display_path` против
   `get_display_route`), `SelectionController`, `EnemyAIController` (`issue_orders:70-86`),
   `Unit._reveal_health_bar` (HealthBar против полосы маркера). Обслуживает арены
   M1–M4 и старые тесты; это самая дорогая часть поддержки в проекте.
4. **Код-фолбэк сборки `FrontlineArena`.** `frontline_arena.gd:70-74` вызывает
   `_build_environment/_build_ground/_build_scenery/_spawn_forces` (~270 строк, константы
   позиций юнитов) только если сцена пуста. В `FrontlineArena.tscn` есть `Ground`,
   `PlayerForces`, `EnemyForces` и 12 юнитов — фолбэк недостижим, а позиции юнитов
   заданы в двух местах (константы и `.tscn`) и разъедутся при правке сцены.
5. **Дубли вспомогательного кода арен:** `_mark_navmesh_sources` —
   `frontline_arena.gd:84`, `terrain_arena.gd:53`, `squad_arena.gd:25`; связка
   `_build_terrain_nav_collider` + `_check_navigation_bake` — `terrain_arena.gd:151-196`
   и `ww1_map.gd:40-72` (почти построчно одинаковы).
6. **`combat_arena.gd` и `test_arena.gd`** — по 30 строк одинакового кода «HUD/PauseLabel»,
   при том что M4+ использует `FrontlineHUD`. `scenes/main.tscn` — пустая обёртка над
   `FrontlineArena.tscn`, нужна только проверке M0 (тест принимает и саму арену).
7. **Продублированные константы тела:** `Unit.BODY_RADIUS/BODY_HEIGHT` (`unit.gd:22-23`)
   и `ShotGeometry.BODY_RADIUS/BODY_HEIGHT` (`shot_geometry.gd:20-21`) — две копии одного
   габарита, правка одной разойдётся с другой.

## 5. Архитектурные замечания

1. **God objects.** `Unit` (1354 строки) — движение, бой, укрытие, «лежа», окапывание,
   связки, дым, гравитация, прокси-поля инспектора. `FrontlineHUD` (1063) — сборка
   ~40 узлов, раскладка, тексты, поиск данных по группам, стили. `Squad` (822) — приказы,
   слоты, сторож застревания, темп, медик, мораль. Слои AGENTS.md не нарушены
   (математика боя в `simulation/`), но внутри этих трёх файлов границы размыты.
2. **Статическое состояние на процесс.** `UnitIndex`, `CoverIndex`, `NavPath` (кэш
   `is_free`), `TerrainProbe`, `ShotGeometry._miss_rng`, `PerfCounters` — все статические;
   две арены в одном процессе конфликтуют, тесты обязаны звать `clear()`.
   `CoverIndex` это уже признаёт в `CONTEXT.md` («Известные баги/долги»).
3. **Ресурсы на каждый экземпляр.** `Unit._ready` создаёт собственные `StandardMaterial3D`
   (`_team_material` `:1341`, `_ring_material` `:1348`, `_sight_ring_material` `:1210`,
   `_fire_arc_material` `:1277`), а `_make_sight_ring_mesh` — свой `TorusMesh`
   (128×3 сегмента) на юнита (`:1201-1207`). При 400 юнитах замера M5 это ~1600 материалов
   (ломают батчинг/инстансинг по материалу) и 400 уникальных торов. Общий кэш материалов
   и один тор на радиус видимости дали бы тот же вид бесплатно.
4. **HealthBar строится всегда, показывается — никогда у бойцов отряда.**
   `_build_health_bar` (`:1176`) вызывается в `_ready` у всех, а `_reveal_health_bar`
   (`:1148`) выходит сразу при `squad != null`. В `SquadArena`/`TerrainArena` все юниты
   в отрядах → на арене всегда есть 32–64 невидимых полоски (2 `MeshInstance3D` + материал
   каждая).
5. **`PerfCounters` пишется в релизе, а читает его только стенд.** Инкременты стоят в
   горячих путях (`line_of_sight.gd:17`, `nav_path.gd:47`, `unit.gd:1005/1017/1024`,
   `cover_system.gd:41`), `snapshot()` зовут только `perf/bench_arena.gd` и тесты M5.
6. **HUD ищет данные по группам на каждом обновлении** (`_count_team`
   `frontline_hud.gd:921`, `_get_all_squads` `:893`) — раз в 0.25 с при 400 юнитах это
   полный обход групп. `ScenarioController.get_living_count`, `EnemyAIController._living_units`
   и `Squad._nearest_enemy_to` (`squad.gd:413-427`) делают то же самое, хотя есть
   `UnitIndex`.
7. **Хрупкое определение объектов карты:** `terrain_arena.gd:84-88` исключает узлы
   по списку имён (`CameraRig`, `CameraRig2`, `NavigationRegion3D`…) — правка имени узла
   в `demo_map.tscn` ломает разметку зданий.
8. **Контракты AGENTS.md соблюдены:** слои 1–6 совпадают с `project.godot`, `Always` у
   камеры/выделения/приказов/HUD/линии маршрута, `Pausable` у симуляции, трассеров,
   отрядов и дыма. «Правило вьюпорта» выполнено в `SquadArena`/`TerrainArena`/`WW1Map`;
   исключение — `FrontlineArena` (там остался недостижимый код-фолбэк, п. 4.4).

## 6. Репозиторий, данные и незакоммиченные правки

1. `addons/rts_camera_3d/` — **не в git**, но аддон уже включён в
   `project.godot:30` (`editor_plugins`) и используется сценой `WW1Map.tscn`. Плюс
   `rts_camera.tscn:3` ссылается на несуществующий uid скрипта (`uid://d0dp4d3kq0pp3`,
   фактический — `uid://bnxrj7cqdnrrh`) → при каждой загрузке сцены Godot печатает
   ошибку и читает скрипт по текстовому пути.
2. `scenes/arenas/WW1Map.tscn` — правка `CameraRig` → `RTSCamera` не закоммичена, и она же
   даёт 2 из 3 падений теста карты. **Важно:** `tools/ww1_map_generator.gd:543,648-652`
   пишет в сцену `CameraRig`; перезапуск генератора откатит правку и вернёт падения.
   Решение нужно закрепить в генераторе, иначе сцена и генератор разъезжаются.
3. `generated/ww1_terrain_assets.tres` — в `.tres` **вшита нормаль** (`ImageTexture`);
   Terrain3D предупреждает: «Texture ID 0 normal is saved in the scene. Save it as a file
   and link it». Стоит сохранить нормаль отдельным файлом, как альбедо.
4. Остатки отладки M8 в репозитории и не упомянуты ни в коде, ни в доках:
   `generated/probe_belt.res`, `generated/probe_mm.tscn`, `generated/probe_scene.tscn`.
5. Вес данных: `scenes/arenas/demo_map.tscn` — **26 МБ** текста в git (материал владельца,
   используется только `TerrainArena`), `demo/` — 24 МБ (демо Terrain3D, 30+ файлов),
   `addons/terrain_3d` — 64 МБ.
6. `addons/` и `demo/` — сторонний код, в ревизию не входит (подробно не читались).

## 7. Предупреждения парсера (лог редактора)

| Место | Предупреждение |
| :--- | :--- |
| `systems/formation.gd:50`, `:235` | Integer division (десятичная часть отбрасывается) — задумано, но шумит |
| `simulation/cover_index.gd:119` | Локальная `count` затеняет метод `count()` класса |
| `entities/unit.gd:402` | Локальная `target` затеняет поле `target` |
| `entities/unit.gd:1104` | Локальная `suppression` затеняет поле `suppression` |
| `entities/unit.gd:249` | `_entrench_tick_timer` не используется (см. §2) |
| `autoload/event_bus.gd:5-34` | 15× «signal declared but never explicitly used» — шум для шины сигналов |

## 8. Расхождения документации с кодом

| Документ | Что неверно |
| :--- | :--- |
| `PROJECT_MAP.md:40` | Указан `data/squad_profile.gd`, которого не существует — файл лежит в `systems/squad_profile.gd` (`data/*.gd` — только 5 профилей) |
| `PROJECT_MAP.md:39` | В списке сигналов `EventBus` нет `trench_progressed` |
| `PROJECT_MAP.md:76` | У `WW1Map.tscn` описана свободная камера/CameraRig — в рабочей копии `RTSCamera` |
| `CONTEXT.md:9-10` | «WW1-карта — 61 проверка, всё ок» — сейчас 58/61 |
| `CONTEXT.md:51` | «1362 проверки, все зелёные» — сейчас 1359 зелёных, 3 падения |
| `README.md` | Нет раздела и команды для `tests/ww1_map_test_runner.tscn` (в `PROJECT_MAP` он есть) |

## 9. Что не проверялось

- Плейтест и баланс (числа M8 в `CONTEXT.md` и так помечены как неплейтестенные).
- Профилировка (`perf/bench_arena.tscn` не запускался), draw calls и FPS.
- Визуал и поведение в редакторе (открытие сцен, вид во вьюпорте) — оценивалось по
  `.tscn`/SceneState, а не глазами.
- Сторонний код `addons/terrain_3d` (64 МБ) и `demo/` (24 МБ).
- Нагрузочные сценарии M5 (400 юнитов) и ручная приёмка M4/M8.

## 10. Рекомендации по приоритету

1. **Разобраться с камерой `WW1Map`** (владельцу): либо принять `RTSCamera` (тогда —
   поправить тест карты, генератор `tools/ww1_map_generator.gd` и добавить аддон в git),
   либо вернуть `CameraRig`. Пока правка не закоммичена, тест карты красный.
2. **Поправить 3 ожидания/дефекта:** uid скрипта в `addons/rts_camera_3d/rts_camera.tscn:3`,
   проверку групп `navmesh_source` в `tests/ww1_map_test_runner.gd:76-82`,
   и записать нормаль Terrain3D отдельным файлом.
3. **Уборка мёртвого кода (§2)** — 13 позиций, поведение не меняется.
4. **Дешёвые оптимизации:** общий кэш материалов юнита, один `TorusMesh` на радиус
   видимости, не строить `HealthBar` бойцам отряда (п. 5.3-5.4).
5. **Решение по legacy-путям** (M1–M4 арены) — либо оставить и пометить в
   `PROJECT_MAP.md` как «песочницы для тестов», либо вывести из обслуживания.
6. **Обновить `CONTEXT.md`/`PROJECT_MAP.md`/`README.md`** по §8 (структура не менялась,
   поэтому `PROJECT_MAP` правится только в строках фактов).
