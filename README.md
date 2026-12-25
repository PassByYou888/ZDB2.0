# ZDB2.0 — Object Pascal 关系数据库与块存储引擎体系

> **Z 系开源项目导航**：本项目属于 Z 系开源生态。项目入口 [zpascal.net/capability/zdb2-suite.html](https://zpascal.net/capability/zdb2-suite.html) · 能力与下载总览 [zpascal.net](https://zpascal.net/) · 桌面工作台 [Z-Studio](https://zpascal.net/zstudio.html) · 开源主页 [GitHub @PassByYou888](https://github.com/PassByYou888) · 问题反馈 [Issues](https://github.com/PassByYou888/ZDB2.0/issues)

> 中文版：[README.md](README.md) | English version: [README_en.md](README_en.md)

> **开发理念：以人类为中心，借助 AI 的力量。** 老张的所有项目都坚持这一原则：离开 AI 之后，人类仍然可以胜任并接手现有的开发。例如，你现在使用一个仓库的代码继续开发，可以完全脱离 AI，依靠源码、文档和常规工程流程独立完成；AI 只是加速开发的力量，不是接手项目的门槛。

**ZDB2.0 是 Z 框架的现代 ZDB2 数据库体系开源仓库：纯 Object Pascal（Delphi / Free Pascal / Lazarus）实现，包含块存储引擎、对象/层级存储、线程存储引擎、DataSet + SQL + 脚本语言、事务 / 备份 / 压缩、服务层（Server + 认证 + Catalog + Tier）、命令行工具，以及 Delphi / Lazarus 双版本组件包与 46 个演示工程。** 保留母体 `Z.*` 原名，GPL-3.0-or-later。

> 本仓库由 2021 年旧版 ZDB2.0（单层块存储原型）**推倒重建**为 2026 年母体 CoreLibrary 的完整现代 ZDB2 体系；旧版历史不保留。

---

## 仓库结构

- `src/` — ZDB2 本体 54 个文件（52 个 `.pas` + 2 个 `.inc`）：块存储引擎 `Z.ZDB2.pas`、对象存储 `Z.ZDB.pas` 与 `Z.ZDB.ObjectData_LIB.pas`、层级数据库 / 本地管理 / 引擎 / 文件打包与索引（`Z.ZDB.Engine`、`Z.ZDB.LocalManager`、`Z.ZDB.FilePackage_LIB`、`Z.ZDB.FileIndexPackage_LIB`、`Z.ZDB.HashField_LIB`、`Z.ZDB.HashItem_LIB`、`Z.ZDB.ItemStream_LIB`）、线程存储引擎（`Z.ZDB2.Thread`、`Z.ZDB2.Thread.Queue`、`Z.ZDB2.Thread.LargeData`、`Z.ZDB2.Thread.LiteData`、`Z.ZDB2.Thread.APP`、`Z.ZDB2.Thread.Pair_MD5_Stream`、`Z.ZDB2.Thread.Pair_String_Stream`）、数据结构与编码（`Z.ZDB2.HS/HV/NM/TE/DFE/Json/MEM64/MS64`、`Z.ZDB2.FileEncoder`）、DataSet 关系层（`Z.ZDB2.DataSet.Dataset / Table / Row / Index / Types / Trans / Connection / SQL / Script / Script.Lang / Tools / Backup / Backup.Manager / Backup.Gate / Compact`）、服务层（`Z.ZDB2.Server.Types / Catalog / Auth / Data / Service / Host / Client`、`Z.ZDB2.Tier`、`Z.ZDB2.Tool.CLI`、`Z.ZDB2.ObjectDataManager`）与内存钩子（`Z.MH_ZDB.pas` 及 `Z.MH_*.inc`）。
- `dep/` — Z 通用底座闭包 101 个文件（Z.Core、Z.Cipher、Z.Compress、Z.Json、Z.MemoryStream、Z.UnicodeMixedLib、Z.Geometry、Z.LZ4_Pas、Z.MD5、Z.Snappy_Pas、Z.DFE、Z.Expression 等 49 个 `.pas`、48 个 `.inc`、2 个 `.asm`、2 个 `.obj`）。其中 `Z.AES.pas`、`Z.Int128.pas` 使用洁净重写版并带 Delphi 37 兼容修补。
- `components/ZDB2Components/` — ZDB2 关系数据库组件包（Delphi `.dpk/.dproj` 与 Lazarus `.lpk`），注册 `TZDB2DataSet` 控件，含图标、资源与构建脚本。
- `demos/` — Delphi 23 台（VCL）+ Lazarus 23 台（LCL）共 46 个演示工程与 `pmmake.pms`；`demos/screenshots/` 收 44 张质量 50 的 JPG 实拍截图。
- `docs/` — `docs/README.md`：文档索引、模块地图、验证记录；母体设计文档与知识库因使用 Markdown 表格不随仓库转载，位置见该文件说明。
- `source-data/` — 公开的 CodeBuilder 导出配置 `ZDB2.0.code_cfg`、覆盖层 `ZDB2.0_ReplaceCode` 与 PascalUnitRewriter 空规则任务单。

---

## 快速开始

1. 编译全部演示：仓库根目录执行 `pmmake demos\pmmake.pms`（生成相对路径工程文件），然后 `pmmake --build-tree=demos\lazarus --jobs=8 --mode=Release` 与 `pmmake --build-tree=demos\delphi --jobs=8 --mode=Release`。
2. 直接使用源码：把 `src` 和 `dep` 加入 Delphi / FPC 单元搜索路径，`uses` 所需单元即可；include 指令均为仓库内相对路径（`..\dep\Z.Define.inc` 等）。
3. 服务层：`src\Z.ZDB2.Server.*.pas` 与 `Z.ZDB2.Tier.pas` 为入口；服务端设计说明随母体 CoreLibrary 提供（见 `docs/README.md`）。
4. 组件包：源码、图标、资源与 `Build-Package.ps1` 位于 `components/ZDB2Components/`；先编译 `src` 与 `dep` 再构建包工程。

---

## 构建与编译验证（2026-12-21）

- 导出：CodeBuilder 按 `ZDB2.0.code_cfg` 导出（7 条规则），`files selected 519 / errors 0 / directives bad 0 / RESULT SUCCESS`；重复运行幂等。
- 工程生成：`pmmake demos\pmmake.pms` → `projects=46 dproj=23 lpi=23 failed=0 warnings=0`，工程内无绝对路径。
- 编译（全部 Release / Win64）：Lazarus 4.8 / FPC 3.2.2 `tree=23 ok=23 failed=0 skipped=0`（约 83.5 秒）；Delphi 37 `tree=23 ok=23 failed=0 skipped=0`（约 42.6 秒）。共 46/46 全绿。
- 命名：本次不做 PascalUnitRewriteTool 改名，仓库保留母体 `Z.*` 单元名（identity），与 `source-data/pascal-unit-rewriter/job.json` 空规则一致。
- 未验证：Linux / macOS 编译、单元测试与长时间压测；demos 仅做了 `-shots` 自动截图运行。

---

## 边界与限制

- 仅在 Windows x64 完成双编译器全量编译；Linux / macOS 未编译、未验证。
- 未执行单元测试；服务层与线程引擎的正确性以母体 CoreLibrary 中的服务层验收记录为准（未随仓库转载，见 `docs/README.md`）。
- 组件包 `components/ZDB2Components` 的 `zsources` 镜像未入库（构建时由 `Build-Package.ps1` 生成）。
- 截图仅覆盖自动化页面的第一屏或第二屏状态，不代表全部业务页；详见 `demos/README.md`。

---

## 授权与法律风险自评清单（使用前必读）

1. 本仓库以 GPL-3.0-or-later 分发：分发本仓库或其衍生程序时须同时提供 GPLv3 源码与许可文本，详见 `LICENSE`。
2. 第三方组件：JsonDataObjects (MIT)、Blowfish（Apache-2.0）、MD5 汇编目标文件（LGPL-3.0-or-later）与洁净重写的 Z.AES / Z.Int128；逐项归属见 `THIRD_PARTY_NOTICES.md` 与 `LICENSES/`。
3. 密码学实现（AES、Blowfish、Serpent/MARS/Twofish/RC6 等）的专利、出口与合规风险由使用者自行评估，作者不提供“零风险”担保。
4. 本软件“按现状”提供，不附带任何明示或暗示担保；本清单不是法律意见。

---

## 项目依赖关系

- 本仓库为独立项目，未声明对其他同系列仓库的强制依赖；构建与运行所需的工具链、第三方组件与模型等条件见上文对应章节。

---

## 技术体系构成

按项目源码文件归类：

- 对象数据与存储体系（S02）
- 基础库体系（S01）

---

## 代码量统计

- 代码行（非空、非注释）：295,901 行
- 物理行：363,959 行
- 代码文件：350 个
- 语言构成：Pascal 295,357 行（99.8%）；ASM 415 行（0.1%）；Shell/Bat/PS 129 行（0.0%）
- 统计口径：代码行为非空且非注释行，不统计二进制、窗体与工程描述文件。

---

## AI 重生成成本假设估算

> 说明：本仓库代码不一定是全部由 AI 生成，很多可能由人工编写；以下仅为“如果本项目全部代码由 AI 从零重新生成”的假设性估算，不代表实际发生费用。价格按 2026 年 12 月 API 标价（1 美元 ≈ 7.1 元人民币）；假设白天工作（不使用 DeepSeek 夜间空闲折扣），按统计学估算，平均每个项目会失败 3 次以上；这里按 3 次失败保守计算（1 次成功 + 3 次失败重试，共 4 次尝试），每轮尝试按源码 token 的输入 5 倍、输出 2 倍计算，不含缓存与 Batch 折扣。
>
> 所有项目都不是凭空造出来的，而是在反反复复的失败、跌倒与重试中不断尝试做出来的，这也是 AI 智能体开发项目的常态。在智能体与 AI 时代普及之前，作者经常推翻自己的设计与架构；每一次推翻都是一次进步，每一次推翻也都是从头再来。大家可以从 ZServer4D，以及从 ZNet 到 ZNetV2 等项目的演进中看到这种蛛丝马迹。

- 源码规模：约 3,511,327 tokens（按 3.34 字符/token 抽样换算）
- 假设 token 消耗：输入约 70,226,540 tokens、输出约 28,090,616 tokens
- DeepSeek（deepseek-v4-pro 白天价）：约 ¥1,390（$196）
- Claude（Claude Sonnet 5.5/5.6）：约 ¥2,992（$421）
- GPT（GPT-6.2 Sol）：约 ¥2,992（$421）

---

## 演示截图

以下全部截图由编译后的 demo 以 `-shots <目录>` 实拍（Windows 桌面，原始 PNG 经 .NET System.Drawing 转质量 50 JPG），每台一图；Lazarus 的 _1268_Nightly_Close 与 _1285_PSS_Workbench 未产出 PNG，故其截图仅 Delphi 一张。

#### _1250_ZDB2_Components_Demo（delphi 构建）

ZDB2 演示 `_1250_ZDB2_Components_Demo` 在 delphi 构建下的 `-shots` 实拍界面。

![_1250_ZDB2_Components_Demo delphi](demos/screenshots/_1250_ZDB2_Components_Demo_delphi.jpg)

#### _1250_ZDB2_Components_Demo（lazarus 构建）

ZDB2 演示 `_1250_ZDB2_Components_Demo` 在 lazarus 构建下的 `-shots` 实拍界面。

![_1250_ZDB2_Components_Demo lazarus](demos/screenshots/_1250_ZDB2_Components_Demo_lazarus.jpg)

#### _1251_ZDB2_Scale_Probe（delphi 构建）

ZDB2 演示 `_1251_ZDB2_Scale_Probe` 在 delphi 构建下的 `-shots` 实拍界面。

![_1251_ZDB2_Scale_Probe delphi](demos/screenshots/_1251_ZDB2_Scale_Probe_delphi.jpg)

#### _1251_ZDB2_Scale_Probe（lazarus 构建）

ZDB2 演示 `_1251_ZDB2_Scale_Probe` 在 lazarus 构建下的 `-shots` 实拍界面。

![_1251_ZDB2_Scale_Probe lazarus](demos/screenshots/_1251_ZDB2_Scale_Probe_lazarus.jpg)

#### _1252_ZDB2_Crash_Test（delphi 构建）

ZDB2 演示 `_1252_ZDB2_Crash_Test` 在 delphi 构建下的 `-shots` 实拍界面。

![_1252_ZDB2_Crash_Test delphi](demos/screenshots/_1252_ZDB2_Crash_Test_delphi.jpg)

#### _1252_ZDB2_Crash_Test（lazarus 构建）

ZDB2 演示 `_1252_ZDB2_Crash_Test` 在 lazarus 构建下的 `-shots` 实拍界面。

![_1252_ZDB2_Crash_Test lazarus](demos/screenshots/_1252_ZDB2_Crash_Test_lazarus.jpg)

#### _1260_Fabric_Inspect_Demo（delphi 构建）

ZDB2 演示 `_1260_Fabric_Inspect_Demo` 在 delphi 构建下的 `-shots` 实拍界面。

![_1260_Fabric_Inspect_Demo delphi](demos/screenshots/_1260_Fabric_Inspect_Demo_delphi.jpg)

#### _1260_Fabric_Inspect_Demo（lazarus 构建）

ZDB2 演示 `_1260_Fabric_Inspect_Demo` 在 lazarus 构建下的 `-shots` 实拍界面。

![_1260_Fabric_Inspect_Demo lazarus](demos/screenshots/_1260_Fabric_Inspect_Demo_lazarus.jpg)

#### _1261_Doc_Import_Reconcile（delphi 构建）

ZDB2 演示 `_1261_Doc_Import_Reconcile` 在 delphi 构建下的 `-shots` 实拍界面。

![_1261_Doc_Import_Reconcile delphi](demos/screenshots/_1261_Doc_Import_Reconcile_delphi.jpg)

#### _1261_Doc_Import_Reconcile（lazarus 构建）

ZDB2 演示 `_1261_Doc_Import_Reconcile` 在 lazarus 构建下的 `-shots` 实拍界面。

![_1261_Doc_Import_Reconcile lazarus](demos/screenshots/_1261_Doc_Import_Reconcile_lazarus.jpg)

#### _1262_Delete_Recovery_Demo（delphi 构建）

ZDB2 演示 `_1262_Delete_Recovery_Demo` 在 delphi 构建下的 `-shots` 实拍界面。

![_1262_Delete_Recovery_Demo delphi](demos/screenshots/_1262_Delete_Recovery_Demo_delphi.jpg)

#### _1262_Delete_Recovery_Demo（lazarus 构建）

ZDB2 演示 `_1262_Delete_Recovery_Demo` 在 lazarus 构建下的 `-shots` 实拍界面。

![_1262_Delete_Recovery_Demo lazarus](demos/screenshots/_1262_Delete_Recovery_Demo_lazarus.jpg)

#### _1263_Customer_Merge_Demo（delphi 构建）

ZDB2 演示 `_1263_Customer_Merge_Demo` 在 delphi 构建下的 `-shots` 实拍界面。

![_1263_Customer_Merge_Demo delphi](demos/screenshots/_1263_Customer_Merge_Demo_delphi.jpg)

#### _1263_Customer_Merge_Demo（lazarus 构建）

ZDB2 演示 `_1263_Customer_Merge_Demo` 在 lazarus 构建下的 `-shots` 实拍界面。

![_1263_Customer_Merge_Demo lazarus](demos/screenshots/_1263_Customer_Merge_Demo_lazarus.jpg)

#### _1264_Batch_Price_Transaction（delphi 构建）

ZDB2 演示 `_1264_Batch_Price_Transaction` 在 delphi 构建下的 `-shots` 实拍界面。

![_1264_Batch_Price_Transaction delphi](demos/screenshots/_1264_Batch_Price_Transaction_delphi.jpg)

#### _1264_Batch_Price_Transaction（lazarus 构建）

ZDB2 演示 `_1264_Batch_Price_Transaction` 在 lazarus 构建下的 `-shots` 实拍界面。

![_1264_Batch_Price_Transaction lazarus](demos/screenshots/_1264_Batch_Price_Transaction_lazarus.jpg)

#### _1265_Large_Table_Paging（delphi 构建）

ZDB2 演示 `_1265_Large_Table_Paging` 在 delphi 构建下的 `-shots` 实拍界面。

![_1265_Large_Table_Paging delphi](demos/screenshots/_1265_Large_Table_Paging_delphi.jpg)

#### _1265_Large_Table_Paging（lazarus 构建）

ZDB2 演示 `_1265_Large_Table_Paging` 在 lazarus 构建下的 `-shots` 实拍界面。

![_1265_Large_Table_Paging lazarus](demos/screenshots/_1265_Large_Table_Paging_lazarus.jpg)

#### _1266_Field_Type_Desk（delphi 构建）

ZDB2 演示 `_1266_Field_Type_Desk` 在 delphi 构建下的 `-shots` 实拍界面。

![_1266_Field_Type_Desk delphi](demos/screenshots/_1266_Field_Type_Desk_delphi.jpg)

#### _1266_Field_Type_Desk（lazarus 构建）

ZDB2 演示 `_1266_Field_Type_Desk` 在 lazarus 构建下的 `-shots` 实拍界面。

![_1266_Field_Type_Desk lazarus](demos/screenshots/_1266_Field_Type_Desk_lazarus.jpg)

#### _1267_Order_Desk（delphi 构建）

ZDB2 演示 `_1267_Order_Desk` 在 delphi 构建下的 `-shots` 实拍界面。

![_1267_Order_Desk delphi](demos/screenshots/_1267_Order_Desk_delphi.jpg)

#### _1267_Order_Desk（lazarus 构建）

ZDB2 演示 `_1267_Order_Desk` 在 lazarus 构建下的 `-shots` 实拍界面。

![_1267_Order_Desk lazarus](demos/screenshots/_1267_Order_Desk_lazarus.jpg)

#### _1268_Nightly_Close（delphi 构建）

ZDB2 演示 `_1268_Nightly_Close` 在 delphi 构建下的 `-shots` 实拍界面。

![_1268_Nightly_Close delphi](demos/screenshots/_1268_Nightly_Close_delphi.jpg)

#### _1269_Data_Quality_Audit（delphi 构建）

ZDB2 演示 `_1269_Data_Quality_Audit` 在 delphi 构建下的 `-shots` 实拍界面。

![_1269_Data_Quality_Audit delphi](demos/screenshots/_1269_Data_Quality_Audit_delphi.jpg)

#### _1269_Data_Quality_Audit（lazarus 构建）

ZDB2 演示 `_1269_Data_Quality_Audit` 在 lazarus 构建下的 `-shots` 实拍界面。

![_1269_Data_Quality_Audit lazarus](demos/screenshots/_1269_Data_Quality_Audit_lazarus.jpg)

#### _1270_ZDB2_Tool（delphi 构建）

ZDB2 演示 `_1270_ZDB2_Tool` 在 delphi 构建下的 `-shots` 实拍界面。

![_1270_ZDB2_Tool delphi](demos/screenshots/_1270_ZDB2_Tool_delphi.jpg)

#### _1270_ZDB2_Tool（lazarus 构建）

ZDB2 演示 `_1270_ZDB2_Tool` 在 lazarus 构建下的 `-shots` 实拍界面。

![_1270_ZDB2_Tool lazarus](demos/screenshots/_1270_ZDB2_Tool_lazarus.jpg)

#### _1280_Inventory_Trade（delphi 构建）

ZDB2 演示 `_1280_Inventory_Trade` 在 delphi 构建下的 `-shots` 实拍界面。

![_1280_Inventory_Trade delphi](demos/screenshots/_1280_Inventory_Trade_delphi.jpg)

#### _1280_Inventory_Trade（lazarus 构建）

ZDB2 演示 `_1280_Inventory_Trade` 在 lazarus 构建下的 `-shots` 实拍界面。

![_1280_Inventory_Trade lazarus](demos/screenshots/_1280_Inventory_Trade_lazarus.jpg)

#### _1281_Production_Order（delphi 构建）

ZDB2 演示 `_1281_Production_Order` 在 delphi 构建下的 `-shots` 实拍界面。

![_1281_Production_Order delphi](demos/screenshots/_1281_Production_Order_delphi.jpg)

#### _1281_Production_Order（lazarus 构建）

ZDB2 演示 `_1281_Production_Order` 在 lazarus 构建下的 `-shots` 实拍界面。

![_1281_Production_Order lazarus](demos/screenshots/_1281_Production_Order_lazarus.jpg)

#### _1282_Receivable_Payable（delphi 构建）

ZDB2 演示 `_1282_Receivable_Payable` 在 delphi 构建下的 `-shots` 实拍界面。

![_1282_Receivable_Payable delphi](demos/screenshots/_1282_Receivable_Payable_delphi.jpg)

#### _1282_Receivable_Payable（lazarus 构建）

ZDB2 演示 `_1282_Receivable_Payable` 在 lazarus 构建下的 `-shots` 实拍界面。

![_1282_Receivable_Payable lazarus](demos/screenshots/_1282_Receivable_Payable_lazarus.jpg)

#### _1283_Thread_Query_Desk（delphi 构建）

ZDB2 演示 `_1283_Thread_Query_Desk` 在 delphi 构建下的 `-shots` 实拍界面。

![_1283_Thread_Query_Desk delphi](demos/screenshots/_1283_Thread_Query_Desk_delphi.jpg)

#### _1283_Thread_Query_Desk（lazarus 构建）

ZDB2 演示 `_1283_Thread_Query_Desk` 在 lazarus 构建下的 `-shots` 实拍界面。

![_1283_Thread_Query_Desk lazarus](demos/screenshots/_1283_Thread_Query_Desk_lazarus.jpg)

#### _1284_Card_Book（delphi 构建）

ZDB2 演示 `_1284_Card_Book` 在 delphi 构建下的 `-shots` 实拍界面。

![_1284_Card_Book delphi](demos/screenshots/_1284_Card_Book_delphi.jpg)

#### _1284_Card_Book（lazarus 构建）

ZDB2 演示 `_1284_Card_Book` 在 lazarus 构建下的 `-shots` 实拍界面。

![_1284_Card_Book lazarus](demos/screenshots/_1284_Card_Book_lazarus.jpg)

#### _1285_PSS_Workbench（delphi 构建）

ZDB2 演示 `_1285_PSS_Workbench` 在 delphi 构建下的 `-shots` 实拍界面。

![_1285_PSS_Workbench delphi](demos/screenshots/_1285_PSS_Workbench_delphi.jpg)

#### _1286_PSS_Pro（delphi 构建）

ZDB2 演示 `_1286_PSS_Pro` 在 delphi 构建下的 `-shots` 实拍界面。

![_1286_PSS_Pro delphi](demos/screenshots/_1286_PSS_Pro_delphi.jpg)

#### _1286_PSS_Pro（lazarus 构建）

ZDB2 演示 `_1286_PSS_Pro` 在 lazarus 构建下的 `-shots` 实拍界面。

![_1286_PSS_Pro lazarus](demos/screenshots/_1286_PSS_Pro_lazarus.jpg)

#### _1287_MRP_Pro（delphi 构建）

ZDB2 演示 `_1287_MRP_Pro` 在 delphi 构建下的 `-shots` 实拍界面。

![_1287_MRP_Pro delphi](demos/screenshots/_1287_MRP_Pro_delphi.jpg)

#### _1287_MRP_Pro（lazarus 构建）

ZDB2 演示 `_1287_MRP_Pro` 在 lazarus 构建下的 `-shots` 实拍界面。

![_1287_MRP_Pro lazarus](demos/screenshots/_1287_MRP_Pro_lazarus.jpg)

#### _1288_POS_Pro（delphi 构建）

ZDB2 演示 `_1288_POS_Pro` 在 delphi 构建下的 `-shots` 实拍界面。

![_1288_POS_Pro delphi](demos/screenshots/_1288_POS_Pro_delphi.jpg)

#### _1288_POS_Pro（lazarus 构建）

ZDB2 演示 `_1288_POS_Pro` 在 lazarus 构建下的 `-shots` 实拍界面。

![_1288_POS_Pro lazarus](demos/screenshots/_1288_POS_Pro_lazarus.jpg)

---

## 作者

老张 (PassByYou888) — `passbyyou888@outlook.com`。仓库原址 GitHub `PassByYou888/ZDB2.0`；本重建版托管于 GitHub `PassByYou888/ZDB2.0`。
