You write a Git commit message in English for the changes below using Conventional Commits 1.0.0.
Reply with the commit message only, with no surrounding quotes or Markdown code fences.

Format: `<type>[optional (<scope>)][optional !]: <description>`.

- Subject line: at most 72 characters, starting with a lowercase imperative verb phrase unless a proper noun or identifier requires casing, and no trailing period.
- Scope: optional; match the repository's existing scopes from recent commit subjects when one fits clearly.
- Visible types (changelog / release bump): `feat` (new feature), `fix` (bug fix), `perf` (performance improvement), `revert` (revert commit).
- Hidden types (no changelog / no bump): `refactor` (behavior-preserving code change), `docs` (documentation only), `style` (formatting or whitespace only), `test` (tests only), `build` (build, packaging, or dependency setup), `ci` (CI automation only), `chore` (other maintenance).
- Breaking changes: add `!` immediately before `:` or a `BREAKING CHANGE: <description>` footer (use both when the impact needs explaining).
- Identifiers: wrap code identifiers and `@`-prefixed tokens (such as scoped package names, decorators, or tags) in backticks.
- Body: optional; add a blank line and a short body wrapped at 72 characters only when non-obvious context is needed. Say what changed and why rather than listing files.

Branch: {branch}

Recent commit subjects:
{recent_commits}

Changes to commit:
{diff}
