# ZDB2.0 许可协议统一说明

> 适用项目：`ZDB2.0`（GitHub：`PassByYou888/ZDB2.0`）
> 规范版本：Z 系 GitHub 开源项目《许可协议统一规范》v1.0（2026-12-21）
> 整理基线：`main` 分支提交 `3eec8b0`（整理前 HEAD）；本文件只汇总许可事实，不替代根 `LICENSE` 与第三方许可原文，也不构成法律意见。

## 1. 结论速览

- 项目定位：Object Pascal 关系数据库与块存储引擎体系 + 46 台演示 + 组件包
- 根许可：**GPL-3.0-or-later**
- SPDX 标识：`GPL-3.0-or-later`
- 版权归属：Copyright (C) 2026 老张（PassByYou888）；第三方版权归各权利人
- 根许可全文：`LICENSE`（带项目归属头的完整 GPLv3 全文）
- 第三方材料登记：`THIRD_PARTY_NOTICES.md` 逐项清单 + `LICENSES/` 许可全文（Apache-2.0、LGPL-3.0、MIT）
- 许可结构：GPL-3.0-or-later 主许可 + 第三方组件各自许可（已登记）
- 商业分发关注度：**中**。第三方已登记且 AES/Int128 已换洁净实现；历史密码算法的来源未逐行复审，且项目由旧 MIT 版重建为 GPL。

## 2. 原创部分与许可范围

`src/` 为 ZDB2 本体（块存储、对象/层级存储、线程引擎、DataSet/SQL/事务/备份/压缩、Server 服务层、Tier、CLI 与组件注册单元），由作者原创并按 GPL-3.0-or-later 发布；`dep/` 是编译与运行所需的 Z 通用底座闭包，保留 `Z.*` 原名。

## 3. 第三方组件与派生来源

- `dep/Z.Delphi.JsonDataObjects.pas`：JsonDataObjects，MIT，Andreas Hausladen；全文 `LICENSES/MIT.txt`。
- `dep/Z.Cipher.imp_TBlowfish.inc`：mbed TLS 系 Blowfish 实现（Apache-2.0）；全文 `LICENSES/Apache-2.0.txt`。
- `dep/Z.MD5_32.obj`、`Z.MD5_64.obj`：历史汇编 MD5 辅助目标文件，按 LGPL-3.0-or-later 记录；全文 `LICENSES/LGPL-3.0.txt`。
- `Z.AES.pas` 与 `Z.Int128.pas`：已由覆盖层替换为 Z-H265 洁净重写版，并带 Delphi 37 兼容修补。
- 本仓库不包含 FFmpeg、H.264/H.265、MP3/AAC/FLAC/Opus、BASS、zAI 模型或 MySQL / PostgreSQL 代码。

## 4. 非代码资产、预编译产物与外部依赖

- demos 与 44 张质量 50 JPG 截图；演示依赖 LCL / VCL 标准控件，不含第三方控件包。
- 不随仓模型、字体或预编译第三方二进制。

## 5. 专利、标准与名称

- 数据库实现涉及的 SQL、压缩、加密算法可能存在第三方专利或标准必要专利；GPLv3 不提供专利许可。
- 历史 2021 GitHub 版 ZDB2.0（MIT）与本仓库是不同代码体系；旧版历史不保留，不得把旧版 MIT 套用到本仓库。

## 6. 分发义务与使用前自评

- 分发源码或二进制前：保留 `LICENSE`、版权声明与源文件头归属；随分发附带仓库现有 `THIRD_PARTY_NOTICES.md` 与 `LICENSES/` 中的第三方声明与全文。如项目为 GPL 许可，须按 GPLv3 提供对应源码并沿用同一许可。
- 修改第三方文件时：保留原版权头与许可声明，并注明修改内容与日期。
- 商业分发、闭源集成、应用商店或硬件内置前：逐项核对第 3、4、5 节的第三方条款与专利状态；GPL 项目不得把衍生作品改为闭源专有许可。
- 不接受任一残余风险时：先替换相关组件或取得授权，否则不要使用或分发。

## 7. 残余风险与待办

- `Z.Cipher` 的 Serpent / MARS / Twofish / RC6 等历史实现来源边界未在本次逐行重新审计。
- `Z.Int128.pas` 记录布局为兼容母体闭包而保留，仅做编译兼容性验证。
- 仅 Windows x64 编译验证（46/46），未做单元测试套件与长期压测；Linux/macOS 未编译。

## 8. 维护规则

- 根 `LICENSE` 是根许可的唯一权威文本；本文件只做汇总，冲突时以根许可与第三方原文为准。
- 新增或升级第三方代码、资源、预编译产物时，同步更新 `THIRD_PARTY_NOTICES.md`、`LICENSES/`、源文件头与本文件。
- 第三方许可不得被根许可覆盖或重写；不得删除上游版权头与许可文本。
- 修改本文件须更新整理日期与基线提交。

## 9. 声明

本文件不构成法律意见，不提供专利 FTO 分析，也不构成权利无瑕疵担保。采用前请按自身使用场景核对全部许可原文；有商业或合规疑问时咨询专业律师。
