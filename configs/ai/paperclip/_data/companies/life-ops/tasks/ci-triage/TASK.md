---
name: CI Failure Triage
slug: ci-triage
assignee: ci-triage
project: life-ops
recurring: true
---

读取 webhook payload（`repo`、`workflow`、`branch`、`sha`、`url`、`run_id`、`attempt`、`failed_jobs`），基于每个失败 job 的 `excerpt` 总结失败原因、引用关键报错并给出具体修复建议，附上对应链接。严禁编辑任何文件或运行任何代码。
