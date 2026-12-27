# Changelog

Все заметные изменения проекта M-tovik документируются в этом файле.

Формат основан на [Keep a Changelog](https://keepachangelog.com/ru/1.1.0/).

## [Unreleased]

## [1.1.0] — 2026-12-27

### Added
- **Поддержка новой модели разрешений macOS 27.3 (`PermissionsManager`)**: на macOS 27.3+ проверка и запрос `AXIsProcessTrustedWithOptions` передают `kAXTrustedCheckOptionTargetBundleIdentifier = kAXTrustedCheckTargetAllApplications` (динамически загружаются из `HIServices` для совместимости сборки на macOS 15–27.3), исключая ложный статус «Готово» при выдаче доступа только отдельным приложениям.
- **Адаптивные названия и подсказки прав под версию macOS (`OnboardingView`, `SettingsView`, `MenuBarView`, `WindowManager`, `AppCoordinator`)**: на macOS 27.3+ интерфейс направляет в раздел **«Обход защиты системы и приложений»** (*Управление Mac и всеми приложениями*), сохраняя прежнее название **«Универсальный доступ»** на macOS 15–27.2.
- **Новые юнит-тесты (68/68 passed)**: проверки адаптации прав/URL под macOS 27.3+, формирования опций `AXIsProcessTrustedWithOptions`, остановки `CGEventTap` при переходе в `IDLE` и сохранения видимости/неактивируемости HUD-панелей (`hidesOnDeactivate == false`).

### Changed
- **Выделенный поток для `CGEventTap` и полная остановка в `IDLE` (`GuardedEventTap`, `AppCoordinator`)**: `CGEventTap` перенесён с `Main Thread` на выделенный `.userInteractive`-поток с собственным `CFRunLoop` и асинхронной обработкой кликов полосы мыши, а также подавляет Force Touch / QuickLook / жесты трекпада — исключая таймауты и пропуск кликов/движения курсора в зоне клавиатуры. При выходе в `IDLE` tap полностью останавливается, не удерживая системный индикатор активности macOS 27.3.
- **Прозрачная строка меню Liquid Glass и возврат фокуса (`AppDelegate`, `MenuBarView`, `HUDPanelController`, `WindowManager`)**: контраст иконки статус-бара вычисляется напрямую через `NSAppearance.currentDrawing()` внутри рендера `NSImage` с кэшированием состояния (0% CPU в простое); включение режима клавиатуры из поповера строки меню закрывает поповер и кооперативно возвращает фокус в предыдущее окно (`NSApp.yieldActivation(to:)` + `activate()`), а плавающие HUD-панели и тосты настроены с `hidesOnDeactivate = false`, чтобы не скрываться при возврате фокуса.
- **Современные URL Системных настроек и API активации (`PermissionsManager`, `AppDelegate`, `WindowManager`)**: переход на `com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility` / `?Privacy_ListenEvent` (с fallback на legacy URL) и замена устаревающего `NSApp.activate(ignoringOtherApps: true)` на `NSApp.activate()`.
- **Документация (`README.md`, `SECURITY.md`, `docs/SETTINGS_GUIDE.md`, `docs/manual-testing-checklist.md`)**: обновлены поддерживаемые версии (**macOS 15.0 – 27.3+**), инструкции по правам macOS 27.3 и актуальный порядок первого запуска через *Конфиденциальность и безопасность → Всё равно открыть*.

### Fixed
- **Безопасность CoreFoundation (`PermissionsManager`)**: исправлен лишний `takeRetainedValue()` на глобальной константе `kAXTrustedCheckOptionPrompt` → `takeUnretainedValue()`.

## [1.0.3] — 2026-12-04

### Fixed
- **Безопасность памяти CoreFoundation (`MultitouchBridge`, `MTActuatorEngine`)**: заменён небезопасный мост `CFArray as NSArray` + `Unmanaged<AnyObject>` на прямой `CFArrayGetCount`/`CFArrayGetValueAtIndex` и типизированный `Unmanaged<CFTypeRef>`, устраняя риск `EXC_BAD_ACCESS` в `objc_release` (`AutoreleasePoolPage`).
- **Автовосстановление после сна и смены сессии (`AppCoordinator`, `MultitouchBridge`, `MTActuatorEngine`)**: добавлен перезапуск `MultitouchBridge` по `NSWorkspace.didWakeNotification` / `sessionDidBecomeActiveNotification` с дебаунсом и одноразовое переоткрытие `MTActuator` при протухшем хендле после сна.
- **Синтетический ввод (`UnicodeInjector`)**: `CGEventSource` переведён с `.hidSystemState` на `.privateState`, чтобы физически зажатые модификаторы не искажали ввод Unicode и Backspace.
- **Проверка орфографии (`LanguageScorer`)**: исключена передача сырых ALL-CAPS токенов в `NSSpellChecker`, который ошибочно принимал произвольный капс за валидные акронимы.
- **Утечки и энергопотребление (`AppDelegate`, `AppCoordinator`, `HUDPanelController`, `WindowManager`, `AppLogger`)**:
  - удалён 1-секундный `statusTimer` — иконка строки меню обновляется событийно (смена темы, пробуждение, права, режим);
  - добавлен `FrameDispatchGate` и diff-проверки `@Published` в `AppCoordinator`, исключающие холостые 120 Гц перерисовки HUD в режиме IDLE и дросселирующие чисто визуальные обновления до 60 Гц;
  - закрыты утечки `NotificationCenter` observers в `AppCoordinator`, `HUDPanelController` и `WindowManager`;
  - предкомпилированы регулярные выражения (`static let`) в `AppLogger.sanitize`, тосты позиционируются на экране курсора.

## [1.0.2] — 2026-12-03

### Added
- **Автозапуск при входе (`LaunchAtLoginManager`)**: интеграция с `SMAppService.mainApp`, синхронизацией `syncFromSystem()` и откатом тумблера при ошибке в Настройках.
- **Проверка обновлений (`UpdateChecker`)**: тихая проверка `releases/latest` на GitHub при открытии Настроек, бейдж `Доступна <версия>` и ссылка на Telegram в шапке.
- **Приватный диагностический логгер (`AppLogger`)**: запись структурных событий жизненного цикла в `~/Library/Application Support/M-tovik/mtovik.log` (права `0600`, ротация 1 МБ, TTL 7 дней, без пользовательского текста) + кнопки «Лог» и «Папка данных» в Настройках.
- **Информационные тосты (`InfoToast`, `WindowManager.showInfoToast`)**: non-activating уведомления о запуске, отзыве/восстановлении Accessibility, `5× Esc` kill-switch, сбоях `MultitouchBridge`/`CGEventTap` и активном Secure Input.
- **Обнаружение Secure Input (`IsSecureEventInputEnabled`)**: предупреждение в заголовке HUD и тосте при фокусе в полях паролей или Terminal Secure Keyboard Entry.
- **Нативные тесты и релизная гигиена**: протокольные швы (`AccessibilityTrustProbing`, `EventTapControlling`, `PointerInjecting`, `LaunchAtLoginServicing`), 18 новых юнит-тестов (**62/62 passed**), [`docs/manual-testing-checklist.md`](docs/manual-testing-checklist.md), а также `--dry-run`, `--require-tag` и secret scan в CI.

### Changed
- **Жизненный цикл `AppDelegate` и `OnboardingView`**: страховка позиции иконки статус-бара, `applicationShouldHandleReopen`, `applicationShouldTerminateAfterLastWindowClosed`, скрытие пустых стартовых окон, подтверждение выхода (`confirmExit`) и флаг `hasCompletedOnboarding`.
- Единый источник версии [`AppVersion.swift`](Sources/App/AppVersion.swift), синхронизированный с `project.yml`.

### Removed
- Удалён `docs/ROADMAP.md` и ссылки на дорожную карту.

## [1.0.1] — 2026-12-02

### Added
- **Изменение размера HUD (`HUDPanelController`)**: добавлена интерактивная угловая ручка `HUDResizeGripView` в правом нижнем углу клавиатуры с сохранением пользовательского размера в `AppPreferences` и кнопкой возврата к масштабу `1:1`.
- **Выбор модели трекпада (`TrackpadModelPreset`)**: ручной выбор размеров трекпада (`Авто`, `MacBook Air 13"`, `MacBook Air 15"`, `MacBook Pro 14"`, `MacBook Pro 16"`, `Apple Magic Trackpad`) без зависимости от автоопределения.
- **Настройка способа запуска (`LaunchTriggerMode`, `ActivationCorner`)**: выпадающий список выбора угла (все 4 угла трекпада) либо переключения касанием **4 пальцами**.
- **Скрытие букв на HUD и статистика ввода (`StatisticsManager`)**: тумблер отображения символов клавиш и приватный подсчёт введённых символов, слов и нажатий (без записи текста) вместо блока «Безопасность и приватность».
- **Брендированная упаковка DMG и визуальные ассеты**: скрипт `scripts/generate_dmg_assets.swift`, `dmg_settings.py`, `scripts/set_dmg_icon.swift`, зелёная иконка `AppIcon.appiconset`, `assets/hero_banner.png`, `assets/real_dmg_window.png`, `assets/menubar_popover.png`, `assets/settings_preview.png`, `assets/hud_preview.png`, [`CHANGELOG.md`](CHANGELOG.md) и [`NOTICE.md`](NOTICE.md).

### Changed
- **Клики и перетаскивание в полосе мыши (`GuardedEventTap`, `SyntheticPointerInjector`, `AppCoordinator`)**: физические нажатия `leftMouseDown`/`leftMouseUp` и `rightMouseDown` корректно пробрасываются в зоне мыши с генерацией `.leftMouseDragged` и защитой от повторного tap-клика — работают перемещение и ресайз окон.
- **Кнопка `×` в HUD**: закрывает и скрывает только экранную клавиатуру (`closeHUDOnly`), оставляя `M-tovik` активным в строке меню.
- **Визуальный стиль в духе `SingAR` / `ReTypeR`**: адаптивная прозрачная иконка строки меню без подложки, зелёный акцент строго на логотипе и `.app`-иконке, стоковый базовый фон интерфейса с системным `Color.accentColor` (в том числе для полосы мыши на HUD), чистые выпадающие списки, слайдеры без точечных делений и упрощённый тумблер `Taptic Engine`.
- В меню верхней панели убрана кнопка «Сброс» (заменена на переключение клавиатуры), убран вывод габаритов трекпада в мм, добавлены настройка области мыши (`35%` по умолчанию) и регулировка силы свайп-режима (`20–100%`).
- Набор юнит-тестов расширен до **44 тестов** (`CornerActivationFSMTests`, `TrackpadPhysicalSizerTests`).

## [1.0.0] — 2026-11-29

### Added
- Базовая архитектура M-tovik (Фазы 0–4): 120 Гц `MultitouchBridge`, угловой конечный автомат `CornerActivationFSM`, изоляция курсора `GuardedEventTap` + `CGAssociateMouseAndMouseCursorPosition`, Split-Zone роутинг мыши/скролла, `UnicodeInjector`, 2D-байесовский Tap-декодер (`BayesianTapDecoder`) по словарям 104k слов (`EN`/`RU`), DTW и CoreML BiGRU-CTC свайп-декодеры (`SwipeCTC_EN`/`RU`), 1:1 Glass HUD, `MTActuator` Whisper ID 1 и 42 unit-теста.
