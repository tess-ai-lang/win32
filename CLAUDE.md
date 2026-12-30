# CLAUDE.md

Guidance for AI assistants and developers working in this repository.

## Project overview

- **Tess.Win32** — Tess 语言 Win32 L2 插件库（仓库名 `win32`，目标包名 `tess_win32`、插件别名 `tess_win32`、产物 `tess.win32.<version>.tlb`）。
- 为 Tess 语言提供 Windows 平台 Win32 API（kernel32 / user32 等系统 DLL）的 L2 插件封装，定位与 `Tess.Thread` / `Tess.Net` / `Tess.Http` 同类的 L2 插件库。
- 语言与工具链：Tess v0.6.23 手册（`doc/Tess开发手册-v0.6.23.md`），本机 `tessc 0.6.25.0`。代码统一 UTF-8 无 BOM，格式化以 `tessc fmt` 输出为准。
- 仅支持 Windows x86-64 与 Linux x86-64（Tess 工具链边界）；遵循 `doc/Tess项目规范.md` 的分层、命名、构建、测试与文档规范。

## Reference documentation

- `doc/Tess项目规范.md` — 本仓库必须遵循的项目结构、分层、清单、构建脚本、测试、示例、文档规范，以及 Git 与禁止提交内容清单。
- `doc/Tess开发手册-v0.6.23.md` — Tess 语言语法、类型系统、标准库、`tessc` 命令、L2 插件（`.tlb`）、`extern fn` FFI、`unsafe` 内存内建与诊断错误码。
- `.agents/skills/eazy-rag-*/SKILL.md` — EAZY.RAG 项目协作工作流（项目 ID 24「Tess.Win32」），非业务代码，不随任务修改。
- 参考工程：`tess-ai-lang/http`（Tess.Http）、`tess-ai-lang/net`（Tess.Net）、`Tess.Thread`。

## Current state

- 已落地 Win32 窗体能力（版本 `0.1.0`）：`VERSION`、`tess.toml`（49 个导出）、`build.ps1`、`README.md`（完整导出 API 表）。
- 源码 `src/win32/`：`tess.win32.tess`（根导出层）、`window.tess`（封装层：窗口类/窗体/标准控件/消息循环/GDI 绘制）、`win32.tess`（纯逻辑层：WNDCLASSEXW/MSG/RECT 布局常量、错误消息、UTF-8↔UTF-16、内存辅助）、`win.tess`（kernel32+user32+gdi32 后端）、`posix.tess`（签名一致的占位后端，全部返回 not supported）。
- 窗口过程固定为 `DefWindowProcW`（经 `GetProcAddress` 取地址，`extern fn` 不支持函数指针），故不支持自定义 WndProc/控件事件回调；标准窗体主循环用 `window_loop(hwnd)`（`DefWindowProcW` 处理 `WM_CLOSE` 只销毁窗口不投递 `WM_QUIT`，`window_run()` 仅在收到 `WM_QUIT` 时退出）；GDI 绘制为立即模式。
- 测试 `tests/`：`win32_logic_test.tess`（10 个单测）、`win32_backend_test.tess`（6 个实测，含真实窗口生命周期、消息泵、`window_loop`）、`win32_plugin_smoke.tess`（覆盖 49 个导出中的 48 个，模态 `message_box` 由示例 `messagebox` 子命令人工验证）。
- 示例 `examples/`：`tess.toml`、`build.ps1`、`README.md`、`src/main.tess`（子命令 `info` / `demo` / `window` / `messagebox`）。
- 本机 `tessc 0.6.25.0`；全部验证闭环已在本机 Windows 实测通过（`build.ps1` win 与 posix、两项 `tessc test`、`tessc run` 冒烟、`examples demo` 输出 `win32: ok`、`tessc fmt --check`）。POSIX 后端仅做编译校验，未在 Linux 实测。

## Important constraints

- 分层单向无环：纯逻辑层（无 `extern`，可 `tessc test`） ← 句柄/控制块层 ← 封装层 ← 插件根导出层；平台后端（`win.tess` / `posix.tess`）只依赖纯逻辑层。
- `extern fn` / `extern "库名" fn` 只能声明在顶层、只能在 `unsafe { ... }` 内调用；参数仅 `Int` / `Float64`，返回仅 `Int` / `Float64` / `Unit`，不支持变参、`String`、指针、结构体、回调、泛型。
- 插件导出层（根模块 `pub fn`）只允许 FFI 安全类型：`&String`、`&[UInt8]`、`String`、`[UInt8]`、`Int`、`Bool`、`Unit`、`Result<String|Int|Unit|Bool, Error>`；`Result<[UInt8], Error>` 与结构体/枚举不可导出；`&String`/`&[UInt8]` 先复制为本地值再下传；参数名不得与函数名相同。
- 根模块 `pub fn` 集合必须与 `tess.toml` 的 `[lib.exports]` 一一对应；插件根导出层冒烟测试（`tessc run`）必须覆盖全部导出。
- Tess 语法/类型坑点：语句必须以 `;` 结尾；条件必须加括号；函数必须有显式 `return`；空块 `{ }` 非法；`where` 是保留字；无 `format!`（用 `format(...)`）；无隐式类型转换；`&T` 只能借用局部变量；无函数指针/闭包；跨模块 `pub const` 直接参与二元比较可能触发 MIR `E4008`，先绑定带类型局部变量；避免两个编译期常量做二元运算。
- Windows 侧 `Interlocked*` 在 kernel32/ntdll/kernelbase 均未导出，不要声明；POSIX 侧 `memset` 是 `unsafe` 内建，不可再 `extern fn memset`。
- Win32 API 结构体、指针、宽字符串（UTF-16）无法直接经 `extern fn` 传递：需在 `unsafe` 块用内存内建（`ptr_from_int`/`ptr_add`/`load_*`/`store_*`/`memcpy`/`memset` 等）手工构造缓冲区与布局，布局常量放纯逻辑层并单测。
- 平台后端双实现：`win.tess` 为默认后端，POSIX 构建时在系统临时目录用 `posix.tess` 覆盖 `win.tess` 并替换平台字面量；仓库不维护重复副本，暂存目录不得写入仓库。
- `tessc check` 在 `tess.toml` 引用尚未生成的 `.tlb` 时会报 `E9007`，先构建或使用暂存清单校验；`tessc build`/`run` 只接受单个文件，`check`/`test`/`fmt`/`doc` 接受文件或目录。
- 不得修改 `doc/` 下既有文档；新增规范或约束变更时同步更新 `doc/Tess项目规范.md`、`README.md`、`CLAUDE.md` 保持三处一致。
- Git：除非用户明确要求，不自行创建分支、不自动提交/推送；`.mcp.json`（含 EAZY.RAG 鉴权令牌）与 `.claude/settings.*.json` 绝不提交；构建产物（`dist/`、`output/`、`examples/libs/*.tlb`、`*.exe`）不入库。

## Commands

以下命令按 `doc/Tess项目规范.md` 约定执行（`<name>` = `win32`）：

```bash
tessc fmt src tests examples/src
tessc check --diagnostics=json src/win32 tests examples/src
tessc test --format=json tests/win32_logic_test.tess
tessc test --format=json tests/win32_backend_test.tess
powershell -File build.ps1                       # 构建 dist/tess.win32.0.1.0.tlb
powershell -File build.ps1 -Platform posix       # 校验 POSIX 后端可编译（注意会覆盖 dist 产物，随后重建 win）
tessc run tests/win32_plugin_smoke.tess          # 插件导出层冒烟 → win32 plugin smoke: ok
powershell -File build.ps1 -OutputDir examples/libs && powershell -File examples/build.ps1
examples/dist/tess_win32_examples.exe demo       # 示例端到端 → win32: ok（GUI 子系统 exe：PowerShell 不等待，脚本化校验用 cmd /c 或 Start-Process -Wait）
examples/dist/tess_win32_examples.exe window     # 交互式标准窗体（人工验证，关闭窗口退出）
tessc fmt --check src tests examples/src
```

- 实测踩坑：`tessc fmt` 不会把 `format!` 修成 `format`，写测试时勿用宏写法；显示中的窗体若被 `message_poll` 取出 `WM_PAINT` 后直接 `message_release`（不分发），系统会持续重新投递 `WM_PAINT`，清空队列请用 `message_pump`/分发；`WM_SIZE`、`WM_CLOSE` 经 `DefWindowProcW` 可能再排队 `WM_PAINT`。

- 退出码：`0` 成功；`1` 编译错误/测试失败；`2` 参数、IO 或工具链错误。
- 诊断按稳定错误码（`E1xxx`–`E9xxx`、`R1xxx`）修复，不靠猜测。

## Layout and conventions

目录布局（遵循 `doc/Tess项目规范.md` §1.1）：

```text
<repo>/
├── VERSION                 # 0.1.0（与 tess.toml [package].version 一致）
├── tess.toml               # L2 插件清单（[lib.exports] 49 项与根模块 pub fn 一一对应）
├── build.ps1               # 打包脚本，产出 dist/tess.win32.<version>.tlb（UTF-8 无 BOM）
├── README.md               # 项目说明、构建、宿主接入、完整导出 API 表
├── CLAUDE.md
├── LICENSE
├── .gitignore
├── doc/                    # 开发手册与项目规范（既有）
├── src/win32/
│   ├── tess.win32.tess     # 插件根模块与扁平导出层
│   ├── window.tess         # 封装层（窗口类/窗体/控件/消息循环/GDI 绘制）
│   ├── win32.tess          # 纯逻辑层（布局常量、错误消息、UTF-8↔UTF-16、内存辅助）
│   ├── win.tess            # Windows 后端（kernel32 + user32 + gdi32）
│   └── posix.tess          # POSIX 后端（签名一致的占位实现）
├── tests/                  # win32_logic_test / win32_backend_test / win32_plugin_smoke
├── examples/               # 独立示例工程（tess.toml/build.ps1/README.md/src/main.tess/libs/dist）
├── dist/  output/  libs/   # 构建产物与依赖 .tlb（按 .gitignore 处理）
└── .agents/                # EAZY.RAG 协作技能（不改）
```

命名与元数据约定：

| 项目 | 约定 | 示例 |
| --- | --- | --- |
| 包名 `[package].name` | `tess_<name>` | `tess_win32` |
| 插件别名 `[plugins.<alias>]` | `tess_<name>` | `tess_win32` |
| 产物文件名 | `tess.<name>.<version>.tlb` | `tess.win32.0.1.0.tlb` |
| 导出符号 | `tess_<name>_<fn>` | `tess_win32_<fn>` |
| 根模块元数据 | `package_name()` / `package_version()` / `package_platform()` | `tess.win32` / `0.1.0` / `win-x64` |
| 错误消息 | `{kind}: {detail}` 前缀，与 `is_<kind>` 判定一致 | — |
| 测试辅助函数 | `expect_*` / `expect_err_*` | — |
