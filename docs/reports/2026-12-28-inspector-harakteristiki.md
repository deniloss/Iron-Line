# Исправление: «Характеристики» Unit в инспекторе показывали нули

Дата: 2026-12-28

## Причина

`Unit` и его наследники не имели `@tool`. Без этого редактор не выполняет GDScript и не вызывает геттеры прокси-полей — инспектор показывал нулевые значения по умолчанию. В запущенной игре геттеры работали, поэтому headless-проверки M3 оставались зелёными.

## Сделано

- `entities/unit.gd` — `@tool`; `_ready()` и `_physics_process()` выходят сразу при `Engine.is_editor_hint()`, игровая логика в редакторе не запускается.
- `entities/tank.gd` — `@tool` и такие же защитные проверки в `_ready()` / `_physics_process()`.
- `entities/field_gun.gd` — `@tool`; наследует защищённые `_ready()` / `_physics_process()` от `Unit`.
- `tests/m3_test_runner.gd` — `UnitInspectorToolTest` (три проверки `@tool`) и две проверки чтения прокси-полей из сцены до `_ready`.
- `CONTEXT.md`, `docs/DECISIONS.md` — DR-014.

## Проверки

- M0 headless tests — 22 проверки — всё ок.
- M1 headless tests — 76 проверок — всё ок.
- M2 headless tests — 102 проверки — всё ок.
- M3 headless tests — 173 проверки — всё ок.
- Headless-редактор стартует без ошибок скриптов.

## Как проверить в инспекторе

1. Закрыть и заново открыть `scenes/arenas/CombatArena.tscn` или перезапустить редактор.
2. Выбрать штурмовика: Max Health 100, Move Speed 4.2, Sight Range 18, Weapon Damage 24, Weapon Range 18, Weapon Interval 1.1, Weapon Penetration 8, Satchel Charges 2, Satchel Range 2.5. Поля брони 0 — у пехоты `ArmorProfile` нет.
3. Выбрать танк: Max Health 400, Move Speed 2.4, Sight Range 22, броня 80 / 35 / 20 / 15, Weapon Penetration 70.
4. Выбрать полевую пушку: Move Speed 0, Sight Range 28, Weapon Range 28, Weapon Interval 3, Turn Speed 30, Fire Arc 120.
