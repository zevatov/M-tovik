<div align="center">

# 🖐️ M-tovik

**Нативная утилита для macOS, превращающая трекпад MacBook или Magic Trackpad в бесшумную виртуальную клавиатуру QWERTY / ЙЦУКЕН и Split-Zone мышь**

[![macOS 15–27.3](https://img.shields.io/badge/macOS-15.0%E2%80%9327.3-black?style=for-the-badge&logo=apple&logoColor=white)](https://apple.com/macos)
[![Swift 5.9](https://img.shields.io/badge/Swift-5.9-F05138?style=for-the-badge&logo=swift&logoColor=white)](https://swift.org)
[![Tests Passing](https://img.shields.io/badge/Tests-68%2F68%20Passed-34C759?style=for-the-badge&logo=xcode&logoColor=white)](Tests/)
[![License MIT](https://img.shields.io/badge/License-MIT-007AFF?style=for-the-badge)](LICENSE)
[![Data CC-BY-SA-4.0](https://img.shields.io/badge/Dictionaries-CC--BY--SA--4.0-2563EB?style=for-the-badge)](Resources/Dictionaries/FREQUENCY_DATA_LICENSE.md)
[![Release](https://img.shields.io/badge/Release-v1.1.0-22C55E?style=for-the-badge&logo=apple)](https://github.com/zevatov/M-tovik/releases)

<br/>

<img src="assets/hero_banner.png" alt="M-tovik Hero Banner" width="850" />

<br/>

[ Скачать M-tovik.dmg ](https://github.com/zevatov/M-tovik/releases/latest) • [ Возможности ](#возможности-v110) • [ Настройки ](docs/SETTINGS_GUIDE.md) • [ Сборка ](#сборка-из-исходников)

</div>

---

**M-tovik** (*MacBook Touchpad Virtual Keyboard*) — нативное open-source приложение строки меню для macOS, позволяющее набирать текст на английском и русском языках прямо по стеклянному трекпаду **без единого касания физической клавиатуры** и без щелчков клавиш. Вся обработка 120 Гц мультитач-кадров, словарей и нейросетей работает полностью локально на устройстве.

---

## 📸 Интерфейс приложения

<div align="center">
  <table border="0">
    <tr>
      <td align="center" width="40%" valign="top">
        <b>Строка меню (Быстрое управление)</b><br/><br/>
        <img src="assets/menubar_popover.png" alt="M-tovik Menu Bar" width="300" />
      </td>
      <td align="center" width="60%" valign="top">
        <b>Окно настроек (Параметры и статистика)</b><br/><br/>
        <img src="assets/settings_preview.png" alt="M-tovik Settings" width="440" />
      </td>
    </tr>
  </table>
  <br/>
  <b>Неактивируемый Glass HUD в масштабе трекпада (1:1)</b><br/><br/>
  <img src="assets/hud_preview.png" alt="M-tovik Glass HUD" width="680" />
</div>

Подробное руководство по каждому параметру доступно в документе:  
👉 **[Руководство по настройкам M-tovik](docs/SETTINGS_GUIDE.md)**

---

## Возможности v1.1.0

### Клавиатура на трекпаде и Split-Zone мышь

- **Вход и выход без физической клавиатуры**: выберите удобный способ запуска — дугу по часовой стрелке в любом из 4 углов трекпада (`BottomRight` по умолчанию) или быстрый **тап 4 пальцами**, с автоматическим откатом случайного микросдвига курсора при входе.
- **Физический 1:1 и изменяемый Glass HUD**: окно клавиатуры автоматически считывает физические миллиметры активного трекпада (`Air 13"`, `Air 15"`, `Pro 14"`, `Pro 16"`, `Magic Trackpad` или `Авто`), поддерживает ручное изменение размера за правый нижний угол и скрытие букв на клавишах.
- **Наведение и 2D-байесовская коррекция (EN + RU)**: в режиме `Aim-and-Lift` палец подсвечивает клавишу при скольжении и печатает при отрыве, а по нажатию `Space` промахи по соседним клавишам исправляются по словарям (~57.8k RU / ~46.7k EN слов из [ReTypeR](https://github.com/zevatov/ReTypeR)) с QuickType-подсказками.
- **Полноценная Split-Zone мышь**: верхняя полоса (настраивается от `15%` до `42%`, по умолчанию `35%`, в системном акцентном цвете macOS) управляет курсором, кликами, **зажатым перетаскиванием и ресайзом окон** (`leftMouseDragged`), а 2 пальца в любом месте трекпада скроллят и делают ПКМ.
- **Прямой Unicode-ввод и изоляция курсора**: в режиме клавиатуры физический курсор отвязывается через `CGAssociateMouseAndMouseCursorPosition(false)` + `.cghidEventTap` (который полностью останавливается при выходе в `IDLE`), а символы вставляются напрямую через `CGEventKeyboardSetUnicodeString` без использования буфера обмена и переключения системной раскладки.
- **Поддержка macOS 27.3 и Liquid Glass**: проверка полного доступа ко всем приложениям (`kAXTrustedCheckTargetAllApplications`) в новом разделе **«Обход защиты системы и приложений»**, отключение `CGEventTap` в простое (чтобы не держать системный индикатор контроля в `IDLE`) и адаптивный контраст иконки на прозрачной строке меню.
- **Taptic Engine и экспериментальные режимы (Beta)**: простой тумблер тихого тактильного отклика (`MTActuator` Whisper ID 1 / `0 dB`), опциональный **свайп-ввод словами** (**CoreML BiGRU-CTC** + Prefix Trie / DTW) с регулировкой силы от `20%` до `100%` и **Force Touch Shift**.
- **Приватная статистика ввода**: счётчики введённых символов, слов и нажатий в настройках — без сохранения текста, логов и сетевых запросов.

---

## Управление без клавиатуры

| Жест / Действие | Результат |
|---|---|
| Дуга по часовой стрелке в выбранном углу (или тап 4 пальцами) | Вход в режим клавиатуры и появление Glass HUD |
| Движение и отрыв пальца в нижней зоне | Подсветка клавиши под пальцем (`Aim-and-Lift`) и ввод символа |
| Верхняя полоса (`35%` по умолчанию) | Движение курсора, тап-клик, физический клик и перетаскивание/ресайз окон |
| 2 пальца на трекпаде | Плавный скролл и правый клик (`2`-пальцевый тап) |
| Обратная дуга против часовой стрелки в том же углу / кнопка `×` на HUD | Скрытие клавиатуры и возврат к обычному трекпаду (`M-tovik` остаётся в меню) |
| **`Esc × 5`** (за 2 секунды) | Аварийный аппаратный сброс захвата курсора в `IDLE` |

---

## Требования

- macOS **15.0 – 27.3+** (Sequoia / Tahoe / macOS 27)
- Разрешение управления вводом (для заморозки курсора в зоне клавиатуры и прямой вставки Unicode-событий):
  - на **macOS 27.3+**: *Системные настройки → Конфиденциальность и безопасность → **Обход защиты системы и приложений*** → включить **«Управление Mac и всеми приложениями»** (*System & App Protection Override*);
  - на **macOS 15–27.2**: *Системные настройки → Конфиденциальность и безопасность → **Универсальный доступ*** (*Accessibility*).

---

## Установка

<div align="center">
  <img src="assets/real_dmg_window.png" alt="M-tovik DMG Drag & Drop" width="700" />
</div>

1. Скачайте **[`M-tovik.dmg`](https://github.com/zevatov/M-tovik/releases/latest)** из раздела [Releases](https://github.com/zevatov/M-tovik/releases).
2. Перетащите **M-tovik** в папку **Applications**.
3. Запустите приложение из **Applications**. При первом запуске:
   - Приложение подписано сертификатом Apple Development (Team ID `3ZMM724J2P`, Hardened Runtime) и **не нотаризовано** — если Gatekeeper заблокирует первый запуск, откройте *Системные настройки → Конфиденциальность и безопасность* и нажмите **«Всё равно открыть»**; выданные разрешения сохраняются между обновлениями благодаря стабильному Team ID.
   - Предоставьте разрешение в окне онбординга: на **macOS 27.3+** разрешите **«Обход защиты системы и приложений»** с опцией **«Управление Mac и всеми приложениями»** (на macOS 15–27.2 — **«Универсальный доступ»**).

---

## Экосистема нативных утилит для macOS
M-tovik развивается как часть серии локальных, быстрых и бесплатных инструментов в нативном стиле Apple от [Stanislav Zevatov](https://github.com/zevatov):
- 🎙️ **[SingAR](https://github.com/zevatov/SingAR)** — нативный голосовой ввод, ассистент диктовки и vibe-кодинга для macOS (локальный Whisper + Metal, буфер обмена).
- ⌨️ **[ReTypeR](https://github.com/zevatov/ReTypeR)** — мгновенная умная автоконвертация раскладки клавиатуры без сети и задержек.
- 🖐️ **[M-tovik](https://github.com/zevatov/M-tovik)** — бесшумная сенсорная клавиатура и Split-Zone мышь на трекпаде MacBook без единого нажатия физических клавиш.

---

## Приватность

M-tovik работает **локально на устройстве**:
- **Ноль телеметрии и облачного ввода**: вся обработка 120 Гц касаний, словарей и CoreML-моделей выполняется офлайн; единственная сетевая операция — тихая проверка нового релиза GitHub при открытии настроек ([`UpdateChecker.swift`](Sources/Services/UpdateChecker.swift)).
- **Нулевое логирование ввода**: набираемые символы и слова никогда не сохраняются в файлы, `UserDefaults` или системные логи; [`StatisticsManager`](Sources/Services/StatisticsManager.swift) хранит исключительно целочисленные счётчики, а [`AppLogger`](Sources/Services/AppLogger.swift) записывает только диагностические события жизненного цикла (`0600`, ротация 1 МБ, TTL 7 дней).
- **Без буфера обмена**: вставка символов идёт напрямую через `CGEventKeyboardSetUnicodeString`.

Полная модель угроз и границы доверия — [`SECURITY.md`](SECURITY.md).

---

## Сборка из исходников

Проект использует [XcodeGen](https://github.com/yonaskolb/XcodeGen) и [dmgbuild](https://dmgbuild.readthedocs.io/):

```bash
xcodegen generate          # генерация M-tovik.xcodeproj из project.yml
xcodebuild build -project M-tovik.xcodeproj -scheme M-tovik -configuration Release
```

Сборка готового брендированного DMG-образа (Universal `arm64 + x86_64`):

```bash
scripts/build_dmg.sh       # → M-tovik.dmg + M-tovik.dmg.sha256 в корне проекта
```

Запуск тестов:

```bash
xcodebuild test -project M-tovik.xcodeproj -scheme M-tovik -destination 'platform=macOS'
```

---

## Данные частотности

Файлы `frequency_ru.txt`, `frequency_en.txt`, `bigram_ru.bin`, `bigram_en.bin` в `Resources/Dictionaries/` производны от проекта [FrequencyWords](https://github.com/hermitdave/FrequencyWords) (корпус OpenSubtitles 2018) и распространяются по лицензии **CC-BY-SA-4.0**.  
Подробности и атрибуция: [`FREQUENCY_DATA_LICENSE.md`](Resources/Dictionaries/FREQUENCY_DATA_LICENSE.md) и [`NOTICE.md`](NOTICE.md).

---

## Лицензия & Авторство

- Код M-tovik распространяется под лицензией **MIT** — см. [`LICENSE`](LICENSE).
- Данные частотности распространяются по лицензии **CC-BY-SA-4.0** — см. [`FREQUENCY_DATA_LICENSE.md`](Resources/Dictionaries/FREQUENCY_DATA_LICENSE.md) и [`NOTICE.md`](NOTICE.md).
- Автор: [Stanislav Zevatov](https://github.com/zevatov)
- Канал разработки: [t.me/vostr_dev](https://t.me/vostr_dev)
