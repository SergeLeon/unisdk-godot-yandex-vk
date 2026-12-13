@tool
class_name UniAtomicIO
extends RefCounted

## Атомарная запись файла: пишем во временный, затем переименовываем.
##
## Переименование поверх существующего файла на Windows падает, поэтому
## старую версию уводим в sidecar `.bak`. Так в любой момент на диске есть
## либо прежнее содержимое, либо новое (или `.bak` + `.tmp`), но не пустота.
## Раньше старый файл сначала удалялся: сбой между удалением и переименованием
## стирал сейв целиком.
static func write_string(abs_path: String, content: String) -> bool:
	var tmp := abs_path + ".tmp"
	var bak := abs_path + ".bak"

	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(content)
	f.flush()
	f.close()

	if not FileAccess.file_exists(abs_path):
		return DirAccess.rename_absolute(tmp, abs_path) == OK

	if FileAccess.file_exists(bak):
		# Старый бэкап не критичен: если его не убрать, переименование упадёт.
		DirAccess.remove_absolute(bak)
	if DirAccess.rename_absolute(abs_path, bak) != OK:
		return false
	if DirAccess.rename_absolute(tmp, abs_path) == OK:
		return true

	# Переименовать новый файл не удалось — возвращаем старый на место.
	DirAccess.rename_absolute(bak, abs_path)
	return false
