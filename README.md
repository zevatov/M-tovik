<div align="center">

# M-tovik

**Бесшумная iPhone-подобная клавиатура и Split-Zone мышь на трекпаде MacBook — без единого касания физической клавиатуры**

[![macOS](https://img.shields.io/badge/macOS-15.0%2B-000000?style=flat-square&logo=apple&logoColor=white)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-5.9%2B-F05138?style=flat-square&logo=swift&logoColor=white)](https://swift.org/)
[![License: MIT](https://img.shields.io/badge/License-MIT-22c55e?style=flat-square)](LICENSE)
[![Data: CC-BY-SA-4.0](https://img.shields.io/badge/Dictionaries-CC--BY--SA--4.0-blue?style=flat-square)](Resources/Dictionaries/FREQUENCY_DATA_LICENSE.md)

*100% Offline & Private • Native Swift • 1:1 Physical Trackpad HUD • Zero-Keyboard Toggle*

[Возможности](#-возможности) • [Управление](#️-управление-без-клавиатуры) • [Сборка и запуск](#️-сборка-и-тесты) • [Руководство](docs/SETTINGS_GUIDE.md) • [Безопасность](SECURITY.md)

</div>

---

## О проекте

**M-tovik** (*MacBook Touchpad Virtual Keyboard*) — нативная open-source утилита для строки меню macOS, превращающая встроенный трекпад MacBook или внешний Apple Magic Trackpad в **бесшумную сенсорную клавиатуру QWERTY / ЙЦУКЕН с неактивируемым Glass HUD и встроенной зоной мыши**.

Вся обработка касаний и языковое ранжирование происходят **полностью локально**: приложение не отправляет ни одного байта в сеть, не использует буфер обмена для печати и не логирует набираемый текст.

---

## ✨ Возможности

| Возможность | Как устроено |
|---|---|
| **Ноль касаний физической клавиатуры** | Вход и выход выполняются угловым обводом на самом трекпаде (по часовой стрелке — вход, против — выход) с автоматическим возвратом курсора в исходную точку. |
| **1:1 физический Glass HUD** | Окно автоматически считывает размеры сенсора активного трекпада в миллиметрах и отображается в натуральном физическом масштабе 1:1. |
| **Наведение и Tap-коррекция (EN + RU)** | Подсветка клавиши под пальцем при наведении + отрыв для ввода (`Aim-and-Lift`), 2D-байесовская коррекция промахов по словарям (~104k слов) и 3 кандидата QuickType. |
| **Split-Zone (Мышь + Клавиатура)** | Верхняя полоса трекпада управляет курсором и кликом без выхода из режима клавиатуры, а 2 пальца скроллят и делают правый клик. |
| **Заморозка системного курсора** | В режиме набора физический трекпад отвязан от спрайта курсора (`CGAssociateMouseAndMouseCursorPosition` + `.cghidEventTap`), а вставка идёт напрямую через `CGEventKeyboardSetUnicodeString`. |
| **Taptic Engine (`0 dB` / `Whisper`)** | По умолчанию используется самый тихий импульс (`actuationID = 1`) или режим абсолютной тишины (`Dead Silent 0 dB`). |
| **Экспериментальные режимы (Beta)** | В настройках можно включить свайп-ввод словами (**CoreML BiGRU-CTC** + Prefix Trie Beam Search / DTW) и **Force Touch Shift**. |

---

## 🕹️ Управление без клавиатуры

1. **Вход в режим клавиатуры:** поставьте один палец в **нижний правый угол** трекпада и сделайте короткую дугу **по часовой стрелке**.
2. **Ввод текста (EN / RU):** водите пальцем по нижней части трекпада (клавиша подсвечивается в HUD) и отпускайте для ввода, либо тапайте быстро — пробел автоматически исправит случайные промахи по соседним клавишам.
3. **Мышь и скролл:** верхняя полоса (`35%` по умолчанию) — плавное движение курсора и тап-клик; **2 пальца** где угодно — скролл и правый клик.
4. **Выход:** обратная дуга **против часовой стрелки** в том же углу, кнопка в Menu Bar или аварийный сброс **`5× Esc`**.

---

## 🛠️ Сборка и тесты

Требования: **macOS 15.0+**, **Xcode 16+**, [`XcodeGen`](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
# Генерация Xcode-проекта из project.yml
xcodegen generate

# Запуск всех модульных тестов
xcodebuild test -project M-tovik.xcodeproj -scheme M-tovik -destination 'platform=macOS'

# Сборка Release-пакета
xcodebuild build -project M-tovik.xcodeproj -scheme M-tovik -configuration Release

# Сборка .dmg (требуется dmgbuild или hdiutil)
./scripts/build_dmg.sh
```

> [!NOTE]
> Для работы глобального перехвата событий (`CGEventTap`) и приватного `MultitouchSupport.framework` приложению требуется разрешение **Универсальный доступ (Accessibility)**.

---

## 🧩 Экосистема

M-tovik разработан в единой дизайн-системе и инженерном стандарте с проектами **[ReTypeR](https://github.com/zevatov/ReTypeR)** (донор словарей EN/RU `CC-BY-SA-4.0`, биграммных моделей и паттерна `NSPanel`) и **[SingAR](https://github.com/zevatov/SingAR)**.

---

## 📄 Лицензия

- Исходный код приложения распространяется под лицензией [MIT](LICENSE).
- Частотные словари и биграммы (`Resources/Dictionaries/`) распространяются под лицензией [CC-BY-SA-4.0](Resources/Dictionaries/FREQUENCY_DATA_LICENSE.md).
