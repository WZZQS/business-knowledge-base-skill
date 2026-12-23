# business-knowledge-base

面向 Agent Skills 的业务知识库构建与治理方法论。当前版本 **2.10.0**。

这个仓库是 producer skill：用于在没有业务知识库的代码库中建库，或维护已有知识库的治理机制（登记、对账、双状态基线、分支门禁、自检工具、迁移）。消费已有知识库回答业务问题的 skill 是配套仓库 [using-business-knowledge-base-skill](https://github.com/WZZQS/using-business-knowledge-base-skill)。

## 安装

两个 skill 需要安装为同级目录，`kb contract` 会同时检查两端的版本。

```powershell
git clone https://github.com/WZZQS/business-knowledge-base-skill.git "$HOME\.dsh\skills\business-knowledge-base"
git clone https://github.com/WZZQS/using-business-knowledge-base-skill.git "$HOME\.dsh\skills\using-business-knowledge-base"
```

也支持安装到其他 Agent Skills 目录。`references/tools/` 内是 Windows PowerShell 5.1 参考实现；方法论本身与语言、框架无关。

## 快速验证

```powershell
$tools = "$HOME\.dsh\skills\business-knowledge-base\references\tools"
powershell -NoProfile -ExecutionPolicy Bypass -File "$tools\kb.ps1" version
powershell -NoProfile -ExecutionPolicy Bypass -File "$tools\check-tool-contract.ps1"
python "$HOME\.dsh\skills\business-knowledge-base\references\tools\tests\test_regressions.py"
```

## 使用入口

- [SKILL.md](SKILL.md)：触发条件、建库与维护流程、核心原则。
- [references/tools/PORTING.md](references/tools/PORTING.md)：工具契约、配置键、退出码与移植自测。
- [references/tools/tests/test_regressions.py](references/tools/tests/test_regressions.py)：29 项临时仓库回归测试。

新库先运行 `kb init`，再运行 `kb reconcile` 生成已验证基线。已有 2.9.0 或更早状态升级到 schema 3 时，必须显式执行 `kb migrate -All`（完整非浅克隆历史、单根提交）或 `kb migrate -From <已审边界>`；迁移会清空 `verifiedThrough`，之后重新运行完整 `kb reconcile`。
