# UniSDK — полная документация

> Справочник по модулям, настройкам проекта, различиям платформ и внутреннему устройству JS-мостов.
> Актуально для версии **1.5.0**. Краткий обзор и установка — в [README.md](README.md).

---

## Содержание

1. [Обзор](#1-обзор)
2. [Ключевые особенности](#2-ключевые-особенности)
3. [Архитектура](#3-архитектура)
4. [Структура проекта](#4-структура-проекта)
5. [Установка](#5-установка)
6. [Настройки проекта](#6-настройки-проекта)
7. [Конфигурация платформ](#7-конфигурация-платформ)
8. [Экспорт сборок](#8-экспорт-сборок)
9. [VK Hosting Deploy](#9-vk-hosting-deploy)
10. [Быстрый старт](#10-быстрый-старт)
11. [Определение платформы](#11-определение-платформы)
12. [Инициализация](#12-инициализация)
13. [Установка локали](#13-установка-локали)
14. [Platform capabilities](#14-platform-capabilities)
15. [API Reference](#15-api-reference)
16. [Различия платформ](#16-различия-платформ)
17. [Синхронизация сохранений между устройствами](#17-синхронизация-сохранений-между-устройствами)
18. [Лимиты платформ](#18-лимиты-платформ)
19. [Внутреннее устройство JS-мостов](#19-внутреннее-устройство-js-мостов)
20. [Патч Emscripten и cache-busting](#20-патч-emscripten-и-cache-busting)
21. [Editor Mock Mode](#21-editor-mock-mode)
22. [Миграция с Yandex-only SDK](#22-миграция-с-yandex-only-sdk)
23. [Известные ограничения](#23-известные-ограничения)
24. [Troubleshooting](#24-troubleshooting)
25. [Быстрая шпаргалка](#25-быстрая-шпаргалка)
26. [Changelog](#26-changelog)
27. [Как помочь проекту](#27-как-помочь-проекту)

---

## 1. Обзор

**UniSDK** — универсальный плагин для Godot 4.3+, абстрагирующий работу с несколькими игровыми платформами:

- **Яндекс.Игры** (`yandex.ru/games`) — через YaGames SDK
- **VK Игры** (`vk.ru/games`) — через VK Bridge
- **Одноклассники** (`ok.ru/games`) — через тот же VK Bridge (частичная поддержка)

Один и тот же игровой код работает на всех платформах. Адаптер определяется автоматически при запуске.

---

## 2. Ключевые особенности

- **Единый API**: `UniSDK.ads.show_rewarded()` работает и в Яндексе, и в VK.
- **Автодетект платформы**: одна Web-сборка запускается везде.
- **Модульная система платформ**: добавление новой платформы — регистрация профиля без правок логики экспорта.
- **Platform capability методы**: проверка доступности каждой фичи до её вызова (`can_show_rewarded()`, `is_purchase_supported()`, `can_request_review()` и т.д.).
- **Настраиваемый экспорт**: диалог конфигурации платформ, ZIP, hosting config.
- **Синхронизация сохранений между устройствами** через облако платформы (Yandex Player Data / VK Storage).
- **VK Storage с localStorage-кэшем и diff-записями**: только изменившиеся ключи уходят в облако.
- **Автоматическая позиция баннера**: снизу в портрете, справа в ландшафте (VK Bridge 2.15.1+).
- **Устойчивость к таймаутам VK Bridge**: все вызовы обёрнуты в `_safeSend()` с fallback.
- **Последовательная запись в VK Storage**: обход известного бага параллельных вызовов.
- **Защита от rate limit**: троттлинг лидербордов (1 запрос/сек), player data чтения (15 сек), VK Storage (1000 вызовов/час).
- **Патч Emscripten-вывода**: убирает ложную проверку Safari версии, из-за которой игра не запускалась в Android WebView (в том числе внутри VK).
- **Cache-busting для index.js**: автоматическая подстановка `?v=<timestamp>` в HTML — обход агрессивного кэша WebView.
- **Защита звука и паузы**: мьют `AudioServer` во время рекламы (включён по умолчанию); автопауза дерева (`auto_pause_tree`) — опция, срабатывает и на рекламу, и на платформенную паузу (сворачивание вкладки).
- **Атомарная запись JSON**: mock и backup не повреждаются при падении.
- **Единый логгер** с уровнями DEBUG/INFO/WARN/ERROR.

### Поддерживаемые версии

| Компонент | Версия |
|---|---|
| Godot | 4.3+ |
| GDScript | 2.0 |
| Yandex Games SDK | последний стабильный |
| VK Bridge | **2.15.1+** (CDN) |

---

## 3. Архитектура

### Схема

```
+-------------------------------------------------------------------+
|                     Игровой код (GDScript)                        |
|                    UniSDK.ads.show_rewarded()                     |
+-------------------------------------------------------------------+
                                  |
                                  v
+-------------------------------------------------------------------+
|                        UniSDK (Autoload)                          |
|  - PlatformDetector: yandex / vk / mock                           |
|  - Модули: ads, player, payments, leaderboards, storage, ...      |
|  - UniLogger, UniAtomicIO                                         |
+-------------------------------------------------------------------+
           |                       |                       |
           v                       v                       v
+---------------------+ +---------------------+ +---------------------+
|  YandexAdapter      | |  VKAdapter          | |  YandexMockBridge   |
|  (inline в HTML)    | |  (inline в HTML)    | |  (редактор)         |
+---------------------+ +---------------------+ +---------------------+
           |                       |
           v                       v
+---------------------+ +---------------------+
|  YaGames SDK        | |  VK Bridge SDK      |
+---------------------+ +---------------------+
```

### Слои

1. **Игровой код** — обращается только к `UniSDK.*`.
2. **Фасад `UniSDK`** — точка входа, содержит подмодули.
3. **Адаптеры** — `YandexAdapter`, `VKAdapter`, `YandexMockBridge`.
4. **JS-мосты** — инлайнятся прямо в HTML-шаблоны (`templates/yandex_template.html`, `templates/vk_template.html`).
5. **Mock-мост** — используется в редакторе, хранит данные в `user://unisdk_mock_data.json`.

> ⚠️ JS-мосты **не хранятся отдельными .js файлами**, а инлайнятся в шаблоны. Это требование Web-экспорта Godot (файлы из `res://` не отдаются как статика).

---

## 4. Структура проекта

```
addons/uni_sdk/
├── plugin.cfg
├── uni_sdk_plugin.gd                # EditorPlugin
├── uni_sdk_export_plugin.gd         # EditorExportPlugin (экспорт + патч + cache-busting)
├── uni_sdk.gd                       # Autoload (фасад)
├── platform_detector.gd
├── core/
│   ├── logger.gd                    # UniLogger (уровни)
│   ├── atomic_io.gd                 # Атомарная запись JSON
│   ├── platform_profile.gd
│   └── platform_registry.gd
├── adapters/
│   ├── platform_adapter.gd
│   ├── yandex_adapter.gd
│   └── vk_adapter.gd
├── modules/
│   ├── ads.gd                       # + can_show_rewarded / interstitial / banner
│   ├── player.gd                    # + can_open_auth_dialog
│   ├── payments.gd                  # + can_purchase / can_get_catalog
│   ├── leaderboards.gd              # + can_set_score / can_get_entries
│   ├── storage.gd
│   ├── feedback.gd                  # + is_review_supported
│   ├── shortcut.gd                  # + is_shortcut_supported
│   ├── device.gd
│   └── environment.gd
├── ui/
│   ├── platform_config_dialog.gd
│   ├── yandex_banner_container.gd
│   ├── yandex_review_button.gd
│   └── yandex_shortcut_button.gd
├── mock/
│   └── mock_bridge.gd
└── templates/
    ├── yandex_template.html
    └── vk_template.html             # VK Bridge 2.15.1 + banner positions
```

---

## 5. Установка

1. Поставь аддон из [Godot Asset Store](https://store.godotengine.org/asset/sergeleon/unisdk/) либо скопируй папку `addons/uni_sdk` в свой проект.
2. **Project → Project Settings → Plugins** → включи **UniSDK**.
3. Autoload `UniSDK` зарегистрируется автоматически.
4. При первом запуске плагин создаст дефолтные профили платформ (Yandex + VK).

---

## 6. Настройки проекта

**Project → Project Settings → UniSDK:**

| Настройка | Тип | По умолчанию | Описание |
|---|---|---|---|
| `uni_sdk/general/auto_init` | `bool` | `true` | Автоинициализация SDK при старте |
| `uni_sdk/general/auto_call_game_ready` | `bool` | `true` | Автоматический `game_ready()` |
| `uni_sdk/general/auto_apply_locale` | `bool` | `true` | Автоматическая установка локали |
| `uni_sdk/general/auto_pause_tree` | `bool` | `false` | `get_tree().paused = true` при рекламе и при платформенной паузе (сворачивание вкладки) |
| `uni_sdk/general/debug_log` | `bool` | `false` | Зарегистрирован в настройках, но `UniLogger` его пока не читает: уровень зависит от типа сборки (DEBUG в debug, WARN в release) |
| `uni_sdk/ads/auto_mute_audio` | `bool` | `true` | Глушить master-шину при рекламе |
| `uni_sdk/ads/interstitial_cooldown` | `float` | `60.0` | Кулдаун между межстраничными (сек) |
| `uni_sdk/ads/interstitial_timeout` | `float` | `30.0` | Жёсткий лимит ожидания показа interstitial (сек) |
| `uni_sdk/ads/rewarded_timeout` | `float` | `55.0` | Жёсткий лимит ожидания показа rewarded (сек) |
| `uni_sdk/ads/check_timeout` | `float` | `10.0` | Лимит быстрой проверки «есть ли реклама» (сек); по таймауту показ не отменяется |
| `uni_sdk/ads/telemetry_events` | `int` | `100` | Сколько событий рекламы держать в памяти для отчёта |
| `uni_sdk/ads/telemetry_path` | `string` | `user://ad_telemetry.json` | Куда `dump_telemetry()` сохраняет отчёт |
| `uni_sdk/player/get_data_min_interval_sec` | `float` | `15.0` | Троттлинг чтения player data |
| `uni_sdk/payments/auto_check_unconsumed` | `bool` | `true` | Проверять невосстановленные покупки |
| `uni_sdk/mock/player_name` | `string` | `"Test Player (Editor)"` | Ник игрока в mock |
| `uni_sdk/mock/player_unique_id` | `string` | `"mock_player_12345"` | ID в mock |
| `uni_sdk/mock/is_authorized` | `bool` | `true` | Авторизация в mock |

---

## 7. Конфигурация платформ

**Project → Tools → UniSDK: Configure Platforms...**

Диалог позволяет настроить для каждой платформы:

| Поле | Описание |
|---|---|
| **Enabled** | Участвует ли в создании пресетов и экспорте |
| **Preset name** | Имя пресета в `export_presets.cfg` |
| **Output directory** | Папка сборки |
| **HTML template** | Путь к Custom HTML Shell |
| **Create ZIP** | Создавать ли ZIP после экспорта |
| **ZIP name** | Имя ZIP-файла |
| **Hosting config** | Создавать ли конфиг хостинга |
| **Hosting config name** | Имя файла конфига |
| **Hosting config content (JSON)** | Содержимое |

Внизу диалога — две кнопки: **Validate JSON** (проверить синтаксис hosting config) и **Reset to Defaults** (вернуть профили к заводским значениям).

### Формат hosting config для VK

```json
{
  "static_path": ".",
  "app_id": 0,
  "access_token": "<YOUR_VK_SERVICE_TOKEN>",
  "endpoints": {
    "mobile": "index.html",
    "mvk": "index.html",
    "web": "index.html"
  }
}
```

- `endpoints` — **обязательное поле** для `vk-miniapps-deploy`, без него будет `TypeError`.

---

## 8. Экспорт сборок

### Пункты меню

| Пункт | Действие |
|---|---|
| **UniSDK: Configure Platforms...** | Диалог настройки платформ (§7) |
| **UniSDK: Create Selected Presets** | Создаёт/обновляет пресеты |
| **UniSDK: Export Selected Builds** | Экспорт + патч Emscripten + cache-busting + hosting config + ZIP |
| **UniSDK: Reset Mock Data** | Удаляет `user://unisdk_mock_data.json` |
| **UniSDK: Reset Player Backup** | Удаляет `user://unisdk_player_backup.json` |
| **UniSDK: Open Documentation** | Открывает ссылку на документацию в браузере |

### Что делает плагин при экспорте

1. Сохраняет все сцены.
2. Создаёт пресеты с правильными `html/custom_html_shell` и `export_path`.
3. Для каждой платформы:
   - Чистит папку сборки (отказывается, если путь совпадает с проектом или содержит его).
   - Сохраняет существующий hosting config (с токенами).
   - Запускает Godot CLI (`--export-release`).
   - **Патчит `index.js`**: заменяет проверки версий браузеров (`currentSafariVersion<150200` и т.д.) на `if(false)`.
   - **Патчит `index.html`**: заменяет `<script src=index.js>` на `<script src=index.js?v=<timestamp>>`.
   - **Версионирует payload**: переименовывает `index.wasm`, `index.pck` и audio-worklet в `index_<timestamp>.*` и правит `GODOT_CONFIG.executable` + ключи `fileSizes`.
   - Восстанавливает hosting config.
   - Создаёт ZIP (кроме hosting config).

### Результат

```
res://build/
├── yandex/
│   ├── index.html           # со cache-busting
│   ├── index.js             # с патчем Safari
│   ├── index_<ts>.wasm      # версия в имени — чтобы не отдавался кэш
│   ├── index_<ts>.pck
│   └── yandex_build.zip
└── vk/
    ├── index.html
    ├── index.js
    ├── index_<ts>.wasm
    ├── index_<ts>.pck
    ├── vk-hosting-config.json   # НЕ в ZIP — содержит токен
    └── vk_build.zip
```

> ⚠️ Добавь `build/vk/vk-hosting-config.json` в `.gitignore` — там секретный `access_token`.

---

## 9. VK Hosting Deploy

VK Игры используют CDN VK. Деплой через `@vkontakte/vk-miniapps-deploy`.

### Шаги

1. Заполни `build/vk/vk-hosting-config.json`:
   - `app_id` — ID приложения.
   - `access_token` — сервисный ключ из VK Dev Console (Manage → Service token).
2. Запусти деплой:
   ```bash
   cd build/vk
   npx @vkontakte/vk-miniapps-deploy
   ```
3. После деплоя получишь URL вида `https://prod-app54788505-*.pages.vk-apps.ru`.

### Dev vs Prod режим VK

| Режим | URL | Storage | Платежи | Отзывы | Реклама |
|---|---|---|---|---|---|
| **dev** | `stage-app*.pages.vk-apps.ru` | ❌ | ❌ | ❌ | ❌ |
| **prod** | `prod-app*.pages.vk-apps.ru` | ✅ | ✅ (mobile) | ❌ | ✅ (mobile + banner desktop) |

**В dev-режиме VK сохранения не работают** — это ограничение stage-окружения.

---

## 10. Быстрый старт

```gdscript
extends Node

func _ready() -> void:
    await UniSDK.ensure_initialized()

    var lang: String = UniSDK.environment.get_lang()
    if not lang.is_empty():
        TranslationServer.set_locale(lang)

    UniSDK.game_ready()
    UniSDK.gameplay_start()

    var save_data = await UniSDK.player.get_data()
    print("Coins: ", save_data.get("coins", 0))
```

> ⚠️ Всегда жди `ensure_initialized()` перед первым обращением к `UniSDK.player.*`.

---

## 11. Определение платформы

### `UniSDK.get_platform() -> String`

Возвращает `"yandex"`, `"vk"` или `"mock"`.

```gdscript
match UniSDK.get_platform():
    "yandex": setup_yandex_ui()
    "vk":     setup_vk_ui()
    _:        setup_editor_ui()
```

### `UniSDK.get_platform_enum() -> PlatformDetector.Platform`

Типобезопасный вариант.

### `UniSDK.get_sub_platform() -> String`

Для VK возвращает `"vk"` или `"ok"` (Одноклассники).

### `UniSDK.is_web() -> bool`

`true`, если игра запущена в браузере.

---

## 12. Инициализация

### `init(options: Dictionary = {}) -> bool`

Инициализирует SDK через адаптер. Асинхронный. Идемпотентный.

### `ensure_initialized() -> bool`

Дожидается завершения инициализации. Гарантирует, что после `await` доступны `player.get_data()`, `player.is_authorized()` и т.д.

### Порядок инициализации

1. `_adapter.init()` — JS init или mock.
2. Извлекаются `environment` и `device`.
3. Если `auto_apply_locale` — устанавливается локаль.

> В mock-режиме шаги 2–3 пропускаются: платформенных данных нет, локаль не переопределяется.
4. `await player._ensure_initialized()` — профиль игрока готов.
5. `is_initialized = true`.
6. Если `auto_call_game_ready` — `game_ready()`.

### Сигналы

| Сигнал | Параметры |
|---|---|
| `sdk_initialized` | `data: Dictionary` |
| `platform_detected` | `platform: String` |
| `game_paused` / `game_resumed` | — |
| `history_back_requested` | — |
| `account_selection_opened` / `account_selection_closed` | — |

> ⚠️ `platform_detected` эмитится через `call_deferred()` — слушатели в `_ready()` сцены успеют подключиться.

---

## 13. Установка локали

Локаль нужно устанавливать **до первого рендера UI**.

### Автоматически

При `auto_apply_locale = true` (по умолчанию) SDK сам выставит `TranslationServer.set_locale()`.

### Вручную

```gdscript
await UniSDK.ensure_initialized()
var lang: String = UniSDK.environment.get_lang()
if not lang.is_empty():
    TranslationServer.set_locale(lang)
```

### Маппинг

```gdscript
const LOCALE_MAP := { "pt": "pt_BR", "zh": "zh_CN" }
var lang: String = UniSDK.environment.get_lang()
lang = LOCALE_MAP.get(lang, lang)
TranslationServer.set_locale(lang)
```

---

## 14. Platform capabilities

**Модули рекламы, покупок, лидербордов, отзывов, ярлыков и профиля игрока имеют методы для проверки доступности своих функций** (у `storage`, `device` и `environment` их нет — эти данные доступны всегда). Используйте их перед вызовом, чтобы UI корректно скрывал недоступные кнопки и не было ошибок на неподдерживаемых платформах.

| Модуль | Метод | Что проверяет |
|---|---|---|
| `UniSDK.ads` | `is_rewarded_supported()` / `can_show_rewarded()` | Платформа поддерживает rewarded |
| `UniSDK.ads` | `is_interstitial_supported()` | Платформа поддерживает interstitial |
| `UniSDK.ads` | `can_show_interstitial()` | Платформа + кулдаун |
| `UniSDK.ads` | `is_banner_supported()` / `can_show_banner()` | Платформа поддерживает баннеры |
| `UniSDK.payments` | `is_purchase_supported()` / `can_purchase()` | Платформа поддерживает покупки |
| `UniSDK.payments` | `is_catalog_supported()` / `can_get_catalog()` | Платформа поддерживает каталог |
| `UniSDK.payments` | `is_purchases_list_supported()` / `can_get_purchases()` | Можно перечитать покупки (VK/OK — нет) |
| `UniSDK.payments` | `is_purchase_in_flight()` | Окно покупки уже открыто (гаси кнопку) |
| `UniSDK.leaderboards` | `is_set_score_supported()` / `can_set_score()` | Платформа умеет / можно сейчас (платформа + авторизация) |
| `UniSDK.leaderboards` | `is_get_entries_supported()` / `can_get_entries()` | Платформа умеет / можно сейчас (платформа + авторизация) |
| `UniSDK.leaderboards` | `is_full_leaderboard_available()` | Доступен ли полный топ (VK/OK — `false`) |
| `UniSDK.feedback` | `is_review_supported()` / `can_request_review()` | Платформа поддерживает отзывы |
| `UniSDK.shortcut` | `is_shortcut_supported()` / `can_show_shortcut()` | Платформа поддерживает ярлыки |
| `UniSDK.player` | `is_auth_dialog_supported()` / `can_open_auth_dialog()` | Платформа поддерживает диалог входа |
| `UniSDK.player` | `is_player_data_supported()` | Всегда `true` (для симметрии) |

### Как использовать в UI

```gdscript
# В popup с рекламой за возрождение
btn_watch_ad.visible = (
    GameState.player_lost_reason == PlayerLostReason.OUT_OF_ENERGY
    and GameState.num_energy_boosts < MAX_ENERGY_BOOSTS
    and UniSDK.ads.can_show_rewarded()
)
```

```gdscript
# В UI магазина
btn_buy.visible = UniSDK.payments.can_purchase()
catalog_panel.visible = UniSDK.payments.can_get_catalog()
```

```gdscript
# В UI лидербордов
btn_submit_score.visible = UniSDK.leaderboards.can_set_score()
if UniSDK.leaderboards.is_full_leaderboard_available():
    _show_full_top()
else:
    _show_player_only()
```

```gdscript
# В UI кнопки "Оставить отзыв"
review_button.visible = UniSDK.feedback.is_review_supported() \
    and (await UniSDK.feedback.can_review()).get("value", false)
```

> ⚠️ Capability-методы безопасно вызывать до инициализации: пока `is_initialized == false`, `is_*_supported()` возвращает `true` оптимистично, чтобы UI не мигал. Исключения — `payments.is_catalog_supported()`, `payments.is_purchases_list_supported()` и `leaderboards.is_full_leaderboard_available()`: они отвечают по платформе и на VK/OK дают `false` сразу. После `UniSDK.ensure_initialized()` результат точный.

### Единая таблица возможностей платформ

Возможности площадок собраны в `UniPlatformRegistry.CAPABILITIES` (`core/platform_registry.gd`) — модули не разбрасывают `if platform == "vk"` по коду:

```gdscript
UniPlatformRegistry.supports("yandex", "leaderboards_full") # true
UniPlatformRegistry.supports("ok", "leaderboards_full")     # false (ok — алиас vk)
UniPlatformRegistry.supports("unknown", "payments_catalog") # false (неизвестная платформа — консервативно)
var caps: Dictionary = UniPlatformRegistry.get_capabilities(platform)
```

Ключи: `leaderboards_full`, `leaderboards_entry`, `leaderboards_entries_require_auth`, `leaderboards_score`, `leaderboards_score_requires_auth`, `payments_catalog`, `payments_list`, `feedback_review`, `shortcut`, `shortcut_mobile_only`. `is_*_supported()` отвечает только за возможность платформы, `can_*()` — за возможность с учётом требуемой авторизации. Добавляя площадку, расширяй таблицу; неизвестная платформа получает все `false`.

---

## 15. API Reference

### Lifecycle & Core

```gdscript
UniSDK.game_ready()
UniSDK.gameplay_start()
UniSDK.gameplay_stop()
var t: int = UniSDK.get_server_time()
var ok: bool = await UniSDK.is_available_method("leaderboards.setScore")
var sent: bool = await UniSDK.dispatch_event("EXIT")
UniSDK.dispatch_exit()
```

### Реклама

```gdscript
# Capability check
if UniSDK.ads.can_show_rewarded():
    var res: Dictionary = await UniSDK.show_rewarded()
    # { success, rewarded, was_shown, error, reason, duration }
    # reason: shown | not_filled | unsupported | timeout | error
    if res.rewarded:
        give_reward()

# Interstitial с проверкой кулдауна
if UniSDK.ads.can_show_interstitial():
    await UniSDK.show_interstitial()

# Точная проверка «есть ли что показывать» прямо сейчас (VKWebAppCheckNativeAds).
# Точная только на VK: на Яндекс.Играх адаптер всегда отвечает «доступно».
if await UniSDK.ads.is_ad_available("rewarded"):
    await UniSDK.show_rewarded()

# Состояние формата: supported | unknown | disabled
var state: String = UniSDK.ads.get_format_state("rewarded")

# Баннеры
if UniSDK.ads.can_show_banner():
    var banner: Dictionary = await UniSDK.ads.show_banner()
    # Нормализованный ответ на всех площадках:
    # { success, is_showing, reason, ...сырые поля площадки }
    # reason — всегда строка (не null); при отказе/ошибке — причина,
    # при успешном показе пустая. is_showing = площадка подтвердила показ.
    await UniSDK.ads.hide_banner()
    var status: Dictionary = await UniSDK.ads.get_banner_status()
    # { is_showing, reason }
```

> ⏱ Кулдаун межстраничных хранится в хранилище платформы (ключ `unisdk_ads_last_interstitial`): он переживает перезагрузку вкладки, поэтому «обнулить» его повторным запуском игры нельзя. Одна запись в хранилище на показ (лимит 1000 вызовов/час от этого не страдает: interstitial не чаще кулдауна).

> ⏱ Показ ограничен по времени: 55 с для rewarded, 30 с для interstitial, 10 с на проверку `is_ad_available()` — управление всегда возвращается игре. Лимиты с запасом к таймаутам JS-моста (45 / 20 с): внешний слой обязан ждать дольше внутреннего, иначе игра сдаётся раньше, чем VK закроет ролик, и награда теряется. Проверка перед показом отменяет interstitial только при **явном** отказе площадки («рекламы нет»); молчание в пределах 10 с — не повод отменять показ. При `res.rewarded == false` показ не состоялся (нет фила, таймаут или отказ платформы) — сообщите об этом игроку. Поле `reason` есть у rewarded; у interstitial в ветке «формат не поддерживается» возвращается только `{ success, was_shown, error }`.

### Профиль игрока

```gdscript
var info = await UniSDK.player.open_auth_dialog()
var is_auth: bool = UniSDK.player.is_authorized()
var user_id: String = UniSDK.player.get_id()
var name: String = UniSDK.player.get_name()
var photo: String = UniSDK.player.get_photo("medium")
var tex: Texture2D = await UniSDK.player.get_avatar_texture("medium")

# Capability check (на VK диалог не поддерживается)
if UniSDK.player.can_open_auth_dialog():
    show_auth_button()
```

### Сохранения

```gdscript
await UniSDK.player.set_data({ "coins": 500, "level": 3 }, true)
var data: Dictionary = await UniSDK.player.get_data(["coins", "level"])
await UniSDK.player.set_stats({ "high_score": 12000 })
var updated = await UniSDK.player.increment_stats({ "kills": 10 })

# Статус облака — когда важно не потерять прогресс
var read: Dictionary = await UniSDK.player.get_data_ex(["coins", "level"])
# { ok, data, from_cache }: ok = false — облако недоступно (это не «сохранения нет»)
var write: Dictionary = await UniSDK.player.set_data_ex({ "coins": 550 }, true)
# { ok, success, cloud_ok }: cloud_ok = false — запись осталась в локальном бэкапе
# на VK в ответе ещё failed (сколько ключей не ушло) и deferred (запись отложена)
UniSDK.player.set_data_now({ "coins": 550 })   # синхронно, при сворачивании приложения
```

**Под капотом:**

- **Yandex**: `player.setData()` / `player.getData()` + localStorage-кэш с diff.
- **VK / OK**: `VKWebAppStorageSet/Get` + localStorage-зеркало + diff. Облако читается первым и с повторами; локальный кэш отдаётся только как фолбэк и со статусом `cloud_ok: false`.
- **Параметр `flush`**: на Яндекс.Играх уходит в `player.setData(changed, true)` — запись выполняется сразу. В VK-мост не передаётся: там запись и так уходит после diff.

**Троттлинг `get_data()`**: если полный набор читали меньше 15 секунд назад, вернётся кэш.

> ⚠️ **Никогда не проверяй `is_authorized()` при выборе хранилища** — player data API работает для всех.
>
> ⚠️ `setData()` в Яндексе **не мержит** данные. Всегда передавай полный набор ключей.
>
> ⚠️ **Сбой чтения нельзя считать пустым сохранением**: не записывай в облако, пока `get_data_ex()` не вернул `ok = true`, иначе локальные нули затрут прогресс с другой платформы.

### Лидерборды

```gdscript
if UniSDK.leaderboards.can_set_score():
    await UniSDK.leaderboards.set_score("highscores", 2500, "mage")

UniSDK.leaderboards.set_score_debounced("highscores", 5000, "", 1.0)

if UniSDK.leaderboards.can_get_entries():
    var top = await UniSDK.leaderboards.get_entries("highscores", {
        "quantityTop": 10, "includeUser": true
    })
    if top.is_empty():
        # Это ошибка (или неподдерживаемая площадка), а не «пустая доска»:
        # причина — в last_error (404, лимит запросов, неверные опции, нет входа).
        print("leaderboard error: ", UniSDK.leaderboards.last_error)
```

- **Ошибки не теряются.** Адаптеры пишут причину в `UniLogger.warn` и в `adapter.last_error`; модуль отдаёт её в `UniSDK.leaderboards.last_error` (пустая строка — ошибки не было). Пустой `{}` у `get_entries()`/`get_player_entry()`/`get_description()` означает ошибку или неподдерживаемую платформу; успешный ответ с пустой доской приходит словарём с `entries: []`.
- **Опции нормализуются в одном месте** (`UniLeaderboards`): `quantityTop` → 1..20, `quantityAround` → 1..10, сумма `quantityTop + quantityAround` ≤ 20 (иначе площадка может отклонить запрос целиком). Адаптер опции больше не подрезает. Значения по умолчанию — как у SDK площадки (5 и 5).
- **Таймауты чтения** — короткие, из `UniPlatformRegistry.LEADERBOARDS_LIMITS` (`entries_timeout_sec` 12, `player_entry_timeout_sec` 12, `description_timeout_sec` 10, `score_timeout_sec` 12), а не общий 60 с.
- `is_get_entries_supported()` / `is_set_score_supported()` — чистая возможность платформы; `can_get_entries()` / `can_set_score()` дополнительно учитывают требуемую авторизацию (`leaderboards_entries_require_auth` / `leaderboards_score_requires_auth` в таблице возможностей). На VK/OK полного топа нет (`is_full_leaderboard_available() == false`), `get_entries()` возвращает только запись игрока.

### Платежи

```gdscript
if UniSDK.payments.can_purchase():
    await UniSDK.payments.init_payments(true)
    var catalog = await UniSDK.payments.get_catalog() if UniSDK.payments.can_get_catalog() else []
    var purchase = await UniSDK.payments.purchase("coins_100")
    if purchase.has("error"):
        print("покупка не прошла: ", purchase.error)   # причина от площадки
    else:
        await sync_grants_from_server()   # выдачу делает сервер
```

> ⚠️ **Товар на VK и в OK выдаёт только сервер.** `VKWebAppShowOrderBox` подтверждает платёж на клиенте, но `purchaseToken` и `signature` клиентские и фиктивные, `get_purchases()` для VK/OK всегда пуст (`can_get_purchases() == false`), а `consume_purchase()` — no-op. Единственный надёжный канал — платёжные уведомления площадки: `get_item` (описание товара) и подтверждение заказа; **для VK и OK это два РАЗНЫХ URL**, задаются в настройках платежей приложения. Если ответ `purchase()` не дошёл до игры, восстановление возможно только запросом к своему серверу.
>
> `init_payments({ "signed": true })` на VK/OK подписи не даёт — SDK пишет предупреждение в лог. Проверка подписи возможна только на сервере.
>
> ⚠️ Окно покупки одно на игру: `purchase()` во время уже открытого окна сразу вернёт `{ "error": "Purchase already in progress" }`. Состояние доступно через `payments.is_purchase_in_flight()` — гаси кнопку, пока окно открыто.

- **Ошибки кассы не теряются.** `UniPayments.last_error` (и `adapter.last_error`) хранит причину последней неудачи `init_payments` / `purchase` / `get_catalog` / `get_purchases` / `consume_purchase`; адаптер пишет её в `UniLogger.warn` с текстом площадки. Пустой каталог или список покупок может быть и успешным ответом — ориентируйся на `last_error`.
- **Цена и валюта — из `IProduct`.** `get_price_formatted(product)` возвращает строку `IProduct.price` (валюта может быть `RUB`, `YAN` и т.п. — не хардкодить), `IProduct.priceCurrencyCode` — код валюты. `get_currency_icon_url(product, size = "medium")` возвращает абсолютный URL иконки валюты из `IProduct.getPriceCurrencyImage` (`//yastatic.net/...` → `https://...`, запасные поля `currencyImageMedium` / `currencyImageSmall` / `currencyImageSvg`). JS-мост `getCatalog` уже резолвит протокол-относительные URL через `location.protocol`.

### Хранилище

```gdscript
await UniSDK.storage.set_item("user_settings", '{ "sound": true }')
var val: String = await UniSDK.storage.get_item("user_settings")
```

### Отзывы и ярлыки

```gdscript
if UniSDK.feedback.is_review_supported():
    var can = await UniSDK.feedback.can_review()
    if can.get("value", false):
        await UniSDK.feedback.request_review()

if UniSDK.shortcut.is_shortcut_supported():
    if await UniSDK.shortcut.can_show_prompt():
        var res = await UniSDK.shortcut.show_prompt()
```

### Устройство и окружение

```gdscript
var device_type: String = UniSDK.device.get_type()
var is_mob: bool = UniSDK.device.is_mobile()
var is_desk: bool = UniSDK.device.is_desktop()
var orientation: String = await UniSDK.device.get_orientation()

var lang: String = UniSDK.environment.get_lang()
var browser_lang: String = UniSDK.environment.get_browser_lang()
var tld: String = UniSDK.environment.get_tld()
var app_id: String = UniSDK.environment.get_app_id()

# Время. На VK/OK иначе это часы устройства, которые игрок может перевести.
var now_ms: int = UniSDK.get_server_time()
UniSDK.set_server_time_offset(server_ms_from_my_backend - int(Time.get_unix_time_from_system() * 1000.0))
```

---

## 16. Различия платформ

| Возможность | Яндекс | VK (mobile) | VK (desktop) | OK |
|---|---|---|---|---|
| **Инициализация** | `YaGames.init()` | `VKWebAppInit` | `VKWebAppInit` | `VKWebAppInit` |
| **Готовность** | `LoadingAPI.ready()` | No-op | No-op | No-op |
| **Авторизация** | Опциональная | Всегда | Всегда | Всегда |
| **Диалог входа** | ✅ | ❌ | ❌ | ❌ |
| **Сохранения** | ✅ | ✅ | ✅ | ✅ |
| **Interstitial** | ✅ | ✅ | ⚠️ по ответу VK | ⚠️ по ответу OK |
| **Rewarded** | ✅ | ✅ | ⚠️ по ответу VK | ⚠️ по ответу OK |
| **Banner** | ✅ | ✅ (портрет — снизу, ландшафт — справа) | ✅ (портрет — снизу, ландшафт — справа) | ✅ |
| **Покупки** | ✅ | ✅ | ✅ | ✅ |
| **Каталог** | ✅ | ❌ | ❌ | ❌ |
| **Лидерборды** | ✅ | Только запись | Только запись | Только запись |
| **Отзывы** | ✅ | ❌ | ❌ | ❌ |
| **Ярлыки** | ✅ | ✅ (mobile) | ❌ | ✅ (в мобильном приложении) |
| **Back-кнопка** | `HISTORY_BACK` | `VKWebAppChangeFragment` | ✅ | ✅ |
| **Язык** | `environment.i18n.lang` | `vk_language` | `vk_language` | `vk_language` |

### Рекомендации по UX

1. **Отзывы**: используйте `UniSDK.feedback.is_review_supported()` — скроет кнопку на VK/OK автоматически.
2. **Лидерборды**: проверяйте `is_full_leaderboard_available()` — на VK показывайте только запись игрока.
3. **Покупки**: `can_purchase()` возвращает `true` и на VK, и в OK — `VKWebAppShowOrderBox` по документации работает на Android, iOS, Mobile Web и в веб-версии обеих площадок. Кнопку не скрывай заранее: если площадка откажет, `purchase()` вернёт ошибку.
4. **Rewarded**: `can_show_rewarded()` вернёт `false` только когда погашены **оба** формата (по 3 явных отказа на каждый, включая interstitial). Это одинаково для VK и OK. Кнопку **не скрывай заранее** — попробуй показать и, если `res.rewarded == false`, сообщи игроку о неудаче (и при необходимости убери/заблокируй кнопку).
5. **Баннеры**: `can_show_banner()` возвращает `true` на VK и в OK (в том числе в веб-версии). Позиция автоматическая.

---

## 17. Синхронизация сохранений между устройствами

**Требование пункта 2.3.8 правил VK Mini Apps**: прогресс должен синхронизироваться между версиями для разных платформ (десктоп и мобильные).

### Как UniSDK это обеспечивает

- **Yandex**: `player.setData()` / `getData()` — облако Яндекса доступно для всех игроков (включая неавторизованных через localStorage браузера).
- **VK / OK**: `VKWebAppStorageSet` / `Get` — облако VK, привязанное к `user_id`, а не к устройству и браузеру.
- Облако читается первым и с повторами; локальный кэш отдаётся только когда облако недоступно — и со статусом `cloud_ok: false` в `get_data_ex()`.
- Запись отправляет только изменившиеся ключи и отвечает после реальной отправки (`cloud_ok`).
- При сворачивании приложения приходит `UniSDK.game_paused` — сохранитесь и вызовите `set_data_now()`.

### Ключевое правило

**Всегда передавайте явный список ключей в `get_data()`**, если используете VK Storage:

```gdscript
# ❌ ПЛОХО для VK — VK Bridge не поддерживает "получить все ключи":
var data = await UniSDK.player.get_data(null)

# ✅ ХОРОШО — работает везде:
const SAVE_KEYS := ["coins", "level", "achievements"]
var data = await UniSDK.player.get_data(SAVE_KEYS)
```

Если передать `null`, на Яндекс.Играх данные подтянутся (YaGames API это умеет), но **на VK Storage вы получите пустой объект**, и игра прочитает локальный кэш с текущего устройства.

### Пример из игры автора (`save_state.gd`)

```gdscript
const SAVE_KEYS := [
    "total_game_time", "beat_game", "total_bricks_destroyed",
    "bosses_cleared", "money", "diamonds", "upgrade_levels",
    # ... остальные ключи
]

func get_save_data():
    if _has_sdk() and UniSDK.player:
        await _ensure_player_ready()
        # Явный список ключей — критично для VK Storage.
        var cloud_data = await UniSDK.player.get_data(SAVE_KEYS)
        if cloud_data is Dictionary and not cloud_data.is_empty():
            return cloud_data
    # Fallback на локальный файл
    ...
```

### Удаление сохранения

VK Storage не умеет удалять ключи. Правильный способ — **перезаписать значениями по умолчанию**:

```gdscript
func delete_save():
    var defaults := _build_defaults_dict()
    await UniSDK.player.set_data(defaults, true)
```

Если записать пустой `{}`, `UniPlayer.set_data()` вернёт `true` (это no-op), и облако не изменится.

---

## 18. Лимиты платформ

### Yandex Games SDK

| Метод | Лимит |
|---|---|
| `player.getData()` | 20 раз / 5 мин |
| `player.setData()` | 100 раз / 5 мин |
| `player.getStats()` | 60 раз / 1 мин |
| `player.incrementStats()` | 60 раз / 1 мин |
| `player.getPlayer()` | 20 раз / 5 мин |
| `leaderboards.setScore()` | 1 раз / 1 сек |
| `leaderboards.getEntries()` | 1 раз / 1 сек |
| Размер `setData` payload | 200 КБ |
| Размер `setStats` payload | 10 КБ |
| `quantityTop` | 1..20 (default 5) |
| `quantityAround` | 1..10 |

### VK Bridge

| Параметр | Лимит |
|---|---|
| `VKWebAppStorageSet` вызовов | 1000 / час на пользователя |
| Всего ключей в storage | 1000 |
| Длина значения ключа | 4096 символов |
| `VKWebAppShowNativeAds` | Все платформы; в вебе площадка может отказать |
| `VKWebAppShowOrderBox` | Android, iOS, Mobile Web, Web (VK и OK) |
| `VKWebAppAddToHomeScreenInfo` | Только Android |
| `VKWebAppShowBannerAd` | Все платформы (VK и OK, включая веб) |

### Что SDK делает автоматически

- **Троттлинг лидербордов** — 1 запрос/сек.
- **Троттлинг `get_data`** — 15 сек (настраивается).
- **Diff записи** — в облако уходят только изменившиеся ключи.
- **Проверка размера** `set_player_data` — предупреждение при превышении 200 КБ.
- **Rate limit VK storage** — при приближении к 990 вызовам в час или после 5 сбоев подряд запись берёт паузу на 60 секунд (а не отключается до перезапуска).
- **Проверка платформы** для рекламы/платежей/ярлыков — на неподдерживаемой платформе возвращается ошибка без вызова VK.

---

## 19. Внутреннее устройство JS-мостов

### Общий контракт событий

```javascript
{ "event": "open" }
{ "event": "rewarded" }
{ "event": "close", "wasShown": true }
{ "event": "error", "error": "..." }
```

### `call_js_async` в GDScript

```gdscript
var res: Dictionary = await UniSDK.call_js_async("methodName", [arg1, arg2], timeout_sec)
```

**Особенности:**

1. **Защита от GC**: `JavaScriptObject` сохраняется в `_active_js_callbacks`.
2. **Очередь отложенных событий**: повторные вызовы колбэка → `_ad_event_queue`.
3. **Таймаут**: по истечении — возврат `{ success: false, error: "Timeout: <метод>" }`.
4. **Поколения**: `_release_ad_callbacks_deferred` использует счётчик поколений.

### Diff-логика записи

При `setPlayerData(storageSet)`:

1. **Локально сохраняем ВСЕГДА** — мгновенно, без сети.
2. **Собираем только изменившиеся ключи** — сравнение с `_sentValues`.
3. **Если изменений нет** — облако вообще не дёргается.
4. **Отправляем** в облако **только изменившиеся ключи**.
5. **После успеха** — обновляем `_sentValues`.

GDScript получает ответ после реальной отправки: `{ success, cloud_ok, changed, failed, deferred }`.

Единый формат значений — функция `normalizeValue()`.

### `vk_template.html` — особенности

#### 1. `_safeSend(method, params, timeoutMs, fallbackValue, silentTimeout)`

Универсальная обёртка с таймаутом.

#### 2. Storage: облако первым, кэш — только фолбэк

`storageGet`:
```
1. VKWebAppStorageGet                    → до 4 сек на попытку
2. Повтор при сбое                       → 2 попытки, пауза 500 мс
3. Облако не ответило                    → localStorage + cloud_ok: false
```

`storageSet`:
```
1. Мгновенно пишет в localStorage        → 0 мс
2. Считает diff с _sentValues
3. Последовательно отправляет изменившиеся ключи в VK
4. Отвечает GDScript после отправки      → cloud_ok / failed / deferred
```

**Последовательная отправка** — критично: VK Bridge ломает промисы при параллельных `VKWebAppStorageSet`.

#### 3. Позиция баннера зависит от ориентации

```javascript
_buildBannerParams: function () {
    var landscape = isLandscape();
    if (landscape) {
        return {
            layout_type: 'overlay',
            banner_align: 'right',
            orientation: 'vertical'
        };
    } else {
        return {
            banner_location: 'bottom',
            orientation: 'horizontal',
            height_type: 'regular'
        };
    }
}
```

При смене ориентации (`resize` / `orientationchange`) баннер пересоздаётся с новыми параметрами.

#### 4. Проверка размера значений

Перед отправкой значения обрезаются до 4096 символов.

#### 5. Rate limit 1000/час

Каждая попытка записи (успех или ошибка) увеличивает счётчик. При приближении к 990 вызовам в час или после 5 сбоев подряд запись приостанавливается на 60 секунд (`_storageWriteRetryAfterMs`) — облако не отключается насовсем, следующий вызов попробует снова.

---

## 20. Патч Emscripten и cache-busting

### Проблема 1: ложная проверка Safari

Emscripten в сгенерированном `index.js` парсит `userAgent`. В Android WebView (в том числе внутри VK) `userAgent` содержит `Version/4.0`, и Emscripten думает, что это Safari 4.0, ниже требуемой 15.2.0, и выбрасывает исключение:

```
Uncaught (in promise) Error: This emscripten-generated code requires Safari v15.2.0 (detected v040000)
```

Игра не запускается. **Решение:** `UniSDKExportPlugin._patch_emscripten_browser_checks()` заменяет условия на `false` после каждого экспорта.

### Проблема 2: WebView кэширует старый `index.js`

При обновлении сборки браузер продолжает использовать старый `index.js`, поэтому патч не применяется. **Решение:** `UniSDKExportPlugin._add_cache_busting()` добавляет `?v=<timestamp>` к подключению `index.js` в `index.html`. Прежний `?v=...` при повторном экспорте заменяется, параметры не плодятся.

### Проблема 3: WebView кэширует старые `index.wasm` / `index.pck`

Это сам бинарь игры, а не лоадер: `?v=` к нему не приписать, потому что Godot склеивает адреса из `GODOT_CONFIG.executable` (`${exe}.wasm`, `${exe}.pck`, `${exe}.audio.worklet.js`), и query попал бы внутрь имени. **Решение:** `UniSDKExportPlugin._add_payload_cache_busting()` переименовывает файлы в `index_<timestamp>.wasm/.pck/.audio.worklet.js` и правит `GODOT_CONFIG.executable` вместе с ключами `fileSizes`. Если формат `GODOT_CONFIG` в текущей версии Godot другой, шаг тихо пропускается и сборка остаётся нетронутой.

### Проверка после экспорта

В консоли должно быть:
```
[UniSDK] Patched Emscripten browser checks in <путь к сборке>/index.js
[UniSDK] Added cache-busting to index.js in index.html
[UniSDK] Versioned payload: index_<timestamp> (wasm,pck,audio.worklet.js,...)
```

В `build/vk/index.html`:
```html
<script src=index.js?v=1730123456></script>
```

### Ручное исправление уже собранного билда

1. Открой `build/vk/index.js`.
2. Найди `currentSafariVersion<150200`, `currentFirefoxVersion<100`, `currentChromeVersion<95`.
3. Замени каждое на `false`.
4. Открой `build/vk/index.html`, замени `<script src=index.js>` на `<script src=index.js?v=2>`.
5. Задеплой заново.

### Очистка кэша на стороне VK

VK Dev Console → ваше приложение → **Manage → Cache** → **Clear cache**. Либо подожди TTL (5–15 минут).

---

## 21. Editor Mock Mode

В редакторе Godot (F5) SDK работает offline:

- **Платформа**: `PlatformDetector` вернёт `MOCK`.
- **Адаптер**: тот же `YandexAdapter`, но вместо JS-моста подставляется `YandexMockBridge`.
- **Хранение**: `user://unisdk_mock_data.json` (атомарная запись).
- **Задержки**: эмуляция рекламы (0.5–0.8 сек).
- **Capability-методы**: до первого действия возвращают `true`; дальше отражают реальное состояние (после `request_review()` отзыв больше не «доступен», в течение кулдауна `can_show_interstitial()` вернёт `false`).
- **Лидерборды как на площадке**: mock проверяет лимиты опций (`quantityTop` 1..20, `quantityAround` 1..10, сумма ≤ 20 — иначе `{success: false, error}`), считает `rank`/`userRank` по очкам, учитывает `quantityTop`/`quantityAround`/`includeUser`; `get_leaderboard_player_entry()` без записи игрока отдаёт ошибку `LEADERBOARD_PLAYER_NOT_PRESENT`, как Яндекс.
- **Инъекция сбоев для тестов**: `mock_bridge.set_forced_error(method, message)` / `mock_bridge.clear_forced_errors()`; ключи: `leaderboard_entries`, `leaderboard_player_entry`, `leaderboard_score`, `banner_show`, `banner_status`, `purchase`, `get_catalog`, `get_purchases`, `consume_purchase`. Сбои живут в памяти и не сохраняются в `unisdk_mock_data.json`.
- **Каталог как на площадке**: URL иконок валюты в mock-каталоге протокол-относительные (`//yastatic.net/...`), как их отдаёт `getPriceCurrencyImage` — это ловит ошибки нормализации URL в играх; `UniPayments.get_currency_icon_url` приводит их к `https://`.

### Сброс данных

- **Project → Tools → UniSDK: Reset Mock Data** — очищает `unisdk_mock_data.json`.
- **Project → Tools → UniSDK: Reset Player Backup** — очищает `unisdk_player_backup.json`.

---

## 22. Миграция с Yandex-only SDK

### Массовая замена

```
YandexGames.        →  UniSDK.
```

### Что перенести вручную

1. **Autoload**: удалить `YandexGames`, добавить `UniSDK`.
2. **UI-компоненты**: `get_node_or_null("YandexGames")` → `get_node_or_null("UniSDK")`.
3. **Project Settings**: ключи `yandex_games/*` → `uni_sdk/*`.

### Что НЕ изменится

- Сигнатуры методов `ads.show_rewarded()`, `player.get_data()` и т.д.
- Формат возвращаемых словарей.
- Имена сигналов.

---

## 23. Известные ограничения

1. **VK не имеет каталога товаров** — `payments.get_catalog()` пуст.
2. **VK не имеет API отзывов** — `feedback.can_review()` возвращает `{ "value": false, "reason": "NOT_SUPPORTED" }`.
3. **VK лидерборды** — только запись игрока, полный топ недоступен.
4. **VK покупки** — `VKWebAppShowOrderBox` работает на Android, iOS, Mobile Web и в веб-версии; на десктопе возможен отказ площадки, тогда `purchase()` вернёт ошибку.
5. **VK реклама (interstitial/rewarded)** — в веб-версии площадка часто отдаёт ошибку, но SDK не отсекает её заранее по платформе: показ пробуется, а формат гасится только после 3 явных отказов («not supported»).
6. **Баннеры работают и на десктопе** — это самый надёжный рекламный формат в веб-версии.
7. **OK поддерживает баннеры** — `can_show_banner()` возвращает `true`; формат гасится только по явному отказу площадки.
8. **OK поддерживает interstitial/rewarded** — VK разрешает монетизировать игры и в Одноклассниках; SDK пробует показ и гасит формат после явных отказов.
9. **VK dev-режим не сохраняет** — используй prod URL.
10. **VK Bridge может тормозить** на `desktop_web` — обёрнут в `_safeSend` с fallback.
11. **VK Storage не умеет удалять ключи** — удаление = перезапись значениями по умолчанию.
12. **Yandex `setData` не мержит** — всегда передавай полный набор.
13. **Yandex лидерборды только для авторизованных**.
14. **Локаль до первого рендера UI** — иначе первый кадр на неправильном языке.
15. **ZIP-архив** содержит `index.html` в корне — требование обеих платформ.
16. **JS-мосты инлайнятся** в HTML — отдельные .js-файлы не работают в Web-экспорте.
17. **`platform_detected` эмитится deferred** — не используй его в `_init()`.
18. **`get_data(null)` не работает в VK Storage** — всегда передавай явный список ключей.
19. **VK/OK покупки нельзя перечитать с площадки** — `can_get_purchases() == false`, `get_purchases()` пуст, `consume_purchase()` — no-op. Выдача товара только по серверному уведомлению; иначе платёж, чей ответ потерялся, не восстановить.
20. **VK/OK не отдают подпись покупки** — `signature` в ответе `purchase()` пустой, `init_payments({ "signed": true })` на веб-платформах пишет предупреждение. Проверка — на сервере.
21. **VK/OK не отдают серверное время** — `get_server_time()` = часы устройства + `set_server_time_offset()`. Без смещения таймеры и скидки обходятся переводом часов.
22. **`show_banner()` может вернуть `success: false`** — это не ошибка вызова, а факт «баннер не показался» (нет фила, модерация, отказ площадки). Причина в `reason`.
23. **Аватарки в вебе зависят от CORS** — `get_avatar_texture()` в Web-сборке качает фото через XHR; если CDN не отдаёт `Access-Control-Allow-Origin`, всегда будет процедурный аватар (в лог пишется предупреждение с URL). Проверяй в DevTools, а портрет при необходимости проксируй через свой сервер.
24. **Локальный бэкап привязан к аккаунту** — секция `platform|app_id|uniqueId` в `user://unisdk_player_backup.json`; старые секции по имени платформы читаются как фолбэк, но не удаляются.
25. **Экспорт переименовывает payload** — `index_<ts>.wasm/.pck/.audio.worklet.js` в каждом билде, старые файлы на CDN остаются мусором; зато обновление сборки больше не упирается в кэш WebView.
26. **Настройки Web-пресетов SDK не перезаписывает** — ручные правки (`custom_template`, `include_filter`, `head_include`) сохраняются; чтобы вернуть новый дефолт ключа, удали ключ или пресет.

---

## 24. Troubleshooting

### Игра не запускается в VK на Android

**Симптом:** белый экран, в консоли `This emscripten-generated code requires Safari v15.2.0`.

**Решение:** проверь, что в `build/vk/index.js` условия `if(currentSafariVersion<150200)` заменены на `if(false)`, и что в `build/vk/index.html` подключение `<script src=index.js?v=...>`. Если нет — пересобери через **UniSDK: Export Selected Builds**.

### Прогресс не синхронизируется между устройствами

**Симптом:** на десктопе прогресс есть, на мобильном — нет (или наоборот).

**Причины:**
1. `UniSDK.player.get_data(null)` вместо `get_data(SAVE_KEYS)` — VK Storage требует явный список.
2. VK dev-режим (stage URL) — там Storage не работает. Используй prod URL.
3. Монетизация не подключена в VK Dev Console.
4. Сбой чтения облака принят за пустое сохранение: сверяйтесь с `get_data_ex()` и не пишите в облако, пока `ok == false`.
5. Игра не сохраняется при сворачивании: обработайте `UniSDK.game_paused` и вызовите `set_data_now()`.

### Покупка не проходит (в OK — вообще ни одной)

**Симптом:** `purchase()` возвращает `{ "error": ... }`, деньги не списываются.

**Причины (по тексту `error`):**
1. `This action cannot be performed in the background` — игра свёрнута: верни её на передний план перед показом окна покупки.
2. `Payment timeout or cancelled` — игрок закрыл окно или площадка не ответила за 120 с.
3. Любая причина вида `error_reason` от площадки — сервер не ответил на `get_item` или не подтвердил заказ. Проверь, что в настройках платежей приложения задан **отдельный URL для OK** (он отличается от VK-URL) и что сервер отвечает на оба запроса.
4. Модерация: пока игра не прошла её, платежи и реклама работают в тестовом режиме.

**Что делать:** показывай текст ошибки игроку и в лог — раньше SDK выдавал общее «Purchase failed», и настоящая причина терялась.

### Баннер не показывается

**Причины:**
1. Монетизация не подключена в VK Dev Console (для OK — в кабинете игры в Одноклассниках).
2. Площадка отдала «not supported» 3 раза подряд — формат погашен на сессию, проверь `UniSDK.ads.get_format_state()`.
3. `VKWebAppShowBannerAd` вызван до `VKWebAppInit` (проверь порядок скриптов в `index.html`).
4. VK Bridge версии младше 2.15.1 — параметры `orientation`, `height_type`, `layout_type`, `banner_align` там не поддерживаются.

### Rewarded-кнопка видна, но реклама не показывается

**Причина:** на десктопе VK `VKWebAppShowNativeAds` чаще всего возвращает ошибку, но заранее по платформе это не определить.

**Что делать:**

1. Награду не выдавайте и сообщите игроку, что показ не состоялся (`res.rewarded == false`).
2. Посмотрите причину: `res.reason` (`shown` / `not_filled` / `unsupported` / `timeout` / `error`) и `res.error`.
3. Отчёт по попыткам: `UniSDK.ads.log_telemetry()` в консоль, `dump_telemetry()` в файл, в JS — `GodotVKBridge.adReport()`.

### Игра «приближена» и обрезана в WebView

**Причина:** `viewport-fit=cover` в `<meta name="viewport">` или использование `100dvh`/`100dvw` в CSS.

**Решение:** в `vk_template.html` мета-тег уже без `viewport-fit`, а в `yandex_template.html` он пока стоит (`viewport-fit=cover`). Если сборка обрезана — убери `viewport-fit=cover` из `templates/yandex_template.html` и пересобери.

### Игра повёрнута/искажена в ландшафте

**Причина:** поворот `Camera2D` вместо корневого `Node2D` мира.

**Решение:** не крути `Camera2D`. Поворачивай `WorldRoot` (Node2D с уровнем) на `-90°` в ландшафте. Камера должна оставаться ровной.

---

## 25. Быстрая шпаргалка

```gdscript
# Старт
await UniSDK.ensure_initialized()
TranslationServer.set_locale(UniSDK.environment.get_lang())
UniSDK.game_ready()
UniSDK.gameplay_start()

# Реклама (проверяй capability перед показом)
if UniSDK.ads.can_show_rewarded():
    var r = await UniSDK.show_rewarded()
    if r.rewarded: give_reward()

if UniSDK.ads.can_show_interstitial():
    await UniSDK.show_interstitial()

# Баннер (capability check не нужен — просто вызови и посмотри факт показа)
var b = await UniSDK.ads.show_banner()
if not b.get("success", false):
    print("баннер не показан: ", b.get("reason", ""))

# Сохранение (ОБЯЗАТЕЛЬНО с явным списком ключей для VK)
await UniSDK.player.set_data({"coins": 100}, true)
var d = await UniSDK.player.get_data(["coins"])

# Лидерборд (только для авторизованных)
if UniSDK.leaderboards.can_set_score():
    await UniSDK.leaderboards.set_score("highscores", 5000)

# Покупка (VK, OK и Яндекс)
if UniSDK.payments.can_purchase():
    var p = await UniSDK.payments.purchase("coins_pack")
    # Товар выдаёт СЕРВЕР по платёжному уведомлению, а не клиент:
    # если ответ потерялся, деньги списаны, а выдача не состоялась.
    if p.has("error"):
        print("покупка не прошла: ", p.error)   # причина отказа от площадки
    else:
        await sync_grants_from_server()

# Отзыв (только на Яндексе)
if UniSDK.feedback.is_review_supported():
    var can = await UniSDK.feedback.can_review()
    if can.get("value", false):
        await UniSDK.feedback.request_review()
```

### Ключевые правила

1. **Всегда** устанавливай локаль после инициализации.
2. **Всегда** вызывай `game_ready()` после загрузки ассетов.
3. **Всегда** `gameplay_start()` / `gameplay_stop()` вокруг геймплея.
4. **Всегда** проверяй `result.rewarded` для rewarded-рекламы и сообщай игроку, если показ не состоялся.
5. **Всегда** потребляй consumable-покупки.
6. **Всегда** передавай явный список ключей в `get_data()` (VK Storage требует).
7. **Всегда** передавай полный набор ключей в `set_data()` (Yandex не мержит).
8. **Проверяй capability** перед показом UI с рекламой/покупками/отзывами.
9. **Никогда** не вызывай `set_score()` чаще 1 раза в секунду.
10. **Никогда** не проверяй `is_authorized()` при выборе хранилища.
11. **Никогда** не полагайся на порядок событий рекламы.
12. **Никогда** не крути `Camera2D` для ландшафта — крути корневой `Node2D` мира.
13. **Не скрывай** кнопку rewarded заранее ни на десктопе, ни в OK: `can_show_rewarded()` вернёт `false` только когда погашены оба формата (по 3 явных отказа).

---

## 26. Changelog

Формат — [Keep a Changelog](https://keepachangelog.com/ru/1.0.0/), версии — [SemVer](https://semver.org/lang/ru/).
Даты проставлены только у версий с тегами (1.3.x): теги 1.0.0 и 1.2.0 в репозитории не сохранились.

### [Unreleased]

### [1.5.0] - 2026-12-27

#### Added
- Единая таблица возможностей площадок `UniPlatformRegistry.CAPABILITIES` (+ `supports(platform, capability)`, `get_capabilities(platform)`, `leaderboard_limit(key)`); модули лидербордов, платежей, отзывов и ярлыков переведены на неё. `ok` — алиас `vk`; неизвестная платформа получает все `false`.
- `PlatformAdapter.last_error` / `get_last_error()` и `UniLeaderboards.last_error`: причина последней ошибки лидерборда (404, лимит, неверные опции, нет авторизации). Ошибки лидербордов логируются (`UniLogger.warn`) с текстом площадки вместо молчаливого `{}`.
- Mock: инъекция сбоев `set_forced_error(method, message)` / `clear_forced_errors()` для `leaderboard_entries`, `leaderboard_player_entry`, `leaderboard_score`, `banner_show`, `banner_status`, `purchase`.
- Mock: `get_leaderboard_entries()` проверяет лимиты опций, считает `rank`/`userRank` по очкам, поддерживает `quantityTop`/`quantityAround`/`includeUser`; `get_leaderboard_player_entry()` без записи возвращает ошибку `LEADERBOARD_PLAYER_NOT_PRESENT`.
- `UniPayments.last_error` + логирование ошибок кассы (`UniLogger.warn` с текстом площадки) для `init_payments`, `purchase`, `get_catalog`, `get_purchases`, `consume_purchase`; `adapter.last_error` заполняется и для платежей.
- `UniPayments.get_currency_icon_url(product, size = "medium")` — абсолютный URL иконки портальной валюты из `IProduct.getPriceCurrencyImage` (нормализует протокол-относительный `//...` в `https://...`, умеет запасные поля `currencyImageMedium/Small/Svg`).
- Mock: инъекция сбоев `get_catalog`, `get_purchases`, `consume_purchase` (через `get_catalog_result()` / `get_purchases_result()` и `consume_purchase()`).

#### Changed
- `UniLeaderboards`: опции `get_entries()` нормализуются в одном месте (`quantityTop` 1..20, `quantityAround` 1..10, сумма ≤ 20); адаптер больше не подрезает их повторно. Таймауты чтения лидербордов — 10–12 с из `LEADERBOARDS_LIMITS` вместо общего 60 с.
- `UniLeaderboards`: разделены `is_get_entries_supported()` / `is_set_score_supported()` (возможность платформы) и `can_get_entries()` / `can_set_score()` (с учётом требуемой авторизации).
- `ads.show_banner()` всегда возвращает нормализованный `{success, is_showing, reason}`; `reason` — строка (не `null`), при отказе не пустая, `success` учитывает подтверждение показа. `get_banner_status()` возвращает `{is_showing, reason}` с нормализованной причиной.
- JS-мост Яндекса `getCatalog` резолвит протокол-относительные URL (`//yastatic.net/...`, включая иконки валюты и `imageURI`) в абсолютные через `location.protocol` — игры получают готовые URL, пригодные для `HTTPRequest`/`TextureRect`.
- Mock-каталог отдаёт иконки валюты протокол-относительными (`//...`), как реальный SDK.

#### Fixed
- OK больше не получает полный лидерборд, каталог покупок, отзывы и ярлык на десктопе: проверки пошли через общую таблицу возможностей (`platform != "vk"` ошибочно считал `ok` поддерживаемым).
- `payments.is_purchases_list_supported()` и `payments.is_catalog_supported()` возвращают `false` для OK, как и для VK.
- VK: `set_leaderboard_score()` пишет причину в `last_error` при неудачной записи в player data.

### [1.4.0] - 2026-12-02

#### Fixed
- OK: реклама и покупки больше не отсекаются заранее — раньше `ads.is_banner_supported()`, `ads.is_interstitial_supported()` и `ads.is_rewarded_supported()` возвращали `false` для всей подплатформы OK, а покупки блокировались на десктопе, из-за чего игроки Одноклассников не приносили дохода.
- Покупки: убран запрет на десктопную веб-версию (JS-проверка `IS_DESKTOP` по ширине окна и `device.is_desktop()`) — `VKWebAppShowOrderBox` поддерживается на Android, iOS, Mobile Web и Web у VK и OK.
- Покупки: ответ `VKWebAppShowOrderBox` со `success: false` больше не считается успешной покупкой.
- VK/OK: `mobile_iphone_ok` определяется как телефон, а не планшет.
- Реклама: `check_timeout` по умолчанию 2.5 → 10 с, а таймаут проверки больше не отменяет interstitial. `VKWebAppCheckNativeAds` на холодном старте сам догружает материалы, и прежний лимит превращал первый показ сессии в «рекламы нет».
- Реклама: `show_banner()` возвращает `success: false` и причину, если площадка не подтвердила показ. Раньше отчёт всегда был успешным.
- Покупки: причина отказа площадки больше не теряется — `purchase()` возвращает `{ "error": ... }`, `purchase_failed` эмитит текст (а не общее «Purchase failed»).
- Покупки: добавлен `payments.can_get_purchases()`; для VK/OK `false` — списка покупок у площадки нет, выдача только по серверному уведомлению.
- VK/OK: `_isOK()` больше не зависит от одних launch params — резерв по `VKWebAppGetClientVersion` (`web-ok`, `mobile-web-ok`). Без этого OK считался ВКонтакте и игрок получал пустой/чужой `uniqueId`.
- VK/OK: `is_available_method()` больше не заглушка `true` — спрашивает `bridge.supports()` / `supportsAsync()`.
- VK/OK: `get_server_time()` учитывает `set_server_time_offset()` — раньше это были только часы устройства, которые игрок переводит.
- VK/OK: `init_payments({ "signed": true })` больше не притворяется, что подпись есть — пишет предупреждение в лог.
- Покупки: второе окно покупки поверх открытого больше не открывается — `purchase()` возвращает `{ "error": "Purchase already in progress" }`, добавлен `payments.is_purchase_in_flight()`.
- Реклама: кулдаун межстраничных хранится в хранилище платформы (`unisdk_ads_last_interstitial`) и переживает перезагрузку — раньше он жил только в памяти, и игра могла спамить interstitial, за что VK снимает с каталога.
- Сохранения: локальный бэкап привязан к `platform|app_id|uniqueId`, а не только к платформе — прогресс прошлого аккаунта в браузере больше не выдаётся следующему игроку; старые секции читаются как фолбэк.
- Сохранения: `UniAtomicIO.write_string()` больше не удаляет старый файл перед переименованием — версия уводится в `.bak`, и сбой посреди записи не стирает сейв.
- Реклама: в очередь событий рекламы попадают только «лишние» callback'и рекламных методов.
- Игрок: неудачная загрузка аватарки в вебе пишется в лог (частая причина — отсутствие CORS у CDN фото).
- Экспорт: отказывается удалять выходную папку, если она совпадает с проектом или содержит его; сравнение путей не зависит от регистра — на Windows и macOS `Z:/GAME` при проекте `Z:/Game` больше не проходит проверку.
- Экспорт: ручные настройки Web-пресета (`custom_template`, `include_filter`, `head_include`, PWA-иконки и т. п.) больше не затираются при каждом экспорте — SDK задаёт только свои ключи.
- Экспорт: версионируется payload — `index_<ts>.wasm`, `.pck` и audio-worklet, а `GODOT_CONFIG.executable`/`fileSizes` правятся согласованно. Раньше версия была только у `index.js`, и после обновления WebView мог отдать старые wasm/pck (белый экран).

### [1.3.2] - 2026-11-30

#### Fixed
- Пункт меню **UniSDK: Open Documentation** открывал github.com вместо документации — теперь открывает справочник в браузере.

### [1.3.1] - 2026-10-18

#### Fixed
- VK: `ads.is_ad_available("rewarded")` проверял interstitial — адаптер не переводил имя формата в `reward`, который понимает JS-мост.
- Экспорт: возвращён cache-busting `index.js?v=<timestamp>` (потерян в 1.3.0 при переработке export-плагина), из-за чего WebView отдавал старую сборку и патч Emscripten не применялся.
- Экспорт: cache-busting больше не считает ошибкой совпавший timestamp — `index.html` пишется после успешной замены, повторный экспорт в пределах секунды возвращает успех.

#### Changed
- `uni_sdk/ads/interstitial_timeout`, `rewarded_timeout`, `check_timeout`, `telemetry_events` и `telemetry_path` зарегистрированы в **Project Settings → UniSDK** — раньше работали как скрытые дефолты.
- Справочник вынесен в `addons/uni_sdk/DOCUMENTATION.md` и выверен по коду; README сокращён до обзора и установки.
- Значок перерисован под правила каталога: только имя и крупный слоган.

### [1.3.0] - 2026-10-18

#### Added
- Синхронизация сохранений через облако платформы: `player.get_data_ex()` / `set_data_ex()` / `set_data_now()` и те же методы в адаптерах; `set_data()` сохранил прежний контракт.
- `storageSet` отвечает после реальной отправки: `{ success, cloud_ok, changed, failed, deferred }`.
- Шаблоны VK и Яндекс шлют pause/resume по `visibilitychange` / `pagehide` / `freeze` — игра успевает сохраниться при сворачивании.
- Состояния форматов рекламы (`supported` / `unknown` / `disabled`), сигнал `format_disabled`, гашение формата после 3 явных отказов платформы.
- `ads.is_ad_available()` и поле `reason` в результате показа (`shown` / `not_filled` / `unsupported` / `timeout` / `error`).
- Диагностика рекламы: `ads.diagnose()`, `get_telemetry_report()`, `dump_telemetry()`; в VK-мосте — `checkNativeAds`, `supportsNativeAds`, `adReport`.
- `.uid`-файлы скриптов и `.gitattributes` (LF).

#### Fixed
- `storageGet` читает облако первым и повторяет запрос; локальный кэш — только фолбэк со статусом `cloud_ok: false` (убрана гонка 800 мс, из-за которой старый кэш затирал свежий облачный прогресс).
- Реклама: награда за rewarded не теряется на длинном ролике; лимиты ожидания упорядочены — 55 / 30 / 2.5 с снаружи против 45 / 20 с в JS-мосте.
- VK: мобильное приложение больше не определяется как десктоп — device и environment считаются по launch params.

#### Changed
- Вместо отключения облака насовсем при сбоях — пауза 60 с и повтор.
- Убран предварительный запрет нативной рекламы на десктопе VK (откат поведения 1.2.0).
- При показе рекламы отдаются оба события: `rewarded` + `close`.

### [1.2.0]

#### Added
- Platform capability методы во всех модулях: `can_show_rewarded`, `can_show_banner`, `can_purchase`, `can_get_catalog`, `can_set_score`, `can_get_entries`, `is_full_leaderboard_available`, `is_review_supported`, `is_shortcut_supported`, `can_open_auth_dialog`; алиасы `is_*_supported()`.
- Патч Emscripten browser checks в `index.js` при экспорте (обход ложной Safari 15.2.0) и cache-busting `?v=<timestamp>` для `index.js`.
- Автоматическая позиция баннера VK: снизу в портрете, справа в ландшафте (VK Bridge 2.15.1+).
- Проверка платформы для interstitial / rewarded / purchase / shortcut на десктопе VK.
- Явный список `SAVE_KEYS` в `get_data()` для синхронизации VK Storage между устройствами.
- `delete_save()` в VK Storage через перезапись значениями по умолчанию.

#### Fixed
- Утечка диалога конфигурации платформ.
- Diff-логика для строковых значений; falsy-баг в `storageGetItem`.
- `VKWebAppShowNativeAds` не вызывается на десктопе; `VKWebAppShowOrderBox` различает успех и ошибку.
- Зависший `VKWebAppCheckNativeAds` больше не приводит к показу рекламы.
- Callback `dispatch_exit` сохраняется от GC.
- При смене пользователя VK локальный кэш очищается.
- `_ensure_initialized` в `player.gd` не переинициализирует каждый раз.
- `platform_detected` эмитится через `call_deferred`.
- `VKWebAppStorageGet` с пустым массивом не вызывает VK; параллельные `VKWebAppStorageSet` сериализованы; счётчик rate limit растёт на каждой попытке.
- Hard timeout интерстишела не возвращает `success: true`; таймаут HTTPRequest для аватарок.

#### Changed
- Обновлён VK Bridge до 2.15.1.
- Убран `viewport-fit=cover` из VK-шаблона (в Яндекс-шаблоне остаётся — см. §24); убраны `dvh`/`dvw`.
- Единый логгер `UniLogger`, атомарная запись JSON через `UniAtomicIO`, `print_rich` убран из продового кода.
- Удалены дублирующие `vk_bridge.js` / `yandex_bridge.js`.

### [1.0.0]

- Первый публичный релиз.

## 27. Как помочь проекту

Всё по желанию, ничего не блокирует:

- **⭐ Звезда в репозитории** — [github.com/SergeLeon/unisdk-godot-yandex-vk](https://github.com/SergeLeon/unisdk-godot-yandex-vk). Помогает другим разработчикам Godot находить UniSDK через поиск.
- **🐞 Баг или идея** — [issues](https://github.com/SergeLeon/unisdk-godot-yandex-vk/issues). Приложите версию UniSDK, версию Godot, платформу и вывод консоли редактора — с этим ответ приходит быстрее.
- **✍️ Отзыв в каталоге** — [Godot Asset Store](https://store.godotengine.org/asset/sergeleon/unisdk/). Оценка после установки влияет на то, увидят ли аддон другие.

Что упрощает разбор проблем: `UniSDK.diagnose()`, строки `[UniSDK]` в консоли редактора, `user://unisdk_mock_data.json` при работе в mock-режиме, `user://unisdk_player_backup.json` для сохранений. Подробности — §23 «Известные ограничения» и §24 «Troubleshooting».

[Unreleased]: https://github.com/SergeLeon/unisdk-godot-yandex-vk/compare/v1.3.1...HEAD
[1.3.1]: https://github.com/SergeLeon/unisdk-godot-yandex-vk/releases/tag/v1.3.1
[1.3.0]: https://github.com/SergeLeon/unisdk-godot-yandex-vk/releases/tag/v1.3.0
[1.2.0]: https://github.com/SergeLeon/unisdk-godot-yandex-vk/releases
[1.0.0]: https://github.com/SergeLeon/unisdk-godot-yandex-vk/releases
