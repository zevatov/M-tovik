# M-tovik — дорожная карта v1.0.1

> ✅ **АКТУАЛЬНОЕ СОСТОЯНИЕ НА 2026-12-02 (v1.0.1 / build 1):**
> Релиз **1.0.1** ([`project.yml`](../project.yml)) — финализация UX, стилизации и DMG-упаковки по стандарту ReTypeR:
> реализовано свободное изменение размера Glass HUD, ручной выбор моделей трекпадов (`Air 13"`, `Air 15"`, `Pro 14"`, `Pro 16"`, `Magic Trackpad`),
> проброс физических кликов и перетаскивания окон в полосе мыши (`.leftMouseDragged`), закрытие только HUD по `×`,
> выбор способа запуска (4 угла или тап 4 пальцами), отключение букв на клавишах HUD, приватная статистика символов/слов (`StatisticsManager`),
> адаптивная иконка строки меню в стиле `SingAR`/`ReTypeR`, зелёный логотип приложения на стоковом системном фоне и брендированный Universal DMG (`M-tovik.dmg`).
> Юнит-тесты: **44/44 passed** (`xcodebuild test`).
> Создано подробное [`docs/SETTINGS_GUIDE.md`](SETTINGS_GUIDE.md).

---

## Текущее состояние компонентов (v1.0.1)

| Компонент | Статус | Доказательство |
|---|---|---|
| Multitouch 120 Гц & Устройства | ✅ готово (v1.0.1) | [`MultitouchBridge.swift`](../Sources/TouchCore/MultitouchBridge.swift), [`TrackpadDevice.swift`](../Sources/TouchCore/TrackpadDevice.swift): перебор `MTDeviceCreateList()`, IORegistry мм + пресеты моделей |
| Жесты запуска и Split-Zone | ✅ готово (v1.0.1) | [`CornerActivationFSM.swift`](../Sources/GestureEngine/CornerActivationFSM.swift), [`SplitZoneRouter.swift`](../Sources/GestureEngine/SplitZoneRouter.swift): 4 угла + 4-пальцевый тап, полоса мыши + 2-пальцевый скролл/ПКМ |
| Подавление курсора и перетаскивание | ✅ готово (v1.0.1) | [`GuardedEventTap.swift`](../Sources/InputSuppression/GuardedEventTap.swift), [`SyntheticPointerInjector.swift`](../Sources/InputSuppression/SyntheticPointerInjector.swift): изоляция клавиатурной зоны и `.leftMouseDragged` в полосе мыши |
| Декодеры ввода (Tap + CoreML/DTW) | ✅ готово (v1.0.1) | [`BayesianTapDecoder.swift`](../Sources/TextEngine/BayesianTapDecoder.swift), [`CoreMLSwipeDecoder.swift`](../Sources/TextEngine/CoreMLSwipeDecoder.swift), [`DtwSwipeDecoder.swift`](../Sources/TextEngine/DtwSwipeDecoder.swift), [`UnicodeInjector.swift`](../Sources/TextEngine/UnicodeInjector.swift) |
| Словари и биграммы EN/RU | ✅ 57.8k RU / 46.7k EN | `Resources/Dictionaries/frequency_ru.txt`, `frequency_en.txt`, `bigram_ru.bin`, `bigram_en.bin` (из `ReTypeR`) |
| Изменяемый 1:1 Glass HUD | ✅ готово (v1.0.1) | [`HUDPanelController.swift`](../Sources/OverlayHUD/HUDPanelController.swift), [`KeyboardCanvasView.swift`](../Sources/OverlayHUD/KeyboardCanvasView.swift): системный акцент `Color.accentColor`, ресайз за угол, скрытие букв |
| Нативный интерфейс и статистика | ✅ готово (v1.0.1) | [`MenuBarView.swift`](../Sources/App/MenuBarView.swift), [`SettingsView.swift`](../Sources/Views/SettingsView.swift), [`StatisticsManager.swift`](../Sources/Services/StatisticsManager.swift) |
| Юнит-тесты | ✅ 44/44 passed | Все модули `Tests/MTovikTests/` (FSM, SplitZone, Tap/Swipe/CoreML, Layout, TrackpadSizer, EventTap, PointerAccumulator, Unicode) |
| Сборка и упаковка DMG | ✅ готово (v1.0.1) | Universal `M-tovik.dmg` (`arm64 + x86_64`), `dmgbuild` (`dmg_settings.py`), фон 2× Retina, иконка `icon.icns`, Team ID `3ZMM724J2P` |
| Документация | ✅ синхронизирована | [`README.md`](../README.md), [`CHANGELOG.md`](../CHANGELOG.md), [`NOTICE.md`](../NOTICE.md), [`docs/SETTINGS_GUIDE.md`](SETTINGS_GUIDE.md), [`SECURITY.md`](../SECURITY.md) |

---

## 🗺️ Дорожная карта и Экосистема (The Native macOS Suite)

### 🍏 Концепция экосистемы
M-tovik развивается в рамках серии нативных, бесплатных, приватных и сверхбыстрых утилит для macOS от Stanislav Zevatov:
- **[SingAR](https://github.com/zevatov/SingAR)** — нативный голосовой ввод, ассистент диктовки и vibe-кодинга для macOS (локальный Whisper + Metal, буфер обмена).
- **[ReTypeR](https://github.com/zevatov/ReTypeR)** — мгновенная умная автоконвертация раскладки клавиатуры без сети и задержек.
- **[M-tovik](https://github.com/zevatov/M-tovik)** — бесшумная сенсорная клавиатура и Split-Zone мышь на трекпаде MacBook.

### 🎯 Следующие этапы развития
- [ ] **Пользовательские профили раскладок:** поддержка кастомных слоёв (символы для кода, цифровой блок NumPad).
- [ ] **Автоматическое обучение смещения пальцев (`HandOffsetCalibrator`):** сохранение индивидуальной калибровки центров клавиш локально между сессиями.
- [ ] **Нотаризация и Homebrew Cask:** добавление `brew install --cask m-tovik` после публикации релиза на GitHub.
