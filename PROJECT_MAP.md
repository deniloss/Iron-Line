# PROJECT_MAP.md — Iron Line / Trench Command

| Путь | Ответственность |
| :--- | :--- |
| `AGENTS.md` | Контракт работы с ИИ, слои физики `1..6`, пауза (`Process Mode`), роли и отчётность |
| `CONTEXT.md` | Текущий статус, долги и следующий шаг (до ~60–80 строк) |
| `README.md` | Запуск игры, управление M4 и команды проверок M0–M4 |
| `Концепт.docx` | Восстановленная Word-копия: концепт и раздел с планом разработки M0–M5 |
| `docs/concept.md` | Канонический GDD, доктрины (оборона/атака) и ядро (LOS, броня, подавление) |
| `docs/roadmap.md` | Этапы M0–M5 и критерии приёмки |
| `docs/DECISIONS.md` | Короткий лог архитектурных решений (`DR-001`…`DR-013`) |
| `docs/BACKLOG.md` | Известные долги и отложенные задачи (`BL-xxx`) |
| `docs/M3_SCENE_SETUP.md` | Чек-лист владельцу: как расставить объекты M3 в `CombatArena` |
| `docs/reports/` | Отчёты по этапам; M0–M3 закрыты, отчёт M4 — с открытой ручной проверкой |
| `data/weapon_profile.gd` | `WeaponProfile`: урон, интервал, дальность, точность, подавление, `penetration` (уровень пробития) |
| `data/unit_profile.gd` | `UnitProfile`: здоровье, скорость, оружие, `sight_range`, подавление, броня, связки, сектор обстрела |
| `data/armor_profile.gd` | `ArmorProfile`: запас брони лба/борта/кормы/гусениц, шанс задеть гусеницы |
| `data/satchel_profile.gd` | `SatchelProfile`: `charges` (число связок), `use_range` |
| `data/weapons/rifle.tres`, `data/weapons/mg.tres` | Данные винтовки и пулемёта |
| `data/weapons/tank_gun.tres`, `data/weapons/field_gun.tres` | Данные танковой и полевой пушек |
| `data/units/rifleman.tres`, `data/units/mg_team.tres`, `data/units/stormtrooper.tres` | Стрелок, пулемётный расчёт, штурмовик со связками |
| `data/units/tank.tres`, `data/units/field_gun.tres` | Профили танка и полевой пушки |
| `data/armors/tank.tres`, `data/satchels/assault.tres` | Броня танка и связка гранат штурмовика (2 заряда) |
| `simulation/line_of_sight.gd` | `LineOfSight`: луч видимости по маске terrain + cover_hard + smoke_los_blocker |
| `simulation/nav_path.gd` | `NavPath`: путь по навмешу с запасом от стен, скругление поворотов, проверка свободной точки |
| `simulation/unit_index.gd` | `UnitIndex`: пространственная сетка юнитов по сторонам (ячейка 8 м), выборка кандидатов для скана цели |
| `simulation/perf_counters.gd` | `PerfCounters`: статические счётчики горячих путей для стенда M5 (LOS-лучи, сканы, кандидаты, сборки пути) |
| `simulation/shot_geometry.gd` | `ShotGeometry`: точка прилёта выстрела (hit/промах), скорость 160 м/с, обрыв о стены, капсула цели |
| `simulation/suppression_system.gd` | `SuppressionSystem`: подавление 0–100, множители скорости и точности, восстановление |
| `simulation/cover_point.gd` | M8: `CoverPoint` — позиция, нормаль, quality, capacity, radius, сектор ±60°; `protection_from(threat)` (фланг не режет) |
| `simulation/cover_system.gd` | M8: `CoverSystem` — «низкий луч» (тело +0.45 → глаза стрелка), качества 0.40/0.70, потолок 0.85, множители hit/damage/suppression |
| `simulation/cover_index.gd` | M8: `CoverIndex` — статический реестр точек (сетка 8 м, 256), `find_best`, `best_protection`, `has_free_cover`, занятость по capacity |
| `simulation/prone_state.gd` | M8: `ProneState` — пороги 35/20, удержание 1.5 с, поиск укрытия 20 м, множители лежачего |
| `simulation/entrenchment.gd` | M8: `Entrenchment` — 25 с, склон ≤15°, подавление, `quality_for` (0.35→0.85), лимит 40 |
| `simulation/morale_system.gd` | M8: `MoraleSystem` — HELD/PINNED/BROKEN, пороги 45/30/100, давление с потерями, подписи |
| `simulation/terrain_probe.gd` | M8: `TerrainProbe` — высота/нормаль/склон над Terrain3D (без него 0/UP), `build_nav_mesh(aabb, step)` — сетка высот |
| `simulation/armor_facing.gd` | `ArmorFacing`: зоны `FRONT/SIDE/REAR/TRACKS`, сравнение брони с пробитием, рикошет; `FRONT_RICOCHET_CHANCE = 0.25` |
| `autoload/game_state.gd` | Тактическая пауза и скорость времени (`is_paused`, `toggle_pause`, `set_time_scale`), сброс/рестарт матча (`reset_for_new_match`, `restart_match`), действие `R` |
| `autoload/event_bus.gd` | Сигналы: `pause_changed`, `selection_changed`, `orders_changed`, `time_scale_changed`, `shot_fired`, `shot_visual_requested`, `shot_impacted`, `unit_damaged`, `unit_died`, `satchel_used`, `smoke_deployed`, `command_feedback`, `match_ended`, `squad_selection_changed`, `squad_destroyed`, `squad_orders_changed`, `trench_progressed` |
| `systems/squad_profile.gd`, `data/squads/*.tres` | `SquadProfile`: id, display_name, kind, состав `members: Array[UnitProfile]`, spacing, route_clearance; 4 пехотных типа + танк + пушка |
| `data/units/medic.tres`, `grenadier.tres`, `at_rifleman.tres`, `data/weapons/at_rifle.tres` | Роли S2: медик (2 комплекта), гренадёр, ПТ-стрелок и ПТ-ружьё (pen 45) |
| `data/smoke_profile.gd`, `data/smokes/assault_smoke.tres` | `SmokeProfile`: заряды, дальность броска, радиус/высота/длительность облака |
| `entities/unit.gd` | `Unit`: сторона, выделение, движение по собственному маршруту (`_path`, допуск прибытия, антизастревание), бой, здоровье, подавление, `mobility`, броня, связки, ручные `throw_smoke`/`use_satchel_nearby`, `auto_use_satchel`, `SightRangeRing`, `FireArc`; группа `Характеристики` — прокси-поля профиля (copy-on-write), группа `Движение` — `route_clearance`, `route_rounding`, `arrival_radius`; runtime `squad`, `slot_index`, `speed_cap`, `last_order_skipped`, `medic_charges_left`, спасение медиком; очередь «летящих» выстрелов (урон по прилёту); M8: `get_cover_protection`, `_flying_cover`, `is_prone`/`_tick_prone`, `entrench_progress`/`_tick_entrench`, гравитация на Terrain3D |
| `entities/cover_point_node.gd` | M8: `@tool`-узел разметки укрытия (quality, capacity, radius, half_angle, normal_yaw), кольцо/флаг в редакторе, регистрация в `CoverIndex` |
| `entities/cover_source.gd` | M8: `CoverSource` — необязательное качество/сектор укрытия у коллайдера; `quality_of(collider, base, threat)` |
| `entities/tank.gd` | `Tank`: бронированный юнит, корпус/башня/гусеницы примитивами, поворот корпуса по движению, полуширина корпуса 1,35 м для запаса маршрута |
| `entities/field_gun.gd` | `FieldGun`: статичная пушка, ствол и сектор обстрела примитивами |
| `entities/smoke_cloud.gd` | `SmokeCloud`: цилиндр дыма на слое 5, `radius`, `height`, `duration` |
| `ui/health_bar.gd` | `HealthBar`: полоска здоровья над юнитом, появляется после первого урона |
| `ui/selection_box.gd` | Рамка выделения (Control, группа `selection_box`) |
| `scenes/entities/Unit.tscn` | Юнит: капсула, коллизия, кольцо выделения; профиль задаётся в сцене-арене |
| `scenes/entities/Tank.tscn`, `FieldGun.tscn`, `SmokeCloud.tscn` | Сцены-заготовки M3: танк, полевая пушка, дым; меши и коллизии лежат в сценах (видны в редакторе) |
| `scenes/entities/Obstacle.tscn` | Препятствие: куб 2×1.5×2 с коллизией, слой 4 `cover_hard` |
| `addons/rts_camera_3d/rts_camera.gd`, `rts_camera.tscn` | `RTSCamera` — единственная камера проекта: WASD/стрелки, колесо с зумом к курсору, Q/E, орбита `Alt+ПКМ`, СКМ — панорамирование; `Always`, `current = true`; действия `move_*`/`rotate_*`/`sprint` заданы в `project.godot` |
| `systems/squad.gd` | `Squad` (`@tool`, Node): члены по `member_paths`, стабильные слоты, один маршрут якоря (`get_display_route`), очередь приказов, потери, pace, сторож застревания, видимость (`is_visible_to_player`, `visibility_changed`) |
| `systems/squad_visibility.gd` | `SquadVisibility`: провайдер видимости отрядов для тумана войны (по умолчанию все видимы) |
| `systems/squad_profile.gd` | `SquadProfile` (Resource): состав отряда, spacing, route_clearance, kind |
| `systems/selection_controller.gd` | `SelectionController`: выделение кликом/рамкой своих — отряд целиком, `get_selected()`, `get_selected_squads()`, `Always` |
| `systems/order_controller.gd` | `OrderController`: ПКМ/Shift+ПКМ, отрядные приказы (`issue_squad_order`), сетка якорей по подходу, порционная раздача ≤2 отряда/физкадр; старый `issue_order` для юнитов без squad, `Always` |
| `systems/formation.gd` | `Formation`: слоты построения (`build_slots`), `build_squad_formation` — сетка или колонна в узком, уникальность слотов; шаг 1,8 / 4,0 / 3,0 м |
| `systems/route_view.gd` | `RouteView`: одна линия маршрута якоря на отряд (`get_display_route`, кэш), для юнитов без squad — `get_display_path`, видна на паузе |
| `systems/navigation_baker.gd` | `NavigationBaker`: печёт навмеш арены при старте по коллизиям |
| `systems/tracer_view.gd` | `TracerView`: полёт трассера 160 м/с со стриком и послесвечением, кольцевой буфер 512, пересборка меша раз в кадр, legacy-линия по `shot_fired`, `Pausable` |
| `systems/ability_controller.gd` | `AbilityController`: ручные команды `G` (связка) и `F` (дым), сообщения через `EventBus.command_feedback`, `Always` |
| `systems/scenario_controller.gd` | `ScenarioController`: победа/поражение по сторонам, лимит времени 8:00, пауза после исхода, `EventBus.match_ended` |
| `systems/enemy_ai_controller.gd` | `EnemyAIController`: простой ИИ — танк в центр, пехота на фланги, остановка в радиусе оружия; отрядные приказы для отрядов, старый путь для юнитов без squad |
| `ui/frontline_hud.gd` | `FrontlineHUD` (узел `HUD`, единый для арен): верхняя полоса с паузой/скоростью, таймер боя, мини-карта-заглушка, лента своих отрядов, карточки выделения, сообщения/подсказки, результат; создаёт рамку `HUD/SelectionBox`; `HUD/PauseLabel` |
| `ui/squad_icon_atlas.gd` | `SquadIconAtlas`: процедурные текстуры-заглушки иконок отрядов (6 типов, сторона, полоса живых) |
| `ui/squad_marker.gd` | `SquadMarker`: иконка над отрядом (Sprite3D, billboard, поверх слоёв), полоса `alive/initial`, скрытие при близкой `RTSCamera` и по видимости |
| `ui/squad_marker_layer.gd` | `SquadMarkerLayer`: слой маркеров арены, обновление полос и скрытие по туману |
| `scenes/main.tscn` | Сцена-обёртка: инстансит `FrontlineArena` под именем узла `CombatArena`; используется M0-проверкой |
| `scenes/arenas/FrontlineArena.tscn`, `scenes/arenas/frontline_arena.gd` | Играбельная арена M4: окружение и 12 юнитов лежат в `.tscn` и видны в редакторе; `RTSCamera`, контроллеры, навигация, ИИ и HUD добавляются в `_ready`; сценарий 6×6, ручные способности |
| `scenes/arenas/CombatArena.tscn`, `scenes/arenas/combat_arena.gd` | Прежняя боевая песочница M2–M3: поле 120×120, укрытия, трассеры, HUD; сохранена для проверок M2 |
| `scenes/arenas/TerrainArena.tscn`, `scenes/arenas/terrain_arena.gd` | M8.5: арена на карте владельца — инстансит `demo_map.tscn` (Terrain3D + 4 здания, `RTSCamera` — статический узел карты); **статические узлы .tscn** (видны во вьюпорте): 32 юнита, 8 Squad (4 отряда на сторону), 2 стенки с `CoverPointNode`, TrenchLayer, HUD, контроллеры; код только связывает контроллеры и строит производную физику — зданиям коллизия слоя 4 + `CoverSource(0.8)`, сетка высот навмеша; `F6`, главная сцена пока не она |
| `systems/trench_layer.gd` | M8: `TrenchLayer` — `CoverPoint` окопа (на 0.35), 2 MultiMeshInstance3D (бруствер + земля), сохранение после ухода, лимит 40, нормаль к ближайшему врагу |
| `scenes/arenas/WW1Map.tscn`, `scenes/arenas/ww1_map.gd` | Карта «WW1 Trench» 256×256 м: Terrain3D (окопы с бруствером 0.6 м, 90 воронок, гребень в ничейной земле), 4 полосы проволоки, 1464 мешка бруствера (2 слитые сетки = 2 draw calls), 6 домов, 50 `CoverPointNode`; навмеш по сетке высот (2761 полигон); статические узлы `.tscn`, включая `RTSCamera`; код только сетка высот навмеша |
| `scenes/props/WW1Farmhouse.tscn`, `scenes/props/WW1Barn.tscn` | Дома карты (примитивы): слой `cover_hard` (4), группа `navmesh_source`, `CoverSource` (0.8 / 0.6) |
| `tools/ww1_map_generator.gd`, `tools/generate_ww1_map.gd` | Детерминированный генератор карты: рельеф (noise + окопы + воронки + площадки), слитые сетки проволоки и мешков, ассеты рельефа, запись `WW1Map.tscn` с `RTSCamera` |
| `terrain_data_ww1/`, `generated/` | Данные рельефа карты (регион 256×256, шаг 1 м) и сгенерированные ассеты (`ww1_wire.res`, `ww1_sandbags.res`, `ww1_terrain_assets.tres`, `ww1_ground_mud_normal.res`) |
| `assets/generated/ww1_ground_mud.png` | Тайл-текстура земли карты (албедо рельефа Terrain3D) |
| `tests/ww1_map_test_runner.tscn` (+`.gd`) | Проверки карты «WW1 Trench»: окоп-укрытие настоящими лучами, проволока и мешки, дома, навмеш и пути — 61 |
| `docs/reports/2026-12-30-ww1-karta.md` | Отчёт: генерация карты, правки `TerrainProbe`/`CoverSystem`, допущения и непроверенное |
| `scenes/arenas/TestArena.tscn`, `scenes/arenas/test_arena.gd` | Песочница M1: три учебных юнита, навигация, маршрут, HUD |
| `scenes/arenas/SquadArena.tscn`, `scenes/arenas/squad_arena.gd` | Сцена M6: поле 120×120, 6 отрядов и 18 юнитов на сторону в `.tscn`, отрядное управление, состав по ролям |
| `tests/test_runner.tscn`, `tests/test_runner.gd` | Headless-проверки M0 |
| `tests/m1_test_runner.tscn`, `tests/m1_test_runner.gd` | Headless-проверки M1: камера, выделение, приказы, скорость времени |
| `tests/m2_test_runner.tscn`, `tests/m2_test_runner.gd` | Headless-проверки M2: данные, `LOSTest`, `SuppressionTest`, бой, трассеры, видимость, круг, арена |
| `tests/m3_test_runner.tscn`, `tests/m3_test_runner.gd` | Headless-проверки M3: `ArmorFacingTest`, `SmokeBlockTest`, `SatchelDisableTest`, сектор пушки, сцены M3, прокси-поля `Unit` |
| `tests/m4_test_runner.tscn`, `tests/m4_test_runner.gd` | Headless-проверки M4: дым и ручные команды, контроллер матча, ИИ, статическая арена и её узлы в `.tscn`, HUD, сброс состояния |
| `tests/m5_test_runner.tscn`, `tests/m5_test_runner.gd` | Headless-проверки M5: индекс юнитов, такт сканов и LOS, бюджет кандидатов, кэш `is_free` |
| `tests/m6_test_runner.tscn`, `tests/m6_test_runner.gd` | Headless-проверки M6 (S1): `SquadTest`, `SquadRouteTest`, `SquadArena`, HUD-карточка — 190 проверок |
| `tests/s2_test_runner.tscn`, `tests/s2_test_runner.gd` | Headless-проверки S2: составы 4 пехотных типов, медик, ПТ-ружьё, G/F отрядом, HUD — 64 проверки |
| `tests/s3_test_runner.tscn`, `tests/s3_test_runner.gd` | Headless-проверки S3: колонна в проходе 4 м, сторож застревания, pace, сетка якорей — 70 проверок |
| `tests/m7_tracer_test_runner.tscn`, `tests/m7_tracer_test_runner.gd` | Headless-проверки M7: полёт трассера, промах вне капсулы, урон по прилёту, совместимость — 79 проверок |
| `tests/m7_hud_test_runner.tscn`, `tests/m7_hud_test_runner.gd` | Headless-проверки M7: сетка HUD, таймер, мини-карта, лента, старые строки — 94 проверки |
| `tests/m7_icons_test_runner.tscn`, `tests/m7_icons_test_runner.gd` | Headless-проверки M7: атлас иконок, маркер, зум-порог, видимость, HealthBar — 100 проверок |
| `tests/m8_cover_test_runner.tscn`, `m8_prone_test_runner.tscn`, `m8_entrench_test_runner.tscn`, `m8_morale_test_runner.tscn`, `m8_terrain_test_runner.tscn` (`.gd` рядом) | Headless-проверки M8: укрытие 37, «лежа» 22, окапывание 28, мораль 32, терраин-арена 47 — всего 166 |
| `docs/M8_DESIGN.md`, `docs/M8_TERRAIN_COVER_SETUP.md`, `docs/reports/2026-12-30-m8-ukrytiya.md` | M8: проект (согласован, вердикт §10), чек-лист Terrain3D, отчёт реализации |
| `perf/bench_arena.tscn`, `perf/bench_arena.gd` | Стенд M5: N пехоты на сторону + танки/пушки, бой и трассеры, параметры через CLI после `--` |
| `perf/perf_probe.gd` | `PerfProbe`: окно замера (прогрев/замер), frame time median/p95/max, draw calls, память, JSON |
| `perf/baselines/*.json` | Замеры «до/после» M5 (`before-N`, `after-N`, `after-window-*`) |
| `docs/M4_MANUAL_CHECKLIST.md` | Ручной чек-лист владельца для играбельного среза M4 |
| `docs/reports/2026-12-29-m5-masshtab.md` | Отчёт M5: стенд, замеры «до/после», правки и риски |
| `docs/SQUADS_DESIGN.md` | Дизайн системы отрядов (Squad), утверждён владельцем 2026-12-29, реализован (M6) |
| `docs/M7_DESIGN.md` | Проект дизайна M7 «Читаемость боя» (трассеры, иконки отрядов, единый HUD) — ждёт вердикта владельца |
| `docs/reports/2026-12-29-m6-otryady.md` | Отчёт M6: отряды S1–S3, роли, тесты, отступления |
| `docs/reports/2026-12-30-m7-chitaemost.md` | Отчёт M7: трассеры с уроном по прилёту, иконки, единый HUD, тесты |
| `docs/reports/2026-12-31-rts-camera.md` | Отчёт: полный переход на `RTSCamera`, правки ввода/паузы/маркеров, тесты и доки |

Папки `data/` и `simulation/` заведены в M2, `perf/` — в M5, `data/squads/` — в M6,
`tools/`, `generated/`, `terrain_data_ww1/`, `scenes/props/` — карта «WW1 Trench» (2026-12-30).
Слои физики и автозагрузки заданы в `project.godot`.
