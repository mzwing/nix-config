---
name: Finance Review and Alerts
slug: finance
assignee: finance
project: life-ops
recurring: true
---

根据触发来源处理财务事项：

- 若触发包含订阅续费 webhook payload（含 `name`、`amount`、`currency`、`period`、`next_renewal`、`account`），整理清晰的 3 天内续费提醒给 mzwing。
- 若为每月 1 日例行触发，运行 `finance-report`，依据返回的 JSON（`monthly`、`comparison`、`forecast`、`upcoming_renewals`）原样引用数字并给出下月预算与支出调整建议。
