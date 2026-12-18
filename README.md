<div align="center">
  <img src="docs/icon-1024.png" width="136" alt="时序应用图标">
  <h1>时序 · Shixu</h1>
  <p><strong>把相机原片，按拍摄时刻归位。</strong></p>
  <p>把文件夹拖入窗口，优先按文件名里的日期与时间建立时间子文件夹；<br>文件名没有有效时间时，再读取图片 EXIF。</p>
  <p>原生 macOS 应用 · Apple 芯片与 Intel · 数据只在本机处理</p>
  <p><a href="https://github.com/xiaoran321/shixu-photo-sorter/releases/latest"><strong>下载最新版 DMG</strong></a> · <a href="https://github.com/xiaoran321/shixu-photo-sorter">GitHub 仓库</a> · <a href="https://github.com/xiaoran321/shixu-photo-sorter/issues">反馈问题</a></p>
  <p><a href="https://github.com/xiaoran321/shixu-photo-sorter/actions/workflows/ci.yml"><img src="https://github.com/xiaoran321/shixu-photo-sorter/actions/workflows/ci.yml/badge.svg" alt="CI 状态"></a></p>
</div>

![时序的整理预览界面](docs/screenshots/ready.png)

<sub>界面预览由同一套 SwiftUI 视图离屏渲染；实际窗口支持滚动、展开文件和自定义间隔。</sub>

## 这个版本能做什么

- **拖入即预览**：把一个文件夹拖到窗口，或点击“选择文件夹…”。分类前会显示将创建的文件夹、将移动的文件，以及不会移动的文件。
- **文件名优先，EXIF 回退**：先用文件名里的有效时间；没有时依次读取 EXIF 的 `DateTimeOriginal`、`DateTimeDigitized` 和 TIFF `DateTime`。预览会标明每个文件实际使用了哪种来源。
- **间隔可选**：1 小时、6 小时、12 小时、1 天，或者 1–1440 分钟的自定义间隔。
- **名称有依据**：子文件夹以窗口的起止时间命名，例如 `2024-05-01 10.00 - 2024-05-01 11.00`。
- **只在根目录整理**：只处理所选文件夹根目录中的普通文件，不进入已有子文件夹。
- **不会悄悄覆盖**：目标位置有同名文件时，新移入的文件自动使用 `文件名 (2).扩展名`、`文件名 (3).扩展名`。
- **可恢复的失败处理**：移动中途出错时，程序会尝试把本次已经移动的文件放回原位，并报告未能恢复的项目。
- **本地处理**：不联网、不上传文件；图片元数据只用 macOS 自带的 ImageIO 在本机读取。

## 下载与安装

**系统要求**：macOS 13 或更新版本；Universal 版本支持 Apple 芯片与 Intel Mac。

1. 从 [v1.1.0 发布页](https://github.com/xiaoran321/shixu-photo-sorter/releases/tag/v1.1.0) 下载 [Shixu-1.1.0-macOS-universal.dmg](https://github.com/xiaoran321/shixu-photo-sorter/releases/download/v1.1.0/Shixu-1.1.0-macOS-universal.dmg)，同页也提供 `Shixu-1.1.0-macOS-universal.dmg.sha256`。
2. 打开 DMG，把“时序”拖入 Applications（应用程序）文件夹。
3. 推出磁盘映像，从“应用程序”或启动台打开“时序”。

本次 v1.1.0 的 SHA-256：`8607f8c498a686b0e020fab2e251a092d7367a5baccab201fd63901ff9d37a96`。

### 关于首次打开时的安全提示

当前发布包使用**临时签名（ad hoc）**，没有使用 Apple Developer ID，也**没有经过 Apple 公证（notarization）**。所以首次启动时 macOS 可能提示无法验证开发者。

可以任选一种系统允许的方式打开：

- 在访达中按住 **Control** 点按“时序”，选择“打开”，再确认。
- 打开 **系统设置 → 隐私与安全性**，在安全性区域点击 **仍要打开**。

不需要关闭 Gatekeeper，也不需要修改全局安全设置。如果上面两种方式都没有出现，请确认应用已拖入“应用程序”文件夹后再试。开发者如拥有 Apple Developer Program 账号，可以自行补充 Developer ID 签名与公证。

## 使用方法

1. 把一个文件夹拖入窗口，或点击“选择文件夹…”。
2. 在“分类间隔”里选择预设，或选择“自定义”并输入分钟数（1–1440）。
3. 查看“整理预览”：
   - 展开任一文件夹行，可以看到将移入的文件名、时间以及来源（文件名，或 EXIF 拍摄/数字化/修改时间）。
   - “可整理文件”“EXIF 回退”“将创建文件夹”“留在原处”显示数量统计。
   - 无法识别的文件会列在“留在原处”区域，可以展开查看原因。
4. 如果更改了分类间隔，预览会重新计算。
5. 点击“整理 N 个文件”，阅读确认提示，再点击“移动 N 个文件”。
6. 完成后可点击“在访达中查看”。想整理另一个文件夹，可以直接拖入新文件夹，或点击“整理其他文件夹…”。

预览阶段不会创建目录或移动文件；按下最终确认按钮后才开始移动。

## 时间从哪里来：文件名优先，EXIF 回退

每个文件按下面的顺序选择**第一个有效时间**：

1. **文件名里的日期和时间**（扩展名不参与识别）。文件名同时包含有效日期和精确到秒的时间时，直接使用它，不再看 EXIF。
2. 文件名里没有有效时间时，读取图片 EXIF，依次尝试：
   - `DateTimeOriginal`（EXIF 拍摄时间）
   - `DateTimeDigitized`（EXIF 数字化时间）
   - `DateTime`（TIFF 修改时间）
3. 以上都没有有效时间时，文件留在原处，并在“留在原处”区域说明原因。

### 文件名写法

文件名必须同时包含有效日期和精确到秒的时间。已验证的写法如下：

| 写法 | 示例 | 识别结果 |
| --- | --- | --- |
| 紧凑相机文件名 | `IMG_20240501_123456.ARW` | 2024-05-01 12:34:56 |
| 紧凑日期 + 紧凑时间 | `VID_20240501123456.mp4` | 2024-05-01 12:34:56 |
| 分隔日期 + 分隔时间 | `DSC_2024-05-01_12-34-56.JPG` | 2024-05-01 12:34:56 |
| 带 `at` 的截图名 | `Screenshot 2024-05-01 at 12.34.56.png` | 2024-05-01 12:34:56 |
| 分隔日期 + 紧凑时间 | `DSC_2024-05-01_123456.JPG` | 2024-05-01 12:34:56 |
| 没有时间或日期无效 | `IMG_0001.JPG` | 尝试读取图片 EXIF |

规则细节：

- 年份范围为 1900–2099，按公历校验；2 月 30 日、非闰年的 2 月 29 日、25 点等无效值会被拒绝。
- 日期内部常见分隔符 `-`、`_`、`.`，以及时间内部的 `-`、`_`、`.`、`:` 可用；日期与时间之间可用空格、`_`、`-`、`T` 或 `at`。上表是已验证的写法，不能覆盖的组合可能不会被识别。
- 只给日期（没有时间）、只给时间或没有秒的文件名会被视为“文件名无有效时间”，随后尝试图片 EXIF。
- 时间按应用启动时 Mac 的本地时区解释。文件名或 EXIF 若带时区偏移（如 `+08:00`），偏移不会被换算，只使用字面日期与时间。

### EXIF 回退

- EXIF 的标准日期时间格式为 `YYYY:MM:DD HH:MM:SS`，例如 `2024:05:02 09:10:11`。也接受常见的 `-`、`/` 日期分隔符、`T` 分隔和 ISO 风格偏移后缀。
- EXIF 值同样会按公历校验；`2023:02:29`、25 点等无效值会被跳过，继续尝试下一个标签。
- EXIF 读取通过 macOS ImageIO 完成，不解码完整图片；能否识别某种图片/RAW 格式取决于系统 ImageIO 的支持。当前自动测试使用真实 JPEG 验证了标签优先级、文件名优先和回退路径。
- 本版本不读取文件创建时间或修改时间作为回退，也不读取 XMP 或视频元数据。
- 文件名和 EXIF 都没有有效时间的文件不会被移动。

## 时间窗口与文件夹命名

每天从 **00:00** 开始，按选择的间隔把一天切成若干个**左闭右开**窗口 `[开始, 结束)`。时间恰好落在边界上的文件，归入后一个窗口。

以 1 小时间隔为例：

| 文件里的时间 | 文件夹名 |
| --- | --- |
| 2024-05-01 10:59:59 | `2024-05-01 10.00 - 2024-05-01 11.00` |
| 2024-05-01 11:00:00 | `2024-05-01 11.00 - 2024-05-01 12.00` |

其他间隔的工作原理相同：

- **6 小时**：`00:00–06:00`、`06:00–12:00`、`12:00–18:00`、`18:00–24:00`。
- **12 小时**：`00:00–12:00`、`12:00–24:00`。
- **1 天**：例如 `2024-05-01 00.00 - 2024-05-02 00.00`。
- **自定义 90 分钟**：`00:00–01:30`、`01:30–03:00`……最后一段是 `22:30–次日 00:00`。自定义上限为 1440 分钟。

文件夹名中的分钟前使用点号（`10.00`）而不是冒号，避免访达把冒号显示成斜杠。

## 安全边界与恢复

- **范围**：只扫描所选文件夹根目录；已有子文件夹不进入；以点开头的隐藏文件不处理；符号链接和无法识别的文件留在原处。
- **移动**：使用文件移动，不复制。原文件名不变，只有重名时才加序号。
- **不覆盖**：预览与执行时都会检查同名目标；如果目标文件夹名被一个普通文件占用，预览会报告问题并停止。
- **执行失败**：本次已经移动的文件会尽量按相反顺序移回原处；由本次新建且已变空的文件夹会移除。如果外部程序同时在改动文件，自动恢复也可能失败，错误提示会列出需要手动核对的位置。
- **没有内置撤销**：当前版本不记录可一键撤销的历史。开始前建议先备份相机原片；如果需要对整理结果再次归位，目前只能在访达中手动移动或另备副本。
- **隐私**：没有网络请求，不上传文件名、图片内容或 EXIF；时间信息仅在本机用于分组。

## 已知限制与下一步

本轮已实现“文件名时间优先，图片 EXIF 时间回退”的分组：

- 暂不按相机、镜头、焦段等信息继续细分。
- 不递归处理已有子文件夹；不会把文件从其他位置自动归集进来。
- 不提供内置撤销或历史记录。
- EXIF 能否读取取决于 macOS ImageIO 对图片/RAW 格式的支持；无法读取的文件若文件名也没有时间，会留在原处。
- 发布包未使用 Developer ID 签名或公证，首次启动可能需要在系统设置中确认。

后续计划：在已经分类好的子目录内，根据图片信息继续细分。会先做预览、冲突保护和可验证的测试，再扩展更多规则。

## 从源码构建

需要 macOS 13+、Swift 6 工具链以及 macOS SDK（完整 Xcode 或 Command Line Tools 均可）。仓库使用 Swift Package Manager，不依赖第三方运行时库。

```bash
git clone https://github.com/xiaoran321/shixu-photo-sorter.git
cd shixu-photo-sorter

swift test                         # 核心分类、文件移动与界面模型测试
VERSION=1.1.0 ./scripts/build_app.sh   # 构建 Universal .app，临时签名并校验
VERSION=1.1.0 ./scripts/build_dmg.sh   # 生成、挂载并校验 DMG 与 SHA-256
```

构建产物：

- 应用：`.build/release-bundle/时序.app`
- 磁盘映像：`dist/Shixu-1.1.0-macOS-universal.dmg`
- 校验文件：`dist/Shixu-1.1.0-macOS-universal.dmg.sha256`

生成应用图标（可选，需要安装了 Pillow 的 Python）：

```bash
python3 scripts/generate_icon.py --iconset /private/tmp/ShixuIcon.iconset --preview docs/icon-1024.png
iconutil -c icns /private/tmp/ShixuIcon.iconset -o Resources/AppIcon.icns
```

README 截图可以用仓库里的开发工具重新渲染，不需要截屏权限：

```bash
TZ=Asia/Shanghai swift run SnapshotTool ready /path/to/demo-folder /private/tmp/ready.png
```

### 项目结构

| 路径 | 作用 |
| --- | --- |
| `Sources/PhotoSorterCore/` | 文件名与 EXIF 时间解析、窗口切分、只读预览规划、移动与失败恢复 |
| `Sources/ShixuUI/` | SwiftUI 界面、拖放处理、预览/执行状态模型 |
| `Sources/Shixu/` | 应用入口 |
| `Tests/PhotoSorterCoreTests/` | 解析、边界、时区、冲突、移动与回滚测试 |
| `Tests/ShixuUITests/` | 拖放、间隔切换、模型到执行结果的测试 |
| `Tools/Snapshot/` | 无屏幕捕获的 README 截图渲染工具 |
| `scripts/` | 双架构应用构建、DMG 打包与图标生成 |
| `Resources/` | Info.plist、应用图标、DMG 内说明 |

### 自动化检查

本地（macOS 27.3，arm64，Swift 6.4.4）已运行：

```text
swift test
Test run with 45 tests: 38 core tests + 7 UI model tests, all passed.
```

GitHub Actions 的持续集成配置位于 `.github/workflows/ci.yml`。

## 参与贡献

欢迎通过 [Issues](https://github.com/xiaoran321/shixu-photo-sorter/issues) 报告问题或提出建议。提交问题时，请附上 macOS 版本、应用版本，以及能在不泄露私人照片的前提下复现问题的**文件名示例**；不要上传真实的原片，除非你确认可以公开。

## 许可证

本项目使用 [MIT License](LICENSE)。
