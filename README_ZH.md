# GroovyBox

<p align="center">
  <img src="assets/images/icon-padded.png" width="120" alt="GroovyBox Logo">
</p>

<p align="center">
  <b>跨平台音乐播放器——连接你的自建曲库、流媒体与本地音乐</b>
</p>

<p align="center">
  <a href="LICENSE.txt"><img src="https://img.shields.io/badge/license-GPL--3.0-blue" alt="License"></a>
</p>

<p align="center">
  <a href="README.md">English</a> · 简体中文
</p>

---

GroovyBox 是一款基于 Flutter 构建的音乐播放器，将你的 **OpenSubsonic** 服务器（Navidrome、Jellyfin、Gonic、Airsonic）、**Jellyfin**、**Apple Music**、**网易云音乐** 以及 **本地音频文件** 汇聚在同一个简洁流畅的界面中。所有曲目信息、歌词、缓存数据与播放历史都保存在本地 SQLite 数据库中，即使离线或更换音源，你的曲库与记录也始终属于你。

没有强制的初始化门槛：打开 GroovyBox 即可直接进入曲库，随时按需创建本地文件曲库或连接音乐服务器。

<p align="center">
  <img src="docs/images/now-playing.png" width="760" alt="GroovyBox 正在播放界面">
</p>

---

## 目录

- [功能特性](#功能特性)
- [快速开始](#快速开始)
- [技术栈](#技术栈)
- [贡献](#贡献)
- [许可证](#许可证)

---

## 功能特性

### 多音源与统一本地曲库

| 音源 | 说明 |
|------|------|
| **OpenSubsonic** | 支持 Navidrome、Jellyfin、Gonic、Airsonic 等兼容服务器，使用加盐令牌认证 |
| **Jellyfin** | 原生 Jellyfin 登录、曲库浏览与相似歌曲推荐 |
| **Apple Music** | 浏览个人精选、最近播放与电台，在 macOS 14+ 和 iOS 15+ 上通过系统 `ApplicationMusicPlayer` 原生播放，并可任意选择 Apple Music 歌曲或专辑创建专属无限电台。需要有效的 Apple Music 订阅；Android 上还需安装 Apple Music 应用并登录 |
| **网易云音乐** | 连接自托管的 [NeteaseCloudMusicApiEnhanced](https://github.com/NeteaseCloudMusicApiEnhanced/api-enhanced) 服务，支持扫码登录、每日推荐、红心歌单与曲库搜索 |
| **本地音频** | 在平台允许时选择文件夹（否则保存在应用内部存储）创建本地文件曲库，再向其中添加歌曲；自动解析内嵌标签、封面与歌词并纳入统一曲库 |

不同服务器中的同一首歌曲会自动关联到同一个曲目记录，即使移除或更换音源，你的歌词与播放历史依然完整保留。

### 播放体验与智能随机

- **流畅队列与控制**：直观可见的随机队列重排、系统媒体中心集成（锁屏、通知栏、耳机按键），以及完整播放器键盘快捷键（`Space`、`Escape`、方向键、`Shift+方向键`、`L`）
- **无限播放**：队列播放完毕后自动向当前音源请求相似歌曲并续播
- **首选曲库与跨源回退**：可指定首选播放曲库；当某个音源的曲目不可用或仅限试听时，自动从其他已连接曲库查找完整版本播放
- **智能随机**：结合红心收藏、播放历史与推荐歌单生成混音队列，智能错开相同歌手，并按流派与心情分组展示

### 同步歌词与翻译

- **Apple Music 风格歌词**：逐行高亮与平滑滚动，点击任意歌词即可跳转播放，查看歌词时自动保持屏幕常亮
- **多源歌词解析**：自动从网易云、[LRCLIB](https://lrclib.net)、Apple Music 与本地文件标签匹配最佳时间轴歌词
- **罗马音与翻译**：支持本地词典注音（罗马音）及通过 Solar Network 提供的 AI 逐行翻译，结果本地缓存，离线播放同样即时呈现

### 离线优先与下载

- **离线下载**：支持下载单曲、整张专辑或歌单到本地，断网或断开服务器后仍可离线播放
- **自动响应缓存**：离线时自动展示已缓存的曲库页面并给出清晰的状态提示

### 界面设计与个性化

- **动态取色**：自动从当前播放歌曲的专辑封面提取主题色，让整个界面随音乐变化
- **卡片语言**：悬浮的底部导航胶囊与平滑展开的播放栏，搭配清晰易读的纯色卡片
- **可定制探索页与听歌统计**：自由折叠或排序探索页栏目、置顶歌单，并查看总播放次数、累计听歌时长、最常播放歌曲与歌手统计
- **双语支持**：内置简体中文与 English

---

## 快速开始

### 首次使用

打开 GroovyBox 后，你可以创建本地文件曲库，或连接任意音源：

- **本地文件**：在平台允许时选择文件夹创建曲库，或让 GroovyBox 保存在应用内部存储，然后在曲库页面添加歌曲。

- **OpenSubsonic / Jellyfin**：填写服务器地址、用户名和密码，点击 **测试连接** 或 **连接**。
- **Apple Music**：点击 **连接** 并授权 MusicKit（播放功能需要 macOS 14+ 或 iOS 15+）。需要有效的 Apple Music 订阅；Android 上请先安装 Apple Music 应用并登录。Android、Web、Windows 与 Linux 通过 Solar Network 获取 MusicKit 开发者令牌，请在提示时使用 SolarPass 登录。
- **网易云音乐**：填写自托管 [NeteaseCloudMusicApiEnhanced](https://github.com/NeteaseCloudMusicApiEnhanced/api-enhanced) 的根地址（如 `http://host:3000`），使用手机扫码登录。

### 从源码构建

#### 前置条件

- 已安装 [Flutter SDK](https://flutter.dev)（Dart SDK ^3.13.5）

#### 运行与构建

```bash
# 安装依赖
flutter pub get

# 仅 Android 构建需要：修复 cargokit 与 Gradle 9 / AGP 9 的兼容性问题
dart tool/patch_cargokit.dart

# 生成路由与 Riverpod 代码
dart run build_runner build

# 代码检查与测试
flutter analyze
flutter test

# 在 macOS（或其他目标平台）运行
flutter run -d macos

# 可选：拉取示例曲库插件（独立仓库）
git submodule update --init

# 用于应用商店/演示截图的 Mock Mode：包装脚本只为本次运行打包演示素材，
# 正式发布构建永远不会包含它们。
dart run tool/mock.dart run -d macos
```

使用 `flutter build <platform>` 即可构建对应平台的发布版本。应用内更新检查与版本日志由 Solsynth Express 提供支持（可通过 `--dart-define=DISTRIBUTION_PRODUCT_ID=<uuid>` 和 `DISTRIBUTION_API_BASE_URL` 覆盖）。

---

## 技术栈

| 层级 | 技术 |
|------|------|
| **框架** | Flutter + Material 3 |
| **状态管理** | Riverpod + flutter_hooks |
| **路由** | auto_route |
| **数据库** | Drift (SQLite) |
| **播放引擎** | media_kit + audio_service + MusicKit |
| **界面与取色** | material_color_utilities |
| **更新** | solsynth_express |
| **桌面端** | multiview_desktop |
| **字体** | Nunito（SIL OFL 1.1，详见 `assets/fonts/OFL.txt`） |

---

## 贡献

我们欢迎各种形式的贡献！参与前请阅读我们的[行为准则](./CODE_OF_CONDUCT.md)，并同意 [Solsynth 贡献者许可协议（CLA）](https://solsynth.dev/legal/contributor-license)。

---

## 许可证

本项目基于 GNU General Public License v3.0（GPL-3.0）许可证发布。

如果你分叉本项目，或重新分发本软件的修改版本，你必须遵守 GPL-3.0 许可证条款，包括：

- 包含原始许可证的副本
- 保留现有的版权声明和署名
- 清楚地说明你所做的任何修改
- 在分发二进制文件时按 GPL-3.0 提供相应的源代码

在适用情况下，必须保留对 LittleSheep、Solsynth 以及本仓库贡献者的原始作者身份和版权归属。

请注意，GPL-3.0 许可证仅适用于软件源代码。某些资产、Logo、图标、品牌材料和商标可能单独许可，并不自动受相同条款约束。

第三方部署、分支及衍生构建不得冒充或自称是官方的 Solsynth / GroovyBox 发行版本。

完整的许可证文本请参见 [LICENSE.txt](./LICENSE.txt)。

---

<p align="center">
  由 LittleSheep + ❤️ 打造
</p>
