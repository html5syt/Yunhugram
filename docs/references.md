# 参考依据

## Telegram

界面参考 [DrKLO/Telegram](https://github.com/DrKLO/Telegram) 的 ActionBar、Theme、LoginActivity、UserCell 和 DialogCell。原代码按 GPL-2.0-or-later 授权；本项目采用相同许可证。TDLib 的异步命令和更新机制用于架构参考，不使用 Telegram 服务端协议。参考副本保存在已忽略的 `.references/`。

## 云湖

接口参考 [yhchatAPI](https://github.com/yh-Tpdev/yhchatAPI)，使用客户端 v1 路由，不使用机器人服务端接口。协议字段以文档中的 full.proto 为依据。文档采用 CC-BY-SA 4.0；接口事实和字段定义的依据在这里单独注明，不复制整个文档。

应用图标来自用户提供的云湖 Android 1.6.34 资源 `images/appIcon/icon_original.png`。图标及云湖名称属于原权利人，不因本项目的代码许可证改变其权利；本项目不是云湖官方客户端。

## 注册请求的静态证据

样本 libapp.so SHA-256：`02f70b6d1c115745b4c057967651df91e111d9f48ff1bad720f01a840fdd403b`。IDA 样本与提供的 Android 资源原生库一致。Dart 3.14.0、arm64、product、compressed_pointers，函数名有混淆。

- 对象池 `pp+0x4e370`：`v1/user/verification-register`。
- ARM64 引用指令 `0x16ee6dc`，所属函数 `0x16ee598`，调用发送函数 `0x8bfd98`。
- `0x16ee5f8` 到 `0x16ee660` 拼装的字段名：`mobile`、`captcha`、`deviceId`、`platform`、`nickname`、`inviteCode`。
- 平台字段原样本是 `android`，设备字段来自平台设备标识。客户端实现会按运行平台使用稳定随机设备标识。

以上仅为静态分析，尚未使用账号完成注册／登录验证。不将地址发现等同于后端实时有效性，不猜测不存在的邮箱注册接口。

## CI

优先参考 [HyDownloader](https://github.com/html5syt/HyDownloader) 的 Release 工作流：固定 Flutter、按 tag／提交元数据发布、多平台产物、GitHub Secrets 中的 Android 签名配置。

## 本次界面重构的依据

Android 以 [DrKLO/Telegram 的固定提交](https://github.com/DrKLO/Telegram/tree/21f7d109da6ab3506c9e9577f98c6a38771ab335) 为准，并参考[用户提供的 DeepWiki 对话](https://deepwiki.com/search/287db254-eb52-4f6d-b78c-625eeb4c346a)。DeepWiki 用于定位；明确的尺寸、颜色、动画时间和原件以代码与资源为准。

- `DialogCell` 和 `UserCell`：Android 对话行 70dp、联系人行 58dp。`ThemeColors`：白色顶部栏，主色 `#229AF0`，文字 `#1A1D21`。 Android 夜间会话行使用 `assets/night.attheme` 的 `chats_name`、`chats_message`、`chats_date`、`chats_muteIcon`、`chats_unreadCounter` 和 `chats_unreadCounterMuted`。
- `MainTabsLayout`、`GlassTabView`、`FragmentSearchField`：底栏和搜索的尺寸、图标和呈现方式。底栏夜间选中色取原版回退的 `chat_messagePanelSend`；玻璃着色和轮廓对照 `BlurredBackgroundProviderImpl.mainTabs`。社区和发现没有对应的云湖业务页面，按需求保留占位。
- `MainTabsActivity`、`BlurredBackgroundWithFadeDrawable`：底边渐隐的颜色、高度、透明度和个人资料页偏移。
- `BlurredBackgroundProviderImpl.mainTabs`、`GlassRimRenderer`、`liquid_glass_shader.agsl`：底栏的着色、亮暗边和折射公式。`DownscaleScrollableNoiseSuppressor`：原版给底层画面降采样、模糊并调节饱和度。
- `ActionBar`、`FragmentSearchField`：顶栏的底色、标题和图标取自 `actionBarDefault` 一组颜色。搜索框底色使用正文色的 5%（日间）或 7%（夜间）透明度，图标用 60%，占位文字用 50%。
- `ActionBarMenuItem`、`ActionBarMenuSubItem` 和 `ActionBarPopupWindow`：菜单最小内容宽度 196dp、行高 48dp、边缘 8dp、原始九宫格底图与逐行出现方式。日夜配色使用 `actionBarDefaultSubmenu*` 与 `dialogButtonSelector`；底图按原版乘色，不替换透明度。设置单行样式来自 `SettingsActivity.SettingCell`；仅展示云湖已支持的操作。
- `ActionBar.setupGlass`、`ActionBar.dispatchDraw` 和 `BlurredBackgroundDrawable`：聊天顶栏的独立玻璃面、46dp 可见高度、23dp 圆角与 6dp 外侧留白。`BackDrawable`：24dp 坐标系内的原版返回箭头。`ChatAvatarContainer`：玻璃模式 17.5dp 标题与 42dp 名义头像（绘制宽高减 2 个物理像素）。`SimpleTextView`：聊天标题溢出时，最右侧 16dp 从实色过渡到透明。`BlurredBackgroundProviderImpl.topPanelChatActivity`：顶栏日夜着色及 0.55dp 轮廓。
- `ChatActivityEnterView`、`ChatInputViewsContainer`：文本输入尺寸、发送按钮的尺寸和动画、输入栏的圆角与边距。
- `ChatActivity.processNewMessages`、`MotionBackgroundDrawable` 与 `jni/image.cpp`：本人消息触发默认壁纸换色、渐变采样。`Theme.createDefaultWallpaper`、`SvgHelper`、`MotionBackgroundPaint` 与 `wallpaper_pos_intensity.agsl`：默认图案按屏幕短边生成遮罩；快速绘制使用同一覆盖矩形采样渐变和遮罩，按遮罩透明度混合原色和柔光色。
- `Theme.ThemeInfo.setAccentColorOptions`：内置夜间预设覆盖主题文件中的默认壁纸和发送气泡配色；夜间壁纸为四点渐变及 −57% 图案强度。`MotionBackgroundPaint` 使用图案透明度遮罩渐变；`WallpaperBitmapProvider` 对负强度壁纸使用黑色背板。夜间远程图案尚未取得，暂沿用 `default_pattern.svg`。
- `ChatActivity.checkUi_topFade`、`updateChatListViewTopPadding`、`ChatActivityFadeView`：聊天顶栏渐隐范围、历史顶部留白，以及上下渐隐的方向。`ActionBar.getCurrentActionBarHeight`：手机竖屏 56dp、横屏 48dp，平板 58dp。
- `ChatActivity`、`ChatActionCell`、`LocaleController`：按天保留日期行标识、直接绘制居中日期条，并采用原版中英文日期格式。普通聊天先绘制顶部渐隐，再绘制浮动日期和顶栏。浮动日期裁剪线为历史顶部内边距减 4dp，跨日按日期行的位置推挤或接替。`Theme.applyChatServiceMessageColor`：日期底色采样无图案渐变，再调饱和度、亮度并叠加暗色。
- `FragmentFloatingButton`、`TransformableLoginButtonView`、`RadialProgressView`：共用原版圆形按钮的边距和按压效果，登录步骤自绘箭头并与进度圆弧切换；联系人使用原始动画末帧。
- `ContactsAdapter`、`TextCell.setColorfulIcon`、`SettingsActivity.SettingCell.Background`：邀请行高 50dp，原图案 24dp、渐变底 28dp、圆角 10dp。两种云湖邀请方式沿用相同原图案和渐变。
- `ContactsAdapter`、`GraySectionCell`：分区行高 32dp，基础左右边距均为 16dp、字号 14dp。分区背景、文字和按压色对应 `ThemeColors` 与 `assets/night.attheme` 中的 `graySection`、`key_graySectionText`、`listSelectorSDK21`。折叠与计数是云湖适配，使用原版 `msg_arrowright.webp`。
- `UserCell`：联系人字号和文字取色按原版职责分开。列表面、正文、次要文字和分隔线取自 `windowBackgroundWhite`、`windowBackgroundWhiteBlackText`、`windowBackgroundWhiteGrayText` 和 `divider`。桌面联系人选中项保留云湖的浅色选中样式，深色选中使用原版 `chats_tabletSelectedOverlay`。
- `OutlineTextContainerView`：登录描边输入框的圆角、顶边缺口、标签缩放和焦点动画；夜间边框与浮起标签使用 `assets/night.attheme` 的 `windowBackgroundWhiteInputField`、`windowBackgroundWhiteInputFieldActivated`、`windowBackgroundWhiteHintText`、`windowBackgroundWhiteValueText`。同一主题文件提供窗口底色、圆钮常态／按压色和弹层底色／文字色。
- `LoginActivity.applyLottieColors`：短信动画运行时为 `Bubble` 使用圆钮底色，`Phone` 使用正文色；当前原始 `sms_incoming_info.json` 不含 `Note` 图层。邮箱动画保留文件中的颜色。
- `LoginActivity.PhoneView`、`LoginActivitySetupEmail`、`AndroidUtilities.isSmallScreen` 和 `res/values-sw600dp/values.xml`：手机号页面居中、邮箱插画尺寸和间距、小屏判定及横屏平板例外。邮箱说明按云湖邮箱密码登录改写。
- `LoginActivitySmsView`、`ChatMessageCell`、`MessageDrawable`：短信步骤和文字气泡。真实滑动验证码接口已验证返回 `code=1`，背景尺寸为 300×220；拼图尺寸由接口动态返回。
- 桌面参考 [Telegram Desktop](https://github.com/telegramdesktop/tdesktop) 的 `window.style`、`core_settings.h`、`dialogs.style` 和 `SessionNavigation::showSettings`：左栏最小 260、详情栏最小 380、初始栏宽比例 5/14、标准对话行 62。窗口小于双栏所需宽度时切为单栏。第三栏未实现。

## Telegram 素材与复现

下列原件已逐一用固定提交的 Git 对象摘要核对；没有重新手绘图标或重做底栏动画。`res` 与 `assets` 路径均相对于上游 `TMessagesProj/src/main/`：

| 上游路径 | 原件 |
| --- | --- |
| `res/drawable-xxhdpi/` | 界面 WebP 图标 |
| `res/drawable-mdpi/` | `popup_fixed_alert2.9.png` |
| `res/drawable/` | `outline_search_1_24.xml`、`settings_invite.xml`、`settings_language.xml`、`send_plane_24.xml` |
| `res/raw/` | `default_pattern.svg`、`sms_incoming_info.json`、`tsv_setup_mail.json`、`tab_chats.json`、`tab_contacts.json`、`write_contacts_fab_icon.json` |
| `assets/fonts/` | `rmedium.ttf`、`rextrabold.ttf` |

原件及运行时文件保存在 [assets/telegram](../assets/telegram)。在依赖安装后，执行 `python scripts/prepare_telegram_assets.py`（需要 Pillow）可重新生成 Flutter 矢量文件及移除 Android 标记边后的九宫格底图；执行 `python scripts/generate_chat_gradient.py` 可重新生成日夜两套 24 格聊天壁纸渐变图，每格有效尺寸为 60×80 像素；日间图集下半部另存相同相位的柔光取样。两个脚本均不参与应用运行。云湖图标只供应用安装图标使用；素材权利及公开发布声明另行处理。

桌面会话行以 `telegramdesktop/tdesktop@fca0d08b6852df2195e11db91f7a4e3be2cbc4a4` 为准。`Telegram/Resources/icons/dialogs/` 下的 `dialogs_chatlist_mention.svg`、`dialogs_chat*.png` 和 `dialogs_bot*.png` 已用该提交的 Git 对象摘要核对。提及图标在绘制时使用由原始路径等比转换的 18 像素路径。群聊和机器人图标原件保存在 [assets/telegram/source](../assets/telegram/source)；准备脚本按原版规则将灰度值转为透明度，保留三个尺寸。`OpenSans-Regular.ttf` 和 `OpenSans-SemiBold.ttf` 来自该提交指定的 `desktop-app/lib_ui@b635328ff739f38c495601b5fc5e03688210143d` 的 `fonts/`，未作改动。

桌面会话日期参考同一提交的 `Ui::FormatDialogsDate`、`langDayOfWeek` 和 `lng_weekday1` 至 `lng_weekday7`。Windows 短日期与时间参考 Qt 6.8.3 的 `qlocale_win.cpp`；Linux 地区选择顺序参考同版本的 `qlocale_unix.cpp`。

桌面夜间会话行使用同一固定提交的 `Telegram/Resources/night.tdesktop-theme`（Git 对象 `96f788d13efeb7264f40f86ea39f1cb573a4dc12`），取包内 `colors.tdesktop-theme` 中会话的普通、悬停、活动配色；日期与摘要分别取色。

桌面聊天顶栏沿用同一固定提交的 `TopBarWidget::paintTopBar`、`updateControlsGeometry`、`updateControlsVisibility` 和 `updateInfoButtonVisibility`，尺寸取 `info.style`，字体取 `chat.style` 和 `lib_ui` 的 `basic.style`。`Telegram/Resources/icons/info/info_back*.png` 的三份原件已核对 Git 对象摘要，保存在 [assets/telegram/source](../assets/telegram/source)；准备脚本以与会话图标相同的方式转换透明度。顶栏下沿的细影取自 `HistoryWidget::updateControlsGeometry` 和 `Ui::PlainShadow`。返回按钮的图标着色、波纹范围和时间参考 `IconButton` 和 `RippleAnimation`；日夜颜色分别取默认色表和夜间色表。

桌面聊天输入区参考同一固定提交的 `HistoryWidget::moveFieldControls`、`updateFieldSize`、`drawField`、`InitMessageFieldGeometry` 和 `SendButton::paintSend`，尺寸与字体取 `chat_helpers.style` 和 `lib_ui` 的 `basic.style`。`Telegram/Resources/icons/chat/input_send*.png` 的三份原件已核对 Git 对象摘要，保存在 [assets/telegram/source](../assets/telegram/source)；准备脚本按与返回键相同的方式转换透明度。输入区、提示、选区和发送键分别取桌面日夜色表。

桌面默认壁纸参考同一固定提交的 `WallPaper::ConstructDefault`、`ChatTheme::CacheBackgroundByRequest`、`GenerateDitheredGradient`、`SectionWidget::PaintBackground` 和 `ChatBackground::reapplyWithNightMode`，四色插值和抖动偏移取 `lib_ui` 的 `image_prepare.cpp`。日间使用 [background.tgv 原件](../assets/telegram/source/desktop_background.tgv)（Git 对象 `a106f042d62c833e8f096d2877c490eb156d1169`）。[素材准备脚本](../scripts/prepare_desktop_wallpaper.py)用 Qt 6.10.2（`PySide6-Essentials==6.10.2`，仅生成素材时需要）光栅化图案并生成渐变。首次抖动使用固定随机种子，后续相位使用 64 像素原始渐变直接插值，省去原版换相时的中间放大步骤；图案由 Flutter 在绘制时取样，并非 Qt 的逐窗口缩放缓存。夜间纯色取原版主题包内 `background.png` 的唯一像素。

桌面历史日期参考同一固定提交的 `DateBadge`、`ServiceMessagePainter::PaintDate`、`HistoryInner::enumerateDates`、`scrollDateCheck`、`scrollDateCheckDownward` 和 `langDayOfMonthFull`。圆角取标签参考高度的一半并向下取整；常规宽度在栏内居中，宽栏模式下在左侧 542 像素内居中。日夜底色取原版默认配色和内置夜间配色，使用 Flutter 的字形排版与光栅化。

桌面气泡参考同一固定提交的 `Message::countGeometry`、`countMessageRounding`、`drawBottomInfo`、`PaintSolidBubble` 和 `Element::computeIsAttachToPrevious`。原版 `Telegram/Resources/icons/bubble_tail*.png` 的三档原件已核对 Git 对象摘要，保存在 [assets/telegram/source](../assets/telegram/source)；准备脚本转换单通道透明度遮罩，右尾在绘制时水平翻转。发送者颜色取原版色表，云湖账号按编号分配。

桌面消息头像参考 `Message::hasFromPhoto`、`HistoryInner::enumerateUserpics` 和 `EmptyUserpic::paintCircle`。头像从云湖消息的发送者字段读取；没有头像时复用现有的渐变底色与首字绘制。

桌面联系人参考同一固定提交的 `PrepareContactsBox`、`PeerListContent::paintRowContent`、`contactsWithStories` 和 `contactsSortHeaderHeight`。邀请作为云湖特有入口，沿用原版有图标的菜单行样式；折叠分组沿用原版排序标题。`contacts_alphabet`、`contacts_online`、`info_search`、`expand_arrow_small` 和 `menu/invite` 的三档原件均已核对 Git 对象摘要。安装包使用转换后的透明度遮罩。

桌面更多菜单参考 `infoTopBarMenu`、`topBarMenuPosition`、`popupMenuWithIcons`、`menuWithIcons`、`PopupMenu::prepareGeometryFor` 和 `Menu::Action`。日夜配色分别取默认与内置夜间色表。`menu/groups_create`、`menu/bot_add`、`menu/leave`、`settings/reload` 与 `lib_ui` 的 `title_menu_dots` 三档原件已核对 Git 对象摘要，保存在 [assets/telegram/source](../assets/telegram/source)。

桌面搜索框参考同一固定提交的 `dialogsFilter`、`dialogsCancelSearch`、`Widget::updateCancelSearch` 和 `lib_ui` 的 `defaultInputField`；搜索结果参考 `InnerWidget::paintPeerSearchResult` 与 `searchedBarHeight`。云湖首页搜索只展示对象结果，不假造 Telegram 用户名或消息结果。桌面连接提示位置参考 `ConnectionState::createWidget`。

本人资料参考同一 Telegram Android 固定提交的 `ProfileActivity`、`TextCell`、`TextDetailCell` 和 `ActionIntroActivity`。左侧二维码图标来自 `outline_header_qr_24.xml`；相机按钮使用 `camera_outline.json` 并停在原版第 85 帧；手机号说明使用 `utyan_change_number.json`。移动端抬头的收拢位置参考 `ProfileActivity` 的头像缩放与文字排版。生日滚轮和资料行跟随日夜配色，活动名称及个人二维码内容来自云湖。

扫码遮罩参照同一提交的 `CameraScanActivity.updateNormalBounds`；相册和闪光灯采用原版 `qr_gallery` 与 `qr_flashlight`。

本人二维码场景参考同一提交的 `QrShareView`、`QrCodeLayer` 和 `TelegramQRCodeWriter`，码点从中心向外展开，动画结束后释放绘制用的图像。复用 `plane_logo_plain.json`、`msg_qr_scan`、`msg_share`、`msg_download`。不包含依赖 Telegram 服务的付费消息、主题和临时码；Linux 分享和旧版 Android 保存分别由文件选择器和系统分享面板提供。

群看板入口使用 Telegram 的置顶条样式。现有云湖协议仅标记文本、Markdown 和 HTML；尚无可验证的 A2UI 看板样例，不把 HTML 当作卡片执行。若后续确认看板有 A2UI 格式，再复用聊天卡片的解析与渲染组件。

聊天文件夹参考同一 Android 提交的 `FiltersSetupActivity`、`FilterCreateActivity`、`FilterTabsView` 和 `DialogsActivity`，使用原件 `filters.json`、`filter_new.json`、`list_reorder`、`msg_actions`、`msg_edit`、`msg_delete` 和 `poll_add_*`。没有云湖归档、文件夹共享和 Premium 标签接口；本地设置不显示这些操作。

- 表情搜索沿用 Android `EmojiView` 和桌面 `EmojiListWidget` 的布局及原版资源：`msg_emoji_question`、`emoji_empty`、`emoji/emoji_search_input`。检索词独立取自 Unicode CLDR `release-48` 的中英文 `annotations` 和 `annotationsDerived`，按 `scripts/prepare_emoji_search.py` 生成，许可证随 `assets/emoji_search/` 分发。

## 本机备份

备份只含本机留存的记录，每个会话最多 1000 条、2 MiB，不含附件文件。单个备份的加密前大小上限为 16 MiB；聊天记录部分超过限制时不会生成不完整的备份。导入只更新本机数据，不补写服务器历史；已下载的同编号记录优先于导入记录。
设置的「关于云湖」沿用 Telegram `SettingsActivity` 帮助区的分组和图标；更新入口只打开 Yunhugram 发布页。原客户端的模型备案公示地址尚未确认，确认后再添加。

Android 锁定录音的暂停与试听参考固定提交的 `ChatActivityEnterView.RecordCircle` 和 `RecordedAudioPlayerView`，删除图标使用原版 `res/raw/chat_audio_record_delete_2.json`。云湖版本保留 AAC/M4A；Android 逐帧拼接续录片段。试听手柄按 `RecordedAudioPlayerView` 保留至少一秒与 30 dp 的选区；Android 在发送或续录时重封装所选 AAC 帧。Windows 录音参考固定版本的 `history_view_voice_record_bar.cpp`，锁定后点停止进入试听，继续录音直接应用裁剪。Windows Media Foundation 与 Android 原生封装共用同一套录音文件管理，均不重新编码。桌面录音条的完整转场仍需校正。
