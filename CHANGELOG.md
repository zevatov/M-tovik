# Changelog

Все заметные изменения проекта M-tovik документируются в этом файле.

Формат основан на [Keep a Changelog](https://keepachangelog.com/ru/1.1.0/).

## [Unreleased]

## [1.0.1] — 2026-12-02

### Added
- **Изменение размера HUD (`HUDPanelController`)**: добавлена интерактивная угловая ручка `HUDResizeGripView` в правом нижнем углу клавиатуры с сохранением пользовательского размера в `AppPreferences` и кнопкой возврата к масштабу `1:1`.
- **Выбор модели трекпада (`TrackpadModelPreset`)**: ручной выбор размеров трекпада (`Авто`, `MacBook Air 13"`, `MacBook Air 15"`, `MacBook Pro 14"`, `MacBook Pro 16"`, `Apple Magic Trackpad`) без зависимости от автоопределения.
- **Настройка способа запуска (`LaunchTriggerMode`, `ActivationCorner`)**: выпадающий список выбора угла (все 4 угла трекпада) либо переключения касанием **4 пальцами**.
- **Скрытие букв на HUD и статистика ввода (`StatisticsManager`)**: тумблер отображения символов клавиш и приватный подсчёт введённых символов, слов и нажатий (без записи текста) вместо блока «Безопасность и приватность».
- **Брендированная упаковка DMG и визуальные ассеты**: скрипт `scripts/generate_dmg_assets.swift`, `dmg_settings.py`, `scripts/set_dmg_icon.swift`, зелёная иконка `AppIcon.appiconset`, `assets/hero_banner.png`, `assets/real_dmg_window.png`, `assets/menubar_popover.png`, `assets/settings_preview.png`, `assets/hud_preview.png`, [`CHANGELOG.md`](CHANGELOG.md), [`NOTICE.md`](NOTICE.md) и [`docs/ROADMAP.md`](docs/ROADMAP.md).

### Changed
- **Клики и перетаскивание в полосе мыши (`GuardedEventTap`, `SyntheticPointerInjector`, `AppCoordinator`)**: физические нажатия `leftMouseDown`/`leftMouseUp` и `rightMouseDown` корректно пробрасываются в зоне мыши с генерацией `.leftMouseDragged` и защитой от повторного tap-клика — работают перемещение и ресайз окон.
- **Кнопка `×` в HUD**: закрывает и скрывает только экранную клавиатуру (`closeHUDOnly`), оставляя `M-tovik` активным в строке меню.
- **Визуальный стиль в духе `SingAR` / `ReTypeR`**: адаптивная прозрачная иконка строки меню без подложки, зелёный акцент строго на логотипе и `.app`-иконке, стоковый базовый фон интерфейса с системным `Color.accentColor` (в том числе для полосы мыши на HUD), чистые выпадающие списки, слайдеры без точечных делений и упрощённый тумблер `Taptic Engine`.
- В меню верхней панели убрана кнопка «Сброс» (заменена на переключение клавиатуры), убран вывод габаритов трекпада в мм, добавлены настройка области мыши (`35%` по умолчанию) и регулировка силы свайп-режима (`20–100%`).
- Набор юнит-тестов расширен до **44 тестов** (`CornerActivationFSMTests`, `TrackpadPhysicalSizerTests`).

## [1.0.0] — 2026-11-29

### Added
- Базовая архитектура M-tovik (Фазы 0–4): 120 Гц `MultitouchBridge`, угловой конечный автомат `CornerActivationFSM`, изоляция курсора `GuardedEventTap` + `CGAssociateMouseAndMouseCursorPosition`, Split-Zone роутинг мыши/скролла, `UnicodeInjector`, 2D-байесовский Tap-декодер (`BayesianTapDecoder`) по словарям 104k слов (`EN`/`RU`), DTW и CoreML BiGRU-CTC свайп-декодеры (`SwipeCTC_EN`/`RU`), 1:1 Glass HUD, `MTActuator` Whisper ID 1 и 42 unit-теста.
