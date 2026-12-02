# SECURITY.md — модель угроз M-tovik

## 1. Контекст и локальная архитектура
`M-tovik` — 100% оффлайн-утилита виртуального ввода с трекпада MacBook.
- Приложение **не выполняет сетевых запросов**, не содержит телеметрии, аналитики или облачной синхронизации.
- Все частотные словари, биграммные таблицы и CoreML-модели встроены локально в бандл приложения.
- **Запрещено логирование ввода:** набираемые пользователем символы и слова не записываются ни на диск, ни в системные логи; [`StatisticsManager`](Sources/Services/StatisticsManager.swift) хранит в `UserDefaults` исключительно обезличенные числовые счётчики (`totalCharactersTyped`, `totalWordsTyped`, `totalInteractions`).

## 2. Границы доверия (Trust Boundaries)
| Граница | Назначение |
|---|---|
| `MultitouchSupport.framework` | Чтение 120 Гц координат касаний со встроенного трекпада и Magic Trackpad (требует отсутствия App Sandbox). |
| Accessibility (`CGEventTap`) | Подавление системного курсора/скролла в режиме клавиатуры, `CGAssociateMouseAndMouseCursorPosition`, прямой Unicode-ввод через `CGEventKeyboardSetUnicodeString`. |
| Буфер обмена (`NSPasteboard`) | **Не используется** при вводе или коррекции текста. |

## 3. Аварийная защита от блокировки мыши (Anti-Lockup)
- Жёсткий kill-switch по **`5× Esc`** мгновенно восстанавливает `CGAssociateMouseAndMouseCursorPosition(1)` и отключает `CGEventTap`.
- Автоматический сброс в `IDLE` происходит при отзыве прав Accessibility (монитор каждые 3 секунды), при `tapDisabledByTimeout` / `tapDisabledByUserInput`, сне Mac, выключении экрана, смене сессии и завершении процесса.

## 4. Подпись и дистрибуция
- Сборки подписываются сертификатом `Apple Development` (Team ID `3ZMM724J2P`, Hardened Runtime в Release-конфигурации).
- Notarization не выполняется; при переносе DMG на другой Mac может потребоваться `ПКМ → Открыть`.
