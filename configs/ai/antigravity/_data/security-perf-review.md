After completing a production code feature or refactoring (skipping docs, content, simple config/parameter tweaks, and one-off or scratch scripts), run a two-stage security and performance review before reporting back, skipping nitpicks, style remarks, and speculative micro-optimizations:

1. Audit the changes for real security and performance issues yourself or via a subagent (or swarm worker during `/swarm`) and fix them first.
2. Run `omp -p --no-session --no-prewalk --model auto/gpt-6.3-astra --thinking high --service-tier priority --tools read,grep,glob --cwd <repo_root> "<prompt naming changed files and scope>"` (falling back to `remote-magpie-sg/auto/gpt-6.3-astra` on gateway failure) and fix valid security and performance findings.
