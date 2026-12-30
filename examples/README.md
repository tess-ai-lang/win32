# Tess.Win32 示例项目

基于 Tess.Win32 L2 插件（`plugin::tess_win32`）的独立示例项目，拥有独立的 `tess.toml` 清单与单入口源码 `src/main.tess`（子命令切换案例）：

| 子命令 | 说明 |
| --- | --- |
| `info` | 打印包名/版本/平台、宿主平台标签与主屏尺寸 |
| `demo` | 自动自检：注册窗口类 → 创建窗体 → 标准控件 → GDI 绘制 → 显示/重绘 → 投递 `WM_CLOSE` → 主循环退出，成功打印 `win32: ok` |
| `window [title]` | 打开一个标准 Windows 窗体（标签、编辑框、按钮、复选框 + 绘制区域），消息循环阻塞直到用户关闭窗口 |
| `messagebox` | 弹出模态消息框（`MessageBoxW`），人工确认后返回结果码 |

## 项目结构

```text
examples/
  tess.toml           独立项目清单（[package]/[build]/[plugins.tess_win32]）
  build.ps1           构建脚本：校验清单引用的 .tlb 后编译为独立可执行文件
  src/main.tess       单入口示例宿主（子命令：info / demo / window / messagebox）
  README.md           本说明
  libs/               插件 .tlb（由仓库根 build.ps1 -OutputDir examples/libs 生成，不纳入 Git）
  dist/               构建产物目录（不纳入 Git）
```

## 准备 `.tlb`

`tess.toml` 中 `[plugins.tess_win32]` 引用 `libs/tess.win32.0.1.0.tlb`（tessc 要求 `tlb` 路径相对清单目录且不得含 `..`）。
在仓库根目录执行打包脚本，把产物直接输出到 `examples/libs/`：

```powershell
# Windows 宿主（win-x64 后端，真实窗口能力）
powershell -File build.ps1 -OutputDir examples/libs
```

> 也可以把仓库根 `dist/tess.win32.0.1.0.tlb` 复制到 `examples/libs/`（需与宿主平台一致）。

## 构建可执行文件

`build.ps1` 读取本目录 `tess.toml`（`[package].name` 作为产物名、`[plugins.tess_win32].tlb` 作为插件库），
校验 `.tlb` 与 `src/main.tess` 存在后以 static 插件模式调用 `tessc build` 产出独立可执行文件：

```powershell
# 默认输出到 examples/dist/tess_win32_examples.exe（非 Windows 宿主无 .exe 后缀）
powershell -File examples/build.ps1

# 自定义输出目录（相对 examples/ 或绝对路径）
powershell -File examples/build.ps1 -OutputDir dist
```

失败即报错：`tessc` 缺失、清单/源码/`.tlb` 缺失、构建非零退出或未产出可执行文件均直接退出。

## 运行

```powershell
examples/dist/tess_win32_examples.exe info
examples/dist/tess_win32_examples.exe demo      # 预期输出：win32: ok
examples/dist/tess_win32_examples.exe window    # 交互式窗体，关闭窗口后退出
examples/dist/tess_win32_examples.exe messagebox
```

也可以在 `examples/` 目录下用 `tessc run src/main.tess -- demo` 直接运行（需已准备好 `libs/*.tlb`）。

## 检查与格式化

```bash
tessc fmt examples/src
tessc fmt --check examples/src
```
