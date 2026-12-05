; Оформление установщика в стиле приложения: тёмные окна приветствия и завершения, тексты на русском.
; Подключается electron-builder автоматически (build/installer.nsh).
!macro customHeader
  !define MUI_BGCOLOR 121214
  !define MUI_TEXTCOLOR F2F2F4
  !define MUI_WELCOMEPAGE_TITLE "PharmShop VPN"
  !define MUI_WELCOMEPAGE_TEXT "Мастер установит PharmShop VPN на ваш компьютер.$\r$\n$\r$\nЗакройте другие программы, которые используют VPN или прокси, и нажмите «Далее»."
  !define MUI_FINISHPAGE_TITLE "Установка завершена"
  !define MUI_FINISHPAGE_TEXT "PharmShop VPN установлен.$\r$\n$\r$\nОбновления приложение найдёт само и предложит установить их в один клик."
!macroend
