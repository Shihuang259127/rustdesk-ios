# RustDesk iOS 界面与交互规范

以 [CrossDesk iOS 源码 f844311](https://github.com/kunkundi/crossdesk/tree/f8443110e2cd05e10b8c59a7bf40c9ab00738f19/apps/ios/CrossDeskMobile) 为视觉和交互参照。下表的路径相对于该目录。先检查对应页面的布局、状态和手势，再用 RustDesk 现有数据与输入接口实现。同一功能只保留一套操作逻辑。保留 RustDesk 的品牌、权限、设备信息和特有入口，避免为匹配截图虚构在线状态或添加无效按钮。

| 范围 | CrossDesk 参照 | RustDesk 实现 |
| --- | --- | --- |
| 主题与组件 | `MobileTheme.swift` | [ios_design.dart](../flutter/lib/mobile/widgets/ios_design.dart)、[mobile_surface.dart](../flutter/lib/mobile/widgets/mobile_surface.dart) |
| 首页与设备 | `ContentView.swift` | `home_page.dart`、`connection_page.dart`、`peer_card.dart`、`peer_tab_page.dart`、`peers_view.dart` |
| 会话和键盘 | `RemoteSessionView.swift`、`Input/RemoteSystemKeyboard.swift` | `remote_page.dart`、[ios_session_keyboard.dart](../flutter/lib/mobile/widgets/ios_session_keyboard.dart) |
| 快捷键 | `Input/RemoteShortcutPanel.swift`、[RemoteShortcuts.swift](https://github.com/kunkundi/crossdesk/blob/f8443110e2cd05e10b8c59a7bf40c9ab00738f19/apps/ios/CrossDeskMobile/Input/RemoteShortcuts.swift#L106-L134) | [ios_shortcut_manager.dart](../flutter/lib/mobile/widgets/ios_shortcut_manager.dart)、[ios_shortcuts.dart](../flutter/lib/mobile/widgets/ios_shortcuts.dart)、`ios_session_keyboard.dart` |
| 悬浮鼠标 | `Input/VirtualMouseBar.swift` | [ios_mouse_bar.dart](../flutter/lib/mobile/widgets/ios_mouse_bar.dart)、`floating_mouse_widgets.dart` |
| 系统画中画 | [NativeMetalVideoView.swift](https://github.com/kunkundi/crossdesk/blob/f8443110e2cd05e10b8c59a7bf40c9ab00738f19/apps/ios/CrossDeskMobile/Rendering/NativeMetalVideoView.swift#L42-L203)、`RemoteSessionModel.swift` | [MobileSession.swift](../flutter/ios/Runner/MobileSession.swift)、`remote_page.dart`、`settings_page.dart`、`session_actions.dart` |

## 颜色与尺寸

「主题模式」位于「设置 → 常规」第一行，在「语言」之前。右侧显示当前模式，点击后从底部选择「跟随系统」「白色」「深色」。iOS 首次打开默认白色，切换后立即生效并保存。旧版空值按白色处理，原先用空值表示跟随系统的用户需重新选择一次。已保存的明确选择继续生效，管理员固定的选项只读。

颜色和共用尺寸集中在 `ios_design.dart`。尺寸使用 Flutter 逻辑像素。白色主题使用浅灰底、白色卡片和蓝色主操作，深色主题保留蓝灰配色。设备卡片按平台使用 `iosPeerGradient`。在线状态、系统开关、断开操作保留语义色。远端画面保持原色。

| 用途 | 浅色 | 深色 |
| --- | --- | --- |
| 页面 | `#F2F2F7` | `#10171E` |
| 卡片 | `#FFFFFF` | `#1B252F` |
| 输入框 | `#F2F2F7` | `#25323F` |
| 正文 | `#151518` | `#EDF3F8` |
| 辅助文字 | `#686870` | `#AFBDCA` |
| 强调色 | `#2267CA` | `#A2C9E6` |
| 主操作 | `#3567C9` | `#315675` |
| 键盘底色 | `#D1D1D6` | `#141D25` |
| 字符键 | `#FFFFFF` | `#3B4B5A` |
| 功能键 | `#AEAEB2` | `#293846` |
| 快捷键卡片 | `#F2F2F7` | `#263543` |

- **首页**　两侧留白 20，连接卡片圆角 20、内边距 18。标题 20 加粗，「仅观看」靠右。输入框和连接按钮高 54、圆角 12、间隔 10。按钮宽 96，屏宽小于 375 时缩为 74。设备卡片圆角 14，标题和 ID 分两行。
- **会话**　远控画布留黑。控制电脑时，半透明 Dock 依次显示键盘、Enter、语音、Tab、更多。仅观看时隐藏输入功能。「更多」保留显示、鼠标与手势、会话工具和远程控制操作，按会话能力和权限展示。面板避开系统安全区。为常用操作留出空间，`flutter/lib/mobile/pages/remote_page.dart` 将聊天、备注和复制指纹收进「更多 → 会话工具」，沿用原有会话聊天窗口和快捷键。iOS 的录屏回调直接返回，菜单不显示无效的录屏入口。键盘完全收起后恢复原有画布和鼠标布局。
- **键盘**　顶栏高 44。电脑键盘的两段选项高 36、圆角 6、间距 6，全高响应点击。快捷键分类用圆形端点的滑动选中背景。两种选择器分开使用。
- **快捷键**　手机每页三列两行，间隔 6、圆角 7，名称 15、组合键说明 11，页脚高 44。各分类高度保持一致。多页时可横滑或点箭头，单页隐藏翻页控件。切换分类回到第一页。

## 操作约定

1. 系统输入法上方保留可横滑的按键栏。左侧按钮标明切换目标。电脑键盘分「字母数字」「符号功能」。竖屏点键盘内的「…」，横屏点右侧面板的「快捷键」，管理入口放在面板右下方。
2. 「常用」依次为复制、粘贴、剪切、全选、撤销、保存。macOS 使用 Cmd，Windows 和 Linux 使用 Ctrl，Linux 保留终端复制与粘贴。
3. 「按键」依次为 Esc、Tab、Enter、Backspace、Delete、Home、End、PageUp、PageDown、左、上、右、下和 F1 至 F12。共 25 个，手机显示 5 页。
4. 「系统」按远端平台选择组合键。Windows 安全选项须由 RustDesk 会话允许并支持，使用已有安全按键接口。「我的」显示当前平台的自定义组合键，保留固定工具栏和语音输入入口。
5. 在鼠标模式下开启虚拟鼠标、关闭摇杆并调出键盘后，显示 140 × 68 的紧凑鼠标。拖动柄移动控件，左右键负责按下和释放，滚轮区区分轻点与滚动。空闲透明度 55%，操作时 85%。取消手势或退出时释放按键。

## 快捷输入

选中电脑上的输入框，轻点蓝色麦克风开始听写，点红色停止键结束。也可以按住说话，松手停止。收起后只显示 Home，其他区域可继续操作远程桌面。实时听写中手动滑动收起会先等待听写完成。Dock 只有一页。Enter 和 Tab 先等待听写完成，再发送对应按键。

- 竖屏从左到右排列。左滑收至左下角，右滑收至右下角。轻点 Home 或朝相反方向滑动恢复。
- 横屏默认只显示右侧 Dock，从上到下排列。上滑收至右上角，下滑收至右下角。轻点 Home 或朝相反方向滑动恢复。点键盘才打开右侧电脑键盘。电脑键盘与快捷键共用右侧面板，工具栏提供切换、Tab、听写和收起。固定工具栏收起后，常用按键留在右侧。
- 连续 5 秒未操作 Dock 自动收起，横竖屏分别记住上一次的位置，初始位置为左下角和右上角。手指按住、听写中、进入更多菜单、显示或鼠标面板时暂停计时。开启无障碍导航时仅手动收起。
- 选择「系统键盘」时，iPhone 输入法仍在底部。旋转屏幕保留已选面板，屏幕方向本身不触发键盘切换。
- `mobile_surface.dart` 以 Flutter 绘制磨砂背景、跟手高光和收缩动画。启用「减弱动态效果」时直接切换状态。回归检查按住、横竖滑动、自动收起、反向展开、空白区域点击和仅观看权限。

- 默认实时输入。只发送连续两次识别结果中相同的新增部分，停顿约 650 毫秒也会发送当前文字。停止时等待最终结果。点 Tab 或 Enter 会先完成听写，再按键。不会主动回车。
- 「设置 → 控制远程桌面 → 实时听写」关闭后恢复原来的预览确认模式，可修改文字后手动发送。
- 客户端沿用本机识别和 RustDesk 文本输入通道。断线、失去权限、切后台时取消听写，丢弃尚未发送的文字。已输入的内容不会被自动删除。若识别器改写已输入的部分，停止听写并提示用户核对。迟迟收不到最终结果时保留最近的文字，取消排队中的按键。
- 真机需验证本机识别可用性、麦克风权限、前后台切换以及远端输入框实际收到的文字和按键顺序。

## 锁定画布与双指滚动

在「显示 → 锁定画布」里可以固定手机上远程桌面的缩放比例和位置。「显示悬浮锁」默认关闭。开启后，远控画面左侧中间会出现半透明小锁，点一下就能锁定或解锁。关闭只隐藏按钮，当前锁定状态不变，仍可从「显示」里解锁。

控制电脑时，先把指针移到要滚动的区域。锁定后，双指上下、左右滑动会滚动该区域，斜滑可同时滚动两轴。横向滚动需要该区域有可横向滚动的内容。解锁后双指恢复平移和缩放画布。单指操作和三指滚轮保持原样。

- `flutter/lib/mobile/pages/remote_page.dart` 在 iOS 远控「显示」面板中设置悬浮锁的可见性，用本机选项 `ios-show-floating-canvas-lock` 记住选择。仅在开启且收到首帧后显示按钮，复用画布锁定操作并监听同一份锁定状态。隐藏底栏或使用键盘时仍可切换。
- `flutter/lib/mobile/widgets/mobile_surface.dart` 将 36 点的锁放在安全区域内，点击范围为 48 × 48 点。`flutter/test/mobile_surface_test.dart` 验证横屏避让、开关状态、点击不会传到后面的桌面，以及按钮外仍可操作。
- `flutter/lib/common/widgets/remote_input.dart` 在 iOS 锁定远控画布时识别双指同向移动，过滤捏合时的反向抖动和抬指余动。保留特殊拖拽、相机、远控 Android 和解锁手势原路径。
- `flutter/lib/models/input_model.dart` 检查控制权限和仅观看状态，复用现有触控板事件及方向过滤，向电脑发送两轴滚动量。没有修改电脑端或通信协议。
- `flutter/lib/mobile/pages/remote_page.dart` 将当前锁定状态传给 `flutter/lib/mobile/widgets/gesture_help.dart`，让鼠标和触屏模式的手势说明与当前操作一致。
- `flutter/test/locked_canvas_scroll_test.dart` 用双指触摸事件检查滚动方向、画布位置、缩放、捏合、解锁和禁止输入的场景。真机验收时分别在长网页和宽表格中检查滚动方向与速度。

## 键盘切换与快捷键管理

- 键盘的快捷键面板中，点「管理与自定义」打开整页管理。常用栏默认有 Esc、Tab、复制、粘贴、F1、F2。点上箭头调整顺序，点「移除」只取消固定。下方列表可重新添加。点「新建」填写名称，选择远端系统、主键和修饰键，预览组合后保存。点「完成」返回会话。
- 每个远端平台最多固定 8 项、保存 16 项自定义组合。手机本地配置 `ios-keyboard-shortcuts` 保存名称、按键和顺序。首次读取时沿用旧设置里合法的组合，保留原有悬浮按钮和画中画配置。编辑期间不向远端发送文本或硬件按键。
- `remote_page.dart` 保留同一个输入框，由键盘面板统一为输入法留出位置，避免页面和面板重复缩小画布。切到电脑键盘或快捷键时先绘制替代面板，再释放输入法焦点。编辑快捷键时隔离远控焦点，返回会话后恢复。
- `ios_session_keyboard.dart` 按屏宽和方向记录停靠输入法高度。从底部面板切回输入法时暂时保留原面板并禁止点按，输入法就位后撤下。从右侧面板切换时先归还画布宽度。若使用外接键盘且没有停靠输入法，短暂等待后仅显示工具栏。常用栏和分类面板使用同一份按键配置及发送逻辑。
- `ios_shortcut_manager.dart` 负责本地编辑，`ios_shortcuts.dart` 负责平台预设、校验、排序和旧配置读取。`session_actions.dart` 保留原悬浮按钮编辑器，移除已被整页管理替代的 iOS 三行表单，补充 Insert、PageUp 和 PageDown 的键码映射。
- 回归时在「按键」翻到第二页，来回切换系统键盘、电脑键盘和快捷键，核对页码、输入焦点、画布高度。新建并固定「另存为」，确认远端未收到名称，重新连接后核对顺序，再分别从常用栏和「我的」触发同一组合。真机另测中文候选词、第三方输入法、横竖屏和 iPad 外接键盘。

## 断开重连与中文输入

- `flutter/lib/mobile/pages/connection_page.dart` 在 iOS 上停用 ID 输入框的设备建议和对应的预加载，避免遮挡最近访问。远控时旋转屏幕，后台首页不再重复写入相同的 ID，避免重置选区并触发构建报错。保留 ID 格式化、清除、连接和下方设备卡片。
- `flutter/lib/common.dart` 在 iOS 进入连接流程前释放首页输入焦点，避免首页键盘带进远控。中文系统的浅色和深色主题按地区显式指定苹方备用字体。此项用于缓解中文错字，Windows 预览无法验证 iOS 的字形渲染。
- `flutter/lib/mobile/pages/remote_page.dart` 在远控和返回前台时隐藏系统状态栏，离开时恢复。切换输入法时保留远控键盘面板，按需重新连接系统输入。断开时清理焦点、延迟任务和编辑状态，iOS 仅请求一次原生会话关闭，避免重复关闭复用同一 ID 的连接。其他平台沿用原有按键发送方式。
- `flutter/lib/mobile/widgets/ios_remote_text.dart` 监听输入法标记范围，只发送已确认的文字。单个汉字通过既有文本通道发送。退格按完整字符计算，切换输入法清空整个编辑缓存时不回删远端整段文字。
- `flutter/test/mobile_home_test.dart` 检查首页输入、分段选词、仅候选范围变化、退格和重置。真机复测时在输入拼音期间切换系统和第三方输入法，确认状态栏、快捷栏和电脑实收文字。断开回首页检查中文，重连同一台电脑后再次输入，检查没有重复输入、误删或串到上一会话。

## 系统画中画

- 在「设置 → 控制远程桌面 → 切换应用时进入画中画」设置。iOS 没有保存过该选项时默认开启，已有选择沿用。开启时手动入口在「更多 → 会话工具 → 进入小窗」，关闭后移到「更多 → 进入小窗」。
- 远控首帧到达后准备 AVKit 播放层。画中画只显示远端视频，沿用 RustDesk 的解码回调，排除手机端键盘和工具栏。系统决定能否自动进入小窗。主画面下最多每秒更新一次备用视频层，小窗播放上限为每秒 12 帧，暂停后停止向该层送帧。
- 启动、继续播放和返回前台时请求新画面。停止或断开后清理待启动请求，断开时还要解除视频订阅并移除原生显示层。切换到其他应用后旁人仍可能看见桌面内容，需要保密时先关掉自动画中画。
- 在其他应用上方点小窗的 ×，关闭预览，保留会话，返回 RustDesk 前暂停自动弹窗。点恢复全屏、切回 RustDesk 或把小窗暂时拖到屏幕边缘，均不主动断开。要结束会话，请选「更多 → 断开连接」。
- `flutter/ios/Runner/MobileSession.swift` 区分恢复界面和后台停止画中画。系统的停止回调不提供具体关闭原因，后台被系统关闭时也按关闭小窗处理。只暂停本次自动弹窗，回到前台恢复原来的设置。
- `flutter/lib/mobile/pages/remote_page.dart` 接收当前连接的关窗事件，回到前台时触发恢复。重连或退出会话后丢弃旧回调。手动小窗关闭时即使已销毁原生预览，也能通过前台事件恢复视频。
- `flutter/lib/mobile/ios_pip_video.dart` 通过已有的显示器订阅接口请求暂停当前连接的视频，回来后重新订阅当前显示器并刷新。仅在对端支持多显示器订阅时发出此请求，旧端只在返回时刷新。不暂停音频和其他会话。iOS 可能挂起应用，掉线仍走 RustDesk 原有重试流程。
- `flutter/test/ios_pip_video_test.dart` 覆盖重复通知、快速切回、显示器选择、重连和旧端兼容。真机需分别在自动和手动小窗中测试 × 与恢复全屏，观察电脑端发送速率和返回后的首帧，并验证下次切到后台是否遵循用户的自动画中画设置。
- 真机验收时分别验证静止桌面和播放视频的桌面，覆盖切到其他应用、暂停与恢复、返回 RustDesk、关闭自动后手动启动、断开重连和 iPad 旋转。Windows 演示只验证入口、拖动与还原。

## 回归范围与验收

- `common.dart` 在 iOS 区分未选主题和明确选择跟随系统。`main.dart` 在固定主题下也更新系统亮度信息，保证切回跟随系统时能读到当前外观。`settings_page.dart` 用单行入口打开主题选择面板，检查取消不改值、固定配置不可点击。将系统设置为深色，验证无偏好时为白色，分别选择三种模式并重启，只有跟随系统时应响应外观变化。
- `peer_card.dart`、`remote_page.dart`、`ios_mouse_bar.dart`、`ios_session_keyboard.dart` 和 `ios_shortcut_manager.dart` 从 `ios_design.dart` 读取当前主题色。切换后核对设备卡、远控面板、鼠标、键盘及快捷键编辑页的对比度。
- 首页和设备列表复用原有连接、扫码、搜索、收藏和设备菜单。`peer_tab_model.dart` 优先读取已保存或已固定的分组。无偏好时 iOS 默认打开收藏。
- `settings_page.dart` 保留网络、账号及权限选项。iOS 设置首组上方留 8，后续组上方留 16，使用单色图标和细分隔线。显示设置、P2P、键盘快捷键、关于和扫码页的导航栏跟随设置页明暗配色，`scan_page.dart` 的相册、闪光灯和切换摄像头图标随导航栏切换前景色。`toolbar.dart`、`gesture_help.dart` 将会话操作和手势说明接到底部面板。只读、无键盘权限或会话已切换时不得向错误的远端发送按键。
- `model.dart` 按键盘和工具栏占用后的实际画布计算视口，结束会话时清空。检查展开、收起、旋转、缩放和指针位置。鼠标模式与触摸模式互切时不应出现双份控件。
- 在 `flutter/` 执行 `flutter test --no-pub test/mobile_home_test.dart test/session_actions_test.dart test/mobile_surface_test.dart test/floating_mouse_safe_area_test.dart`。检查窄屏、长标签、横屏和底部安全区。Windows 离线预览可核对布局与按键请求，原生输入法、系统材质、iPad 大屏布局及实际远控以真机验证为准。
