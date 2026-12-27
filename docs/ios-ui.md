# RustDesk iOS 界面与交互规范

以 [CrossDesk iOS 源码 f844311](https://github.com/kunkundi/crossdesk/tree/f8443110e2cd05e10b8c59a7bf40c9ab00738f19/apps/ios/CrossDeskMobile) 为视觉和交互参照。下表的路径相对于该目录。先检查对应页面的布局、状态和手势，再用 RustDesk 现有数据与输入接口实现。同一功能只保留一套操作逻辑。保留 RustDesk 的品牌、权限、设备信息和特有入口，避免为匹配截图虚构在线状态或添加无效按钮。

| 范围 | CrossDesk 参照 | RustDesk 实现 |
| --- | --- | --- |
| 主题与组件 | `MobileTheme.swift` | [ios_design.dart](../flutter/lib/mobile/widgets/ios_design.dart)、[mobile_surface.dart](../flutter/lib/mobile/widgets/mobile_surface.dart) |
| 首页与设备 | `ContentView.swift` | `home_page.dart`、`connection_page.dart`、`peer_card.dart`、`peer_tab_page.dart`、`peers_view.dart` |
| 会话和键盘 | `RemoteSessionView.swift`、`Input/RemoteSystemKeyboard.swift` | `remote_page.dart`、[ios_session_keyboard.dart](../flutter/lib/mobile/widgets/ios_session_keyboard.dart) |
| 快捷键 | `Input/RemoteShortcutPanel.swift`、[RemoteShortcuts.swift](https://github.com/kunkundi/crossdesk/blob/f8443110e2cd05e10b8c59a7bf40c9ab00738f19/apps/ios/CrossDeskMobile/Input/RemoteShortcuts.swift#L106-L134) | `ios_session_keyboard.dart`、`session_actions.dart` |
| 悬浮鼠标 | `Input/VirtualMouseBar.swift` | [ios_mouse_bar.dart](../flutter/lib/mobile/widgets/ios_mouse_bar.dart)、`floating_mouse_widgets.dart` |
| 系统画中画 | [NativeMetalVideoView.swift](https://github.com/kunkundi/crossdesk/blob/f8443110e2cd05e10b8c59a7bf40c9ab00738f19/apps/ios/CrossDeskMobile/Rendering/NativeMetalVideoView.swift#L42-L203)、`RemoteSessionModel.swift` | [MobileSession.swift](../flutter/ios/Runner/MobileSession.swift)、`remote_page.dart`、`settings_page.dart`、`session_actions.dart` |

## 颜色与尺寸

「设置 → 主题模式」放在账号上方，依次为「跟随系统」「白色」「深色」。iOS 首次打开默认白色，切换后立即生效并保存。旧版空值按白色处理，原先用空值表示跟随系统的用户需重新选择一次。已保存的明确选择继续生效，管理员固定的选项只读。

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
- **会话**　远控画布留黑。显示、键盘、鼠标、聊天、更多从底部打开，面板避开系统安全区。键盘完全收起后恢复原有画布和鼠标布局。
- **键盘**　顶栏高 44。电脑键盘的两段选项高 36、圆角 6、间距 6，全高响应点击。快捷键分类用圆形端点的滑动选中背景。两种选择器分开使用。
- **快捷键**　手机每页三列两行，间隔 6、圆角 7，名称 15、组合键说明 11，页脚高 44。各分类高度保持一致。多页时可横滑或点箭头，单页隐藏翻页控件。切换分类回到第一页。

## 操作约定

1. 系统输入法上方保留可横滑的按键栏。左侧按钮标明切换目标。电脑键盘分「字母数字」「符号功能」。点键盘内的「…」进入快捷键，管理入口放在面板右下方。
2. 「常用」依次为复制、粘贴、剪切、全选、撤销、保存。macOS 使用 Cmd，Windows 和 Linux 使用 Ctrl，Linux 保留终端复制与粘贴。
3. 「按键」依次为 Esc、Tab、Enter、Backspace、Delete、Home、End、PageUp、PageDown、左、上、右、下和 F1 至 F12。共 25 个，手机显示 5 页。
4. 「系统」按远端平台选择组合键。Windows 安全选项须由 RustDesk 会话允许并支持，使用已有安全按键接口。「我的」复用本地已保存的快捷操作。
5. 在鼠标模式下开启虚拟鼠标、关闭摇杆并调出键盘后，显示 140 × 68 的紧凑鼠标。拖动柄移动控件，左右键负责按下和释放，滚轮区区分轻点与滚动。空闲透明度 55%，操作时 85%。取消手势或退出时释放按键。

## 系统画中画

- 在「设置 → 控制远程桌面 → 切换应用时进入画中画」设置。iOS 没有保存过该选项时默认开启，已有选择沿用。关闭后仍能从会话的「更多 → 进入小窗」手动打开。
- 远控首帧到达后准备 AVKit 播放层。画中画只显示远端视频，沿用 RustDesk 的解码回调，排除手机端键盘和工具栏。系统决定能否自动进入小窗。主画面下最多每秒更新一次备用视频层，小窗播放上限为每秒 12 帧，暂停后停止向该层送帧。
- 启动、继续播放和返回前台时请求新画面。停止或断开后清理待启动请求，断开时还要解除视频订阅并移除原生显示层。切换到其他应用后旁人仍可能看见桌面内容，需要保密时先关掉自动画中画。
- 真机验收时分别验证静止桌面和播放视频的桌面，覆盖切到其他应用、暂停与恢复、返回 RustDesk、关闭自动后手动启动、断开重连和 iPad 旋转。Windows 演示只验证入口、拖动与还原。

## 回归范围与验收

- `common.dart` 在 iOS 区分未选主题和明确选择跟随系统。`main.dart` 在固定主题下也更新系统亮度信息，保证切回跟随系统时能读到当前外观。`settings_page.dart` 与 `mobile_surface.dart` 复用分段控件，检查固定配置不可点击。将系统设置为深色，验证无偏好时为白色，分别选择三种模式并重启，只有跟随系统时应响应外观变化。
- `peer_card.dart`、`remote_page.dart`、`ios_mouse_bar.dart`、`ios_session_keyboard.dart` 和 `session_actions.dart` 从 `ios_design.dart` 读取当前主题色。切换后核对设备卡、远控面板、鼠标、键盘及快捷键编辑页的对比度。
- 首页和设备列表复用原有连接、扫码、搜索、收藏和设备菜单。`peer_tab_model.dart` 优先读取已保存或已固定的分组。无偏好时 iOS 默认打开收藏。
- `settings_page.dart` 保留 RustDesk 的网络、账号及权限选项。`toolbar.dart`、`gesture_help.dart`、`session_actions.dart` 将会话操作、手势说明和快捷键管理接到底部面板。只读、无键盘权限或会话已切换时不得向错误的远端发送按键。
- `model.dart` 按键盘和工具栏占用后的实际画布计算视口，结束会话时清空。检查展开、收起、旋转、缩放和指针位置。鼠标模式与触摸模式互切时不应出现双份控件。
- 在 `flutter/` 执行 `flutter test --no-pub test/mobile_home_test.dart test/session_actions_test.dart test/mobile_surface_test.dart test/floating_mouse_safe_area_test.dart`。检查窄屏、长标签、横屏和底部安全区。Windows 离线预览可核对布局与按键请求，原生输入法、系统材质、iPad 大屏布局及实际远控以真机验证为准。
