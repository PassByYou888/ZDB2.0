# ZDB2.0 演示索引

共 46 个工程：Delphi 23 台（demos/delphi，VCL .dpr/.dproj）与 Lazarus 23 台（demos/lazarus，LCL .lpr/.lpi），两平台同名工程一一对应。公共单元位于 demos/delphi/common（Z.Busy.pas、Z.Err.pas）与 demos/lazarus/Common（Z.Busy.pas、Z.Err.pas、ZDB2Demo.Kit.pas）。

## 构建

在仓库根目录执行：

    pmmake demos\pmmake.pms
    pmmake --build-tree=demos\lazarus --jobs=8 --mode=Release
    pmmake --build-tree=demos\delphi --jobs=8 --mode=Release

pmmake 会把每台 demo 的工程文件重写为相对路径（unitpath 指向 ..\src 与 ..\dep）。产物输出到 demos/delphi/Binary 与 demos/lazarus/Binary，中间文件在 demos/Temp（均已 gitignore）。

## 截图

demos/screenshots 收录 44 张质量 50 的 JPG（每台 demo 一张；Lazarus 的 _1268_Nightly_Close 与 _1285_PSS_Workbench 在 -shots 自动运行时未产出 PNG，故缺少这两张 Lazarus 截图，Delphi 对应截图齐全）。首页 README 末尾逐张带说明嵌入。

## 演示列表

- `_1250_ZDB2_Components_Demo` — Delphi 工程 demos/delphi/_1250_ZDB2_Components_Demo；Lazarus 工程 demos/lazarus/_1250_ZDB2_Components_Demo；截图 demos/screenshots/ 下同名 _delphi.jpg / _lazarus.jpg（若有）。
- `_1251_ZDB2_Scale_Probe` — Delphi 工程 demos/delphi/_1251_ZDB2_Scale_Probe；Lazarus 工程 demos/lazarus/_1251_ZDB2_Scale_Probe；截图 demos/screenshots/ 下同名 _delphi.jpg / _lazarus.jpg（若有）。
- `_1252_ZDB2_Crash_Test` — Delphi 工程 demos/delphi/_1252_ZDB2_Crash_Test；Lazarus 工程 demos/lazarus/_1252_ZDB2_Crash_Test；截图 demos/screenshots/ 下同名 _delphi.jpg / _lazarus.jpg（若有）。
- `_1260_Fabric_Inspect_Demo` — Delphi 工程 demos/delphi/_1260_Fabric_Inspect_Demo；Lazarus 工程 demos/lazarus/_1260_Fabric_Inspect_Demo；截图 demos/screenshots/ 下同名 _delphi.jpg / _lazarus.jpg（若有）。
- `_1261_Doc_Import_Reconcile` — Delphi 工程 demos/delphi/_1261_Doc_Import_Reconcile；Lazarus 工程 demos/lazarus/_1261_Doc_Import_Reconcile；截图 demos/screenshots/ 下同名 _delphi.jpg / _lazarus.jpg（若有）。
- `_1262_Delete_Recovery_Demo` — Delphi 工程 demos/delphi/_1262_Delete_Recovery_Demo；Lazarus 工程 demos/lazarus/_1262_Delete_Recovery_Demo；截图 demos/screenshots/ 下同名 _delphi.jpg / _lazarus.jpg（若有）。
- `_1263_Customer_Merge_Demo` — Delphi 工程 demos/delphi/_1263_Customer_Merge_Demo；Lazarus 工程 demos/lazarus/_1263_Customer_Merge_Demo；截图 demos/screenshots/ 下同名 _delphi.jpg / _lazarus.jpg（若有）。
- `_1264_Batch_Price_Transaction` — Delphi 工程 demos/delphi/_1264_Batch_Price_Transaction；Lazarus 工程 demos/lazarus/_1264_Batch_Price_Transaction；截图 demos/screenshots/ 下同名 _delphi.jpg / _lazarus.jpg（若有）。
- `_1265_Large_Table_Paging` — Delphi 工程 demos/delphi/_1265_Large_Table_Paging；Lazarus 工程 demos/lazarus/_1265_Large_Table_Paging；截图 demos/screenshots/ 下同名 _delphi.jpg / _lazarus.jpg（若有）。
- `_1266_Field_Type_Desk` — Delphi 工程 demos/delphi/_1266_Field_Type_Desk；Lazarus 工程 demos/lazarus/_1266_Field_Type_Desk；截图 demos/screenshots/ 下同名 _delphi.jpg / _lazarus.jpg（若有）。
- `_1267_Order_Desk` — Delphi 工程 demos/delphi/_1267_Order_Desk；Lazarus 工程 demos/lazarus/_1267_Order_Desk；截图 demos/screenshots/ 下同名 _delphi.jpg / _lazarus.jpg（若有）。
- `_1268_Nightly_Close` — Delphi 工程 demos/delphi/_1268_Nightly_Close；Lazarus 工程 demos/lazarus/_1268_Nightly_Close；截图 demos/screenshots/ 下同名 _delphi.jpg / _lazarus.jpg（若有）。
- `_1269_Data_Quality_Audit` — Delphi 工程 demos/delphi/_1269_Data_Quality_Audit；Lazarus 工程 demos/lazarus/_1269_Data_Quality_Audit；截图 demos/screenshots/ 下同名 _delphi.jpg / _lazarus.jpg（若有）。
- `_1270_ZDB2_Tool` — Delphi 工程 demos/delphi/_1270_ZDB2_Tool；Lazarus 工程 demos/lazarus/_1270_ZDB2_Tool；截图 demos/screenshots/ 下同名 _delphi.jpg / _lazarus.jpg（若有）。
- `_1280_Inventory_Trade` — Delphi 工程 demos/delphi/_1280_Inventory_Trade；Lazarus 工程 demos/lazarus/_1280_Inventory_Trade；截图 demos/screenshots/ 下同名 _delphi.jpg / _lazarus.jpg（若有）。
- `_1281_Production_Order` — Delphi 工程 demos/delphi/_1281_Production_Order；Lazarus 工程 demos/lazarus/_1281_Production_Order；截图 demos/screenshots/ 下同名 _delphi.jpg / _lazarus.jpg（若有）。
- `_1282_Receivable_Payable` — Delphi 工程 demos/delphi/_1282_Receivable_Payable；Lazarus 工程 demos/lazarus/_1282_Receivable_Payable；截图 demos/screenshots/ 下同名 _delphi.jpg / _lazarus.jpg（若有）。
- `_1283_Thread_Query_Desk` — Delphi 工程 demos/delphi/_1283_Thread_Query_Desk；Lazarus 工程 demos/lazarus/_1283_Thread_Query_Desk；截图 demos/screenshots/ 下同名 _delphi.jpg / _lazarus.jpg（若有）。
- `_1284_Card_Book` — Delphi 工程 demos/delphi/_1284_Card_Book；Lazarus 工程 demos/lazarus/_1284_Card_Book；截图 demos/screenshots/ 下同名 _delphi.jpg / _lazarus.jpg（若有）。
- `_1285_PSS_Workbench` — Delphi 工程 demos/delphi/_1285_PSS_Workbench；Lazarus 工程 demos/lazarus/_1285_PSS_Workbench；截图 demos/screenshots/ 下同名 _delphi.jpg / _lazarus.jpg（若有）。
- `_1286_PSS_Pro` — Delphi 工程 demos/delphi/_1286_PSS_Pro；Lazarus 工程 demos/lazarus/_1286_PSS_Pro；截图 demos/screenshots/ 下同名 _delphi.jpg / _lazarus.jpg（若有）。
- `_1287_MRP_Pro` — Delphi 工程 demos/delphi/_1287_MRP_Pro；Lazarus 工程 demos/lazarus/_1287_MRP_Pro；截图 demos/screenshots/ 下同名 _delphi.jpg / _lazarus.jpg（若有）。
- `_1288_POS_Pro` — Delphi 工程 demos/delphi/_1288_POS_Pro；Lazarus 工程 demos/lazarus/_1288_POS_Pro；截图 demos/screenshots/ 下同名 _delphi.jpg / _lazarus.jpg（若有）。