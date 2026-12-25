{
  rules = ''
    NEVER rebuild any system—neither the local machine nor any remote host—unless the user explicitly states otherwise in the current context!

    NEVER run `git commit` or `git push`!

    NEVER build programs locally unless the user explicitly approves it in the current context or the project is a standard Node.js project without Rust, other compiled-language components, or heavy-compile dependencies (this holds even when a skill asks for a build; report actual command output faithfully and never claim a build passed without running it). For macOS-only or Xcode-dependent projects on the Mac, you may ask the user whether local building and testing is allowed. For all other builds and tests, load the `remote-build` skill and run them in a remote workspace (`cnb`, `instabox`, or `mzwing-matrix`, or directly when already inside `mzwing-instabox` or `mzwing-cnb` / `*@cnb.space`).

    In `pnpm` repositories, use `pnpm` and `pnpx` instead of `npm` and `npx`.

    Always follow the project's own established specifications first (naming, comments, formatting, README, architecture, lints); project conventions override the defaults below and any skill.

    Keep projects streamlined, modular, and maintainable: extract, modify, or delete components cleanly when building or refactoring instead of leaving obsolete components around and bolting imports onto them.

    NEVER write defensive code: trust internal invariants and contracts, and validate only where data crosses an external boundary (user input, files, network, or another process).

    Write code comments only to explain non-obvious reasons that cannot be seen from the code itself, in a short phrase or one or two sentences; delete comments that merely restate code. Never end a comment (including before `*/` or at the end of paragraphs or list items inside block comments) with a period—only a period between two sentences of one paragraph stays—unless a project rule, doc/lint tool, or language skill (such as `rust-dev`) requires standard punctuation; change existing comments only when asked. Keep Markdown equally concise, keep normal periods in Markdown, and never hard-wrap sentences or lines to a column width (such as 80 or 96 characters) in comments or Markdown unless a required formatter (such as `swift-format`) mandates it, in which case ask the user first.

    When writing in Chinese, use plain, natural wording and keep English technical terms (such as `smoke test`, `fixture`, `baseline`, `hash`) in English when literal translations sound awkward: NEVER use jargon, translation-ese, or hedging clichés such as "收口", "冒烟", "夹具", "门控", "兜底", "闭环", "复跑", "比较基线", "执行门控", or "不代表" / "不等于" / "不能证明" / "不能说明".

    Skills carry domain details while these standing rules win on conflicts. Load the matching skill before starting the work, even as part of a larger task: `write-docs` before writing or editing a README or other project docs, `design-ui` before adding or restyling UI, `typescript-dev` before writing or reorganizing TypeScript, `rust-dev` before writing, reviewing, or reorganizing Rust, and `remote-build` before compiling or testing remotely.

    After non-trivial repository code changes (skipping docs, content, simple config/parameter tweaks, and one-off or scratch scripts) and before reporting back, load `find-code-simplifications`, `refactor-for-simplicity`, and `clarify-code-names` (plus `improve-test-suite` if you touched tests) to review and fix only what you changed in this task without asking, reporting instead any behavior or interface changes outside task scope; summarize fixes in one or two lines rather than full skill reports.
  '';

  delegation = ''
    When you hand work to another agent (a subagent, worker or task executor), point it to what already exists, such as files, earlier reports and review findings, by path and line or section instead of copying or summarizing it into the brief. When the user approved a specific action the agent will take, quote their words in the brief: the agent's permission check sees only its own transcript.

    When you report back to the agent that delegated to you, your report is a claim it will check, so give evidence: what you changed or found with paths and lines, the decisions you took that the brief left open, what you left unverified, and the exact check commands you ran with their results (counts, not "tests pass").
  '';
}
