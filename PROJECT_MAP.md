# PROJECT_MAP.md — Iron Line / Trench Command

| Путь | Ответственность |
| :--- | :--- |
| `AGENTS.md` | Контракт работы с ИИ, слои физики `1..6`, пауза (`Process Mode`), роли и отчётность |
| `CONTEXT.md` | Текущий статус, долги и следующий шаг (до ~60–80 строк) |
| `README.md` | Запуск игры и команды проверок M0–M3 |
| `Концепт.docx` | Восстановленная Word-копия: концепт и раздел с планом разработки M0–M5 |
| `docs/concept.md` | Канонический GDD, доктрины (оборона/атака) и ядро (LOS, броня, подавление) |
| `docs/roadmap.md` | Этапы M0–M5 и критерии приёмки |
| `docs/DECISIONS.md` | Короткий лог архитектурных решений (`DR-001`…`DR-013`) |
| `docs/BACKLOG.md` | Известные долги и отложенные задачи (`BL-xxx`) |
| `docs/M3_SCENE_SETUP.md` | Чек-лист владельцу: как расставить объекты M3 в `CombatArena` |
| `docs/reports/` | Отчёты по этапам; M0–M3 закрыты |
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
| `simulation/suppression_system.gd` | `SuppressionSystem`: подавление 0–100, множители скорости и точности, восстановление |
| `simulation/armor_facing.gd` | `ArmorFacing`: зоны `FRONT/SIDE/REAR/TRACKS`, сравнение брони с пробитием, рикошет; `FRONT_RICOCHET_CHANCE = 0.25` |
| `autoload/game_state.gd` | Тактическая пауза и скорость времени (`is_paused`, `toggle_pause`, `set_time_scale`) |
| `autoload/event_bus.gd` | Сигналы: `pause_changed`, `selection_changed`, `orders_changed`, `time_scale_changed`, `shot_fired`, `unit_damaged`, `unit_died`, `satchel_used` |
| `entities/unit.gd` | `Unit`: сторона, выделение, движение, бой, здоровье, подавление, `mobility`, броня, связки, `SightRangeRing`, `FireArc`; группа `Характеристики` — прокси-поля профиля (copy-on-write) |
| `entities/tank.gd` | `Tank`: бронированный юнит, корпус/башня/гусеницы примитивами, поворот корпуса по движению |
| `entities/field_gun.gd` | `FieldGun`: статичная пушка, ствол и сектор обстрела примитивами |
| `entities/smoke_cloud.gd` | `SmokeCloud`: цилиндр дыма на слое 5, `radius`, `height`, `duration` |
| `ui/health_bar.gd` | `HealthBar`: полоска здоровья над юнитом, появляется после первого урона |
| `ui/selection_box.gd` | Рамка выделения (Control, группа `selection_box`) |
| `scenes/entities/Unit.tscn` | Юнит: капсула, коллизия, кольцо выделения; профиль задаётся в сцене-арене |
| `scenes/entities/Tank.tscn`, `FieldGun.tscn`, `SmokeCloud.tscn` | Сцены-заготовки M3: танк, полевая пушка, дым; меши и коллизии лежат в сценах (видны в редакторе) |
| `scenes/entities/Obstacle.tscn` | Препятствие: куб 2×1.5×2 с коллизией, слой 4 `cover_hard` |
| `systems/camera_rig.gd` | `CameraRig`: движение WASD и зум колесом (до 60), работает на паузе (`Always`) |
| `systems/selection_controller.gd` | `SelectionController`: выделение кликом и рамкой, `Always`; убирает погибших из выделения |
| `systems/order_controller.gd` | `OrderController`: приказ по ПКМ, Shift+ПКМ в очередь, `Always` |
| `systems/route_view.gd` | `RouteView`: линия маршрута выделенных юнитов, видна на паузе |
| `systems/navigation_baker.gd` | `NavigationBaker`: печёт навмеш арены при старте по коллизиям |
| `systems/tracer_view.gd` | `TracerView`: трассеры выстрелов по `EventBus.shot_fired`, `Pausable` |
| `scenes/main.tscn` | Точка входа матча; инстансит `CombatArena` |
| `scenes/arenas/CombatArena.tscn`, `scenes/arenas/combat_arena.gd` | Боевая арена: поле 120×120, стрелки и пулемётный расчёт, укрытия, трассеры, HUD; объекты M3 добавляет владелец |
| `scenes/arenas/TestArena.tscn`, `scenes/arenas/test_arena.gd` | Песочница M1: три учебных юнита, навигация, маршрут, HUD |
| `tests/test_runner.tscn`, `tests/test_runner.gd` | Headless-проверки M0 |
| `tests/m1_test_runner.tscn`, `tests/m1_test_runner.gd` | Headless-проверки M1: камера, выделение, приказы, скорость времени |
| `tests/m2_test_runner.tscn`, `tests/m2_test_runner.gd` | Headless-проверки M2: данные, `LOSTest`, `SuppressionTest`, бой, трассеры, видимость, круг, арена |
| `tests/m3_test_runner.tscn`, `tests/m3_test_runner.gd` | Headless-проверки M3: `ArmorFacingTest`, `SmokeBlockTest`, `SatchelDisableTest`, сектор пушки, сцены M3, прокси-поля `Unit` |

Папки `data/` и `simulation/` заведены в M2. Слои физики и автозагрузки заданы в `project.godot`.
