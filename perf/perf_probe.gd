class_name PerfProbe
extends Node
## Сбор метрик M5: время кадра, физика, draw calls, объекты, память и счётчики горячих путей.
## Работает окном: прогрев -> замер -> сигнал `finished(report)`.
## Печатает и человекочитаемую таблицу, и JSON-строку для сравнения «до/после».

signal finished(report: Dictionary)

var _warmup_seconds: float = 2.0
var _measure_seconds: float = 8.0
var _elapsed: float = 0.0
var _collecting: bool = false
var _done: bool = false
var _tracer_view: TracerView

var _frame_ms: Array[float] = []
var _physics_ms: Array[float] = []
var _draw_calls: Array[float] = []
var _objects: Array[float] = []
var _primitives: Array[float] = []
var _tracers_peak: int = 0


func start(warmup_seconds: float, measure_seconds: float, tracer_view: TracerView = null) -> void:
	_warmup_seconds = maxf(warmup_seconds, 0.0)
	_measure_seconds = maxf(measure_seconds, 0.1)
	_elapsed = 0.0
	_collecting = false
	_done = false
	_tracer_view = tracer_view
	PerfCounters.reset()


func is_finished() -> bool:
	return _done


func _process(delta: float) -> void:
	if _done:
		return
	_elapsed += delta
	if not _collecting:
		if _elapsed < _warmup_seconds:
			return
		_collecting = true
		_elapsed = 0.0
		PerfCounters.reset()
	if _tracer_view != null and is_instance_valid(_tracer_view):
		_tracers_peak = maxi(_tracers_peak, _tracer_view.get_active_count())
	_frame_ms.append(delta * 1000.0)
	_physics_ms.append(
		float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS))
	)
	_draw_calls.append(
		float(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	)
	_objects.append(
		float(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
	)
	_primitives.append(
		float(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	)
	if _elapsed >= _measure_seconds:
		_finish()


func _finish() -> void:
	_done = true
	var seconds: float = maxf(_elapsed, 0.001)
	var frame_median: float = _percentile(_frame_ms, 0.5)
	var report: Dictionary = {
		"frames": _frame_ms.size(),
		"frame_ms_median": snappedf(frame_median, 0.01),
		"frame_ms_p95": snappedf(_percentile(_frame_ms, 0.95), 0.01),
		"frame_ms_max": snappedf(_max_value(_frame_ms), 0.01),
		"fps_median": snappedf(1000.0 / maxf(frame_median, 0.001), 0.1),
		"physics_ms_median": snappedf(_percentile(_physics_ms, 0.5), 0.01),
		"draw_calls_median": snappedf(_percentile(_draw_calls, 0.5), 0.1),
		"objects_median": snappedf(_percentile(_objects, 0.5), 0.1),
		"primitives_median": snappedf(_percentile(_primitives, 0.5), 0.1),
		"tracers_peak": _tracers_peak,
		"node_count": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"memory_mb": snappedf(
			float(Performance.get_monitor(Performance.MEMORY_STATIC)) / 1048576.0, 0.1
		),
	}
	var counters: Dictionary = PerfCounters.snapshot()
	for key: String in counters:
		report[key] = counters[key]
		report["%s_per_s" % key] = snappedf(float(counters[key]) / seconds, 0.1)
	_print_report(report)
	finished.emit(report)


func _print_report(report: Dictionary) -> void:
	print("--- PERF -------------------------------------------")
	for key: String in [
		"frames", "frame_ms_median", "frame_ms_p95", "frame_ms_max", "fps_median",
		"physics_ms_median", "draw_calls_median", "objects_median", "primitives_median",
		"tracers_peak", "node_count", "memory_mb",
	]:
		print("%-20s %s" % [key, report[key]])
	for key: String in [
		"los_checks_per_s", "raycasts_per_s", "target_scans_per_s",
		"candidate_checks_per_s", "engage_checks_per_s", "path_builds_per_s",
	]:
		print("%-20s %s" % [key, report[key]])
	print("PERF_JSON %s" % JSON.stringify(report))
	print("----------------------------------------------------")


func _percentile(values: Array[float], fraction: float) -> float:
	if values.is_empty():
		return 0.0
	var sorted: Array[float] = values.duplicate()
	sorted.sort()
	var index: int = clampi(
		int(round(fraction * float(sorted.size() - 1))), 0, sorted.size() - 1
	)
	return sorted[index]


func _max_value(values: Array[float]) -> float:
	var best: float = 0.0
	for value: float in values:
		best = maxf(best, value)
	return best
