# Tess.Win32

Tess 语言的 Win32 L2 插件库：把 `kernel32.dll` / `user32.dll` / `gdi32.dll` 的窗口 API 封装为一组扁平、FFI 安全的导出函数，用于在 Tess 宿主程序中创建**标准的 Windows 窗体程序**（窗口类注册、顶层窗体、标准控件、消息循环、模态消息框与 GDI 绘制）。

- 包名：`tess_win32`；插件别名：`tess_win32`；产物：`tess.win32.<version>.tlb`
- 根模块：`src/win32/tess.win32.tess`；导入方式：`import plugin::tess_win32;`
- 目标平台：`win-x64`（默认后端 `win.tess`，真实窗口能力）与 `posix-x64`（`posix.tess` 占位后端，全部返回 `not supported: ...`）

---

## 一、能力清单

| 能力 | 说明 |
| --- | --- |
| 窗口类 | `register_class` / `unregister_class`（`WNDCLASSEXW`，窗口过程 `DefWindowProcW`，背景为系统窗口画刷，光标为 `IDC_ARROW`） |
| 顶层窗体 | `create_window` / `destroy_window` / `quit_window` / `show_window` / `update_window` / `is_window` / `move_window` |
| 窗体文本 | `set_title` / `get_title`（UTF-8 ↔ UTF-16 自动转换，`SetWindowTextW` / `GetWindowTextW`） |
| 标准控件 | `create_control`：`button` / `label` / `edit` / `checkbox`（`WS_CHILD \| WS_VISIBLE` + 控件样式，`hMenu` 传入控件 ID） |
| 消息投递 | `post_message`（异步）/ `send_message`（同步） |
| 消息循环 | `window_loop`（标准窗体主循环，窗体被关闭或收到 WM_QUIT 时退出）/ `window_run`（直到 WM_QUIT）/ `message_pump`（单步泵） |
| 消息检查块 | `message_poll` + `message_id` / `message_hwnd` / `message_wparam` / `message_lparam` / `message_status` / `message_translate` / `message_dispatch` / `message_release` |
| 消息框 | `message_box`（`MessageBoxW`，阻塞等待用户点击） |
| GDI 绘制 | `fill_rect`（`CreateSolidBrush` + `FillRect`）/ `draw_text`（`SetTextColor` + `SetBkMode(TRANSPARENT)` + `TextOutW`） |
| 系统信息 | `screen_width` / `screen_height`（`GetSystemMetrics`） |
| 工具 | `rgb`（COLORREF）、`utf16_length`（UTF-16 码元个数，用于估算宽字符缓冲） |
| 错误判定 | `is_error_kind` / `is_invalid_argument` / `is_win32_error` / `is_not_supported` / `is_out_of_memory` / `is_closed` |

---

## 二、设计边界与已知限制

- **窗口过程为 `DefWindowProcW`**：插件不提供自定义 `WndProc` 回调（`extern fn` 不支持函数指针/回调，Tess 又禁止原生回调进入 Tess 代码）。因此：
  - 窗口可以正常创建、显示、移动、销毁、响应系统菜单（关闭/最小化/最大化）；
  - 自定义消息处理、控件点击响应逻辑不由插件派发（`message_poll` + `message_*` 系列允许宿主自行检查消息字段）；
  - GDI 绘制为**立即模式**：重绘（如窗口被遮挡后还原）会由系统用窗口背景画刷覆盖，需要重绘时宿主应重新调用 `fill_rect` / `draw_text`。
- **`message_box` 是模态阻塞调用**：会等待用户点击后才返回，不适合无人值守的自动化测试；冒烟测试不调用它，改由示例 `messagebox` 子命令人工验证。
- **消息块句柄**：`message_poll` 每次返回一块新分配的原生内存（56 字节：`MSG` 48 字节 + 状态 8 字节），必须由宿主调用 `message_release` 释放；**取到消息后若不翻译/分发就释放**，像 `WM_PAINT` 这类由系统状态产生的消息会被反复重新投递（窗口无效区未验证），因此建议分发或用 `message_pump`。
- **时间参数约定**：`message_pump(timeout_ms)` / `message_poll(timeout_ms)` 中 `timeout_ms < 0` 表示阻塞等待，`0` 表示立即轮询，`> 0` 表示以 1 ms 粒度轮询直到超时（内部为 `Sleep(1)` 循环，不是高精度计时器）。
- **`window_run` 与 `window_loop` 的区别**：`DefWindowProcW` 处理 `WM_CLOSE` 时只销毁窗口、不投递 `WM_QUIT`，所以标准窗体程序应使用 `window_loop(hwnd)`（窗体销毁即退出，返回 0）；`window_run()` 只在收到 `WM_QUIT`（如 `quit_window`）时退出并返回退出码。
- **宽字符串（UTF-16）与结构体**：Win32 结构体/宽字符串不能直接经 `extern fn` 传递，插件在 `win32.tess` 中定义 `WNDCLASSEXW` / `MSG` / `RECT` 的 x86-64 布局常量，在 `win.tess` / `window.tess` 中按布局在原生内存中构造；`GetMessageW` / `MessageBoxW` / `GetWindowTextLengthW` 等 32 位有符号返回值统一做符号扩展（`sign_extend_i32`），避免 -1 被当成 4294967295。
- **平台**：仅 Windows x64 具备真实窗口能力；POSIX 后端 `posix.tess` 只保持与 `win.tess` 完全一致的公开 API 签名（返回失败值），`is_platform_supported()` 为 `false`，封装层统一返回 `not supported: <api> is only available on Windows x64`。
- **线程**：所有窗口与消息循环属于创建它们的线程（Win32 线程消息队列语义），不支持跨线程消息泵入。

---

## 三、与参考工程的关系

- 目录布局、`tess.toml` 清单、`build.ps1` 打包流程、测试与示例约定遵循 `doc/Tess项目规范.md`，与 `tess-ai-lang/http`（Tess.Http）、`tess-ai-lang/net`（Tess.Net）保持同构。
- 分层沿用「纯逻辑层 ← 封装层 ← 根导出层，平台后端只依赖纯逻辑层」：`win32.tess`（纯逻辑） ← `window.tess`（封装） ← `tess.win32.tess`（导出）；`win.tess` / `posix.tess` 只依赖 `win32.tess`。
- 错误消息统一 `{kind}: {detail}` 前缀，`is_<kind>` 判定与之一致（与 Tess.Net 的错误判定风格一致）。

---

## 四、目录结构

```text
win32/
├── VERSION                          # 0.1.0（与 tess.toml [package].version 一致）
├── tess.toml                        # L2 插件清单（[lib.exports] 与根模块 pub fn 一一对应）
├── build.ps1                        # 打包脚本：产出 dist/tess.win32.<version>.tlb
├── README.md / CLAUDE.md / LICENSE / .gitignore
├── doc/                             # 开发手册与项目规范（既有，不随任务修改）
├── src/win32/
│   ├── tess.win32.tess              # 插件根模块与扁平导出层
│   ├── win32.tess                   # 纯逻辑层（布局常量、错误消息、UTF-8↔UTF-16、内存辅助）
│   ├── window.tess                  # 封装层（窗口类/窗体/控件/消息循环/绘制）
│   ├── win.tess                     # Windows 后端（kernel32 + user32 + gdi32）
│   └── posix.tess                   # POSIX 后端（签名一致的占位实现）
├── tests/
│   ├── win32_logic_test.tess        # 纯逻辑层单元测试（tessc test）
│   ├── win32_backend_test.tess      # 封装层 + Windows 后端实测（tessc test）
│   └── win32_plugin_smoke.tess      # 导出层冒烟（tessc run，覆盖导出）
├── examples/                        # 独立示例工程（tess.toml / build.ps1 / README.md / src / libs）
├── dist/  output/  examples/libs/  examples/dist/   # 构建产物（不入库）
└── .agents/  .orbit/                # 协作工具配置（不随任务修改）
```

---

## 五、构建

```powershell
# Windows 后端（默认宿主平台）→ dist/tess.win32.0.1.0.tlb
powershell -File build.ps1

# 指定输出目录（示例工程用）
powershell -File build.ps1 -OutputDir examples/libs

# POSIX 后端编译校验（临时目录暂存并用 posix.tess 覆盖 win.tess、替换平台字面量）
powershell -File build.ps1 -Platform posix
```

| 参数 | 默认值 | 说明 |
| --- | --- | --- |
| `-SourceDir` | `src/win32` | 插件源码目录（仅复制顶层 `*.tess`） |
| `-OutputDir` | `dist` | 产物输出目录（自动创建） |
| `-Platform` | 宿主平台（`win` / `posix`） | `posix` 时在系统临时目录用 `posix.tess` 覆盖 `win.tess`，并把 `package_platform` 字面量替换为 `posix-x64`；`finally` 清理暂存目录，不写入仓库 |

- 脚本从 `tess.toml` 读取 `[package].version` 生成产物名 `tess.win32.<version>.tlb`；
- 暂存目录中写入去掉了 `[plugins.*]` 的清单（本插件无依赖），逐步回显命令（`> ...`），任何失败立即 `throw`；
- 写文件统一 UTF-8 无 BOM。

---

## 六、宿主接入

`tess.toml`（宿主工程）：

```toml
[package]
name = "my_app"
version = "0.1.0"

[build]
plugin-mode = "static"

[plugins.tess_win32]
tlb = "libs/tess.win32.0.1.0.tlb"
```

`src/main.tess`（最小标准窗体程序）：

```tess
import plugin::tess_win32;

fn main() -> Result<Unit, Error> {
    if (!tess_win32::is_platform_supported()?) {
        return err(Error::new("win32 windowing requires Windows x64"));
    }
    let class_name = "MyAppWindow";
    let atom = tess_win32::register_class(&class_name)?;
    if (atom <= 0) {
        return err(Error::new("register_class failed"));
    }
    let title = "我的窗体";
    let style = tess_win32::default_window_style()?;
    let hwnd = tess_win32::create_window(&class_name, &title, 120, 120, 640, 420, style)?;

    let label_kind = "label";
    let label_text = "名称：";
    let label = tess_win32::create_control(&label_kind, hwnd, &label_text, 20, 20, 100, 22, 401)?;
    if (label <= 0) {
        return err(Error::new("create_control failed"));
    }

    let cmd_show = tess_win32::default_show_command()?;
    tess_win32::show_window(hwnd, cmd_show)?;
    tess_win32::update_window(hwnd)?;

    let code = tess_win32::window_loop(hwnd)?;   // 用户关闭窗体后返回 0
    tess_win32::unregister_class(&class_name)?;
    print(format("closed: {}\n", code));
    return ok(());
}
```

宿主侧说明：

- 插件导出函数在调用方一侧统一返回 `Result<T, Error>`，用 `?` 解包即可；
- `&String` 参数只能借用局部变量（不能直接 `&"字面量"`），所以上面的示例都先绑定 `let … = "…";`；
- 窗体句柄（HWND）是 `Int`，控件/窗体一旦销毁，后续调用返回 `closed: window is not a valid window handle`；
- 安装 `.tlb` 时放在宿主清单的 `tlb` 路径下（相对清单目录，不含 `..`）。

---

## 七、测试与示例

```bash
tessc fmt src tests examples/src
tessc check --diagnostics=json src/win32 tests examples/src      # 需先构建 dist/*.tlb
tessc test --format=json tests/win32_logic_test.tess             # 纯逻辑层
tessc test --format=json tests/win32_backend_test.tess           # 封装层 + Windows 后端实测
powershell -File build.ps1
powershell -File build.ps1 -Platform posix                        # POSIX 后端编译校验
tessc run tests/win32_plugin_smoke.tess                           # 导出层冒烟 → win32 plugin smoke: ok
powershell -File build.ps1 -OutputDir examples/libs && powershell -File examples/build.ps1
examples/dist/tess_win32_examples.exe demo                        # → win32: ok
examples/dist/tess_win32_examples.exe window                      # 交互式标准窗体（关闭窗口退出）
examples/dist/tess_win32_examples.exe messagebox                  # 模态消息框（人工验证）
tessc fmt --check src tests examples/src
```

- 退出码：`0` 成功；`1` 编译错误/测试失败；`2` 参数、IO 或工具链错误。
- 测试辅助函数命名 `expect_*` / `expect_err_*`。
- 后端测试会短暂创建/显示并销毁真实窗体（无用户交互），不调用模态 `message_box`。

---

## 八、导出 API 表

共 49 个导出，与 `tess.toml` 的 `[lib.exports]` 一一对应；符号名为 `tess_win32_<fn>`。

### 元数据与常量

| 函数 | 返回 | 语义 |
| --- | --- | --- |
| `package_name()` | `String` | `tess.win32` |
| `package_version()` | `String` | `0.1.0`（与 `VERSION` / `tess.toml` 一致） |
| `package_platform()` | `String` | `win-x64`（POSIX 构建为 `posix-x64`） |
| `current_platform()` | `String` | 宿主平台标签：`windows` / `posix` |
| `is_platform_supported()` | `Bool` | 当前平台是否支持 Win32 窗体能力 |
| `default_window_style()` | `Int` | `WS_OVERLAPPEDWINDOW` = `0x00CF0000` |
| `default_show_command()` | `Int` | `SW_SHOW` = 5 |
| `message_close()` | `Int` | `WM_CLOSE` = `0x0010` |
| `message_destroy()` | `Int` | `WM_DESTROY` = `0x0002` |
| `message_quit()` | `Int` | `WM_QUIT` = `0x0012` |

### 错误判定

| 函数 | 返回 | 语义 |
| --- | --- | --- |
| `is_error_kind(message: &String, kind: &String)` | `Bool` | 消息是否以 `{kind}: ` 开头 |
| `is_invalid_argument(message: &String)` | `Bool` | 参数非法（`invalid argument: ...`） |
| `is_win32_error(message: &String)` | `Bool` | Win32 调用失败（`win32 error: {api} failed (code N)`） |
| `is_not_supported(message: &String)` | `Bool` | 平台不支持（`not supported: ...`） |
| `is_out_of_memory(message: &String)` | `Bool` | 原生内存分配失败（`out of memory: ...`） |
| `is_closed(message: &String)` | `Bool` | 窗体句柄失效（`closed: ...`） |

### 工具

| 函数 | 返回 | 语义 |
| --- | --- | --- |
| `rgb(red: Int, green: Int, blue: Int)` | `Int` | COLORREF `0x00BBGGRR`，各通道按低 8 位取值 |
| `utf16_length(text: &String)` | `Int` | UTF-16 码元个数（不含 NUL；代理对计 2） |
| `screen_width()` | `Int` | 主屏宽度（像素），非 Windows 返回 0 |
| `screen_height()` | `Int` | 主屏高度（像素），非 Windows 返回 0 |

### 窗口类与窗体

| 函数 | 返回 | 语义 |
| --- | --- | --- |
| `register_class(class_name: &String)` | `Result<Int, Error>` | 注册窗口类（`DefWindowProcW` + 系统窗口背景画刷 + `IDC_ARROW`），返回类原子 > 0；空类名 → `invalid argument`，重复注册 → `win32 error` |
| `unregister_class(class_name: &String)` | `Result<Unit, Error>` | 注销窗口类 |
| `create_window(class_name: &String, title: &String, x: Int, y: Int, width: Int, height: Int, style: Int)` | `Result<Int, Error>` | 创建顶层窗体（`CreateWindowExW`）返回 HWND；空类名或宽高 ≤ 0 → `invalid argument`；`x`/`y` 可传 `0x80000000`（`CW_USEDEFAULT`） |
| `destroy_window(hwnd: Int)` | `Result<Unit, Error>` | 销毁窗体；句柄失效 → `closed` |
| `quit_window(hwnd: Int, exit_code: Int)` | `Result<Unit, Error>` | 销毁窗体并向线程队列投递 `WM_QUIT`（配合 `window_run` 使用） |
| `show_window(hwnd: Int, cmd_show: Int)` | `Result<Unit, Error>` | `ShowWindow` |
| `update_window(hwnd: Int)` | `Result<Unit, Error>` | `UpdateWindow` |
| `is_window(hwnd: Int)` | `Bool` | 句柄是否为有效窗体/控件 |
| `set_title(hwnd: Int, title: &String)` | `Result<Unit, Error>` | `SetWindowTextW`（窗体标题或控件文本） |
| `get_title(hwnd: Int)` | `Result<String, Error>` | `GetWindowTextW` 并解码为 UTF-8 |
| `move_window(hwnd: Int, x: Int, y: Int, width: Int, height: Int)` | `Result<Unit, Error>` | `MoveWindow`（带重绘）；宽高 ≤ 0 → `invalid argument` |

### 消息

| 函数 | 返回 | 语义 |
| --- | --- | --- |
| `post_message(hwnd: Int, msg: Int, wparam: Int, lparam: Int)` | `Result<Unit, Error>` | `PostMessageW`，异步投递 |
| `send_message(hwnd: Int, msg: Int, wparam: Int, lparam: Int)` | `Result<Int, Error>` | `SendMessageW`，同步发送并返回结果 |
| `message_pump(timeout_ms: Int)` | `Result<Int, Error>` | 取一条消息并翻译/分发：`2` = 已分发非退出消息，`1` = 空闲/超时，`0` = 收到 `WM_QUIT` |
| `window_run()` | `Result<Int, Error>` | 阻塞循环直到 `WM_QUIT`，返回退出码 |
| `window_loop(hwnd: Int)` | `Result<Int, Error>` | 标准窗体主循环：直到 `WM_QUIT` 或 `hwnd` 被销毁，返回退出码（关闭窗体为 0） |
| `message_poll(timeout_ms: Int)` | `Result<Int, Error>` | 取一条消息但不翻译/分发：返回消息块句柄（> 0），无消息返回 0 |
| `message_id(handle: Int)` | `Int` | 消息编号 `msg.message`；句柄非法返回 0 |
| `message_hwnd(handle: Int)` | `Int` | 目标窗体 `msg.hwnd` |
| `message_wparam(handle: Int)` | `Int` | `msg.wParam` |
| `message_lparam(handle: Int)` | `Int` | `msg.lParam` |
| `message_status(handle: Int)` | `Int` | 消息块状态码（1 = 正常取到消息） |
| `message_translate(handle: Int)` | `Result<Int, Error>` | `TranslateMessage`；句柄 ≤ 0 → `invalid argument` |
| `message_dispatch(handle: Int)` | `Result<Int, Error>` | `DispatchMessageW` |
| `message_release(handle: Int)` | `Unit` | 释放消息块（句柄 ≤ 0 无操作） |

### 标准控件与消息框

| 函数 | 返回 | 语义 |
| --- | --- | --- |
| `create_control(kind: &String, parent: Int, text: &String, x: Int, y: Int, width: Int, height: Int, id: Int)` | `Result<Int, Error>` | 创建标准控件：`kind` 取 `button` / `label` / `edit` / `checkbox`（映射 `BUTTON` / `STATIC` / `EDIT` / `BUTTON`），`parent` 必须是有效窗体，`id` 作为控件 ID（`hMenu`）；未知种类或宽高 ≤ 0 → `invalid argument` |
| `message_box(text: &String, caption: &String, flags: Int)` | `Result<Int, Error>` | `MessageBoxW`，`flags` 为 `MB_*` 组合（如 `MB_OK \| MB_ICONINFORMATION = 0x40`）；模态阻塞 |

### GDI 绘制

| 函数 | 返回 | 语义 |
| --- | --- | --- |
| `fill_rect(hwnd: Int, x: Int, y: Int, width: Int, height: Int, color: Int)` | `Result<Unit, Error>` | 在客户区填充实心矩形（`CreateSolidBrush` + `FillRect` + `DeleteObject`）；宽高 ≤ 0 → `invalid argument` |
| `draw_text(hwnd: Int, x: Int, y: Int, text: &String, color: Int)` | `Result<Unit, Error>` | 在客户区绘制一行文本（透明背景，`TextOutW`） |

---

## 九、平台与语义说明

- **错误消息格式**：`{kind}: {detail}`，其中 `kind` 取 `invalid argument` / `win32 error` / `not supported` / `out of memory` / `closed`；`win32 error` 的 detail 形如 `CreateWindowExW failed (code 1400)`（code 来自 `GetLastError`）。
- **句柄语义**：窗体与控件句柄是 Win32 原生句柄（`Int`）；消息块句柄是插件分配的原生内存地址（`Int`），必须 `message_release`。对已销毁/非法窗体调用任何窗体 API 返回 `closed: window is not a valid window handle`。
- **宽字符**：所有文本参数/返回值在插件边界是 UTF-8 `String`，内部转换为 UTF-16（`MultiByteToWideChar` 语义由纯逻辑层 `utf8_to_utf16` / `utf16_to_utf8` 实现，非法序列替换为 `U+FFFD`）。含非 BMP 字符（如 emoji）按 UTF-16 代理对处理。
- **时间参数**：见「设计边界与已知限制」中的 `timeout_ms` 约定。
- **POSIX**：`is_platform_supported()` 为 `false`，`current_platform()` 为 `posix`，窗体类 API 全部返回 `not supported: <api> is only available on Windows x64`，`is_window` 为 `false`，`screen_width` / `screen_height` 为 0。
