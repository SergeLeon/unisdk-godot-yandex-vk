@tool
class_name UniPayments
extends RefCounted

signal purchase_success(purchase: Dictionary)
signal purchase_failed(error: String)
signal catalog_loaded(catalog: Array)
signal purchases_loaded(purchases: Array)
signal unconsumed_purchases_found(purchases: Array)

var _core: Node
## Причина последней неудачи кассы (пустая строка — ошибки не было):
## init/purchase/getCatalog/getPurchases/consumePurchase. Площадка пишет
## исходный текст в адаптер, модуль отдаёт его наружу.
var last_error: String = ""
var auto_check_unconsumed: bool = true
## Защита от параллельных окон покупки: два быстрых нажатия «Купить» открывали
## две кассы, и по какой из ответов придёт — неизвестно (а серверный callback
## может прийти за оба заказа).
var _purchase_in_flight: bool = false

func _init(core: Node) -> void:
	_core = core
	auto_check_unconsumed = bool(ProjectSettings.get_setting("uni_sdk/payments/auto_check_unconsumed", true))


# ------------------------------------------------------------------
#  Platform capabilities
# ------------------------------------------------------------------

## Покупки доступны?
## Yandex: всегда.
## VK / OK: да — VKWebAppShowOrderBox работает на Android, iOS, Mobile Web и
## Web у обеих площадок. Десктопная веб-версия не отсекается.
func is_purchase_supported() -> bool:
	return true


## Каталог товаров доступен?
## Yandex: да.
## VK / OK: API каталога отсутствует.
func is_catalog_supported() -> bool:
	return UniPlatformRegistry.supports(_core.get_platform(), "payments_catalog")


func can_purchase() -> bool:
	return is_purchase_supported()

func can_get_catalog() -> bool:
	return is_catalog_supported()


# ------------------------------------------------------------------
#  Lifecycle
# ------------------------------------------------------------------

func init(options: Dictionary = {}) -> bool:
	last_error = ""
	var ok: bool = await _core.get_adapter().init_payments(options)
	if not ok:
		last_error = _adapter_error("initPayments failed")
	# На VK/OK списка покупок нет — проверять нечего, лишний запрос только
	# тормозит старт игры.
	if ok and auto_check_unconsumed and is_purchases_list_supported():
		_check_unconsumed.call_deferred()
	return ok

func init_payments(signed: bool = false) -> bool:
	return await init({ "signed": signed })


# ------------------------------------------------------------------
#  Purchase
# ------------------------------------------------------------------

func purchase(product_id: String, developer_payload: String = "") -> Dictionary:
	last_error = ""
	if not is_purchase_supported():
		last_error = "Purchase not supported on this platform"
		purchase_failed.emit(last_error)
		return { "error": last_error }
	if _purchase_in_flight:
		last_error = "Purchase already in progress"
		purchase_failed.emit(last_error)
		return { "error": last_error }

	_purchase_in_flight = true
	var purchase_data: Dictionary = await _core.get_adapter().purchase(product_id, developer_payload)
	_purchase_in_flight = false
	# Адаптер отдаёт { "error": причина } при отказе площадки. Причину нельзя
	# терять: именно по ней видно, почему площадка не продаёт (не настроен
	# get_item, отклонён callback, не пройдена модерация).
	if purchase_data.has("error"):
		last_error = str(purchase_data["error"])
		purchase_failed.emit(last_error)
		return purchase_data
	if purchase_data.is_empty():
		last_error = "Purchase failed"
		purchase_failed.emit(last_error)
		return purchase_data
	purchase_success.emit(purchase_data)
	return purchase_data


## Идёт ли окно покупки прямо сейчас (кнопку «Купить» лучше погасить).
func is_purchase_in_flight() -> bool:
	return _purchase_in_flight


# ------------------------------------------------------------------
#  Catalog
# ------------------------------------------------------------------

func get_catalog() -> Array:
	last_error = ""
	if not is_catalog_supported():
		last_error = "Catalog is not supported on this platform"
		catalog_loaded.emit([])
		return []
	var catalog: Array = await _core.get_adapter().get_catalog()
	last_error = _adapter_error("")
	catalog_loaded.emit(catalog)
	return catalog


# ------------------------------------------------------------------
#  Purchases list
# ------------------------------------------------------------------

## Можно ли перечитать покупки с площадки?
## Yandex: да. VK / OK: нет — у VK Bridge нет списка покупок, подтверждение
## приходит ТОЛЬКО на сервер игры (get_item + уведомление о статусе заказа).
## Не полагайся на get_purchases() для VK/OK: выдавай товар по серверу.
func is_purchases_list_supported() -> bool:
	return UniPlatformRegistry.supports(_core.get_platform(), "payments_list")

func can_get_purchases() -> bool:
	return is_purchases_list_supported()


func get_purchases() -> Array:
	last_error = ""
	var purchases: Array = await _core.get_adapter().get_purchases()
	last_error = _adapter_error("")
	purchases_loaded.emit(purchases)
	return purchases

func consume_purchase(purchase_token: String) -> bool:
	last_error = ""
	var ok: bool = await _core.get_adapter().consume_purchase(purchase_token)
	if not ok:
		last_error = _adapter_error("Failed to consume purchase")
	return ok

func _check_unconsumed() -> void:
	var purchases: Array = await get_purchases()
	if not purchases.is_empty():
		unconsumed_purchases_found.emit(purchases)

func consume_all_purchases() -> Array:
	var purchases: Array = await get_purchases()
	var consumed: Array = []
	for p in purchases:
		var token: String = str(p.get("purchaseToken", ""))
		if not token.is_empty():
			if await consume_purchase(token):
				consumed.append(p)
	return consumed


# ------------------------------------------------------------------
#  Helpers
# ------------------------------------------------------------------

func _adapter_error(fallback: String) -> String:
	if _core != null:
		var adapter: Variant = _core.get_adapter()
		if adapter != null:
			var e: Variant = adapter.get("last_error")
			if e != null and not str(e).is_empty():
				return str(e)
	return fallback


func get_price_formatted(product: Dictionary) -> String:
	var price_str: String = str(product.get("price", ""))
	if not price_str.is_empty():
		return price_str
	var val: String = str(product.get("priceValue", ""))
	var cur: String = str(product.get("priceCurrencyCode", ""))
	if not cur.is_empty():
		return "%s %s" % [val, cur]
	return val


## URL иконки портальной валюты из IProduct (getPriceCurrencyImage).
## Yandex SDK отдаёт протокол-относительный URL `//yastatic.net/...` —
## возвращаем абсолютный https-URL, пригодный для HTTPRequest.
func get_currency_icon_url(product: Dictionary, size: String = "medium") -> String:
	var key: String = "currencyImageMedium"
	match size:
		"small":
			key = "currencyImageSmall"
		"svg":
			key = "currencyImageSvg"
	var url: String = str(product.get(key, ""))
	if url.is_empty():
		for fallback_key in ["currencyImageMedium", "currencyImageSmall", "currencyImageSvg"]:
			url = str(product.get(fallback_key, ""))
			if not url.is_empty():
				break
	if url.begins_with("//"):
		url = "https:" + url
	return url