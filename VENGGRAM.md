# Венграм

Неофициальный клиент на основе [Telegram-iOS](https://github.com/TelegramMessenger/Telegram-iOS) (GPLv2). Не связан с Telegram и не одобрен им.

## Что уже есть

**Настройки → Венграм**: отдельный раздел со своими подразделами. Рабочие пока такие:

| Раздел | Что делает | Где код |
|---|---|---|
| Режим призрака | Скрывает онлайн, отметки о прочтении и «печатает…» | `TelegramCore/Sources/State/ManagedAccountPresence.swift`, `ManagedLocalInputActivities.swift`, `SynchronizePeerReadState.swift`, `Core/SyncCoreReadStateExecutors.swift` |
| Информация | Показывает в профиле ID (по нажатию копируется) и дата-центр | `PeerInfoScreen/Sources/PeerInfoProfileItems.swift` |
| Разделы меню | Скрывает в настройках Premium, Звёзды, Business, Подарок, Кошелёк, Помощь | `PeerInfoScreen/Sources/PeerInfoSettingsItems.swift` |
| Вкладки | Скрывает вкладку «Контакты» (после перезапуска) | `TelegramUI/Sources/TelegramRootController.swift` |
| Подарки | Локальные копии подарков: «Скопировать себе» в меню «…» чужого подарка, покупка за демо-звёзды/TON, передача, улучшение, локальный маркет, история. Только на устройстве, сервер и оригиналы не меняются | `TelegramCore/Sources/Venggram/VGLocalGifts.swift` (хранилище), `TelegramEngine/Payments/StarGifts.swift` (`ProfileGiftsContext`), `GiftViewScreen.swift` (меню «…»), `VenggramUI/Sources/VGGiftScreens.swift` (маркет, история) |
| Поиск настроек, Все настройки, О Венграм | Служебные экраны | `submodules/Venggram/VenggramUI` |

Остальные разделы пока показаны в меню с пометкой «скоро».

## Как устроено

- `submodules/Venggram/VenggramCore`: хранилище настроек (`VGSettings`, ключи `VGKey`) на `UserDefaults`. Зависит только от Foundation, поэтому его можно читать откуда угодно, в том числе из TelegramCore.
- `submodules/Venggram/VenggramUI`: экраны. Чтобы добавить переключатель, нужно сделать две вещи:
  1. добавить case в `VGKey` (`VenggramCore/Sources/VGSettings.swift`);
  2. добавить `VGToggle` в нужный раздел `VGCatalog.sections` (`VenggramUI/Sources/VGCatalog.swift`).
  После этого переключатель сам появится в разделе, в «Поиске» и во «Всех настройках». В коде фичи его значение читается так: `VGSettings.shared.bool(.твойКлюч)`.
- Ссылки на канал, поддержку и исходники задаются в `VGInfo` (`VGCatalog.swift`).

## Сборка

GitHub → Actions → **Venggram IPA** → Run workflow. Перед первым запуском добавь секреты `VENGGRAM_API_ID` и `VENGGRAM_API_HASH` (Settings → Secrets and variables → Actions); значения берутся на https://my.telegram.org/apps.

В артефактах сборки будут два файла:
- `Venggram-…ipa`: полная версия со всеми расширениями;
- `Venggram-…-lite.ipa`: без расширений. Её проще подписать купленным сертификатом, но не будет push-уведомлений, «Поделиться» и виджетов.

Обе подписаны фейковым сертификатом. Перед установкой их нужно переподписать своим (Feather / KSign / ESign / zsign).
