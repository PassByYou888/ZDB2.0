# THIRD_PARTY_NOTICES — 第三方来源、版权与许可说明

本文档记录 `ZDB2.0` 仓库（GitHub: `PassByYou888/ZDB2.0`）中不属于作者（老张 / PassByYou888）完全原创的代码、文档、算法与资源，以及它们各自的版权和许可。本文档与 `LICENSES/` 一起构成仓库的第三方许可合规材料；不是法律意见，也不构成权利无瑕疵担保。

## 总体结论

- 本仓库以 GPL-3.0-or-later 分发；根目录 LICENSE 为带项目归属头的完整 GPLv3 全文。本项目由 2021 年 GitHub 版 ZDB2.0（MIT）重建为 2026 年母体 CoreLibrary 的现代 ZDB2 体系，许可证随母体统一为 GPL-3.0-or-later。
- src/ 为 ZDB2 本体（块存储引擎 Z.ZDB2、对象存储与层级数据库 Z.ZDB / ZDB.ObjectData_LIB、线程存储引擎、DataSet / SQL / 事务 / 备份 / 压缩、Server 服务层、Tier、Tool.CLI 与 ZDB2Components 组件注册单元），保留母体 Z.* 原名，未做改名。除下文列出的历史密码学组件边界外，均为作者原创。
- dep/ 是编译与运行本库所必需的 Z 通用底座闭包（Z.Core、Z.Cipher、Z.Compress、Z.Json、Z.MemoryStream、Z.UnicodeMixedLib、Z.Geometry、Z.LZ4、Z.MD5、Z.Snappy、Z.DFE、Z.Expression 等及其 include 文件与 MD5 汇编目标文件），保留 Z.* 原名。其中并非全部作者原创的组件如下：
  - Z.Delphi.JsonDataObjects.pas：JsonDataObjects，MIT 许可（作者 Andreas Hausladen / rvelthuis 项目），全文见 LICENSES/MIT.txt。
  - Z.Cipher 中的 Blowfish 相关实现（Z.Cipher.imp_TBlowfish.inc）为历史公开算法实现并注明来自 mbed TLS 系（Apache-2.0），全文见 LICENSES/Apache-2.0.txt。
  - Z.MD5_32.obj / Z.MD5_64.obj 为历史汇编 MD5 辅助目标文件（LGPL-3.0-or-later 归属记录），全文见 LICENSES/LGPL-3.0.txt。
  - Z.AES.pas 与 Z.Int128.pas 在本次导出中由覆盖层替换为 Z-H265 洁净重写版（文件头声明独立重写、不使用第三方 AES / Int128 代码），并带 Delphi 37 兼容性修补（与 Z-Chart 2026-12-21 所用修补版一致）。
- docs/README.md 为作者原创的文档索引与模块地图；母体设计文档与知识库（含对 MySQL、PostgreSQL 等产品名称的对照性提及）因含 Markdown 表格未随本仓库转载，仓库内不包含其代码或原文。
- demos/ 为作者原创的 Delphi 与 Lazarus ZDB2 演示程序，依赖 LCL / VCL 标准控件与上述 src、dep 单元；不包含第三方控件包。
- 本仓库不包含 FFmpeg 源码或共享库、H.264/H.265、MP3/AAC/FLAC/Opus 音频编解码器、BASS 专有库、zAI 模型或 MySQL / PostgreSQL 代码。

## 残余风险与边界

- 密码学：Z.Cipher 的 Serpent / MARS / Twofish / RC6 等历史实现的来源边界见母体知识库记录，本次未逐行重新审计；Z.AES.pas 为 FIPS-197 洁净实现，但仍建议在合规场景自行做独立审查。AES 等密码学算法的专利与出口合规风险由使用者自行评估。
- Z.Int128.pas 的记录布局为兼容母体闭包而保留，仅做了编译兼容性验证。
- 本仓库仅在 Windows x64 上完成 Delphi 37 与 Lazarus 4.8 / FPC 3.2.2 全量编译验证（46/46 工程通过），未在 Linux / macOS 编译，未做单元测试套件与长期压测；demos 的 -shots 截图由程序自动运行产生，部分 demo 在收集截图后未自动退出而被结束进程，仅影响截图流程，不影响编译结论。
- 若发现任何文件中仍残留未注明的第三方代码，请以源码文件头声明与上游许可证原文为准，并向维护者反馈以便后续修订。