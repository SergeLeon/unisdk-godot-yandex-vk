# Интеграция UniSDK в Godot-игру

> Пошаговая методичка: от пустого проекта до Web-сборки, которая проходит модерацию Яндекс.Игр и VK Игр.
> Версия SDK: **1.4.0** · Godot **4.3+** (проверено на 4.6.2 и 4.7.2).

---

## 0. Что понадобится

| Что | Зачем |
|---|---|
| Godot 4.3+ с шаблонами экспорта **Web** | без них сборка не выйдет; версия движка и шаблонов должны совпадать |
| Аддон `addons/uni_sdk` | [Godot Asset Store](https://store.godotengine.org/asset/sergeleon/unisdk/) или копирование папки |
| Аккаунт Яндекса + организация в консоли разработчика | публикация в Яндекс.Играх |
| VK ID + приложение в VK Mini Apps | публикация в VK Играх |
| Node.js | деплой на VK Hosting (`npx @vkontakte/vk-miniapps-deploy`) |

---

## 1. Установка аддона

1. Поставь UniSDK из Asset Store либо скопируй `addons/uni_sdk` в проект.
2. **Project → Project Settings → Plugins** → включи **UniSDK**.
3. Autoload `UniSDK` зарегистрируется сам.
4. При первом запуске плагин создаст профили платформ (Yandex + VK).

Ничего в существующем коде менять не нужно: пока SDK не инициализирован, `UniSDK` доступен как autoload, а в редакторе работает mock-режим.

---

## 2. Настройки проекта

**Project → Project Settings → UniSDK:**

| Настройка | По умолчанию | Что делать |
|---|---|---|
| `uni_sdk/general/auto_init` | `true` | оставить `true` — SDK сам стартует при загрузке |
| `uni_sdk/general/auto_call_game_ready` | `true` | оставить `true`, если не хочешь управлять готовностью вручную |
| `uni_sdk/general/auto_apply_locale` | `true` | оставить `true` либо ставить локаль самому (§4) |
| `uni_sdk/general/auto_pause_tree` | `false` | включи `true`, если у тебя пауза игры — это `get_tree().paused` |
| `uni_sdk/ads/auto_mute_audio` | `true` | не выключай: площадки требуют тишину во время рекламы |
| `uni_sdk/ads/interstitial_cooldown` | `60.0` | не уменьшай ниже 60 с |
| `uni_sdk/ads/interstitial_timeout` | `30.0` | управление вернётся игре не позже чем через 30 с |
| `uni_sdk/ads/rewarded_timeout` | `55.0` | аналогично для rewarded |
| `uni_sdk/player/get_data_min_interval_sec` | `15.0` | троттлинг чтения сохранений |
| `uni_sdk/payments/auto_check_unconsumed` | `true` | проверять невосстановленные покупки при старте |

> ⚠️ `uni_sdk/general/debug_log` пока не читается логгером: уровень зависит от типа сборки (DEBUG в debug, WARN в release).

---

## 3. Порядок старта игры — обязательный

Обе площадки проверяют, что игра сообщает о готовности через SDK. Правильная последовательность:

1. инициализация SDK;
2. определение языка и установка локали — **до** первого рендера UI;
3. `game_ready()` — когда игра готова принимать ввод и показывать меню;
4. `gameplay_start()` — когда началась игра (после этого можно показывать рекламу).

```gdscript
extends Node
# bootstrap.gd — автозагрузка или сцена загрузки

func _ready() -> void:
    await UniSDK.ensure_initialized()

    var lang: String = UniSDK.environment.get_lang()
    if not lang.is_empty():
        TranslationServer.set_locale(lang)

    UniSDK.game_ready()

    # сохранения читаем только после initialize
    var save: Dictionary = await UniSDK.player.get_data(["coins", "level"])
    print("Coins: ", save.get("coins", 0))

    UniSDK.gameplay_start()
```

Правила, за которые снимают с модерации:

- `game_ready()` — **один раз**, после того как интерфейс реально готов; не раньше загрузки ассетов.
- `gameplay_start()` / `gameplay_stop()` — по границам игрового процесса (меню, пауза, реклама).
- Не блокируй главный поток на `await` дольше пары секунд — площадки считают зависание ошибкой загрузки.

---

## 4. Локализация

Площадки требуют русский и английский (остальные — по желанию). Язык берётся из платформы, а не из браузера и не из системных настроек.

```gdscript
const LOCALE_MAP := { "pt": "pt_BR", "zh": "zh_CN" }

var lang: String = UniSDK.environment.get_lang()
lang = LOCALE_MAP.get(lang, lang)
TranslationServer.set_locale(lang)
```

Если `auto_apply_locale = true`, SDK сделает это сам, но только после инициализации. Единственный случай, когда нужно вручную — если UI строится до `ensure_initialized()`.

---

## 5. Сохранения

Это самое частое место, где игры ломаются после публикации. Четыре правила:

### 5.1. Всегда передавай явный список ключей

```gdscript
const SAVE_KEYS := ["coins", "level", "achievements", "upgrades"]

# ❌ на VK вернётся пустой объект: VK Storage не умеет «получить все ключи»
var bad = await UniSDK.player.get_data(null)

# ✅ работает везде
var data: Dictionary = await UniSDK.player.get_data(SAVE_KEYS)
```

### 5.2. `setData` в Яндексе не мержит — передавай полный набор

```gdscript
var full := { "coins": 150, "level": 3, "achievements": ["first"], "upgrades": { "laser": 2 } }
await UniSDK.player.set_data(full, true)
```

`set_data` с частичным набором затрёт остальные ключи на Яндексе.

### 5.3. Проверяй статус облака и не пиши поверх непрочитанного

```gdscript
var read: Dictionary = await UniSDK.player.get_data_ex(SAVE_KEYS)
if not read.get("ok", false):
    # облако недоступно — это НЕ «сохранения нет»
    # покажи прогресс из локального кэша и не отправляй нули в облако
    return

var write: Dictionary = await UniSDK.player.set_data_ex({ "coins": 550 }, true)
if not write.get("cloud_ok", true):
    # запись осталась в локальном бэкапе, отправим позже
    pass
```

### 5.4. Сворачивание приложения — сохранись немедленно

```gdscript
func _ready() -> void:
    UniSDK.game_paused.connect(_on_pause)

func _on_pause() -> void:
    UniSDK.player.set_data_now({"coins": current_coins})
```

### Лимиты и подводные камни

| Ограничение | Значение |
|---|---|
| Размер `setData` | 200 КБ |
| Размер `setStats` | 10 КБ |
| Чтение `getData` (Яндекс) | 20 раз / 5 мин |
| Запись `setData` (Яндекс) | 100 раз / 5 мин |
| `VKWebAppStorageSet` | 1000 вызовов / час на пользователя |
| Ключей в VK Storage | 1000, значение до 4096 символов |
| Троттлинг `get_data` | 15 с (настраивается) |

- **Удаление сохранения**: VK Storage не умеет удалять ключи. Пиши значения по умолчанию (`set_data(defaults, true)`), пустой `{}` — no-op.
- **Не проверяй `is_authorized()`** при выборе хранилища: player data работает и для неавторизованных.
- **Не используй localStorage** напрямую — прогресс не перенесётся между устройствами (требование п. 2.3.8 правил VK Mini Apps).

---

## 6. Реклама

```gdscript
# Rewarded — только по явному действию игрока
if UniSDK.ads.can_show_rewarded():
    var res: Dictionary = await UniSDK.show_rewarded()
    if res.get("rewarded", false):
        give_reward()
    else:
        # показ не состоялся: reason = not_filled | unsupported | timeout | error
        show_message("Реклама недоступна, попробуйте позже")

# Interstitial — не на старте игры, с кулдауном
if UniSDK.ads.can_show_interstitial():
    await UniSDK.show_interstitial()

# Баннер
if UniSDK.ads.can_show_banner():
    await UniSDK.ads.show_banner()
    await UniSDK.ads.hide_banner()
    var status = await UniSDK.ads.get_banner_status()
```

Что проверяют площадки:

- **Rewarded не начисляется без `res.rewarded == true`** — иначе игрок получает награду за неудачный показ.
- **Interstitial нельзя показывать на старте и чаще кулдауна**: SDK хранит время последнего показа в хранилище платформы (переживает перезагрузку), но вызывать его всё равно надо осознанно.
- **Звук и пауза**: `auto_mute_audio` (по умолчанию `true`) глушит мастер-шину; `auto_pause_tree` ставит дерево на паузу. Если пауза своя — обрабатывай `game_paused`/`game_resumed`.
- **Баннер**: позиция автоматическая (портрет — снизу, ландшафт — справа), на VK требуется Bridge 2.15.1+.

Таймауты уже встроены: rewarded — 55 с, interstitial — 30 с, проверка `is_ad_available()` — 10 с. Управление всегда возвращается в игру.

---

## 7. Покупки

```gdscript
if UniSDK.payments.can_purchase():
    await UniSDK.payments.init_payments(true)

    var catalog: Array = []
    if UniSDK.payments.can_get_catalog():
        catalog = await UniSDK.payments.get_catalog()

    var purchase: Dictionary = await UniSDK.payments.purchase("coins_100")
    if purchase.has("error"):
        print("покупка не прошла: ", purchase.error)
    else:
        await sync_grants_from_server()   # выдачу делает сервер!
```

- **Товар на VK и в OK выдаёт только сервер.** `VKWebAppShowOrderBox` подтверждает оплату на клиенте, но `purchaseToken`/`signature` клиентские и фиктивные, `get_purchases()` для VK/OK всегда пуст.
- **Каталог (`get_catalog`) — только Яндекс.** На VK/OK `can_get_catalog()` вернёт `false`.
- **Одно окно покупки на игру**: повторный `purchase()` вернёт `{ "error": "Purchase already in progress" }`. Гаси кнопку по `payments.is_purchase_in_flight()`.
- `init_payments({ "signed": true })` на VK/OK подписи не даёт — проверка подписи только на сервере.

---

## 8. Лидерборды, отзывы, ярлык

```gdscript
if UniSDK.leaderboards.can_set_score():
    await UniSDK.leaderboards.set_score("highscores", 2500, "mage")

# на VK показывай только запись игрока
if UniSDK.leaderboards.is_full_leaderboard_available():
    var top = await UniSDK.leaderboards.get_entries("highscores", { "quantityTop": 10, "includeUser": true })

if UniSDK.feedback.is_review_supported():
    var can = await UniSDK.feedback.can_review()
    if can.get("value", false):
        await UniSDK.feedback.request_review()

if UniSDK.shortcut.is_shortcut_supported():
    if await UniSDK.shortcut.can_show_prompt():
        await UniSDK.shortcut.show_prompt()
```

Кнопки отзывов/ярлыков/полного лидерборда автоматически скрываются на неподдерживающей платформе через capability-методы — не рисуй их вручную по `OS.get_name()`.

---

## 9. Различия платформ (для UI)

| Возможность | Яндекс | VK mobile | VK desktop | OK |
|---|---|---|---|---|
| Авторизация | опционально | всегда | всегда | всегда |
| Диалог входа | ✅ | ❌ | ❌ | ❌ |
| Сохранения | ✅ | ✅ | ✅ | ✅ |
| Interstitial / rewarded | ✅ | ✅ | по ответу VK | по ответу OK |
| Баннер | ✅ | ✅ | ✅ | ✅ |
| Покупки | ✅ | ✅ | ✅ | ✅ |
| Каталог покупок | ✅ | ❌ | ❌ | ❌ |
| Лидерборды | полные | только запись | только запись | только запись |
| Отзывы | ✅ | ❌ | ❌ | ❌ |
| Ярлык | ✅ | ✅ (mobile) | ❌ | ✅ (в приложении) |

Проверка в рантайме:

```gdscript
var platform: String = UniSDK.get_platform()   # "yandex" | "vk" | "ok" | "mock"
UniSDK.platform_detected.connect(func(p): print("platform: ", p))
```

---

## 10. Mock-режим в редакторе

В редакторе платформа определяется как `mock`: игры нет в браузере, но SDK не падает и отдаёт правдоподобные ответы.

- Игрок, ID, авторизация настраиваются в `uni_sdk/mock/*`.
- Мок-сохранения лежат в `user://unisdk_mock_data.json` — сбросить: **Project → Tools → UniSDK: Reset Mock Data**.
- Локальный бэкап игрока: **UniSDK: Reset Player Backup**.
- Проверяй в редакторе логику «нет рекламы / нет покупки / нет сети»: в mock доступны соответствующие ветки.

---

## 11. Конфигурация платформ и экспорт

1. **Project → Tools → UniSDK: Configure Platforms...** — включи платформы, проверь имена пресетов и выходные папки, вставь `app_id` и токен для VK-хостинга, при необходимости JS-шаблон HTML, ZIP и hosting config.
2. **UniSDK: Create Selected Presets** — создаст/обновит `export_presets.cfg`.
3. **UniSDK: Export Selected Builds** — экспорт с пост-обработкой:
   - патч Emscripten (обход ложной проверки Safari в Android WebView);
   - cache-busting `index.js?v=<ts>`;
   - версионирование `index_<ts>.wasm/.pck/audio-worklet`;
   - hosting config для VK;
   - ZIP для загрузки (hosting config в ZIP не попадает).

> ⚠️ Экспорт обязательно через меню UniSDK, а не `--export-release` напрямую: пост-обработка живёт в пункте меню, а не в экспорт-хуках.

Результат:

```
res://build/
├── yandex/index.html, index.js, index_<ts>.wasm/.pck, yandex_build.zip
└── vk/index.html, index.js, index_<ts>.wasm/.pck, vk-hosting-config.json, vk_build.zip
```

Добавь в `.gitignore`:

```
build/
```

`build/vk/vk-hosting-config.json` содержит секретный `access_token` — в коммит не попадёт только при игнорировании папки.

---

## 12. Деплой в VK Hosting

1. В `build/vk/vk-hosting-config.json` укажи `app_id` и `access_token` (сервисный ключ приложения VK).
2. В папке `build/vk`:
   ```bash
   npx @vkontakte/vk-miniapps-deploy
   ```
3. Получишь `stage-app...pages.vk-apps.ru` (dev) и `prod-app...pages-ac.vk-apps.ru` (prod).

Dev/stage — только для проверки UI: там **не работают сохранения, реклама и платежи**. Всё тестируй на prod-URL.

В ЗИП для VK `vk-hosting-config.json` не включай (плагин его и так исключает).

---

## 13. Чек-лист интеграции

- [ ] SDK включён, `ensure_initialized()` вызывается в загрузке
- [ ] `game_ready()` вызывается один раз после готовности UI
- [ ] локаль ставится до первого рендера UI
- [ ] сохранения читаются с явным списком ключей, запись — полным набором
- [ ] ошибка чтения облака не приводит к записи нулей
- [ ] сохранение при сворачивании (`game_paused`)
- [ ] rewarded начисляется только при `res.rewarded == true`
- [ ] interstitial не на старте и с кулдауном ≥ 60 с
- [ ] звук глушится при рекламе (`auto_mute_audio`)
- [ ] покупки: выдача только после успешной `purchase()` (без `error`), на VK/OK — через сервер
- [ ] capability-кнопки (отзывы, ярлык, каталог, лидерборд) скрываются через `can_*`/`is_*`
- [ ] сборка сделана через **UniSDK: Export Selected Builds**, а не `--export-release`
- [ ] проверено на prod-URL VK (не stage) и на опубликованной версии Яндекса
- [ ] `build/` в `.gitignore`

---

## 14. Частые ошибки

| Симптом | Причина | Лечение |
|---|---|---|
| На VK сохранения пустые | `get_data(null)` | передавай явный список ключей |
| После обновления на Яндексе пропал прогресс | `set_data` частичным набором | передавай полный набор |
| Прогресс не переносится между устройствами | сохраняешь в `user://` / localStorage | только `UniSDK.player.set_data/get_data` |
| Игра белый экран в Android WebView/VK | проверка Safari в Emscripten | экспорт через меню UniSDK (патч `index.js`) |
| После обновления WebView грузится старая сборка | кэш `wasm/pck` | экспорт через UniSDK (версионирование payload) |
| Игра не стартует в iframe Яндекса | блокировка контекстного меню/скриптов | убери внешние скрипты и заявь домены |
| Баннер не появляется | VK Bridge < 2.15.1 | обнови шаблон VK (входит в аддон) |
| Interstitial «не идёт» в первый визит | кулдаун из хранилища от прошлой сессии | подожди кулдаун; не обнуляй хранилище |
| В редакторе всё работает, в браузере нет | `mock` vs реальная площадка | проверяй на prod-URL, не на stage |

---

## 15. Дальше

- Полный справочник API, лимиты и внутренности мостов — [DOCUMENTATION.md](../DOCUMENTATION.md)
- Публикация и оформление карточек — [publishing.md](publishing.md)
