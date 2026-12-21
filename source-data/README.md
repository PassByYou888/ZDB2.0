# source-data

本目录公开本次 ZDB2.0 发布树的构建源头，便于审计与复现。

- codebuilder/ZDB2.0.code_cfg：CodeBuilder (SourceCodeBuilderTool) 导出配置，10 条规则，从 `<core-lib>`\ 与 `<core-lib>`\ObjectData 母体收集源码并归集 `<demos>`\ / `<demos>`\ 的 ZDB2_Demo 演示、ZDB2Components 组件包与上游文档。原始绝对路径为开发机路径（`<core-lib>`\、`<demos>`、`<demos>`），复现时按本机盘符调整。
- codebuilder/ZDB2.0_ReplaceCode/Z.AES.pas、Z.Int128.pas：覆盖层，采用 Z-H265 洁净重写版并带 Delphi 37 兼容性修补（与 Z-Chart 相同的修补版本）；通过 Rule_3 先于 `<core-lib>`\ 根规则产出到 dep/。
- pascal-unit-rewriter/job.json：空规则任务单。本次保留母体 Z.* 原命名，不执行 PascalUnitRewriteTool 改名，仓库单元名与母体一致。

重跑注意：源文件在导出时由 CodeBuilder 统一为 CRLF、插入相对 include 指令；重新导出请输出到空 staging 目录，不要在仓库目录里直接跑 CodeBuilder。