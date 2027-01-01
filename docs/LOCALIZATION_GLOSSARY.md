# Translation rules and glossary (#351)

For anyone translating or reviewing Wallnetic's interface. How the files and
tools work is in [LOCALIZATION.md](LOCALIZATION.md).

The translations are open to revision, and so is this glossary. If a term
here is not the one your language uses on a Mac, say so in a Translation
Correction issue or change it in a pull request.

## Rules

1. **Placeholders stay as they are:** `%@`, `%lld`, `%.2f`, `%%` and line
   breaks. Keep every one, the same number of times. When a sentence needs
   them in another order, number them: `%1$@`, `%2$lld`.
2. **Keep in English:** Wallnetic, Pexels, Pixabay, Wallhaven, Steam Workshop,
   Wallpaper Engine, MyLiveWallpapers, DesktopHut, MoeWalls, MotionBGs, Metal,
   AVPlayer, H.264, HEVC, HDR, MP4, MOV, GIF, WebM, ffmpeg, GitHub, App Store,
   Mission Control, fps, 4K, HD.
3. **Use the words macOS uses** in the language for system things: Settings,
   menu bar, Dock, Finder, Low Power Mode, screen saver, Lock Screen, Spaces,
   Shortcuts, display.
4. **Follow the interface style of macOS in the language:** short labels, no
   English title case. Brazilian Portuguese is the exception: macOS writes
   its labels and buttons there with capitals (`Adicionar Papel de Parede`),
   and so does Wallnetic. A menu item that ends with `…` keeps it.
5. **Length:** a label, button or menu item should be no longer than about
   1.3 times the English. The Settings sidebar and the filter chips are the
   tightest places.
6. **Tone:** plain and direct. Say what happens. German uses `du`, French
   `vous`, Japanese the です/ます form for sentences and plain forms for
   labels, Chinese `你`. Spanish uses `tú` and Italian `tu`, Brazilian
   Portuguese `você`, Russian `вы`, Korean the 합니다 form for sentences and
   noun forms for labels.
7. **One term, one translation.** Follow the tables below.
8. **Names and placeholders in a sentence:** Russian never declines
   `Wallnetic` or another name kept in English, and Korean attaches no
   particle that depends on the last sound of a placeholder. Build the
   sentence so that the name can stay as it is.
9. **Plural strings** need every form the language has: `one` and `other` in
   German, French, Spanish, Italian and Brazilian Portuguese; `one`, `few`,
   `many` and `other` in Russian; one string in Japanese, Korean and Chinese.
   `tools/l10n/catalog.py check` fails when a form is missing.

## Glossary

| English | German (de) | French (fr) | Japanese (ja) | Simplified Chinese (zh-Hans) |
| --- | --- | --- | --- | --- |
| wallpaper | Hintergrundbild | fond d’écran | 壁紙 | 壁纸 |
| live wallpaper | Live-Hintergrund | fond d’écran animé | ライブ壁紙 | 动态壁纸 |
| Home (tab) | Start | Accueil | ホーム | 主页 |
| Library | Mediathek | Bibliothèque | ライブラリ | 资料库 |
| Discover | Entdecken | Découvrir | 見つける | 发现 |
| Favorites | Favoriten | Favoris | お気に入り | 收藏 |
| Recently Used | Zuletzt verwendet | Utilisés récemment | 最近使った項目 | 最近使用 |
| Recently Added | Zuletzt hinzugefügt | Ajoutés récemment | 最近追加した項目 | 最近添加 |
| display (a monitor) | Display | écran | ディスプレイ | 显示器 |
| Playback | Wiedergabe | Lecture | 再生 | 播放 |
| Play / Pause | Wiedergeben / Pausieren | Lire / Mettre en pause | 再生 / 一時停止 | 播放 / 暂停 |
| Paused / Playing | Pausiert / Wird wiedergegeben | En pause / En lecture | 一時停止中 / 再生中 | 已暂停 / 正在播放 |
| Calm Mode | Ruhemodus | Mode calme | カームモード | 安静模式 |
| Pause After | Pausieren nach | Pause après | 自動一時停止 | 定时暂停 |
| Playback Rules | Wiedergaberegeln | Règles de lecture | 再生ルール | 播放规则 |
| playback profile | Wiedergabeprofil | profil de lecture | 再生プロファイル | 播放配置 |
| Quality / Balanced / Battery Saver | Qualität / Ausgewogen / Batteriesparen | Qualité / Équilibré / Économie de batterie | 品質優先 / バランス / バッテリー節約 | 画质优先 / 均衡 / 省电 |
| Trim | Trimmen | Élaguer | トリム | 修剪 |
| loop | Schleife | boucle | ループ | 循环 |
| Scaling | Skalierung | Mise à l’échelle | 拡大／縮小 | 缩放 |
| Fill | Füllen | Remplir | フィル | 填充 |
| Fit with Blurred Backdrop | Einpassen mit unscharfem Hintergrund | Adapter avec arrière-plan flou | ぼかし背景でフィット | 适应并模糊背景 |
| framing (zoom and position) | Ausschnitt | cadrage | 表示範囲 | 显示区域 |
| Zoom | Zoom | Zoom | ズーム | 放大 |
| Preview | Vorschau | Aperçu | プレビュー | 预览 |
| Apply | Anwenden | Appliquer | 適用 | 应用 |
| Desktop Clock | Schreibtischuhr | Horloge du bureau | デスクトップ時計 | 桌面时钟 |
| Playlist | Playlist | Playlist | プレイリスト | 播放列表 |
| Schedule | Zeitplan | Horaires | スケジュール | 时间表 |
| Effects | Effekte | Effets | エフェクト | 效果 |
| Storage | Speicher | Stockage | ストレージ | 储存空间 |
| optimized copy | optimierte Kopie | copie optimisée | 最適化コピー | 优化副本 |
| wallpaper pack | Hintergrundpaket | pack de fonds d’écran | 壁紙パック | 壁纸包 |
| Settings | Einstellungen | Réglages | 設定 | 设置 |
| Appearance | Darstellung | Apparence | 外観 | 外观 |
| menu bar | Menüleiste | barre des menus | メニューバー | 菜单栏 |
| Dock | Dock | Dock | Dock | 程序坞 |
| Finder | Finder | Finder | Finder | 访达 |
| Low Power Mode | Stromsparmodus | mode Économie d’énergie | 低電力モード | 低电量模式 |
| screen saver | Bildschirmschoner | économiseur d’écran | スクリーンセーバ | 屏幕保护程序 |
| Lock Screen | Sperrbildschirm | écran verrouillé | ロック画面 | 锁定屏幕 |
| Spaces | Spaces | Spaces | 操作スペース | 空间 |
| Shortcuts | Kurzbefehle | Raccourcis | ショートカット | 快捷指令 |
| Dynamic Island | Dynamic Island | Dynamic Island | Dynamic Island | 灵动岛 |
| Cancel / Save / Close / Done | Abbrechen / Sichern / Schließen / Fertig | Annuler / Enregistrer / Fermer / Terminé | キャンセル / 保存 / 閉じる / 完了 | 取消 / 保存 / 关闭 / 完成 |
| Remove / Delete | Entfernen / Löschen | Supprimer / Supprimer | 削除 / 削除 | 移除 / 删除 |
| Import | Importieren | Importer | 読み込む | 导入 |
| Rename | Umbenennen | Renommer | 名称変更 | 重新命名 |

### Spanish, Italian, Brazilian Portuguese, Russian and Korean

Added in version 1.6.1. The system words were read from macOS's own
translations. Spanish is one translation for Spain and Latin America: it uses
the system words of macOS in Spanish (Spain) and vocabulary understood in both.

| English | Spanish (es) | Italian (it) | Brazilian Portuguese (pt-BR) | Russian (ru) | Korean (ko) |
| --- | --- | --- | --- | --- | --- |
| wallpaper | fondo de pantalla (after the first mention in a sentence: fondo) | sfondo | papel de parede (plural: papéis de parede) | обои | 배경화면 |
| live wallpaper | fondo animado | sfondo animato | papel de parede animado | живые обои | 라이브 배경화면 |
| Home (tab) | Inicio | Home | Início | Главная | 홈 |
| Library | Biblioteca | Libreria | Biblioteca | Медиатека | 보관함 |
| Discover | Descubrir | Scopri | Descobrir | Обзор | 둘러보기 |
| Favorites | Favoritos | Preferiti | Favoritos | Избранное | 즐겨찾기 |
| Recently Used | Usados recientemente | Usati di recente | Usados Recentemente | Недавно использованные | 최근 사용한 항목 |
| Recently Added | Añadidos recientemente | Aggiunti di recente | Adicionados Recentemente | Недавно добавленные | 최근 추가한 항목 |
| display (a monitor) | pantalla | schermo | tela | дисплей | 디스플레이 |
| desktop | escritorio | scrivania | mesa | рабочий стол | 데스크탑 |
| Playback | Reproducción | Riproduzione | Reprodução | Воспроизведение | 재생 |
| Play / Pause | Reproducir / Pausar | Riproduci / Metti in pausa | Reproduzir / Pausar | Воспроизвести / Приостановить (as a state or a short noun: Пауза) | 재생 / 일시 정지 |
| Paused / Playing | En pausa / Reproduciendo | In pausa / In riproduzione | Pausado / Reproduzindo | Приостановлено / Воспроизводится | 일시 정지됨 / 재생 중 |
| Calm Mode | Modo calma | Modalità calma | Modo Calmo | Спокойный режим | 차분한 모드 |
| Pause After | Pausar tras | Pausa dopo | Pausar Após | Пауза через | 자동 일시 정지 |
| Playback Rules | Reglas de reproducción | Regole di riproduzione | Regras de Reprodução | Правила воспроизведения | 재생 규칙 |
| playback profile | perfil de reproducción | profilo di riproduzione | perfil de reprodução | профиль воспроизведения | 재생 프로필 |
| Quality / Balanced / Battery Saver | Calidad / Equilibrado / Ahorro de batería | Qualità / Bilanciato / Risparmio batteria | Qualidade / Equilibrado / Economia de Bateria | Качество / Баланс / Экономия заряда | 화질 우선 / 균형 / 배터리 절약 |
| Trim | Acortar | Ritaglia (the noun: ritaglio) | Recortar (the noun: recorte) | Обрезать (the noun: обрезка) | 다듬기 |
| loop | bucle | loop | loop | повтор (the verb: зациклить) | 반복 |
| Scaling | Escalado | Ridimensionamento | Dimensionamento | Масштабирование | 크기 조절 |
| Fill | Llenar | Riempi | Preencher | Заполнить | 채우기 |
| Fit with Blurred Backdrop | Ajustar con fondo desenfocado | Adatta con sfondo sfocato | Ajustar com Fundo Desfocado | Вписать с размытым фоном | 흐린 배경으로 맞추기 |
| framing (zoom and position) | encuadre | inquadratura | enquadramento | кадрирование | 표시 영역 |
| Zoom | Zoom | Zoom | Zoom | Масштаб | 확대 |
| Preview | Vista previa (the thing) / Previsualizar (the action) | Anteprima | Pré-visualização (the thing) / Pré-visualizar (the action) | Предпросмотр | 미리보기 |
| Apply | Aplicar | Applica | Aplicar | Применить | 적용 |
| Desktop Clock | Reloj del escritorio | Orologio della scrivania | Relógio da Mesa | Часы на рабочем столе | 데스크탑 시계 |
| Playlist | Playlist | Playlist | Playlist | Плейлист | 재생 목록 |
| Schedule | Horario | Programmazione | Programação | Расписание | 일정 |
| Shuffle | Aleatorio | Casuale | Aleatório | Перемешать | 셔플 |
| Effects | Efectos | Effetti | Efeitos | Эффекты | 효과 |
| Storage | Almacenamiento | Archiviazione | Armazenamento | Хранилище | 저장 공간 |
| optimized copy | copia optimizada | copia ottimizzata | cópia otimizada | оптимизированная копия | 최적화된 사본 |
| wallpaper pack | paquete de fondos | pacchetto di sfondi | pacote de papéis de parede | набор обоев | 배경화면 팩 |
| Settings | Ajustes | Impostazioni | Ajustes | Настройки | 설정 |
| System Settings | Ajustes del Sistema | Impostazioni di Sistema | Ajustes do Sistema | Системные настройки | 시스템 설정 |
| Appearance | Aspecto | Aspetto | Aparência | Оформление | 화면 모드 |
| Light / Dark | Claro / Oscuro | Chiaro / Scuro | Claro / Escuro | Светлое / Тёмное | 라이트 / 다크 |
| menu bar | barra de menús | barra dei menu | barra de menus | строка меню | 메뉴 막대 |
| Dock | Dock | Dock | Dock | Dock | Dock |
| Finder | Finder | Finder | Finder | Finder | Finder |
| Photos (the app) | Fotos | Foto | Fotos | Фото | 사진 |
| Low Power Mode | modo de bajo consumo | Risparmio energetico | Modo Pouca Energia | режим энергосбережения | 저전력 모드 |
| screen saver | salvapantallas | salvaschermo | protetor de tela | заставка | 화면 보호기 |
| Lock Screen | pantalla de bloqueo | schermata di blocco | tela bloqueada | экран блокировки | 잠금 화면 |
| Spaces | Spaces | Spaces | Spaces | Spaces | Spaces |
| Shortcuts | Atajos | Comandi Rapidi | Atalhos | Быстрые команды | 단축어 |
| Dynamic Island | Dynamic Island | Dynamic Island | Dynamic Island | Dynamic Island | Dynamic Island |
| Cancel / Save / Close / Done | Cancelar / Guardar / Cerrar / Aceptar | Annulla / Salva / Chiudi / Fine | Cancelar / Salvar / Fechar / OK | Отменить / Сохранить / Закрыть / Готово | 취소 / 저장 / 닫기 / 완료 |
| Remove / Delete | Quitar / Eliminar | Rimuovi / Elimina | Remover / Apagar | Убрать / Удалить | 제거 / 삭제 |
| Import | Importar | Importa | Importar | Импортировать | 가져오기 |
| Rename | Renombrar | Rinomina | Renomear | Переименовать | 이름 변경 |
