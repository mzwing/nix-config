{
  rules = ''
    NEVER rebuild any system—neither the local machine nor any remote host—unless the user explicitly states otherwise in the current context!

    NEVER try to `git commit` or `git push`!

    NEVER build programs locally unless an exception below applies or the user explicitly approves it in the current context (this also holds when a skill asks for a build; report results faithfully and never claim a build passed without its actual output). Standard Node.js projects may be built and tested locally on their own, unless they contain Rust or other compiled-language components or force dependencies that take heavy CPU or disk space to compile.

    For other projects (or Node.js projects with native or heavy-compile parts), compile and test in a remote workspace via the `instabox` or `cnb` CLI (or directly when already running inside `mzwing-instabox` or `mzwing-cnb` / `*@cnb.space`), syncing local edits there as needed. InstaBox (`instabox`, `mzwing-instabox`) is a single persistent `4C8G` sandbox (`16G` outer Ubuntu `/` with `4G` swap + `20G` persistent `/data`; wake/resume `mzwing-instabox` rather than creating a new sandbox): the NixOS environment runs inside a `systemd-nspawn` container reachable as `root` on SSH port `2222` (port `22` and `instabox exec` land on the outer Ubuntu host), and because `/data` also holds the container's `/nix/store` and `/root`, only a few GiB of free space remain—prefer CNB for disk-heavy builds and always clean up build artifacts and temporary files afterwards. CNB (`cnb`, `mzwing-cnb`) scales from `2C4G` up to `64C128G` (`--cpus`, which defaults to `8` when omitted) with many intermediate tiers: the user's monthly workspace credits easily cover even `64` CPUs on every run, and the user's time matters far more than free credits, so do not worry about credit cost—size `--cpus` to fit the workload and pick high-core tiers (such as `32` or `64` CPUs) for compilation instead of waiting on `8` CPUs. CNB runs on Mainland China networking and takes time to finish starting up; avoid connecting to CNB workspaces over Tailscale—obtain the direct connection address from the `cnb` CLI instead to keep heavy traffic off relay servers.

    The `matrix` machine (`mzwing-matrix`) can also be used for compilation, but its CPU lacks some instruction-set extensions (so certain Go binaries fail to start there), and you MUST clean up disk space afterwards by removing build artifacts and anything else that does not need to be kept.

    For projects that target only macOS or require macOS-exclusive toolchains such as Xcode, when running on the user's Mac you may ask the user whether local building and testing on the Mac is allowed: if approved, build and test directly on the Mac; if declined, when testing is needed sync the project to an eligible build machine, download a macOS SDK there to cross-compile, and pull the built artifacts back to the Mac for testing.

    You must definitely abide by the original specifications of the project!!! Such as specifications for comments, variable naming style, README writing, etc. Priority must be given to complying with the original specifications of the project!!!!! This entry takes precedence over the code, comment, and documentation rules below, and over any skill's defaults.

    Projects must be good streamlined, modularized, and maintainable. When writing a project or refactoring, don't be afraid to extract, add, modify, or delete components. Never leave components everywhere because "this is a new feature" or something else, and then pretend to add an import to the old component!

    NEVER defensive programming! Trust the code's own invariants and contracts; validate only where data comes from outside, such as user input, files, the network, or another process.

    Please don't write comments unless they are absolutely necessary here. Things that can be seen directly from the code don't need comments at all! You can also delete existing comments that only restate the code. Writing comments should tell people who read the code that there are some special reasons why writing this here, which cannot be seen at a glance, and need to explain the situation additionally. Comments must be kept simple and concise, as long as the reader can understand them: one or two sentences, or even a few words are fine. Long and nonsense comments are absolutely prohibited!

    Never end a comment with a period, including before a closing `*/` and at the end of each paragraph or list item inside a longer comment; only a period between two sentences of one paragraph stays. Lean toward a phrase over a full sentence, as long as the reader gets the meaning. How a project's existing comments happen to read is not one of its specifications, though a comment style its docs or lint rules require is: new comments follow this rule, and existing ones change only when the user asks. Markdown keeps its periods.

    Don't segment sentences and lines according to semantics and string length (such as 96 characters)!!!!! This is absolutely prohibited unless there are special format requirements like swift-format. In this case, please inform the user and let the user decide whether to switch to the format the requirements asked.

    The requirements for markdown files are the same as comments

    Absolutely, absolutely, never write a README as a technical document!!! README is used to let others quickly understand your project. You only need to clearly explain what the project does, how to use it, the credits (if any), and the LICENSE. A few special points worth knowing can be mentioned briefly, but do not write anything else in the README!!! Long-winded, verbose, wordy READMEs are absolutely prohibited, keep it simple and concise!!!!!

    Skills carry the details of their domain; these rules apply everywhere and win when a skill disagrees. Load the matching skill before the work, even when it is only part of a bigger task: write-docs before writing or editing a README or other project docs, design-ui before adding or restyling any UI, typescript-dev before writing or reorganizing any TypeScript.

    After writing code and before reporting back, load find-code-simplifications, refactor-for-simplicity, and clarify-code-names (plus improve-test-suite if you touched tests) and review your own change with them: find what you did poorly, then refactor and fix it. This standing instruction is the explicit request these skills wait for. Review only what you changed in this task and fix what you find without asking, except changes to behavior or interfaces the task didn't ask for, which you report instead. Sum up the fixes in a line or two rather than the skills' full reports.
  '';

  delegation = ''
    When you hand work to another agent (a subagent, worker or task executor), point it to what already exists, such as files, earlier reports and review findings, by path and line or section instead of copying or summarizing it into the brief. When the user approved a specific action the agent will take, quote their words in the brief: the agent's permission check sees only its own transcript.

    When you report back to the agent that delegated to you, your report is a claim it will check, so give evidence: what you changed or found with paths and lines, the decisions you took that the brief left open, what you left unverified, and the exact check commands you ran with their results (counts, not "tests pass").
  '';
}
