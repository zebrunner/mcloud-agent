# Agent instructions

The instructions for the AI coding agents in this repository ([AGENTS.md](https://agents.md)).

[//]: <> (>>> mcloud-conventions)

## MCloud rules

The rules of all the Zebrunner MCloud repositories, synced from [mcloud-conventions](https://github.com/zebrunner/mcloud-conventions); the sections after this one are the project part.

- [CONVENTIONS.md](CONVENTIONS.md) is binding: the layout, the style, the tests, the checks and the Git rules of the repository; read it before a change. README.md documents the project and its `make` targets.
- The shared files listed in `.mcloud-conventions` and the shared blocks between the `>>> mcloud-conventions` and `<<< mcloud-conventions` markers (this one too) are changed in mcloud-conventions only: `make lint` fails when one of them is changed here.
- `make check` runs what CI runs and passes before a push; a change of the behavior comes with its tests and its documentation.
- The files are ASCII only (`-`, `...`, `->`, not the typographic dash, ellipsis or arrow); the comments and the documentation are in English.
- The pull requests go into `develop`; the branches and the commit messages follow [Git](CONVENTIONS.md#git).
- The repository is public: no secrets (tokens, keys, passwords, certificates) and no data of a real farm in the files, the commits, the pull requests and the issues: IP addresses, host and domain names, user names, device names, serials, UDIDs, IMEIs, MAC addresses, Wi-Fi names, logs and outputs of real hosts. The examples use the addresses of RFC 5737 (`192.0.2.10`), the names of RFC 2606 (`mcloud.example.com`) and fake serials.
- A change stays in the scope of its task; security and the function come before the looks: a cosmetic change does not change the behavior or an output.

[//]: <> (<<< mcloud-conventions)

## This repository

mcloud-agent is the Ansible playbooks and the scripts of the farm hosts (Linux and macOS), no image; README.md documents it, its `## Development` section the `make` targets and what they check. The rules: [Ansible and host scripts](CONVENTIONS.md#ansible-and-host-scripts) and [Host scripts](CONVENTIONS.md#host-scripts).

- The tests replace docker, sudo, launchctl, usbmuxd and the other host tools by stubs: they change nothing on the host. `make check` runs them on this machine, then in the Linux image of `tests/Dockerfile` (`make docker`).
- `tests/run_all.sh` runs the test scripts in parallel (`TEST_JOBS`, the number of CPUs by default): a script keeps its files in `$WORK` (no fixed path or port, nothing written into the repo), waits for a condition rather than a fixed time (the machine is busy) and shares the setup of its subject through `tests/<subject>_lib.sh`; a new check goes into the script of its section, a script that grows past a couple of minutes is split by its sections. A script that changes the state of the whole machine (users, pf, launchd, system services, fixed ports) goes into `serial` of `tests/run_all.sh` with its reason: it runs alone after the others.
- `tests/golden/farm-<os>.txt` are the calls and the output of `zebrunner-farm`: after an intended change of the containers regenerate them with `UPDATE_GOLDEN=1 tests/farm_golden_test.sh` and review their diff.
- `versions.yml` of `develop` takes `develop-latest` of the images of the devices (`UPLOADER_VERSION` is a release), never pinned there; `make release` pins them to the latest releases with the hook `tests/release_pins.sh`, which also checks that the STF of mcloud-device is `TAG_STF` of the latest release of mcloud (README.md#development).
- The `usbmuxd_watch` binary of the `mac-devices` role is built from its source by `scripts/build_usbmuxd_watch.sh` on macOS and committed after a change of the source or of a library version.
