# SECURITY.md — модель угроз M-tovik

## 1. Контекст и локальная архитектура
`M-tovik` — локальная утилита виртуального ввода с трекпада MacBook.
- Вся обработка касаний, словарей, биграмм и CoreML-моделей выполняется **100% локально** на устройстве; приложение не содержит телеметрии, аналитики или облачной синхронизации.
- **Единственная сетевая операция приложения** — проверка обновлений [`UpdateChecker`](Sources/Services/UpdateChecker.swift): один непериодический запрос `GET https://api.github.com/repos/zevatov/M-tovik/releases/latest` только при открытии окна настроек. Скачивания или автоустановки нет; при отсутствии сети или релиза приложение молча считает версию актуальной.
- **Запрещено логирование ввода:** набираемые пользователем символы, слова и кандидаты никогда не записываются ни на диск, ни в системные логи; [`StatisticsManager`](Sources/Services/StatisticsManager.swift) хранит в `UserDefaults` исключительно обезличенные числовые счётчики (`totalCharactersTyped`, `totalWordsTyped`, `totalInteractions`), а [`AppLogger`](Sources/Services/AppLogger.swift) пишет только структурные события жизненного цикла в `~/Library/Application Support/M-tovik/mtovik.log` (права `0600`, ротация 1 МБ, TTL 7 дней).

## 2. Границы доверия (Trust Boundaries)
| Граница | Назначение |
|---|---|
| `MultitouchSupport.framework` | Чтение 120 Гц координат касаний со встроенного трекпада и Magic Trackpad (требует отсутствия App Sandbox). |
| Accessibility / Обход защиты (`CGEventTap`) | Подавление системного курсора/скролла в режиме клавиатуры, `CGAssociateMouseAndMouseCursorPosition`, прямой Unicode-ввод через `CGEventKeyboardSetUnicodeString`. На macOS 27.3+ проверяется полный доступ ко всем приложениям (`kAXTrustedCheckTargetAllApplications`); при выходе в `IDLE` `CGEventTap` полностью останавливается. |
| Carbon `IsSecureEventInputEnabled()` | Обнаружение активного Secure Input (поля паролей, Terminal Secure Keyboard Entry) с предупреждением в HUD и тосте о системных ограничениях ввода. |
| Буфер обмена (`NSPasteboard`) | **Не используется** при вводе или коррекции текста. |
| Сеть | Только один `GET releases/latest` при открытии настроек ([`UpdateChecker.swift`](Sources/Services/UpdateChecker.swift)). |

## 3. Аварийная защита от блокировки мыши (Anti-Lockup)
- Жёсткий kill-switch по **`5× Esc`** мгновенно восстанавливает `CGAssociateMouseAndMouseCursorPosition(1)`, отключает `CGEventTap` и показывает уведомление.
- Автоматический сброс в `IDLE` происходит при отзыве прав Accessibility (монитор каждые 3 секунды), при `tapDisabledByTimeout` / `tapDisabledByUserInput`, сне Mac, выключении экрана, смене сессии и завершении процесса.

## 4. Подпись и дистрибуция
- Сборки подписываются сертификатом `Apple Development` (Team ID `3ZMM724J2P`, Hardened Runtime в Release-конфигурации).
- Notarization не выполняется; при переносе DMG на другой Mac для первого запуска используйте *Системные настройки → Конфиденциальность и безопасность → «Всё равно открыть»*.
