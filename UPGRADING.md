# Upgrading

A project copies the kit's scripts into its own `scripts/` folder and sets the config block of each. The kit has a `VERSION` file
and a `CHANGELOG.md`; the project has no record of which version its copies came from. `tools/doctor.sh` finds out, and does the
upgrade without touching what the project decided.

## What belongs to whom

| Part of a script | Owner | Upgrade |
|---|---|---|
| The body (everything outside the three parts below) | the kit | replaced by the kit's new body |
| The config block (`# >>> config` to `# <<< config`) | the project | kept: the project's values go back in |
| The self-test cases and EXTRA rows of the rows the project defined itself | the project | kept, in place of the kit's lines of those rows |
| The ratchet table of `ci-ratchets.sh` (`cat <<'TABLE'`) | the project | kept; the rows the kit added are listed, not copied; a row the kit changed since the project took it (the project's row equals an older kit row) is listed and carried |
| The task commands of `checks.sh` (`"Name::command"` lines) | the project, where the kit's line holds a `<placeholder>`; the kit for a line without one (a gate line of `release-build.sh`) | kept, with the task lines the project added; the kit's again: the command of a line without a placeholder, and a command the kit changed since (the project's line equals an older kit line, for example an unfilled placeholder) |

**Which values migrate.** The config blocks are read per script and per key, and every key of the project's block goes across: the keys the kit's block has (the project's value, or the kit's default for a value that equals an older kit default; see below), and the keys only the project has (carried at the end of the block). The values the scripts share (`DEFAULT_BASE_BRANCH`, `REMOTE`, `BASE_BRANCH_VARS`, `HEAD_BRANCH_VARS`, `CAPS_FILE`, `DATABASE_IMAGE`) are the block of `kit-config.sh`; they have been there since the first commit of the kit, and between v0.10.0 and v0.12.0 no key changed its place. The doctor reads each script's block alone: it never moves a value from one script's block to another's. If a later kit version moves a key (say `COVERAGE_FLOOR_FILE` from `checks.sh` to `kit-config.sh`), the project's value stays in the old block, the new block gets the kit's default and is listed as "config keys only in the kit", and the old copy is listed as a key the kit defines elsewhere: set the value in the new place, then delete the old line. Nothing is dropped on the way.

A key that only the project has (its own rows read it, for example the file of a `min number` row) is the project's too and moves across every upgrade: the upgrade writes it at the end of the config block of the same script. It is never dropped; a key the kit moved to another script's block (the doctor says where the kit defines it) is carried in the old place until the project sets it in the new one and removes the old. The self-test cases of a row the project defined itself (the `EXTRA` and `CASES` fixtures of `ci-ratchets.sh`) are the project's as well and move across; the cases of every other row are the kit's.

A config value is the project's too, except one that equals an older kit default: the kit changed it, the project did not decide it, and the upgrade brings the kit's. That replacement is not silent: `--apply` prints each such value as a conflict, the project's value next to the kit's, because a counted value (`SOURCE_PATHS`, `REFACTOR_SETS`, `FORMATTER_RULES`, `MIN_ROW_TARGETS`, ...) can move a ratchet row, and a row that goes down fails the gate. Decide each one: take the kit's (the usual case), or put the project's line back with a trailing comment that gives the reason (`REFACTOR_SETS="..." # kept: our code uses the earlyReturn set`); a value with a comment equals no kit default, so it is the project's decision and the doctor does not list it again. The kit's own self-test cases describe the kit's value, and the self-test knows it: for a row whose expression is a config value (`@REFACTOR_SETS`, `@FORMATTER_RULES`, `@ANALYSER_SWITCHES`, and a row of the project's own that reads `@NAME`), a kit case that counts differently under a value kept with a trailing reason comment is reported ("N kit case(s) count differently under the config value(s) the project kept with a reason comment") and does not fail, so `--self-test` stays green after `--apply` with no hand edit of the cases. A value without the comment still has to fit the cases, and the cases of the project's own cases file (the second argument) stay strict.

Without a git history of the kit (a copy of the folder, a shallow clone) the doctor cannot tell a kit change from a project edit: it lists the rows that differ from the kit's and keeps them.

A row is added to the table, or a config key is set, by a decision in a pull request; an upgrade never makes it silently.

## Move a project from version A to version B

1. Update your clone of the kit to version B (`git -C <kit> checkout v<B>` once the release is tagged, or a commit hash; or pull). Read `CHANGELOG.md` from A to B: it names the
   scripts that changed, the config keys that are new, and the rows that are new.
2. In the project, from a branch: `bash scripts/doctor.sh --kit <kit>` (or, from the kit, `bash tools/doctor.sh --project <project>`).
   Read the report:
   - `identical`, `config-differs`: nothing to do; the listed values are the project's own decisions.
   - `body-differs`: the copy is older than B or edited locally. With the kit as a git clone, the line `Kit version` says which
     kit version and commit the copies equal (`matches kit v0.9.0 / commit abc1234`), or `diverged: body edited locally`: read
     the diff summary before you overwrite a local edit, and put it into the kit as a change, or into the config block, if it
     was a need.
   - `config keys only in the kit`: B added a key; the script needs a value (the kit's default is used until you set it).
   - `missing`: a script the kit has and the project has not; the optional ones are only listed.
   - `ratchet rows the kit changed`, `config values the kit changed`, `task lines the kit changed`: the project's value is an older kit value, not a decision; `--apply` carries the kit's (until then the self-test fails on the new cases). Exit 1 until it is done.
   - `ratchet rows that differ from the kit's and equal no kit commit's`: the project's own edit, or no kit history to tell; kept. Compare each with the kit's row and make the self-test pass.
   - `ratchet rows of the kit that the project does not have`: decide per row (a new row is a pull request with its own cap).
3. `bash scripts/doctor.sh --kit <kit> --upgrade-plan` prints the steps and changes nothing. Add `--apply` to carry them out: the
   kit's body, with the project's config values, table rows and task commands put back, is written under `scripts/` only (a
   temporary file, verified to equal the kit's body and to parse, then renamed). A script without config block markers is not
   touched: do it by hand. Run the doctor again: it must say `matches kit v<B>` and exit 0 (config values that differ are fine).
   `--apply` also runs the project's dashboard offline (`--offline`) before and after, and lists the rows that moved up: a path list or a
   definition the kit widened (the dashboard's `SOURCE_FILES` gained `database/`) counts more files, and the row fails the gate unless the
   same pull request fixes it. When the dashboard cannot run (a script, git or the repository is missing) it says "not run" and why.
4. Set the config keys that B added, then re-run: `bash scripts/ci-ratchets.sh --self-test`, `bash scripts/checks.sh --part gate`
   and the project's own checks.
5. Commit and open the pull request.

## The guard: tag and code owner

Every script under `scripts/` is a guarded file by default (`GUARDED_FILES` in the config block of `ci-ratchets.sh`, and the
code-owners files). Changing one without the tag fails the ratchet step. The upgrade is such a change:

- the commit that changes the scripts carries the line `[ratchet: script] upgrade the kit scripts from v<A> to v<B>` (or the
  reason in your words; a reason is required), and
- when the doctor carried ratchet rows the kit changed ("ratchet rows the kit changed since the project took them"), each carried row is
  a change inside the table, and the gate fails it as `<row>  ...  redefined, FAILS` unless a commit that touches `scripts/ci-ratchets.sh`
  carries its own line `[ratchet: <row>] <reason>`, besides `[ratchet: script]`. `doctor.sh --upgrade-plan` and `--apply` print one such
  line per carried row: put them all in the commit message of the upgrade, and
- a code owner approves the pull request (`ci/CODEOWNERS.example`; contract point 22). The author of the upgrade does not approve it.

The ratchet step compares the scripts with the base branch: a change of `ci-ratchets.sh` outside its table, and a change of any other guarded script, needs the tag (the config block of `ci-ratchets.sh` counts as outside the table).

## What to run

| Who | What |
|---|---|
| A project, after the upgrade | `bash scripts/doctor.sh --kit <kit>`, `bash scripts/ci-ratchets.sh --self-test`, then the project's checks |
| A kit maintainer, while developing | `PROOF_ONLY='^DX' bash tools/proof/proof.sh /bin/bash` (the filter for the area; `PROOF_LIST=1` lists the ids) |
| A kit maintainer, before a release | the full proof, `bash tools/proof/proof.sh /bin/bash`, with 0 wrong; the kit's own CI (`.github/workflows/proof.yml`) runs it on Linux and macOS on a pull request, on `main` and on a tag |

## Releasing the kit (maintainers)

Move the `[Unreleased]` entries of `CHANGELOG.md` under the new version and date, set `VERSION` and the `version` of `.claude-plugin/plugin.json` to the same number, run the full proof (its scenario `DOCX02` fails when `VERSION`, `plugin.json` and the newest changelog heading differ), commit, tag `v<version>`. A plugin with an explicit `version` reaches users only when that number is bumped.
A change of a script's behaviour or of a config key is a minor version at least, so a project can see in the changelog what it must set.
