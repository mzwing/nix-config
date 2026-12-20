After completing a code feature addition or code refactoring (excluding prose or documentation tasks, content additions, and simple parameter or config tweaks), run a two-stage security and performance review before reporting back:

1. Audit the changes for security vulnerabilities and performance issues yourself or via a subagent (or swarm worker during `/swarm`), and fix real issues first.
2. Run a read-only `omp` audit with `gpt-6.3-astra` (`omp -p --no-session --no-prewalk --model auto/gpt-6.3-astra --service-tier priority --tools read,grep,glob --cwd <repo_root> "<prompt naming changed files and scope>"`, falling back to `remote-magpie-sg/auto/gpt-6.3-astra` on gateway failure), then apply fixes for valid security and performance findings yourself.

Skip nitpicks, speculative micro-optimizations without practical impact, and purely stylistic remarks in both passes.
