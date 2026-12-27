@tool
class_name UniSDKExportPlugin
extends EditorExportPlugin

const VK_DEPLOY_NPM_PACKAGE: String = "@vkontakte/vk-miniapps-deploy"

## Паттерны проверки версий браузеров, которые в Emscripten-выводе
## срабатывают ложно на Android WebView (в частности, внутри VK).
## Мы заменяем условие на `false`, чтобы throw никогда не выполнялся.
const EMSCRIPTEN_BROWSER_CHECK_PATTERNS: Array[String] = [
	"currentSafariVersion<150200",
	"currentFirefoxVersion<100",
	"currentChromeVersion<95",
]

func _get_name() -> String:
	return "UniSDK"

func _supports_platform(platform: EditorExportPlatform) -> bool:
	return platform is EditorExportPlatformWeb

# ------------------------------------------------------------------
#  Пресеты
# ------------------------------------------------------------------

static func create_presets_from_registry() -> Dictionary:
	var presets_path := "res://export_presets.cfg"

	if FileAccess.file_exists(presets_path):
		var src := FileAccess.open(presets_path, FileAccess.READ)
		if src:
			var dst := FileAccess.open(presets_path + ".bak", FileAccess.WRITE)
			if dst:
				dst.store_string(src.get_as_text())
				dst.close()
			src.close()

	var cfg := ConfigFile.new()
	var err := cfg.load(presets_path)
	if err != OK and err != ERR_FILE_NOT_FOUND:
		return { "success": false, "message": "Cannot load %s (err %d)" % [presets_path, err], "results": {} }

	var enabled := UniPlatformRegistry.get_enabled_profiles()
	if enabled.is_empty():
		return {
			"success": false,
			"message": "No platforms enabled. Open Project -> Tools -> UniSDK: Configure Platforms",
			"results": {}
		}

	var next_idx := 0
	var existing_by_name: Dictionary = {}
	for section in cfg.get_sections():
		if not section.begins_with("preset."):
			continue
		var n := section.trim_prefix("preset.")
		if n.is_valid_int():
			next_idx = maxi(next_idx, n.to_int() + 1)
		if str(cfg.get_value(section, "platform", "")) == "Web":
			var pname := str(cfg.get_value(section, "name", ""))
			if not pname.is_empty() and not existing_by_name.has(pname):
				existing_by_name[pname] = section

	var results: Dictionary = {}
	for p in enabled:
		var section: String = str(existing_by_name.get(p.preset_name, ""))
		var created := false
		if section.is_empty():
			section = "preset.%d" % next_idx
			next_idx += 1
			created = true
		_write_preset_section(cfg, section, p, created)
		results[p.id] = { "section": section, "created": created }

	if cfg.save(presets_path) != OK:
		return { "success": false, "message": "Cannot save %s" % presets_path, "results": results }

	_force_reload_export_presets()

	return {
		"success": true,
		"message": "Processed %d platform(s): %s" % [enabled.size(), ", ".join(_names(enabled))],
		"results": results
	}

static func _names(profiles: Array[UniPlatformProfile]) -> Array[String]:
	var out: Array[String] = []
	for p in profiles:
		out.append(p.display_name)
	return out

## force=true — новый пресет или ключ, которым управляет SDK (имя, платформа,
## путь вывода, шаблон). Остальные ключи у существующего пресета не трогаем:
## раньше ручные настройки (custom_template, include_filter, head_include)
## затирались при каждом экспорте.
static func _set_preset_value(cfg: ConfigFile, section: String, key: String, value: Variant, force: bool) -> void:
	if force or not cfg.has_section_key(section, key):
		cfg.set_value(section, key, value)

static func _write_preset_section(cfg: ConfigFile, section: String, p: UniPlatformProfile, force: bool = true) -> void:
	_set_preset_value(cfg, section, "name", p.preset_name, force)
	_set_preset_value(cfg, section, "platform", "Web", force)
	_set_preset_value(cfg, section, "runnable", true, force)
	_set_preset_value(cfg, section, "advanced_options", false, false)
	_set_preset_value(cfg, section, "dedicated_server", false, false)
	_set_preset_value(cfg, section, "custom_features", "", false)
	_set_preset_value(cfg, section, "export_filter", "all_resources", false)
	_set_preset_value(cfg, section, "include_filter", "", false)
	_set_preset_value(cfg, section, "exclude_filter", "", false)
	_set_preset_value(cfg, section, "export_path", p.output_dir + "/index.html", force)
	_set_preset_value(cfg, section, "patches", PackedStringArray(), false)
	_set_preset_value(cfg, section, "encryption_include_filters", "", false)
	_set_preset_value(cfg, section, "encryption_exclude_filters", "", false)
	_set_preset_value(cfg, section, "seed", 0, false)
	_set_preset_value(cfg, section, "encrypt_pck", false, false)
	_set_preset_value(cfg, section, "encrypt_directory", false, false)
	_set_preset_value(cfg, section, "script_export_mode", 2, false)

	var opt := section + ".options"
	_set_preset_value(cfg, opt, "custom_template/debug", "", false)
	_set_preset_value(cfg, opt, "custom_template/release", "", false)
	_set_preset_value(cfg, opt, "variant/extensions_support", false, false)
	_set_preset_value(cfg, opt, "variant/thread_support", false, false)
	_set_preset_value(cfg, opt, "vram_texture_compression/for_desktop", true, false)
	_set_preset_value(cfg, opt, "vram_texture_compression/for_mobile", false, false)
	_set_preset_value(cfg, opt, "html/export_icon", true, false)
	# Шаблоном управляет SDK: без него не будет ни моста, ни мониторинга.
	_set_preset_value(cfg, opt, "html/custom_html_shell", p.template_path, force)
	_set_preset_value(cfg, opt, "html/head_include", "", false)
	_set_preset_value(cfg, opt, "html/canvas_resize_policy", 2, false)
	_set_preset_value(cfg, opt, "html/focus_canvas_on_start", true, false)
	_set_preset_value(cfg, opt, "html/experimental_virtual_keyboard", false, false)
	_set_preset_value(cfg, opt, "progressive_web_app/enabled", false, false)
	_set_preset_value(cfg, opt, "progressive_web_app/ensure_cross_origin_isolation_headers", true, false)
	_set_preset_value(cfg, opt, "progressive_web_app/offline_page", "", false)
	_set_preset_value(cfg, opt, "progressive_web_app/display", 1, false)
	_set_preset_value(cfg, opt, "progressive_web_app/orientation", 0, false)
	_set_preset_value(cfg, opt, "progressive_web_app/icon_144x144", "", false)
	_set_preset_value(cfg, opt, "progressive_web_app/icon_180x180", "", false)
	_set_preset_value(cfg, opt, "progressive_web_app/icon_512x512", "", false)
	_set_preset_value(cfg, opt, "progressive_web_app/background_color", Color(0, 0, 0, 1), false)

static func _force_reload_export_presets() -> void:
	var efs: EditorFileSystem = EditorInterface.get_resource_filesystem()
	if efs:
		efs.scan()

# ------------------------------------------------------------------
#  Экспорт
# ------------------------------------------------------------------

static func export_enabled_platforms() -> Dictionary:
	var presets_res := create_presets_from_registry()
	if not presets_res.get("success", false):
		return { "success": false, "error": "Preset creation failed: %s" % presets_res.get("message", ""), "results": {} }

	var enabled := UniPlatformRegistry.get_enabled_profiles()
	if enabled.is_empty():
		return { "success": false, "error": "No platforms enabled", "results": {} }

	var godot_path := OS.get_executable_path()
	if godot_path.is_empty() or not FileAccess.file_exists(godot_path):
		return { "success": false, "error": "Godot executable not found: %s" % godot_path, "results": {} }

	var project_path := ProjectSettings.globalize_path("res://")

	var results: Dictionary = {}
	for p in enabled:
		var r := _export_single_platform(p, godot_path, project_path)
		results[p.id] = r
		if not r.get("success", false):
			return {
				"success": false,
				"error": "%s export failed: %s" % [p.display_name, r.get("error", "")],
				"results": results
			}

	return { "success": true, "error": "", "results": results }

static func _export_single_platform(p: UniPlatformProfile, godot_path: String, project_path: String) -> Dictionary:
	var abs_dir := ProjectSettings.globalize_path(p.output_dir)
	var unsafe: String = _unsafe_output_dir(abs_dir, project_path)
	if not unsafe.is_empty():
		return { "success": false, "error": unsafe }

	var hosting_backup: Dictionary = {}
	var hosting_path := abs_dir.path_join(p.hosting_config_name)
	if p.create_hosting_config and not p.hosting_config_name.is_empty():
		if FileAccess.file_exists(hosting_path):
			var f := FileAccess.open(hosting_path, FileAccess.READ)
			if f:
				var j := JSON.new()
				if j.parse(f.get_as_text()) == OK and j.data is Dictionary:
					hosting_backup = j.data
				f.close()
			if not hosting_backup.is_empty():
				print("[UniSDK] Preserving %s across re-export" % p.hosting_config_name)

	_remove_dir_recursive(abs_dir)
	if not _make_dir_recursive(abs_dir):
		return { "success": false, "error": "Cannot create %s" % abs_dir }

	if not hosting_backup.is_empty():
		var f := FileAccess.open(hosting_path, FileAccess.WRITE)
		if f:
			f.store_string(JSON.stringify(hosting_backup, "  "))
			f.close()

	print("[UniSDK] Exporting %s -> %s" % [p.display_name, abs_dir])
	var index_path := abs_dir.path_join("index.html")
	var export_res := _run_export(godot_path, project_path, p.preset_name, index_path)
	if not export_res.get("success", false):
		return { "success": false, "error": export_res.get("error", "") }

	if not FileAccess.file_exists(index_path):
		return { "success": false, "error": "index.html not created at %s" % index_path }

	# ------------------------------------------------------------------
	#  Патч Emscripten-вывода: убираем ложные проверки версий браузеров,
	#  из-за которых игра не запускается в WebView VK на Android.
	# ------------------------------------------------------------------
	var js_path := abs_dir.path_join("index.js")
	var patch_res := _patch_emscripten_browser_checks(js_path)
	if patch_res.get("success", false):
		if patch_res.get("patched", false):
			print("[UniSDK] Patched Emscripten browser checks in %s" % js_path)
		else:
			print("[UniSDK] No Emscripten browser checks found in %s (skipped)" % js_path)
	else:
		printerr("[UniSDK] Failed to patch %s: %s" % [js_path, patch_res.get("error", "unknown")])

	# ------------------------------------------------------------------
	#  Cache-busting: WebView продолжает отдавать закэшированный index.js,
	#  из-за чего патч выше не применяется. Добавляем версию в query-строку.
	# ------------------------------------------------------------------
	var cb_res := _add_cache_busting(index_path)
	if cb_res.get("success", false):
		if cb_res.get("patched", false):
			print("[UniSDK] Added cache-busting to index.js in index.html")
		else:
			print("[UniSDK] No index.js script tag found in index.html (cache-busting skipped)")
	else:
		printerr("[UniSDK] Failed to add cache-busting: %s" % cb_res.get("error", "unknown"))

	# ------------------------------------------------------------------
	#  Cache-busting для самого payload (wasm/pck/worklets): у них нет
	#  query-строки, поэтому версия входит в имя файла.
	# ------------------------------------------------------------------
	var pc_res := _add_payload_cache_busting(abs_dir, index_path)
	if pc_res.get("success", false):
		if pc_res.get("patched", false):
			print("[UniSDK] Versioned payload: %s" % pc_res.get("message", ""))
		else:
			print("[UniSDK] Payload versioning skipped: %s" % pc_res.get("message", "nothing to rename"))
	else:
		printerr("[UniSDK] Failed to version payload: %s" % pc_res.get("error", "unknown"))

	# ------------------------------------------------------------------

	if p.create_hosting_config and not p.hosting_config_name.is_empty():
		var hc_res := _create_hosting_config_file(abs_dir, p)
		if not hc_res.get("success", false):
			printerr("[UniSDK] Hosting config: %s" % hc_res.get("error", ""))
		elif hc_res.get("created", false):
			print("[UniSDK] %s" % hc_res.get("message", ""))

	var zip_path := ""
	if p.make_zip:
		var zip_name: String = p.zip_name if not p.zip_name.is_empty() else "%s_build.zip" % p.id
		zip_path = abs_dir.path_join(zip_name)
		print("[UniSDK] Packaging %s -> %s" % [p.display_name, zip_path])
		var exclude: Array[String] = []
		if p.create_hosting_config and not p.hosting_config_name.is_empty():
			exclude.append(p.hosting_config_name)
		if not _zip_directory(abs_dir, zip_path, exclude):
			return { "success": false, "error": "Cannot create ZIP: %s" % zip_path }

	return {
		"success": true,
		"output_dir": abs_dir,
		"index_path": index_path,
		"zip_path": zip_path,
		"profile": p
	}

# ------------------------------------------------------------------
#  Патч Emscripten-вывода
# ------------------------------------------------------------------

## Убирает ложные проверки версий браузеров из сгенерированного index.js.
##
## Проблема: Emscripten парсит userAgent и по строке "Version/4.0" (которая
## присутствует в Android WebView, в т.ч. внутри VK) делает вывод, что это
## Safari 4.0, и выбрасывает исключение, блокирующее запуск игры.
##
## Решение: заменяем условие `<VER < REQUIRED>` на `false`, чтобы throw
## никогда не срабатывал. Работает и для Safari, и для Firefox, и для Chrome.
##
## Возвращает: { success: bool, patched: bool, error: String }
static func _patch_emscripten_browser_checks(index_js_path: String) -> Dictionary:
	if not FileAccess.file_exists(index_js_path):
		return { "success": false, "patched": false, "error": "index.js not found: %s" % index_js_path }

	var file := FileAccess.open(index_js_path, FileAccess.READ)
	if file == null:
		return { "success": false, "patched": false, "error": "Cannot open %s" % index_js_path }
	var content := file.get_as_text()
	file.close()

	var original := content
	var replaced_count := 0

	for pattern in EMSCRIPTEN_BROWSER_CHECK_PATTERNS:
		var before := content
		content = content.replace(pattern, "false")
		if content != before:
			replaced_count += 1

	if replaced_count == 0:
		return { "success": true, "patched": false, "error": "" }

	var out := FileAccess.open(index_js_path, FileAccess.WRITE)
	if out == null:
		return { "success": false, "patched": false, "error": "Cannot write %s" % index_js_path }
	out.store_string(content)
	out.close()

	return { "success": true, "patched": true, "error": "" }


# ------------------------------------------------------------------
#  Cache-busting index.js
# ------------------------------------------------------------------

## Добавляет версию к подключению index.js в index.html: `index.js?v=<timestamp>`.
##
## Проблема: WebView (в том числе внутри VK и Яндекс.Игр) продолжает отдавать
## старый index.js из кэша, поэтому патч Emscripten не применяется, и игра
## падает уже после обновления сборки. Query-строка меняет URL — кэш промахивается.
## Повторный экспорт не плодит параметры: прежний `?v=...` заменяется новым.
##
## Возвращает: { success: bool, patched: bool, error: String }
static func _add_cache_busting(index_html_path: String) -> Dictionary:
	if not FileAccess.file_exists(index_html_path):
		return { "success": false, "patched": false, "error": "index.html not found: %s" % index_html_path }

	var file := FileAccess.open(index_html_path, FileAccess.READ)
	if file == null:
		return { "success": false, "patched": false, "error": "Cannot open %s" % index_html_path }
	var content := file.get_as_text()
	file.close()

	var re := RegEx.new()
	if re.compile("(src\\s*=\\s*[\"']?(?:\\./)?)index\\.js(?:\\?[^\"'\\s>]*)?") != OK:
		return { "success": false, "patched": false, "error": "Cannot compile index.js regex" }

	var version := "%d" % int(Time.get_unix_time_from_system())
	if re.search(content) == null:
		return { "success": true, "patched": false, "error": "" }

	var updated := re.sub(content, "${1}index.js?v=%s" % version, true)
	if updated == content:
		# Тот же timestamp (повторный экспорт в пределах секунды) — уже проставлено.
		return { "success": true, "patched": false, "error": "" }
	content = updated

	var out := FileAccess.open(index_html_path, FileAccess.WRITE)
	if out == null:
		return { "success": false, "patched": false, "error": "Cannot write %s" % index_html_path }
	out.store_string(content)
	out.close()

	return { "success": true, "patched": true, "error": "" }

# ------------------------------------------------------------------
#  Cache-busting payload (wasm / pck / worklets)
# ------------------------------------------------------------------

## Версия в имени файла для тех файлов, которые грузятся по URL без query.
##
## Почему не «?v=»: Godot собирает адреса из `GODOT_CONFIG.executable`
## (`${exe}.wasm`, `${exe}.pck`, `${exe}.audio.worklet.js`), поэтому query
## склеится в имя (`index?v=1.wasm`). Зато меняется само имя — значит
## переименовываем файлы и `executable` вместе с ключами `fileSizes`.
##
## index.js здесь не переименовывается: его адрес уже версионируется
## query-строкой в _add_cache_busting, а `variant/thread_support` SDK держит
## выключенным, поэтому повторной загрузки лоадера по имени не происходит.
static func _add_payload_cache_busting(abs_dir: String, index_html_path: String) -> Dictionary:
	if not FileAccess.file_exists(index_html_path):
		return { "success": false, "patched": false, "error": "index.html not found: %s" % index_html_path }

	var file := FileAccess.open(index_html_path, FileAccess.READ)
	if file == null:
		return { "success": false, "patched": false, "error": "Cannot open %s" % index_html_path }
	var content := file.get_as_text()
	file.close()

	var re_exec := RegEx.new()
	if re_exec.compile("(executable\\s*:\\s*[\"'])index([\"'])") != OK:
		return { "success": false, "patched": false, "error": "Cannot compile executable regex" }
	if re_exec.search(content) == null:
		# Другой формат GODOT_CONFIG (другая версия Godot) — не трогаем сборку.
		return { "success": true, "patched": false, "message": "executable:\"index\" not found in index.html" }

	var version := "%d" % int(Time.get_unix_time_from_system())
	var new_base := "index_" + version

	# Порядок важен: без wasm/pck сборка не запустится, поэтому сначала файлы,
	# и только если все переименования удались — правим index.html.
	var suffixes: PackedStringArray = [
		"wasm", "pck", "side.wasm", "audio.worklet.js", "audio.position.worklet.js"
	]
	var renamed: PackedStringArray = []
	for suffix in suffixes:
		var from_path := abs_dir.path_join("index." + suffix)
		if not FileAccess.file_exists(from_path):
			continue
		var to_path := abs_dir.path_join(new_base + "." + suffix)
		if DirAccess.rename_absolute(from_path, to_path) != OK:
			return { "success": false, "patched": false, "error": "Cannot rename %s" % from_path }
		renamed.append(suffix)

	if not ("wasm" in renamed) and not ("pck" in renamed):
		return { "success": true, "patched": false, "message": "no wasm/pck next to index.html" }

	var updated: String = re_exec.sub(content, "${1}%s${2}" % new_base, true)

	var re_sizes := RegEx.new()
	if re_sizes.compile("(fileSizes\\s*:\\s*\\{)([^}]*)(\\})") != OK:
		return { "success": false, "patched": false, "error": "Cannot compile fileSizes regex" }
	var sizes_match := re_sizes.search(updated)
	if sizes_match != null:
		var inner: String = sizes_match.get_string(2)
		# Только "index." в начале ключа: их всего два (index.pck и index.wasm).
		inner = inner.replace("\"index.", "\"%s." % new_base).replace("index.", "%s." % new_base)
		updated = updated.substr(0, sizes_match.get_start(2)) + inner + updated.substr(sizes_match.get_end(2))

	var out := FileAccess.open(index_html_path, FileAccess.WRITE)
	if out == null:
		return { "success": false, "patched": false, "error": "Cannot write %s" % index_html_path }
	out.store_string(updated)
	out.close()

	return {
		"success": true,
		"patched": true,
		"message": new_base + " (" + ",".join(renamed) + ")"
	}

# ------------------------------------------------------------------
#  Hosting config
# ------------------------------------------------------------------

static func _create_hosting_config_file(abs_dir: String, p: UniPlatformProfile) -> Dictionary:
	var path := abs_dir.path_join(p.hosting_config_name)
	if FileAccess.file_exists(path):
		return { "success": true, "created": false, "message": "%s already exists" % path, "error": "" }

	var content: Dictionary = p.hosting_config_default.duplicate(true)
	if content.is_empty():
		content = { "app_id": 0, "access_token": "<TOKEN>" }

	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return { "success": false, "created": false, "message": "", "error": "Cannot write %s" % path }
	f.store_string(JSON.stringify(content, "  "))
	f.close()

	return {
		"success": true,
		"created": true,
		"message": "Created %s - fill in credentials." % path,
		"error": ""
	}

# ------------------------------------------------------------------
#  Запуск экспорта через Godot CLI
# ------------------------------------------------------------------

static func _run_export(godot_path: String, project_path: String, preset_name: String, output_path: String) -> Dictionary:
	var args: PackedStringArray = PackedStringArray([
		"--headless",
		"--path", project_path,
		"--export-release", preset_name,
		output_path
	])

	var output: Array = []
	var exit_code: int = OS.execute(godot_path, args, output, true)

	var log_text := ""
	for line in output:
		log_text += str(line) + "\n"

	if exit_code != 0:
		printerr("[UniSDK] Export '%s' exited with code %d" % [preset_name, exit_code])
		var lines: PackedStringArray = log_text.split("\n")
		var start: int = maxi(0, lines.size() - 40)
		for i in range(start, lines.size()):
			printerr("[UniSDK]   ", lines[i])
		return { "success": false, "error": "Exit code %d" % exit_code, "log": log_text }

	if not FileAccess.file_exists(output_path):
		printerr("[UniSDK] Export '%s' finished with code 0, but output missing" % preset_name)
		return { "success": false, "error": "Output not created", "log": log_text }

	return { "success": true }

# ------------------------------------------------------------------
#  ZIP
# ------------------------------------------------------------------

static func package_dir_to_zip(source_dir_abs: String, output_zip_abs: String, exclude_names: Array[String] = []) -> bool:
	return _zip_directory(source_dir_abs, output_zip_abs, exclude_names)

static func _zip_directory(source_dir: String, output_zip: String, exclude_names: Array[String] = []) -> bool:
	var packer := ZIPPacker.new()
	if packer.open(output_zip) != OK:
		return false

	_zip_add_recursive(packer, source_dir, "", exclude_names)
	packer.close()
	return true


static func _zip_add_recursive(packer: ZIPPacker, cur_dir: String, rel: String, exclude_names: Array[String]) -> int:
	var dir := DirAccess.open(cur_dir)
	if not dir:
		return 0
	var count := 0
	dir.list_dir_begin()
	var f := dir.get_next()
	while not f.is_empty():
		if f != "." and f != "..":
			var full := cur_dir.path_join(f)
			var entry := f if rel.is_empty() else rel.path_join(f)
			entry = entry.replace("\\", "/")
			if dir.current_is_dir():
				count += _zip_add_recursive(packer, full, entry, exclude_names)
			else:
				if f.ends_with(".zip") or f in exclude_names:
					f = dir.get_next()
					continue
				var file := FileAccess.open(full, FileAccess.READ)
				if file:
					packer.start_file(entry)
					packer.write_file(file.get_buffer(file.get_length()))
					packer.close_file()
					count += 1
		f = dir.get_next()
	dir.list_dir_end()
	return count

# ------------------------------------------------------------------
#  Директории
# ------------------------------------------------------------------

## Экспорт стирает выходную папку целиком. Если в профиле платформы окажется
## корень проекта (или папка выше него), это снесёт игру, а не сборку.
## Возвращает текст ошибки или "" — если удалять безопасно.
static func _unsafe_output_dir(abs_dir: String, project_dir: String) -> String:
	var target: String = abs_dir.replace("\\", "/").simplify_path().trim_suffix("/")
	var project: String = project_dir.replace("\\", "/").simplify_path().trim_suffix("/")
	if target.is_empty():
		return "Output dir is empty"
	# Windows и macOS сравнивают пути без учёта регистра: иначе Z:/GAME при
	# проекте Z:/Game проходит проверку и экспорт стирает исходники.
	var t := target.to_lower()
	var p := project.to_lower()
	if p == t or p.begins_with(t + "/"):
		# target — сам проект или его родитель: удаление уничтожит исходники.
		return "Refusing to export into %s: it contains the project" % target
	if t == p + "/.." or not t.contains("/"):
		return "Refusing to export into %s: looks like a root directory" % target
	return ""

static func _make_dir_recursive(abs_path: String) -> bool:
	if DirAccess.dir_exists_absolute(abs_path):
		return true
	var err := DirAccess.make_dir_recursive_absolute(abs_path)
	return err == OK or DirAccess.dir_exists_absolute(abs_path)

static func _remove_dir_recursive(abs_path: String) -> void:
	if not DirAccess.dir_exists_absolute(abs_path):
		return
	var dir := DirAccess.open(abs_path)
	if not dir:
		return
	dir.list_dir_begin()
	var f := dir.get_next()
	while not f.is_empty():
		if f != "." and f != "..":
			var full := abs_path.path_join(f)
			if dir.current_is_dir():
				_remove_dir_recursive(full)
			else:
				dir.remove(f)
		f = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(abs_path)
