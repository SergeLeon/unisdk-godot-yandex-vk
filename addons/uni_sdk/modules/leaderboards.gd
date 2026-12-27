@tool
class_name UniLeaderboards
extends RefCounted

signal score_set(leaderboard_name: String, score: int)
signal score_failed(leaderboard_name: String, error: String)

var _core: Node
## Причина последней неудачи (пустая строка — всё хорошо). Заполняется и для
## «платформа не умеет», и для ошибок площадки (404, лимит, неверные опции),
## чтобы UI/игра могли показать/залогировать понятную причину.
var last_error: String = ""
var _pending_scores: Dictionary = {}
var _debounce_seq: int = 0
var _last_write_ms_by_board: Dictionary = {}


func _init(core: Node) -> void:
	_core = core


# ------------------------------------------------------------------
#  Platform capabilities
# ------------------------------------------------------------------

func _cap(key: String) -> bool:
	if _core == null:
		return false
	return UniPlatformRegistry.supports(_core.get_platform(), key)


func _authorized() -> bool:
	return _core != null and _core.player != null and _core.player.is_authorized()


## Платформа умеет отправлять счёт в лидерборд (без учёта авторизации)?
func is_set_score_supported() -> bool:
	if not _core.is_initialized:
		return true
	return _cap("leaderboards_score")


## Можно ли сейчас отправить счёт (с учётом требуемой авторизации)?
func can_set_score() -> bool:
	if not is_set_score_supported():
		return false
	return not _cap("leaderboards_score_requires_auth") or _authorized()


## Платформа умеет читать рейтинг (полный топ или хотя бы свою запись)?
func is_get_entries_supported() -> bool:
	if not _core.is_initialized:
		return true
	return _cap("leaderboards_entry")


## Можно ли сейчас запрашивать записи (с учётом требуемой авторизации)?
func can_get_entries() -> bool:
	if not is_get_entries_supported():
		return false
	return not _cap("leaderboards_entries_require_auth") or _authorized()


## Доступен ли полный топ на текущей платформе? (VK/OK — только своя запись.)
func is_full_leaderboard_available() -> bool:
	return _cap("leaderboards_full")


func _adapter_error(fallback: String) -> String:
	if _core != null:
		var adapter: Variant = _core.get_adapter()
		if adapter != null:
			var e: Variant = adapter.get("last_error")
			if e != null and not str(e).is_empty():
				return str(e)
	return fallback


# ------------------------------------------------------------------
#  Description
# ------------------------------------------------------------------

func get_description(name: String) -> Dictionary:
	last_error = ""
	if not is_get_entries_supported():
		last_error = "Leaderboards are not supported on this platform"
		return {}
	var desc: Dictionary = await _core.get_adapter().get_leaderboard_description(name)
	if desc.is_empty():
		last_error = _adapter_error("Description failed")
	return desc


# ------------------------------------------------------------------
#  Set score
# ------------------------------------------------------------------

func set_score(name: String, score: int, extra_data: String = "") -> bool:
	last_error = ""
	if not is_set_score_supported():
		last_error = "Not supported on this platform"
		score_failed.emit(name, last_error)
		return false
	if _cap("leaderboards_score_requires_auth") and not _authorized():
		last_error = "Not authorized"
		score_failed.emit(name, last_error)
		return false

	var now: int = Time.get_ticks_msec()
	var last: int = int(_last_write_ms_by_board.get(name, 0))
	if now - last < 1000:
		last_error = "Throttled"
		score_failed.emit(name, last_error)
		return false
	_last_write_ms_by_board[name] = now

	var ok: bool = await _core.get_adapter().set_leaderboard_score(name, score, extra_data)
	if ok:
		score_set.emit(name, score)
	else:
		last_error = _adapter_error("Failed to set score")
		score_failed.emit(name, last_error)
	return ok


func set_score_debounced(name: String, score: int, extra_data: String = "", delay_sec: float = 1.0) -> void:
	if not can_set_score():
		return

	_debounce_seq += 1
	var current_seq: int = _debounce_seq
	if _pending_scores.has(name):
		var prev: Dictionary = _pending_scores[name]
		prev["score"] = score
		prev["extra_data"] = extra_data
		prev["seq"] = current_seq
	else:
		_pending_scores[name] = { "score": score, "extra_data": extra_data, "seq": current_seq }

	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree:
		await tree.create_timer(delay_sec).timeout

	if _pending_scores.has(name):
		var data: Dictionary = _pending_scores[name]
		if int(data.get("seq", -1)) == current_seq:
			_pending_scores.erase(name)
			await set_score(name, int(data.get("score", 0)), str(data.get("extra_data", "")))


# ------------------------------------------------------------------
#  Read entries
# ------------------------------------------------------------------

func get_player_entry(name: String) -> Dictionary:
	last_error = ""
	if not is_get_entries_supported():
		last_error = "Leaderboards are not supported on this platform"
		return {}
	var entry: Dictionary = await _core.get_adapter().get_leaderboard_player_entry(name)
	if entry.is_empty():
		last_error = _adapter_error("Player entry failed")
	return entry


func get_entries(name: String, options: Dictionary = {}) -> Dictionary:
	last_error = ""
	if not is_get_entries_supported():
		last_error = "Leaderboards are not supported on this platform"
		return {}

	if not is_full_leaderboard_available():
		var entry: Dictionary = await _core.get_adapter().get_leaderboard_player_entry(name)
		if entry.is_empty():
			last_error = _adapter_error("Player entry failed")
			return {}
		return {
			"leaderboard": { "name": name, "title": name.capitalize() },
			"entries": [entry] if entry.get("score", 0) > 0 else [],
			"userRank": entry.get("rank", 0)
		}

	# Единственное место нормализации опций (адаптер уже не подрезает их сам):
	# quantityTop 1..20, quantityAround 1..10 и сумма ≤ total_max (20) — иначе
	# площадка может отклонить запрос целиком.
	var opts := _normalize_entries_options(options)
	var res: Dictionary = await _core.get_adapter().get_leaderboard_entries(name, opts)
	if res.is_empty():
		last_error = _adapter_error("Entries failed")
	return res


func _normalize_entries_options(options: Dictionary) -> Dictionary:
	var opts := options.duplicate()
	var top_min: int = int(UniPlatformRegistry.leaderboard_limit("quantity_top_min", 1.0))
	var top_max: int = int(UniPlatformRegistry.leaderboard_limit("quantity_top_max", 20.0))
	var around_min: int = int(UniPlatformRegistry.leaderboard_limit("quantity_around_min", 1.0))
	var around_max: int = int(UniPlatformRegistry.leaderboard_limit("quantity_around_max", 10.0))
	var total_max: int = int(UniPlatformRegistry.leaderboard_limit("total_max", 20.0))
	var top: int = clampi(int(opts.get("quantityTop", 5)), top_min, top_max)
	var around: int = clampi(int(opts.get("quantityAround", 5)), around_min, around_max)
	if top + around > total_max:
		around = maxi(around_min, total_max - top)
		if top + around > total_max:
			top = maxi(top_min, total_max - around)
	opts["quantityTop"] = top
	opts["quantityAround"] = around
	return opts


# ------------------------------------------------------------------
#  Avatar helper
# ------------------------------------------------------------------

func load_avatar_texture(avatar_url: String, fallback_name: String = "Player") -> Texture2D:
	if _core and _core.player:
		return await _core.player.load_texture_from_url(avatar_url, fallback_name)
	return null
