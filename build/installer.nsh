; Оформление установщика в стиле приложения: тёмные окна приветствия и завершения, тексты на русском.
; Подключается electron-builder автоматически (build/installer.nsh).
; electron-builder сам задаёт часть MUI-параметров, поэтому перед своим значением старое сбрасываем.
!macro psSet NAME VALUE
  !ifdef ${NAME}
    !undef ${NAME}
  !endif
  !define ${NAME} "${VALUE}"
!macroend

!macro customHeader
  !insertmacro psSet MUI_BGCOLOR "121214"
  !insertmacro psSet MUI_TEXTCOLOR "F2F2F4"
  !insertmacro psSet MUI_WELCOMEPAGE_TITLE "PharmShop VPN"
  !insertmacro psSet MUI_WELCOMEPAGE_TEXT "Мастер установит PharmShop VPN на ваш компьютер.$\r$\n$\r$\nЗакройте другие программы, которые используют VPN или прокси, и нажмите «Далее»."
  !insertmacro psSet MUI_FINISHPAGE_TITLE "Установка завершена"
  !insertmacro psSet MUI_FINISHPAGE_TEXT "PharmShop VPN установлен.$\r$\n$\r$\nОбновления приложение найдёт само и предложит установить их в один клик."
!macroend
