# PharmShop VPN (Flutter / Dart)

Порт Electron-клиента на Flutter. Ядро Xray и tun2socks/wintun докачиваются при первом запуске (`lib/services/fetchcore.dart`).

## Структура
- `lib/services/` — логика без интерфейса (API кабинета, подписки, конфиг Xray, TUN, системный прокси, обновления, контроллер `VpnController`).
- `lib/theme/app_theme.dart` — 14 тем, светлый/тёмный режим, акцентный цвет.
- `lib/ui/` — экраны: вход, главный, подписки и покупка, настройки VPN, настройки.
- `lib/main.dart` — окно, трей, единственный экземпляр, запуск.
- `installer_app/` — свой установщик и программа удаления (Flutter, окно в стиле приложения); `installer/setup.iss` — оболочка Inno Setup, упаковывающая их в один exe; `.github/workflows/main.yml` — сборка и релиз при каждом пуше в main.

## Локальный запуск (Windows)
```
flutter create --platforms=windows --project-name pharmshop_vpn --org ru.pharmshop .
flutter pub get
flutter run -d windows
```
Релиз: просто `git push` в main (версия 1.0.НОМЕР_СБОРКИ).

## Оформление
- `lib/ui/fx_background.dart` — анимированный фон по теме (снег, листья, звёзды, матрица и др.), плотность настраивается.
- `lib/ui/cat_hero.dart` — карточка с котом-аватаркой (5 состояний и реакции на подключение), сезонная плашка.
- `lib/theme/cats.dart` — 6 котов (сгенерирован из `renderer/cats.js`).
- `lib/ui/splash.dart` — стартовая заставка при первом запуске; повторно — Настройки → «Показать заставку».

Из Electron перенесено всё, включая скругление углов (коэффициент `kCorner` в `app_theme.dart`).
