# ZDB2.0 平台、编译器与兼容性统一规范

> 适用项目：`ZDB2.0`（GitHub：`PassByYou888/ZDB2.0`）
> 规范版本：Z 系 GitHub 开源项目《平台与编译器兼容性统一规范》v1.0（2026-12-21）
> 整理基线：`main` 分支提交 `3eec8b0`（整理前 HEAD）；证据来自仓库 README、`docs/`、`THIRD_PARTY_NOTICES.md` 与本次文件扫描。

## 1. 规范摘要

- 项目定位：Object Pascal 关系数据库与块存储引擎体系 + 46 台演示 + 组件包
- 实现语言：Object Pascal（Delphi 与 FPC Delphi 模式；组件包含 Delphi `.dpk/.dproj` 与 Lazarus `.lpk`）
- 已验证平台与编译器：见第 3 节（只列仓库有记录者）。
- 源码设计或可移植目标：1 条，见第 4 节。
- 明确不支持或未实测：2 条，见第 4 节。
- 统一结论：Windows x64 上 Delphi 37 与 Lazarus 4.8/FPC 3.2.2 共 46/46 演示 Release 编译通过；运行期测试与其他平台未验证。

## 2. 兼容性分级图例

- L1 运行级验证：已在目标 OS/CPU 上编译并实际运行测试、演示或自测通过。
- L2 编译级验证：已在目标 OS/CPU 上编译链接通过，但未运行或仅少量运行。
- L3 源码可用、未记录实测：源码或构建脚本面向该目标，但仓库内没有可核实的构建/运行记录；对外不宣称已支持。
- L4 明确不支持/不适用：编译期拒绝、文档明确不支持或不在项目职责范围。

## 3. 已验证环境

- Windows x64（Release）：Delphi 37 23/23 演示编译通过（约 42.6 秒）；Lazarus 4.8 / FPC 3.2.2 23/23 编译通过（约 83.5 秒）；合计 46/46 全绿。
- 工程生成：`pmmake demos\pmmake.pms` 生成 `projects=46 dproj=23 lpi=23 failed=0 warnings=0`，工程内无绝对路径。
- demos 仅做 `-shots` 自动截图运行；截图由编译后的演示在 Windows 桌面生成。

## 4. 源码设计目标、未验证平台与不支持项

源码设计或可移植目标：

- 纯 Object Pascal 编写，源码面向双编译器；Linux / macOS 未编译验证。

未验证或明确不支持：

- Linux、macOS：未编译、未验证。
- 未提供单元测试套件结论与长时间压测结论。

## 5. 编译器、语言模式与构建链

- Delphi 37（Studio 37.0）与 Lazarus 4.8 / FPC 3.2.2，目标 Win64 Release。
- `src` 与 `dep` 加入搜索路径即可使用；include 指令为仓库内相对路径。
- 组件包：先编译 `src` 与 `dep`，再用 `components/ZDB2Components/Build-Package.ps1` 构建 `.dpk`/`.lpk`。

## 6. 运行时与外部依赖

- 无外部数据库服务器依赖；纯 Pascal 实现。
- 服务层 `Z.ZDB2.Server.*` 与 `Z.ZDB2.Tier.pas` 为入口，设计说明见 `docs/README.md`。
- 演示依赖 LCL / VCL 标准控件。

## 7. 兼容性边界与已知限制

- 仅在 Windows x64 上验证编译，未验证其他平台。
- demos 的 `-shots` 截图运行部分依赖自动结束进程；不代表完整运行期功能验收。
- 旧版 2021 ZDB2.0 已被推倒重建，不兼容旧版代码或历史许可。

## 8. 构建与验证入口

- 在仓库根执行 `pmmake demos\pmmake.pms` 生成工程，再执行 `pmmake --build-tree=demos\lazarus --jobs=8 --mode=Release` 与 `pmmake --build-tree=demos\delphi --jobs=8 --mode=Release`。
- 直接使用源码：把 `src` 与 `dep` 加入 Delphi / FPC 单元搜索路径。
- 组件包：运行 `components/ZDB2Components/Build-Package.ps1`。

## 9. 复核记录与维护规则

- 本文件整理日期：2026-12-21；整理前基线提交：`3eec8b0`。
- 本次整理只新增说明文档，不改动源码、工程文件或构建脚本，不把 L2/L3 结论升级为运行级验证。
- 若在目标平台完成真实运行验证，请补充：OS 与版本、CPU 架构、编译器与版本、构建命令、运行或自测结果、日期，再把相应目标从 L2/L3 上调。
- 新增目标平台、编译器版本或条件编译分支时，须同步更新本文件与 README；若只记录理论可移植性，必须明确标注 L3 而非“已支持”。
