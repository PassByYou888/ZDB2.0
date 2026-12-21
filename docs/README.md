# ZDB2.0 文档索引

本目录随仓库发布的内容以编译与使用说明为主。母体 CoreLibrary 中另有一批 ZDB2 设计文档与知识库笔记（服务层 README / 协议规格 / 验收记录、`Z.ZDB2.md`、`Z.ZDB.ObjectData_LIB.md` 以及 22 篇块存储 / 线程引擎 / 备份仓 / 脚本 CLI / 并发边界 / 崩溃恢复笔记），它们大量使用 Markdown 表格书写，不符合本仓库“全部 Markdown 不使用表格”的排版规范，因此**不随本仓库转载**；需要查阅时请到母体 CoreLibrary（`<core-lib>\objectdata` 与 `<core-lib>\objectdata\KnowledgeBase`）或向维护者索取。

## 本仓库已提供的文档

- 根 `README.md` / `README_en.md`：仓库结构、快速开始、构建验证结果、44 张演示截图、边界与授权风险清单。
- `README.md` 的“边界与限制”与 `THIRD_PARTY_NOTICES.md`：第三方归属、密码学来源边界、未验证项。
- `demos/README.md`：46 个演示程序的清单、启动方式、`-shots` 截图机制与逐台截图索引。
- `components/ZDB2Components/`：组件包源码、图标、资源与构建脚本（组件安装说明见根 README 的“快速开始”与 `source-data`）。

## 模块地图（按用途）

1. 块存储引擎：`src\Z.ZDB2.pas` 提供块链、空间表、二级缓存、线程安全读写；`src\Z.ZDB2.HS.pas`、`HV`、`NM`、`TE`、`DFE`、`Json`、`MEM64`、`MS64` 为配套结构与序列化；`src\Z.ZDB2.FileEncoder.pas` 负责文件编码。
2. 对象与层级存储：`src\Z.ZDB.pas`、`src\Z.ZDB.ObjectData_LIB.pas`、`Z.ZDB.Engine`、`Z.ZDB.LocalManager`、`Z.ZDB.FilePackage_LIB`、`Z.ZDB.FileIndexPackage_LIB`、`Z.ZDB.HashField_LIB`、`Z.ZDB.HashItem_LIB`、`Z.ZDB.ItemStream_LIB`。
3. 线程存储引擎：`src\Z.ZDB2.Thread*.pas` 七个单元，含队列、大对象、小对象、应用封装与 MD5 / 字符串配对流。
4. 关系层：`src\Z.ZDB2.DataSet.*.pas` 覆盖 Dataset / Table / Row / Index / Types / Trans / Connection / SQL / Script / Script.Lang / Tools / Backup / Backup.Manager / Backup.Gate / Compact。
5. 服务层与工具：`src\Z.ZDB2.Server.*.pas`（Types / Catalog / Auth / Data / Service / Host / Client）、`Z.ZDB2.Tier.pas`、`Z.ZDB2.Tool.CLI.pas`、`Z.ZDB2.ObjectDataManager.pas`。
6. 内存钩子：`src\Z.MH_ZDB.pas` 与 `Z.MH_*.inc`（随 `dep\` 的 `Z.MH*.pas` / `Z.MH*.inc` 工作）。
7. 通用底座：`dep\` 的 Z.Core、Z.Cipher、Z.Compress、Z.Json、Z.MemoryStream、Z.UnicodeMixedLib、Z.Geometry、Z.LZ4_Pas、Z.MD5、Z.Snappy_Pas、Z.DFE、Z.Expression 等。

## 验证记录（2026-12-21，Windows x64）

- CodeBuilder 导出：在剔除带表格的文档后，`rules used 7`、`files selected 519`、`errors 0`、`directives bad 0`、`RESULT SUCCESS`；重复运行幂等。
- pmmake 生成 46 个工程（23 Delphi + 23 Lazarus），无绝对路径。
- Lazarus 4.8 / FPC 3.2.2 与 Delphi 37 分别以 Release 全量编译全部 23 台演示，均 `ok=23 failed=0`。
- 截图：46 台 exe 以 `-shots` 自动运行，共抓 247 张 PNG，按规则选图并转换 44 张质量 50 JPG 收入 `demos/screenshots`。
- 未做：Linux / macOS 编译、单元测试、长期压测。