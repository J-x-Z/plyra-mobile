# Plyra Mobile

> [!IMPORTANT]
> **手机和电脑端仅支持 GNU/Linux（glibc）。Android/Linux（Bionic）版仍在开发中。** Plyra Mobile 是独立的桌面环境，无法作为 Android 主题、启动器或 APK 安装。

[English](README.md)　·　[在 YouTube Shorts 观看演示](https://youtube.com/shorts/9mCbA33zGRs)　·　[在开发机上预览](#在开发机上预览)　·　[电脑端无边画布](#电脑端无边画布)　·　[量子模拟壁纸](#启用量子模拟壁纸)

Plyra Mobile 是为触摸操作设计的 Linux 桌面。玻璃磁贴从上往下排满一列，再向右延伸。手指向左滑，就能看到右侧的应用。部分磁贴可以直接翻面，查看信息或使用小工具。电脑端可以从二维平铺画布上随时调出同一套磁贴。

<p align="center">
  <img src="docs/screens/zh-CN-lock.jpg" width="23%" alt="动态丝束锁屏">
  <img src="docs/screens/zh-CN-start.jpg" width="23%" alt="岚光壁纸与玻璃磁贴">
  <img src="docs/screens/zh-CN-command.jpg" width="23%" alt="用软键盘输入 fastfetch 后的终端">
  <img src="docs/screens/zh-CN-ink.jpg" width="23%" alt="墨潮壁纸与 14 个模拟量子比特">
</p>

## 桌面导览

滑动解锁，打开天气，回到主页，再用终端执行 `fastfetch`。从底边中央上滑进入后台概览，将天气切回前台，随后关闭全部任务。回到主页后向左划，浏览右侧磁贴，下拉快捷面板，进入设置，把壁纸从**岚光**切到**墨潮**。

上方截图来自 Apple 芯片 Mac，通过 Metal 渲染。终端执行本机命令，所以输出会显示开发机的信息。天气数据来自 [Open-Meteo](https://open-meteo.com/) 和 [GeoNames](https://www.geonames.org/)，遵循 [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)。

## 在开发机上预览

手机端面向 **ARM64 GNU/Linux（glibc）、Wayland 和 Vulkan**。源码预览会在当前桌面打开一个窗口，保留现有的登录会话、桌面和启动配置。

开发机可以使用搭载 glibc 的 ARM64 或 x86-64 GNU/Linux，也可以使用 Apple 芯片 Mac。请准备 [Godot 4.8](https://godotengine.org/)、Python 3.11 或更新版本，以及能用 `cc` 调用的 C 编译器。Linux 上建议先安装中文字体。用普通用户运行以下命令。

```sh
git clone https://github.com/J-x-Z/plyra-mobile.git
cd plyra-mobile
python3 tools/mobile/preview.py --handheld
```

- 如果 `godot` 不在 `PATH` 中，将环境变量 `GODOT` 设为可执行文件的绝对路径。只预览界面时可加 `--no-terminal`，无需 C 编译器。
- 首次启动默认使用简体中文。点齿轮进入**设置 → 语言与键盘 → 语言 / Language** 即可切换。偏好保存在 Godot 的 `PlyraMobilePreview` 用户目录。
- 终端会以当前用户的权限运行本机 Shell。要执行截图中的命令，请另行安装 `fastfetch`。快速预览默认使用英文键盘，中文候选词转换需要单独构建 [Rime 原生组件及词库](prototypes/mobile-shell/assets/ime-rime/)。
- 如需保留构建结果，加上 `--output build/preview`，再运行 `./build/preview/start-mobile`。每次构建请指定新目录。启动时仍需要 Godot。

### 在 GNU/Linux 上构建手机版

桌面和键盘运行在 Wayland 会话中。加上 `--handheld --linux-apps` 可识别已安装的桌面应用。需要 Plyra 接收会话通知时，再加 `--notifications`。已有其他通知服务时，Plyra 会保留它。

中文输入使用 Godot 4.8.0 和对应处理器架构的 Rime 1.17.0 原生组件。请使用可信构建提供的 v2 清单及其 SHA-256 摘要，目录内应包含 `receipt.json`、`ime-native/` 和 `ime-prebuilt/`。打包工具会核对原生库和词表，将复制后的词表设为只读，保留原文件。运行所需的共享库由系统提供，仓库不含 Rime 原生二进制文件。

```sh
python3 tools/mobile/preview.py --handheld --output build/phone \
  --linux-ime "$RIME_DIR" --linux-ime-sha256 "$RIME_RECEIPT_SHA256"
```

收到兼容显示服务的熄屏回执后，Plyra 会暂停壁纸更新和性能采样。锁屏期间隐藏通知正文，唤醒手势与下一次点按分开处理。实际熄屏和唤醒能力取决于设备的系统会话。

### 电脑端无边画布

运行 `python3 tools/mobile/preview.py --desktop`，进入空白平铺桌面。点左上角「开始」，或单独按下再松开 **Win**。打开几个应用，点顶栏「概览」或按 **Win+Tab**。把窗口拖到另一个窗口旁边就能排成一行，拖到远处就会单独成组。也可以先在概览里点空地，再打开新应用，窗口就从那里开始排布。

| 操作 | 控件 |
| --- | --- |
| 横向浏览磁贴或平移桌面 | Shift + 滚轮 |
| 翻转支持交互的磁贴 | 指向磁贴并滚动滚轮 |
| 切换平铺与概览 | Win+Tab 或 Win+O |
| 在概览里平移、缩放 | 拖动空地，滚轮围绕指针缩放 |
| 查看全部、选择窗口、进入窗口 | Home、方向键、回车 |
| 取消拖动或离开概览 | Esc |
| 切换到相邻窗口、移动窗口 | Win + 方向键、Win+Shift + 方向键 |
| 打开终端、搜索 | Win+T、Win+空格 |

如果宿主桌面占用了 Win 键，运行 `PLYRA_DESKTOP_F12=1 python3 tools/mobile/preview.py --desktop`，用 F12 代替 Win。画布会保存窗口布局，恢复布局时不会重启终端进程。每个工作区最多容纳 32 个 Plyra 窗口。

- **选择布局。** GNU/Linux 默认使用 `--auto`，按屏幕尺寸、方向和缩放选择布局。手机布局可用 `--handheld`。电脑和自动布局共用 `PlyraMobileDesktopPreview` 配置目录，启动脚本为 `start-desktop`。两种布局都可加 `--quantum`。
- **运行 Linux 应用。** 在 GNU/Linux 上加 `--linux-apps`，需要 Cargo 及 Wayland、Pixman 和 xkbcommon 开发库。桥接服务最多容纳 8 个连接。从宿主桌面直接启动的窗口仍在宿主概览中管理。
- **使用多屏。** 独立会话为每块屏幕提供一张画布，开始菜单跟随指针所在的屏幕。普通窗口预览由宿主管理显示器、锁屏和电源。

### 独立 Wayland 会话

[Plyra 合成器](tools/mobile/direct/)通过 DRM 和 libinput 直接管理显示与输入，无需 Niri。除上文的应用桥接依赖外，构建还需要 Make、pkg-config、Wayland 扫描器、包含 FIFO v1 的 Wayland 协议包，以及 wlroots 0.20、Wayland 服务端、xkbcommon、libinput 和 json-c 开发库。

```sh
python3 tools/mobile/preview.py --desktop --standalone --linux-apps --output build/seat
```

这条命令只生成安装包，保留当前登录设置。包内有 Godot、合成器和[会话入口](tools/mobile/desktop-session/plyra-mobile.desktop)，入口按 `/opt/plyra-mobile/standalone` 安装路径编写。安装后通过显示管理器以普通用户身份启动。会话需要 systemd/logind、swaylock 和 swayidle，托盘需要 Python D-Bus 与 PyGObject。X11 应用可通过 Xwayland 和 xwayland-satellite 运行。可在 `/etc/plyra-mobile/outputs.json` 中按显示接口指定位置、缩放和主屏。

### 启用量子模拟壁纸

安装带标准库与 LLVM 后端的 [AetherLang 0.3.2 或 0.3.3](https://github.com/J-x-Z/AetherLang) SDK，确认可以从 `PATH` 调用 `aethc`。预览工具支持在 ARM64 和 x86-64 GNU/Linux（glibc）以及 Apple 芯片 Mac 上从源码构建两个原生扩展。

```sh
python3 tools/mobile/preview.py --handheld --quantum
```

打开 **设置 → 壁纸 → Aether Veil**，点封面即可切换。想先看看动态效果，可以进入「预览」，左右滑动挑选，再点「应用壁纸」。完整构建共可选择 **26 张壁纸**。

<p>
  <img src="prototypes/mobile-shell/assets/backgrounds/aether/roses.jpg" width="23%" alt="花信">
  <img src="prototypes/mobile-shell/assets/backgrounds/aether/pelagia.jpg" width="23%" alt="浮灯">
  <img src="prototypes/mobile-shell/assets/backgrounds/aether/taiji.jpg" width="23%" alt="两仪">
  <img src="prototypes/mobile-shell/assets/backgrounds/aether/strata.jpg" width="23%" alt="千岫">
</p>

[Aether Veil 0.6.0](https://github.com/J-x-Z/AetherVeil/tree/v0.6.0/plyra) 新增 20 张动态壁纸。[本地量子模拟](third_party/aether-veil/field/)负责驱动场，[Godot 着色器](prototypes/mobile-shell/shaders/aether/)实时绘制画面。粒子与线条场景使用 8 个模拟量子比特，另 6 张光影壁纸使用 14 个。上图截取自实际渲染帧。

**Plyra** 分组保留 4 张常规壁纸以及两个项目共有的「岚光」「墨潮」。后两张可以在预览中调节 **4 至 14 个模拟量子比特**。[采样器](prototypes/mobile-shell/scripts/veil_field.gd)在间隔 125 毫秒的采样点之间插值。所有量子模拟都在本机普通处理器上运行。

普通构建提供 4 张常规壁纸。使用 AetherLang 0.3.0 加 `--quantum` 可额外启用「岚光」「墨潮」。如果所选壁纸的扩展缺失或校验失败，桌面暂时显示「流光」，下次启动兼容版本时恢复原来的选择。

## 手势与实现

| 手势 | 操作 |
| --- | --- |
| 长按并拖动磁贴 | 调整主页布局 |
| 在支持翻面的磁贴上短距离上下滑动 | 查看信息或操作小工具 |
| 在主页从底边中央的左侧或右侧上滑 | 搜索应用 |
| 从屏幕左右边缘向内滑，箭头完全亮起后松手 | 先收起键盘或返回上一层。滑回边缘可取消 |
| 应用内轻点底边中央 | 回到主页 |
| 从底边中央上滑 | 打开后台概览 |
| 在概览中横滑，再点选卡片 | 切换任务，将选中的应用移到最前面 |
| 从顶部状态栏下拉 | 查看状态、编辑快捷控件或进入设置 |

[Godot 与 GDScript](prototypes/mobile-shell/)负责界面、触摸输入和动效，手机端通过 Vulkan 渲染。终端由 [C 编写的 PTY 适配器和 libvterm](tools/mobile/terminal/)驱动。[Rust 与 Smithay 编写的辅助程序](tools/mobile/wayland-view/)让独立 Wayland 应用在现有会话中运行。使用 `--linux-apps` 可以构建这个可选组件。快速预览可运行内置应用，不会配置蜂窝网络、摄像头或电源管理。

**手机端系统级锁屏仍在开发。** 滑动解锁和可选的本地 PIN 仅保护 Plyra 界面，系统会话仍需由操作系统锁定。ARM64 上加 `--pin` 可构建本地 PIN 组件，需要 AetherLang SDK，Linux 上还需要 OpenSSL 开发库。**生物电解锁尚未实装。** 公开版默认关闭实验性波形预览，不进行生物身份识别。研究参考为 IEEE《移动计算汇刊》2024 年 1 月刊论文 [*Touchscreens Can Reveal User Identity: Capacitive Plethysmogram-Based Biometrics*](https://doi.org/10.1109/TMC.2022.3214846)。

## 作品与源码核验

预览图、Aether Veil 封面、量子模拟壁纸及其高画质玻璃磁贴都带有固定的 [FileVeil](https://github.com/J-x-Z/fileveil) 作品标识，不包含用户或设备信息，也不会写入个人照片。本版源码由[签名清单](provenance/source-catalog.toml)覆盖，可用[发布公钥](provenance/release-key.json)核验[签名凭证](provenance/source-catalog.evidence.json)。许可条款保持不变。

## 设计参考与许可

- 磁贴布局参考 [Windows 10 与 Windows 10 Mobile 的开始屏幕](https://learn.microsoft.com/en-us/windows/uwp/launch-resume/live-tile-icons)。后台概览与快捷面板参考 [Samsung One UI](https://developer.samsung.com/one-ui)。
- 玻璃材质参考 [Apple 公开设计资源](https://developer.apple.com/design/resources/)。解锁时丝束散开的动效灵感来自 [Bungie《命运 2》的缚丝](https://www.bungie.net/7/en/News/Article/inside-strand)，由 Plyra 自己的着色器实时绘制。
- 辅助开发使用了 GPT-6 Astra、GPT-6.2 Astra、Gemini 和 GPT-6.3 Astra。

Plyra Mobile 采用 [GPL-3.0-only](LICENSE) 许可。随附组件各自保留原有许可，详见 [Aether Veil](third_party/aether-veil/LICENSE)、[Smithay](third_party/smithay/LICENSE.txt)、[libvterm](tools/mobile/terminal/vendor/libvterm/LICENSE)、[DejaVu Sans Mono](prototypes/mobile-shell/assets/terminal-fonts/LICENSE.txt)、[Rime 与雾凇拼音](prototypes/mobile-shell/assets/ime-rime/licenses/)和 [AetherLang](prototypes/mobile-shell/native/field/AetherLang-LICENSE)。
