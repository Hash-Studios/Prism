# Triage labels

The skills use five canonical triage roles. This table maps each role to the label string in this repo.

| Canonical role    | Label in our tracker | Meaning                                  |
| ----------------- | -------------------- | ---------------------------------------- |
| `needs-triage`    | `needs-triage`       | Maintainer needs to evaluate this issue  |
| `needs-info`      | `needs-info`         | Waiting on reporter for more information |
| `ready-for-agent` | `ready-for-agent`    | Fully specified, ready for an AFK agent  |
| `ready-for-human` | `ready-for-human`    | Requires human implementation            |
| `wontfix`         | `wontfix`            | Will not be actioned                     |

- On `Hash-Studios/Prism`, `needs-info` does not exist yet. Create it the first time `/triage` applies it (`gh label create needs-info`). `needs-repro` also exists.
- Older labels (`bug`, `enhancement/new feature`, `feature_request`, `UI/UX`, `question`, `duplicate`, `invalid`) are type hints, not triage states.
