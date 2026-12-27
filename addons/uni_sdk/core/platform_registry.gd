@tool
class_name UniPlatformRegistry
extends RefCounted

const LIST_KEY := "uni_sdk/platform_list"
const PLATFORM_KEY_PREFIX := "uni_sdk/platforms/"

## Единая таблица возможностей площадок. Модули не должны разбрасывать
## `if platform == "yandex/vk"` по коду: всё, что зависит от площадки, берём
## отсюда. `ok` ходит через VK-адаптер, поэтому алиасится на `vk`.
## Неизвестная площадка получает консервативный набор (всё false) — лучше
## скрыть фичу, чем показать нерабочую кнопку.
const CAPABILITIES := {
	"yandex": {
		"leaderboards_full": true,
		"leaderboards_entry": true,
		"leaderboards_entries_require_auth": true,
		"leaderboards_score": true,
		"leaderboards_score_requires_auth": true,
		"payments_catalog": true,
		"payments_list": true,
		"feedback_review": true,
		"shortcut": true,
		"shortcut_mobile_only": false,
	},
	"vk": {
		"leaderboards_full": false,
		"leaderboards_entry": true,
		"leaderboards_entries_require_auth": false,
		"leaderboards_score": true,
		"leaderboards_score_requires_auth": false,
		"payments_catalog": false,
		"payments_list": false,
		"feedback_review": false,
		"shortcut": true,
		"shortcut_mobile_only": true,
	},
	"mock": {
		"leaderboards_full": true,
		"leaderboards_entry": true,
		"leaderboards_entries_require_auth": false,
		"leaderboards_score": true,
		"leaderboards_score_requires_auth": false,
		"payments_catalog": true,
		"payments_list": true,
		"feedback_review": true,
		"shortcut": true,
		"shortcut_mobile_only": false,
	},
}
const PLATFORM_ALIASES := { "ok": "vk" }
const UNKNOWN_CAPABILITIES := {
	"leaderboards_full": false,
	"leaderboards_entry": false,
	"leaderboards_entries_require_auth": true,
	"leaderboards_score": false,
	"leaderboards_score_requires_auth": true,
	"payments_catalog": false,
	"payments_list": false,
	"feedback_review": false,
	"shortcut": false,
	"shortcut_mobile_only": true,
}
## Лимиты и таймауты чтения лидербордов. Сумма quantityTop+quantityAround
## ограничена 20: слишком большой запрос площадка может отклонить целиком
## (экран тогда показывает «рейтинг недоступен», хотя доска работает).
const LEADERBOARDS_LIMITS := {
	"quantity_top_min": 1,
	"quantity_top_max": 20,
	"quantity_around_min": 1,
	"quantity_around_max": 10,
	"total_max": 20,
	"entries_timeout_sec": 12.0,
	"player_entry_timeout_sec": 12.0,
	"score_timeout_sec": 12.0,
	"description_timeout_sec": 10.0,
}

static func normalize_platform_id(platform: String) -> String:
	var p := platform.to_lower()
	return str(PLATFORM_ALIASES.get(p, p))

static func get_capabilities(platform: String) -> Dictionary:
	var p := normalize_platform_id(platform)
	if CAPABILITIES.has(p):
		return (CAPABILITIES[p] as Dictionary).duplicate()
	return UNKNOWN_CAPABILITIES.duplicate()

static func supports(platform: String, capability: String) -> bool:
	return bool(get_capabilities(platform).get(capability, false))

static func leaderboard_limit(key: String, default_value: float = 0.0) -> float:
	return float(LEADERBOARDS_LIMITS.get(key, default_value))

static func get_all_ids() -> PackedStringArray:
	if not ProjectSettings.has_setting(LIST_KEY):
		return PackedStringArray()
	var v: Variant = ProjectSettings.get_setting(LIST_KEY)
	if v is PackedStringArray:
		return v
	if v is Array:
		var out := PackedStringArray()
		for x in v:
			out.append(str(x))
		return out
	return PackedStringArray()

static func set_all_ids(ids: PackedStringArray) -> void:
	ProjectSettings.set_setting(LIST_KEY, ids)

static func has(id: String) -> bool:
	return id in get_all_ids()

static func get_profile(id: String) -> UniPlatformProfile:
	var d: Dictionary = {}
	var key := PLATFORM_KEY_PREFIX + id
	if ProjectSettings.has_setting(key):
		var v: Variant = ProjectSettings.get_setting(key)
		if v is Dictionary:
			d = v
	return UniPlatformProfile.from_dict(id, d)

static func save_profile(profile: UniPlatformProfile) -> void:
	var key := PLATFORM_KEY_PREFIX + profile.id
	ProjectSettings.set_setting(key, profile.to_dict())

	var ids := get_all_ids()
	if not profile.id in ids:
		ids.append(profile.id)
		set_all_ids(ids)

static func remove_profile(id: String) -> void:
	var key := PLATFORM_KEY_PREFIX + id
	if ProjectSettings.has_setting(key):
		ProjectSettings.set_setting(key, null)
	var ids := get_all_ids()
	var new_ids := PackedStringArray()
	for x in ids:
		if x != id:
			new_ids.append(x)
	set_all_ids(new_ids)

static func get_all_profiles() -> Array[UniPlatformProfile]:
	var out: Array[UniPlatformProfile] = []
	for id in get_all_ids():
		out.append(get_profile(id))
	return out

static func get_enabled_profiles() -> Array[UniPlatformProfile]:
	var out: Array[UniPlatformProfile] = []
	for id in get_all_ids():
		var p := get_profile(id)
		if p.enabled:
			out.append(p)
	return out

static func ensure_defaults() -> void:
	if ProjectSettings.has_setting(LIST_KEY) and not get_all_ids().is_empty():
		return
	_register_defaults()

static func _register_defaults() -> void:
	var y := UniPlatformProfile.new()
	y.id = "yandex"
	y.display_name = "Yandex Games"
	y.enabled = true
	y.preset_name = "Web (Yandex Games)"
	y.template_path = "res://addons/uni_sdk/templates/yandex_template.html"
	y.output_dir = "res://build/yandex"
	y.make_zip = true
	y.zip_name = "yandex_build.zip"
	y.create_hosting_config = false
	save_profile(y)

	var vk := UniPlatformProfile.new()
	vk.id = "vk"
	vk.display_name = "VK Games"
	vk.enabled = true
	vk.preset_name = "Web (VK)"
	vk.template_path = "res://addons/uni_sdk/templates/vk_template.html"
	vk.output_dir = "res://build/vk"
	vk.make_zip = true
	vk.zip_name = "vk_build.zip"
	vk.create_hosting_config = true
	vk.hosting_config_name = "vk-hosting-config.json"
	vk.hosting_config_default = {
		"static_path": ".",
		"app_id": 0,
		"access_token": "<YOUR_VK_SERVICE_TOKEN>",
		"endpoints": {
			"mobile": "index.html",
			"mvk": "index.html",
			"web": "index.html"
		}
	}
	save_profile(vk)

static func reset_to_defaults() -> void:
	for id in get_all_ids():
		var key := PLATFORM_KEY_PREFIX + id
		if ProjectSettings.has_setting(key):
			ProjectSettings.set_setting(key, null)
	if ProjectSettings.has_setting(LIST_KEY):
		ProjectSettings.set_setting(LIST_KEY, null)
	_register_defaults()
