# M8 — «Укрытия, «лежа», окапывание и мораль отряда»: проект на вердикт владельца

Дата: 2026-12-30. Роль: Planner / Design (read-only, код и сцены не менялись).
Статус: **согласован и принят владельцем 2026-12-30 (все вопросы §9 — по рекомендациям), реализован.**
Отчёт: `docs/reports/2026-12-30-m8-ukrytiya.md`; факт реализации — §12.
Основание: `BL-014` (укрытия/лежа), `BL-015` (мораль); `BL-013` (ИИ) и `BL-017` (туман) — вне этапа.

## 0. Коротко

- **Делаем:** два уровня укрытий (геометрия + авторские точки), «лежа», окапывание
  с остающимся окопом, мораль отряда «держится / прижат / сломлен».
- **Не делаем:** ИИ отрядов (BL-013), туман (BL-017), звук (BL-011), артиллерию и AoE
  (BL-008/BL-020), новые слои физики, скелетные анимации, ECS.
- **Оценка:** 5 сессий (M8.1–M8.5) по 1,5–2 ч, 5 новых тест-раннеров; M0–M7 не правим.
- **Главные риски:** (1) низкий луч даёт частичное укрытие только в узкой полосе высот
  (~0.45–1.0 м над ногами цели) — высокие здания режут LOS полностью, а не частично;
  (2) навмеш на Terrain3D; (3) лишний луч на каждый выстрел в бюджете M5; (4) мораль может
  заблокировать игрока — лечится отложенным приказом и таймаутом.

## 1. Модель укрытия

### 1.1 Два уровня и правило суммы

| Уровень | Источник | Как считается | Направленность |
|:--|:--|:--|:--|
| **1, автоматический** | рельеф, бруствер, стена, здание, воронка | один физический луч «низкий», маска `terrain\|cover_hard` = 9 | нет: чистая геометрия |
| **2, авторский** | `CoverPoint` в сцене или созданный окопом | сектор ±60° от нормали | есть: фланг не режется |

`protection = clampf(maxf(protection_low, protection_point), 0.0, 0.85)`, считается **один раз
в момент выстрела** (§2). Фланговый огонь: авторская точка с нормалью «на противника» с фланга
даёт 0, а низкий луч — только если геометрия реально между стволом и телом. Дым (слой 5) в маску
луча **не входит**: он режет LOS (`LineOfSight.BLOCKER_MASK` = 25), но укрытием не считается.

### 1.2 `CoverPoint` — `simulation/cover_point.gd`

```gdscript
class_name CoverPoint
extends RefCounted
enum Kind { BREASTWORK, CRATER, TRENCH, ENTRENCHED, RUBBLE }
var id: int = 0
var kind: Kind = Kind.BREASTWORK
var position: Vector3 = Vector3.ZERO
var normal: Vector3 = Vector3.FORWARD   # горизонтальная нормаль «от укрытия к угрозе»
var quality: float = 0.60
var capacity: int = 2
var radius: float = 0.90                # зона «в укрытии»
var half_angle_degrees: float = 60.0
var persistent: bool = true
func protection_from(threat: Vector3) -> float:
	var to_threat: Vector3 = threat - position
	to_threat.y = 0.0
	if to_threat.length_squared() < 0.0001:
		return quality
	var angle: float = rad_to_deg(acos(clampf(normal.dot(to_threat.normalized()), -1.0, 1.0)))
	if angle >= 90.0:
		return 0.0
	if angle <= half_angle_degrees:
		return quality
	return quality * (1.0 - (angle - half_angle_degrees) / (90.0 - half_angle_degrees))
```

`capacity` не участвует в расчёте защиты: он нужен поиску укрытия (§3), чтобы отряд не
посылал в одну воронку больше бойцов, чем она вмещает. `persistent` — «остаётся на карте»
(окоп, бруствер); снимается только реестром при переполнении (§4).

| Источник | Как определяется | `quality` |
|:--|:--|:--|
| Грунт/рельеф | луч попал в слой 1 (`terrain`) | 0.40 |
| Твёрдое | луч попал в слой 4 (`cover_hard`) | 0.70 |
| `CoverSource` на здании | компонент переопределяет базу | 0.30–0.90 |
| Бруствер / окоп (авторский) | `CoverPointNode` в сцене | 0.60 / 0.70 |
| Воронка | `CoverPointNode`, нормаль — от центра | 0.40 |
| Вырытый окоп | прогресс 0.35 → 1.0 | 0.35 → 0.85 |

### 1.3 «Низкий луч» — `simulation/cover_system.gd`

```gdscript
class_name CoverSystem
extends RefCounted
const RAY_MASK: int = (1 << 0) | (1 << 3)   # как ShotGeometry.BLOCKER_MASK
const LOW_RAY_HEIGHT: float = 0.45          # точка тела цели
const LOW_RAY_OFFSET: float = 0.35          # сдвиг старта к стрелку, чтобы не поймать свою землю
const MIN_HIT_DISTANCE: float = 0.35
const TERRAIN_QUALITY: float = 0.40
const HARD_QUALITY: float = 0.70
const MAX_PROTECTION: float = 0.85
## {"quality": float, "collider": Object}: базу решает слой, `CoverSource` накладывает
## вызывающий (`Unit`) — так `simulation/` не зависит от сцен.
static func low_ray(world: World3D, body_point: Vector3, eye_point: Vector3) -> Dictionary:
	var miss: Dictionary = {"quality": 0.0, "collider": null}
	if world == null:
		return miss
	PerfCounters.cover_rays += 1
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		body_point, eye_point, RAY_MASK
	)
	var hit: Dictionary = world.direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return miss
	if (hit["position"] as Vector3).distance_to(body_point) < MIN_HIT_DISTANCE:
		return miss
	var collider: Object = hit["collider"]
	var layer: int = 0
	if collider is CollisionObject3D:
		layer = (collider as CollisionObject3D).collision_layer
	return {"quality": TERRAIN_QUALITY if (layer & 1) != 0 else HARD_QUALITY, "collider": collider}
```

Старт луча: `global_position + UP * 0.45 + (к стрелку).normalized() * 0.35`; конец —
`shooter.get_eye_position()` (1.3 м). Юниты луч не останавливают: слои 2/3 в маску не входят.

**Осознанное следствие.** Глазной луч идёт 1.3 → 1.0 м, низкий — 0.45 → 1.3 м, поэтому
частичное укрытие уровня 1 возникает, только когда преграда выше ~0.45 м и ниже линии глаз
(~1.0 м у цели). Бруствер `FrontlineArena` — 4.0×1.0×0.7 при `y = 0.5` (`_add_cover_block`),
ровно на границе: глазной луч проходит на 2–3 см выше, низкий упирается. Отсюда: (а) авторские
`CoverPoint` на брустверах и окопах обязательны; (б) высокие здания честно режут LOS полностью
(`can_see == false`, стрельбы нет) — не баг; (в) `LOW_RAY_HEIGHT` 0.45 → 0.35 — единственная
ручка, расширяющая полосу.

### 1.4 `CoverIndex` — статический реестр (прецедент `UnitIndex`)

`simulation/cover_index.gd`: сетка 8 м, `clear()`, `register(point)`, `unregister(point)`,
`find_best(position, radius, threat, max_results = 4) -> Array[CoverPoint]` (3×3 ячейки, фильтр
«точка в радиусе `radius`», сортировка по `protection_from(threat)` и дистанции), лимит
`MAX_POINTS = 256`.
Статический реестр обязан чиститься в `_ready` арены — иначе тесты протекают друг в друга.

### 1.5 Авторская разметка

- `entities/cover_point_node.gd` — `CoverPointNode extends Node3D`, `@export` (`kind`, `quality`,
  `capacity`, `radius`, `half_angle_degrees`, `normal_yaw_degrees`); в `_ready` создаёт
  `CoverPoint` и регистрирует, в `_exit_tree` снимает. Виден в редакторе (кольцо + флаг нормали).
- `entities/cover_source.gd` — `CoverSource extends Node3D` (`quality`, `sector_yaw_degrees`),
  ребёнок здания; статический `quality_of(collider, base)` ищет компонент у коллайдера и до
  3 родителей, иначе возвращает `base`.

## 2. Интеграция в бой

В боевой части меняется только `entities/unit.gd` (+ счётчики в `simulation/perf_counters.gd`);
`LineOfSight`, `ShotGeometry`, `can_see`, `get_hit_chance()` **не трогаем** (M2/M7 зелёные).

| Место | Что добавляется |
|:--|:--|
| `Unit._fire_at` | `var cover: float = enemy.get_cover_protection(self)`; бросок `_rng.randf() < get_hit_chance() * CoverSystem.hit_factor(cover) * enemy.get_prone_hit_factor()` |
| `_queue_flying_shot` | параллельный массив `_flying_cover: PackedFloat32Array` — защита фиксируется в момент выстрела |
| `_tick_flying_shots` | `damage *= CoverSystem.damage_factor(cover, victim.is_armored()) * victim.get_prone_damage_factor()`; `suppression *= CoverSystem.suppression_factor(cover) * victim.get_prone_suppression_factor()` |
| `take_damage`, `add_suppression` | **не меняются**: множители приходят готовыми, броня и медик работают как раньше |
| `Unit.get_cover_protection(shooter)` | `maxf(low, point)` под `MAX_PROTECTION`, где `low` — `CoverSource.quality_of()` поверх `CoverSystem.low_ray()` |
| `PerfCounters` | `cover_rays`, `cover_queries` |

`_remove_flying_shot` обязан снимать `_flying_cover` тем же swap-remove, что и остальные
четыре массива, — иначе индексы разъедутся и урон начнёт применяться не тому выстрелу.

```gdscript
static func hit_factor(protection: float) -> float:
	return 1.0 - HIT_REDUCTION * clampf(protection, 0.0, MAX_PROTECTION)
static func damage_factor(protection: float, armored: bool) -> float:
	return 1.0 if armored else 1.0 - DAMAGE_REDUCTION * clampf(protection, 0.0, MAX_PROTECTION)
static func suppression_factor(protection: float) -> float:
	return 1.0 - SUPPRESSION_REDUCTION * clampf(protection, 0.0, MAX_PROTECTION)
```

| Величина | Формула | При `P = 0.85` |
|:--|:--|:--|
| Шанс попадания | `1 − 0.60·P` | ×0.49 |
| Урон (пехота) | `1 − 0.55·P` | ×0.53 |
| Урон (броня) | `1.0` | ×1.0 |
| Подавление | `1 − 0.50·P` | ×0.58 |

**Броня:** укрытие режет только подавление (экипаж), урон — нет: он уже решён `ArmorFacing`
(зона/пробитие/рикошет), второй множитель — двойной учёт и необъяснимое «лоб не пробит, но урона
меньше». **Сигналы:** новых в `EventBus` не нужно, точка прилёта уже публикуется `shot_impacted`;
для морали — локальный `Squad.morale_changed(state)`. **Не трогаем:** `ShotGeometry` (капсула
0.4×1.6, 160 м/с), `TracerView`, `_find_target`, `_can_engage`, `_fire_cooldown`.
`can_see` кодом не меняется — укрытие не блокирует LOS, иначе стрельбы бы не было вовсе, — но
через `get_target_point()` лежащий виден по более низкой точке (см. §3).

## 3. «Лежа»

Состояние `Unit`, не анимация: `is_prone: bool`, `_prone_timer: float`; математика —
`simulation/prone_state.gd` (вход 35, выход 20, удержание 1.5 с, поиск укрытия 20 м, такт 0.4 с).

| Условие | Правило |
|:--|:--|
| Лечь | `suppression ≥ 35` **и** в 20 м нет свободного `CoverPoint` **и** нет приказа движения **и** не бронирован |
| Встать | `suppression ≤ 20` при удержании ≥ 1.5 с, **или** любой `order_move`, **или** рядом (≤ 3 м) освободился `CoverPoint` |

Эффекты: входящий урон ×0.70, подавление ×0.60, шанс попадания по нему ×0.85, скорость ×0.40,
`get_target_point()` = `+0.35` вместо `+1.0`. Приказ важнее: `order_move` поднимает сразу,
«держать» (нет приказа) — нет. Наступление запрещено по определению: без приказа юнит не идёт,
с приказом он уже встал. Множители отдают три метода `Unit` (`get_prone_damage_factor`,
`get_prone_suppression_factor`, `get_prone_hit_factor`) — `1.0`, если не лежит.

**Визуал без скелета:** у `Body` (капсула 0.4×1.6, `position.y = 0.8`) при лежании
`rotation_degrees.x = 78`, `position.y = 0.28` — один узел, ноль новых draw calls.
`CollisionShape3D` остаётся вертикальной: физика и навмеш не меняются.
**M7 не ломается:** трассер по-прежнему кончается в `aim` (снимок `get_target_point`), капсула
промаха — 0.4×1.6. Лежащий визуально ниже, но геометрия промаха считается по стоячей капсуле —
известное упрощение, не баг.

**Видимость:** `get_target_point()` читают ещё `can_see`, `_find_target`/`_can_engage` и
`ShotGeometry`. Лежащий виден по более низкой точке: за низким гребнем его можно перестать
видеть — это желаемое поведение, но тесты, которые ждут `+1.0`, должны брать точку у стоящего.

## 4. Окапывание

| Слой | Что | Где |
|:--|:--|:--|
| Данные | `has_shovel: bool = false`, `entrench_rate: float = 1.0` | `data/unit_profile.gd` |
| Математика | `simulation/entrenchment.gd` (скорость, склон, качество) | новый файл |
| Состояние | `entrench_progress: float`, `_entrench_idle: float` | `entities/unit.gd` |
| Визуал и точки | `systems/trench_layer.gd` (`TrenchLayer`, `Pausable`) | новый файл, узел арены |
| Рельеф | `simulation/terrain_probe.gd` (`height_at`, `normal_at`) | новый файл |

Копает пехота с лопатой, неподвижная ≥ 1.5 с, без приказов, на склоне ≤ 15°. Полный окоп —
**25 с** при `entrench_rate = 1.0`; `rate = entrench_rate / 25 · slope_factor · (1 − 0.6·suppression/100)`,
`slope_factor = lerp(1.0, 0.5, slope/15°)`. На прогрессе **0.35** появляется `CoverPoint`
(`quality = lerp(0.35, 0.85, progress)`, `capacity = 1`, `radius = 1.0`, нормаль — к ближайшему
противнику в момент создания), на 1.0 он же получает полное качество.

**Окоп остаётся, когда юнит ушёл — да.** Это свойство местности, а не бойца; без этого
доктрина «окопался — наступай дальше» не читается, а цена — визуал и запись в `CoverIndex`.
Ограничения: `capacity = 1`, лимит **40 окопов** на арену, при переполнении старейший снимается
вместе с точкой.

**Физической коллизии окопу не даём.** Слой 4 — это и `NavPath.BLOCKER_MASK` (9), и
`LineOfSight` (25): юнит запрётся в собственной яме, навмеш перепечётся, LOS начнёт резаться
о свою бровь. Окоп — **логическое** укрытие (уровень 2) плюс меш; трассеры летят над ним.

**Визуал и бюджет отрисовки.** Один `MultiMeshInstance3D` на брустверы (инстанс — единичный
куб, масштабируется в `w × h × d`) и один на «землю» (плоский цилиндр `h = 0.04`):
**2 draw calls на все окопы арены**, `cast_shadow = OFF`. На окоп — 6–8 сегментов дугой 120°
плюс 2 траверса, все они инстансы одного `MultiMesh`. Рост **постепенный**: на шаге прогресса
0.1 (10 Гц, только у копающих) переписываются трансформы инстансов этого окопа —
`set_instance_transform` на 8–10 инстансов, доли микросекунды; чаще не нужно, разницы между
10 и 60 Гц у земляной насыпи глаз не видит. Пороги 0.35 (появился `CoverPoint`) и 1.0
(полный окоп) остаются для логики и сообщений. Подгонка к рельефу — `TerrainProbe.normal_at()`
и `height_at()`; на склоне > 15° копать нельзя, «висящих» окопов не бывает. `Decal` не берём:
лишний материал и проход.

**HUD:** в карточке выделения (`_format_squad_card`) при `0 < entrench_progress < 1` — строка
«Окапывается: N %», при `is_prone` — «Лежит». Строки добавляются только при активном
состоянии, чтобы не ломать проверки текста карточки M6/M7.

## 5. Мораль отряда

`simulation/morale_system.gd`: `enum State { HELD, PINNED, BROKEN }` и чистая
`evaluate(current, avg_suppression, loss_fraction) -> State`; `pressure = avg_suppression *
(1.0 + loss_fraction)` (0…200).

| Переход | Условие |
|:--|:--|
| HELD → PINNED | `pressure ≥ 45` |
| PINNED → HELD | `pressure ≤ 30` |
| PINNED → BROKEN | `pressure ≥ 100` |
| BROKEN → PINNED | `pressure ≤ 45` **и** `recover_timer ≥ 8 с` без нового подавления |
| PINNED → HELD (после BROKEN) | обычный выход по 30 |

Поведение — в `systems/squad.gd`, такт 0.5 с. `Squad._process` сейчас выходит рано при пустых
приказах, поэтому такт морали выносится **до** этого `return`.

- **PINNED:** приказ принимается, но не раздаётся — точка в `_pending_order`, отряд стоит,
  `command_feedback` «Отряд прижат — не может наступать». Приказ на отход (точка дальше от
  ближайшего врага, чем якорь) выполняется сразу; при возврате в HELD отложенный приказ
  выполняется один раз.
- **BROKEN:** автоотход на 25 м от ближайшего врага + «Отряд сломлен — отходит»;
  наступательные приказы отклоняются, как в PINNED.
- **Восстановление:** `_recover_timer` растёт только при `avg_suppression ≤ 10` и враге дальше
  `sight_range`; новое подавление сбрасывает его.

HUD: строка «Мораль: держится / прижат / сломлен» в карточке выделения
(`FrontlineHUD._format_squad_card`, после имени). Лента (`_refresh_roster`) **не меняется** —
её текст проверяют тесты M7 (`get_roster_rows_text()` — «Имя N/M»). Если тест M6 сравнивает
карточку целиком, строка добавляется только при `state ≠ HELD` (решается на M8.4).

## 6. Terrain3D и карта владельца

Проверено по `addons/terrain_3d/csharp/*.cs` (1.1.0, `plugin.cfg`): `terrain.data` →
`Terrain3DData` с `get_height(global_pos)`, `get_surface_height(global_pos)`,
`get_normal(global_pos)`, `is_in_slope(...)`; `terrain.bake_mesh(lod, filter) -> Mesh`; свойства
`collision_mode` (`Disabled=0, DynamicGame=1, DynamicEditor=2, FullGame=3, FullEditor=4`),
`collision_layer`, `collision_mask`, `data_directory`, `region_size`. В `demo_map.tscn` у
`Terrain3D` заданы только `data_directory`, `material`, `assets`, `top_level = true` —
**`collision_mode` не задан**, значение по умолчанию `[НЕ ПРОВЕРЕНО]`.

Чек-лист владельцу (`demo_map.tscn` / `TerrainArena.tscn`):

| № | Что включить | Зачем |
|:--|:--|:--|
| 1 | `collision_mode = FullGame (3)`, `collision_layer = 1` (`terrain`), `collision_mask = 0` | без этого низкий луч и LOS не увидят рельеф |
| 2 | здания: `StaticBody3D` на слое 4 в группе `navmesh_source`, ребёнком — `CoverSource` (`quality` 0.3–0.9) | бейкать нечего: укрытие даёт геометрия, качество — компонент |
| 3 | брустверы и окопы: `CoverPointNode` рядом с блоком, нормаль на противника | направленность и цель для «куда лечь» |
| 4 | навмеш: `NavigationBaker` печёт по группе `navmesh_source`, а `NavigationMesh` сцены оставлен на дефолтном типе разбираемой геометрии — **меши**, не коллайдеры. Коллайдер Terrain3D — внутренний объект расширения, узла в дереве нет, в группу он не попадёт. Рабочий путь: `TerrainProbe.build_nav_mesh(aabb, step = 2.0)` — локальная сетка высот по `get_height` (60×60 выборок, ~7 тыс. треугольников) в скрытом `MeshInstance3D` (`visible = false`, `cast_shadow = OFF`) под узлом группы | навмеш повторяет рельеф площадки, полная печь по всей карте не нужна; если в инспекторе стоит `Static Colliders` — вернуть `Mesh Instances` или `Both` |
| 5 | полигон `TerrainArena.tscn`: планировка `SquadArena` (120×120) в координатах `demo_map` (`-147.2, 423.1`); покрытие регионов `[НЕ ПРОВЕРЕНО]`; `FrontlineArena` не трогаем, в `SquadArena` только `CoverPointNode`, главную сцену не переключаем | используем существующие `terrain_data` |

`simulation/terrain_probe.gd` — прослойка `set_terrain(node)`, `height_at(pos)`, `normal_at(pos)`;
если террейн не задан или ссылка невалидна (`is_instance_valid`), возвращает `0.0` и
`Vector3.UP`. `Unit` и `TrenchLayer` не зависят от типа расширения и работают на плоских аренах.

### Вертикаль: юниты на рельефе (обязательная правка M8.5)

Сейчас `Unit._tick_movement` выставляет `velocity = to_target.normalized() * speed`, то есть
`velocity.y` всегда 0, гравитации нет. На плоской арене это незаметно, на Terrain3D юнит
не опускается со склона и не поднимается на него — «вмораживается» в высоту спавна, а на
склоне его либо выталкивает коллизией, либо он тонет. В `demo_map.tscn` единственный `Unit`
стоит на `y = 0.108`, то есть высота не бралась из `get_height`.

Что добавить (M8.5, только `entities/unit.gd`):

- `GRAVITY = 9.8`, `FLOOR_SNAP = 0.4`; в `_tick_movement` после горизонтальной скорости:
  `if not is_on_floor(): velocity.y -= GRAVITY * delta`, иначе `velocity.y = 0.0`.
  `move_and_slide()` уже вызывается. В ветке «нет приказа/маршрута» горизонталь тоже гасим,
  а гравитацию применяем, только если юнит не на полу (иначе лишний `move_and_slide` в кадре).
- `floor_max_angle = deg_to_rad(45.0)`, `floor_snap_length = FLOOR_SNAP` в `_ready`.
- Спавн: `global_position.y = TerrainProbe.height_at(pos) + 0.05`, если террейн задан.
- Тест: на `TerrainArena` боец проходит вверх и вниз по склону 10–15°, не висит и не тонет;
  на `SquadArena` все прежние проверки маршрута зелёные (на полу `is_on_floor()` истинно,
  поведение не меняется).

## 7. План M8.1–M8.5 (по 1 сессии)

| Шаг | Файлы | Проверяем | Критерий готовности |
|:--|:--|:--|:--|
| **M8.1 Укрытие** | `simulation/cover_point.gd`, `cover_index.gd`, `cover_system.gd`; `entities/cover_point_node.gd`, `cover_source.gd`; `entities/unit.gd` (`get_cover_protection`, `_fire_at`, `_flying_cover`, `_tick_flying_shots`); `simulation/perf_counters.gd`; 6–8 `CoverPointNode` в `SquadArena` | сектор ±60°, `max()` уровней, потолок 0.85, множители, фланг режет авторскую точку | `CoverTest` зелёный; за бруствером меньше урона и подавления; M0–M7 зелёные |
| **M8.2 «Лежа»** | `simulation/prone_state.gd`; `entities/unit.gd` (`_tick_prone`, `order_move`, `get_target_point`, визуал `Body`) | гистерезис 35/20, приказ поднимает, множители, трассер M7 цел | `ProneTest` зелёный; под огнём ложится, по приказу встаёт; `TracerFlightTest` зелёный |
| **M8.3 Окапывание** | `data/unit_profile.gd`, `data/units/*.tres`; `simulation/entrenchment.gd`, `terrain_probe.gd`; `systems/trench_layer.gd`; `entities/unit.gd` | 25 с, склон 15°, точка на 0.35, окоп остаётся, лимит 40, 2 draw calls | `EntrenchTest` зелёный; окоп работает для другого бойца; draw calls не выросли |
| **M8.4 Мораль** | `simulation/morale_system.gd`; `systems/squad.gd` (такт, `_pending_order`, отход); `ui/frontline_hud.gd` | пороги и гистерезис, отказ наступления, автоотход, восстановление, HUD | `MoraleTest` зелёный; прижат — не идёт и сообщает; сломлен — отходит; M6/M7 HUD зелёные |
| **M8.5 Полигон и приёмка** | `scenes/arenas/TerrainArena.tscn`, `terrain_arena.gd`; `simulation/terrain_probe.gd` (навмеш-меш); `entities/unit.gd` (гравитация, спавн по высоте); тюнинг чисел | рельеф как укрытие, здание через `CoverSource`, юнит ходит по склону, навмеш цел | `TerrainCoverTest` зелёный; 60-секундный чек-лист; замер ≤ бюджета M5; отчёт |

Точки согласования: после M8.1 (числа укрытия), после M8.3 (окоп и лимит), после M8.4
(жёсткость морали), перед M8.5 (полигон и главная сцена).

## 8. Тесты и бюджет

Новые раннеры по образцу `tests/m7_tracer_test_runner.*` (`process_mode = ALWAYS`, `quit(code)`):

| Раннер | Наборы и суть |
|:--|:--|
| `tests/m8_cover_test_runner.tscn` | **CoverTest**: сектор 0/60/75/90°, `max()` уровней, потолок 0.85, `hit/damage/suppression_factor`, броня не режет урон, `CoverIndex` (`register`, `find_best`, `clear`), лимит точек |
| `tests/m8_prone_test_runner.tscn` | **ProneTest**: вход 35 / выход 20, удержание 1.5 с, `order_move` поднимает, `get_target_point` = +0.35, множители, `ShotGeometry` не изменился |
| `tests/m8_entrench_test_runner.tscn` | **EntrenchTest**: 25 с при `rate = 1`, склон 14° копает / 16° нет, `quality_for`, точка на 0.35, окоп жив после ухода, лимит 40 и вытеснение, 2 `MultiMeshInstance3D` |
| `tests/m8_morale_test_runner.tscn` | **MoraleTest**: пороги и гистерезис, `pressure`, отказ наступления + `command_feedback`, автоотход BROKEN, восстановление 8 с, текст карточки |
| `tests/m8_terrain_test_runner.tscn` | **TerrainCoverTest**: луч через гребень, `CoverSource` переопределяет качество, дым укрытием не считается, навмеш после окопов не изменился |

Ручная проверка за 60 секунд (`SquadArena`, затем `TerrainArena`): (1) отряд за бруствером —
урон и подавление ниже, чем в поле; (2) обход с фланга — авторская точка не работает;
(3) подавленный боец без укрытия ложится, приказ поднимает; (4) через ~10 с видна насыпь,
отошёл и вернулся — окоп на месте; (5) «прижат» — приказ наступления отклонён с сообщением,
подавление снято — отряд идёт; (6) FPS и draw calls не хуже M5.

Бюджет: +1 луч на выстрел (было 1 на обрезку трассера), +1 `PackedFloat32Array` на стрелка,
такт «лежа» 0.4 с (только при подавлении > 25), окопы — 2 draw calls, 0 новых лучей в кадре.
Навмеш-меш строится один раз при загрузке арены (60×60 выборок `get_height` + ~7 тыс.
треугольников), в кадре не стоит ничего.
Цель: p95 ≤ +0.5 мс к M5 (8,3 мс headless / 60 FPS оконно, 492 draw calls). Если `cover_rays`
покажет пик — кэш защиты на 0.25 с по паре `(цель, стрелок)`, но только после замера.

## 9. Вопросы владельцу

1. **Числа укрытия:** 0.40 грунт / 0.70 твёрдое, потолок 0.85, урон ×0.53, попадание ×0.49,
   подавление ×0.58 — берём старт? (рекомендация: да, тюнинг в `.tres`).
2. **«Лежа»:** порог 35/20 и «любой приказ поднимает» — или нужна команда «держать»?
   (рекомендация: без новой команды).
3. **Окоп остаётся после ухода** и лимит 40 на арену — да? (рекомендация: да).
4. **У кого лопата:** стрелок, штурмовик, ПТ — да; пулемётчик, медик, техника — нет?
   (рекомендация: так; поле в `UnitProfile`).
5. **«Сломлен» отходит сам** на 25 м или только отказывается наступать? (рекомендация: отходит).
6. **Terrain3D:** играем на рельефе или M8 остаётся на плоских аренах, а рельеф — полигон?
   (рекомендация: полигон в M8.5, бой на плоском).
7. **Главная сцена:** оставить `FrontlineArena.tscn` до приёмки M8? (рекомендация: да).
8. **Окоп без физической коллизии** — подтверждаем? (рекомендация: да).

## 10. Вердикт владельца (2026-12-30)

1. Числа укрытия — **приняты по рекомендациям** (0.40/0.70, 0.85, ×0.49/×0.53/×0.58).
2. «Лежа» и приоритет приказа — **приняты** (35/20, любой приказ поднимает).
3. Окоп и лимит — **приняты** (остаётся, лимит 40).
4. У кого лопата — **приняты** (стрелок, штурмовик, ПТ-стрелок).
5. Поведение «сломлен» — **принято** (отходит сам на 25 м).
6. Terrain3D и полигон — **приняты**; сцена — на основе `demo_map.tscn` (здания на карте).
7. Главная сцена — **приняты** (пока `FrontlineArena.tscn`, до приёмки M8).
8. Окоп без коллизии — **принято**.

## 11. Риски и что вне этапа

- **R1. Узкая полоса частичного укрытия** (§1.3): уровень 1 даёт меньше, чем ждёшь от «здания
  сами становятся укрытием». Лечится авторскими точками, а не подкруткой лучей.
- **R2. Мораль блокирует игрока:** отказ наступления при PINNED раздражает при низком пороге;
  лечится отложенным приказом, автозапуском и таймаутом 8 с.
- **R3. Навмеш на Terrain3D** (`[НЕ ПРОВЕРЕНО]`): коллайдер расширения не в группе
  `navmesh_source`, а навмеш печётся по мешам. Рабочий путь — локальная сетка высот в
  `MeshInstance3D` (§6, п. 4). Если скрытый узел не парсится, держим меш видимым на 0,2 м ниже
  поверхности; если и это не выйдет, M8.5 остаётся на плоском навмеше и рельефе-визуале —
  отдельное решение.
- **R4. Лишний луч на выстрел:** 400 пулемётчиков × 6 выстр./с ≈ 2400 лучей/с; замер обязателен,
  при пике — кэш 0.25 с, а не отказ от механики.
- **R5. Тесты:** `get_hit_chance()` и `can_see` не меняются, M2/M7 не трогаем; риск — карточка
  HUD M6 (строка морали) и порядок `Squad._process`.
- **R6. Баланс не проверен плейтестом** — все числа помечены как настраиваемые.
- **R7. Юниты не следуют рельефу** (§6, «Вертикаль»): без гравитации на Terrain3D они «вмораживаются»
  в высоту спавна. Это не косметика, а блокер M8.5 — правка `Unit` входит в шаг, а не в «потом».
- **Вне этапа:** ИИ отрядов (BL-013), туман (BL-017), звук (BL-011), артиллерия и AoE (BL-008,
  BL-020), трассер танка (BL-021), Alt-карточка (BL-009), новые слои физики, скелетные
  анимации, ECS, мультиплеер.

## Что дальше

Чтобы Implementer стартовал, нужны **3 решения**:

1. **Модель и числа укрытия** (вопросы 1 и 8): два уровня, `max()`, сектор ±60°, потолок 0.85,
   урон ×0.53 / попадание ×0.49 / подавление ×0.58, броня режет только подавление.
2. **Окоп и «лежа»** (вопросы 2–4): окоп остаётся, лимит 40, без коллизии; лопата у стрелка,
   штурмовика и ПТ; приказ поднимает бойца.
3. **Мораль и полигон** (вопросы 5–7): «сломлен» отходит сам на 25 м; Terrain3D — отдельный
   полигон `TerrainArena` в M8.5; главная сцена не меняется до приёмки.

## 12. Факт реализации (2026-12-30)

- Всё из §1–§5 и §7 сделано; отчёт — `docs/reports/2026-12-30-m8-ukrytiya.md`.
  Тесты M8: cover 37, prone 22, entrench 28, morale 32, terrain 47; M0–M7/S2/S3 зелёные.
- **Правка после замечания владельца (2026-12-30):** юниты, отряды, стенки, `CoverPointNode`,
  контроллеры и HUD теперь статические узлы `TerrainArena.tscn` (32 юнита, 8 Squad) — видны
  и правятся во вьюпорте/инспекторе. Код `_ready` больше не спавнит и не добавляет их;
  `terrain_arena.gd` только связывает контроллеры, достраивает производную физику
  (коллизии зданий, сетка высот навмеша) и переносит камеру. Правило зафиксировано в
  `AGENTS.md`; terrain-тест читает `.tscn` (SceneState) и проверяет 32 юнита/8 Squad.
- `TerrainArena.tscn` **инстансит `demo_map.tscn`** (не копия): правки карты владельца
  (здания, рельеф) сразу видны полигону. Главная сцена не менялась.
- Здания в `demo_map` без коллизий. `terrain_arena.gd` добавляет каждой `StaticBody3D`
  по AABB мешей (слой 4, группа `navmesh_source`) + `CoverSource(quality 0.8)`; 4 отряда
  на сторону (32 бойца) и 2 низкие стенки с `CoverPointNode`.
- Навмеш: `NavigationMesh` карты разбирает **статические коллайдеры**
  (`geometry_parsed_geometry_type = 1`), а не меши. Поэтому вместо `MeshInstance3D`
  TerrainProbe.build_nav_mesh() кладёт `ConcavePolygonShape3D` в `StaticBody3D`
  на слое 1 в `navmesh_source` (шаг 2 м). Регион карты стоял со смещением — перенесён
  в ноль. В тесте сетка — 90 полигонов, путь есть.
- `quality_for` — кусочно (0 до 0.35, затем 0.35→0.85), чтобы «0.35 на 0.35» было верным.
- Гравитация `Unit` включается только при `TerrainProbe.has_terrain()` — плоские
  арены и тесты M0–M7 не затронуты.
- Владелец до этого добавил в `SquadArena` второй танк (19 своих юнитов, 7 отрядов)
  и сломал путь `ext_resource` к `light_tank_squad.tres` — путь исправлен, счётчики
  M6/M7 HUD обновлены на 19/7; см. отчёт.
