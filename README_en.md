# ZDB2.0 — Object Pascal relational database and block-storage suite

> **Z-series open-source navigation**: this project is part of the Z-series open-source ecosystem. Project entry [zpascal.net/capability/zdb2-suite.html](https://zpascal.net/capability/zdb2-suite.html) · Capability and download overview [zpascal.net](https://zpascal.net/) · Desktop workbench [Z-Studio](https://zpascal.net/zstudio.html) · GitHub [@PassByYou888](https://github.com/PassByYou888) · Feedback [Issues](https://github.com/PassByYou888/ZDB2.0/issues)

> Chinese version: [README.md](README.md) | English version: [README_en.md](README_en.md)

> **Development philosophy: human-centered, AI-assisted.** All of Lao Zhang's projects follow this principle: without AI, people can still competently take over and continue the existing development. For example, you can take a repository's code and carry on development completely independently of AI, relying on the source code, documentation and standard engineering workflows; AI is a force that accelerates development, not a barrier to taking over a project.

**ZDB2.0 is the open-source repository of the modern ZDB2 database family: pure Object Pascal (Delphi / Free Pascal / Lazarus), covering the block-storage engine, object and hierarchical storage, thread storage engines, the DataSet + SQL + scripting layer, transactions / backup / compaction, the service layer (Server, Auth, Catalog, Tier), the command-line tool, the Delphi / Lazarus component package and 46 demo projects.** Mother-tree `Z.*` unit names are kept; license GPL-3.0-or-later.

> This repository is a **full rebuild** of the 2021 ZDB2.0 prototype into the 2026 CoreLibrary ZDB2 family; the old history is not carried over.

---

## Repository layout

- `src/` — ZDB2 proper, 54 files (52 `.pas` + 2 `.inc`): block engine `Z.ZDB2.pas`, `Z.ZDB.pas` and `Z.ZDB.ObjectData_LIB.pas`, hierarchical database / local manager / engine / file packages (`Z.ZDB.Engine`, `Z.ZDB.LocalManager`, `Z.ZDB.FilePackage_LIB`, `Z.ZDB.FileIndexPackage_LIB`, `Z.ZDB.HashField_LIB`, `Z.ZDB.HashItem_LIB`, `Z.ZDB.ItemStream_LIB`), thread engines (`Z.ZDB2.Thread`, `.Queue`, `.LargeData`, `.LiteData`, `.APP`, `.Pair_MD5_Stream`, `.Pair_String_Stream`), structures and encoders (`Z.ZDB2.HS/HV/NM/TE/DFE/Json/MEM64/MS64`, `Z.ZDB2.FileEncoder`), the DataSet layer (`Z.ZDB2.DataSet.Dataset / Table / Row / Index / Types / Trans / Connection / SQL / Script / Script.Lang / Tools / Backup / Backup.Manager / Backup.Gate / Compact`), the service layer (`Z.ZDB2.Server.Types / Catalog / Auth / Data / Service / Host / Client`, `Z.ZDB2.Tier`, `Z.ZDB2.Tool.CLI`, `Z.ZDB2.ObjectDataManager`) and the memory hook (`Z.MH_ZDB.pas` with `Z.MH_*.inc`).
- `dep/` — shared Z foundation closure, 101 files (49 `.pas`, 48 `.inc`, 2 `.asm`, 2 `.obj`): Z.Core, Z.Cipher, Z.Compress, Z.Json, Z.MemoryStream, Z.UnicodeMixedLib, Z.Geometry, Z.LZ4_Pas, Z.MD5, Z.Snappy_Pas, Z.DFE, Z.Expression and more. `Z.AES.pas` and `Z.Int128.pas` are clean-room rewrites with the Delphi 37 compatibility patch.
- `components/ZDB2Components/` — the ZDB2 component package (Delphi `.dpk/.dproj` and Lazarus `.lpk`) registering `TZDB2DataSet`, with icons, resources and build scripts.
- `demos/` — 46 demo projects: 23 Delphi (VCL) + 23 Lazarus (LCL), with `pmmake.pms`; `demos/screenshots/` holds 44 quality-50 JPG captures.
- `docs/` — `docs/README.md`: doc index, module map, verification record; upstream design docs and the knowledge base are not republished because they rely on Markdown tables (see that file).
- `source-data/` — public CodeBuilder config `ZDB2.0.code_cfg`, the `ZDB2.0_ReplaceCode` overlay and the empty PascalUnitRewriter job record.

---

## Quick start

1. Build all demos from the repository root: `pmmake demos\pmmake.pms` then `pmmake --build-tree=demos\lazarus --jobs=8 --mode=Release` and `pmmake --build-tree=demos\delphi --jobs=8 --mode=Release`.
2. Use the source directly: add `src` and `dep` to the Delphi / FPC unit search path; all include directives are relative paths inside the repository (e.g. `..\dep\Z.Define.inc`).
3. Service layer: entry units are `src\Z.ZDB2.Server.*.pas` and `Z.ZDB2.Tier.pas`; design notes live in the upstream CoreLibrary (see `docs/README.md`).
4. Component package: sources, icons, resources and `Build-Package.ps1` live in `components/ZDB2Components/`; build `src` and `dep` first.

---

## Build verification (2026-12-21)

- Export: CodeBuilder with `ZDB2.0.code_cfg` (7 rules) — `files selected 519 / errors 0 / directives bad 0 / RESULT SUCCESS`; idempotent on re-run.
- Project generation: `pmmake demos\pmmake.pms` -> `projects=46 dproj=23 lpi=23 failed=0 warnings=0` with relative paths only.
- Full Release / Win64 compile: Lazarus 4.8 / FPC 3.2.2 `tree=23 ok=23 failed=0 skipped=0` (~83.5 s); Delphi 37 `tree=23 ok=23 failed=0 skipped=0` (~42.6 s). 46/46 green.
- Naming: no PascalUnitRewriteTool rename pass; the `Z.*` unit names are kept (identity), matching the empty `source-data/pascal-unit-rewriter/job.json`.
- Not verified: Linux / macOS builds, unit tests, long stress runs; demos were only run for `-shots` screenshot capture.

---

## Boundaries and limits

- Compiled and verified on Windows x64 with both compilers only; Linux / macOS not built or verified.
- No unit-test run; service and thread-engine correctness refers to the server acceptance record kept in the upstream CoreLibrary (not republished here; see `docs/README.md`).
- The `zsources` mirror of `components/ZDB2Components` is not committed (generated by `Build-Package.ps1` at build time).
- Captures show only the first or second automated page state, not every business page; see `demos/README.md`.

---

## Licensing and legal risk checklist (read before use)

1. Distributed under GPL-3.0-or-later: redistribution requires GPLv3 source and license text; see `LICENSE`.
2. Third-party components: JsonDataObjects (MIT), Blowfish (Apache-2.0), MD5 assembly objects (LGPL-3.0-or-later) and clean-room Z.AES / Z.Int128; per-item attribution in `THIRD_PARTY_NOTICES.md` and `LICENSES/`.
3. Cryptographic patent, export and compliance risks (AES, Blowfish, Serpent / MARS / Twofish / RC6) are for the user to evaluate; no warranty of “zero risk”.
4. Provided “as is” without any express or implied warranty; this checklist is not legal advice.

---

## Dependencies

- This repository is a standalone project and declares no mandatory dependency on other repositories in the family; toolchains, third-party components, models and other build/runtime requirements are described in the corresponding sections above.

---

## Technology Systems

Classified by source files:

- Object Data & Storage (S02)
- Core Library (S01)

---

## Code Statistics

- Code lines (non-empty, non-comment): 295,901
- Physical lines: 363,959
- Code files: 350
- Language breakdown: Pascal 295,357 (99.8%); ASM 415 (0.1%); Shell/Bat/PS 129 (0.0%)
- Counting rules: code lines are non-empty, non-comment lines; binaries and form/project descriptor files are excluded.

---

## Hypothetical AI Regeneration Cost Estimate

> Note: This repository was not necessarily written entirely by AI; much of the code may be human-written. The figures below are only a hypothetical budget for regenerating the entire codebase with AI from scratch, not actual expenses. Based on December 2026 API list prices (1 USD ≈ 7.1 CNY), assuming daytime work (no DeepSeek off-peak discount) and, based on statistical estimates, an average of 3 or more failed attempts per project; here we conservatively assume 3 failures (1 success + 3 failed retries = 4 attempts in total), with 5x source tokens for input and 2x for output per attempt, excluding caching and Batch discounts.
>
> No project is conjured out of thin air: every project is built through repeated failures, setbacks, and retries, which is the normal way an AI agent develops software. Before agents and the AI era became mainstream, the author also frequently overturned his own designs and architectures; each overturn was a step forward, and each overturn meant starting over from scratch. Traces of this evolution can be seen in projects such as ZServer4D and in the path from ZNet to ZNetV2.

- Source size: about 3,511,327 tokens (estimated at 3.34 characters/token)
- Estimated token consumption: about 70,226,540 input tokens, about 28,090,616 output tokens
- DeepSeek (deepseek-v4-pro daytime): about ¥1,390 ($196)
- Claude (Claude Sonnet 5.5/5.6): about ¥2,992 ($421)
- GPT (GPT-6.2 Sol): about ¥2,992 ($421)

---

## Demo screenshots

All captures below were taken by the compiled demos with `-shots <dir>` on a Windows desktop; original PNGs were converted to quality-50 JPG. One image per demo build; the Lazarus builds of _1268_Nightly_Close and _1285_PSS_Workbench produced no PNG, so only their Delphi shot exists.

#### _1250_ZDB2_Components_Demo (delphi build)

Captured from the `-shots` run of ZDB2 demo `_1250_ZDB2_Components_Demo` (delphi build).

![_1250_ZDB2_Components_Demo delphi](demos/screenshots/_1250_ZDB2_Components_Demo_delphi.jpg)

#### _1250_ZDB2_Components_Demo (lazarus build)

Captured from the `-shots` run of ZDB2 demo `_1250_ZDB2_Components_Demo` (lazarus build).

![_1250_ZDB2_Components_Demo lazarus](demos/screenshots/_1250_ZDB2_Components_Demo_lazarus.jpg)

#### _1251_ZDB2_Scale_Probe (delphi build)

Captured from the `-shots` run of ZDB2 demo `_1251_ZDB2_Scale_Probe` (delphi build).

![_1251_ZDB2_Scale_Probe delphi](demos/screenshots/_1251_ZDB2_Scale_Probe_delphi.jpg)

#### _1251_ZDB2_Scale_Probe (lazarus build)

Captured from the `-shots` run of ZDB2 demo `_1251_ZDB2_Scale_Probe` (lazarus build).

![_1251_ZDB2_Scale_Probe lazarus](demos/screenshots/_1251_ZDB2_Scale_Probe_lazarus.jpg)

#### _1252_ZDB2_Crash_Test (delphi build)

Captured from the `-shots` run of ZDB2 demo `_1252_ZDB2_Crash_Test` (delphi build).

![_1252_ZDB2_Crash_Test delphi](demos/screenshots/_1252_ZDB2_Crash_Test_delphi.jpg)

#### _1252_ZDB2_Crash_Test (lazarus build)

Captured from the `-shots` run of ZDB2 demo `_1252_ZDB2_Crash_Test` (lazarus build).

![_1252_ZDB2_Crash_Test lazarus](demos/screenshots/_1252_ZDB2_Crash_Test_lazarus.jpg)

#### _1260_Fabric_Inspect_Demo (delphi build)

Captured from the `-shots` run of ZDB2 demo `_1260_Fabric_Inspect_Demo` (delphi build).

![_1260_Fabric_Inspect_Demo delphi](demos/screenshots/_1260_Fabric_Inspect_Demo_delphi.jpg)

#### _1260_Fabric_Inspect_Demo (lazarus build)

Captured from the `-shots` run of ZDB2 demo `_1260_Fabric_Inspect_Demo` (lazarus build).

![_1260_Fabric_Inspect_Demo lazarus](demos/screenshots/_1260_Fabric_Inspect_Demo_lazarus.jpg)

#### _1261_Doc_Import_Reconcile (delphi build)

Captured from the `-shots` run of ZDB2 demo `_1261_Doc_Import_Reconcile` (delphi build).

![_1261_Doc_Import_Reconcile delphi](demos/screenshots/_1261_Doc_Import_Reconcile_delphi.jpg)

#### _1261_Doc_Import_Reconcile (lazarus build)

Captured from the `-shots` run of ZDB2 demo `_1261_Doc_Import_Reconcile` (lazarus build).

![_1261_Doc_Import_Reconcile lazarus](demos/screenshots/_1261_Doc_Import_Reconcile_lazarus.jpg)

#### _1262_Delete_Recovery_Demo (delphi build)

Captured from the `-shots` run of ZDB2 demo `_1262_Delete_Recovery_Demo` (delphi build).

![_1262_Delete_Recovery_Demo delphi](demos/screenshots/_1262_Delete_Recovery_Demo_delphi.jpg)

#### _1262_Delete_Recovery_Demo (lazarus build)

Captured from the `-shots` run of ZDB2 demo `_1262_Delete_Recovery_Demo` (lazarus build).

![_1262_Delete_Recovery_Demo lazarus](demos/screenshots/_1262_Delete_Recovery_Demo_lazarus.jpg)

#### _1263_Customer_Merge_Demo (delphi build)

Captured from the `-shots` run of ZDB2 demo `_1263_Customer_Merge_Demo` (delphi build).

![_1263_Customer_Merge_Demo delphi](demos/screenshots/_1263_Customer_Merge_Demo_delphi.jpg)

#### _1263_Customer_Merge_Demo (lazarus build)

Captured from the `-shots` run of ZDB2 demo `_1263_Customer_Merge_Demo` (lazarus build).

![_1263_Customer_Merge_Demo lazarus](demos/screenshots/_1263_Customer_Merge_Demo_lazarus.jpg)

#### _1264_Batch_Price_Transaction (delphi build)

Captured from the `-shots` run of ZDB2 demo `_1264_Batch_Price_Transaction` (delphi build).

![_1264_Batch_Price_Transaction delphi](demos/screenshots/_1264_Batch_Price_Transaction_delphi.jpg)

#### _1264_Batch_Price_Transaction (lazarus build)

Captured from the `-shots` run of ZDB2 demo `_1264_Batch_Price_Transaction` (lazarus build).

![_1264_Batch_Price_Transaction lazarus](demos/screenshots/_1264_Batch_Price_Transaction_lazarus.jpg)

#### _1265_Large_Table_Paging (delphi build)

Captured from the `-shots` run of ZDB2 demo `_1265_Large_Table_Paging` (delphi build).

![_1265_Large_Table_Paging delphi](demos/screenshots/_1265_Large_Table_Paging_delphi.jpg)

#### _1265_Large_Table_Paging (lazarus build)

Captured from the `-shots` run of ZDB2 demo `_1265_Large_Table_Paging` (lazarus build).

![_1265_Large_Table_Paging lazarus](demos/screenshots/_1265_Large_Table_Paging_lazarus.jpg)

#### _1266_Field_Type_Desk (delphi build)

Captured from the `-shots` run of ZDB2 demo `_1266_Field_Type_Desk` (delphi build).

![_1266_Field_Type_Desk delphi](demos/screenshots/_1266_Field_Type_Desk_delphi.jpg)

#### _1266_Field_Type_Desk (lazarus build)

Captured from the `-shots` run of ZDB2 demo `_1266_Field_Type_Desk` (lazarus build).

![_1266_Field_Type_Desk lazarus](demos/screenshots/_1266_Field_Type_Desk_lazarus.jpg)

#### _1267_Order_Desk (delphi build)

Captured from the `-shots` run of ZDB2 demo `_1267_Order_Desk` (delphi build).

![_1267_Order_Desk delphi](demos/screenshots/_1267_Order_Desk_delphi.jpg)

#### _1267_Order_Desk (lazarus build)

Captured from the `-shots` run of ZDB2 demo `_1267_Order_Desk` (lazarus build).

![_1267_Order_Desk lazarus](demos/screenshots/_1267_Order_Desk_lazarus.jpg)

#### _1268_Nightly_Close (delphi build)

Captured from the `-shots` run of ZDB2 demo `_1268_Nightly_Close` (delphi build).

![_1268_Nightly_Close delphi](demos/screenshots/_1268_Nightly_Close_delphi.jpg)

#### _1269_Data_Quality_Audit (delphi build)

Captured from the `-shots` run of ZDB2 demo `_1269_Data_Quality_Audit` (delphi build).

![_1269_Data_Quality_Audit delphi](demos/screenshots/_1269_Data_Quality_Audit_delphi.jpg)

#### _1269_Data_Quality_Audit (lazarus build)

Captured from the `-shots` run of ZDB2 demo `_1269_Data_Quality_Audit` (lazarus build).

![_1269_Data_Quality_Audit lazarus](demos/screenshots/_1269_Data_Quality_Audit_lazarus.jpg)

#### _1270_ZDB2_Tool (delphi build)

Captured from the `-shots` run of ZDB2 demo `_1270_ZDB2_Tool` (delphi build).

![_1270_ZDB2_Tool delphi](demos/screenshots/_1270_ZDB2_Tool_delphi.jpg)

#### _1270_ZDB2_Tool (lazarus build)

Captured from the `-shots` run of ZDB2 demo `_1270_ZDB2_Tool` (lazarus build).

![_1270_ZDB2_Tool lazarus](demos/screenshots/_1270_ZDB2_Tool_lazarus.jpg)

#### _1280_Inventory_Trade (delphi build)

Captured from the `-shots` run of ZDB2 demo `_1280_Inventory_Trade` (delphi build).

![_1280_Inventory_Trade delphi](demos/screenshots/_1280_Inventory_Trade_delphi.jpg)

#### _1280_Inventory_Trade (lazarus build)

Captured from the `-shots` run of ZDB2 demo `_1280_Inventory_Trade` (lazarus build).

![_1280_Inventory_Trade lazarus](demos/screenshots/_1280_Inventory_Trade_lazarus.jpg)

#### _1281_Production_Order (delphi build)

Captured from the `-shots` run of ZDB2 demo `_1281_Production_Order` (delphi build).

![_1281_Production_Order delphi](demos/screenshots/_1281_Production_Order_delphi.jpg)

#### _1281_Production_Order (lazarus build)

Captured from the `-shots` run of ZDB2 demo `_1281_Production_Order` (lazarus build).

![_1281_Production_Order lazarus](demos/screenshots/_1281_Production_Order_lazarus.jpg)

#### _1282_Receivable_Payable (delphi build)

Captured from the `-shots` run of ZDB2 demo `_1282_Receivable_Payable` (delphi build).

![_1282_Receivable_Payable delphi](demos/screenshots/_1282_Receivable_Payable_delphi.jpg)

#### _1282_Receivable_Payable (lazarus build)

Captured from the `-shots` run of ZDB2 demo `_1282_Receivable_Payable` (lazarus build).

![_1282_Receivable_Payable lazarus](demos/screenshots/_1282_Receivable_Payable_lazarus.jpg)

#### _1283_Thread_Query_Desk (delphi build)

Captured from the `-shots` run of ZDB2 demo `_1283_Thread_Query_Desk` (delphi build).

![_1283_Thread_Query_Desk delphi](demos/screenshots/_1283_Thread_Query_Desk_delphi.jpg)

#### _1283_Thread_Query_Desk (lazarus build)

Captured from the `-shots` run of ZDB2 demo `_1283_Thread_Query_Desk` (lazarus build).

![_1283_Thread_Query_Desk lazarus](demos/screenshots/_1283_Thread_Query_Desk_lazarus.jpg)

#### _1284_Card_Book (delphi build)

Captured from the `-shots` run of ZDB2 demo `_1284_Card_Book` (delphi build).

![_1284_Card_Book delphi](demos/screenshots/_1284_Card_Book_delphi.jpg)

#### _1284_Card_Book (lazarus build)

Captured from the `-shots` run of ZDB2 demo `_1284_Card_Book` (lazarus build).

![_1284_Card_Book lazarus](demos/screenshots/_1284_Card_Book_lazarus.jpg)

#### _1285_PSS_Workbench (delphi build)

Captured from the `-shots` run of ZDB2 demo `_1285_PSS_Workbench` (delphi build).

![_1285_PSS_Workbench delphi](demos/screenshots/_1285_PSS_Workbench_delphi.jpg)

#### _1286_PSS_Pro (delphi build)

Captured from the `-shots` run of ZDB2 demo `_1286_PSS_Pro` (delphi build).

![_1286_PSS_Pro delphi](demos/screenshots/_1286_PSS_Pro_delphi.jpg)

#### _1286_PSS_Pro (lazarus build)

Captured from the `-shots` run of ZDB2 demo `_1286_PSS_Pro` (lazarus build).

![_1286_PSS_Pro lazarus](demos/screenshots/_1286_PSS_Pro_lazarus.jpg)

#### _1287_MRP_Pro (delphi build)

Captured from the `-shots` run of ZDB2 demo `_1287_MRP_Pro` (delphi build).

![_1287_MRP_Pro delphi](demos/screenshots/_1287_MRP_Pro_delphi.jpg)

#### _1287_MRP_Pro (lazarus build)

Captured from the `-shots` run of ZDB2 demo `_1287_MRP_Pro` (lazarus build).

![_1287_MRP_Pro lazarus](demos/screenshots/_1287_MRP_Pro_lazarus.jpg)

#### _1288_POS_Pro (delphi build)

Captured from the `-shots` run of ZDB2 demo `_1288_POS_Pro` (delphi build).

![_1288_POS_Pro delphi](demos/screenshots/_1288_POS_Pro_delphi.jpg)

#### _1288_POS_Pro (lazarus build)

Captured from the `-shots` run of ZDB2 demo `_1288_POS_Pro` (lazarus build).

![_1288_POS_Pro lazarus](demos/screenshots/_1288_POS_Pro_lazarus.jpg)

---

## Author

Lao Zhang (PassByYou888) — `passbyyou888@outlook.com`. Upstream GitHub: `PassByYou888/ZDB2.0`; this rebuilt repository is hosted at GitHub `PassByYou888/ZDB2.0`.
