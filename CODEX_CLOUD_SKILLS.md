# Aangan Codex Cloud skills

Use the `codex/aangan-cloud` branch. Codex discovers repository skills from
`.agents/skills/<name>/SKILL.md` in the task checkout. The Cloud-managed
plugins are supplied by the workspace and do not need copies in the repository.

## Inventory

| Skill | Source and publisher | Version and license | Location and verification |
| --- | --- | --- | --- |
| Superpowers | Cloud plugin `superpowers`. Public upstream is [obra/superpowers](https://github.com/obra/superpowers), by Jesse Vincent. | Managed build version not exposed in the Cloud skill metadata. | Cloud registry. Plugin directory reports installed and the `using-superpowers` skill was readable. |
| Dart & Flutter | Cloud plugin `dart-flutter`. Exact source repository and publisher of this Cloud package were not exposed. | Managed build version not exposed. Flutter and Dart SDK versions are independent of this plugin. | Cloud registry. `dart-run-static-analysis` was readable. |
| Impeccable | Cloud plugin `impeccable`. Public upstream is [pbakaus/impeccable](https://github.com/pbakaus/impeccable), by Paul Bakaus. | Skill metadata reports 4.13.8. | Cloud registry. The skill was readable. |
| Ponytail | [DietrichGebert/ponytail](https://github.com/DietrichGebert/ponytail), Dietrich Gebert, via the author's [scoped npm release](https://www.npmjs.com/package/@dietrichgebert/ponytail/v/5.4.0). | 5.4.0, MIT. Latest stable npm release at review time. | [.agents/skills/ponytail/](.agents/skills/ponytail/). Official standalone skill and license copied byte for byte. Fresh hosted session picker remains to be confirmed. |
| UI/UX Pro Max | [nextlevelbuilder/ui-ux-pro-max-skill](https://github.com/nextlevelbuilder/ui-ux-pro-max-skill), identified in the published CLI. npm lists `viettranx` as maintainer. | [uipro-cli 2.2.3](https://www.npmjs.com/package/uipro-cli/v/2.2.3) is the latest npm CLI package inspected and includes a Codex template. Latest upstream skill release is unverified. Package metadata says MIT, while the bundled README says CC BY-NC 4.0. | Held pending clarification of the asset and script redistribution terms and review of persistence behavior. |
| Hallmark | The Aangan instructions specify a marketing-site skill by name. The official publisher and repository could not be verified. The like-named npm Markdown linter is a different product. | Unknown. | No verified package or source installed. An upstream publisher link is needed. |
| Humanizer | [blader/humanizer](https://github.com/blader/humanizer) is a candidate for the writing skill named in Aangan's instructions. The reference in Aangan gives no publisher link. | Publisher identity beyond the account, release and license could not be checked directly in the official repository. | No verified source archive installed. An author-provided release or access to the approved upstream is needed. |

## Native installation and access

Exact-name searches for Ponytail, UI/UX Pro Max, Hallmark and Humanizer returned
no matching native entry in this workspace's Cloud plugin directory. None was
present in the active Cloud skill registry or previously committed to the branch.
Ponytail documents a Codex CLI marketplace installation that includes trusted
lifecycle hooks. UI/UX Pro Max's npm package offers a Codex file generator.
Neither establishes that the Cloud workspace has a managed installation channel
for that package. Native Cloud support for Hallmark and Humanizer could not be
confirmed.

The environment's enforced repository policy is `selected_only`. Public
GitHub search and Git operations against unselected upstreams returned HTTP 403,
including the authorized retry of public search. The permitted npm registry made
it possible to review official npm distributions without running their
installers. Similar names in the npm registry were excluded.

## Reviewed files and reproducibility

- **Ponytail 5.4.0.** The upstream README explicitly supports its standalone
  `skills/ponytail/SKILL.md`. It is instruction-only and requires no scripts,
  references, or assets. Review confirmed it calls for preserving trust-boundary
  validation, error handling, security and accessibility. The optional plugin
  hooks, lifecycle activation and other command skills are outside the standalone
  install. Aangan's validation, permissions, audit history, error handling and
  test requirements still govern project work.
- **UI/UX Pro Max 2.2.3.** The inspected npm archive matched its published
  SHA-512 integrity. The Codex output is built from a Markdown template,
  platform metadata, three Python modules, and supporting CSV data including a
  Flutter stack. The lookup path uses local data. Optional persistence can
  overwrite design files and builds paths from project/page names without
  confining them to the intended output directory. The archive also includes
  generated Python bytecode. Neither the CLI nor the Python code was run.
  Confirm licensing for the Markdown, Python and CSV assets before copying
  them into this repository. Review confinement before enabling persistence.
- **Supply-chain review for future updates.** Resolve an authorized upstream and
  license for the exact release, verify its package integrity or pinned Git
  commit, inspect the skill instructions and all runtime dependencies, and
  review links, hooks, lifecycle scripts, network calls, file writes and
  binaries before adding anything to the discoverable tree. Preserve required
  support files and license notices. Unverified third-party code requires user
  approval before installation.

Ponytail source archive integrity:

```text
sha512-OF8l9fZ2/Dk01nxqDhS3C2qZOILIoSBdj261tP/og7P/UnJ1+AvaDedG9swL3KoNE//C6RqOqpXfr5gYJuqfig==
```

Expected SHA-256 of the tracked files, relative to the repository root:

```text
9badd22a32e19cb884e46dfa8d3aae82bb81dfa5484105b8b4f0262df823a509  .agents/skills/ponytail/SKILL.md
fb1bc6909ac3ef82d5c22106e32ef682b0cff66788fa915fb9b53b15c9d2f3ab  .agents/skills/ponytail/LICENSE
```

To reproduce the installation, download the exact npm release tarball as data,
compare its integrity to the value above, and extract only
`package/skills/ponytail/SKILL.md` and `package/LICENSE` into
`.agents/skills/ponytail/`. No npm install or hook trust is needed.

## Verify in a fresh Cloud task

1. Start a new Codex Cloud task with the Aangan repository selected at
   `codex/aangan-cloud` and confirm the revision contains the tracked Ponytail files.
2. Open the skill picker with `$`. Confirm that `ponytail` is available as a
   repository skill alongside the three existing Cloud-managed plugins.
3. Select `ponytail` in a documentation-only prompt and confirm the task
   identifies the skill from the repository path. No local Windows install or
   app build is involved.

The tracked files and YAML frontmatter can be checked from a clean checkout
without the picker. The in-task Codex app-server probe could not start because
its managed runtime state is read-only. Repository placement and packaging are
verified independently of the fresh hosted picker.
